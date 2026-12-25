# Isaac Multiplayer Compatibility REPENTOGON profile

This directory is generated automatically by IMC Online Patch.exe.
Users should not copy it into REPENTOGONLauncher manually.

The generated `imc_payload.sha256` manifest records `payload_hash` and
`helper_hash`. The root installer verifies every managed payload file before
starting the native helper and repairs incomplete profile copies automatically.

Files under `backup` contain hash-verified original REPENTOGON binaries. Run
the root installer with the restore action to restore them:

    "IMC Online Patch.exe" restore

The profile also installs the self-describing `zhlIMC` native core. Its
`IMC_BuildId` is read from `VERSIONINFO` without loading the DLL, and its
payload is verified by SHA-256.

The current native patch supports the verified REPENTOGON 1.1.3a and Isaac
J273 binaries. Unknown builds are rejected.
