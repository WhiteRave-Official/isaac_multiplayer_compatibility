local ActiveItemSync = {}

function ActiveItemSync.new(context, online, rngService)
    local self = {}
    local installed = false
    local deferredSequence = 0

    local function wrapDeferredCallbacks()
        local original = FiendFolio.scheduleForUpdate
        if type(original) ~= "function" then return false end

        FiendFolio.scheduleForUpdate = function(callback, ...)
            local stream, key = rngService.current()
            if not online.isConnected() or not stream
            or type(callback) ~= "function" then
                return original(callback, ...)
            end

            deferredSequence = deferredSequence + 1
            local deferredKey = string.format("%s:deferred:%d",
                tostring(key or "active-item"), deferredSequence)
            local deferredStream = rngService.create(deferredKey, 35)
            local arguments = table.pack(...)
            return original(function(...)
                local result = rngService.scope(deferredStream, deferredKey,
                    callback, ...)
                return table.unpack(result, 1, result.n)
            end, table.unpack(arguments, 1, arguments.n))
        end
        return true
    end

    function self.install()
        if installed or not FiendFolio then return false end
        installed = wrapDeferredCallbacks()
        context.log(string.format(
            "FF_ACTIVE_ITEM_SYNC_PATCHED deferred=%s protected_callbacks=USE_ITEM",
            tostring(installed)))
        return installed
    end

    function self.reset()
        deferredSequence = 0
    end

    return self
end

return ActiveItemSync