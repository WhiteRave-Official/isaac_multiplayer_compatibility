# Fiend Folio online performance audit

Target: Fiend Folio Reloaded, IMC 0.4.32, Repentance+ online through REPENTOGON.

## Conclusion

Fiend Folio is not instantiated once per player inside one client. Every peer runs one complete deterministic simulation. More players still multiply player callbacks, familiars, effects, and any nested loops over all players.

The strongest online-only regression is IMC's broad callback RNG patch:

- 9,079 FF callback registrations are wrapped across 316 callback IDs.
- Every invoked callback builds or looks up a callback/entity RNG identity.
- Every invocation enters `rngService.scope` or `scopeVoid`.
- Both scope methods call `xpcall`.
- Returning callbacks also allocate a packed result table.
- Offline execution bypasses all of this.

This matches the logs: FF is tolerable offline, while online TPS falls to 13-16 even with 5-10 entities. Existing metrics report only 3-4 ms/s in `imc.main_update`, because callback wrapper cost is outside that timed block.

FF has substantial baseline inefficiencies too. They amplify the wrapper tax, but do not explain the online-only gap by themselves.

## Scope

Whole FF tree:

- 1,925 Lua files, about 30 MB of source.
- More than 5,000 direct/dynamic callback declarations.
- 4,573 `math.random` occurrences.
- 1,170 `RandomVector` occurrences.
- 207 `Isaac.GetRoomEntities` occurrences.
- 1,195 `Isaac.FindByType` occurrences.
- 659 `Isaac.GetPlayer` occurrences.
- 255 `GetNumPlayers` occurrences.
- About 4,000 `pairs` occurrences.

These counts include conditional modules. They show concentration, not runtime frequency.

## P0: callback RNG

The count 9,079 is registered handlers, not callbacks executed each tick. FF's dynamic system creates many loaders/unloaders and consolidated base callbacks. Still, every hot FF callback pays the compatibility cost even if it never uses RNG.

### Required architecture

Replace eager RNG scopes with a lazy callback frame:

- At callback entry, store only stable handler identity and arguments.
- Call the original callback directly.
- Hooked `math.random`, `math.randomseed`, `RandomVector`, `Random`, and empty `RNG()` call `ensureActiveStream()`.
- Compute entity identity and create the deterministic stream only on the first actual RNG call.
- Reuse that stream for later RNG calls in the same invocation.
- Void update callbacks must not allocate result tables.
- A static/runtime-derived allowlist can fully unwrap callbacks proven RNG-free.
- Known RNG users can use a preclassified fast path.

Do not permanently unwrap a callback merely because its first invocation did not use RNG. RNG is commonly hidden behind attack, death, proc, initialization, animation, or synergy branches and may first execute hundreds of frames later.

Runtime detection remains useful as an audit:

- Keep a cheap active-callback marker.
- Mark the callback when a hooked RNG function is actually called.
- Count by callback identity without timing every call.
- Export the observed set for static classification.
- Keep lazy protection for unknown callbacks.

### Correctness defect

FF calls `math.randomseed(Isaac.GetTime())` in `main.lua:23223`. `Isaac.GetTime()` is local wall-clock time. IMC currently hashes this value into the callback stream, so peers can explicitly reseed equivalent streams differently. Online handling must ignore this wall-clock seed or replace it with deterministic room/frame state.

## P1: global FF update

`main.lua:23203` runs every update and:

- rebuilds room entity collections;
- updates fly audio;
- rebuilds room grid path data;
- runs several global feature dispatchers;
- checks custom hitboxes;
- processes statuses;
- reseeds Lua RNG from wall-clock time.

### Grid path

`ffscripts/erfly/enemies/_proapi.lua:40` traverses every room grid index and calls `GetGridPath`. It is called unconditionally every update.

Cache it per room. Invalidate only on room entry and known grid/collision changes.

### Entity scans

`main.lua:22131` obtains room entities but also executes repeated `FindByType`/ `CountEntities` calls for players, creep spawners, every custom fly type, fireplaces, every fire category, player fires, creep variants, and challenge logic.

Replace these scans with one pass over one shared room entity list, using lookup sets keyed by type/variant/subtype.

### Allocation pressure

This path recreates tables such as `creepSpawnerCount`, `countFlies`, `fireEntities`, `playerPositions`, path arrays, and status buffers every update. Logs show Lua memory moving by tens of MB, including +20 MB in one interval.

