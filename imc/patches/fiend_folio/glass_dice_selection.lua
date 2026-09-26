local GlassDiceSelection = {}

function GlassDiceSelection.new(context, online, rngService)
    local self = {}
    local original
    local installed = false
    local streams = {}

    local function sortedKeys(values)
        local keys = {}
        for key in pairs(values or {}) do
            keys[#keys + 1] = key
        end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then return a < b end
            return tostring(a) < tostring(b)
        end)
        return keys
    end

    local function streamFor(usingSoftID, includeDiceShards, ignoreWeight)
        local roomSeed = context.safe(0, function()
            return context.game:GetLevel():GetCurrentRoomDesc().SpawnSeed
        end)
        local key = table.concat({
            roomSeed,
            usingSoftID and "soft" or "card",
            includeDiceShards and "shards" or "dice",
            ignoreWeight and "flat" or "weighted"
        }, ":")
        local stream = streams[key]
        if not stream then
            stream = rngService.create("fiendfolio-glass-dice:" .. key, 35)
            streams[key] = stream
        end
        return stream
    end

    local function sourceSeed(rng)
        return context.safe(0, function() return rng and rng:GetSeed() or 0 end)
    end

    local function pick(_, rng, usingSoftID, includeDiceShards, ignoreWeight)
        if not online.isConnected() then
            return original(FiendFolio, rng, usingSoftID, includeDiceShards, ignoreWeight)
        end

        local picker = WeightedOutcomePicker()
        local values = usingSoftID
            and FiendFolio.GlassDiceBySoftID
            or FiendFolio.GlassDiceBySubtype
        local weightOverride = ignoreWeight and 1 or nil

        -- Stable ordering keeps RNG deterministic; FF still decides availability.
        for _, die in ipairs(sortedKeys(values)) do
            local unlocked = context.safe(false, function()
                return FiendFolio:IsGlassDiceUnlocked(die, usingSoftID)
            end)
            if unlocked then
                picker:AddOutcomeWeight(
                    die,
                    weightOverride or FiendFolio.GlassDiceWeights[die] or 50)
            end
        end

        if includeDiceShards then
            for index = 1, #FiendFolio.DiceShards do
                picker:AddOutcomeWeight(
                    FiendFolio.DiceShards[index],
                    weightOverride or 25)
            end
        end

        local seed = sourceSeed(rng)
        if rng then
            context.safe(nil, function() rng:Next() end)
        end

        local result = picker:PickOutcome(
            streamFor(usingSoftID, includeDiceShards, ignoreWeight))
        context.log(string.format(
            "FF_GLASS_DICE_SELECTED frame=%d source_seed=%d mode=%s result=%s",
            context.game:GetFrameCount(), seed,
            usingSoftID and "soft" or "card", tostring(result)))
        return result
    end

    function self.install()
        if installed or not FiendFolio
        or type(FiendFolio.GetRandomGlassDice) ~= "function" then
            return false
        end

        original = FiendFolio.GetRandomGlassDice
        FiendFolio.GetRandomGlassDice = pick
        installed = true
        context.log("FF_GLASS_DICE_SELECTION_PATCHED")
        return true
    end

    function self.reset()
        streams = {}
    end

    return self
end

return GlassDiceSelection
