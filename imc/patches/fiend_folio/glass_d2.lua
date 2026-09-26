local GlassD2 = {}

function GlassD2.new(context, online)
    local self = {}
    local installed = false
    local variant = 1742

    local function deterministicDirection(seed)
        local directions = {
            Vector(0, -1),
            Vector(1, 0),
            Vector(0, 1),
            Vector(-1, 0)
        }
        return directions[(math.abs(seed or 0) % #directions) + 1]
    end

    local function normalize(_, effect)
        if effect.SubType ~= 1 then return end
        local connected = online.connection()
        if not connected then return end

        local player = effect.SpawnerEntity and effect.SpawnerEntity:ToPlayer()
        if not player then return end

        local speed = effect.Velocity:Length()
        local direction = context.safe(nil, function()
            return Isaac.GetAxisAlignedUnitVectorFromDir(player:GetHeadDirection())
        end)
        if not direction or direction:LengthSquared() == 0 then
            direction = player.Velocity:Length() > 0.5
                and player.Velocity:Normalized()
                or deterministicDirection(effect.InitSeed)
        end

        effect.Position = player.Position
        effect.Velocity = direction:Resized(speed)
        context.log(string.format(
            "FF_GLASS_D2_NORMALIZED frame=%d seed=%d direction=(%.3f,%.3f) speed=%.3f",
            context.game:GetFrameCount(), effect.InitSeed, direction.X, direction.Y, speed))
    end

    function self.install()
        if installed then return end
        context.mod:AddPriorityCallback(ModCallbacks.MC_POST_EFFECT_INIT, math.huge,
            normalize, variant)
        installed = true
    end

    return self
end

return GlassD2
