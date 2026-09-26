local Mod = RegisterMod("Isaac Multiplayer Compatibility", 1)
local VERSION, PREFIX = "0.4.16", "[IMC]"

if REPENTOGON == nil then
    local message = "Isaac Multiplayer Compatibility requires REPENTOGON. Install REPENTOGON and launch the game through its launcher."
    Isaac.DebugString(PREFIX .. " FATAL " .. message)
    error(message, 0)
end

local context = include("imc.context").new(Mod, VERSION, PREFIX)
local online = include("imc.online").new(context)
local rngService = include("imc.rng").new(context)
local snapshot = include("imc.diagnostics.snapshot").new(context)
local tracer = include("imc.diagnostics.tracer").new(context, snapshot)
local overlay = include("imc.ui.overlay").new(context, online, tracer)
local commands = include("imc.commands").new(context, online, rngService, tracer, overlay)
local callbackRNG = include("imc.patches.fiend_folio.callback_rng").new(context, online, rngService)
local stageapiRNG = include("imc.patches.fiend_folio.stageapi_rng").new(context, online, rngService)
local bossRoomSync = include("imc.patches.fiend_folio.boss_room_sync").new(context, online)
local busterSync = include("imc.patches.fiend_folio.buster_sync").new(context, online)
local launchedEntitySync = include("imc.patches.fiend_folio.launched_entity_sync").new(context, online)
local glassD2 = include("imc.patches.fiend_folio.glass_d2").new(context, online)
local glassDiceSelection = include("imc.patches.fiend_folio.glass_dice_selection").new(context, online, rngService)
local pickupPoolSync = include("imc.patches.fiend_folio.pickup_pool_sync").new(context, online)
local tokenReplacementSync = include("imc.patches.fiend_folio.token_replacement_sync").new(context, online)
local cardReplacementSync = include("imc.patches.fiend_folio.card_replacement_sync").new(context, online, rngService)
local treasureRoomStartGuard = include("imc.patches.treasure_room_start.early_room_guard").new(context)
local modConfigMenuInputSync = include("imc.patches.mod_config_menu.input_sync").new(context, online)

local function armOnline(reason, player)
    return online.armStub(reason, player)
end

pickupPoolSync.install()
tokenReplacementSync.install()
launchedEntitySync.install()
callbackRNG.start()
cardReplacementSync.install()
stageapiRNG.start()
bossRoomSync.install()
busterSync.install()
glassD2.install()
glassDiceSelection.install()
treasureRoomStartGuard.start()
modConfigMenuInputSync.start()

Mod:AddPriorityCallback(ModCallbacks.MC_PLAYER_INIT_PRE_LEVEL_INIT_STATS, -math.huge,
    function(_, player) armOnline("player_init_pre_level", player) end)
Mod:AddPriorityCallback(ModCallbacks.MC_PRE_LEVEL_INIT, -math.huge,
    function() armOnline("pre_level_init") end)
Mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    online.beginRun()
    cardReplacementSync.beginRun()
    treasureRoomStartGuard.beginRun()
    tokenReplacementSync.reset()
    busterSync.beginRun()
    pickupPoolSync.activate()
    callbackRNG.reset()
    callbackRNG.install()
    stageapiRNG.reset()
    stageapiRNG.install()
    glassDiceSelection.reset()
    glassDiceSelection.install()
    tracer.start(continued)
end)
Mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    tokenReplacementSync.reset()
    callbackRNG.reset()
    callbackRNG.install()
    stageapiRNG.reset()
    stageapiRNG.install()
    glassDiceSelection.reset()
    tracer.newRoom()
end)
Mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
    local transition, _, locals, remotes = online.poll()
    if transition == "connected" then
        armOnline("online_connected")
        cardReplacementSync.activate()
        pickupPoolSync.activate()
        callbackRNG.install()
        stageapiRNG.install()
        glassDiceSelection.install()
        tracer.connected(locals, remotes)
    elseif transition == "disconnected" then
        tracer.disconnected()
    end
    tracer.update()
end)
Mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function(_, save)
    tracer.exit(save)
    callbackRNG.reset()
    stageapiRNG.reset()
    glassDiceSelection.reset()
    pickupPoolSync.reset()
    tokenReplacementSync.reset()
    cardReplacementSync.reset()
    rngService.reset()
    online.reset()
end)
Mod:AddCallback(ModCallbacks.MC_POST_RENDER, function()
    overlay.render()
end)
Mod:AddCallback(ModCallbacks.MC_EXECUTE_CMD, function(...)
    commands.execute(...)
end)

if Console and Console.RegisterCommand then
    Console.RegisterCommand("imc", "Isaac multiplayer diagnostics",
        "imc status | snapshot | dump | rng | trace on/off | overlay on/off",
        true, AutocompleteType.NONE)
end

context.log("LOADED version=" .. VERSION)



