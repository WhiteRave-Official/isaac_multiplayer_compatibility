# Treasure Room Start compatibility

## Crash

At the start of an Online run, Fiend Folio handles `MC_PRE_LEVEL_INIT` and clears its `FF_LEVEL` innate item group. The clear operation can trigger `MC_PRE_ENTITY_SPAWN` while the network room still has a zero-sized grid.

Treasure Room Start bundles IsaacScriptCommon's `POST_NEW_ROOM_EARLY` implementation. Its pre-spawn callback probes the room by spawning a temporary wall. That reaches `Room:GetGridPosition()` while `Room:GetGridWidth()` is zero and causes native integer division by zero (`0xc0000094`). Lua `xpcall` cannot catch this native exception.

## Guard

IMC wraps only `MC_PRE_ENTITY_SPAWN` callbacks owned by the `Treasure Room Start` ModReference. The original callback is skipped only when all conditions are true:

- game frame is zero;
- at least two players exist;
- room grid width or size is zero.

Once the room grid exists, the original callback runs unchanged. Source files belonging to Treasure Room Start and Fiend Folio are not modified.