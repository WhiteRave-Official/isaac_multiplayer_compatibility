local EarlyRoomGuard = {}

function EarlyRoomGuard.new(context)
    local self = {}
    local patchedPreSpawn = setmetatable({}, { __mode = "k" })
    local preSpawnWrappers = setmetatable({}, { __mode = "k" })
    local patchedGameStart = setmetatable({}, { __mode = "k" })
    local gameStartWrappers = setmetatable({}, { __mode = "k" })
    local hooksInstalled = false
    local installLogged = false
    local blockedThisRun = false
    local reseedLoggedThisRun = false

    local function isTreasureRoomStart(mod)
        return context.safe("", function() return mod.Name end)
            == "Treasure Room Start"
    end

    local function roomGridReady()
        local room = context.game:GetRoom()
        if room == nil then return false end
        return context.safe(0, function() return room:GetGridWidth() end) > 0
            and context.safe(0, function() return room:GetGridSize() end) > 0
    end

    local function wrapPreEntitySpawn(original)
        local wrapper = function(owner, ...)
            if context.game:GetFrameCount() == 0
            and context.game:GetNumPlayers() > 1
            and not roomGridReady() then
                if not blockedThisRun then
                    context.log("TRS_EARLY_ROOM_GUARD blocked=pre_entity_spawn")
                    blockedThisRun = true
                end
                return nil
            end
            return original(owner, ...)
        end
        preSpawnWrappers[original] = wrapper
        return wrapper
    end

    local function wrapPostGameStarted(original)
        local wrapper = function(owner, ...)
            if context.game:GetNumPlayers() <= 1 then
                return original(owner, ...)
            end

            local rawExecuteCommand = Isaac.ExecuteCommand
            local blockedReseeds = 0
            Isaac.ExecuteCommand = function(command, ...)
                if type(command) == "string"
                and command:lower():match("^%s*reseed%s*$") then
                    blockedReseeds = blockedReseeds + 1
                    return nil
                end
                return rawExecuteCommand(command, ...)
            end

            local errorHandler = debug and debug.traceback or tostring
            local result = table.pack(xpcall(original, errorHandler, owner, ...))
            Isaac.ExecuteCommand = rawExecuteCommand

            if blockedReseeds > 0 and not reseedLoggedThisRun then
                context.log(string.format(
                    "TRS_ONLINE_RESEED_BLOCKED attempts=%d",
                    blockedReseeds))
                reseedLoggedThisRun = true
            end
            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end
        gameStartWrappers[original] = wrapper
        return wrapper
    end

    local function patchCallbacks(callbackID, patched, wrap)
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(callbackID, false)
        end)
        local total, newCount = 0, 0
        for _, callback in ipairs(callbacks) do
            if isTreasureRoomStart(callback.Mod) then
                total = total + 1
                if not patched[callback]
                and type(callback.Function) == "function" then
                    callback.Function = wrap(callback.Function)
                    patched[callback] = true
                    newCount = newCount + 1
                end
            end
        end
        return total, newCount
    end

    function self.install()
        local preTotal, preNew = patchCallbacks(
            ModCallbacks.MC_PRE_ENTITY_SPAWN,
            patchedPreSpawn,
            wrapPreEntitySpawn)
        local startTotal, startNew = patchCallbacks(
            ModCallbacks.MC_POST_GAME_STARTED,
            patchedGameStart,
            wrapPostGameStarted)

        if not installLogged or preNew + startNew > 0 then
            context.log(string.format(
                "TRS_SYNC_GUARD_PATCHED pre_spawn=%d start=%d new=%d",
                preTotal, startTotal, preNew + startNew))
            installLogged = true
        end
        return preTotal + startTotal
    end

    local function installRegistrationHooks()
        if hooksInstalled then return end
        local previousAddPriorityCallback = Isaac.AddPriorityCallback
        local previousRemoveCallback = Isaac.RemoveCallback

        Isaac.AddPriorityCallback = function(mod, callbackID, priority, fn, param)
            local registered = fn
            if isTreasureRoomStart(mod)
            and callbackID == ModCallbacks.MC_POST_GAME_STARTED
            and type(fn) == "function" then
                registered = gameStartWrappers[fn] or wrapPostGameStarted(fn)
            end

            local result = previousAddPriorityCallback(
                mod, callbackID, priority, registered, param)
            if isTreasureRoomStart(mod)
            and callbackID == ModCallbacks.MC_PRE_ENTITY_SPAWN then
                self.install()
            end
            return result
        end

        Isaac.RemoveCallback = function(mod, callbackID, fn)
            if isTreasureRoomStart(mod) then
                local wrapper
                if callbackID == ModCallbacks.MC_PRE_ENTITY_SPAWN then
                    wrapper = preSpawnWrappers[fn]
                    preSpawnWrappers[fn] = nil
                elseif callbackID == ModCallbacks.MC_POST_GAME_STARTED then
                    wrapper = gameStartWrappers[fn]
                    gameStartWrappers[fn] = nil
                end
                if wrapper then
                    previousRemoveCallback(mod, callbackID, wrapper)
                end
            end
            return previousRemoveCallback(mod, callbackID, fn)
        end
        hooksInstalled = true
    end

    function self.start()
        installRegistrationHooks()
        return self.install()
    end

    function self.beginRun()
        blockedThisRun = false
        reseedLoggedThisRun = false
    end

    return self
end

return EarlyRoomGuard