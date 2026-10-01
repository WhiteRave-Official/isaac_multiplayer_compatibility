local Performance = {}

function Performance.new(context, online, native)
    local self = {}
    local profileClock = os and os.clock
    local REPORT_TICKS = 300
    local SAMPLE_RATE = 64
    local enabled = true
    local detailed = false
    local wasActive = false
    local updateCount = 0
    local renderCount = 0
    local sampleSequence = 0
    local periodStarted = Isaac.GetTime()
    local lastUpdateTime
    local lastRenderTime
    local maxUpdateGap = 0
    local maxRenderGap = 0
    local slowUpdates = 0
    local slowRenders = 0
    local memoryStarted = collectgarbage("count")
    local metrics = {}

    local function profileTime()
        return profileClock and profileClock() * 1000 or Isaac.GetTime()
    end

    local function metric(name)
        local value = metrics[name]
        if not value then
            value = { calls = 0, samples = 0, sampleMs = 0, maxMs = 0 }
            metrics[name] = value
        end
        return value
    end

    local function resetPeriod(now)
        updateCount = 0
        renderCount = 0
        periodStarted = now or Isaac.GetTime()
        lastUpdateTime = nil
        lastRenderTime = nil
        maxUpdateGap = 0
        maxRenderGap = 0
        slowUpdates = 0
        slowRenders = 0
        memoryStarted = collectgarbage("count")
        metrics = {}
        if native then native.resetProfiler() end
    end

    local function entitySummary()
        local counts = {
            total = 0, npc = 0, effect = 0, tear = 0,
            projectile = 0, pickup = 0, familiar = 0
        }
        local variants = {}
        for _, entity in ipairs(Isaac.GetRoomEntities()) do
            counts.total = counts.total + 1
            if entity.Type >= 10 and entity.Type < EntityType.ENTITY_EFFECT then counts.npc = counts.npc + 1
            elseif entity.Type == EntityType.ENTITY_EFFECT then counts.effect = counts.effect + 1
            elseif entity.Type == EntityType.ENTITY_TEAR then counts.tear = counts.tear + 1
            elseif entity.Type == EntityType.ENTITY_PROJECTILE then counts.projectile = counts.projectile + 1
            elseif entity.Type == EntityType.ENTITY_PICKUP then counts.pickup = counts.pickup + 1
            elseif entity.Type == EntityType.ENTITY_FAMILIAR then counts.familiar = counts.familiar + 1 end

            local key = tostring(entity.Type) .. "." .. tostring(entity.Variant)
            variants[key] = (variants[key] or 0) + 1
        end

        local top = {}
        for id, count in pairs(variants) do
            top[#top + 1] = { id = id, count = count }
        end
        table.sort(top, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            return a.id < b.id
        end)
        local records = {}
        for index = 1, math.min(6, #top) do
            records[index] = top[index].id .. "=" .. top[index].count
        end
        return counts, table.concat(records, ",")
    end

    local function report(reason)
        local now = Isaac.GetTime()
        local elapsedMs = math.max(1, now - periodStarted)
        local elapsedSeconds = elapsedMs / 1000
        local memoryNow = collectgarbage("count")
        local counts, topEntities = entitySummary()

        local level = context.game:GetLevel()
        local room = context.game:GetRoom()
        context.log(string.format(
            "PERF_STATE reason=%s seconds=%.2f tps=%.2f fps=%.2f stage=%d room=%d room_frame=%d update_max_ms=%d render_max_ms=%d slow_updates=%d slow_renders=%d lua_kb=%.0f lua_delta_kb=%+.0f entities=%d npc=%d effects=%d tears=%d projectiles=%d pickups=%d familiars=%d top=%s",
            tostring(reason), elapsedSeconds, updateCount / elapsedSeconds,
            renderCount / elapsedSeconds, level:GetStage(),
            level:GetCurrentRoomIndex(), room:GetFrameCount(), maxUpdateGap, maxRenderGap,
            slowUpdates, slowRenders, memoryNow, memoryNow - memoryStarted,
            counts.total, counts.npc, counts.effect, counts.tear,
            counts.projectile, counts.pickup, counts.familiar,
            topEntities ~= "" and topEntities or "none"))

        local hot = {}
        for name, value in pairs(metrics) do
            local average = value.samples > 0 and value.sampleMs / value.samples or 0
            hot[#hot + 1] = {
                name = name,
                calls = value.calls,
                samples = value.samples,
                average = average,
                maximum = value.maxMs,
                estimated = average * value.calls / elapsedSeconds
            }
        end
        table.sort(hot, function(a, b)
            if a.estimated ~= b.estimated then return a.estimated > b.estimated end
            return a.name < b.name
        end)
        for index = 1, math.min(8, #hot) do
            local value = hot[index]
            context.log(string.format(
                "PERF_HOT rank=%d name=%s calls=%d samples=%d avg_ms=%.3f max_ms=%.3f estimated_ms_s=%.2f",
                index, value.name, value.calls, value.samples,
                value.average, value.maximum, value.estimated))
        end
        if native and native.isAvailable() then
            local nativeHot = {}
            for identity, value in pairs(native.profilerSnapshot()) do
                nativeHot[#nativeHot + 1] = {
                    identity = identity,
                    calls = value.calls or 0,
                    rngCallbacks = value.rng_callbacks or 0,
                    milliseconds = value.milliseconds or 0
                }
            end
            table.sort(nativeHot, function(a, b)
                if a.milliseconds ~= b.milliseconds then
                    return a.milliseconds > b.milliseconds
                end
                return a.identity < b.identity
            end)
            for index = 1, math.min(12, #nativeHot) do
                local value = nativeHot[index]
                context.log(string.format(
                    "PERF_NATIVE rank=%d callback=%s calls=%d rng_callbacks=%d total_ms=%.3f ms_s=%.2f",
                    index, value.identity, value.calls, value.rngCallbacks,
                    value.milliseconds, value.milliseconds / elapsedSeconds))
            end
        end
        resetPeriod(now)
    end

    function self.begin()
        return profileTime()
    end

    function self.finish(name, started)
        local value = metric(name)
        value.calls = value.calls + 1
        local elapsed = math.max(0, profileTime() - started)
        value.samples = value.samples + 1
        value.sampleMs = value.sampleMs + elapsed
        value.maxMs = math.max(value.maxMs, elapsed)
    end

    function self.count(name, amount)
        local value = metric(name)
        value.calls = value.calls + (amount or 1)
    end

    function self.shouldSample()
        sampleSequence = sampleSequence + 1
        return sampleSequence % SAMPLE_RATE == 0
    end

    function self.sample(name, started)
        local value = metric(name)
        local elapsed = math.max(0, profileTime() - started)
        value.samples = value.samples + 1
        value.sampleMs = value.sampleMs + elapsed
        value.maxMs = math.max(value.maxMs, elapsed)
    end

    function self.update()
        local connected = online.isConnected()
        if not enabled or not connected then
            if wasActive then resetPeriod() end
            wasActive = false
            return
        end
        if not wasActive then
            resetPeriod()
            wasActive = true
        end

        local now = Isaac.GetTime()
        updateCount = updateCount + 1
        if lastUpdateTime then
            local gap = math.max(0, now - lastUpdateTime)
            maxUpdateGap = math.max(maxUpdateGap, gap)
            if gap >= 50 then slowUpdates = slowUpdates + 1 end
        end
        lastUpdateTime = now
        if updateCount >= REPORT_TICKS then report("interval") end
    end

    function self.render()
        if not enabled or not online.isConnected() then return end
        local now = Isaac.GetTime()
        renderCount = renderCount + 1
        if lastRenderTime then
            local gap = math.max(0, now - lastRenderTime)
            maxRenderGap = math.max(maxRenderGap, gap)
            if gap >= 34 then slowRenders = slowRenders + 1 end
        end
        lastRenderTime = now
    end

    function self.report(reason)
        report(reason or "manual")
    end

    function self.reset()
        sampleSequence = 0
        wasActive = false
        resetPeriod()
    end

    function self.setEnabled(value)
        enabled = value
        wasActive = false
        resetPeriod()
    end

    function self.isEnabled()
        return enabled
    end

    function self.setDetailed(value)
        detailed = value == true
        metrics = {}
        sampleSequence = 0
    end

    function self.isDetailed()
        return detailed
    end

    return self
end

return Performance
