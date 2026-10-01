local CallbackRNG = {}
local allowlist = include("imc.patches.fiend_folio.rng_allowlist")

function CallbackRNG.new(context, online, rngService, performance, native)
    local self = {}
    local streams = {}
    local entityIdentities = setmetatable({}, { __mode = "k" })
    local wrappedCallbacks = setmetatable({}, { __mode = "k" })
    local trackedCallbacks = setmetatable({}, { __mode = "k" })
    local metadataByWrapper = setmetatable({}, { __mode = "k" })
    local wrappersByOriginal = setmetatable({}, { __mode = "k" })
    local originalByWrapper = setmetatable({}, { __mode = "k" })
    local rawAddPriorityCallback = Isaac.AddPriorityCallback
    local rawRemoveCallback = Isaac.RemoveCallback
    local callbackHooksInstalled = false
    local installLogged = false
    local nextHandlerOrdinal = {}
    local installing = false
    local callbackNames = {}
    local bypassCallbacks = {}
    local onlineMode = false

    local function isLocalOnlyCallback(name)
        return name == "MC_INPUT_ACTION"
            or name == "MC_GET_SHADER_PARAMS"
            or name == "MC_PRE_GET_LIGHTING_ALPHA"
            or name == "MC_PLAYER_GET_HEART_LIMIT"
            or name == "MC_PLAYER_GET_ACTIVE_MAX_CHARGE"
            or name:find("RENDER", 1, true) ~= nil
    end

    for name, id in pairs(ModCallbacks) do
        if type(name) == "string" and type(id) == "number" then
            if not callbackNames[id] or name < callbackNames[id] then
                callbackNames[id] = name
            end
            if isLocalOnlyCallback(name) then
                bypassCallbacks[id] = true
            end
        end
    end

    local function argumentIdentity(...)
        for index = 1, select("#", ...) do
            local value = select(index, ...)
            if type(value) == "userdata" then
                local cached = entityIdentities[value]
                if cached then return cached end

                local ok, seed = pcall(function() return value.InitSeed end)
                if ok and type(seed) == "number" and seed ~= 0 then
                    local entityType = context.safe(0, function() return value.Type end)
                    local variant = context.safe(0, function() return value.Variant end)
                    local subtype = context.safe(0, function() return value.SubType end)
                    local identity = table.concat({entityType, variant, subtype, seed}, ".")
                    entityIdentities[value] = identity
                    return identity
                end
            end
        end
        return "global"
    end

    local function callbackIdentity(callbackID, handlerOrdinal, callback)
        local param = callback.Param
        if param == nil then
            param = "none"
        elseif type(param) ~= "number" and type(param) ~= "string" and type(param) ~= "boolean" then
            -- Custom callback parameters can be table-backed bitsets. Their addresses
            -- differ between peers, while the registration ordinal is stable.
            param = type(param)
        end
        return table.concat({
            tostring(callbackNames[callbackID] or callbackID),
            tostring(handlerOrdinal),
            tostring(callback.AddOrder or 0),
            tostring(param)
        }, ":")
    end

    local function isVoidCallback(callbackID)
        local name = callbackNames[callbackID] or ""
        return name == "MC_POST_UPDATE"
            or name == "MC_NPC_UPDATE"
            or name == "MC_FAMILIAR_UPDATE"
            or name == "MC_POST_ENTITY_REMOVE"
            or name == "MC_POST_FIRE_TEAR"
            or name:match("^MC_POST_.+_UPDATE$") ~= nil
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

    local function wrap(original, identity, metricName, discardResult)
        return function(owner, ...)
            if not online.isConnected() then return original(owner, ...) end

            local profiling = performance and performance.isDetailed()
            local sampled = profiling and performance.shouldSample()
            local started = sampled and performance.begin()
            if profiling then performance.count(metricName) end
            local stream, streamKey = streamFor(identity, ...)
            if discardResult then
                rngService.scopeVoid(stream, streamKey, original, owner, ...)
                if sampled then performance.sample(metricName, started) end
                return
            end

            local result = rngService.scope(stream, streamKey, original, owner, ...)
            if sampled then performance.sample(metricName, started) end
            return table.unpack(result, 1, result.n)
        end
    end

    if native and native.isAvailable() then
        rngService.setContextResolver(function(kind)
            local callbackHash, entityHash = native.markRng(kind)
            if callbackHash == nil or not online.isConnected() then return nil, nil end
            local key = tostring(callbackHash) .. ":" .. tostring(entityHash or 0)
            local stream = streams[key]
            if not stream then
                stream = rngService.create("fiendfolio-native:" .. key, 35)
                streams[key] = stream
            end
            return stream, key
        end)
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

    local function callbackSource(original)
        if not debug or type(debug.getinfo) ~= "function" then return "unknown" end
        local info = debug.getinfo(original, "S")
        if not info then return "unknown" end
        return string.format("%s:%d-%d", tostring(info.short_src or info.source or "unknown"),
            tonumber(info.linedefined) or 0, tonumber(info.lastlinedefined) or 0)
    end
    local function isProtectedCategory(callbackID)
        local name = tostring(callbackNames[callbackID] or callbackID)
        return name:find("USE_ITEM", 1, true) ~= nil
            or name:find("TRINKET", 1, true) ~= nil
    end

    local function createWrapper(callbackID, callback, original)
        local handlerOrdinal = (nextHandlerOrdinal[callbackID] or 0) + 1
        nextHandlerOrdinal[callbackID] = handlerOrdinal
        local identity = callbackIdentity(callbackID, handlerOrdinal, callback)
        local metricName = "ff_callback."
            .. (callbackNames[callbackID] or tostring(callbackID))
        local wrapper
        if native and native.isAvailable() then
            wrapper = native.wrapCallback(original, identity, isVoidCallback(callbackID),
                callbackSource(original))
        else
            wrapper = wrap(original, identity, metricName, isVoidCallback(callbackID))
        end
        local protectedCategory = isProtectedCategory(callbackID)
        local onlineWrapper = protectedCategory
            and wrap(original, identity, metricName, isVoidCallback(callbackID))
            or wrapper
        rememberWrapper(original, wrapper)
        if onlineWrapper ~= wrapper then rememberWrapper(original, onlineWrapper) end
        local metadata = {
            original = original,
            wrapper = wrapper,
            onlineWrapper = onlineWrapper,
            identity = identity,
            allowlisted = allowlist.contains(identity),
            protectedCategory = protectedCategory
        }
        metadataByWrapper[wrapper] = metadata
        metadataByWrapper[onlineWrapper] = metadata
        return wrapper, metadata
    end

    local function applyMode(callback, metadata)
        local desired = metadata.wrapper
        if onlineMode then
            if metadata.protectedCategory then
                desired = metadata.onlineWrapper
            elseif not metadata.allowlisted then
                desired = metadata.original
            end
        end
        if callback.Function == desired then return false end
        callback.Function = desired
        return true
    end

    function self.install()
        if not FiendFolio or installing then return 0 end
        installing = true

        local callbackIDs, seen = {}, {}
        local function collectCallbacks(source, prefix)
            if type(source) ~= "table" then return end
            for name, callbackID in pairs(source) do
                local idType = type(callbackID)
                if (idType == "number" or idType == "string" or idType == "table")
                and name ~= "__META_RELOADDETECTOR"
                and not tostring(name):find("RENDER", 1, true)
                and not tostring(name):find("HUD", 1, true)
                and not seen[callbackID] then
                    seen[callbackID] = true
                    callbackNames[callbackID] = callbackNames[callbackID]
                        or (prefix .. "." .. tostring(name))
                    callbackIDs[#callbackIDs + 1] = callbackID
                end
            end
        end

        collectCallbacks(ModCallbacks, "ModCallbacks")
        collectCallbacks(TearFlagsLib and TearFlagsLib.Callback, "TearFlagsLib")
        collectCallbacks(FiendFolio and FiendFolio.CALLBACK, "FiendFolio")
        table.sort(callbackIDs, function(a, b)
            return tostring(callbackNames[a] or a) < tostring(callbackNames[b] or b)
        end)

        local total = 0
        local newlyWrapped = 0
        local skipped = 0
        local skippedCallbackIDs = {}
        local byCallback = {}
        for _, callbackID in ipairs(callbackIDs) do
            local callbacks = context.safe({}, function()
                return Isaac.GetCallbacks(callbackID, false)
            end)
            for _, callback in ipairs(callbacks) do
                if callback.Mod == FiendFolio then
                    if bypassCallbacks[callbackID] then
                        skipped = skipped + 1
                        skippedCallbackIDs[callbackID] = true
                    else
                        local fn = callback.Function
                        local metadata = trackedCallbacks[callback]
                        if not metadata and type(fn) == "function" then
                            metadata = metadataByWrapper[fn]
                        end
                        if metadata then
                            wrappedCallbacks[callback] = true
                            trackedCallbacks[callback] = metadata
                        elseif not wrappedCallbacks[callback] and type(fn) == "function" then
                            local wrapper
                            wrapper, metadata = createWrapper(callbackID, callback, fn)
                            callback.Function = wrapper
                            wrappedCallbacks[callback] = true
                            trackedCallbacks[callback] = metadata
                            newlyWrapped = newlyWrapped + 1
                        end
                        if metadata then
                            applyMode(callback, metadata)
                        end
                        if metadata and (not onlineMode or metadata.allowlisted
                            or metadata.protectedCategory) then
                            total = total + 1
                            byCallback[callbackID] = (byCallback[callbackID] or 0) + 1
                        end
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
            local skippedIDCount = 0
            for _ in pairs(skippedCallbackIDs) do skippedIDCount = skippedIDCount + 1 end
            context.log(string.format(
                "FF_CALLBACK_RNG_PATCHED handlers=%d callback_ids=%d new=%d skipped_local=%d skipped_ids=%d",
                total, #records, newlyWrapped, skipped, skippedIDCount))
            installLogged = true
        end
        installing = false
        return total
    end

    local function installCallbackHooks()
        if callbackHooksInstalled then return end

        Isaac.AddPriorityCallback = function(mod, callbackID, priority, fn, param)
            if mod ~= FiendFolio or bypassCallbacks[callbackID]
            or type(fn) ~= "function" or originalByWrapper[fn] then
                return rawAddPriorityCallback(mod, callbackID, priority, fn, param)
            end

            local callback = { AddOrder = priority, Param = param }
            local wrapper, metadata = createWrapper(callbackID, callback, fn)
            local result = rawAddPriorityCallback(mod, callbackID, priority, wrapper, param)
            local callbacks = context.safe({}, function()
                return Isaac.GetCallbacks(callbackID, false)
            end)
            for index = #callbacks, 1, -1 do
                local registered = callbacks[index]
                if registered.Mod == FiendFolio and registered.Function == wrapper then
                    wrappedCallbacks[registered] = true
                    trackedCallbacks[registered] = metadata
                    applyMode(registered, metadata)
                    break
                end
            end
            return result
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
        rngService.installGlobals()
        installCallbackHooks()
        return self.install()
    end

    function self.setOnlineMode(active)
        onlineMode = active == true
        local changed, activeWrappers, protectedWrappers = 0, 0, 0
        for callback, metadata in pairs(trackedCallbacks) do
            if applyMode(callback, metadata) then changed = changed + 1 end
            if not onlineMode or metadata.allowlisted or metadata.protectedCategory then
                activeWrappers = activeWrappers + 1
            end
            if metadata.protectedCategory then
                protectedWrappers = protectedWrappers + 1
            end
        end
        context.log(string.format(
            "FF_CALLBACK_RNG_MODE online=%s active_wrappers=%d allowlisted=%d protected=%d changed=%d",
            tostring(onlineMode), activeWrappers, allowlist.size, protectedWrappers, changed))
        return activeWrappers
    end

    function self.reset()
        streams = {}
        entityIdentities = setmetatable({}, { __mode = "k" })
    end

    return self
end

return CallbackRNG
