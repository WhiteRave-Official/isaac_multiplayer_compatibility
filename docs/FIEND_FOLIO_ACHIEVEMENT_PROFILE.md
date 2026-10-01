# Fiend Folio Online achievement profile

Online synchronization does not use an all-unlocked or all-locked fallback.

Development-only solo RNG audit temporarily reports Fiend Folio unlocks as available so test runs can exercise the complete content pool. It does not mutate Fiend Folio save data and never applies Online.

Fiend Folio has two achievement stores:

- `FiendFolio.savedata.achievements` is the gameplay source of truth;
- REPENTOGON `PersistentGameData` entries named `FF_<ID>` are a local mirror used by the secrets menu and unlockable-character UI.

The mirror is not part of the effective Online save profile. Using it for gameplay made peers with the same selected vanilla profile retain different Fiend Folio unlock sets.

During Online play IMC now:

- reads Fiend Folio unlocks from the `savedata` loaded for the selected save slot;
- redirects direct `Achievement:IsUnlocked` checks to that profile;
- redirects Fiend Folio collectible, trinket and card availability helpers to the same profile;
- keeps vanilla achievement checks on the game's selected `PersistentGameData`;
- never copies, unlocks, locks or otherwise mutates either player's persistent profile.

Outside Online play every wrapped function delegates to Fiend Folio's original implementation.

At activation IMC logs `FF_EFFECTIVE_ACHIEVEMENT_PROFILE_ACTIVE` with:

- `source=fiendfolio_savedata`;
- the vanilla unlock count;
- the effective Fiend Folio unlock count and hash;
- the local REPENTOGON mirror count and hash for diagnostics only.

The `ff` count and `hash` must match between peers. The `mirror` values may differ and do not affect gameplay. A mismatch in the effective values means the engine did not expose the same selected mod savedata to both peers and requires a transport-level fallback.