Reuse buffers with `table.clear` or manual clearing instead of replacing tables.

## P1: player scaling

`main.lua:4598` is a large `MC_POST_PEFFECT_UPDATE` dispatcher. It calls over twenty subsystems for every player every update, even when most associated items or character states are absent.

Two players double this dispatcher. A called subsystem that also scans all players or entities becomes O(players squared) or O(players * entities).

Move item logic to FF's existing dynamic collectible/trinket callbacks, guard character handlers before entering them, and retain only universal state maintenance in the common dispatcher.

### Negative cache bug

`main.lua:21288` reads `cachedAnyPlayerHas` as:

`if useCached and cachedAnyPlayerHas[k] then`

Cached `false` is treated as a miss, so absent items are repeatedly rescanned across every player. Test `cachedAnyPlayerHas[k] ~= nil` instead. Also reuse the cache table rather than assigning a new table every update at `main.lua:21341`.

## P1: dynamic callbacks

`ffscripts/callbacks/dynamic.lua` is useful: item/entity behavior is conditionally loaded instead of all logic running every tick.

Costs and risks remain:

- each definition creates several loader/unloader handlers;
- collectible definitions cover normal, innate, wisp, Metronome, glitched item, Modeling Clay, and removal paths;
- entity definitions create init/remove/morph handlers;
- `ReloadAllDynamicCallbacks` scans the entire registry on room transitions and selected item events;
- loaded callback iteration uses hash-order `next`.

This causes transition spikes, not the sustained empty-room TPS loss. Optimize it after P0 by indexing callbacks by changed dependency and using stable arrays where callback order affects gameplay.

## P2: secondary systems

- `ffscripts/statuses/main.lua:608`: temporary allocations and nested status/entity loops. Cache deterministic order and rebuild only on membership changes.
- TearFlagsLib has its own room entity cache and clears it every update. Share one frame cache with FF.
- `main.lua:20785`: custom hitboxes call `FindByType` every update even when none exist. Track them through init/remove.
- `main.lua:9309`: collision fire replaces its list every update and performs a radius query per active fire. Reuse and track active entities.
- Highest static hot-path concentration: `main.lua`, `electrum.lua`, `_shared.lua`, `summons.lua`, `achievements/main.lua`, `grimaces.lua`, `curseOfTheGate.lua`, `guwah/main.lua`, and the Golem/Friend/Inaba player files.

Most entity/item files are conditional. Profile them only after removing global wrapper overhead.

## Log evidence

Current online intervals show:

- 13.18-15.45 TPS.
- 27.45-32.54 FPS.
- Low TPS with only 10 entities and one NPC.
- `imc.main_update` at roughly 3.3-3.8 ms/s.
- Nearly every update classified as slow.
- Lua memory growth of about 20 MB in one interval.

The dominant cost is therefore outside current IMC timing. FF callback execution and callback RNG wrappers are not represented in `imc.main_update`.

## REPENTOGON usage

Use REPENTOGON to avoid polling:

- native-filtered callback parameters for entity type/variant;
- entity init/remove hooks instead of per-frame `FindByType`;
- item/trinket add/remove callbacks instead of ownership polling;
- room/grid change events instead of rebuilding paths;
- custom cache/stat callbacks;
- native callback inspection for registration-time classification;
- sampled callback profiling.

REPENTOGON cannot make an unnecessary Lua scan free. The main optimization is not running it.

## Implementation order

1. Replace eager callback RNG scopes with lazy RNG activation.
2. Fix `math.randomseed(Isaac.GetTime())` online.
3. Add low-overhead callback invocation/RNG-use counters and an A/B switch.
4. Cache `RoomGridPath`.
5. Convert room bookkeeping to one entity pass and share it with TearFlagsLib.
6. Fix negative `anyPlayerHas` caching and table churn.
7. Split the universal player dispatcher into conditional callbacks.
8. Optimize status ordering and full dynamic reloads.
9. Profile conditional entity/item systems after global costs are gone.

## Acceptance targets

- Stable 30 TPS in the same two-player starting room.
- No sustained update gaps above 50 ms.
- No ongoing Lua memory growth after warm-up.
- RNG compatibility under 1 ms per simulated second in an idle room.
- No gameplay or determinism regressions.
- Disabling compatibility via A/B switch no longer materially changes TPS.

