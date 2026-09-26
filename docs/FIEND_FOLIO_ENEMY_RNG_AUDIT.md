# Fiend Folio enemy RNG audit

IMC 0.4.0 audited Lua files under `ffscripts` that participate in enemy and boss behavior.

## Scope

- 572 combat-related Lua files contain at least one legacy or unseeded RNG call.
- 2,306 calls to `math.random`.
- 527 calls to `RandomVector`.
- 568 calls to empty `RNG()`.
- 3,401 potentially unsafe RNG call sites in combat files.

Across all Fiend Folio scripts there are approximately 3,442 `math.random` calls, 1,083 `RandomVector` calls, and 971 empty `RNG()` calls.

## Root cause

Fiend Folio uses shared Lua RNG sources throughout monolithic family dispatchers such as `check666` and `runErflyAI`. Lua RNG state is not represented by the Online global RNG checksum. A different number or order of cosmetic calls can therefore change later gameplay decisions, timers, target selection, movement, and entity spawning while the reported global RNG checksum remains identical.

## Compatibility strategy

IMC wraps every registered callback owned by `FiendFolio`. Each callback invocation receives a persistent deterministic stream isolated by callback ID, the handler's Fiend Folio-local ordinal, priority, parameter, and the first entity argument's `Type`, `Variant`, `SubType`, and `InitSeed`. The stream is reset between rooms. While that callback runs, IMC supplies deterministic implementations of:

- `math.random`
- `math.randomseed`
- `RandomVector`
- `Random`
- empty `RNG()` construction performed inside callbacks

Globals are restored after every callback, including error paths. Other mods and offline play retain their original RNG behavior.

## Trigger from the 2026-09-25 logs

The desync occurred at frame 6822 in `Vermin - Weaver - Weave Wince`. Entity `666.100.0` is Drink Worm. The clients had the same global RNG checksum (`18ede09b`) but different Drink Worm entity seeds, which is consistent with Fiend Folio's independent Lua RNG affecting AI timing and subsequent entity order.

## Residual risk

Fiend Folio creates 124 empty RNG objects at file scope before IMC is loaded. Their default state is identical on both clients, but they remain shared by every callback closing over the same object. Callback-scoped global RNG calls are now isolated; these pre-existing userdata streams remain part of the next multiplayer audit if another desync points to one of their owners.

