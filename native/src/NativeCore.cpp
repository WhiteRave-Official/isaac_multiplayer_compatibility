#include "HookSystem.h"
#include "CommandSync.h"
#include "OnlineLobbyCharacters.h"
#include "IsaacRepentance.h"
#include "LuaCore.h"
#include "libzhl.h"
#include "lua.hpp"
#include <array>
#include <chrono>
#include <cstdint>
#include <limits>
#include <memory>
#include <string>
#include <vector>

namespace {
constexpr uint64_t OFFSET = 1469598103934665603ULL;
constexpr uint64_t PRIME = 1099511628211ULL;
constexpr uint64_t MASK = 0x7fffffffffffffffULL;
constexpr int RNG_KIND_COUNT = 5;
const char* RNG_KIND_NAMES[RNG_KIND_COUNT] = {
    "math_random", "math_randomseed", "random_vector", "random", "rng_constructor"
};

enum class RuntimeMode { Off = 0, Audit = 1, Online = 2 };

struct PeriodStats {
    uint64_t calls = 0;
    uint64_t rngCallbacks = 0;
    uint64_t nanoseconds = 0;
};

struct AuditStats {
    uint64_t calls = 0;
    uint64_t rngCallbacks = 0;
    uint64_t rngCalls = 0;
    std::array<uint64_t, RNG_KIND_COUNT> byKind{};
};

struct CallbackInfo {
    std::string identity;
    std::string source;
    uint64_t callbackHash;
    PeriodStats period;
    AuditStats audit;
};

struct Invocation {
    Invocation* previous = nullptr;
    CallbackInfo* callback = nullptr;
    RuntimeMode mode = RuntimeMode::Off;
    uint64_t entityHash = 0;
    bool usedRng = false;
    std::chrono::steady_clock::time_point started;
};

RuntimeMode runtimeMode = RuntimeMode::Off;
Invocation* current = nullptr;
std::vector<std::unique_ptr<CallbackInfo>> callbacks;

struct RoomExitEvent {
    uint64_t serial = 0;
    uint64_t blocked = 0;
    int frame = -1;
    int winner = -1;
    int rejected = -1;
    int winnerTarget = -1;
    int rejectedTarget = -1;
};

struct DoorCandidate {
    int playerIndex = -1;
    int targetRoom = -1;
    float distanceSquared = std::numeric_limits<float>::max();
    bool movingOutward = false;
};

RoomExitEvent roomExitEvent;

DoorCandidate findDoorCandidate(Entity_Player* player, int playerIndex) {
    DoorCandidate candidate;
    candidate.playerIndex = playerIndex;
    if (!g_Game || !player) return candidate;

    Room* room = g_Game->GetCurrentRoom();
    if (!room || room->_gridWidth == 0 || room->_gridHeight == 0) return candidate;

    const float centerX = 80.0f + static_cast<float>(room->_gridWidth - 1) * 20.0f;
    const float centerY = 160.0f + static_cast<float>(room->_gridHeight - 1) * 20.0f;
    const float outward = (player->_pos.x - centerX) * player->_velocity.x
        + (player->_pos.y - centerY) * player->_velocity.y;
    candidate.movingOutward = outward > 0.05f;

    for (int slot = 0; slot < 8; ++slot) {
        auto* door = room->GetDoor(slot);
        if (!door || door->_targetRoomIdx == g_Game->GetCurrentRoomIdx()) continue;

        const unsigned int gridIndex = door->_gridIndex;
        const float doorX = 80.0f
            + static_cast<float>(gridIndex % room->_gridWidth) * 40.0f;
        const float doorY = 160.0f
            + static_cast<float>(gridIndex / room->_gridWidth) * 40.0f;
        const float dx = player->_pos.x - doorX;
        const float dy = player->_pos.y - doorY;
        const float distanceSquared = dx * dx + dy * dy;
        if (distanceSquared < candidate.distanceSquared) {
            candidate.distanceSquared = distanceSquared;
            candidate.targetRoom = door->_targetRoomIdx;
        }
    }
    return candidate;
}

int playerIndexOf(Entity_Player* player) {
    if (!g_Game || !player) return -1;
    for (int index = 0; index < g_Game->GetNumPlayers(); ++index) {
        if (g_Game->GetPlayer(static_cast<unsigned int>(index)) == player) return index;
    }
    return -1;
}

bool rejectConflictingRoomExit(Entity_Player* triggeringPlayer) {
    if (runtimeMode != RuntimeMode::Online || !g_Game
    || g_Game->GetRoomTransition()->GetTransitionMode() != 0) {
        return false;
    }

    constexpr float DOOR_PROXIMITY_SQUARED = 80.0f * 80.0f;
    const int triggeringIndex = playerIndexOf(triggeringPlayer);
    if (triggeringIndex < 0) return false;

    DoorCandidate triggering = findDoorCandidate(triggeringPlayer, triggeringIndex);
    if (triggering.targetRoom < 0
    || triggering.distanceSquared > DOOR_PROXIMITY_SQUARED) {
        return false;
    }

    int winnerIndex = triggeringIndex;
    int winnerTarget = triggering.targetRoom;
    bool conflict = false;
    for (int index = 0; index < g_Game->GetNumPlayers(); ++index) {
        auto* player = g_Game->GetPlayer(static_cast<unsigned int>(index));
        DoorCandidate other = findDoorCandidate(player, index);
        if (other.targetRoom < 0
        || other.distanceSquared > DOOR_PROXIMITY_SQUARED
        || (!other.movingOutward && index != triggeringIndex)) {
            continue;
        }
        if (other.targetRoom != triggering.targetRoom) conflict = true;
        if (index < winnerIndex) {
            winnerIndex = index;
            winnerTarget = other.targetRoom;
        }
    }

    if (!conflict || triggeringIndex == winnerIndex) return false;

    ++roomExitEvent.serial;
    ++roomExitEvent.blocked;
    roomExitEvent.frame = g_Game->_frameCount;
    roomExitEvent.winner = winnerIndex;
    roomExitEvent.rejected = triggeringIndex;
    roomExitEvent.winnerTarget = winnerTarget;
    roomExitEvent.rejectedTarget = triggering.targetRoom;
    return true;
}

uint64_t mix(uint64_t hash, uint64_t value) {
    return (hash ^ value) * PRIME;
}

uint64_t hashString(const char* value) {
    uint64_t result = OFFSET;
    if (!value) return result;
    while (*value) result = mix(result, static_cast<unsigned char>(*value++));
    return result;
}

uint64_t findEntityHash(lua_State* state) {
    for (int index = 1; index <= lua_gettop(state); ++index) {
        if (!lua_isuserdata(state, index)) continue;
        auto entity = lua::TestUserdata<Entity*>(state, index, lua::Metatables::ENTITY);
        if (!entity || !*entity) continue;
        uint64_t result = OFFSET;
        result = mix(result, (*entity)->_type);
        result = mix(result, (*entity)->_variant);
        result = mix(result, (*entity)->_subtype);
        return mix(result, (*entity)->_initSeed);
    }
    return 0;
}

int rngKind(lua_State* state) {
    const char* kind = lua_tostring(state, 1);
    if (!kind) return -1;
    for (int index = 0; index < RNG_KIND_COUNT; ++index) {
        if (std::string(kind) == RNG_KIND_NAMES[index]) return index;
    }
    return -1;
}

int invokeOriginal(lua_State* state, CallbackInfo* info, bool discardResult) {
    const int argumentCount = lua_gettop(state);
    const RuntimeMode mode = runtimeMode;
    Invocation invocation;
    if (mode != RuntimeMode::Off) {
        invocation.previous = current;
        invocation.callback = info;
        invocation.mode = mode;
        if (mode == RuntimeMode::Online) {
            invocation.entityHash = findEntityHash(state);
            invocation.started = std::chrono::steady_clock::now();
        }
        current = &invocation;
    }

    lua_pushvalue(state, lua_upvalueindex(1));
    lua_insert(state, 1);
    const int status = lua_pcall(state, argumentCount, LUA_MULTRET, 0);

    if (mode == RuntimeMode::Audit) {
        ++info->audit.calls;
        if (invocation.usedRng) ++info->audit.rngCallbacks;
        current = invocation.previous;
    } else if (mode == RuntimeMode::Online) {
        const auto elapsed = std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - invocation.started).count();
        ++info->period.calls;
        if (invocation.usedRng) ++info->period.rngCallbacks;
        info->period.nanoseconds += static_cast<uint64_t>(elapsed);
        current = invocation.previous;
    }

