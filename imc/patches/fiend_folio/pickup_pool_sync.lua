local PickupPoolSync = {}

function PickupPoolSync.new(context, online)
    local self = {}
    local installed = false
    local active = false
    local originals = {}

    local function compareValues(left, right)
        local leftType, rightType = type(left), type(right)
        if leftType == rightType and (leftType == "number" or leftType == "string") then
            return left < right
        end
        return tostring(left) < tostring(right)
    end

    local function pickupIdentity(value)
        if type(value) ~= "table" then return value, 0 end
        return value[1] or value.Type or value.Var or 0,
            value[2] or value.SubType or value.Sub or value.ID or 0
    end

    local function sortPool(pool)
        if type(pool) ~= "table" then return end
        table.sort(pool, function(left, right)
            local leftPrimary, leftSecondary = pickupIdentity(left)
            local rightPrimary, rightSecondary = pickupIdentity(right)
            if leftPrimary == rightPrimary then
                return compareValues(leftSecondary, rightSecondary)
            end
            return compareValues(leftPrimary, rightPrimary)
        end)
    end

    local function normalizeActivePools()
        local seen = setmetatable({}, { __mode = "k" })
        for _, data in pairs(FiendFolio.CustomPool or {}) do
            local pool = FiendFolio.ActiveItemPools
                and FiendFolio.ActiveItemPools[data[1]]
            if pool and not seen[pool] then
                seen[pool] = true
                sortPool(pool)
            end
        end
    end

    local function normalizeGolemPool(pool)
        sortPool(pool)
        local savedPool = FiendFolio.savedata
            and FiendFolio.savedata.GolemPoolData
            and FiendFolio.savedata.GolemPoolData.Trinkets
        if savedPool and savedPool ~= pool then
            sortPool(savedPool)
        end
    end

    local function onlineCustomPoolItem(poolData, rng, ignoreModifiers)
        if not online.isConnected() then
            return originals.getCustomPoolItem(poolData, rng, ignoreModifiers)
        end

        local poolName, poolType = poolData[1], poolData[2]
        local itemPool = context.game:GetItemPool()
        local poolRecycled = FiendFolio.savedata[poolName .. "Recycled"]
        local someoneHasNo = false

        if not rng then
            rng = RNG()
            rng:SetSeed(context.game:GetSeeds():GetStartSeed(), 35)
        end

        if not ignoreModifiers then
            for _, player in ipairs(PlayerManager.GetPlayers()) do
                if player:HasCollectible(CollectibleType.COLLECTIBLE_CHAOS) then
                    return poolType == FiendFolio.CustomItemPoolType.MIXED
                        and {PickupVariant.PICKUP_COLLECTIBLE, 0} or 0
                end
                if player:HasTrinket(TrinketType.TRINKET_NO) then
                    someoneHasNo = true
                end
            end
        end

        for _ = 1, 32 do
            local pool = FiendFolio.ActiveItemPools
                and FiendFolio.ActiveItemPools[poolName]
            if not pool or #pool == 0 then break end

            local selected = pool[rng:RandomInt(#pool) + 1]
            local variant, id
            if poolType == FiendFolio.CustomItemPoolType.MIXED then
                variant, id = selected[1], selected[2]
            elseif poolType == FiendFolio.CustomItemPoolType.COLLECTIBLE then
                variant, id = PickupVariant.PICKUP_COLLECTIBLE, selected
            else
                variant, id = PickupVariant.PICKUP_TRINKET, selected
            end

            local valid = false
            if variant == PickupVariant.PICKUP_COLLECTIBLE then
                local config = Isaac.GetItemConfig():GetCollectible(id)
                local allowed = ignoreModifiers or not someoneHasNo
                    or not config or config.Type ~= ItemType.ITEM_ACTIVE
                local existed = itemPool:RemoveCollectible(id)
                FiendFolio.RemoveItemFromCustomItemPools(id)
                valid = allowed and (existed or poolRecycled)

                if valid and FiendFolio.brokenRecordPostGetCollectible then
                    FiendFolio:brokenRecordPostGetCollectible(id, poolName, true)
                end
            else
                local existed = itemPool:RemoveTrinket(id)
                FiendFolio.RemoveTrinketFromCustomItemPools(id)
                valid = existed or poolRecycled
                if valid and rng:RandomFloat() < 0.02 then
                    id = id | TrinketType.TRINKET_GOLDEN_FLAG
                end
            end

            if valid then
                context.log(string.format(
                    "FF_PICKUP_POOL_SELECTED frame=%d pool=%s variant=%d subtype=%d",
                    context.game:GetFrameCount(), tostring(poolName), variant, id))
                return poolType == FiendFolio.CustomItemPoolType.MIXED
                    and {variant, id} or id
            end
        end

        return poolType == FiendFolio.CustomItemPoolType.MIXED and {0, 0} or 0
    end

    function self.install()
        if installed then return true end
        if not FiendFolio
        or type(FiendFolio.ResetEmptiedCustomItemPool) ~= "function"
        or type(FiendFolio.BuildCustomItemPools) ~= "function"
        or type(FiendFolio.GetItemFromCustomItemPool) ~= "function"
        or type(FiendFolio.GenerateGolemTrinketPool) ~= "function" then
            return false
        end

        originals.resetCustomPool = FiendFolio.ResetEmptiedCustomItemPool
        originals.buildCustomPools = FiendFolio.BuildCustomItemPools
        originals.getCustomPoolItem = FiendFolio.GetItemFromCustomItemPool
        originals.generateGolemPool = FiendFolio.GenerateGolemTrinketPool

        FiendFolio.ResetEmptiedCustomItemPool = function(...)
            local result = table.pack(originals.resetCustomPool(...))
            normalizeActivePools()
            return table.unpack(result, 1, result.n)
        end
        FiendFolio.BuildCustomItemPools = function(...)
            local result = table.pack(originals.buildCustomPools(...))
            normalizeActivePools()
            return table.unpack(result, 1, result.n)
        end
        FiendFolio.GetItemFromCustomItemPool = onlineCustomPoolItem
        FiendFolio.GenerateGolemTrinketPool = function(...)
            local result = table.pack(originals.generateGolemPool(...))
            normalizeGolemPool(result[1])
            return table.unpack(result, 1, result.n)
        end

        installed = true
        context.log("FF_PICKUP_POOL_SYNC_PATCHED")
        return true
    end

    function self.activate()
        if active then return true end
        if not self.install() or not online.isConnected() then return false end

        FiendFolio.BuildCustomItemPools()
        normalizeGolemPool()
        active = true

        context.log(string.format(
            "FF_PICKUP_POOLS_NORMALIZED custom=%d golem=%d",
            context.safe(0, function()
                local count = 0
                for _ in pairs(FiendFolio.CustomPool or {}) do count = count + 1 end
                return count
            end),
            context.safe(0, function()
                return #FiendFolio.savedata.GolemPoolData.Trinkets
            end)))
        return true
    end

    function self.reset()
        active = false
    end

    return self
end

return PickupPoolSync
