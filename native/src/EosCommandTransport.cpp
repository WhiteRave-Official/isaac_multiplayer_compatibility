#include "EosCommandTransport.h"
#include "Log.h"
#include <cstdint>
#include <cstring>
#include <unordered_set>
#include <windows.h>

namespace {
constexpr uint8_t IMC_CHANNEL = 254;
constexpr char PACKET_MAGIC[] = "IMCP2P1|";
constexpr size_t PACKET_MAGIC_LENGTH = sizeof(PACKET_MAGIC) - 1;
constexpr size_t MAX_PACKET_SIZE = 2048;
constexpr int EOS_SUCCESS = 0;

using EosHandle = void*;
using ProductUserId = void*;

struct EosSocketId {
    int32_t apiVersion;
    char socketName[33];
};

struct EosSendOptions {
    int32_t apiVersion;
    ProductUserId localUserId;
    ProductUserId remoteUserId;
    const EosSocketId* socketId;
    uint8_t channel;
    uint8_t padding[3];
    uint32_t dataLengthBytes;
    const void* data;
    int32_t allowDelayedDelivery;
    int32_t reliability;
    int32_t disableAutoAcceptConnection;
};

struct EosReceiveOptions {
    int32_t apiVersion;
    ProductUserId localUserId;
    uint32_t maxDataSizeBytes;
    const uint8_t* requestedChannel;
};

static_assert(sizeof(EosSocketId) == 40, "Unexpected EOS socket ABI");
static_assert(sizeof(EosSendOptions) == 40, "Unexpected EOS send ABI");
static_assert(sizeof(EosReceiveOptions) == 16, "Unexpected EOS receive ABI");

using SendPacketFn = int(__stdcall*)(EosHandle, const EosSendOptions*);
using ReceivePacketFn = int(__stdcall*)(EosHandle, const EosReceiveOptions*, ProductUserId*,
    EosSocketId*, uint8_t*, void*, uint32_t*);

SendPacketFn originalSend = nullptr;
ReceivePacketFn originalReceive = nullptr;
imc::eos::PacketHandler packetHandler = nullptr;
EosHandle p2pHandle = nullptr;
ProductUserId localUserId = nullptr;
EosSocketId gameSocket{};
bool haveSocket = false;
bool installed = false;
bool onlineMode = false;
bool internalCall = false;
bool channelCollision = false;
bool readyLogged = false;
std::unordered_set<imc::eos::Peer> peers;

bool isImcPacket(const void* data, uint32_t length) {
    return data && length >= PACKET_MAGIC_LENGTH &&
        std::memcmp(data, PACKET_MAGIC, PACKET_MAGIC_LENGTH) == 0;
}

void captureSession(EosHandle handle, ProductUserId local, ProductUserId remote,
    const EosSocketId* socket, uint8_t channel) {
    if (!onlineMode || internalCall) return;
    if (handle) p2pHandle = handle;
    if (local) localUserId = local;
    if (remote && remote != local) peers.insert(remote);
    if (socket) {
        gameSocket = *socket;
        gameSocket.socketName[sizeof(gameSocket.socketName) - 1] = '\0';
        haveSocket = true;
    }
    if (channel == IMC_CHANNEL && !channelCollision) {
        channelCollision = true;
        ZHL::Log("[IMC] EOS_TRANSPORT_DISABLED reason=channel_collision channel=%u\n", IMC_CHANNEL);
    }
}

int __stdcall sendHook(EosHandle handle, const EosSendOptions* options) {
    if (options && !internalCall) {
        captureSession(handle, options->localUserId, options->remoteUserId,
            options->socketId, options->channel);
    }
    return originalSend ? originalSend(handle, options) : -1;
}

int __stdcall receiveHook(EosHandle handle, const EosReceiveOptions* options,
    ProductUserId* outPeer, EosSocketId* outSocket, uint8_t* outChannel,
    void* outData, uint32_t* outBytesWritten) {
    if (!originalReceive) return -1;
    while (true) {
        const int result = originalReceive(handle, options, outPeer, outSocket,
            outChannel, outData, outBytesWritten);
        if (result != EOS_SUCCESS) return result;
        const uint32_t length = outBytesWritten ? *outBytesWritten : 0;
        const bool imcPacket = outChannel && *outChannel == IMC_CHANNEL &&
            isImcPacket(outData, length);
        if (options) captureSession(handle, options->localUserId,
            outPeer ? *outPeer : nullptr, outSocket,
            imcPacket ? 0 : outChannel ? *outChannel : 0);
        if (!imcPacket) {
            return result;
        }
        if (packetHandler) {
            packetHandler(std::string(static_cast<const char*>(outData), length),
                outPeer ? *outPeer : nullptr);
        }
    }
}

void** findImportSlot(const char* importedName) {
    auto* base = reinterpret_cast<uint8_t*>(GetModuleHandleW(nullptr));
    if (!base) return nullptr;
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
    const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!directory.VirtualAddress) return nullptr;
    auto* descriptor = reinterpret_cast<IMAGE_IMPORT_DESCRIPTOR*>(base + directory.VirtualAddress);
    for (; descriptor->Name; ++descriptor) {
        const char* moduleName = reinterpret_cast<const char*>(base + descriptor->Name);
        if (_stricmp(moduleName, "EOSSDK-Win32-Shipping.dll") != 0) continue;
        auto* names = descriptor->OriginalFirstThunk
            ? reinterpret_cast<IMAGE_THUNK_DATA*>(base + descriptor->OriginalFirstThunk) : nullptr;
        auto* slots = reinterpret_cast<IMAGE_THUNK_DATA*>(base + descriptor->FirstThunk);
        if (!names) return nullptr;
        for (; names->u1.AddressOfData; ++names, ++slots) {
            if (IMAGE_SNAP_BY_ORDINAL(names->u1.Ordinal)) continue;
            auto* import = reinterpret_cast<IMAGE_IMPORT_BY_NAME*>(base + names->u1.AddressOfData);
            if (std::strstr(reinterpret_cast<const char*>(import->Name), importedName)) {
                return reinterpret_cast<void**>(&slots->u1.Function);
            }
        }
    }
    return nullptr;
}

