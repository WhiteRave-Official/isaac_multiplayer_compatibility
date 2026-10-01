#pragma once

#include <string>
#include <vector>

namespace imc::eos {
using Peer = void*;
using PacketHandler = void(*)(const std::string& packet, Peer source);

bool Install(PacketHandler handler);
void SetOnline(bool online);
void Poll();
bool IsReady();
std::vector<Peer> GetPeers();
bool Send(Peer peer, const std::string& packet);
void Reset();
}
