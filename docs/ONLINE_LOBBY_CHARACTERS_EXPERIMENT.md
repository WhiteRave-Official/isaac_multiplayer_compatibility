# Online lobby characters: isolated experiment

Branch: `experiment/online-lobby-characters`. This branch must not be merged or
shipped until character navigation, rendering, network serialization, and
joining a run have all been tested with the same mod list on two clients.

## Verified on 2026-10-05

- The target is the stock Repentance+ online lobby, not the single-player
  `CharacterMenu` or the local co-op wheel.
- REPENTOGON exposes `CharacterMenu` to Lua but not the online lobby's character
  list. `libzhl/functions/MenuOnlineLobby.zhl` contains an empty type and its
  `UpdateLobby` / `Update` signatures are commented out as broken.
- The active `Repentogon/isaac-ng.exe` is 8,764,368 bytes, SHA-256
  `5452d0c4d8cd05296f16667c5bd56caed58fca2abefcc985ff75d8a7244f37c8`.
  The root game executable is a different build and must not be used for hook
  addresses. These addresses are *not* portable to another executable.
- Lobby portrait rendering calls a character-ID translator at VA `0x923730`.
  A game-start path also calls this translator.
  Its `id >= 18` branch indexes a dynamic table, so the translator itself is
  not limited to the vanilla 18 characters. This does **not** prove that the
  lobby's input navigation, network packets, or run creation accept modded IDs.
- The lobby portrait renderer refers to `Player_Portrait` and
  `Player_Portrait_Random` in `OnlineLobby.anm2` and reads two bytes from a
  player-selection record (`[edi+0x18]`, `[edi+0x19]`) before translation.
- The actual character-step function is at VA `0x8CA960`. It wraps the selected
  menu index at 18 and calls the availability check at VA `0x920A80` using the
  static vanilla table. Its six direct call sites are patched by the
  experimental module. The single game-start availability call at VA
  `0x8C74B9` is patched separately. The original functions are not replaced.
- The lobby-info broadcaster at VA `0x8CB900` puts the selected menu index in
  a byte, so this experiment refuses to exceed 255 character menu entries.

## Opt-in test

- The experiment lives entirely in `native/src/OnlineLobbyCharacters.cpp` and
  is disabled unless process environment variable
  `IMC_EXPERIMENT_LOBBY_CHARACTERS=1` is set before launch, or an empty file
  `Repentogon/imc_online_lobby_characters.test` exists beside the loaded DLL.
- Only the executable with PE timestamp `0x68154d8d`, image size `0x88d000`,
  and the verified call-site bytes is patched. A mismatch logs a refusal and
  leaves regular IMC running.
- Build `zhlIMC`, place this *test build* in the active IMC REPENTOGON profile
  through the normal native-installation process, and launch both clients with
  the same mod list and the opt-in environment variable. Do not distribute it
  as a Workshop release yet.
- Test first in the lobby without starting a run: arrow from the last vanilla
  character to Geburah, verify portrait on both clients, then arrow back.
  Only then test ready/unready and starting a run. Collect `repentogon.log`
  from both clients and desync logs if a run starts.
- To disable immediately, remove the marker (or environment variable) and
  restart. To
  discard the implementation, delete this module plus its CMake entry and
  `ModInit` call, or return to the branch from which this experiment forked.
- The known test DLL is installed in both the active `Repentogon` directory and
  the IMC launcher profile. The stable copies are in
  `build/lobby-character-test/backup`. With the game and launcher closed,
  `scripts/restore-lobby-character-test.ps1` checks hashes and restores both.

## Required before release

1. Confirm in-game that the dynamic ID translator and portrait renderer accept
   the selected modded entry. This is inferred from code, not verified yet.
2. Trace receive-side lobby message validation and run creation on both peers.
   A successful compile is not proof that the network path accepts modded IDs.
3. Check hidden/locked modded characters and tainted variants; this first
   experiment only extends the normal character navigation path.
4. Test vanilla selection, Geburah selection, remote portrait, ready/unready,
   host/client start, reconnect, and mismatched character-mod lists.

Do not substitute a separate IMC overlay or silently remap a modded character
to a vanilla network ID: the requested UX is the stock lobby list and a
partial remap risks desync.
