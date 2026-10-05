#include "OnlineLobbyCharacters.h"

#include "IsaacRepentance.h"
#include <Windows.h>
#include <array>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <string>

namespace imc::lobby {
namespace {
// All RVAs below belong only to the active REPENTOGON isaac-ng.exe SHA-256
// 5452d0c4d8cd05296f16667c5bd56caed58fca2abefcc985ff75d8a7244f37c8.
constexpr DWORD kImageTimestamp = 0x68154d8d;
constexpr DWORD kImageSize = 0x88d000;
constexpr uintptr_t kNavigationRva = 0x4ca960;
constexpr uintptr_t kAvailabilityRva = 0x523710;
constexpr uintptr_t kFindRecordRva = 0x4cc080;
constexpr uintptr_t kSelectedTypeRva = 0x61fca0;
constexpr uintptr_t kSelectedTypeOwnerRva = 0x7e7458;
constexpr uintptr_t kRefreshRva = 0x4cab70;
constexpr uintptr_t kBroadcastRva = 0x4cb900;
constexpr std::array<uintptr_t, 6> kNavigationCalls = {
    0x4c7440, 0x4c7474, 0x4c74c8, 0x4c8f9c, 0x4c8fc7, 0x4c9018
};
constexpr uintptr_t kAvailabilityCall = 0x4c74b9;
constexpr size_t kSelectedIndexOffset = 0x18;
constexpr size_t kTaintedOffset = 0x19;

using NavigateFn = void(__thiscall*)(void*, int, bool);
using AvailableFn = bool(__fastcall*)(int, int);
using FindRecordFn = void*(__thiscall*)(void*, void*);
using SelectedTypeFn = int(__thiscall*)(void*, void*);
using RefreshFn = void(__thiscall*)(void*, int);
using BroadcastFn = void(__stdcall*)(void*);

uintptr_t imageBase = 0;

void log(const char* message) {
    KAGE::SafeLogMessage(0, message);
}

template <typename T> T gameFunction(uintptr_t rva) {
    return reinterpret_cast<T>(imageBase + rva);
}

bool availableModded(int index, bool tainted) {
    if (index < 18) return false;
    const size_t mapIndex = static_cast<size_t>(index - 18);
    if (mapIndex >= g_ModCharacterMap.size()) return false;
    const int playerType = tainted ? g_ModCharacterMap[mapIndex].tainted
                                   : g_ModCharacterMap[mapIndex].normal;
    if (playerType < 0 || !g_Manager) return false;
    auto* config = g_Manager->GetEntityConfig()->GetPlayer(playerType);
    if (!config || config->_hidden) return false;
    if (config->_achievement > 0
        && !g_Manager->GetPersistentGameData()->Unlocked(config->_achievement)) {
        return false;
    }
    return true;
}

bool __fastcall availableHook(int tainted, int index) {
    // The game writes only CL before this call; upper ECX bits are unspecified.
    if (index >= 18) return availableModded(index, (tainted & 0xff) != 0);
    return gameFunction<AvailableFn>(kAvailabilityRva)(tainted, index);
}

void* localRecord(void* menu) {
    auto* bytes = static_cast<uint8_t*>(menu);
    return gameFunction<FindRecordFn>(kFindRecordRva)(bytes + 0x694, bytes + 0x6a0);
}

void notifySelection(void* menu, void* record) {
    const int selected = gameFunction<SelectedTypeFn>(kSelectedTypeRva)(
        reinterpret_cast<void*>(imageBase + kSelectedTypeOwnerRva), record);
    gameFunction<RefreshFn>(kRefreshRva)(menu, selected);
    gameFunction<BroadcastFn>(kBroadcastRva)(record);
}

void __fastcall navigateHook(void* menu, void*, int direction, bool notify) {
    auto* record = static_cast<uint8_t*>(localRecord(menu));
    if (!record || g_ModCharacterMap.empty()) {
        gameFunction<NavigateFn>(kNavigationRva)(menu, direction, notify);
        return;
    }

    const int current = record[kSelectedIndexOffset];
    const int total = 18 + static_cast<int>(g_ModCharacterMap.size());
    if (total > 255 || (direction != -1 && direction != 1)
        || (current < 18 && !(current == 17 && direction == 1)
            && !(current == 0 && direction == -1))) {
        // Keep vanilla handling, including the tainted-menu action.
        if (current < 18) gameFunction<NavigateFn>(kNavigationRva)(menu, direction, notify);
        return;
    }

    int next = current;
    for (int attempt = 0; attempt < total; ++attempt) {
        next = (next + direction + total) % total;
        if (next < 18 || availableModded(next, false)) break;
    }
    if (next == current) return;
    record[kSelectedIndexOffset] = static_cast<uint8_t>(next);
    record[kTaintedOffset] = 0;
    if (next >= 18) {
        char message[96];
        std::snprintf(message, sizeof(message),
                      "[IMC] Online lobby character experiment selected menu_id=%d\n", next);
        log(message);
    }
    if (notify) notifySelection(menu, record);
}

bool matchesCall(uintptr_t address, uintptr_t target) {
    auto* bytes = reinterpret_cast<const uint8_t*>(address);
    if (bytes[0] != 0xe8) return false;
    int32_t displacement;
    std::memcpy(&displacement, bytes + 1, sizeof(displacement));
    return address + 5 + displacement == target;
}

bool writeCall(uintptr_t address, uintptr_t target) {
    DWORD oldProtection;
    if (!VirtualProtect(reinterpret_cast<void*>(address), 5,
                        PAGE_EXECUTE_READWRITE, &oldProtection)) return false;
    const int32_t displacement = static_cast<int32_t>(target - address - 5);
    auto* bytes = reinterpret_cast<uint8_t*>(address);
    bytes[0] = 0xe8;
    std::memcpy(bytes + 1, &displacement, sizeof(displacement));
    FlushInstructionCache(GetCurrentProcess(), bytes, 5);
    DWORD ignored;
    VirtualProtect(bytes, 5, oldProtection, &ignored);
    return true;
}

bool supportedImage() {
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(imageBase);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS*>(imageBase + dos->e_lfanew);
    return nt->Signature == IMAGE_NT_SIGNATURE
        && nt->FileHeader.TimeDateStamp == kImageTimestamp
        && nt->OptionalHeader.SizeOfImage == kImageSize;
}

bool experimentRequested() {
    char enabled[2] = {};
    if (GetEnvironmentVariableA("IMC_EXPERIMENT_LOBBY_CHARACTERS", enabled,
                                sizeof(enabled)) == 1 && enabled[0] == '1') return true;

    HMODULE module = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
                               | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(&InstallExperiment), &module)) return false;
    wchar_t path[MAX_PATH] = {};
    const DWORD length = GetModuleFileNameW(module, path, MAX_PATH);
    if (!length || length >= MAX_PATH) return false;
    wchar_t* separator = wcsrchr(path, L'\\');
    if (!separator) return false;
    *(separator + 1) = L'\0';
    const wchar_t marker[] = L"imc_online_lobby_characters.test";
    if (wcslen(path) + wcslen(marker) >= MAX_PATH) return false;
    wcscat_s(path, marker);
    const DWORD attributes = GetFileAttributesW(path);
    return attributes != INVALID_FILE_ATTRIBUTES && !(attributes & FILE_ATTRIBUTE_DIRECTORY);
}
} // namespace

