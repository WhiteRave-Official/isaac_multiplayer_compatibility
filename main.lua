local Mod = RegisterMod("Isaac Multiplayer Compatibility", 1)
local VERSION, PREFIX = "0.4.32", "[IMC]"

if REPENTOGON == nil then
    local message = "Isaac Multiplayer Compatibility requires REPENTOGON. Install REPENTOGON and launch the game through its launcher."
    Isaac.DebugString(PREFIX .. " FATAL " .. message)
    error(message, 0)
end

local context = include("imc.context").new(Mod, VERSION, PREFIX)
local online = include("imc.online").new(context)
local achievementProfile = include("imc.profile.effective_profile").new(context, online)
local rngService = include("imc.rng").new(context)
local performance = include("imc.diagnostics.performance").new(context, online)
local snapshot = include("imc.diagnostics.snapshot").new(context)
local tracer = include("imc.diagnostics.tracer").new(context, snapshot, performance)
local effectDiagnostics = include("imc.diagnostics.effect_diagnostics").new(context, online, performance)
local overlay = include("imc.ui.overlay").new(context, online, tracer)
local commands = include("imc.commands").new(context, online, rngService, tracer, overlay, performance)
local callbackRNG = include("imc.patches.fiend_folio.callback_rng").new(context, online, rngService, performance)
local stageapiRNG = include("imc.patches.fiend_folio.stageapi_rng").new(context, online, rngService, performance)
local statusEntityOrderSync = include("imc.patches.fiend_folio.status_entity_order_sync").new(context)
local bossRoomSync = include("imc.patches.fiend_folio.boss_room_sync").new(context, online)
local baseRoomSync = include("imc.patches.fiend_folio.base_room_sync").new(context, online)
local busterSync = include("imc.patches.fiend_folio.buster_sync").new(context, online)
local launchedEntitySync = include("imc.patches.fiend_folio.launched_entity_sync").new(context, online)
local nativeEffectSync = include("imc.patches.fiend_folio.native_effect_sync").new(context, online, performance)
local congaSkuzzSync = include("imc.patches.fiend_folio.conga_skuzz_sync").new(context, online)
local renderEffectSync = include("imc.patches.fiend_folio.render_effect_sync").new(context, online)
local glassD2 = include("imc.patches.fiend_folio.glass_d2").new(context, online)
local glassDiceSelection = include("imc.patches.fiend_folio.glass_dice_selection").new(context, online, rngService)
local pickupPoolSync = include("imc.patches.fiend_folio.pickup_pool_sync").new(context, online)
local pickupRNGSync = include("imc.patches.fiend_folio.pickup_rng_sync").new(context, online)
local growingPennySync = include("imc.patches.fiend_folio.growing_penny_sync").new(context, online)
local lilPennySync = include("imc.patches.fiend_folio.lil_penny_sync").new(context, online)
local fractionalOwnerSync = include("imc.patches.fiend_folio.fractional_owner_sync").new(context, online)
local outletBabySync = include("imc.patches.fiend_folio.outlet_baby_sync").new(context, online)
local sewingRopeSync = include("imc.patches.fiend_folio.sewing_rope_sync").new(context, online)
local clownMeatSync = include("imc.patches.fiend_folio.clown_meat_sync").new(context, online)
local tokenReplacementSync = include("imc.patches.fiend_folio.token_replacement_sync").new(context, online)
local cardReplacementSync = include("imc.patches.fiend_folio.card_replacement_sync").new(context, online, rngService)
local treasureRoomStartGuard = include("imc.patches.treasure_room_start.early_room_guard").new(context)
local modConfigMenuInputSync = include("imc.patches.mod_config_menu.input_sync").new(context, online)

local function armOnline(reason, player)
    return online.armStub(reason, player)
end

local function installSafely(name, installer)
    local ok, result = pcall(installer)
    if not ok then
        context.log(string.format("PATCH_INSTALL_FAILED name=%s error=%s", name, tostring(result)))
        return nil
    end
    return result
end

