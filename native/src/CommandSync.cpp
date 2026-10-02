#include "CommandSync.h"
#include "SteamCommandTransport.h"
#include "HookSystem.h"
#include "IsaacRepentance.h"
#include "Log.h"
#include "lua.hpp"
#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <deque>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace {
constexpr int COMMAND_DELAY_FRAMES = 120;
constexpr int TRANSACTION_TIMEOUT_FRAMES = 600;
constexpr const char* WIRE_PREFIX = "IMCP2P1|";

struct SyncedCommand {
    int targetFrame = 0;
    uint32_t targetPlayerSeed = 0;
    std::string packetId;
    std::string command;
};

struct OutgoingTransaction {
    SyncedCommand command;
    int expiresAt = 0;
    std::unordered_set<imc::p2p::Peer> expected;
    std::unordered_set<imc::p2p::Peer> acknowledged;
};

struct PreparedTransaction {
    SyncedCommand command;
    int expiresAt = 0;
};

std::deque<SyncedCommand> commandQueue;
std::unordered_map<std::string, PreparedTransaction> preparedCommands;
std::unordered_map<std::string, OutgoingTransaction> outgoingTransactions;
std::unordered_set<std::string> committedCommands;
uint32_t commandSequence = 0;
bool executingSyncedCommand = false;
bool onlineMode = false;
bool transportInstalled = false;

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

std::vector<std::string> split(const std::string& packet) {
    std::vector<std::string> fields;
    size_t start = 0;
    while (start <= packet.size()) {
        const size_t end = packet.find('|', start);
        fields.push_back(packet.substr(start,
            end == std::string::npos ? std::string::npos : end - start));
        if (end == std::string::npos) break;
        start = end + 1;
    }
    return fields;
}

void queueCommand(SyncedCommand command, const char* source) {
    if (!committedCommands.insert(command.packetId).second) return;
    const auto position = std::upper_bound(commandQueue.begin(), commandQueue.end(),
        command.targetFrame, [](int frame, const SyncedCommand& queued) {
            return frame < queued.targetFrame;
        });
    ZHL::Log("[IMC] COMMAND_COMMITTED source=%s id=%s target=%d command=%s\n",
        source, command.packetId.c_str(), command.targetFrame, command.command.c_str());
    commandQueue.insert(position, std::move(command));
}

void cancelCommand(const std::string& id) {
    preparedCommands.erase(id);
    outgoingTransactions.erase(id);
    committedCommands.erase(id);
    commandQueue.erase(std::remove_if(commandQueue.begin(), commandQueue.end(),
        [&id](const SyncedCommand& command) { return command.packetId == id; }), commandQueue.end());
}

void sendCancel(const OutgoingTransaction& transaction) {
    const std::string packet = std::string(WIRE_PREFIX) + "X|" + transaction.command.packetId;
    for (imc::p2p::Peer peer : transaction.expected) imc::p2p::Send(peer, packet);
}

void onTransportPacket(const std::string& packet, imc::p2p::Peer source) {
    const std::vector<std::string> fields = split(packet);
    if (fields.size() < 3 || fields[0] != "IMCP2P1") return;
    const std::string& type = fields[1];
    const std::string& id = fields[2];

    if (type == "P" && fields.size() == 5) {
        uint32_t seed = 0;
        std::string command;
        if (!source || !parseUnsigned(fields[3], seed) || !hexDecode(fields[4], command) ||
            command.empty() || isLocalCommand(command) || isForbiddenCommand(command)) return;
        if (committedCommands.count(id) == 0) {
            const int expires = g_Game ? g_Game->_frameCount + TRANSACTION_TIMEOUT_FRAMES : 0;
            preparedCommands[id] = PreparedTransaction{SyncedCommand{0, seed, id, command}, expires};
        }
        imc::p2p::Send(source, std::string(WIRE_PREFIX) + "A|" + id);
        ZHL::Log("[IMC] COMMAND_PREPARED source=%llu id=%s command=%s\n",
            static_cast<unsigned long long>(source), id.c_str(), command.c_str());
        return;
    }

    if (type == "A") {
        auto transaction = outgoingTransactions.find(id);
        if (transaction == outgoingTransactions.end() ||
            transaction->second.expected.count(source) == 0) return;
        transaction->second.acknowledged.insert(source);
        if (transaction->second.acknowledged.size() != transaction->second.expected.size()) return;

        const int targetFrame = g_Game ? g_Game->_frameCount + COMMAND_DELAY_FRAMES : 0;
        const std::string commit = std::string(WIRE_PREFIX) + "C|" + id + "|" +
            std::to_string(targetFrame);
        bool sent = true;
        for (imc::p2p::Peer peer : transaction->second.expected) {
            sent = imc::p2p::Send(peer, commit) && sent;
        }
        if (!sent) {
            sendCancel(transaction->second);
            ZHL::Log("[IMC] COMMAND_CANCELLED id=%s reason=commit_send\n", id.c_str());
            outgoingTransactions.erase(transaction);
            return;
        }
        transaction->second.command.targetFrame = targetFrame;
        queueCommand(transaction->second.command, "local");
        ZHL::Log("[IMC] COMMAND_BROADCAST id=%s target=%d peers=%u\n",
            id.c_str(), targetFrame, static_cast<unsigned>(transaction->second.expected.size()));
        outgoingTransactions.erase(transaction);
        return;
    }

    if (type == "C" && fields.size() == 4) {
        auto prepared = preparedCommands.find(id);
        uint32_t target = 0;
        if (prepared == preparedCommands.end() || !parseUnsigned(fields[3], target)) return;
        SyncedCommand command = std::move(prepared->second.command);
        preparedCommands.erase(prepared);
        command.targetFrame = static_cast<int>(target);
        queueCommand(std::move(command), "remote");
        return;
    }

    if (type == "X") {
        cancelCommand(id);
        ZHL::Log("[IMC] COMMAND_CANCELLED id=%s reason=remote\n", id.c_str());
    }
}

