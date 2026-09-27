local StatusEntityOrderSync = {}

function StatusEntityOrderSync.new(context)
    local self = {}
    local installed = false

    local function entityLess(left, right)
        local leftEntity = left.entity
        local rightEntity = right.entity

        if leftEntity.InitSeed ~= rightEntity.InitSeed then
            return leftEntity.InitSeed < rightEntity.InitSeed
        end
        if leftEntity.Type ~= rightEntity.Type then
            return leftEntity.Type < rightEntity.Type
        end
        if leftEntity.Variant ~= rightEntity.Variant then
            return leftEntity.Variant < rightEntity.Variant
        end
        if leftEntity.SubType ~= rightEntity.SubType then
            return leftEntity.SubType < rightEntity.SubType
        end
        if leftEntity.Position.X ~= rightEntity.Position.X then
            return leftEntity.Position.X < rightEntity.Position.X
        end
        if leftEntity.Position.Y ~= rightEntity.Position.Y then
            return leftEntity.Position.Y < rightEntity.Position.Y
        end
        return tostring(left.key) < tostring(right.key)
    end

    local function stablePairs(statusEntities)
        local ordered = {}
        for key, entity in next, statusEntities do
            if entity then
                ordered[#ordered + 1] = { key = key, entity = entity }
            end
        end
        table.sort(ordered, entityLess)

        local index = 0
        return function()
            index = index + 1
            local entry = ordered[index]
            if entry then return entry.key, entry.entity end
        end
    end

    local function patchStatusTable(statusEntities)
        if type(statusEntities) ~= "table" then return false end

        local metatable = getmetatable(statusEntities)
        if metatable and metatable.IMCStableStatusOrder then return false end
        metatable = metatable or {}
        if metatable.__pairs and not metatable.IMCStableStatusOrder then
            return false
        end

        metatable.__pairs = stablePairs
        metatable.IMCStableStatusOrder = true
        setmetatable(statusEntities, metatable)
        return true
    end

    function self.install()
        if installed or not FiendFolio or type(FiendFolio.EnemiesWithStatus) ~= "table" then
            return false
        end

        local patched = 0
        for _, statusEntities in next, FiendFolio.EnemiesWithStatus do
            if patchStatusTable(statusEntities) then patched = patched + 1 end
        end

        installed = true
        context.log(string.format("FF_STATUS_ENTITY_ORDER_SYNC_PATCHED tables=%d", patched))
        return patched
    end

    return self
end

return StatusEntityOrderSync
