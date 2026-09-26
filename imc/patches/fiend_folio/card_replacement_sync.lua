local CardReplacementSync = {}

function CardReplacementSync.new(context, online, rngService)
    local self = {}
    local active = false
    local installed = false

    local function setUpvalue(fn, name, value)
        if not debug or not debug.getupvalue or not debug.setupvalue then
            return false
        end
        for index = 1, 64 do
            local upvalueName = debug.getupvalue(fn, index)
            if not upvalueName then break end
            if upvalueName == name then
                debug.setupvalue(fn, index, value)
                return true
            end
        end
        return false
    end

    function self.install()
        if installed then return true end
        installed = FiendFolio
            and type(FiendFolio.CardReplacement) == "function"
            or false
        return installed
    end

    function self.activate()
        if active or not online.isConnected() then return active end
        if not self.install()
        or type(FiendFolio.savedata) ~= "table" then
            return false
        end

        local rng = rngService.create("fiendfolio-card-replacement", 35)
        local rngPatched = setUpvalue(
            FiendFolio.CardReplacement, "getCardRNG", rng)
        local guardPatched = setUpvalue(
            FiendFolio.CardReplacement, "skipGetCard", nil)
        if not rngPatched then return false end

        FiendFolio.savedata.cardRngSeed = rng:GetSeed()
        active = true
        context.log(string.format(
            "FF_CARD_REPLACEMENT_RNG_SYNCED seed=%d guard=%s",
            rng:GetSeed(), tostring(guardPatched)))
        return true
    end

    function self.beginRun()
        active = false
        return self.activate()
    end

    function self.reset()
        active = false
    end

    return self
end

return CardReplacementSync
