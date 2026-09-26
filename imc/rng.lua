local RNGService = {}

function RNGService.new(context)
    local self = {}
    local rawConstructor = RNG
    local records = {}

    function self.stableSeed(label)
        local seed = context.game:GetSeeds():GetStartSeed() % context.modulus
        seed = context.mix(seed, label)
        return seed > 0 and seed or 1
    end

    function self.createRaw()
        return rawConstructor()
    end

    function self.create(label, shift)
        local rng = rawConstructor()
        rng:SetSeed(self.stableSeed(label), shift or 35)
        return rng
    end

    function self.construct(seed, shift)
        local rng = rawConstructor()
        if seed ~= nil then
            local normalized = math.floor(math.abs(tonumber(seed) or 1)) % context.modulus
            rng:SetSeed(normalized > 0 and normalized or 1, shift or 35)
        end
        return rng
    end

    function self.setRecords(value)
        records = value or {}
    end

    function self.records()
        return records
    end

    function self.reset()
        records = {}
    end

    return self
end

return RNGService
