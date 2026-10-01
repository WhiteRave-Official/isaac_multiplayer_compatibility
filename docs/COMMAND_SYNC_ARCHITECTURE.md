# Command synchronization

IMC console commands never use Isaac's chat UI or chat settings.

## Responsibilities

- `CommandSync.cpp` owns command policy, transactions, scheduling, and execution.
- `EosCommandTransport.cpp` is the only code that knows about EOS. It observes
  Isaac's active P2P session and reserves channel 254 for IMC control packets.
- Lua command handlers implement gameplay behavior and do not perform networking.

## Protocol

1. Origin sends `PREPARE` reliably to every observed remote peer.
2. Each peer stores the command without executing it and returns `ACK`.
3. After every peer acknowledges, origin chooses a future frame and sends `COMMIT`.
4. Origin and peers execute the command on that frame.
5. Failed sends and acknowledgement timeouts send `CANCEL`; local execution is skipped.

## Invariants

- Local execution never happens before every peer prepared the command.
- IMC control packets never reach Isaac's packet decoder.
- User chat settings are never read or modified.
- Gameplay modules never depend on EOS structures or addresses.
