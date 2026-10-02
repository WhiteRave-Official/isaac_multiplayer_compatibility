# IMC Native Core

This REPENTOGON zhl extension owns hot callback context, entity identity, and profiling. Gameplay compatibility rules remain in Lua.

Build the Win32 DLL against the SDK revision matching the installed REPENTOGON runtime:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-native.ps1
```

The build generates a unique `IMC_BuildId` from the native version, build channel, Git commit, and UTC configure timestamp. Install `zhlIMC.dll` beside the other zhl DLLs through `IMC Online Patch.exe`; do not copy it into an unrelated REPENTOGON runtime.

See `docs/NATIVE_ARCHITECTURE.md` for ABI and installer guarantees, and
`docs/COMMAND_SYNC_ARCHITECTURE.md` for the native P2P command protocol.
