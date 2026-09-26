# Isaac Multiplayer Compatibility

Requires REPENTOGON and Windows.

When IMC loads through REPENTOGON, it automatically starts a hidden bootstrap. The bootstrap:

- detects launchers installed beside Isaac or manually in another directory;
- creates `IsaacMultiplayerCompatibility` beside `REPENTOGONLauncher.exe`;
- waits until Isaac and the launcher close before modifying their files;
- validates and applies the Online patch for the next launch;
- exits immediately when the verified patch is already installed.

`setup.cmd` remains available as a manual fallback. If a manually installed launcher cannot be found through its process, Steam launch options, or shortcuts, setup opens a file picker.

Unknown REPENTOGON binaries are never modified. Original files are retained in the generated profile for restoration.

## Fiend Folio RNG synchronization

During Online sessions, IMC assigns deterministic callback-scoped RNG streams to Fiend Folio handlers. Enemy AI, familiars, collectibles, trinkets, cards, pills, and status effects are isolated without modifying Fiend Folio files. Use `imc rng` to inspect registered callback groups. Audit reports are stored in `docs/FIEND_FOLIO_ENEMY_RNG_AUDIT.md` and `docs/FIEND_FOLIO_ITEM_RNG_AUDIT.md`.

### 0.3.1
- Makes Woodburner and Woodburner Easy movement RNG deterministic in Online sessions without modifying Fiend Folio files.


### 0.3.2
- Splits Online state, RNG management, diagnostics, and individual Fiend Folio fixes into independent modules.


### 0.4.0
- Replaces per-enemy RNG fixes with callback-scoped deterministic streams for every registered Fiend Folio callback during Online sessions.
### 0.4.1
- Gives every Fiend Folio callback handler its own stable RNG identity instead of sharing streams by callback ID, priority, and parameter.
- Extends the audit to collectibles, familiars, trinkets, cards, pills, and status effects.
- Keeps native item and entity RNG objects unchanged unless a future log identifies a specific unsafe handler.
### 0.4.2
- Adds an isolated Treasure Room Start compatibility patch.
- Prevents its `MC_PRE_ENTITY_SPAWN` room probe from calling `Room:GetGridPosition()` while an Online run is still on frame zero and the room grid has not been initialized.
- Does not modify Treasure Room Start or Fiend Folio files.

### 0.4.3
- Adds deterministic RNG scopes for Fiend Folio callbacks registered through StageAPI.
- Covers room generation, entity-list replacement, custom grid, door, and room-load callbacks without modifying Fiend Folio or StageAPI files.
- Keeps native Isaac callbacks and StageAPI callbacks in separate compatibility modules.

### 0.4.4
- Makes Fiend Folio Glass Dice selection deterministic in Online sessions.
- Sorts custom card IDs before weighted selection and removes local achievement state from the Online pool.
- Uses a room-scoped synchronized RNG stream while preserving the original function offline.
### 0.4.5
- Normalizes Fiend Folio custom pickup pools in Online sessions.
- Uses canonical ordering and a shared available-content pool for custom item pools, Golem rocks, suit-card pickups, Glass Chest outcomes, Reheated Pizza hearts, Penny Roll rewards, and Golden Popsicle rewards.
- Keeps Fiend Folio's original unlock filtering and pool behavior offline.
### 0.4.6
- Makes StageAPI boss-room selection independent from its unsynchronized local encountered-boss history during Online sessions.
- Chooses every boss encounter from the full valid pool using the room seed while preserving encountered-boss behavior offline.
- Wraps newly registered Fiend Folio callbacks directly instead of rescanning the complete callback registry after every registration.

### 0.4.7
- Moves Fiend Folio launched-entity physics and landing callbacks out of render callbacks during Online sessions.
- Advances launched NPCs, effects, and pickups exactly once per game tick in deterministic entity order.
- Fixes Devourer landing attacks spawning on only one peer while preserving Fiend Folio's original offline behavior.
### 0.4.8
- Adds the initial Treasure Room Start startup guard for Online sessions.
- Keeps Treasure Room Start and its single-player behavior isolated from compatibility code.
- Installs launched-entity synchronization before Fiend Folio callback RNG wrappers so NPC render callbacks are intercepted correctly.

### 0.4.9
- Initial deterministic reseed attempt; superseded by 0.4.10 because seed commands re-enter game startup callbacks.
- Adds isolated Buster and Commission movement normalization to prevent floating-point drift between Online peers.

### 0.4.10
- Replaces recursive Treasure Room Start reseeds with deterministic adjacent treasure-room placement through REPENTOGON room APIs.
- Prevents Online match startup from re-entering POST_GAME_STARTED through seed console commands.
### 0.4.11
- Preserves Fiend Folio's 1% chest Token replacement when a chest entity disappears one frame earlier on one Online peer.
- Keeps the original pickup DropRNG roll and only recovers the callback missed by that peer.
- Removes failed runtime treasure-room placement while retaining the Online reseed-loop guard.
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

