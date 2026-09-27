# Fiend Folio pickup multiplayer audit

Target: Fiend Folio Reloaded with REPENTOGON online multiplayer.

This audit treats pickups as a separate compatibility category. Enemy, room,
item-use and MCM patches are intentionally out of scope.

## Existing coverage

- callback_rng.lua replaces math.random, math.randomseed, Random, RandomVector
  and newly constructed RNG objects while an FF callback runs online.
- effective_profile.lua routes direct FF achievement checks through the same
  effective PersistentGameData profile used by vanilla Online.
- pickup_pool_sync.lua sorts custom pools after native unlock predicates build
  them. It does not force locked content open.
- token_replacement_sync.lua repairs the chest-to-token replacement race.
- card_replacement_sync.lua, glass_dice_selection.lua, glass_d2.lua and the
  Glass D20 fixes cover already observed card and dice desyncs.

Effective-profile coverage is conditional on both peers logging identical
values in FF_EFFECTIVE_ACHIEVEMENT_PROFILE_ACTIVE. Until the vanilla count,
Fiend Folio count and profile hash match in a real Online test, availability
items below remain verification-pending rather than fully closed.

## Availability covered by the effective profile

### Run pill set

Source: ffscripts/erfly/pickups/ffpillcolors.lua

newGamePillShit checks the vanilla EVERYTHING_IS_TERRIBLE achievement and the
Fiend Folio SALOON achievement. Both now read the vanilla-selected effective
profile. Candidate arrays use fixed ipairs ordering.

Status: covered, pending matching peer profile hashes.

### Soul Shard generation

Source: ffscripts/taiga/pickups/soulShards.lua

Natural replacement, shop replacement and special-room gates use Fiend Folio
achievement objects. Direct Achievement:IsUnlocked checks now read the
effective profile Online.

Status: covered, pending matching peer profile hashes.

### Glass Chest cards and outcomes

Source: ffscripts/erfly/pickups/glasschest.lua

Vanilla and FF outcome predicates now share PersistentGameData. Card checks use
IsCardUnlocked, and Glass Dice checks ultimately use the same registered
FF achievement IDs. Glass Dice selection is separately sorted and seeded by
glass_dice_selection.lua.

Status: covered, pending matching peer profile hashes. The old all-unlocked
RandomChestOutcomes substitution is gone and is no longer required if the
effective profile matches.

### Blood Sack, Trash Bag and 52 Deck

Source: ffscripts/mini/pickups/blood_sack.lua

Vanilla heart checks read PersistentGameData; FF heart and card checks now read
the same effective profile. Candidate tables are fixed arrays and their random
calls are callback-covered or explicitly seeded.

Status: covered, pending matching peer profile hashes.

### Dire Chest heart payout

Source: ffscripts/erfly/pickups/direchest.lua

IMMORAL_HEART:IsUnlocked now reads the effective profile Online, so both peers
choose the same Immoral Heart or fallback branch.

Status: covered, pending matching peer profile hashes.

### Partial coverage

- Medley and Golden Cursed Penny unlock gates now use the effective profile.
  Position generation remains unsafe.
- Engine Chest Golden Battery availability now uses the effective profile.
  Active-slot traversal remains unsafe.

## Critical remaining defects

### Medley Penny respawn

Source: ffscripts/xalum/pickups/medley_penny.lua

The pickup uses Isaac.GetRandomPosition to choose the new sticky-penny
position. This engine RNG API is outside callback_rng.lua.

Required patch: derive the position from the pickup InitSeed or drop RNG
without changing the respawn mechanic.

### Penny That Doubles In Size Every Day

Source: ffscripts/ferrium/items/pickups/thepenny.lua

Collision size and sprite scale use os.time and a locally stored creation
timestamp. Different clocks or second-boundary timing can produce different
entity state.

Required patch: use a deterministic Online age epoch or run-time counter while
preserving the growth mechanic.

## High-risk remaining defects

### Lil' Penny reroll repair

Source: ffscripts/connor/pickups/lil_penny.lua

D20 and several cards remove pickups and recreate them one input callback
later. Exact-position matching, frame-age checks and delayed scheduling make
this sensitive to entity order and callback timing.

Required action: patch after a reproducing log, using a deterministic queued
replacement keyed by InitSeed.

### Engine Chest active slots

Source: ffscripts/ferrium/items/pickups/enginechest.lua

Eligible active items are stored by slot and then traversed with pairs.
Iteration order can change which active item loses charge first.

Required patch: traverse an explicit ordered slot list.

### Spare Eraser drops

Source: ffscripts/catinsurance/pickups/spare_eraser.lua

Drop chance uses GetDropRNG, but spawn velocity uses
EntityPickup.GetRandomPickupVelocity, which is outside callback RNG.

Required patch: derive velocity from the source pickup drop RNG.

### Shared fractional resources and Platinum Credit

Sources:

- ffscripts/connor/pickups/lil_penny.lua
- ffscripts/connor/pickups/platinum_penny.lua
- ffscripts/xalum/pickups/fractional_bombs.lua
- ffscripts/xalum/pickups/fractional_keys.lua
- ffscripts/xalum/pickups/fractional_mana.lua

These systems store run-global fractional values and frequently apply them to
Isaac.GetPlayer rather than the player that collected or owns the resource.
This is primarily a multiplayer ownership defect, not an RNG defect.

Required action: define shared-versus-per-player ownership semantics before
changing behavior.

## Currently low risk or covered

- Firework, Virtuous, Potato and Cursed batteries use absent or seeded gameplay
  RNG.
- Potato Sack and Drug Baggie use GetDropRNG; remaining random calls are
  callback-covered.
- Standard penny variants use each penny's GetDropRNG.
- Token pickup replacement has a dedicated race-condition patch.
- Shop Chest and most Glass, Dire and Engine Chest random vectors are
  callback-covered.
- Copper bomb conversion is callback-covered; sound pitch and smoke randomness
  are visual only.
- Render and HUD callbacks are not gameplay defects unless they mutate
  simulation state.

## Patch order

1. Run an Online profile test and compare vanilla count, Fiend Folio count and
   profile hash between both peers.
2. Patch Medley Penny position and Spare Eraser velocity.
3. Replace the growing penny wall-clock dependency.
4. Order Engine Chest active-slot traversal.
5. Reproduce and harden Lil' Penny replacement.
6. Decide ownership semantics for fractional resources and Platinum Credit.

Each patch must stay in its pickup-specific module and preserve the original
mechanic. No content or reward branch may be disabled to avoid a desync.
## Implemented in IMC 0.4.21

- Medley Penny respawn positions are derived from the pickup seed.
- Growing pennies use a synchronized gameplay-frame age while Online is active.
- Spare Eraser launch velocity is derived from the source pickup seed.
- Engine Chest active-slot traversal is ordered by the Online callback `pairs` adapter.
- Lil' Penny D20 restoration uses an IMC-owned one-frame queue sorted by `InitSeed`; card repairs sort every entity set before replacement.
- Fractional resource payouts resolve the callback owner instead of blindly using `Isaac.GetPlayer()`.

All adapters are Online-only. Offline Fiend Folio behavior remains unchanged.