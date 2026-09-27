# Fiend Folio effect synchronization audit

IMC 0.4.18 audits effect creation and updates across Fiend Folio.

## Trigger

The Online run entered room 8.17222, logged as
Sunil_B - Rare - New dice just dropped, on frame 4374. The room snapshot
contained 50 entities of type 1000.65.0, which is the native
EffectVariant.WISP. The desync was reported on frame 4462, 88 simulation
ticks later.

The room layout and generated content matched. The remaining divergence was
inside the persistent visual effects: native WISP movement advances engine RNG
outside Lua callbacks. Consequently the existing callback-scoped replacement
for math.random, RandomVector, Random, and empty RNG() cannot intercept it.

## Static scope

The scan covered 1,851 Lua files under ffscripts.

- 343 effect callback registrations across 175 files.
- 133 effect-callback files also contain an RNG API.
- 2,731 direct Isaac.Spawn calls creating ENTITY_EFFECT across 881 files.
- 13 SpawnParticles calls across 8 files.
- 32 files conservatively match render callback, effect spawn, and RNG usage.
- Approximately 15,009 custom effect markers are embedded in Lua room data.
- 916 files are listed in fiend_folio_effect_suspects.csv:
  - 32 high-render;
  - 73 high-native;
  - 98 medium-callback;
  - 574 medium-spawn;
  - 139 inventory-only.

The file-level intersections are intentionally conservative. A file can hold
unrelated callbacks, so these counts identify review scope rather than prove
that every matching call is unsafe.

## Risk classes

### Critical: autonomous native effects

Native effects can continue consuming engine RNG after deterministic Lua code
has spawned them. Long-lived moving variants are the highest risk because a
single effect can advance RNG every simulation tick.

Confirmed:

- EffectVariant.WISP (1000.65) in the supplied room log.

Candidates requiring targeted multiplayer tests:

- TINY_FLY
- TINY_BUG
- WALL_BUG
- BEETLE
- WORM
- BUTTERFLY
- long-lived smoke and dust controllers

These variants must not be globally removed. Each confirmed offender receives
a narrow MC_PRE_EFFECT_UPDATE adapter that replaces only its internal AI.

### High: simulation changes from render callbacks

Thirty-two files contain the combination of render callbacks, effect spawning,
and RNG. This does not prove that the spawn occurs inside render, but each file
must be checked for render-frequency-dependent mutation. Any confirmed state
change must move to an update callback while render remains read-only.

### Medium: Lua effect callbacks

Fiend Folio effect callbacks are already wrapped by callback_rng. Their Lua
global RNG calls are isolated by callback identity and invoking entity seed.
Residual risks are:

- native RNG userdata created outside the callback;
- unordered pairs iteration deciding spawn order;
- callbacks registered outside the normal Isaac/StageAPI paths;
- local-player or local-render state changing whether an effect is spawned.

### Low: transient particles

Short-lived particles are lower priority when their spawn count and seed are
already deterministic. They still become relevant when spawned from render
callbacks or when their native update consumes shared engine RNG.

## 0.4.18 fix

native_effect_sync.lua intercepts EffectVariant.WISP through REPENTOGON
MC_PRE_EFFECT_UPDATE. Returning true skips the native internal AI before it
can consume engine RNG. IMC replaces it with smooth deterministic movement
derived only from:

- the effect InitSeed;
- its initial position;
- the synchronized room frame.

The effect remains visible and moving. Offline behavior is unchanged.

## Next audit order

1. Re-test the same super-secret room with two peers.
2. Inspect the 32 render-risk files and move confirmed mutations to update.
3. Add narrow adapters only for native variants observed in later desync logs.
4. Audit unordered effect spawn loops and native RNG userdata in the 133
   effect-callback files.
5. Leave deterministic transient particles untouched unless logs implicate
   their variant.
## 0.4.19 diagnostics

effect_diagnostics.lua observes effects only during Online sessions. It does
not change or remove them.

- Known autonomous native variants are reported immediately.
- Any other effect surviving at least 30 sampled frames is reported as CUSTOM.
- EFFECT_OBSERVED is emitted once per variant/subtype in each room.
- EFFECT_STATE records the aggregate composition when it changes, with a
  maximum frequency of one line per 60 frames.
- Room identity contains stage, room index, dimension, and spawn seed.

This makes the next desync log identify the active long-lived visual systems
without producing a line for every particle or every update. A native adapter
is still added only after a multiplayer log implicates that exact variant.
## 0.4.20 category patch

The first effect category is patched as a group instead of requiring one
multiplayer test per visual:

- WISP
- TINY_FLY
- TINY_BUG
- WALL_BUG
- BEETLE
- WORM
- BUTTERFLY

Their autonomous native movement is replaced Online with deterministic curves
derived from InitSeed and synchronized room time. Smoke and aura variants are
not treated as decorative because some of them carry gameplay behavior.

The complete render-callback pass found seven simulation mutations:

- Imp Soda Crit Zap
- Cursed Poop aura
- Deluge splash
- Friend Revolver expiration
- Spoop trail cleanup
- Risk's Reward portal collectible movement
- Cacophobia renderer cleanup

The first six handlers now execute from MC_POST_EFFECT_UPDATE. Cacophobia keeps
its rendering callback, but entity removal is blocked there and performed from
MC_POST_EFFECT_UPDATE instead.

Finally, callback_rng supplies stable pairs iteration for tables keyed by
numbers, strings, or booleans. This normalizes spawn/update order across the
entire Fiend Folio callback surface. Tables with unsupported key types retain
their native iterator to avoid changing userdata-backed APIs.
