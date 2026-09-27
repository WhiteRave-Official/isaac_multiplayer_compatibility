local StageAPIRNG = {}

function StageAPIRNG.new(context, online, rngService, performance)
    local self = {}
    local streams = {}
    local wrappedCallbacks = setmetatable({}, { __mode = "k" })
    local callbackHooksInstalled = false
    local installLogged = false
    local nextHandlerOrdinal = {}

    local function isLocalOnlyCallback(callbackID)
        local name = tostring(callbackID)
        return name:find("RENDER", 1, true) ~= nil
            or name:find("HUD", 1, true) ~= nil
    end

    local function stableValue(value)
        if value == nil then return "nil" end
        if type(value) == "number" or type(value) == "boolean" or type(value) == "string" then
            return tostring(value)
        end
        return type(value)
    end

    local function callbackIdentity(callbackID, handlerOrdinal, callback)
        local params = {}
        for index, value in ipairs(callback.Params or {}) do
            params[index] = stableValue(value)
        end
        return table.concat({
            tostring(callbackID),
            handlerOrdinal,
            callback.Priority or 0,
            table.concat(params, ".")
        }, ":")
    end

    local function argumentIdentity(...)
        local parts = {}
        for index = 1, select("#", ...) do
            local value = select(index, ...)
            if type(value) == "userdata" then
                local ok, seed = pcall(function() return value.InitSeed end)
                if ok and type(seed) == "number" and seed ~= 0 then
                    parts[#parts + 1] = table.concat({
                        "entity", value.Type or 0, value.Variant or 0,
                        value.SubType or 0, seed
                    }, ".")
                end
            elseif type(value) == "table" then
                local data = value.Data
                if type(data) == "table" and data.Type ~= nil then
                    parts[#parts + 1] = table.concat({
                        "roomEntity", data.Type or 0, data.Variant or 0,
                        data.SubType or 0, value.PersistentIndex or 0
                    }, ".")
                elseif value.Layout and value.Layout.Name then
                    parts[#parts + 1] = table.concat({
                        "room", value.Layout.Name, value.Layout.Variant or 0,
                        value.SpawnSeed or 0
                    }, ".")
                end
            elseif type(value) == "number" or type(value) == "string" then
                parts[#parts + 1] = index .. "." .. tostring(value)
            end
        end
        return #parts > 0 and table.concat(parts, ":") or "global"
    end

    local function streamFor(identity, ...)
        local key = identity .. ":" .. argumentIdentity(...)
        local stream = streams[key]
        if not stream then
            stream = rngService.create("fiendfolio-stageapi:" .. key, 35)
            streams[key] = stream
        end
        return stream, key
    end

    local function wrap(original, identity, metricName)
        return function(...)
            if not online.isConnected() then return original(...) end

            local profiling = performance and performance.isDetailed()
            local sampled = profiling and performance.shouldSample()
            local started = sampled and performance.begin()
            if profiling then performance.count(metricName) end
            local stream, streamKey = streamFor(identity, ...)
            local result = rngService.scope(stream, streamKey, original, ...)
            if sampled then performance.sample(metricName, started) end
            return table.unpack(result, 1, result.n)
        end
    end

    local function wrapRecord(callbackID, callback)
        if callback.ModID ~= "FiendFolio"
        or isLocalOnlyCallback(callbackID)
        or wrappedCallbacks[callback]
        or type(callback.Function) ~= "function" then
            return false
        end

        local ordinal = (nextHandlerOrdinal[callbackID] or 0) + 1
        nextHandlerOrdinal[callbackID] = ordinal
        callback.Function = wrap(
            callback.Function,
            callbackIdentity(callbackID, ordinal, callback),
            "ff_stageapi." .. tostring(callbackID))
        wrappedCallbacks[callback] = true
        return true
    end

    function self.install()
        if not StageAPI or type(StageAPI.Callbacks) ~= "table" then return 0 end

        local callbackIDs = {}
        for callbackID in pairs(StageAPI.Callbacks) do
            callbackIDs[#callbackIDs + 1] = callbackID
        end
        table.sort(callbackIDs, function(a, b) return tostring(a) < tostring(b) end)

        local total = 0
        local newlyWrapped = 0
        local groups = 0
        for _, callbackID in ipairs(callbackIDs) do
            local groupHasFiendFolio = false
            for _, callback in ipairs(StageAPI.Callbacks[callbackID]) do
                if callback.ModID == "FiendFolio" then
                    groupHasFiendFolio = true
                    if wrapRecord(callbackID, callback) then
                        newlyWrapped = newlyWrapped + 1
                    end
                    if wrappedCallbacks[callback] then total = total + 1 end
                end
            end
            if groupHasFiendFolio then groups = groups + 1 end
        end

        if not installLogged or newlyWrapped > 0 then
            context.log(string.format(
                "FF_STAGEAPI_RNG_PATCHED handlers=%d callback_ids=%d new=%d",
                total, groups, newlyWrapped))
            installLogged = true
        end
        return total
    end

    local function installCallbackHook()
        if callbackHooksInstalled
        or not StageAPI
        or type(StageAPI.AddCallback) ~= "function" then
            return
        end

        local rawAddCallback = StageAPI.AddCallback
        StageAPI.AddCallback = function(modID, callbackID, priority, fn, ...)
            local result = rawAddCallback(modID, callbackID, priority, fn, ...)
            if modID == "FiendFolio" then self.install() end
            return result
        end
        callbackHooksInstalled = true
    end

    function self.start()
        rngService.installGlobals()
        installCallbackHook()
        return self.install()
    end

    function self.reset()
        streams = {}
    end

    return self
end

return StageAPIRNG