#include "SteamCommandTransport.h"
#include "Log.h"
#include <cstdlib>
#include <cstring>
#include <unordered_set>
#include <windows.h>

namespace {
constexpr int IMC_CHANNEL = 254;
constexpr char PACKET_MAGIC[] = "IMCP2P1|";
constexpr size_t PACKET_MAGIC_LENGTH = sizeof(PACKET_MAGIC) - 1;
constexpr size_t MAX_PACKET_SIZE = 2048;
constexpr ULONGLONG ROSTER_REFRESH_MS = 250;

struct FriendGameInfo {
    uint64_t gameId;
    uint32_t gameIp;
    uint16_t gamePort;
    uint16_t queryPort;
    uint64_t lobbyId;
};
static_assert(sizeof(FriendGameInfo) == 24, "Unexpected Steam FriendGameInfo ABI");

using InterfaceAccessorFn = void*(__cdecl*)();
using GetSteamIdFn = uint64_t(__cdecl*)(void*);
using GetFriendGamePlayedFn = bool(__cdecl*)(void*, uint64_t, FriendGameInfo*);
using GetFriendRichPresenceFn = const char*(__cdecl*)(void*, uint64_t, const char*);
using GetLobbyMemberCountFn = int(__cdecl*)(void*, uint64_t);
using GetLobbyMemberByIndexFn = uint64_t(__cdecl*)(void*, uint64_t, int);
using AcceptSessionFn = bool(__cdecl*)(void*, uint64_t);
using SendPacketFn = bool(__cdecl*)(void*, uint64_t, const void*, uint32_t, int, int);
using PacketAvailableFn = bool(__cdecl*)(void*, uint32_t*, int);
using ReadPacketFn = bool(__cdecl*)(void*, void*, uint32_t, uint32_t*, uint64_t*, int);

void* steamUser = nullptr;
void* steamFriends = nullptr;
void* steamMatchmaking = nullptr;
void* steamNetworking = nullptr;
GetSteamIdFn getSteamId = nullptr;
GetFriendGamePlayedFn getFriendGamePlayed = nullptr;
GetFriendRichPresenceFn getFriendRichPresence = nullptr;
GetLobbyMemberCountFn getLobbyMemberCount = nullptr;
GetLobbyMemberByIndexFn getLobbyMemberByIndex = nullptr;
AcceptSessionFn acceptSession = nullptr;
SendPacketFn sendPacket = nullptr;
PacketAvailableFn packetAvailable = nullptr;
ReadPacketFn readPacket = nullptr;
imc::p2p::PacketHandler packetHandler = nullptr;
std::unordered_set<imc::p2p::Peer> peers;
uint64_t localSteamId = 0;
uint64_t currentLobbyId = 0;
ULONGLONG lastRosterRefresh = 0;
bool installed = false;
bool installRequested = false;
bool installFailed = false;
bool waitingLogged = false;
bool onlineMode = false;
bool channelCollision = false;
bool readyLogged = false;

bool isImcPacket(const void* data, size_t length) {
    return data && length >= PACKET_MAGIC_LENGTH &&
        std::memcmp(data, PACKET_MAGIC, PACKET_MAGIC_LENGTH) == 0;
}

template<typename T>
T loadExport(HMODULE module, const char* name) {
    return reinterpret_cast<T>(GetProcAddress(module, name));
}

uint64_t parseLobbyId(const char* connect) {
    if (!connect) return 0;
    const char* marker = std::strstr(connect, "+connect_lobby");
    if (!marker) return 0;
    marker += std::strlen("+connect_lobby");
    while (*marker == ' ' || *marker == '\t') ++marker;
    char* end = nullptr;
    return static_cast<uint64_t>(std::strtoull(marker, &end, 10));
}

bool tryInstall() {
    if (installed) return true;
    if (!installRequested || installFailed) return false;
    HMODULE steamApi = GetModuleHandleA("steam_api.dll");
    if (!steamApi) return false;

    auto userAccessor = loadExport<InterfaceAccessorFn>(steamApi, "SteamAPI_SteamUser_v023");
    auto friendsAccessor = loadExport<InterfaceAccessorFn>(steamApi, "SteamAPI_SteamFriends_v017");
    auto matchmakingAccessor = loadExport<InterfaceAccessorFn>(steamApi, "SteamAPI_SteamMatchmaking_v009");
    auto networkingAccessor = loadExport<InterfaceAccessorFn>(
        steamApi, "SteamAPI_SteamNetworking_v006");
    getSteamId = loadExport<GetSteamIdFn>(steamApi, "SteamAPI_ISteamUser_GetSteamID");
    getFriendGamePlayed = loadExport<GetFriendGamePlayedFn>(
        steamApi, "SteamAPI_ISteamFriends_GetFriendGamePlayed");
    getFriendRichPresence = loadExport<GetFriendRichPresenceFn>(
        steamApi, "SteamAPI_ISteamFriends_GetFriendRichPresence");
    getLobbyMemberCount = loadExport<GetLobbyMemberCountFn>(
        steamApi, "SteamAPI_ISteamMatchmaking_GetNumLobbyMembers");
    getLobbyMemberByIndex = loadExport<GetLobbyMemberByIndexFn>(
        steamApi, "SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex");
    acceptSession = loadExport<AcceptSessionFn>(
        steamApi, "SteamAPI_ISteamNetworking_AcceptP2PSessionWithUser");
    sendPacket = loadExport<SendPacketFn>(
        steamApi, "SteamAPI_ISteamNetworking_SendP2PPacket");
    packetAvailable = loadExport<PacketAvailableFn>(
        steamApi, "SteamAPI_ISteamNetworking_IsP2PPacketAvailable");
    readPacket = loadExport<ReadPacketFn>(
        steamApi, "SteamAPI_ISteamNetworking_ReadP2PPacket");

    if (!userAccessor || !friendsAccessor || !matchmakingAccessor || !networkingAccessor ||
        !getSteamId || !getFriendGamePlayed || !getFriendRichPresence ||
        !getLobbyMemberCount || !getLobbyMemberByIndex || !acceptSession ||
        !sendPacket || !packetAvailable || !readPacket) {
        ZHL::Log("[IMC] P2P_TRANSPORT_FAILED reason=steam_flat_exports\n");
        installFailed = true;
        return false;
    }

    steamUser = userAccessor();
    steamFriends = friendsAccessor();
    steamMatchmaking = matchmakingAccessor();
    steamNetworking = networkingAccessor();
    if (!steamUser || !steamFriends || !steamMatchmaking || !steamNetworking) {
        if (!waitingLogged) {
            waitingLogged = true;
            ZHL::Log("[IMC] P2P_TRANSPORT_WAITING reason=steam_interfaces\n");
        }
        return false;
    }

    installed = true;
    localSteamId = getSteamId(steamUser);
    ZHL::Log("[IMC] P2P_TRANSPORT_INSTALLED backend=steam_networking_v6 channel=%d local=%llu\n",
        IMC_CHANNEL, static_cast<unsigned long long>(localSteamId));
    return true;
}

void refreshRoster() {
    if (!installed || !onlineMode) return;
    const ULONGLONG now = GetTickCount64();
    if (now - lastRosterRefresh < ROSTER_REFRESH_MS) return;
    lastRosterRefresh = now;

    uint64_t lobbyId = 0;
    FriendGameInfo info{};
    if (getFriendGamePlayed(steamFriends, localSteamId, &info)) {
        lobbyId = info.lobbyId;
    }
    if (lobbyId == 0) {
        lobbyId = parseLobbyId(getFriendRichPresence(steamFriends, localSteamId, "connect"));
    }
    if (lobbyId == 0) return;

    std::unordered_set<imc::p2p::Peer> roster;
    const int count = getLobbyMemberCount(steamMatchmaking, lobbyId);
    for (int index = 0; index < count; ++index) {
        const uint64_t member = getLobbyMemberByIndex(steamMatchmaking, lobbyId, index);
        if (member != 0 && member != localSteamId) roster.insert(member);
    }
    const bool changed = lobbyId != currentLobbyId || roster != peers;
    currentLobbyId = lobbyId;
    peers = std::move(roster);
    if (changed) {
        readyLogged = false;
        ZHL::Log("[IMC] P2P_ROSTER lobby=%llu local=%llu peers=%u\n",
            static_cast<unsigned long long>(currentLobbyId),
            static_cast<unsigned long long>(localSteamId),
            static_cast<unsigned>(peers.size()));
    }
}
}

