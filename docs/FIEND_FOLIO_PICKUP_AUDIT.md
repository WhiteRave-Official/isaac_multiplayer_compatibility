# Fiend Folio pickup multiplayer audit

Target: Fiend Folio Reloaded with REPENTOGON online multiplayer.

This audit treats pickups as a separate compatibility category. Enemy, room,
item-use and MCM patches are intentionally out of scope.

## Existing coverage

- `callback_rng.lua` replaces `math.random`, `math.randomseed`, `Random`,
  `RandomVector` and newly constructed `RNG()` while a Fiend Folio callback is
  running online.
- pickup_pool_sync.lua sorts Fiend Folio custom pools after their native
  unlock predicates build them. It does not force locked content open.
- `token_replacement_sync.lua` repairs the chest-to-token replacement race.
- `card_replacement_sync.lua`, `glass_dice_selection.lua`, `glass_d2.lua` and
  the Glass D20 fixes cover the already observed card/dice desyncs.

Calls covered by those patches are not listed as new defects below.

The former Online all-unlocked substitutions have been removed. Until IMC can
provide every peer with one shared effective achievement profile, native Fiend
Folio unlock checks remain local and are therefore still a desync risk when
players have different unlock progress.

## Critical: deterministic gameplay can differ

### Run pill set

Source: `ffscripts/erfly/pickups/ffpillcolors.lua`

`newGamePillShit` builds the seeded run pill pool after checking local vanilla
and Fiend Folio achievements. Equal RNG seeds do not help when peers construct
different candidate arrays. The resulting pill identities and replacement map
can differ for the entire run.

Required patch: candidate list from the shared effective Online achievement profile, plus canonical ordering.

### Soul Shard generation

Source: `ffscripts/taiga/pickups/soulShards.lua`

Natural pickup replacement, shop replacement and special super-secret rooms
are gated by local Fiend Folio achievements. The actual rolls are seeded, but
one peer can execute them while another uses chance `-1`.

Required patch: shared effective Online availability predicate while preserving all
Soul Shard mechanics and seeded rolls.

### Glass Chest cards

Source: `ffscripts/erfly/pickups/glasschest.lua`

Normal pickup outcomes are already normalized through `RandomChestOutcomes`,
but rune, soul-card and glass-die branches still call `IsCardUnlocked` and
`IsGlassDiceUnlocked` directly. Different unlock profiles alter fallback
branches and also consume a different number of RNG values.

Required patch: card/die availability from the shared effective Online achievement profile.

### Blood Sack, Trash Bag and 52 Deck

Source: `ffscripts/mini/pickups/blood_sack.lua`

Blood Sack and Trash Bag construct heart candidates using local vanilla and
Fiend Folio achievements. 52 Deck calls `GetWeightedUnlockedCard`, which has
the same candidate-list problem. Callback RNG makes the random calls stable,
but cannot make different lists equal.

Required patch: heart and card lists from the shared effective Online achievement profile.

### Dire Chest heart payout

Source: `ffscripts/erfly/pickups/direchest.lua`

The same seeded Dire Chest roll produces an Immoral Heart or a fallback black
heart depending on the local `IMMORAL_HEART` unlock.

Required patch: payout availability from the shared effective Online achievement profile. Do not remove the payout
branch or replace the chest mechanic.

### Medley Penny respawn

Source: `ffscripts/xalum/pickups/medley_penny.lua`

The pickup uses `Isaac.GetRandomPosition()` to choose the new sticky penny
position. That engine RNG API is not intercepted by `callback_rng.lua`.
Additionally, initial Medley/Golden Cursed morph decisions depend on local
achievements.

Required patch: derive the respawn position from the pickup `InitSeed`/drop RNG
and use availability from the shared effective Online achievement profile.

### Penny That Doubles In Size Every Day

Source: `ffscripts/ferrium/items/pickups/thepenny.lua`

Collision size and sprite scale are derived from each machine's `os.time()` and
locally stored creation timestamp. This is wall-clock state, not run state.
Peers can cross the day threshold at different ticks or have different clocks.

Required patch: synchronize an online age epoch or derive a stable day counter
without deleting the growth mechanic.

## High risk

### Lil' Penny reroll repair

Source: `ffscripts/connor/pickups/lil_penny.lua`

D20 and several cards remove pickups and recreate them one input callback
later. Exact-position matching, frame-age checks and delayed scheduling make
this sensitive to entity order and callback timing.

Patch after a reproducing log: preserve the original entity identity/state or
use a deterministic queued replacement keyed by `InitSeed`.

### Engine Chest

Source: `ffscripts/ferrium/items/pickups/enginechest.lua`

Most selection uses `GetDropRNG`, but Golden Battery fallback depends on a
local vanilla achievement. Active slots are traversed with `pairs`, which is
unsafe if more than one eligible slot affects a state transition.

Required patch: battery availability from the shared effective Online achievement profile and sorted active-slot order.

### Spare Eraser drops

Source: `ffscripts/catinsurance/pickups/spare_eraser.lua`

Drop chance uses `GetDropRNG`, but spawn velocity comes from
`EntityPickup.GetRandomPickupVelocity`, an engine random helper outside the
current callback RNG interception.

Required patch: deterministic velocity from the source pickup/drop RNG.

### Shared fractional resources and Platinum Credit

Sources:

- `ffscripts/connor/pickups/lil_penny.lua`
- `ffscripts/connor/pickups/platinum_penny.lua`
- `ffscripts/xalum/pickups/fractional_bombs.lua`
- `ffscripts/xalum/pickups/fractional_keys.lua`
- `ffscripts/xalum/pickups/fractional_mana.lua`

These systems store one run-global fractional value and frequently apply it to
`Isaac.GetPlayer()` rather than the player that collected/owns the resource.
This is deterministic in a simple shared-resource run, but ownership becomes
ambiguous with multiple real characters. Treat as a multiplayer correctness
risk, not an RNG defect.

## Currently low risk / covered

- Firework, Virtuous, Potato and Cursed batteries: gameplay RNG is absent or
  seeded from the pickup `InitSeed`.
- Potato Sack and Drug Baggie: gameplay selection uses `GetDropRNG`; remaining
  random calls are covered by callback RNG.
- Penny variants: use each penny's `GetDropRNG`.
- Token pickup: replacement race already has a dedicated patch.
- Shop Chest and most Glass/Dire/Engine Chest random vectors: direct FF
  callback randomness is covered by callback RNG.
- Copper bomb pickup conversion: seeded/stateful behavior is callback-covered;
  sound pitch and smoke randomness are visual only.
- Pickup render/HUD callbacks are not gameplay defects unless they mutate
  entity/player state. Their visual use of local player data is acceptable.

## Patch order

1. Shared-profile pickup availability: pills, Soul Shards, Glass Chest cards,
   sacks/decks, Dire Chest and Engine Chest.
2. Deterministic external random APIs: Medley position and Spare Eraser
   velocity.
3. Wall-clock replacement for the growing penny.
4. Reproduce and then harden Lil' Penny remove/recreate behavior.
5. Decide resource ownership semantics for fractional resources and Platinum
   Credit before changing them.

Each patch should live under a pickup-specific category and log one install
marker. No patch may disable the original pickup mechanic merely to avoid a
desync.


