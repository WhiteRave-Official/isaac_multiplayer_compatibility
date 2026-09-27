local Tracer = {}

function Tracer.new(context, snapshot, performance)
    local self = {}
    local interval, ringLimit = 300, 24
    local enabled = true
    local lastDigest, lastFrame, ring = "none", -1, {}

    function self.detailed(reason)
        local started = performance and performance.begin()
        local summary, digest, players, entities = snapshot.capture(true)
        if performance then performance.finish("imc.snapshot_detailed", started) end
        context.log("SNAPSHOT_BEGIN reason=" .. reason .. " " .. summary)
        for i, value in ipairs(players) do
            local player = Isaac.GetPlayer(i - 1)
            local locality = context.safe("unknown", function()
                return player:IsLocalPlayer() and "local" or "remote"
            end)
            context.log(string.format("PLAYER slot=%d locality=%s data=%s", i - 1, locality, value))
        end
        for i, value in ipairs(entities) do
            context.log(string.format("ENTITY index=%d data=%s", i, value))
        end
        context.log("SNAPSHOT_END reason=" .. reason .. " digest=" .. digest)
        return digest
    end

    function self.dump(reason)
        context.log(string.format("RING_BEGIN reason=%s entries=%d", reason, #ring))
        for _, line in ipairs(ring) do context.log("RING " .. line) end
        context.log("RING_END reason=" .. reason)
    end

    local function checkpoint()
        local started = performance and performance.begin()
        local summary, digest = snapshot.capture(false)
        if performance then performance.finish("imc.snapshot_checkpoint", started) end
        lastDigest, lastFrame = digest, context.game:GetFrameCount()
        ring[#ring + 1] = summary
        if #ring > ringLimit then table.remove(ring, 1) end
        context.log("CHECKPOINT " .. summary)
    end

    function self.start(continued)
        ring, lastDigest, lastFrame = {}, "none", -1
        context.log(string.format("START version=%s continued=%s seed=%d repentogon=%s fiendfolio=%s stageapi=%s",
            context.version, tostring(continued), context.game:GetSeeds():GetStartSeed(),
            tostring(REPENTOGON ~= nil), tostring(FiendFolio ~= nil), tostring(StageAPI ~= nil)))
        self.detailed("game_started")
    end

    function self.connected(locals, remotes)
        context.log(string.format("ONLINE_CONNECTED frame=%d localSlots=%s remoteSlots=%s",
            context.game:GetFrameCount(), table.concat(locals, ","), table.concat(remotes, ",")))
        self.detailed("online_connected")
    end

    function self.disconnected()
        context.log("ONLINE_DISCONNECTED frame=" .. context.game:GetFrameCount())
        self.dump("online_disconnected")
        self.detailed("online_disconnected")
    end

    function self.newRoom()
        self.detailed("new_room")
    end

    function self.update()
        local frame = context.game:GetFrameCount()
        if enabled and frame % interval == 0 and frame ~= lastFrame then checkpoint() end
    end

    function self.exit(save)
        context.log("GAME_EXIT save=" .. tostring(save))
        self.dump("game_exit")
    end

    function self.setEnabled(value)
        enabled = value
    end

    function self.isEnabled()
        return enabled
    end

    function self.lastDigest()
        return lastDigest
    end

    function self.entryCount()
        return #ring
    end

    return self
end

return Tracer
