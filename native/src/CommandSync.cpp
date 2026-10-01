#include "CommandSync.h"
#include "ASMPatcher.hpp"
#include "HookSystem.h"
#include "IsaacRepentance.h"
#include "Log.h"
#include "SigScan.h"
#include "libzhl.h"
#include "lua.hpp"
#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <deque>
#include <cstring>
#include <sstream>
#include <string>
#include <unordered_set>
#include <windows.h>

namespace {
constexpr int COMMAND_DELAY_FRAMES = 120;
constexpr const char* COMMAND_PREFIX = "IMC_CMD_1|";
constexpr size_t COMMAND_PREFIX_LENGTH = 10;

struct SyncedCommand {
    int targetFrame = 0;
    uint32_t targetPlayerSeed = 0;
    std::string packetId;
    std::string command;
};

using BroadcastChatFn = void(__stdcall*)(std::string*);
BroadcastChatFn broadcastChat = nullptr;
std::deque<SyncedCommand> commandQueue;
std::unordered_set<std::string> knownCommandPackets;
uint32_t commandSequence = 0;
uint32_t incomingContextHits = 0;
bool executingSyncedCommand = false;
bool onlineMode = false;
bool transportReady = false;
bool chatOptionCaptured = false;
bool savedChatEnabled = false;

void enableChatTransport() {
    if (!onlineMode || !g_Manager) return;
    OptionsConfig* options = g_Manager->GetOptions();
    if (!options) return;
    if (!chatOptionCaptured) {
        savedChatEnabled = options->_onlineChatEnabled;
        chatOptionCaptured = true;
        ZHL::Log("[IMC] COMMAND_CHAT_OPTION captured=%d forced=1\n", savedChatEnabled ? 1 : 0);
    }
    options->_onlineChatEnabled = true;
}

void restoreChatOption() {
    if (!chatOptionCaptured) return;
    if (g_Manager && g_Manager->GetOptions()) {
        g_Manager->GetOptions()->_onlineChatEnabled = savedChatEnabled;
    }
    ZHL::Log("[IMC] COMMAND_CHAT_OPTION restored=%d\n", savedChatEnabled ? 1 : 0);
    chatOptionCaptured = false;
}

std::string firstWord(const std::string& input) {
    const size_t start = input.find_first_not_of(" \t\r\n");
    if (start == std::string::npos) return {};
    const size_t end = input.find_first_of(" \t\r\n", start);
    std::string word = input.substr(start, end - start);
    std::transform(word.begin(), word.end(), word.begin(),
        [](unsigned char value) { return static_cast<char>(std::tolower(value)); });
    return word;
}

bool isLocalCommand(const std::string& command) {
    const std::string name = firstWord(command);
    return name.empty() || name == "imc" || name == "help" || name == "clear" ||
        name == "history" || name == "listmods" || name == "luamod";
}

bool isForbiddenCommand(const std::string& command) {
    const std::string name = firstWord(command);
    return name == "lua" || name == "luareset" || name == "fullrestart" ||
        name == "restart" || name == "quit";
}

std::string hexEncode(const std::string& value) {
    static constexpr char HEX[] = "0123456789ABCDEF";
    std::string encoded;
    encoded.reserve(value.size() * 2);
    for (unsigned char byte : value) {
        encoded.push_back(HEX[byte >> 4]);
        encoded.push_back(HEX[byte & 0x0f]);
    }
    return encoded;
}

int hexDigit(char value) {
    if (value >= '0' && value <= '9') return value - '0';
    if (value >= 'a' && value <= 'f') return value - 'a' + 10;
    if (value >= 'A' && value <= 'F') return value - 'A' + 10;
    return -1;
}

bool hexDecode(const std::string& value, std::string& decoded) {
    if ((value.size() & 1) != 0) return false;
    decoded.clear();
    decoded.reserve(value.size() / 2);
    for (size_t index = 0; index < value.size(); index += 2) {
        const int high = hexDigit(value[index]);
        const int low = hexDigit(value[index + 1]);
        if (high < 0 || low < 0) return false;
        decoded.push_back(static_cast<char>((high << 4) | low));
    }
    return true;
}

bool parseUnsigned(const std::string& value, uint32_t& result) {
    if (value.empty()) return false;
    char* end = nullptr;
    const unsigned long parsed = std::strtoul(value.c_str(), &end, 10);
    if (!end || *end != '\0') return false;
    result = static_cast<uint32_t>(parsed);
    return true;
}

bool parsePacket(const std::string& packet, SyncedCommand& result) {
    if (packet.rfind(COMMAND_PREFIX, 0) != 0) return false;
    const size_t frameEnd = packet.find('|', COMMAND_PREFIX_LENGTH);
    const size_t seedEnd = frameEnd == std::string::npos ? std::string::npos : packet.find('|', frameEnd + 1);
    const size_t idEnd = seedEnd == std::string::npos ? std::string::npos : packet.find('|', seedEnd + 1);
    if (frameEnd == std::string::npos || seedEnd == std::string::npos || idEnd == std::string::npos) return false;

    uint32_t frame = 0;
    uint32_t seed = 0;
    if (!parseUnsigned(packet.substr(COMMAND_PREFIX_LENGTH, frameEnd - COMMAND_PREFIX_LENGTH), frame) ||
        !parseUnsigned(packet.substr(frameEnd + 1, seedEnd - frameEnd - 1), seed)) return false;

    std::string command;
    if (!hexDecode(packet.substr(idEnd + 1), command) || command.empty()) return false;
    result.targetFrame = static_cast<int>(frame);
    result.targetPlayerSeed = seed;
    result.packetId = packet.substr(0, idEnd);
    result.command = std::move(command);
    return true;
}

void enqueuePacket(const std::string& packet, const char* source) {
    SyncedCommand command;
    if (!parsePacket(packet, command)) return;
    if (!knownCommandPackets.insert(command.packetId).second) return;
    const auto position = std::upper_bound(commandQueue.begin(), commandQueue.end(), command.targetFrame,
        [](int frame, const SyncedCommand& queued) { return frame < queued.targetFrame; });
    ZHL::Log("[IMC] COMMAND_RECEIVED source=%s target=%d command=%s\n",
        source, command.targetFrame, command.command.c_str());
    commandQueue.insert(position, std::move(command));
}

Entity_Player* findPlayer(uint32_t initSeed) {
    if (!g_Game) return nullptr;
    for (int index = 0; index < g_Game->GetNumPlayers(); ++index) {
        Entity_Player* player = g_Game->GetPlayer(static_cast<unsigned int>(index));
        if (player && player->_initSeed == initSeed) return player;
    }
    return g_Game->GetNumPlayers() > 0 ? g_Game->GetPlayer(0) : nullptr;
}

bool broadcastCommand(const std::string& command, Entity_Player* player) {
    if (!g_Game || !broadcastChat) return false;
    const uint32_t playerSeed = player ? player->_initSeed : 0;
    const uint32_t targetFrame = static_cast<uint32_t>(g_Game->_frameCount + COMMAND_DELAY_FRAMES);
    std::ostringstream id;
    id << COMMAND_PREFIX << targetFrame << '|' << playerSeed << '|' << playerSeed << '-' << ++commandSequence;
    const std::string packet = id.str() + '|' + hexEncode(command);
    enqueuePacket(packet, "local");
    std::string outgoing = packet;
    broadcastChat(&outgoing);
    ZHL::Log("[IMC] COMMAND_BROADCAST target=%u player_seed=%u command=%s\n",
        targetFrame, playerSeed, command.c_str());
    return true;
}

bool isReadable(const void* address, size_t length) {
    if (!address || length == 0) return false;
    MEMORY_BASIC_INFORMATION info{};
    if (VirtualQuery(address, &info, sizeof(info)) != sizeof(info) || info.State != MEM_COMMIT) return false;
    constexpr DWORD unreadable = PAGE_NOACCESS | PAGE_GUARD;
    if ((info.Protect & unreadable) != 0) return false;
    const auto start = reinterpret_cast<uintptr_t>(address);
    const auto end = reinterpret_cast<uintptr_t>(info.BaseAddress) + info.RegionSize;
    return start <= end && length <= end - start;
}

const char* findPacketText(const void* address, size_t length) {
    if (!isReadable(address, length)) return nullptr;
    const auto* bytes = static_cast<const char*>(address);
    for (size_t offset = 0; offset + COMMAND_PREFIX_LENGTH <= length; ++offset) {
        if (std::memcmp(bytes + offset, COMMAND_PREFIX, COMMAND_PREFIX_LENGTH) == 0) {
            return bytes + offset;
        }
    }
    return nullptr;
}

bool capturePacketAt(const void* address) {
    constexpr size_t SEARCH_BYTES = 512;
    const char* packet = findPacketText(address, SEARCH_BYTES);
    if (!packet) return false;

    size_t length = 0;
    while (length < SEARCH_BYTES && isReadable(packet + length, 1) && packet[length] != '\0') ++length;
    if (length == SEARCH_BYTES) return false;
    enqueuePacket(std::string(packet, length), "chat");
    return true;
}

bool capturePacketNear(uintptr_t address) {
    if (capturePacketAt(reinterpret_cast<const void*>(address))) return true;
    if (!isReadable(reinterpret_cast<const void*>(address), 64)) return false;

    // Incoming chat owns the message as an std::string-like object. Depending
    // on SSO, the text is either inline or behind one of its first pointers.
    for (size_t offset = 0; offset < 64; offset += sizeof(uintptr_t)) {
        const uintptr_t candidate = *reinterpret_cast<const uintptr_t*>(address + offset);
        if (capturePacketAt(reinterpret_cast<const void*>(candidate))) return true;
    }
    return false;
}

struct PushadContext {
    uintptr_t edi;
    uintptr_t esi;
    uintptr_t ebp;
    uintptr_t originalEsp;
    uintptr_t ebx;
    uintptr_t edx;
    uintptr_t ecx;
    uintptr_t eax;
};

void __cdecl inspectIncomingChat(const PushadContext* context) {
    if (!context) return;
    const uint32_t hit = ++incomingContextHits;
    const uintptr_t registers[] = {
        context->eax, context->ecx, context->edx, context->ebx,
        context->ebp, context->esi, context->edi
    };
    for (uintptr_t value : registers) {
        if (capturePacketNear(value)) return;
    }

    const uintptr_t stackStart = context->originalEsp > 256 ? context->originalEsp - 256 : 0;
    if (!isReadable(reinterpret_cast<const void*>(stackStart), 512)) return;
    if (capturePacketAt(reinterpret_cast<const void*>(stackStart))) return;
    for (size_t offset = 0; offset < 512; offset += sizeof(uintptr_t)) {
        const uintptr_t candidate = *reinterpret_cast<const uintptr_t*>(stackStart + offset);
        if (capturePacketNear(candidate)) return;
    }
    if (hit <= 3) {
        ZHL::Log("[IMC] COMMAND_CHAT_CONTEXT hit=%u packet=0\n", hit);
    }
}

__declspec(naked) void incomingChatThunk() {
    __asm {
        pushfd
        pushad
        mov eax, esp
        push eax
        call inspectIncomingChat
        add esp, 4
        popad
        popfd
        ret
    }
}

void finishConsoleInput(Console* console, const std::string& command) {
    if (!console) return;
    if (console->_commandHistory.empty() || console->_commandHistory.front() != command) {
        console->_commandHistory.push_front(command);
    }
    console->_input.clear();
}

int executeDueCommands(lua_State* state) {
    if (!g_Game || !onlineMode) {
        lua_pushinteger(state, 0);
        return 1;
    }

    enableChatTransport();
    int executed = 0;
    const int frame = g_Game->_frameCount;
    while (!commandQueue.empty() && commandQueue.front().targetFrame <= frame) {
        SyncedCommand command = std::move(commandQueue.front());
        commandQueue.pop_front();
        if (frame > command.targetFrame) {
            ZHL::Log("[IMC] COMMAND_LATE target=%d actual=%d command=%s\n",
                command.targetFrame, frame, command.command.c_str());
        }
        std::string input = command.command;
        executingSyncedCommand = true;
        g_Game->GetConsole()->RunCommand(input, nullptr, findPlayer(command.targetPlayerSeed));
        executingSyncedCommand = false;
        ++executed;
        ZHL::Log("[IMC] COMMAND_EXECUTED target=%d actual=%d command=%s\n",
            command.targetFrame, frame, command.command.c_str());
    }
    lua_pushinteger(state, executed);
    return 1;
}
}

