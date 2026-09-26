# Fiend Folio StageAPI RNG compatibility

## Desync signature

The Online desync occurred on frame 4731 while StageAPI loaded the first visit to
`Sunil_B - Worth it I'd say.17364` from the Special room set.

The room choice was already generated deterministically at floor creation. The split
happened during runtime room loading: one peer had loaded the StageAPI pickups and
effects while the other peer still reported the previous room. Both the entity
checksum and the global RNG checksum differed on that frame.

## Patch boundary

`imc/patches/fiend_folio/stageapi_rng.lua` owns only Fiend Folio handlers registered
through `StageAPI.AddCallback`. Native Isaac callbacks remain owned by
`callback_rng.lua`.

The patch:

- wraps existing StageAPI records whose `ModID` is `FiendFolio`;
- hooks future Fiend Folio StageAPI registrations;
- gives each callback record and stable argument identity a deterministic stream;
- scopes `math.random`, `math.randomseed`, `Random`, `RandomVector`, and
  unseeded `RNG()` construction to that stream;
- restores every original global after the callback, including error paths;
- resets stream state at run and room boundaries.

Fiend Folio currently contains 166 static StageAPI callback registrations. The
runtime log confirms the exact number loaded by the active mod version:

```text
[IMC] FF_STAGEAPI_RNG_PATCHED handlers=<count> callback_ids=<count> new=<count>
```

## Retest

Retest a first visit to a Fiend Folio Special/Curse room. If a desync remains, keep
both clients' complete logs: a remaining split would be in StageAPI's own room-load
state machine rather than Fiend Folio callback RNG.