bool patchImportSlot(void** slot, void* replacement) {
    if (!slot) return false;
    DWORD oldProtect = 0;
    if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &oldProtect)) return false;
    *slot = replacement;
    DWORD ignored = 0;
    VirtualProtect(slot, sizeof(void*), oldProtect, &ignored);
    FlushInstructionCache(GetCurrentProcess(), slot, sizeof(void*));
    return true;
}
}

namespace imc::eos {
bool Install(PacketHandler handler) {
    packetHandler = handler;
    void** sendSlot = findImportSlot("EOS_P2P_SendPacket");
    void** receiveSlot = findImportSlot("EOS_P2P_ReceivePacket");
    if (!sendSlot || !receiveSlot) {
        ZHL::Log("[IMC] EOS_TRANSPORT_FAILED reason=iat_hook\n");
        return false;
    }
    originalSend = reinterpret_cast<SendPacketFn>(*sendSlot);
    originalReceive = reinterpret_cast<ReceivePacketFn>(*receiveSlot);
    if (!patchImportSlot(sendSlot, reinterpret_cast<void*>(sendHook)) ||
        !patchImportSlot(receiveSlot, reinterpret_cast<void*>(receiveHook))) {
        patchImportSlot(sendSlot, reinterpret_cast<void*>(originalSend));
        patchImportSlot(receiveSlot, reinterpret_cast<void*>(originalReceive));
        originalSend = nullptr;
        originalReceive = nullptr;
        ZHL::Log("[IMC] EOS_TRANSPORT_FAILED reason=iat_write\n");
        return false;
    }
    installed = true;
    ZHL::Log("[IMC] EOS_TRANSPORT_INSTALLED channel=%u send=%p receive=%p\n",
        IMC_CHANNEL, originalSend, originalReceive);
    return true;
}

void SetOnline(bool online) {
    if (onlineMode == online) return;
    onlineMode = online;
    if (!online) Reset();
}

void Poll() {
    if (!IsReady() || !originalReceive) return;
    uint8_t channel = IMC_CHANNEL;
    EosReceiveOptions options{2, localUserId, MAX_PACKET_SIZE, &channel};
    for (int index = 0; index < 64; ++index) {
        ProductUserId source = nullptr;
        EosSocketId socket{};
        uint8_t receivedChannel = 0;
        char data[MAX_PACKET_SIZE]{};
        uint32_t length = 0;
        internalCall = true;
        const int result = originalReceive(p2pHandle, &options, &source, &socket,
            &receivedChannel, data, &length);
        internalCall = false;
        if (result != EOS_SUCCESS) break;
        if (receivedChannel != IMC_CHANNEL || !isImcPacket(data, length)) {
            channelCollision = true;
            ZHL::Log("[IMC] EOS_TRANSPORT_DISABLED reason=foreign_packet channel=%u\n", receivedChannel);
            break;
        }
        if (source && source != localUserId) peers.insert(source);
        if (packetHandler) packetHandler(std::string(data, length), source);
    }
}

bool IsReady() {
    const bool ready = installed && onlineMode && p2pHandle && localUserId && haveSocket &&
        !peers.empty() && !channelCollision;
    if (ready && !readyLogged) {
        readyLogged = true;
        ZHL::Log("[IMC] EOS_TRANSPORT_READY peers=%u socket=%s channel=%u\n",
            static_cast<unsigned>(peers.size()), gameSocket.socketName, IMC_CHANNEL);
    }
    return ready;
}

std::vector<Peer> GetPeers() {
    return std::vector<Peer>(peers.begin(), peers.end());
}

bool Send(Peer peer, const std::string& packet) {
    if (!IsReady() || !peer || packet.size() > MAX_PACKET_SIZE ||
        !isImcPacket(packet.data(), static_cast<uint32_t>(packet.size()))) return false;
    EosSendOptions options{};
    options.apiVersion = 3;
    options.localUserId = localUserId;
    options.remoteUserId = peer;
    options.socketId = &gameSocket;
    options.channel = IMC_CHANNEL;
    options.dataLengthBytes = static_cast<uint32_t>(packet.size());
    options.data = packet.data();
    options.allowDelayedDelivery = 1;
    options.reliability = 2;
    options.disableAutoAcceptConnection = 0;
    internalCall = true;
    const int result = originalSend(p2pHandle, &options);
    internalCall = false;
    if (result != EOS_SUCCESS) {
        ZHL::Log("[IMC] EOS_SEND_FAILED result=%d peer=%p bytes=%u\n",
            result, peer, options.dataLengthBytes);
    }
    return result == EOS_SUCCESS;
}

void Reset() {
    peers.clear();
    p2pHandle = nullptr;
    localUserId = nullptr;
    gameSocket = {};
    haveSocket = false;
    channelCollision = false;
    readyLogged = false;
}
}
