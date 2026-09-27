local RenderEffectSync = {}

function RenderEffectSync.new(context, online)
    local self = {}
    local installed = false
    local patched = {}

    local relocationTargets = {
        { source = "critical_hit.lua", line = 516, name = "IMP_SODA_CRIT_ZAP" },
        { source = "dead/grids/cursedpoop.lua", line = 143, name = "CURSED_POOP_AURA" },
        { source = "ferrium/bosses/deluge.lua", line = 1885, name = "DELUGE_SPLASH" },
        { source = "players/friend.lua", line = 3712, name = "FRIEND_REVOLVER" },
        { source = "xalum/enemies/spoop.lua", line = 90, name = "SPOOP_TRAIL" },
        { source = "xalum/items/risks_reward.lua", line = 292, name = "PORTAL_COLLECTIBLE" }
    }
    local guardedTargets = {
        {
            source = "dead/enemies/cacophobia.lua",
            line = 1345,
            name = "CACOPHOBIA_RENDERER"
        }
    }

    local function functionInfo(fn)
        if type(fn) ~= "function" or not debug or not debug.getinfo then return nil end
        local info = debug.getinfo(fn, "S")
        if not info then return nil end
        local source = (info.source or info.short_src or "")
            :gsub(string.char(92), "/")
            :lower()
        return source, info.linedefined or -1
    end

    local function findTarget(fn, targets, visited, depth)
        if type(fn) ~= "function" or depth >= 8 then return nil end
        visited = visited or {}
        if visited[fn] then return nil end
        visited[fn] = true

        local source, line = functionInfo(fn)
        if source then
            for _, target in ipairs(targets) do
                if line == target.line
                and source:sub(-#target.source) == target.source then
                    return target
                end
            end
        end

        if not debug or not debug.getupvalue then return nil end
        for index = 1, 64 do
            local name, value = debug.getupvalue(fn, index)
            if not name then break end
            if type(value) == "function" then
                local target = findTarget(value, targets, visited, depth + 1)
                if target then return target end
            end
        end
        return nil
    end

    local function relocateCallbacks(callbackID)
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(callbackID, false)
        end)

        for _, callback in ipairs(callbacks) do
            local original = callback.Function
            local target = callback.Mod == FiendFolio
                and findTarget(original, relocationTargets, nil, 0) or nil
            if target then
                callback.Function = function(owner, effect, ...)
                    if online.isConnected() then return end
                    return original(owner, effect, ...)
                end

                context.mod:AddCallback(
                    ModCallbacks.MC_POST_EFFECT_UPDATE,
                    function(_, effect)
                        if online.isConnected() then
                            original(FiendFolio, effect)
                        end
                    end,
                    callback.Param
                )

                patched[#patched + 1] = target.name
            end
        end
    end

    local function guardRenderCleanup()
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_POST_EFFECT_RENDER, false)
        end)

        for _, callback in ipairs(callbacks) do
            local original = callback.Function
            local target = callback.Mod == FiendFolio
                and findTarget(original, guardedTargets, nil, 0) or nil
            if target then
                callback.Function = function(owner, effect, ...)
                    if online.isConnected() then
                        local parent = effect.Parent
                        if not (parent and parent:Exists()) then return end
                    end
                    return original(owner, effect, ...)
                end

                context.mod:AddCallback(
                    ModCallbacks.MC_POST_EFFECT_UPDATE,
                    function(_, effect)
                        if not online.isConnected() then return end
                        local parent = effect.Parent
                        if not (parent and parent:Exists()) then effect:Remove() end
                    end,
                    callback.Param
                )

                patched[#patched + 1] = target.name
            end
        end
    end

    function self.install()
        if installed or not FiendFolio then return false end

        relocateCallbacks(ModCallbacks.MC_PRE_EFFECT_RENDER)
        relocateCallbacks(ModCallbacks.MC_POST_EFFECT_RENDER)
        guardRenderCleanup()

        table.sort(patched)
        installed = #patched >= #relocationTargets + #guardedTargets
        context.log(string.format(
            "FF_RENDER_EFFECT_SYNC_PATCHED callbacks=%d handlers=%s",
            #patched,
            #patched > 0 and table.concat(patched, ",") or "none"))
        return #patched > 0
    end

    return self
end

return RenderEffectSync
