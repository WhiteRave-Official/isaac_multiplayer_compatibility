local GrowingPennySync = {}

function GrowingPennySync.new(context, online)
    local self = {}
    local installed = false
    local FRAMES_PER_DAY = 86400 * 30
    local STANDARD_PENNY_SIZE = 12

    function self.install()
        if installed or not FiendFolio then return false end
        local originalUpdate = FiendFolio.pennyThatDoublesInSizeEveryDayBehaviour
        local originalCopy = FiendFolio.copyPennyThatDoublesSize
        if type(originalUpdate) ~= "function" or type(originalCopy) ~= "function" then
            context.log("FF_GROWING_PENNY_SYNC_PATCHED functions=0")
            return false
        end

        FiendFolio.pennyThatDoublesInSizeEveryDayBehaviour = function(mod, penny)
            if not online.isConnected() then return originalUpdate(mod, penny) end
            local data = FiendFolio.getFieldInit(FiendFolio.savedata,
                "run", "level", "PennyData", tostring(penny.InitSeed), {})
            local frame = context.game:GetFrameCount()
            data.IMCGrowthFrames = data.IMCGrowthFrames or 0
            if data.IMCLastGrowthFrame ~= nil then
                data.IMCGrowthFrames = data.IMCGrowthFrames
                    + math.max(0, frame - data.IMCLastGrowthFrame)
            end
            data.IMCLastGrowthFrame = frame
            local limit = penny.SubType == FiendFolio.PICKUP.COIN.PENNY_THAT_DOUBLES_IN_SIZE_EVERY_DAY
                and 16 or 10
            local days = math.min(math.floor(data.IMCGrowthFrames / FRAMES_PER_DAY), limit)
            local modifier = 2 ^ days
            penny.Size = STANDARD_PENNY_SIZE * modifier
            penny.SpriteScale = Vector(modifier, modifier)
        end

        FiendFolio.copyPennyThatDoublesSize = function(mod, penny, newPenny)
            if not online.isConnected() then return originalCopy(mod, penny, newPenny) end
            local source = FiendFolio.getFieldInit(FiendFolio.savedata,
                "run", "level", "PennyData", tostring(penny.InitSeed), {})
            local target = FiendFolio.getFieldInit(FiendFolio.savedata,
                "run", "level", "PennyData", tostring(newPenny.InitSeed), {})
            target.IMCGrowthFrames = source.IMCGrowthFrames or 0
            target.IMCLastGrowthFrame = context.game:GetFrameCount()
        end
        installed = true
        context.log("FF_GROWING_PENNY_SYNC_PATCHED functions=2")
        return true
    end

    return self
end

return GrowingPennySync
