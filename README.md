# Isaac Multiplayer Compatibility

Requires REPENTOGON and Windows.

## Installation

1. Install REPENTOGON through its official launcher.
2. Close Isaac and REPENTOGON Launcher.
3. Open the Isaac Multiplayer Compatibility mod folder.
4. Run IMC Online Patch.exe.
5. Accept the administrator prompt if Isaac is installed under Program Files.

The EXE automatically:

- finds The Binding of Isaac and the installed REPENTOGON runtime;
- uses the canonical REPENTOGONLauncher directory and recognizes the legacy
  REPERTOGONLauncher spelling for existing profiles;
- creates or updates the IsaacMultiplayerCompatibility launcher profile;
- validates the supported binaries by SHA-256 before writing;
- stores verified original backups in the generated profile;
- installs the self-describing native core and verifies its payload by SHA-256;
- applies the Online patch and writes imc_setup.log.

Run the EXE again after every IMC or REPENTOGON update. Steam updates files but
does not launch installers. Repeated installation is safe.

The installer stores a deterministic SHA-256 of every payload file. When that
payload
changes, the installed old helper first validates and restores the old patch
with its matching backups. Only then is the new payload copied and applied. An
unknown or modified REPENTOGON state cancels the update without overwriting the
installed profile.

## Platform and antivirus notice

The Online patch installer is Windows-only. The Lua compatibility mod may be
portable, but the current REPENTOGON binary patch payload is not distributed
for macOS or Linux.

The installer is currently unsigned and updates verified REPENTOGON binaries,
so heuristic antivirus products may report a false positive. Do not disable
antivirus protection globally. Verify the Workshop source and the published
SHA-256, or build the installer from installer/bootstrap/imc_online_patch_setup.cs
with scripts/build-installer.cmd. Code signing is the only reliable way to
improve reputation-based antivirus handling.

Current IMC Online Patch.exe SHA-256:

    D22B1FC367DD1AB7EA089B0DFBDA474E0283C358BC6F10DE774FF611EDE78858

Advanced command-line actions:

    "IMC Online Patch.exe" status
    "IMC Online Patch.exe" restore

Unknown REPENTOGON builds are rejected and never overwritten.

## Synchronized Online console commands

Gameplay console commands are transported through Isaac's Online channel and
executed by every peer on the same future game frame. The command targets the
same player InitSeed on every client. IMC service packets are hidden from chat
and deduplicated if Steam echoes a sender's own packet.

Local diagnostics such as `imc`, `help`, and `clear` are not broadcast.
Unsafe process/runtime commands (`lua`, `luareset`, `fullrestart`, `restart`,
and `quit`) are blocked Online rather than executed inconsistently.

Use `imc status`; `commands=true` confirms that the native transport signatures
were installed for the current Isaac build.
## Fiend Folio RNG synchronization

During Online sessions, IMC assigns deterministic callback-scoped RNG streams to Fiend Folio handlers. Enemy AI, familiars, collectibles, trinkets, cards, pills, and status effects are isolated without modifying Fiend Folio files. Use `imc rng` to inspect registered callback groups. Audit reports are stored in `docs/FIEND_FOLIO_ENEMY_RNG_AUDIT.md` and `docs/FIEND_FOLIO_ITEM_RNG_AUDIT.md`.

## Native callback core

IMC 0.5 moves callback context, entity identity extraction, and hot-path profiling into a Win32 REPENTOGON extension. Compatibility policy remains in Lua. The native core uses a non-mutating audit mode offline and deterministic routing Online, and exposes its version, unique build ID, and ABI through both Lua and PE metadata. See `docs/NATIVE_ARCHITECTURE.md`.

## Solo RNG audit

The temporary offline audit is enabled by default in development builds. It records Fiend Folio callback/RNG coverage without replacing solo RNG and temporarily reports Fiend Folio content as unlocked without modifying Fiend Folio save data.

Commands:

    imc audit status
    imc audit dump
    imc audit reset
    imc audit on
    imc audit off

Audit data is checkpointed through IMC SaveData on every room transition.

## Changelog

### 0.4.20
- Replaces autonomous Online movement for WISP, TINY_FLY, TINY_BUG, WALL_BUG, BEETLE, WORM, and BUTTERFLY with InitSeed-based deterministic trajectories.
- Moves six effect mutations from render callbacks to simulation updates and guards Cacophobia cleanup without removing its renderer.
- Stabilizes numeric, string, and boolean pairs iteration inside every Fiend Folio callback to preserve effect spawn and update order.
### 0.4.19
- Adds Online-only lifecycle diagnostics for native and persistent effects.
- Records effect variant/subtype composition only when it changes, capped at one aggregate entry per 60 frames.
- Keeps unconfirmed native effects observational; WISP remains the only replaced native effect AI.

### 0.4.18
- Replaces native WISP effect AI with deterministic Online-only movement.
- Prevents persistent room fireflies from advancing unsynchronized engine RNG.
- Adds a dedicated Fiend Folio effect synchronization audit.

