local Online = {}

function Online.new(context)
    local self = {}
    local stubArmed = false
    local wasOnline = false
    local cachedFrame = -1
    local cachedOnline, cachedLocals, cachedRemotes = false, {}, {}

    local function calculateConnection()
        local locals, remotes = {}, {}
        for i = 0, context.game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(i)
            if context.safe(true, function() return player:IsLocalPlayer() end) then
                locals[#locals + 1] = i
            else
                remotes[#remotes + 1] = i
            end
        end
        cachedFrame = context.game:GetFrameCount()
        cachedOnline, cachedLocals, cachedRemotes = #remotes > 0, locals, remotes
        return cachedOnline, cachedLocals, cachedRemotes
    end

    function self.connection()
        if cachedFrame ~= context.game:GetFrameCount() then
            calculateConnection()
        end
        return cachedOnline, cachedLocals, cachedRemotes
    end

    function self.isConnected()
        if cachedFrame ~= context.game:GetFrameCount() then
            calculateConnection()
        end
        return cachedOnline
    end

    function self.armStub(reason, player)
        cachedFrame = -1
        if stubArmed
        or not REPENTOGON.Extras
        or not REPENTOGON.Extras.SetOnlineStub
        or not REPENTOGON.Extras.OnlineRNG then
            return false
        end

        local hasRemote = player and context.safe(false, function()
            return not player:IsLocalPlayer()
        end)
        if not hasRemote then
            local connected = calculateConnection()
            hasRemote = connected
        end
        if not hasRemote then return false end

        local seed = context.game:GetSeeds():GetStartSeed()
        REPENTOGON.Extras.OnlineRNG:SetSeed(seed, 35)
        REPENTOGON.Extras.SetOnlineStub(true)
        stubArmed = true
        context.log(string.format("ONLINE_STUB_ARMED reason=%s seed=%d players=%d",
            reason, seed, context.game:GetNumPlayers()))
        return true
    end

    function self.beginRun()
        wasOnline = false
        cachedFrame = -1
    end

    function self.poll()
        local online, locals, remotes = calculateConnection()
        local transition
        if online and not wasOnline then
            transition = "connected"
        elseif wasOnline and not online then
            transition = "disconnected"
        end
        wasOnline = online
        return transition, online, locals, remotes
    end

    function self.reset()
        wasOnline = false
        cachedFrame = -1
        cachedOnline, cachedLocals, cachedRemotes = false, {}, {}
        if stubArmed and REPENTOGON.Extras and REPENTOGON.Extras.SetOnlineStub then
            REPENTOGON.Extras.SetOnlineStub(false)
        end
        stubArmed = false
    end

    return self
end

return Online
