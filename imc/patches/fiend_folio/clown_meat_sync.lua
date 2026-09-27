local ClownMeatSync = {}

function ClownMeatSync.new(context, online)
    local self = {}
    local CHARGE_BASE = 42
    local CHARGE_POWER = 55
    local SPEED_BASE = 8
    local SPEED_SCALE = 8
    local LIFETIME_BASE = 12
    local LIFETIME_SCALE = 14
    local LOW_CUTOFF = 0.25
    local STATE_KEY = "IMCClownMeatSync"
    local itemID
    local activeLogged = false

    local function normalizedDirection(input)
        if not input or input:LengthSquared() < 0.01 then return nil end
        local angle = math.floor(input:GetAngleDegrees() + 0.5)
        return Vector.FromAngle(angle)
    end

    local function updateCharge(_, player)
        if not online.isConnected() or not itemID or not player:HasCollectible(itemID) then return end

        local data = FiendFolio:GetEntityData(player)
        local state = data[STATE_KEY] or {
            chargeTicks = 0,
            releaseGrace = 0,
            wasActive = false
        }
        data[STATE_KEY] = state

        local movement = normalizedDirection(player:GetMovementInput())
        local shooting = player:GetShootingInput()
        local charging = movement ~= nil and shooting and shooting:LengthSquared() >= 0.01
            and not data.ClownMeatActive

        if movement then
            state.direction = movement
            data.LastInputtedMovement = { context.game:GetFrameCount(), {} }
        end

        if charging then
            state.chargeTicks = math.min(CHARGE_BASE + CHARGE_POWER, state.chargeTicks + 1)
            state.releaseGrace = 2
        elseif state.releaseGrace > 0 then
            state.releaseGrace = state.releaseGrace - 1
        elseif not data.ClownMeatActive then
            state.chargeTicks = 0
        end
    end

    local function stabilizeDash(_, player)
        if not online.isConnected() or not itemID or not player:HasCollectible(itemID) then return end

        local data = FiendFolio:GetEntityData(player)
        local state = data[STATE_KEY]
        if not state then return end

        local active = data.ClownMeatActive == true
        if active and not state.wasActive then
            local powerTicks = math.max(0, math.min(CHARGE_POWER, state.chargeTicks - CHARGE_BASE))
            local strength = powerTicks / CHARGE_POWER
            local speed = SPEED_BASE + strength * SPEED_SCALE
            local direction = state.direction or normalizedDirection(data.ClownMeatDir)

            if direction then
                data.ClownMeatDir = direction * speed
                data.ClownMeatFirstSpeed = speed
                data.ClownMeatSpeed = speed
                data.ClownMeatLifetime = LIFETIME_BASE + strength * LIFETIME_SCALE
                data.ClownMeatSmall = strength <= LOW_CUTOFF
                player.Velocity = data.ClownMeatDir
            end

            if not activeLogged then
                context.log(string.format(
                    "FF_CLOWN_MEAT_SYNC_ACTIVE item=%d charge_ticks=%d strength=%.3f",
                    itemID, state.chargeTicks, strength))
                activeLogged = true
            end
        elseif not active and state.wasActive then
            state.chargeTicks = 0
            state.releaseGrace = 0
        end
        state.wasActive = active
    end

    function self.install()
        if not FiendFolio or not FiendFolio.ITEM or not FiendFolio.ITEM.COLLECTIBLE then
            context.log("FF_CLOWN_MEAT_SYNC_SKIPPED reason=fiendfolio_items_missing")
            return 0
        end

        itemID = FiendFolio.ITEM.COLLECTIBLE.CLOWN_MEAT
        if type(itemID) ~= "number" or itemID <= 0 then
            context.log("FF_CLOWN_MEAT_SYNC_SKIPPED reason=item_missing")
            return 0
        end

        context.mod:AddPriorityCallback(
            ModCallbacks.MC_POST_PLAYER_UPDATE,
            math.huge,
            updateCharge
        )
        context.mod:AddPriorityCallback(
            ModCallbacks.MC_POST_PEFFECT_UPDATE,
            math.huge,
            stabilizeDash
        )
        context.log("FF_CLOWN_MEAT_SYNC_PATCHED item=" .. itemID)
        return 2
    end

    function self.beginRun()
        activeLogged = false
    end

    return self
end

return ClownMeatSync