HOOK_METHOD_PRIORITY(Console, SubmitInput, 10000, (bool unknown) -> void) {
    if (!onlineMode || this->_input.empty()) {
        super(unknown);
        return;
    }

    const std::string command = this->_input;
    if (isLocalCommand(command)) {
        std::string input = command;
        this->RunCommand(input, nullptr, nullptr);
        finishConsoleInput(this, command);
        ZHL::Log("[IMC] COMMAND_LOCAL command=%s\n", command.c_str());
        return;
    }
    if (isForbiddenCommand(command)) {
        this->PrintError("IMC blocks this command in online mode because it cannot be synchronized safely.");
        finishConsoleInput(this, command);
        ZHL::Log("[IMC] COMMAND_BLOCKED command=%s\n", command.c_str());
        return;
    }
    Entity_Player* player = g_Game && g_Game->GetNumPlayers() > 0 ? g_Game->GetPlayer(0) : nullptr;
    if (!transportReady) {
        ZHL::Log("[IMC] COMMAND_BROADCAST_FAILED ready=0 command=%s\n", command.c_str());
        super(unknown);
        return;
    }
    if (!broadcastCommand(command, player)) {
        ZHL::Log("[IMC] COMMAND_BROADCAST_FAILED ready=1 command=%s\n", command.c_str());
        finishConsoleInput(this, command);
        return;
    }

    finishConsoleInput(this, command);
    this->Print("IMC: command scheduled for all peers.\n", Console::Color::WHITE, 90);
}

