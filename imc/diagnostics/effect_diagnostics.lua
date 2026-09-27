local EffectDiagnostics = {}

function EffectDiagnostics.new(context, online, performance)
    local self = {}
    local SAMPLE_INTERVAL = 120
    local PERSISTENT_AGE = 60
    local STATE_LOG_INTERVAL = 300
    local TYPE_EFFECT = EntityType.ENTITY_EFFECT
    local trackedVariants = {}
    local firstSeen = {}
    local announced = {}
    local lastDigest = ""
    local lastStateLogFrame = -STATE_LOG_INTERVAL
    local roomKey = "none"

    local function track(name)
        local variant = EffectVariant[name]
        if type(variant) == "number" then
            trackedVariants[variant] = name
        end
    end

    track("WISP")
    track("TINY_FLY")
    track("TINY_BUG")
    track("WALL_BUG")
    track("BEETLE")
    track("WORM")
    track("BUTTERFLY")
    track("DUST_CLOUD")
    track("SMOKE_CLOUD")
    track("DARK_BALL_SMOKE_PARTICLE")

    local function currentRoomKey()
        local level = context.game:GetLevel()
        return table.concat({
            context.safe(0, function() return level:GetStage() end),
            context.safe(0, function() return level:GetCurrentRoomIndex() end),
            context.safe(0, function() return level:GetDimension() end),
            context.safe(0, function() return context.game:GetRoom():GetSpawnSeed() end)
        }, ":")
    end

    local function resetRoom()
        firstSeen = {}
        announced = {}
        lastDigest = ""
        lastStateLogFrame = -STATE_LOG_INTERVAL
        roomKey = currentRoomKey()
    end

    local function effectKey(effect)
        return table.concat({
            context.safe(0, function() return effect.Variant end),
            context.safe(0, function() return effect.SubType end)
        }, ".")
    end

    local function seedKey(effect)
        return table.concat({
            effectKey(effect),
            context.safe(0, function() return effect.InitSeed end)
        }, ":")
    end

    local function update()
        if not online.isConnected() then return end

        local gameFrame = context.game:GetFrameCount()
        if gameFrame % SAMPLE_INTERVAL ~= 0 then return end
        if roomKey ~= currentRoomKey() then resetRoom() end

        local started = performance and performance.begin()
        local roomFrame = context.game:GetRoom():GetFrameCount()
        local counts = {}
        local names = {}
        for _, entity in ipairs(Isaac.GetRoomEntities()) do
            if entity.Type == TYPE_EFFECT then
                local effect = entity:ToEffect()
                if effect then
                    local key = effectKey(effect)
                    local seed = seedKey(effect)
                    firstSeen[seed] = firstSeen[seed] or roomFrame
                    local age = roomFrame - firstSeen[seed]
                    local trackedName = trackedVariants[effect.Variant]
                    if trackedName or age >= PERSISTENT_AGE then
                        counts[key] = (counts[key] or 0) + 1
                        names[key] = trackedName or "CUSTOM"
                        if not announced[key] then
                            context.log(string.format(
                                "EFFECT_OBSERVED room=%s frame=%d variant=%s id=%s persistent=%s",
                                roomKey, roomFrame, names[key], key,
                                tostring(age >= PERSISTENT_AGE)))
                            announced[key] = true
                        end
                    end
                end
            end
        end

        local records = {}
        for key, count in pairs(counts) do
            records[#records + 1] = string.format("%s:%s=%d", names[key], key, count)
        end
        table.sort(records)
        local digest = table.concat(records, ",")
        if digest ~= lastDigest and roomFrame - lastStateLogFrame >= STATE_LOG_INTERVAL then
            context.log(string.format(
                "EFFECT_STATE room=%s frame=%d effects=%s",
                roomKey, roomFrame, digest ~= "" and digest or "none"))
            lastDigest = digest
            lastStateLogFrame = roomFrame
        end
        if performance then performance.finish("imc.effect_scan", started) end
    end

    function self.install()
        context.mod:AddCallback(ModCallbacks.MC_POST_UPDATE, update)

        local trackedCount = 0
        for _ in pairs(trackedVariants) do trackedCount = trackedCount + 1 end
        context.log(string.format(
            "EFFECT_DIAGNOSTICS_INSTALLED sample=%d persistent_age=%d state_log_interval=%d tracked=%d",
            SAMPLE_INTERVAL, PERSISTENT_AGE, STATE_LOG_INTERVAL, trackedCount))
    end

    function self.beginRun()
        resetRoom()
    end

    function self.newRoom()
        resetRoom()
    end

    return self
end

return EffectDiagnostics