void InstallExperiment() {
    if (!experimentRequested()) return;

    imageBase = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    if (!supportedImage()) {
        log("[IMC] Online lobby character experiment disabled: unsupported game executable\n");
        return;
    }
    for (const uintptr_t rva : kNavigationCalls) {
        if (!matchesCall(imageBase + rva, imageBase + kNavigationRva)) {
            log("[IMC] Online lobby character experiment disabled: navigation signature mismatch\n");
            return;
        }
    }
    if (!matchesCall(imageBase + kAvailabilityCall, imageBase + kAvailabilityRva)) {
        log("[IMC] Online lobby character experiment disabled: availability signature mismatch\n");
        return;
    }

    // Patch only call sites, leaving the game's original functions untouched.
    size_t patched = 0;
    for (const uintptr_t rva : kNavigationCalls) {
        if (!writeCall(imageBase + rva, reinterpret_cast<uintptr_t>(&navigateHook))) {
            for (size_t i = 0; i < patched; ++i)
                writeCall(imageBase + kNavigationCalls[i], imageBase + kNavigationRva);
            log("[IMC] Online lobby character experiment disabled: could not patch navigation\n");
            return;
        }
        ++patched;
    }
    if (!writeCall(imageBase + kAvailabilityCall,
                   reinterpret_cast<uintptr_t>(&availableHook))) {
        for (const uintptr_t rva : kNavigationCalls)
            writeCall(imageBase + rva, imageBase + kNavigationRva);
        log("[IMC] Online lobby character experiment disabled: could not patch availability\n");
        return;
    }
    log("[IMC] Online lobby character experiment enabled\n");
}
} // namespace imc::lobby
