local TrinketEdgeCases = {}

function TrinketEdgeCases.new(context, online, rngService, native)
    local self = {}
    local tools = include("imc.patches.fiend_folio.callback_tools")
    local pendingGluttonyHearts = setmetatable({}, { __mode = "k" })
    local transformed = setmetatable({}, { __mode = "k" })
    local streams = {}
    local installed = false
    local counts = {
        plushiePickup = 0,
        plushieHealth = 0,
        thankYouFossil = 0,
        circadian = 0,
        massiveAmethyst = 0,
        twinkle = 0,
        ammoClip = 0
    }

    local function argumentIdentity(...)
        for index = 1, select("#", ...) do
            local value = select(index, ...)
            if type(value) == "userdata" then
                local seed = context.safe(nil, function() return value.InitSeed end)
                if seed and seed ~= 0 then return tostring(seed) end
            end
        end
        return "global"
    end

    local function wrapDirect(original, identity)
        if native and native.isAvailable() then
            return native.wrapCallback(original, identity, false, identity)
        end
        return function(...)
            if not online.isConnected() then return original(...) end
            local key = identity .. ":" .. argumentIdentity(...)
            local stream = streams[key]
            if not stream then
                stream = rngService.create(key, 35)
                streams[key] = stream
            end
            local result = rngService.scope(stream, key, original, ...)
            return table.unpack(result, 1, result.n)
        end
    end

    local function deterministicMinute()
        local seed = context.safe(0, function()
            return context.game:GetSeeds():GetStartSeed()
        end)
        local elapsed = math.floor(context.game:GetFrameCount() / 1800)
        return (math.abs(seed) + elapsed) % 1440
    end

    local function withDeterministicClock(callback, ...)
        local minute = deterministicMinute()
        local previousTime = os.time
        local previousDate = os.date
        os.time = function() return minute * 60 end
        os.date = function(format, value)
            if format == "*t" then
                return { hour = math.floor(minute / 60), min = minute % 60 }
            end
            return previousDate(format, value)
        end
        local arguments = table.pack(...)
        local result = table.pack(xpcall(function()
            return callback(table.unpack(arguments, 1, arguments.n))
        end, debug and debug.traceback or tostring))
        os.time = previousTime
        os.date = previousDate
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    local function redHeartType(pickup)
        local definition = CustomHealthAPI.Library.GetPickupDefinition(
            pickup.Variant, pickup.SubType)
        if not definition or not definition.IsHeart or not definition.HealthKeys then
            return nil
        end
        for _, heartType in pairs(definition.HealthKeys) do
            if CustomHealthAPI.Library.GetInfoOfKey(heartType, "Type")
            == CustomHealthAPI.Enums.HealthTypes.RED then
                return heartType
            end
        end
        return nil
    end

    local function replacePlushiePickup(callback)
        callback.Function = function(owner, pickup, collider, ...)
            if not online.isConnected() then
                return FiendFolio.PlushieGluttonyHeartPickup(
                    owner, pickup, collider, ...)
            end
            local player = collider and collider:ToPlayer()
            local heartType = pickup and redHeartType(pickup)
            if not player or not heartType then return end
            pendingGluttonyHearts[player] = heartType
            FiendFolio.scheduleForUpdate(function()
                if pendingGluttonyHearts[player] == heartType then
                    pendingGluttonyHearts[player] = nil
                end
            end, 0)
        end
        counts.plushiePickup = counts.plushiePickup + 1
    end

    local function replacePlushieHealth(callback)
        callback.Function = function(owner, player, heartType, amount, ...)
            if not online.isConnected() then
                return FiendFolio.PlushieGluttonyHeartAdd(
                    owner, player, heartType, amount, ...)
            end
            if pendingGluttonyHearts[player] ~= heartType then return end
            pendingGluttonyHearts[player] = nil

            local trinket = FiendFolio.ITEM.TRINKET.PLUSHIE_GLUTTONY
            local rng = player:GetTrinketRNG(trinket)
            local multiplier = PlayerManager.GetTotalTrinketMultiplier(trinket)
            local chance = 85 + (multiplier - 1) * 5
            if FiendFolio:Random(nil, nil, rng) > chance / 100 then return end

            local position = context.game:GetRoom():FindFreePickupSpawnPosition(
                Isaac.GetRandomPosition())
            local heart = Isaac.Spawn(EntityType.ENTITY_PICKUP,
                PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF,
                position, Vector.Zero, player)
            heart:GetSprite():SetFrame(7)
            local effect = Isaac.Spawn(EntityType.ENTITY_EFFECT,
                EffectVariant.BLOOD_EXPLOSION, 2, heart.Position,
                Vector.Zero, heart):GetSprite()
            effect.Offset = Vector(0, -8)
            effect.PlaybackSpeed = 1.25
        end
        counts.plushieHealth = counts.plushieHealth + 1
    end

    local function replaceThankYouFossil(callback)
        local original = callback.Function
        callback.Function = function(owner, player, ...)
            if not online.isConnected() or not player then
                return original(owner, player, ...)
            end
            local previous = Isaac.GetPlayer
            Isaac.GetPlayer = function(index)
                if index == nil or index == 0 then return player end
                return previous(index)
            end
            local arguments = table.pack(...)
            local result = table.pack(xpcall(function()
                return original(owner, player,
                    table.unpack(arguments, 1, arguments.n))
            end, debug and debug.traceback or tostring))
            Isaac.GetPlayer = previous
            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end
        counts.thankYouFossil = counts.thankYouFossil + 1
    end

    local function replaceCircadian(callback)
        local original = callback.Function
        callback.Function = function(...)
            if not online.isConnected() then return original(...) end
            return withDeterministicClock(original, ...)
        end
        counts.circadian = counts.circadian + 1
    end

    function self.transform(callback)
        if transformed[callback] or type(callback.Function) ~= "function" then
            return false
        end
        local fn = callback.Function
        if fn == FiendFolio.PlushieGluttonyHeartPickup then
            replacePlushiePickup(callback)
        elseif fn == FiendFolio.PlushieGluttonyHeartAdd then
            replacePlushieHealth(callback)
        elseif fn == FiendFolio.thankYouFossilPeffectUpdate then
            replaceThankYouFossil(callback)
        elseif fn == FiendFolio.CircadianRhythmStats
        or fn == FiendFolio.CircadianRhythmDamageTears
        or fn == FiendFolio.CircadianRhythmUpdate then
            replaceCircadian(callback)
        else
            return false
        end
        transformed[callback] = true
        return true
    end

    function self.install()
        if installed or not FiendFolio then return false end
        counts.massiveAmethyst = tools.patch(context,
            ModCallbacks.MC_POST_SLOT_UPDATE,
            "ffscripts/xalum/items/massive_amethyst.lua", nil,
            function(original, callback)
                return wrapDirect(original,
                    "ff-trinket-direct:massive-amethyst:"
                    .. tostring(callback.Param or "all"))
            end)
        counts.twinkle = tools.patch(context,
            ModCallbacks.MC_POST_EFFECT_UPDATE,
            "ffscripts/jd/items/twinkleofcontagion.lua", 95,
            function(original)
                return wrapDirect(original, "ff-trinket-direct:twinkle-aura")
            end)
        counts.ammoClip = tools.patch(context,
            ModCallbacks.MC_ENTITY_TAKE_DMG,
            "ffscripts/taiga/trinkets/ammoclip.lua", 326,
            function(original)
                return wrapDirect(original, "ff-trinket-direct:ammo-clip-damage")
            end)
        installed = true
        context.log(string.format(
            "FF_TRINKET_DIRECT_PATCHED massive_amethyst=%d twinkle=%d ammo_clip=%d",
            counts.massiveAmethyst, counts.twinkle, counts.ammoClip))
        return counts.massiveAmethyst + counts.twinkle + counts.ammoClip > 0
    end

    function self.summary()
        return string.format(
            "plushie_pickup=%d plushie_health=%d thank_you_fossil=%d circadian=%d",
            counts.plushiePickup, counts.plushieHealth,
            counts.thankYouFossil, counts.circadian)
    end

    function self.reset()
        pendingGluttonyHearts = setmetatable({}, { __mode = "k" })
        streams = {}
    end

    return self
end

return TrinketEdgeCases