    if (status != LUA_OK) return lua_error(state);
    return mode == RuntimeMode::Online && discardResult ? 0 : lua_gettop(state);
}

int wrapped(lua_State* state) {
    auto* info = static_cast<CallbackInfo*>(lua_touserdata(state, lua_upvalueindex(3)));
    return invokeOriginal(state, info, lua_toboolean(state, lua_upvalueindex(2)) != 0);
}

int wrap(lua_State* state) {
    luaL_checktype(state, 1, LUA_TFUNCTION);
    const char* identity = luaL_checkstring(state, 2);
    const char* source = luaL_optstring(state, 4, "unknown");
    auto info = std::make_unique<CallbackInfo>();
    info->identity = identity;
    info->source = source;
    info->callbackHash = hashString(identity);
    CallbackInfo* rawInfo = info.get();
    callbacks.push_back(std::move(info));

    lua_pushvalue(state, 1);
    lua_pushboolean(state, lua_toboolean(state, 3));
    lua_pushlightuserdata(state, rawInfo);
    lua_pushcclosure(state, wrapped, 3);
    return 1;
}

int setMode(lua_State* state) {
    int value = static_cast<int>(luaL_checkinteger(state, 1));
    if (value < 0 || value > 2) value = 0;
    runtimeMode = static_cast<RuntimeMode>(value);
    if (runtimeMode == RuntimeMode::Off) current = nullptr;
    imc::commands::SetOnline(runtimeMode == RuntimeMode::Online);
    return 0;
}

