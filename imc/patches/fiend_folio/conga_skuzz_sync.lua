local CongaSkuzzSync = {}

function CongaSkuzzSync.new(context, online)
    local self = {}
    local TYPE = 114
    local VARIANT = 44

    local function less(a, b)
        if a.Position.X ~= b.Position.X then return a.Position.X < b.Position.X end
        if a.Position.Y ~= b.Position.Y then return a.Position.Y < b.Position.Y end
        return a.InitSeed < b.InitSeed
    end

    local function nearestFrom(current, candidates)
        local bestIndex
        local bestDistance
        for index, candidate in ipairs(candidates) do
            local distance = current.Position:DistanceSquared(candidate.Position)
            if distance < 3600 and (not bestDistance or distance < bestDistance
            or (distance == bestDistance and less(candidate, candidates[bestIndex]))) then
                bestIndex = index
                bestDistance = distance
            end
        end
        return bestIndex
    end

    local function takeComponent(pending)
        table.sort(pending, less)
        local chain = { table.remove(pending, 1) }
        while #pending > 0 do
            local index = nearestFrom(chain[#chain], pending)
            if not index then break end
            chain[#chain + 1] = table.remove(pending, index)
        end
        return chain
    end

    local function normalizeChain(chain)
        for index, entity in ipairs(chain) do
            local npc = entity:ToNPC()
            local data = FiendFolio:GetEntityData(entity)
            entity.Parent = index > 1 and chain[index - 1] or nil
            entity.Child = index < #chain and chain[index + 1] or nil
            entity.SubType = index == 1 and 1 or 0
            npc.I1 = index - 1
            data.trueLeader = index == 1
            data.leadingMember = true
        end
    end

    local function normalizeRoom()
        if not online.isConnected() or not FiendFolio then return end
        local entities = Isaac.FindByType(TYPE, VARIANT, -1, false, false)
        if #entities < 2 then return end

        local pending = {}
        for _, entity in ipairs(entities) do
            entity.Parent = nil
            entity.Child = nil
            pending[#pending + 1] = entity
        end

        local normalized = 0
        while #pending > 0 do
            local chain = takeComponent(pending)
            normalizeChain(chain)
            normalized = normalized + #chain
        end
        context.log("FF_CONGA_SKUZZ_SYNC_ACTIVE entities=" .. normalized)
    end

    function self.install()
        context.mod:AddPriorityCallback(ModCallbacks.MC_POST_NEW_ROOM, -math.huge, normalizeRoom)
        context.log("FF_CONGA_SKUZZ_SYNC_PATCHED")
    end

    return self
end

return CongaSkuzzSync