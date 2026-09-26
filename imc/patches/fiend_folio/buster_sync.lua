local BusterSync = {}

function BusterSync.new(context, online)
    local self = {}
    local BUSTER_TYPE = 180
    local BUSTER_VARIANT = 20
    local COMMISSION_VARIANT = 21
    local QUANTIZATION = 256
    local activeLogged = false

    local function isBusterEntity(entity)
        return entity.Type == BUSTER_TYPE
            and (entity.Variant == BUSTER_VARIANT
                or entity.Variant == COMMISSION_VARIANT)
    end

    local function quantize(value)
        local scaled = value * QUANTIZATION
        if scaled >= 0 then
            return math.floor(scaled + 0.5) / QUANTIZATION
        end
        return math.ceil(scaled - 0.5) / QUANTIZATION
    end

    local function normalize(entity)
        local position = entity.Position
        local velocity = entity.Velocity
        entity.Position = Vector(quantize(position.X), quantize(position.Y))
        entity.Velocity = Vector(quantize(velocity.X), quantize(velocity.Y))
    end

    local function postUpdate()
        if not online.isConnected() then return end

        local entities = Isaac.FindByType(BUSTER_TYPE, -1, -1, false, false)
        table.sort(entities, function(left, right)
            if left.InitSeed == right.InitSeed then
                return left.Index < right.Index
            end
            return left.InitSeed < right.InitSeed
        end)

        local found = false
        for _, entity in ipairs(entities) do
            if isBusterEntity(entity) then
                normalize(entity)
                found = true
            end
        end

        if found and not activeLogged then
            context.log("FF_BUSTER_SYNC_ACTIVE quantization=1/256")
            activeLogged = true
        end
    end

    function self.install()
        context.mod:AddPriorityCallback(
            ModCallbacks.MC_POST_UPDATE,
            math.huge,
            postUpdate
        )
        context.log("FF_BUSTER_SYNC_PATCHED")
    end

    function self.beginRun()
        activeLogged = false
    end

    return self
end

return BusterSync