Entity_Player* findPlayer(uint32_t initSeed) {
    if (!g_Game) return nullptr;
    for (int index = 0; index < g_Game->GetNumPlayers(); ++index) {
        Entity_Player* player = g_Game->GetPlayer(static_cast<unsigned int>(index));
        if (player && player->_initSeed == initSeed) return player;
    }
    return g_Game->GetNumPlayers() > 0 ? g_Game->GetPlayer(0) : nullptr;
}

bool prepareCommand(const std::string& command, Entity_Player* player) {
    if (!g_Game || !imc::p2p::IsReady()) return false;
    const std::vector<imc::p2p::Peer> peers = imc::p2p::GetPeers();
    if (peers.empty()) return false;
    const uint32_t playerSeed = player ? player->_initSeed : 0;
    const std::string id = std::to_string(playerSeed) + "-" + std::to_string(++commandSequence);
    OutgoingTransaction transaction;
    transaction.command = SyncedCommand{0, playerSeed, id, command};
    transaction.expiresAt = g_Game->_frameCount + TRANSACTION_TIMEOUT_FRAMES;
    transaction.expected.insert(peers.begin(), peers.end());
    const std::string prepare = std::string(WIRE_PREFIX) + "P|" + id + "|" +
        std::to_string(playerSeed) + "|" + hexEncode(command);
    for (imc::p2p::Peer peer : peers) {
        if (!imc::p2p::Send(peer, prepare)) {
            sendCancel(transaction);
            ZHL::Log("[IMC] COMMAND_CANCELLED id=%s reason=prepare_send\n", id.c_str());
            return false;
        }
    }
    outgoingTransactions.emplace(id, std::move(transaction));
    ZHL::Log("[IMC] COMMAND_PREPARE_SENT id=%s peers=%u command=%s\n",
        id.c_str(), static_cast<unsigned>(peers.size()), command.c_str());
    return true;
}

void expireTransactions(int frame) {
    for (auto iterator = outgoingTransactions.begin(); iterator != outgoingTransactions.end();) {
        if (iterator->second.expiresAt > frame) {
            ++iterator;
            continue;
        }
        sendCancel(iterator->second);
        ZHL::Log("[IMC] COMMAND_CANCELLED id=%s reason=ack_timeout\n", iterator->first.c_str());
        iterator = outgoingTransactions.erase(iterator);
    }
    for (auto iterator = preparedCommands.begin(); iterator != preparedCommands.end();) {
        if (iterator->second.expiresAt > frame) {
            ++iterator;
        } else {
            iterator = preparedCommands.erase(iterator);
        }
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
    imc::p2p::Poll();
    const int frame = g_Game->_frameCount;
    expireTransactions(frame);
    int executed = 0;
    while (!commandQueue.empty() && commandQueue.front().targetFrame <= frame) {
        SyncedCommand command = std::move(commandQueue.front());
        commandQueue.pop_front();
        std::string input = command.command;
        executingSyncedCommand = true;
        g_Game->GetConsole()->RunCommand(input, nullptr, findPlayer(command.targetPlayerSeed));
        executingSyncedCommand = false;
        ++executed;
        ZHL::Log("[IMC] COMMAND_EXECUTED id=%s target=%d actual=%d command=%s\n",
            command.packetId.c_str(), command.targetFrame, frame, command.command.c_str());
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
        return;
    }
    if (isForbiddenCommand(command)) {
        this->PrintError("IMC blocks this command in online mode because it cannot be synchronized safely.");
        finishConsoleInput(this, command);
        return;
    }
    Entity_Player* player = g_Game && g_Game->GetNumPlayers() > 0 ? g_Game->GetPlayer(0) : nullptr;
    if (!prepareCommand(command, player)) {
        this->PrintError("IMC command transport is not ready; command was not executed.");
        finishConsoleInput(this, command);
        return;
    }
    finishConsoleInput(this, command);
    this->Print("IMC: waiting for all peers to acknowledge the command.\n", Console::Color::WHITE, 90);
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
    transportInstalled = imc::p2p::Install(onTransportPacket);
    return transportInstalled;
}

void SetOnline(bool online) {
    if (onlineMode == online) return;
    onlineMode = online;
    imc::p2p::SetOnline(online);
    if (!online) {
        commandQueue.clear();
        preparedCommands.clear();
        outgoingTransactions.clear();
        committedCommands.clear();
        commandSequence = 0;
    }
}

void RegisterLuaApi(lua_State* state) {
    lua_pushcfunction(state, executeDueCommands);
    lua_setfield(state, -2, "ExecuteDueCommands");
    lua_pushboolean(state, transportInstalled);
    lua_setfield(state, -2, "command_transport");
}
}
