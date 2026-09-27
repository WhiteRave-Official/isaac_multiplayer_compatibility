local OutletBabySync = {}

function OutletBabySync.new(context, online)
    local self = {}
    local callbackTools = include("imc.patches.fiend_folio.callback_tools")
    local SOURCE = "ffscripts/beah/items/shootyfamiliars.lua"
    local UPDATE_LINE = 38
    local INIT_LINE = 100
    local GENERIC_DAMAGE = 3.5
    local FIRE_RATE = 22
    local OVERLOAD_DAMAGE = GENERIC_DAMAGE * 0.4
    local OVERLOAD_REST = 45
    local OVERLOAD_ACTIVE = 15
    local TEAR_COLOR = Color(1.0, 1.0, 0.0, 1.0,
        80 / 255, 20 / 255, 0, 1.0, 1.0, 0.0, 0.5)
    local directions = {
        { vector = Vector(0, 1), animation = "Down", flip = false },
        { vector = Vector(-1, 0), animation = "Side", flip = true },
        { vector = Vector(0, -1), animation = "Up", flip = false },
        { vector = Vector(1, 0), animation = "Side", flip = false }
    }

    local function outletVariant()
        return context.safe(0, function()
            return FiendFolio.ITEM.FAMILIAR.OUTLET_BABY
        end)
    end

    local function patchCallback(callbackID, line, factory)
        local variant = outletVariant()
        if variant == 0 then return 0 end

        local count = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(callbackID, false)
        end)
        for _, callback in ipairs(callbacks) do
            local original = callback.Function
            if callback.Mod == FiendFolio
            and callback.Param == variant
            and callbackTools.find(original, SOURCE, line) then
                callback.Function = factory(original)
                count = count + 1
            end
        end
        return count
    end

    local function closestAnimation(direction)
        local selected = directions[1]
        local difference = math.huge
        for _, candidate in ipairs(directions) do
            local current = math.abs(FiendFolio:GetAngleDifferenceDead(
                candidate.vector, direction))
            if current < difference then
                selected = candidate
                difference = current
            end
        end
        return selected
    end

    local function updateOnline(familiar)
        local player = familiar.Player
        if not player then return end

        local sprite = familiar:GetSprite()
        local data = FiendFolio:GetEntityData(familiar)
        local direction = FiendFolio.DirectionToVector[player:GetFireDirection()]
            or Vector.Zero
        local fireRate = FIRE_RATE
        if player:HasTrinket(TrinketType.TRINKET_FORGOTTEN_LULLABY) then
            fireRate = math.floor(fireRate / 2)
        end

        familiar.FireCooldown = math.max(familiar.FireCooldown - 1, 0)
        if direction:LengthSquared() > 0 and familiar.FireCooldown == 0 then
            familiar.FireCooldown = fireRate
            local shootingDirection = FiendFolio.GetFamiliarShootingDirection(familiar)
            local tear = familiar:FireProjectile(shootingDirection)
            tear.CollisionDamage = GENERIC_DAMAGE * familiar:GetMultiplier()
            local secondHand = player:GetTrinketMultiplier(TrinketType.TRINKET_SECOND_HAND)
            FiendFolio.FlagOverload(tear, 1 + secondHand, OVERLOAD_DAMAGE,
                OVERLOAD_REST, OVERLOAD_ACTIVE)
            tear.Color = TEAR_COLOR
            data.lastShootDirection = direction

            local selected = closestAnimation(direction)
            data.animSuffix = selected.animation
            data.flipX = selected.flip
        elseif familiar.FireCooldown <= 0 then
            data.animSuffix = nil
            data.flipX = false
        end

        local shooting = familiar.FireCooldown > fireRate / 2
        local prefix = shooting and "FloatShoot" or "Float"
        local suffix = data.animSuffix or "Down"
        local animation = prefix .. suffix
        if sprite:GetAnimation() ~= animation then
            local frame = sprite:GetFrame()
            sprite:Play(animation, true)
            sprite:SetFrame(frame)
            familiar.FlipX = data.flipX
        end

        familiar:FollowParent()
    end

    function self.install()
        if not FiendFolio then return end

        local updateCount = patchCallback(ModCallbacks.MC_FAMILIAR_UPDATE,
            UPDATE_LINE, function(original)
                return function(owner, familiar, ...)
                    if not online.isConnected() then
                        return original(owner, familiar, ...)
                    end
                    return updateOnline(familiar)
                end
            end)

        local initCount = patchCallback(ModCallbacks.MC_FAMILIAR_INIT,
            INIT_LINE, function(original)
                return function(owner, familiar, ...)
                    if not online.isConnected() then
                        return original(owner, familiar, ...)
                    end
                    -- REPENTOGON already registered MC_GET_FOLLOWER_PRIORITY for
                    -- this familiar. Adding it again changes follower-chain order.
                    familiar.Parent = familiar.Parent or familiar.Player
                end
            end)

        context.log(string.format(
            "FF_OUTLET_BABY_SYNC_PATCHED update=%d init=%d variant=%d",
            updateCount, initCount, outletVariant()))
    end

    return self
end

return OutletBabySync