local startupPatches = {
    { "achievement_profile", achievementProfile.install },
    { "pickup_pool", pickupPoolSync.install },
    { "token_replacement", tokenReplacementSync.install },
    { "launched_entity", launchedEntitySync.install },
    { "native_effect", nativeEffectSync.install },
    { "conga_skuzz", congaSkuzzSync.install },
    { "render_effect", renderEffectSync.install },
    { "effect_diagnostics", effectDiagnostics.install },
    { "pickup_rng", pickupRNGSync.install },
    { "growing_penny", growingPennySync.install },
    { "lil_penny", lilPennySync.install },
    { "fractional_owner", fractionalOwnerSync.install },
    { "outlet_baby", outletBabySync.install },
    { "sewing_rope", sewingRopeSync.install },
    { "clown_meat", clownMeatSync.install },
    { "status_entity_order", statusEntityOrderSync.install },
    { "callback_rng", callbackRNG.start },
    { "card_replacement", cardReplacementSync.install },
    { "stageapi_rng", stageapiRNG.start },
    { "boss_room", bossRoomSync.install },
    { "buster", busterSync.install },
    { "glass_d2", glassD2.install },
    { "glass_dice_selection", glassDiceSelection.install },
    { "treasure_room_start", treasureRoomStartGuard.start },
    { "mod_config_menu_input", modConfigMenuInputSync.start }
}
for _, patch in ipairs(startupPatches) do
    installSafely(patch[1], patch[2])
end

Mod:AddPriorityCallback(ModCallbacks.MC_PLAYER_INIT_PRE_LEVEL_INIT_STATS, -math.huge,
    function(_, player) armOnline("player_init_pre_level", player) end)
Mod:AddPriorityCallback(ModCallbacks.MC_PRE_LEVEL_INIT, -math.huge,
    function() armOnline("pre_level_init") end)
Mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    online.beginRun()
    performance.reset()
    achievementProfile.activate("game_started")
    cardReplacementSync.beginRun()
    treasureRoomStartGuard.beginRun()
    tokenReplacementSync.reset()
    busterSync.beginRun()
    nativeEffectSync.beginRun()
    clownMeatSync.beginRun()
    renderEffectSync.install()
    effectDiagnostics.beginRun()
    pickupPoolSync.activate()
    callbackRNG.reset()
    stageapiRNG.reset()
    glassDiceSelection.reset()
    baseRoomSync.reset()
    tracer.start(continued)
end)
Mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    baseRoomSync.newRoom()
    effectDiagnostics.newRoom()
    lilPennySync.reset()
    tokenReplacementSync.reset()
    callbackRNG.reset()
    stageapiRNG.reset()
    glassDiceSelection.reset()
    tracer.newRoom()
end)
Mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
    local updateStarted = performance.begin()
    local transition, _, locals, remotes = online.poll()
    if transition == "connected" then
        armOnline("online_connected")
        achievementProfile.activate("online_connected")
        cardReplacementSync.activate()
        pickupPoolSync.activate()
        baseRoomSync.newRoom()
        tracer.connected(locals, remotes)
    elseif transition == "disconnected" then
        achievementProfile.deactivate()
        tracer.disconnected()
    end
    lilPennySync.update()
    tracer.update()
    performance.finish("imc.main_update", updateStarted)
    performance.update()
end)
Mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function(_, save)
    tracer.exit(save)
    lilPennySync.reset()
    callbackRNG.reset()
    stageapiRNG.reset()
    glassDiceSelection.reset()
    baseRoomSync.reset()
    pickupPoolSync.reset()
    tokenReplacementSync.reset()
    cardReplacementSync.reset()
    rngService.reset()
    achievementProfile.reset()
    performance.report("game_exit")
    performance.reset()
    online.reset()
end)
Mod:AddCallback(ModCallbacks.MC_POST_RENDER, function()
    local sampled = performance.shouldSample()
    local started = sampled and performance.begin()
    performance.count("imc.overlay")
    overlay.render()
    if sampled then performance.sample("imc.overlay", started) end
    performance.render()
end)
Mod:AddCallback(ModCallbacks.MC_EXECUTE_CMD, function(...)
    commands.execute(...)
end)

if Console and Console.RegisterCommand then
    Console.RegisterCommand("imc", "Isaac multiplayer diagnostics",
        "imc status | snapshot | dump | rng | perf [now/on/off/detail on|off] | trace on/off | overlay on/off",
        true, AutocompleteType.NONE)
end

context.log("LOADED version=" .. VERSION)



