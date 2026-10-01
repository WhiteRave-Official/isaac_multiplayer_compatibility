# Fiend Folio Trinket Multiplayer Audit

Date: 2026-09-28

## Scope

The audit covers the complete Fiend Folio trinket registry and every Lua file that
registers a trinket callback.

- 446 trinket declarations in `content-repentogon/items.xml`.
- 178 Lua files register `AddTrinketCallback` or
  `AddPriorityTrinketCallback`.
- The callback-owning files contain 239 `math.random` references, 106
  `RandomVector` references, two `Isaac.GetRandomPosition` references, 38
  direct/default `Isaac.GetPlayer` references and 94 deferred scheduler calls.

These counts are an upper bound. They include visual effects, sounds and helper
functions in mixed files; not every occurrence changes gameplay state.

## Structural finding

Fiend Folio does not register most trinket functions directly with Isaac.
`ffscripts/callbacks/dynamic.lua` stores them as dynamic callback objects and
invokes them through shared dispatchers. Wrapping only the engine callback gives
all trinkets one shared RNG context and hides the identity of the actual trinket
handler.

`trinket_callback_sync.lua` now:

- intercepts `FiendFolio.LoadDynamicCallback`;
- wraps each loaded trinket handler individually;
- builds a stable identity from callback ID, priority, optional parameter,
  sorted trinket IDs and function bytecode;
- reloads dynamic callbacks in stable identity order instead of `pairs` order;
- uses the native backend online and retains a scoped Lua fallback for
  development;
- wraps only loaded trinket handlers, not all 446 declarations every frame.

Deferred FF scheduler work now inherits the native callback RNG context through
`rngService.current()`. Direct trinket lifecycle callbacks are also protected by
the callback RNG category guard.

## Fixed high-risk trinkets

### Circadian Rhythm

The original gameplay stats use local `os.time()` and `os.date()`. Players in
different time zones or on opposite sides of a day/night boundary can receive
different damage, tears, speed and luck.

Online mode now supplies a deterministic minute derived from the run seed and
elapsed game frames. Offline mode keeps the original real-clock behavior.

### Plushie Gluttony

The original uses one module-global `tryCreatingHeart` value for every player.
Simultaneous heart pickups can overwrite each other and attribute the spawned
heart to the wrong event.

Online mode now tracks pending heart types per player. The original duration,
chance, multiplier, half-heart spawn and visual effect are preserved.

### Thank You Fossil

Spider payouts explicitly call `Isaac.GetPlayer(0):ThrowBlueSpider`, even when a
different player owns the fossil.

During this callback, player-zero lookup is redirected to the actual callback
player. Other players and offline behavior are unchanged.

### Massive Amethyst

The slot-break path uses global `RandomVector()` for gameplay pickup velocities.
Both registered slot variants now execute inside their own deterministic native
callback context.

### Rocky / Twinkle of Contagion

The aura update performs random target selection and can transfer a gameplay
buff between an enemy and a player. Its direct effect callback is now wrapped in
a dedicated deterministic context.

### Ammo Clip

The direct damage callback can reroll ammunition effects on repeated damage,
outside the dynamic trinket dispatcher. It now has a dedicated deterministic
context.

## Covered by the structural patch

The following patterns no longer need one patch per trinket when they execute in
a dynamic trinket callback:

- `math.random`, `Random`, `RandomVector` and unseeded `RNG()` calls;
- `Isaac.GetRandomPosition()` used by Power Inverter and Plushie Gluttony;
- delayed callbacks that capture the active trinket context;
- callback reload order differences caused by Lua table iteration;
- gameplay RNG in Ammo Clip, Sapphic Sapphire and the large Golem rock/fossil
  callback set when it runs inside the trinket dispatcher.

## Reviewed but not changed

- The Shampoo Bottle has extensive shared dialogue and visual state. Its dynamic
  RNG is covered, while most player-zero fallbacks only choose text or sounds.
- Fortune Grub queues a fortune on player zero, but the result is HUD-only.
- Life Insurance reads player-zero coins while writing persistent donation
  progress on game exit. This is an ownership/design problem, but it does not
  alter the current lockstep run. It should be redesigned separately if
  persistent co-op progression must be owner-specific.
- Brick Rock uses player zero only in its single-player challenge pickup magnet.
- Player-controller input in Shard of China, Button Masher, Hatred and Tipsy
  Geode is tied to the owning player's controller rather than local mouse state.

## Residual risk

A trinket can tag or spawn an entity and let a later ordinary entity callback
continue the mechanic. That later callback no longer has the original trinket
context. The three confirmed gameplay cases found by this audit are patched
above, but mixed files remain a runtime-audit target because static occurrence
counts cannot distinguish visuals from entity state reliably.

Do not solve this by wrapping every Fiend Folio callback again. Keep the native
RNG audit enabled during trinket-heavy online runs and promote only callbacks
that actually consume RNG into the allowlist or a named direct patch.

## Online test set

1. Give different trinkets to both players, including golden/smelted copies.
2. Collect red hearts simultaneously with Plushie Gluttony.
3. Trigger a shell-game spider payout with Thank You Fossil on player two.
4. Break both Massive Amethyst variants.
5. Exercise Rocky/Twinkle target transfer for several rooms.
6. Fire Ammo Clip weapons with tears, lasers, bombs and ocular-rift damage.
7. Run Circadian Rhythm on machines with different local time zones.
8. Inspect `FF_TRINKET_CALLBACK_SYNC_PATCHED` and
   `FF_TRINKET_DIRECT_PATCHED` startup logs before treating a run as valid.
