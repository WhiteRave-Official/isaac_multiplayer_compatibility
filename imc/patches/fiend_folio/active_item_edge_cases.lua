local ActiveItemEdgeCases = {}

function ActiveItemEdgeCases.new(context, online)
    local self = {}
    local tools = include("imc.patches.fiend_folio.callback_tools")
    local installed = false

    local function withOverride(container, key, replacement, callback, ...)
        local previous = container[key]
        container[key] = replacement
        local arguments = table.pack(...)
        local errorHandler = debug and debug.traceback or tostring
        local result = table.pack(xpcall(function()
            return callback(table.unpack(arguments, 1, arguments.n))
        end, errorHandler))
        container[key] = previous
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    local function patchSculptedPepper()
        local item = context.safe(0, function()
            return FiendFolio.ITEM.COLLECTIBLE.SCULPTED_PEPPER
        end)
        local statue = context.safe(nil, function() return FiendFolio.FF.PepperStatue end)
        if item == 0 or not statue then return 0 end

        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_USE_ITEM, false)
        end)
        local patched = 0
        for _, callback in ipairs(callbacks) do
            if callback.Mod == FiendFolio and callback.Param == item then
                local original = callback.Function
                callback.Function = function(owner, collectible, rng, player, flags, ...)
                    if not online.isConnected() then
                        return original(owner, collectible, rng, player, flags, ...)
                    end
                    if flags & UseFlag.USE_CARBATTERY > 0 then return end
                    rng = rng or player:GetCollectibleRNG(item)

                    for _, entity in ipairs(Isaac.FindByType(statue.ID, statue.Var)) do
                        entity:Kill()
                    end

                    local room = context.game:GetRoom()
                    local gridSize = math.max(room:GetGridSize(), 1)
                    local judasBirthright = player:GetPlayerType() == PlayerType.PLAYER_JUDAS
                        and player:HasCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT)
                    local count = player:HasCollectible(CollectibleType.COLLECTIBLE_CAR_BATTERY)
                        and 2 or 1
                    for index = 1, count do
                        local gridPosition = room:GetGridPosition(rng:RandomInt(gridSize))
                        local position = Isaac.GetFreeNearPosition(gridPosition, 10)
                        local target = FiendFolio:GetClosest(player.Position,
                            FiendFolio:GetAllEnemies(function(_, npc)
                                return not (npc:HasEntityFlags(EntityFlag.FLAG_NO_STATUS_EFFECTS)
                                    or npc:HasEntityFlags(EntityFlag.FLAG_NO_TARGET)
                                    or npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY)
                                    or npc:IsBoss())
                            end))
                        if target and index == 1
                        and (rng:RandomInt(3) == 0 or judasBirthright) then
                            position = target.Position + target.Velocity * 8
                        end
                        local spawned = Isaac.Spawn(statue.ID, statue.Var,
                            rng:RandomInt(3), position, Vector.Zero, player)
                        spawned.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
                        FiendFolio:GetEntityData(spawned).StatuePlayer = player
                    end
                    return true
                end
                patched = patched + 1
            end
        end
        return patched
    end

    local function deterministicWarHornPosition(familiar, sequence)
        local room = context.game:GetRoom()
        local gridSize = math.max(room:GetGridSize(), 1)
        local seed = context.safe(1, function() return familiar.InitSeed end)
        local period = math.floor(context.safe(0, function()
            return familiar.FrameCount
        end) / 90)
        local hash = context.mix(math.abs(seed or 1) % context.modulus, period)
        hash = context.mix(hash, sequence)
        local position = room:GetGridPosition(hash % gridSize)
        return room:FindFreeTilePosition(position, 20)
    end

    local function patchWarHornMovement()
        return tools.patch(context, ModCallbacks.MC_PRE_FAMILIAR_UPDATE,
            "ffscripts/xalum/items/the_war_horn.lua", 455,
            function(original)
                return function(owner, familiar, ...)
                    local data = FiendFolio:GetEntityData(familiar)
                    if not online.isConnected() or not data.warHornParams then
                        return original(owner, familiar, ...)
                    end
                    local sequence = 0
                    return withOverride(Isaac, "GetRandomPosition", function()
                        sequence = sequence + 1
                        return deterministicWarHornPosition(familiar, sequence)
                    end, original, owner, familiar, ...)
                end
            end)
    end

    local function patchWarHornSoul()
        local original = FiendFolio.SpawnWarHornSoul
        if type(original) ~= "function" then return 0 end
        FiendFolio.SpawnWarHornSoul = function(familiar, ...)
            if not online.isConnected() then return original(familiar, ...) end
            local seed = context.safe(1, function() return familiar.InitSeed end)
            local frame = context.game:GetFrameCount()
            local value = context.mix(math.abs(seed or 1) % context.modulus, frame)
            return withOverride(math, "random", function(lower, upper)
                if lower == nil then return (value % 1000000) / 1000000 end
                if upper == nil then return value % lower + 1 end
                return lower + value % (upper - lower + 1)
            end, original, familiar, ...)
        end
        return 1
    end

    function self.install()
        if installed or not FiendFolio then return false end
        local sculptedPepper = patchSculptedPepper()
        local warHornMovement = patchWarHornMovement()
        local warHornSoul = patchWarHornSoul()
        installed = sculptedPepper > 0 and warHornMovement > 0 and warHornSoul > 0
        context.log(string.format(
            "FF_ACTIVE_ITEM_EDGE_PATCHED sculpted_pepper=%d war_horn_movement=%d war_horn_soul=%d",
            sculptedPepper, warHornMovement, warHornSoul))
        return sculptedPepper + warHornMovement + warHornSoul > 0
    end

    return self
end

return ActiveItemEdgeCases