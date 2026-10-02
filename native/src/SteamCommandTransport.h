#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace imc::p2p {
using Peer = uint64_t;
using PacketHandler = void (*)(const std::string&, Peer);

bool Install(PacketHandler handler);
void SetOnline(bool online);
void Poll();
bool IsReady();
std::vector<Peer> GetPeers();
bool Send(Peer peer, const std::string& packet);
void Reset();
}
