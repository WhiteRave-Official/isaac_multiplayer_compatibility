local Overlay = {}

function Overlay.new(context, online, tracer)
    local self = {}
    local enabled = true

    function self.setEnabled(value)
        enabled = value
    end

    function self.isEnabled()
        return enabled
    end

    function self.render()
        if not enabled then return end
        local connected, locals, remotes = online.connection()
        Isaac.RenderText(
            string.format("IMC %s | L:%d R:%d | %s",
                connected and "ONLINE" or "WAITING", #locals, #remotes, tracer.lastDigest()),
            8, 8, connected and 0.35 or 1.0, connected and 1.0 or 0.65, 0.35, 0.85)
    end

    return self
end

return Overlay
