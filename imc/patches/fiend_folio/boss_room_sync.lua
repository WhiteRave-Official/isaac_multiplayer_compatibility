local BossRoomSync = {}

function BossRoomSync.new(context, online)
    local self = {}
    local installed = false
    local rawSelectBoss

    function self.install()
        if installed
        or not FiendFolio
        or not StageAPI
        or type(StageAPI.SelectBoss) ~= "function" then
            return false
        end

        rawSelectBoss = StageAPI.SelectBoss
        StageAPI.SelectBoss = function(...)
            if not online.isConnected() then
                return rawSelectBoss(...)
            end

            -- Encounter history is local StageAPI state. Online level initialization can
            -- run a different number of provisional passes on each peer, so it cannot
            -- participate in deterministic boss selection.
            local encounteredBosses = StageAPI.EncounteredBosses
            StageAPI.EncounteredBosses = {}

            local errorHandler = debug and debug.traceback or tostring
            local result = table.pack(xpcall(rawSelectBoss, errorHandler, ...))
            StageAPI.EncounteredBosses = encounteredBosses

            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end

        installed = true
        context.log("FF_BOSS_ROOM_SYNC_PATCHED")
        return true
    end

    return self
end

return BossRoomSync