HOOK_METHOD_PRIORITY(Console, RunCommand, 10000,
    (std::string& input, std::string* output, Entity_Player* player) -> void) {
    if (onlineMode && executingSyncedCommand) {
        ZHL::Log("[IMC] COMMAND_EXECUTE frame=%d player=%p command=%s\n",
            g_Game ? g_Game->_frameCount : -1, player, input.c_str());
    }
    super(input, output, player);
}

namespace imc::commands {
bool Install() {
    SigScan broadcastSignature(
        "558bec6aff68????????64a1000000005083ec445356a1????????33c5508d45f464a3000000008b750856e8");
    SigScan incomingSignature(
        "ff7004ff30ff75e4ff75e068????????e8????????c645fc00");
    if (!broadcastSignature.Scan() || !incomingSignature.Scan()) {
        ZHL::Log("[IMC] COMMAND_TRANSPORT_FAILED mode=chat reason=signature_not_found broadcast=%p incoming=%p\n",
            broadcastSignature.GetAddress(), incomingSignature.GetAddress());
        return false;
    }

    broadcastChat = reinterpret_cast<BroadcastChatFn>(broadcastSignature.GetAddress());
    auto* incomingAddress = static_cast<char*>(incomingSignature.GetAddress());
    auto* patchAddress = incomingAddress;

    // The incoming message is transient and its exact std::string location
    // varies between the Steam receive paths. Inspect the live call context
    // before the game formats and releases the message.
    ASMPatch incomingPatch;
    incomingPatch.AddInternalCall(incomingChatThunk)
        .AddBytes(ByteBuffer().AddAny(incomingAddress, 5))
        .AddRelativeJump(incomingAddress + 5);
    sASMPatcher.PatchAt(incomingAddress, &incomingPatch);

    transportReady = true;
    ZHL::Log("[IMC] COMMAND_TRANSPORT mode=chat_context ready=1 broadcast=%p incoming=%p\n",
        broadcastChat, patchAddress);
    return true;
}

void SetOnline(bool online) {
    if (onlineMode && !online) restoreChatOption();
    onlineMode = online;
    if (online) enableChatTransport();
    if (!online) {
        commandQueue.clear();
        knownCommandPackets.clear();
        commandSequence = 0;
        incomingContextHits = 0;
    }
}

void RegisterLuaApi(lua_State* state) {
    lua_pushcfunction(state, executeDueCommands);
    lua_setfield(state, -2, "ExecuteDueCommands");
    lua_pushboolean(state, transportReady);
    lua_setfield(state, -2, "command_transport");
}
}
