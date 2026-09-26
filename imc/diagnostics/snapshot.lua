local Snapshot = {}

function Snapshot.new(context)
    local self = {}

    local function playerRecord(index)
        local player = Isaac.GetPlayer(index)
        return table.concat({
            index, context.safe(0, function() return player.InitSeed end),
            context.safe(0, function() return player:GetPlayerType() end),
            context.rounded(context.safe(0, function() return player.Position.X end), 100),
            context.rounded(context.safe(0, function() return player.Position.Y end), 100),
            context.rounded(context.safe(0, function() return player.Velocity.X end), 100),
            context.rounded(context.safe(0, function() return player.Velocity.Y end), 100),
            context.safe(0, function() return player:GetHearts() end),
            context.safe(0, function() return player:GetMaxHearts() end),
            context.safe(0, function() return player:GetSoulHearts() end),
            context.safe(0, function() return player:GetBoneHearts() end),
            context.safe(0, function() return player:GetBrokenHearts() end),
            context.safe(0, function() return player:GetCoins() end),
            context.safe(0, function() return player:GetBombs() end),
            context.safe(0, function() return player:GetKeys() end),
            context.safe(0, function() return player:GetCollectibleCount() end),
            context.safe(0, function() return player:GetTrinket(0) end),
            context.safe(0, function() return player:GetTrinket(1) end),
            context.safe(0, function() return player:GetActiveItem(ActiveSlot.SLOT_PRIMARY) end),
            context.safe(0, function() return player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) end),
            context.rounded(context.safe(0, function() return player.Damage end), 1000),
            context.rounded(context.safe(0, function() return player.MoveSpeed end), 1000),
            context.rounded(context.safe(0, function() return player.MaxFireDelay end), 1000),
            context.rounded(context.safe(0, function() return player.ShotSpeed end), 1000),
            context.rounded(context.safe(0, function() return player.TearRange end), 1000),
            context.rounded(context.safe(0, function() return player.Luck end), 1000)
        }, ":")
    end

    local function entityRecord(entity)
        return table.concat({
            context.safe(0, function() return entity.Type end),
            context.safe(0, function() return entity.Variant end),
            context.safe(0, function() return entity.SubType end),
            context.safe(0, function() return entity.InitSeed end),
            context.rounded(context.safe(0, function() return entity.Position.X end), 100),
            context.rounded(context.safe(0, function() return entity.Position.Y end), 100),
            context.rounded(context.safe(0, function() return entity.Velocity.X end), 100),
            context.rounded(context.safe(0, function() return entity.Velocity.Y end), 100),
            context.rounded(context.safe(0, function() return entity.HitPoints end), 100),
            context.rounded(context.safe(0, function() return entity.MaxHitPoints end), 100),
            context.safe(0, function() return entity.State end),
            context.safe(0, function() return entity.StateFrame end),
            context.safe(0, function() return entity.FrameCount end),
            context.safe(0, function() return entity.Timeout end),
            context.safe(0, function() return entity.Parent and entity.Parent.InitSeed or 0 end),
            context.safe(0, function() return entity.SpawnerEntity and entity.SpawnerEntity.InitSeed or 0 end)
        }, ":")
    end

    function self.capture(details)
        local level = context.game:GetLevel()
        local room = context.game:GetRoom()
        local seeds = context.game:GetSeeds()
        local players, entities = {}, {}
        for i = 0, context.game:GetNumPlayers() - 1 do
            players[#players + 1] = playerRecord(i)
        end
        for _, entity in ipairs(Isaac.GetRoomEntities()) do
            entities[#entities + 1] = entityRecord(entity)
        end
        table.sort(entities)

        local header = table.concat({
            context.game:GetFrameCount(), room:GetFrameCount(),
            context.safe(0, function() return seeds:GetStartSeed() end),
            context.safe(0, function() return level:GetStage() end),
            context.safe(0, function() return level:GetStageType() end),
            context.safe(0, function() return level:GetCurrentRoomIndex() end),
            context.safe(0, function() return level:GetDimension() end),
            context.safe(0, function() return room:GetSpawnSeed() end),
            context.safe(0, function() return room:GetDecorationSeed() end),
            #players, #entities
        }, ":")

        local hash = context.mix(17, header)
        for _, value in ipairs(players) do hash = context.mix(hash, value) end
        for _, value in ipairs(entities) do hash = context.mix(hash, value) end
        local digest = string.format("%08x", hash)
        local summary = string.format(
            "frame=%d roomFrame=%d stage=%d room=%d players=%d entities=%d digest=%s",
            context.game:GetFrameCount(), room:GetFrameCount(), level:GetStage(),
            level:GetCurrentRoomIndex(), #players, #entities, digest)
        return summary, digest, details and players or nil, details and entities or nil
    end

    return self
end

return Snapshot
