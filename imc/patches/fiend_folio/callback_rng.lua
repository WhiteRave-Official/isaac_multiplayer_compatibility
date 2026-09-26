local CallbackRNG = {}

function CallbackRNG.new(context, online, rngService)
    local self = {}
    local rawMathRandom = math.random
    local rawMathRandomSeed = math.randomseed
    local rawRandomVector = RandomVector
    local rawRandom = Random
    local streams = {}
    local wrappedCallbacks = setmetatable({}, { __mode = "k" })
    local wrappersByOriginal = setmetatable({}, { __mode = "k" })
    local originalByWrapper = setmetatable({}, { __mode = "k" })
    local rawAddPriorityCallback = Isaac.AddPriorityCallback
    local rawRemoveCallback = Isaac.RemoveCallback
    local callbackHooksInstalled = false
    local installLogged = false
    local nextHandlerOrdinal = {}
    local installing = false

    local function argumentIdentity(...)
        for index = 1, select("#", ...) do
            local value = select(index, ...)
            if type(value) == "userdata" then
                local ok, seed = pcall(function() return value.InitSeed end)
                if ok and type(seed) == "number" and seed ~= 0 then
                    local entityType = context.safe(0, function() return value.Type end)
                    local variant = context.safe(0, function() return value.Variant end)
                    local subtype = context.safe(0, function() return value.SubType end)
                    return table.concat({entityType, variant, subtype, seed}, ".")
                end
            end
        end
        return "global"
    end

    local function callbackIdentity(callbackID, handlerOrdinal, callback)
        return table.concat({
            callbackID,
            handlerOrdinal,
            callback.AddOrder or 0,
            callback.Param == nil and "none" or callback.Param
        }, ":")
    end

    local function streamFor(identity, ...)
        local key = identity .. ":" .. argumentIdentity(...)
        local stream = streams[key]
        if not stream then
            stream = rngService.create("fiendfolio-callback:" .. key, 35)
            streams[key] = stream
        end
        return stream, key
    end

    local function callRawMathRandom(lower, upper)
        if lower == nil then return rawMathRandom() end
        if upper == nil then return rawMathRandom(lower) end
        return rawMathRandom(lower, upper)
    end

    local function deterministicMathRandom(stream, lower, upper)
        if lower == nil then return stream:RandomFloat() end
        if upper == nil then
            if type(lower) ~= "number" or lower < 1 or lower % 1 ~= 0 then
                return callRawMathRandom(lower)
            end
            return stream:RandomInt(lower) + 1
        end
        if type(lower) ~= "number" or type(upper) ~= "number"
        or lower % 1 ~= 0 or upper % 1 ~= 0 or upper < lower then
            return callRawMathRandom(lower, upper)
        end
        return lower + stream:RandomInt(upper - lower + 1)
    end

    local function deterministicRandom(stream)
        return stream:RandomInt(65536) * 65536 + stream:RandomInt(65536)
    end

    local function wrap(original, identity)
        return function(owner, ...)
            if not online.isConnected() then return original(owner, ...) end

            local stream, streamKey = streamFor(identity, ...)
            local previousMathRandom = math.random
            local previousMathRandomSeed = math.randomseed
            local previousRandomVector = RandomVector
            local previousRandom = Random
            local previousRNG = RNG

            math.random = function(lower, upper)
                return deterministicMathRandom(stream, lower, upper)
            end
            math.randomseed = function(seed)
                stream:SetSeed(rngService.stableSeed(
                    streamKey .. ":manual:" .. tostring(seed)), 35)
            end
            RandomVector = function()
                return Vector.FromAngle(stream:RandomFloat() * 360)
            end
            Random = function()
                return deterministicRandom(stream)
            end
            RNG = function(seed, shift)
                if seed ~= nil then return rngService.construct(seed, shift) end
                return rngService.construct(deterministicRandom(stream), shift)
            end

            local errorHandler = debug and debug.traceback or tostring
            local result = table.pack(xpcall(original, errorHandler, owner, ...))
            math.random = previousMathRandom
            math.randomseed = previousMathRandomSeed
            RandomVector = previousRandomVector
            Random = previousRandom
            RNG = previousRNG
            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end
    end

    local function rememberWrapper(original, wrapper)
        local wrappers = wrappersByOriginal[original]
        if not wrappers then
            wrappers = setmetatable({}, { __mode = "k" })
            wrappersByOriginal[original] = wrappers
        end
        wrappers[wrapper] = true
        originalByWrapper[wrapper] = original
    end

    local function createWrapper(callbackID, callback, original)
        local handlerOrdinal = (nextHandlerOrdinal[callbackID] or 0) + 1
        nextHandlerOrdinal[callbackID] = handlerOrdinal
        local wrapper = wrap(original, callbackIdentity(callbackID, handlerOrdinal, callback))
        rememberWrapper(original, wrapper)
        return wrapper
    end

    function self.install()
        if not FiendFolio or installing then return 0 end
        installing = true

        local callbackIDs, seen = {}, {}
        for _, callbackID in pairs(ModCallbacks) do
            if type(callbackID) == "number" and not seen[callbackID] then
                seen[callbackID] = true
                callbackIDs[#callbackIDs + 1] = callbackID
            end
        end
        table.sort(callbackIDs)

        local total = 0
        local newlyWrapped = 0
        local byCallback = {}
        for _, callbackID in ipairs(callbackIDs) do
            local callbacks = context.safe({}, function()
                return Isaac.GetCallbacks(callbackID, false)
            end)
            for _, callback in ipairs(callbacks) do
                if callback.Mod == FiendFolio then
                    local fn = callback.Function
                    if type(fn) == "function" and originalByWrapper[fn] then
                        wrappedCallbacks[callback] = true
                    elseif not wrappedCallbacks[callback] and type(fn) == "function" then
                        callback.Function = createWrapper(callbackID, callback, fn)
                        wrappedCallbacks[callback] = true
                        newlyWrapped = newlyWrapped + 1
                    end
                    if wrappedCallbacks[callback] then
                        total = total + 1
                        byCallback[callbackID] = (byCallback[callbackID] or 0) + 1
                    end
                end
            end
        end

        local records = {}
        for callbackID, count in pairs(byCallback) do
            records[#records + 1] = {
                seed = 0,
                shift = 35,
                references = count,
                identity = "callback:" .. tostring(callbackID)
            }
        end
        table.sort(records, function(a, b) return a.identity < b.identity end)
        rngService.setRecords(records)
        if not installLogged or newlyWrapped > 0 then
            context.log(string.format(
                "FF_CALLBACK_RNG_PATCHED handlers=%d callback_ids=%d new=%d",
                total, #records, newlyWrapped))
            installLogged = true
        end
        installing = false
        return total
    end

    local function installCallbackHooks()
        if callbackHooksInstalled then return end

        Isaac.AddPriorityCallback = function(mod, callbackID, priority, fn, param)
            if mod ~= FiendFolio or type(fn) ~= "function" or originalByWrapper[fn] then
                return rawAddPriorityCallback(mod, callbackID, priority, fn, param)
            end

            local callback = { AddOrder = priority, Param = param }
            local wrapper = createWrapper(callbackID, callback, fn)
            return rawAddPriorityCallback(mod, callbackID, priority, wrapper, param)
        end

        Isaac.RemoveCallback = function(mod, callbackID, fn)
            if mod == FiendFolio then
                local wrappers = wrappersByOriginal[fn]
                if wrappers then
                    for wrapper in pairs(wrappers) do
                        rawRemoveCallback(mod, callbackID, wrapper)
                    end
                    wrappersByOriginal[fn] = nil
                end
            end
            return rawRemoveCallback(mod, callbackID, fn)
        end

        callbackHooksInstalled = true
    end

    function self.start()
        installCallbackHooks()
        return self.install()
    end

    function self.reset()
        streams = {}
    end

    return self
end

return CallbackRNG