### 0.4.17
- Uses the vanilla Online effective PersistentGameData profile for Fiend Folio achievement checks.
- Keeps Fiend Folio collectible, trinket, card, and direct achievement availability on the same selected profile.
- Logs vanilla and Fiend Folio unlock counts plus a Fiend Folio profile hash for peer comparison.

### 0.4.16
- Removes Online all-unlocked fallbacks from Fiend Folio custom pickup pools, Golem trinkets, card replacement, and Glass Dice selection.
- Keeps deterministic pool ordering and synchronized RNG without changing which content Fiend Folio considers unlocked.
- Restores Fiend Folio native unlock predicates until a shared Online achievement profile is implemented.

### 0.4.15
- Removes the MCM render-state wrapper that wrote player position and velocity even while the menu was closed.
- Defers MCM navigation synchronization; retains only the previously verified remote-input guard.

### 0.4.14
- Fixes Fiend Folio MC_GET_CARD callback discovery for card selection synchronization.

### 0.4.13
- Keeps Mod Config Menu navigation from mutating player simulation state in Online sessions.
- Synchronizes Fiend Folio card replacement RNG and normalizes mod-card selection across different local unlock states.

### 0.4.12
- Keeps Mod Config Menu usable Online without letting its local visibility state suppress remote-player input callbacks.
- Isolates the compatibility behavior in a dedicated Mod Config Menu patch.

### 0.4.11
- Preserves Fiend Folio's 1% chest Token replacement when a chest entity disappears one frame earlier on one Online peer.
- Keeps the original pickup DropRNG roll and only recovers the callback missed by that peer.
- Removes failed runtime treasure-room placement while retaining the Online reseed-loop guard.

### 0.4.10
- Replaces recursive Treasure Room Start reseeds with deterministic adjacent treasure-room placement through REPENTOGON room APIs.
- Prevents Online match startup from re-entering POST_GAME_STARTED through seed console commands.

### 0.4.9
- Initial deterministic reseed attempt; superseded by 0.4.10 because seed commands re-enter game startup callbacks.
- Adds isolated Buster and Commission movement normalization to prevent floating-point drift between Online peers.

### 0.4.8
- Adds the initial Treasure Room Start startup guard for Online sessions.
- Keeps Treasure Room Start and its single-player behavior isolated from compatibility code.
- Installs launched-entity synchronization before Fiend Folio callback RNG wrappers so NPC render callbacks are intercepted correctly.

### 0.4.7
- Moves Fiend Folio launched-entity physics and landing callbacks out of render callbacks during Online sessions.
- Advances launched NPCs, effects, and pickups exactly once per game tick in deterministic entity order.
- Fixes Devourer landing attacks spawning on only one peer while preserving Fiend Folio's original offline behavior.

### 0.4.6
- Makes StageAPI boss-room selection independent from its unsynchronized local encountered-boss history during Online sessions.
- Chooses every boss encounter from the full valid pool using the room seed while preserving encountered-boss behavior offline.
- Wraps newly registered Fiend Folio callbacks directly instead of rescanning the complete callback registry after every registration.

### 0.4.5
- Normalizes Fiend Folio custom pickup pools in Online sessions.
- Uses canonical ordering and a shared available-content pool for custom item pools, Golem rocks, suit-card pickups, Glass Chest outcomes, Reheated Pizza hearts, Penny Roll rewards, and Golden Popsicle rewards.
- Keeps Fiend Folio's original unlock filtering and pool behavior offline.

### 0.4.4
- Makes Fiend Folio Glass Dice selection deterministic in Online sessions.
- Sorts custom card IDs before weighted selection and removes local achievement state from the Online pool.
- Uses a room-scoped synchronized RNG stream while preserving the original function offline.

### 0.4.3
- Adds deterministic RNG scopes for Fiend Folio callbacks registered through StageAPI.
- Covers room generation, entity-list replacement, custom grid, door, and room-load callbacks without modifying Fiend Folio or StageAPI files.
- Keeps native Isaac callbacks and StageAPI callbacks in separate compatibility modules.

### 0.4.2
- Adds an isolated Treasure Room Start compatibility patch.
- Prevents its `MC_PRE_ENTITY_SPAWN` room probe from calling `Room:GetGridPosition()` while an Online run is still on frame zero and the room grid has not been initialized.
- Does not modify Treasure Room Start or Fiend Folio files.

### 0.4.1
- Gives every Fiend Folio callback handler its own stable RNG identity instead of sharing streams by callback ID, priority, and parameter.
- Extends the audit to collectibles, familiars, trinkets, cards, pills, and status effects.
- Keeps native item and entity RNG objects unchanged unless a future log identifies a specific unsafe handler.

### 0.4.0
- Replaces per-enemy RNG fixes with callback-scoped deterministic streams for every registered Fiend Folio callback during Online sessions.

### 0.3.2
- Splits Online state, RNG management, diagnostics, and individual Fiend Folio fixes into independent modules.

### 0.3.1
- Makes Woodburner and Woodburner Easy movement RNG deterministic in Online sessions without modifying Fiend Folio files.
