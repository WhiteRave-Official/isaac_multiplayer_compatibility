# Command synchronization

IMC console commands never use Isaac's chat UI or chat settings.

## Runtime backend

The REPENTOGON J273 profile does not expose EOS. Its installer removes
`EOSSDK-Win32-Shipping.dll`, and the patched executable uses
`SteamNetworking006`. Command synchronization must therefore use the active
Steam P2P session. Do not reintroduce an EOS transport unless the
REPENTOGON runtime itself moves to an executable that loads and authenticates
EOS.

## Responsibilities

- `CommandSync.cpp` owns command policy, transactions, scheduling, and execution.
- `SteamCommandTransport.cpp` is the only code that knows about Steam P2P. It
  reads the active Steam lobby roster and uses `SteamNetworking006` on
  a dedicated channel for IMC control packets. It does not detour game traffic.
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
- Gameplay modules never depend on Steam networking structures or addresses.
