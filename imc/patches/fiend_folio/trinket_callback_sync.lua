local TrinketCallbackSync = {}

function TrinketCallbackSync.new(context, online, rngService, native, edgeCases)
    local self = {}
    local installed = false
    local wrapped = setmetatable({}, { __mode = "k" })
    local streams = {}
    local patchedCount = 0
    local collecting = false
    local pending = {}
    local pendingSet = setmetatable({}, { __mode = "k" })

    local function stableList(values)
        local copy = {}
        for _, value in ipairs(values or {}) do copy[#copy + 1] = value end
        table.sort(copy, function(a, b) return tostring(a) < tostring(b) end)
        for index, value in ipairs(copy) do copy[index] = tostring(value) end
        return table.concat(copy, ",")
    end

    local function functionHash(fn)
        local ok, dumped = pcall(string.dump, fn, true)
        if not ok then return "opaque" end
        return tostring(context.mix(5381, dumped))
    end

    local function callbackIdentity(callback, original)
        local optional = callback.Optional
        if type(optional) ~= "number" and type(optional) ~= "string"
        and type(optional) ~= "boolean" and optional ~= nil then
            optional = type(optional)
        end
        return table.concat({
            "ff-trinket",
            tostring(callback.ID),
            tostring(callback.Priority or 0),
            tostring(optional or "none"),
            stableList(callback.Trinkets),
            functionHash(original)
        }, ":")
    end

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

    local function luaWrapper(original, identity)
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

    local function patchCallback(callback)
        if type(callback) ~= "table" or not callback.Trinkets
        or #callback.Trinkets == 0 or type(callback.Function) ~= "function" then
            return false
        end
        if wrapped[callback] then return false end

        if edgeCases then edgeCases.transform(callback) end

        local original = callback.Function
        local identity = callbackIdentity(callback, original)
        local wrapper
        if native and native.isAvailable() then
            wrapper = native.wrapCallback(original, identity, false, identity)
        else
            wrapper = luaWrapper(original, identity)
        end
        if type(wrapper) ~= "function" then return false end

        callback.Function = wrapper
        wrapped[callback] = { original = original, identity = identity }
        patchedCount = patchedCount + 1
        return true
    end

    local function queue(callback)
        patchCallback(callback)
        if not pendingSet[callback] then
            pendingSet[callback] = true
            pending[#pending + 1] = callback
        end
    end

    function self.install()
        if installed or not FiendFolio
        or type(FiendFolio.LoadDynamicCallback) ~= "function"
        or type(FiendFolio.ReloadAllDynamicCallbacks) ~= "function" then
            return false
        end

        local originalLoad = FiendFolio.LoadDynamicCallback
        local originalReload = FiendFolio.ReloadAllDynamicCallbacks

        FiendFolio.LoadDynamicCallback = function(owner, callback)
            if callback and callback.Trinkets and #callback.Trinkets > 0 then
                patchCallback(callback)
                if collecting then
                    queue(callback)
                    return
                end
            end
            return originalLoad(owner, callback)
        end

        FiendFolio.ReloadAllDynamicCallbacks = function(owner, ...)
            collecting = true
            pending = {}
            pendingSet = setmetatable({}, { __mode = "k" })
            local arguments = table.pack(...)
            local errorHandler = debug and debug.traceback or tostring
            local result = table.pack(xpcall(function()
                return originalReload(owner, table.unpack(arguments, 1, arguments.n))
            end, errorHandler))
            collecting = false

            table.sort(pending, function(a, b)
                return wrapped[a].identity < wrapped[b].identity
            end)
            for _, callback in ipairs(pending) do
                originalLoad(owner, callback)
            end
            pending = {}
            pendingSet = setmetatable({}, { __mode = "k" })

            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end

        installed = true
        FiendFolio:ReloadAllDynamicCallbacks()
        context.log(string.format(
            "FF_TRINKET_CALLBACK_SYNC_PATCHED loaded=%d native=%s stable_reload=true edge={%s}",
            patchedCount, tostring(native and native.isAvailable() or false),
            edgeCases and edgeCases.summary() or "none"))
        return true
    end

    function self.reset()
        streams = {}
        if edgeCases then edgeCases.reset() end
    end

    return self
end

return TrinketCallbackSync
