local GameplayCommands = {}

function GameplayCommands.new(context)
    local self = {}

    local function parseCollectibleId(parameters)
        local token = tostring(parameters or ""):match("^%s*([^%s]+)")
        if not token then return nil end
        token = token:lower():gsub("^c", "")
        local id = tonumber(token)
        if not id or id < 1 or id ~= math.floor(id) then return nil end
        return id
    end

    function self.execute(_, name, parameters)
        if name ~= "spawnitem" then return end

        local id = parseCollectibleId(parameters)
        if not id then
            context.console("Usage: spawnitem <collectible ID>")
            return
        end

        if context.game:GetNumPlayers() == 0 then
            context.console("spawnitem can only be used during a run")
            return
        end

        local item = context.safe(nil, function()
            return Isaac.GetItemConfig():GetCollectible(id)
        end)
        if not item then
            context.console("Unknown collectible ID: " .. tostring(id))
            return
        end

        local position = context.game:GetRoom():GetCenterPos()
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE,
            id, position, Vector.Zero, nil)
        context.console("Spawned collectible " .. tostring(id) .. " in the room center")
    end

    return self
end

return GameplayCommands