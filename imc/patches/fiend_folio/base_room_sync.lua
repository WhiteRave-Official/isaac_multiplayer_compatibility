local BaseRoomSync = {}

function BaseRoomSync.new(context, online)
    local self = {}
    local generatedLevel

    local function levelIdentity()
        local level = context.game:GetLevel()
        return table.concat({
            context.game:GetSeeds():GetStartSeed(),
            level:GetStage(),
            level:GetStageType(),
            level:GetStartingRoomIndex()
        }, ":")
    end

    function self.newRoom()
        if not online.isConnected()
        or not StageAPI
        or StageAPI.CurrentStage
        or type(StageAPI.GenerateBaseRoom) ~= "function" then
            return
        end

        local identity = levelIdentity()
        if generatedLevel == identity then return end

        -- StageAPI uses local transition state to decide whether to generate the
        -- base floor. Fill only missing rooms so existing room state is preserved.
        local generated = 0
        local level = context.game:GetLevel()
        local rooms = level:GetRooms()
        for index = 0, rooms.Size - 1 do
            local roomDesc = rooms:Get(index)
            if roomDesc then
                local dimension = StageAPI.GetDimension(roomDesc)
                if not StageAPI.GetLevelRoom(roomDesc.ListIndex, dimension) then
                    StageAPI.GenerateBaseRoom(roomDesc)
                    if StageAPI.GetLevelRoom(roomDesc.ListIndex, dimension) then
                        generated = generated + 1
                    end
                end
            end
        end

        generatedLevel = identity
        context.log(string.format(
            "FF_BASE_ROOM_SYNC_GENERATED level=%s missing=%d", identity, generated))
    end

    function self.reset()
        generatedLevel = nil
    end

    return self
end

return BaseRoomSync