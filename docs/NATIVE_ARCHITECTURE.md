# Native Architecture

IMC uses a hybrid architecture. REPENTOGON loads `zhlIMC.dll`; gameplay-specific compatibility rules remain isolated Lua modules.

## Boundaries

- `native/src/NativeCore.cpp` owns callback invocation context, stable callback hashes, entity identity extraction, and low-overhead profiling.
- `imc/native.lua` is the only Lua adapter for the native ABI.
- `imc/patches/**` owns compatibility policy. Native code must not contain Fiend Folio gameplay rules.
- `installer/profile/imc_patch_helper.cs` validates and installs the native core. It never loads or executes a DLL to identify it.

## Runtime contract

The core exports `ModInit` for REPENTOGON and `IMC_GetBuildId` for runtime diagnostics. Lua receives `IMCNative` ABI 3:

- `WrapCallback(function, identity, discardResult, source)`
- `SetMode(OFF/AUDIT/ONLINE)`
- `MarkRng(kind)`
- `ProfilerSnapshot()`
- `ResetProfiler()`
- `AuditSnapshot()` / `ResetAudit()`
- `ExecuteDueCommands()`

Online console command delivery is isolated from callback/RNG infrastructure.
See `docs/COMMAND_SYNC_ARCHITECTURE.md` for the native P2P transport contract.

`AUDIT` observes solo callbacks and RNG API usage without changing RNG results or calculating entity hashes. `ONLINE` enables deterministic streams and timing; `OFF` is a direct pass-through.

The current Fiend Folio source does not use Lua coroutines. Native callback context is stack-scoped and is not preserved across `coroutine.yield`. Coroutine support must be designed explicitly before a compatibility patch relies on yielded callback context.

## Binary identity

The DLL contains normal `FileVersion` and `ProductVersion` values plus custom UTF-16 `IMC_BuildId` and `IMC_ABI` fields in `StringFileInfo`. The build ID includes the release channel, Git commit, and UTC configure timestamp.

The installer reads `VarFileInfo\\Translation` first and queries the matching string table through `VerQueryValueW`. It verifies the payload with SHA-256 after identity validation. Unknown DLLs are never overwritten. Two pre-VERSIONINFO test hashes are accepted only as a frozen migration bridge and must not be extended for future builds.

## REPENTOGON compatibility

The extension is built against one exact REPENTOGON SDK/runtime line. REPENTOGON-facing includes and hooks stay inside the native adapter. Runtime ABI changes are handled there rather than in gameplay patches.

Current development baseline:

- REPENTOGON runtime: `1.1.3`
- SDK commit: `f6d7ad72dc2e1dcc3281cb7b3b6d9f47fdb181db`
- Architecture: Win32
- Lua: `5.3.3`

## Build

Run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-native.ps1
```

The script treats every external CMake failure as fatal. It must never return an older DLL after a failed configure or build.
