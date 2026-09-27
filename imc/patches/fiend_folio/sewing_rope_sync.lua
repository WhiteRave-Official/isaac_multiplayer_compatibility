local SewingRopeSync = {}

function SewingRopeSync.new(context, online)
    local self = {}
    local SEWING_ROPE_SUBTYPE = 22
    local originalRender

    local function updateRope(_, npc)
        if not online.isConnected()
        or npc.Variant ~= 10
        or npc.SubType ~= SEWING_ROPE_SUBTYPE
        or not npc:Exists()
        or not npc.Parent
        or not npc.Child
        or not npc.Target then
            return
        end

        local data = FiendFolio:GetEntityData(npc)
        if data.FrameCount ~= npc.FrameCount then
            data.FrameCount = npc.FrameCount
            data.FadeInDuration = math.max(0, (data.FadeInDuration or 0) - 1)
        end

        npc:GetSprite():Play("FadeIn0", true)
        local maxDuration = math.max(1, data.FadeInDurationMax or 10)
        local fade = (data.FadeInDuration or 0) / maxDuration
        local location = npc.Child.Position - (npc.Child.Position - npc.Parent.Position) * fade
        npc.Target.Velocity = location - npc.Target.Position
        npc.Target.Visible = false
    end

    function self.install()
        if not FiendFolio or type(FiendFolio.sewingRopeRender) ~= "function" then
            context.log("FF_SEWING_ROPE_SYNC_SKIPPED reason=handler_missing")
            return 0
        end

        originalRender = FiendFolio.sewingRopeRender
        local replaced = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_POST_NPC_RENDER, false)
        end)
        for _, callback in ipairs(callbacks) do
            if callback.Mod == FiendFolio and callback.Function == originalRender then
                callback.Function = function(...)
                    if not online.isConnected() then
                        return originalRender(...)
                    end
                end
                replaced = replaced + 1
            end
        end

        context.mod:AddCallback(ModCallbacks.MC_NPC_UPDATE, updateRope, EntityType.ENTITY_EVIS)
        context.log(string.format(
            "FF_SEWING_ROPE_SYNC_PATCHED render_callbacks=%d",
            replaced))
        return replaced
    end

    return self
end

return SewingRopeSync