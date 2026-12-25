# IMC Online Patch installation

## Requirements

- Windows 10 or Windows 11
- The Binding of Isaac: Repentance+
- REPENTOGON installed through its official launcher
- Isaac Multiplayer Compatibility enabled in the game

## Installation

1. Subscribe to Isaac Multiplayer Compatibility.
2. Install and run REPENTOGON once through its official launcher.
3. Close Isaac and REPENTOGON Launcher.
4. Open the IMC Workshop mod directory.
5. Run IMC Online Patch.exe.
6. Accept the administrator prompt only if the game directory requires it.
7. Start Isaac through the REPENTOGON profile named
   IsaacMultiplayerCompatibility.

Run IMC Online Patch.exe again after every IMC or REPENTOGON update. Steam
updates the Workshop directory but cannot run the installer automatically.

The installer searches every Steam library listed in libraryfolders.vdf,
creates or updates the launcher profile, verifies supported binaries by
SHA-256, and keeps verified backups. If its patch payload changed, the old
installed helper restores the previous patch before the new helper is applied.
The generated manifest stores payload_hash and helper_hash. The complete payload
is verified after copying before the native helper may run.
On the supported REPENTOGON build, the installer also enables the experimental
stock-lobby modded-character selector. `restore` removes its marker and native
DLL together with the existing Online patch.

## Antivirus notice

The installer is currently unsigned and modifies verified REPENTOGON binaries.
This behavior may trigger heuristic antivirus warnings. Do not disable
antivirus protection globally. Verify the published SHA-256 or build the EXE
from the included C# source.

Current IMC Online Patch.exe SHA-256:

    D22B1FC367DD1AB7EA089B0DFBDA474E0283C358BC6F10DE774FF611EDE78858

## Recovery

From a command prompt in the mod directory:

    "IMC Online Patch.exe" status
    "IMC Online Patch.exe" restore

Unknown or externally modified REPENTOGON builds are rejected without being
overwritten. Diagnostic output is written to imc_setup.log in the generated
launcher profile.
