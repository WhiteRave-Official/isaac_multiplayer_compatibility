# Fiend Folio active-item audit

Target: Fiend Folio Reloaded 3.3.2.

## Scope

- 123 active-item entries in `content-repentogon/items.xml`.
- 95 player-facing entries and 28 hidden/internal variants.
- 201 `USE_ITEM` callback registrations across 158 Lua files. This includes global hooks, dependency compatibility and callbacks for vanilla actives.

## Findings

Most active items use the callback `RNG` argument or `GetCollectibleRNG`. Those streams are supplied by the engine and do not need item-specific IMC rewrites.

The recurring multiplayer risks are:

1. Global RNG used while a `USE_ITEM` callback is executing.
2. Work scheduled from an active-item callback after its RNG context has ended.
3. Active effects that continue using global RNG in later update callbacks.

## Implemented coverage

### USE_ITEM category

All Fiend Folio callback categories whose name contains `USE_ITEM` stay under the deterministic Lua scope in online mode. This includes pre-use, use and post-use callbacks. It is deliberately category-based because active-item use is infrequent and does not recreate the previous per-frame callback overhead.

### Deferred work

`FiendFolio.scheduleForUpdate` inherits the active deterministic context. Each scheduled callback receives an isolated child stream, so nested or delayed active effects cannot fall back to the process-local `math.random` state.

### Edge cases

- `Sculpted Pepper`: random room position, enemy targeting chance and statue subtype are derived from the item's callback RNG.
- `War Horn`: familiar roaming positions and soul direction are derived from stable familiar state instead of global RNG.
- `Empty Book / My Story`: DSS input follows the player who used the book instead of hard-coded player zero; offered effects are generated deterministically and the `write!` commit runs in its own deterministic scope.
- `Golem''s Wishlist`: its gameplay-producing DSS confirmation uses the same owner routing and deterministic commit scope.

## Intentionally unchanged

- Mechanics based exclusively on callback RNG or collectible RNG.
- Cosmetic randomness already covered by the general FF callback allowlist.
- Item behavior, rewards, charge rules and Car Battery semantics.
- Hidden active variants; they are covered by callback category rather than by maintaining a fragile hand-written item ID list.

## Residual validation

Runtime startup should report:

```text
FF_ACTIVE_ITEM_SYNC_PATCHED deferred=true protected_callbacks=USE_ITEM
FF_ACTIVE_ITEM_EDGE_PATCHED sculpted_pepper=1 war_horn_movement=1 war_horn_soul=1
FF_ACTIVE_MENU_SYNC_PATCHED routing=true empty_generate=1 empty_commit=1 wishlist_commit=1
FF_CALLBACK_RNG_MODE online=true ... protected=<non-zero> ...
```

The remaining validation is behavioral online testing. Static analysis cannot prove that an engine-owned API has identical internal state on both peers, but all directly visible global RNG entry points in the active-item activation path are now scoped.
