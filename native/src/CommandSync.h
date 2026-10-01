#pragma once

struct lua_State;

namespace imc::commands {
bool Install();
void SetOnline(bool online);
void RegisterLuaApi(lua_State* state);
}