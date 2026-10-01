local RoomExitArbitration = {}

function RoomExitArbitration.new(context, native)
    local self = {}
    local lastSerial = 0

    function self.update()
        local snapshot = native.roomExitSnapshot()
        if not snapshot then return end

        local serial = tonumber(snapshot.serial) or 0
        if serial <= lastSerial then return end
        lastSerial = serial
        context.log(string.format(
            "ROOM_EXIT_CONFLICT_BLOCKED frame=%d winner=%d target=%d rejected=%d rejected_target=%d total=%d",
            tonumber(snapshot.frame) or -1,
            tonumber(snapshot.winner) or -1,
            tonumber(snapshot.winner_target) or -1,
            tonumber(snapshot.rejected) or -1,
            tonumber(snapshot.rejected_target) or -1,
            tonumber(snapshot.blocked) or 0))
    end

    function self.reset()
        local snapshot = native.roomExitSnapshot()
        lastSerial = snapshot and tonumber(snapshot.serial) or 0
    end

    return self
end

return RoomExitArbitration
