# Fiend Folio RNG audit

Generated for IMC 0.3.0.

## Static results

- Lua files scanned: 1925
- RNG constructors: 256
- Empty RNG constructors: 235
- Explicit SetSeed calls: 178
- Constructor assignments seeded within 10 lines: 106
- Module-scope RNG assignments: 128
- Module-scope RNG objects with no SetSeed anywhere in their file: 108
- math.random calls: 4099
- RandomVector calls: 1141

The full module-scope suspect list is in `fiend_folio_rng_suspects.csv`.

## Runtime coverage

- REPENTOGON Online Stub covers math.random, Random, and RandomVector.
- IMC seeds pre-existing RNG userdata captured by Fiend Folio exported functions and registered callbacks.
- IMC scans direct RNG values on the FiendFolio table and one-level RNG values in function upvalue tables.
- IMC replaces future empty RNG() construction during online play with a deterministic source/frame/call-site seed.
- Explicitly supplied or explicitly seeded RNG streams retain their original behavior.

## Remaining non-RNG desync classes

- Local input APIs such as GetAimDirection.
- Local/remote player selection and target selection.
- Unordered table iteration when order affects gameplay.
- Client-only callbacks that mutate gameplay state.
- RNG userdata hidden exclusively in private tables that are not reachable from callbacks, exported functions, or the FiendFolio table.
