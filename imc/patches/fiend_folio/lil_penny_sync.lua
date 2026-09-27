local LilPennySync = {}

function LilPennySync.new(context, online)
    local self = {}
    local tools = include("imc.patches.fiend_folio.callback_tools")
    local pending = {}
    local installed = false

    local function findPennies()
        local pennies = Isaac.FindByType(EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COIN, FiendFolio.PICKUP.COIN.LIL_PENNY, false, false)
        table.sort(pennies, function(left, right) return left.InitSeed < right.InitSeed end)
        return pennies
    end

    local function snapshot(penny)
        local sprite = penny:GetSprite()
        return {
            Position = Vector(penny.Position.X, penny.Position.Y),
            Velocity = Vector(penny.Velocity.X, penny.Velocity.Y),
            Animation = sprite:GetAnimation(),
            AnimationFrame = sprite:GetFrame(),
            GridColl = penny.GridCollisionClass,
            EntColl = penny.EntityCollisionClass
        }
    end

    local function spawn(info)
        local penny = Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN,
            FiendFolio.PICKUP.COIN.LIL_PENNY, info.Position, info.Velocity, nil)
        penny.GridCollisionClass = info.GridColl
        penny.EntityCollisionClass = info.EntColl
        local sprite = penny:GetSprite()
        sprite:Play(info.Animation)
        sprite:SetFrame(info.AnimationFrame)
        penny:Update()
    end

    local function protectFromD20()
        local entries = {}
        for _, penny in ipairs(findPennies()) do
            if not penny:GetSprite():IsPlaying("Collect") then
                entries[#entries + 1] = snapshot(penny)
                penny:Remove()
            end
        end
        if #entries > 0 then
            pending[#pending + 1] = {
                Frame = context.game:GetFrameCount() + 1,
                Entries = entries
            }
        end
    end

    local function deterministicCardRepair(card)
        for _, original in ipairs(findPennies()) do
            local info = snapshot(original)
            if card == Card.RUNE_BLACK then
                local familiars = Isaac.FindByType(EntityType.ENTITY_FAMILIAR)
                table.sort(familiars, function(a, b) return a.InitSeed < b.InitSeed end)
                for _, familiar in ipairs(familiars) do
                    if (familiar.Variant == FamiliarVariant.BLUE_FLY
                    or familiar.Variant == FamiliarVariant.BLUE_SPIDER)
                    and familiar.Position.X == original.Position.X
                    and familiar.Position.Y == original.Position.Y
                    and familiar.FrameCount <= 1 then
                        familiar:Remove()
                    end
                end
            else
                local pickups = Isaac.FindByType(EntityType.ENTITY_PICKUP)
                table.sort(pickups, function(a, b) return a.InitSeed < b.InitSeed end)
                for _, pickup in ipairs(pickups) do
                    if (pickup.Variant ~= PickupVariant.PICKUP_COIN
                    or pickup.SubType ~= FiendFolio.PICKUP.COIN.LIL_PENNY)
                    and pickup.Position.X == original.Position.X
                    and pickup.Position.Y == original.Position.Y
                    and pickup.FrameCount <= 1 then
                        pickup:Remove()
                    end
                end
            end
            spawn(info)
            original:Remove()
        end
    end

    function self.update()
        if not online.isConnected() or #pending == 0 then return end
        local frame = context.game:GetFrameCount()
        local remaining = {}
        for _, batch in ipairs(pending) do
            if frame >= batch.Frame then
                for _, info in ipairs(batch.Entries) do spawn(info) end
            else
                remaining[#remaining + 1] = batch
            end
        end
        pending = remaining
    end

    function self.reset()
        pending = {}
    end

    function self.install()
        if installed or not FiendFolio then return false end
        local patched = tools.patch(context, ModCallbacks.MC_PRE_USE_ITEM,
            "connor/pickups/lil_penny.lua", 123, function(original)
                return function(owner, ...)
                    if not online.isConnected() then return original(owner, ...) end
                    protectFromD20()
                end
            end)
        patched = patched + tools.patch(context, ModCallbacks.MC_USE_CARD,
            "connor/pickups/lil_penny.lua", 155, function(original)
                return function(owner, card, ...)
                    if not online.isConnected() then return original(owner, card, ...) end
                    deterministicCardRepair(card)
                end
            end)
        installed = patched == 6
        context.log(string.format("FF_LIL_PENNY_SYNC_PATCHED callbacks=%d", patched))
        return patched > 0
    end

    return self
end

return LilPennySync
