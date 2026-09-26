# Isaac Multiplayer Compatibility - REPENTOGON profile

Close Isaac and REPENTOGON Launcher, then double-click:

    enable_multiplayer_patch.cmd

The script automatically finds The Binding of Isaac through the profile location or Steam library folders. If detection fails, it opens a folder picker.

An explicit path is still supported:

    enable_multiplayer_patch.cmd "D:\SteamLibrary\steamapps\common\The Binding of Isaac Rebirth"

The patch supports the verified REPENTOGON 1.1.3 / Isaac J273 build. Validated originals are kept under backup.

Run restore_repentogon.cmd "PATH_TO_ISAAC" to restore the original files. Unknown builds are rejected.