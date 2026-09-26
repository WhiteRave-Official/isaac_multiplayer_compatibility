local TokenReplacementSync = {}

function TokenReplacementSync.new(context, online)
    local self = {}
    local installed = false
    local recentChestPositions = {}

    local chestVariants = {
        [PickupVariant.PICKUP_CHEST] = true,
        [PickupVariant.PICKUP_SPIKEDCHEST] = true,
        [PickupVariant.PICKUP_ETERNALCHEST] = true,
        [PickupVariant.PICKUP_MIMICCHEST] = true,
        [PickupVariant.PICKUP_MEGACHEST] = true,
        [PickupVariant.PICKUP_HAUNTEDCHEST] = true,
        [PickupVariant.PICKUP_LOCKEDCHEST] = true,
        [PickupVariant.PICKUP_GRAB_BAG] = true,
    }

    local function positionKey(position)
        return context.rounded(position.X, 1000)
            .. ":" .. context.rounded(position.Y, 1000)
    end

    local function rememberChest(_, pickup)
        if not chestVariants[pickup.Variant] then return end
        recentChestPositions[positionKey(pickup.Position)] =
            context.game:GetFrameCount() + 8
    end

    local function liveChestExists(pickup)
        for _, entity in ipairs(Isaac.FindInRadius(
            pickup.Position, 0.00001, EntityPartition.PICKUP)) do
            if entity.InitSeed ~= pickup.InitSeed
            and chestVariants[entity.Variant] then
                return true
            end
        end
        return false
    end

    local function cameFromRecentChest(pickup)
        local expires = recentChestPositions[positionKey(pickup.Position)]
        return expires ~= nil and expires >= context.game:GetFrameCount()
    end

    local function completeMissedTokenRoll(_, pickup)
        if not online.isConnected()
        or pickup.Variant ~= PickupVariant.PICKUP_COIN
        or pickup.FrameCount > 0
        or liveChestExists(pickup)
        or not cameFromRecentChest(pickup) then
            return
        end

        -- Fiend Folio performs this roll while the chest entity still exists.
        -- Complete it only when that entity disappeared early on this peer.
        if pickup:GetDropRNG():RandomInt(100) == 0 then
            pickup:Morph(
                EntityType.ENTITY_PICKUP,
                FiendFolio.PICKUP.VARIANT.TOKEN,
                0,
                true,
                true
            )
            context.log(string.format(
                "FF_TOKEN_CHEST_ROLL_RECOVERED frame=%d seed=%08x",
                context.game:GetFrameCount(), pickup.InitSeed & 0xffffffff))
        end
    end

    function self.install()
        if installed then return true end
        if not FiendFolio or not FiendFolio.PICKUP
        or not FiendFolio.PICKUP.VARIANT
        or not FiendFolio.PICKUP.VARIANT.TOKEN then
            return false
        end

        context.mod:AddCallback(
            ModCallbacks.MC_POST_PICKUP_UPDATE, rememberChest)
        context.mod:AddPriorityCallback(
            ModCallbacks.MC_POST_PICKUP_INIT,
            math.huge,
            completeMissedTokenRoll,
            PickupVariant.PICKUP_COIN
        )
        installed = true
        context.log("FF_TOKEN_REPLACEMENT_SYNC_PATCHED")
        return true
    end

    function self.reset()
        recentChestPositions = {}
    end

    return self
end

return TokenReplacementSync