local LaunchedEntitySync = {}

function LaunchedEntitySync.new(context, online)
    local self = {}
    local installed = false
    local rawEnemyRender
    local rawEffectRender
    local npcTypes = {}

    local function referencesFunction(fn, target, visited, depth)
        if fn == target then return true end
        if type(fn) ~= "function" or not debug or not debug.getupvalue then return false end
        if depth >= 8 then return false end
        visited = visited or {}
        if visited[fn] then return false end
        visited[fn] = true

        for index = 1, 64 do
            local name, value = debug.getupvalue(fn, index)
            if not name then break end
            if type(value) == "function"
            and referencesFunction(value, target, visited, depth + 1) then
                return true
            end
        end
        return false
    end

    local function suppressEnemyRenderCallbacks()
        local patched = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_POST_NPC_RENDER, false)
        end)

        for _, callback in ipairs(callbacks) do
            local current = callback.Function
            if callback.Mod == FiendFolio
            and type(current) == "function"
            and referencesFunction(current, rawEnemyRender, nil, 0) then
                if type(callback.Param) == "number" then
                    npcTypes[callback.Param] = true
                end
                local originalCallback = current
                callback.Function = function(owner, npc, ...)
                    if online.isConnected() then return end
                    return originalCallback(owner, npc, ...)
                end
                patched = patched + 1
            end
        end
        return patched
    end

    local function setCollision(entity, data, tab, height)
        if not tab.collision then return end

        if height < tab.collision then
            entity.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
            entity.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
        else
            entity.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_GROUND
            if entity:ToNPC() and data.playerobjectscoll then
                entity.EntityCollisionClass = EntityCollisionClass.ENTCOLL_PLAYEROBJECTS
            else
                entity.EntityCollisionClass = EntityCollisionClass.ENTCOLL_ALL
            end
        end
    end

    local function advanceLaunch(entity, data)
        local tab = data.launchedEnemyInfo
        if not tab then return end

        local npc = entity:ToNPC()
        if npc and npc:GetPauseTime() > 0 then return end

        tab.zVel = tab.zVel or 0
        tab.frames = tab.frames or 0
        tab.accel = tab.accel or 0.3

        if tab.extraFunc then tab.extraFunc(entity, tab) end
        if tab.vel then entity.Velocity = tab.vel end

        if tab.custom then
            tab.custom(entity, tab)
            return
        end

        local usePositionOffset = tab.pos == true
        local currentOffset = usePositionOffset and entity.PositionOffset or entity.SpriteOffset
        tab.height = tab.height or currentOffset.Y

        local offset = tab.height + tab.zVel + tab.accel / 2
        local nextOffset = Vector(currentOffset.X, offset)
        if usePositionOffset then
            entity.PositionOffset = nextOffset
        else
            entity.SpriteOffset = nextOffset
        end

        tab.height = offset
        tab.zVel = tab.zVel + tab.accel

        if offset > 0 then
            data.launchedEnemyInfo = nil
            data.launchedEnemyLanded = true
            if tab.landFunc then tab.landFunc(entity, tab) end

            -- The original NPC render controller snaps the simulated height on landing.
            if npc then
                if usePositionOffset then
                    entity.PositionOffset = Vector(entity.PositionOffset.X, 0)
                else
                    entity.SpriteOffset = Vector(entity.SpriteOffset.X, 0)
                end
            end
        end

        setCollision(entity, data, tab, offset)
    end

    local function advanceFollowParent(entity, data)
        local tab = data.followParentInfo
        if not tab then return end

        if not tab.init then
            tab.init = true
            tab.recordParent = {}
        end
        tab.max = tab.max or 10
        tab.min = tab.min or 2
        tab.parent = tab.parent or entity.Parent

        if tab.specialFunc then tab.specialFunc(entity, tab) end

        if tab.parent and tab.parent:Exists() then
            table.insert(tab.recordParent, {
                position = tab.parent.Position,
                velocity = tab.parent.Velocity
            })
            if #tab.recordParent > tab.max then table.remove(tab.recordParent, 1) end

            if #tab.recordParent > tab.min then
                entity.Position = tab.recordParent[tab.min - 1].position
                entity.Velocity = tab.recordParent[tab.min - 1].velocity
            end
        else
            data.followParentInfo = nil
            data.followParentStopped = true
        end
    end

    local function isManagedEffect(entity)
        if entity.Type ~= EntityType.ENTITY_EFFECT then return false end
        if entity.Variant == 16 then return true end

        local ff = FiendFolio.FF
        return (ff.Dogboard and entity.Variant == ff.Dogboard.Var
                and entity.SubType == ff.Dogboard.Sub)
            or (ff.LunksackNeedle and entity.Variant == ff.LunksackNeedle.Var
                and entity.SubType == ff.LunksackNeedle.Sub)
            or (ff.FriendCasing and entity.Variant == ff.FriendCasing.Var
                and entity.SubType == ff.FriendCasing.Sub)
    end

    local function isManaged(entity)
        if entity:ToNPC() then return npcTypes[entity.Type] == true end
        if entity.Type == EntityType.ENTITY_PICKUP then
            return entity.Variant == 10 or entity.Variant == 20
        end
        return isManagedEffect(entity)
    end

    local function update()
        if not online.isConnected() or not FiendFolio then return end

        local entities = Isaac.GetRoomEntities()
        table.sort(entities, function(left, right)
            if left.InitSeed == right.InitSeed then return left.Index < right.Index end
            return left.InitSeed < right.InitSeed
        end)

        for _, entity in ipairs(entities) do
            if isManaged(entity) then
                local data = FiendFolio:GetEntityData(entity)
                if data.launchedEnemyInfo then advanceLaunch(entity, data) end
                if entity:ToNPC() and data.followParentInfo then
                    advanceFollowParent(entity, data)
                end
            end
        end
    end

    function self.install()
        if installed or not FiendFolio
        or type(FiendFolio.LaunchedEnemyRender) ~= "function"
        or type(FiendFolio.LaunchedEffectRender) ~= "function" then
            return false
        end

        rawEnemyRender = FiendFolio.LaunchedEnemyRender
        rawEffectRender = FiendFolio.LaunchedEffectRender

        local effectWrapper = function(...)
            if online.isConnected() then return end
            return rawEffectRender(...)
        end
        FiendFolio.LaunchedEffectRender = effectWrapper

        local patchedCallbacks = suppressEnemyRenderCallbacks()
        context.mod:AddCallback(ModCallbacks.MC_POST_UPDATE, update)

        installed = true
        context.log(string.format(
            "FF_LAUNCHED_ENTITY_SYNC_PATCHED npc_callbacks=%d",
            patchedCallbacks))
        return true
    end

    return self
end

return LaunchedEntitySync