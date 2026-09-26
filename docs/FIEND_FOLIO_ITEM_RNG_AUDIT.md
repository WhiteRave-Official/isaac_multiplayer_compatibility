# Fiend Folio item RNG audit

IMC 0.4.1 extends the Fiend Folio RNG audit to collectibles, familiars, trinkets, cards, pills, and status effects.

## Trigger from the 2026-09-25 logs

The run remained synchronized for two floors. The new desync occurred at frame 19160 shortly after Outlet Baby fired and its Overloaded effect became active. Familiar `3.1089.0` is Plug-in Baby, created by Outlet Baby. The run also contained Toy Piano.

Unlike the earlier Drink Worm failure, the Online global RNG checksum diverged (`f405dc6c` versus `ffb42804`). The entity differences are downstream effects after the RNG split, not a new enemy-AI failure.

## Scope

The item-side scan covered 664 Lua files under item, trinket, card, pill, and status directories. It found:

- 920 `math.random` calls in 188 files.
- 312 `RandomVector` calls in 126 files.
- 13 direct `Random()` calls in 7 files.
- 24 empty `RNG()` constructions in 23 files.
- 210 `GetCollectibleRNG` calls in 125 files.
- 251 `GetTrinketRNG` calls in 144 files.
- 27 `GetCardRNG` calls in 16 files.
- 1 `GetPillRNG` call.
- 151 `GetDropRNG` calls in 74 files.

Native item/entity RNG objects are normally deterministic when their owning entity and callback invocation order match. The dangerous structural issue was cross-handler sharing in IMC 0.4.0.

## Root cause in IMC 0.4.0

IMC wrapped 8,996 Fiend Folio handlers, but stream identity only used callback ID, priority, and parameter. Those fields produced just 257 groups. Unrelated enemy, item, familiar, and status handlers therefore consumed the same deterministic streams. Item effects changed consumption order and contaminated later gameplay decisions.

## Fix in IMC 0.4.1

Each Fiend Folio handler now receives a unique stable identity composed from:

- callback ID;
- its monotonic registration ordinal among Fiend Folio handlers for that callback ID;
- callback priority;
- callback parameter;
- invoking entity type, variant, subtype, and InitSeed.

The ordinal is assigned once when a Fiend Folio handler is wrapped and never recalculated. It ignores callbacks owned by other mods, so unrelated registration, priority insertion, or removal cannot renumber existing Fiend Folio streams. Enemy AI and item effects still use the same compatibility engine, but no longer share RNG state with one another.

## Residual risk

Direct native RNG objects remain intentionally untouched. Replacing every `GetCollectibleRNG`, `GetTrinketRNG`, or `GetDropRNG` result would alter legitimate item state and vanilla-compatible behavior. If a later log shows a native RNG divergence inside one specific handler, it should receive a narrow adapter rather than a global replacement.