int setEnabled(lua_State* state) {
    runtimeMode = lua_toboolean(state, 1) ? RuntimeMode::Online : RuntimeMode::Off;
    if (runtimeMode == RuntimeMode::Off) current = nullptr;
    imc::commands::SetOnline(runtimeMode == RuntimeMode::Online);
    return 0;
}

int markRng(lua_State* state) {
    if (runtimeMode == RuntimeMode::Off || !current) return 0;
    current->usedRng = true;
    if (current->mode == RuntimeMode::Audit) {
        ++current->callback->audit.rngCalls;

        const int kind = rngKind(state);
        if (kind >= 0) ++current->callback->audit.byKind[kind];
    }
    lua_pushinteger(state, static_cast<lua_Integer>(current->callback->callbackHash & MASK));
    lua_pushinteger(state, static_cast<lua_Integer>(current->entityHash & MASK));
    return 2;
}

int profilerSnapshot(lua_State* state) {
    lua_newtable(state);
    for (const auto& callback : callbacks) {
        if (callback->period.calls == 0) continue;
        lua_newtable(state);
        lua_pushinteger(state, static_cast<lua_Integer>(callback->period.calls));
        lua_setfield(state, -2, "calls");
        lua_pushinteger(state, static_cast<lua_Integer>(callback->period.rngCallbacks));
        lua_setfield(state, -2, "rng_callbacks");
        lua_pushnumber(state, static_cast<lua_Number>(callback->period.nanoseconds) / 1000000.0);
        lua_setfield(state, -2, "milliseconds");
        lua_setfield(state, -2, callback->identity.c_str());
    }
    return 1;
}

