local Native = {}

function Native.new(context)
    local self = {}
    local api = rawget(_G, "IMCNative")
    local compatible = type(api) == "table"
        and tonumber(api.abi) == 3
        and type(api.WrapCallback) == "function"
        and type(api.SetMode) == "function"
        and type(api.MarkRng) == "function"
        and type(api.AuditSnapshot) == "function"

    local modes = { off = 0, audit = 1, online = 2 }

    function self.isAvailable() return compatible end
    function self.wrapCallback(callback, identity, discardResult, source)
        if not compatible then return nil end
        return api.WrapCallback(callback, identity, discardResult == true, source or "unknown")
    end
    function self.setMode(mode)
        if compatible then api.SetMode(modes[mode] or 0) end
    end
    function self.markRng(kind)
        if not compatible then return nil end
        return api.MarkRng(kind)
    end
    function self.profilerSnapshot()
        if not compatible or type(api.ProfilerSnapshot) ~= "function" then return {} end
        return api.ProfilerSnapshot()
    end
    function self.auditSnapshot()
        if not compatible then return {} end
        return api.AuditSnapshot()
    end
    function self.resetProfiler()
        if compatible and type(api.ResetProfiler) == "function" then api.ResetProfiler() end
    end
    function self.resetAudit()
        if compatible and type(api.ResetAudit) == "function" then api.ResetAudit() end
    end
    function self.commandTransportAvailable()
        return compatible and api.command_transport == true
    end

    function self.roomExitSnapshot()
        if not compatible or type(api.RoomExitSnapshot) ~= "function" then return nil end
        return api.RoomExitSnapshot()
    end

    function self.describe()
        if not compatible then return "lua-dev-fallback" end
        return string.format("native/%s build=%s abi=%d",
            tostring(api.version), tostring(api.build_id), api.abi)
    end

    context.log("BACKEND " .. self.describe())
    return self
end

return Native