namespace imc::p2p {
bool Install(PacketHandler handler) {
    packetHandler = handler;
    installRequested = true;
    tryInstall();
    return !installFailed;
}

void SetOnline(bool online) {
    if (onlineMode == online) return;
    onlineMode = online;
    if (online) {
        tryInstall();
        refreshRoster();
    } else {
        Reset();
    }
}

void Poll() {
    if (!installed) tryInstall();
    refreshRoster();
    if (!installed || !onlineMode || !steamNetworking || channelCollision) return;

    for (int index = 0; index < 64; ++index) {
        uint32_t available = 0;
        if (!packetAvailable(steamNetworking, &available, IMC_CHANNEL)) break;
        if (available == 0 || available > MAX_PACKET_SIZE) {
            channelCollision = true;
            ZHL::Log("[IMC] P2P_TRANSPORT_DISABLED reason=packet_size channel=%d bytes=%u\n",
                IMC_CHANNEL, available);
            break;
        }
        char data[MAX_PACKET_SIZE]{};
        uint32_t received = 0;
        uint64_t peer = 0;
        if (!readPacket(steamNetworking, data, MAX_PACKET_SIZE, &received, &peer,
            IMC_CHANNEL)) break;
        if (!isImcPacket(data, received)) {
            channelCollision = true;
            ZHL::Log("[IMC] P2P_TRANSPORT_DISABLED reason=foreign_packet channel=%d\n",
                IMC_CHANNEL);
            break;
        }
        if (packetHandler) {
            packetHandler(std::string(data, static_cast<size_t>(received)), peer);
        }
    }
}

bool IsReady() {
    if (!installed) tryInstall();
    refreshRoster();
    const bool ready = installed && onlineMode && steamNetworking && !peers.empty() &&
        !channelCollision;
    if (ready && !readyLogged) {
        readyLogged = true;
        ZHL::Log("[IMC] P2P_TRANSPORT_READY backend=steam_networking_v6 peers=%u channel=%d\n",
            static_cast<unsigned>(peers.size()), IMC_CHANNEL);
    }
    return ready;
}

std::vector<Peer> GetPeers() {
    refreshRoster();
    return std::vector<Peer>(peers.begin(), peers.end());
}

bool Send(Peer peer, const std::string& packet) {
    if (!IsReady() || peer == 0 || packet.size() > MAX_PACKET_SIZE ||
        !isImcPacket(packet.data(), packet.size())) return false;
    acceptSession(steamNetworking, peer);
    const bool sent = sendPacket(steamNetworking, peer, packet.data(),
        static_cast<uint32_t>(packet.size()), 2, IMC_CHANNEL);
    if (!sent) {
        ZHL::Log("[IMC] P2P_SEND_FAILED peer=%llu bytes=%u\n",
            static_cast<unsigned long long>(peer),
            static_cast<unsigned>(packet.size()));
    }
    return sent;
}

void Reset() {
    peers.clear();
    currentLobbyId = 0;
    lastRosterRefresh = 0;
    channelCollision = false;
    readyLogged = false;
}
}