int auditSnapshot(lua_State* state) {
    lua_newtable(state);
    for (const auto& callback : callbacks) {
        if (callback->audit.calls == 0) continue;
        lua_newtable(state);
        lua_pushstring(state, callback->source.c_str());
        lua_setfield(state, -2, "source");
        lua_pushinteger(state, static_cast<lua_Integer>(callback->audit.calls));
        lua_setfield(state, -2, "calls");
        lua_pushinteger(state, static_cast<lua_Integer>(callback->audit.rngCallbacks));
        lua_setfield(state, -2, "rng_callbacks");
        lua_pushinteger(state, static_cast<lua_Integer>(callback->audit.rngCalls));
        lua_setfield(state, -2, "rng_calls");
        for (int index = 0; index < RNG_KIND_COUNT; ++index) {
            lua_pushinteger(state, static_cast<lua_Integer>(callback->audit.byKind[index]));
            lua_setfield(state, -2, RNG_KIND_NAMES[index]);
        }
        lua_setfield(state, -2, callback->identity.c_str());
    }
    return 1;
}

int resetProfiler(lua_State*) {
    for (auto& callback : callbacks) callback->period = {};
    return 0;
}

int resetAudit(lua_State*) {
    for (auto& callback : callbacks) callback->audit = {};
    return 0;
}

int roomExitSnapshot(lua_State* state) {
    lua_newtable(state);
    lua_pushinteger(state, static_cast<lua_Integer>(roomExitEvent.serial));
    lua_setfield(state, -2, "serial");
    lua_pushinteger(state, static_cast<lua_Integer>(roomExitEvent.blocked));
    lua_setfield(state, -2, "blocked");
    lua_pushinteger(state, roomExitEvent.frame); lua_setfield(state, -2, "frame");
    lua_pushinteger(state, roomExitEvent.winner); lua_setfield(state, -2, "winner");
    lua_pushinteger(state, roomExitEvent.rejected); lua_setfield(state, -2, "rejected");
    lua_pushinteger(state, roomExitEvent.winnerTarget);
    lua_setfield(state, -2, "winner_target");
    lua_pushinteger(state, roomExitEvent.rejectedTarget);
    lua_setfield(state, -2, "rejected_target");
    return 1;
}

void registerApi(lua_State* state) {
    lua_newtable(state);
    lua_pushliteral(state, "native"); lua_setfield(state, -2, "backend");
    lua_pushstring(state, IMC_NATIVE_VERSION); lua_setfield(state, -2, "version");
    lua_pushstring(state, IMC_NATIVE_BUILD_ID); lua_setfield(state, -2, "build_id");
    lua_pushinteger(state, 3); lua_setfield(state, -2, "abi");
    lua_pushcfunction(state, wrap); lua_setfield(state, -2, "WrapCallback");
    lua_pushcfunction(state, setMode); lua_setfield(state, -2, "SetMode");
    lua_pushcfunction(state, setEnabled); lua_setfield(state, -2, "SetEnabled");
    lua_pushcfunction(state, markRng); lua_setfield(state, -2, "MarkRng");
    lua_pushcfunction(state, profilerSnapshot); lua_setfield(state, -2, "ProfilerSnapshot");
    lua_pushcfunction(state, auditSnapshot); lua_setfield(state, -2, "AuditSnapshot");
    lua_pushcfunction(state, resetProfiler); lua_setfield(state, -2, "ResetProfiler");
    lua_pushcfunction(state, resetAudit); lua_setfield(state, -2, "ResetAudit");
    lua_pushcfunction(state, roomExitSnapshot);
    lua_setfield(state, -2, "RoomExitSnapshot");
    imc::commands::RegisterLuaApi(state);
    lua_setglobal(state, "IMCNative");
}
}

HOOK_METHOD_PRIORITY(LuaEngine, RegisterClasses, 500, () -> void) {
    super();
    registerApi(_state);
}

extern "C" __declspec(dllexport) const char* IMC_GetBuildId() {
    return IMC_NATIVE_BUILD_ID;
}

MOD_EXPORT int ModInit() {
    imc::commands::Install();
    imc::lobby::InstallExperiment();
    return 0;
}
