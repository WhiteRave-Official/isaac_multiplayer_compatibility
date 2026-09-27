local FractionalOwnerSync = {}

function FractionalOwnerSync.new(context, online)
    local self = {}
    local tools = include("imc.patches.fiend_folio.callback_tools")
    local installed = false
    local activeOwner = nil
    local wrappedCallbacks = setmetatable({}, { __mode = "k" })
    local wrappedCollect = setmetatable({}, { __mode = "k" })
    local ownerSources = {
        "players/dumb/mi.lua",
        "connor/pickups/platinum_penny.lua",
        "connor/pickups/lil_penny.lua",
        "erfly/items/100_percent_orange_juice.lua",
        "erfly/items/glizzy.lua",
        "erfly/familiars/timeismoney.lua",
        "pixelplz/trinkets/plushiegreed.lua",
        "xalum/pickups/medley_pickup_effects/cursed_penny.lua",
        "xalum/items/pak_choi.lua",
        "ferrium/items/trinkets/bonuspennies.lua"
    }

    local function playerFrom(value)
        if type(value) ~= "userdata" then return nil end
        local player = context.safe(nil, function() return value:ToPlayer() end)
        if player then return player end
        local familiar = context.safe(nil, function() return value:ToFamiliar() end)
        return familiar and familiar.Player or nil
    end

    local function ownerFrom(...)
        for index = 1, select("#", ...) do
            local player = playerFrom(select(index, ...))
            if player then return player end
        end
        return nil
    end

    local function withOwner(owner, callback, ...)
        local previous = activeOwner
        activeOwner = owner or previous
        local result = table.pack(xpcall(callback, debug.traceback, ...))
        activeOwner = previous
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    local function withIsaacPlayer(owner, callback, ...)
        if not owner then return callback(...) end
        local previous = Isaac.GetPlayer
        Isaac.GetPlayer = function(index)
            if index == nil or index == 0 then return owner end
            return previous(index)
        end
        local result = table.pack(xpcall(callback, debug.traceback, ...))
        Isaac.GetPlayer = previous
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    local function isOwnerCallback(fn)
        for _, source in ipairs(ownerSources) do
            if tools.find(fn, source) then return true end
        end
        return false
    end

    local function wrapScheduledOwner()
        local original = FiendFolio.scheduleForUpdate
        if type(original) ~= "function" then return false end
        FiendFolio.scheduleForUpdate = function(callback, ...)
            local owner = activeOwner
            if not online.isConnected() or not owner or type(callback) ~= "function" then
                return original(callback, ...)
            end
            local args = table.pack(...)
            return original(function(...)
                return withOwner(owner, callback, ...)
            end, table.unpack(args, 1, args.n))
        end
        return true
    end

    local function wrapResourceFunction(name)
        local original = FiendFolio[name]
        if type(original) ~= "function" then return false end
        FiendFolio[name] = function(...)
            local owner = ownerFrom(...) or activeOwner
            if not online.isConnected() or not owner then return original(...) end
            return withIsaacPlayer(owner, original, ...)
        end
        return true
    end

    local function wrapCallbacks()
        local count = 0
        local seen = {}
        for _, callbackID in pairs(ModCallbacks) do
            if type(callbackID) == "number" and not seen[callbackID] then
                seen[callbackID] = true
                local callbacks = context.safe({}, function()
                    return Isaac.GetCallbacks(callbackID, false)
                end)
                for _, callback in ipairs(callbacks) do
                    if callback.Mod == FiendFolio and type(callback.Function) == "function"
                    and not wrappedCallbacks[callback]
                    and isOwnerCallback(callback.Function) then
                        local original = callback.Function
                        callback.Function = function(owner, ...)
                            if not online.isConnected() then return original(owner, ...) end
                            return withOwner(ownerFrom(...), original, owner, ...)
                        end
                        wrappedCallbacks[callback] = true
                        count = count + 1
                    end
                end
            end
        end
        return count
    end

    local function wrapPickupCollectors()
        local count = 0
        local definitions = CustomHealthAPI and CustomHealthAPI.PersistentData
            and CustomHealthAPI.PersistentData.PickupDefinitions or {}
        for _, bySubtype in pairs(definitions) do
            for _, definition in pairs(bySubtype) do
                local original = definition.OnCollect
                if type(original) == "function" and not wrappedCollect[definition]
                and (tools.find(original, "connor/pickups/lil_penny.lua")
                    or tools.find(original, "connor/pickups/platinum_penny.lua")) then
                    definition.OnCollect = function(player, ...)
                        if not online.isConnected() then return original(player, ...) end
                        return withOwner(player, original, player, ...)
                    end
                    wrappedCollect[definition] = true
                    count = count + 1
                end
            end
        end
        return count
    end

    function self.install()
        if installed or not FiendFolio then return false end
        local functions = 0
        for _, name in ipairs({
            "AddFractionalCoins", "AddFractionalBombs",
            "AddFractionalKeys", "AddFractionalMana", "AddPlatinumCredit"
        }) do
            if wrapResourceFunction(name) then functions = functions + 1 end
        end
        local scheduled = wrapScheduledOwner() and 1 or 0
        local callbacks = wrapCallbacks()
        local collectors = wrapPickupCollectors()
        installed = functions >= 4
        context.log(string.format(
            "FF_FRACTIONAL_OWNER_SYNC_PATCHED functions=%d callbacks=%d collectors=%d scheduled=%d",
            functions, callbacks, collectors, scheduled))
        return installed
    end

    return self
end

return FractionalOwnerSync
