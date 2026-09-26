local ModConfigMenuInputSync = {}

function ModConfigMenuInputSync.new(context, online)
    local self = {}
    local patchedCallbacks = setmetatable({}, { __mode = "k" })
    local wrappersByOriginal = setmetatable({}, { __mode = "k" })
    local hooksInstalled = false
    local installLogged = false

    local function isModConfigMenu(mod)
        return context.safe("", function() return mod.Name end)
            == "Mod Config Menu"
    end

    local function isRemotePlayer(entity)
        if entity == nil or entity.Type ~= EntityType.ENTITY_PLAYER then
            return false
        end
        local player = context.safe(nil, function() return entity:ToPlayer() end)
        return player ~= nil and context.safe(false, function()
            return not player:IsLocalPlayer()
        end)
    end

    local function wrapInputCallback(original)
        local wrapper = function(owner, entity, ...)
            if online.isConnected()
            and MCM and MCM.IsVisible
            and isRemotePlayer(entity) then
                return nil
            end
            return original(owner, entity, ...)
        end
        wrappersByOriginal[original] = wrapper
        return wrapper
    end

    function self.install()
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_INPUT_ACTION, false)
        end)
        local total, patched = 0, 0

        for _, callback in ipairs(callbacks) do
            if isModConfigMenu(callback.Mod) then
                total = total + 1
                if not patchedCallbacks[callback]
                and type(callback.Function) == "function" then
                    callback.Function = wrapInputCallback(callback.Function)
                    patchedCallbacks[callback] = true
                    patched = patched + 1
                end
            end
        end

        if not installLogged or patched > 0 then
            context.log(string.format(
                "MCM_REMOTE_INPUT_SYNC_PATCHED callbacks=%d new=%d",
                total, patched))
            installLogged = true
        end
        return total
    end

    local function installRegistrationHooks()
        if hooksInstalled then return end
        local previousAddPriorityCallback = Isaac.AddPriorityCallback
        local previousRemoveCallback = Isaac.RemoveCallback

        Isaac.AddPriorityCallback = function(mod, callbackID, priority, fn, param)
            local registered = fn
            if isModConfigMenu(mod)
            and callbackID == ModCallbacks.MC_INPUT_ACTION
            and type(fn) == "function" then
                registered = wrappersByOriginal[fn] or wrapInputCallback(fn)
            end
            return previousAddPriorityCallback(
                mod, callbackID, priority, registered, param)
        end

        Isaac.RemoveCallback = function(mod, callbackID, fn)
            if isModConfigMenu(mod)
            and callbackID == ModCallbacks.MC_INPUT_ACTION then
                local wrapper = wrappersByOriginal[fn]
                wrappersByOriginal[fn] = nil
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

    return self
end

return ModConfigMenuInputSync