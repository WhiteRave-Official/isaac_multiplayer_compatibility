local RNGService = {}

function RNGService.new(context)
    local self = {}
    local rawConstructor = RNG
    local rawMathRandom = math.random
    local rawMathRandomSeed = math.randomseed
    local rawRandomVector = RandomVector
    local rawRandom = Random
    local records = {}
    local activeStream
    local activeKey
    local globalsInstalled = false

    local function rawMath(lower, upper)
        if lower == nil then return rawMathRandom() end
        if upper == nil then return rawMathRandom(lower) end
        return rawMathRandom(lower, upper)
    end

    local function deterministicMath(stream, lower, upper)
        if lower == nil then return stream:RandomFloat() end
        if upper == nil then
            if type(lower) ~= "number" or lower < 1 or lower % 1 ~= 0 then
                return rawMath(lower)
            end
            return stream:RandomInt(lower) + 1
        end
        if type(lower) ~= "number" or type(upper) ~= "number"
        or lower % 1 ~= 0 or upper % 1 ~= 0 or upper < lower then
            return rawMath(lower, upper)
        end
        return lower + stream:RandomInt(upper - lower + 1)
    end

    local function deterministicRandom(stream)
        return stream:RandomInt(65536) * 65536 + stream:RandomInt(65536)
    end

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

    function self.installGlobals()
        if globalsInstalled then return end

        math.random = function(lower, upper)
            if not activeStream then return rawMath(lower, upper) end
            return deterministicMath(activeStream, lower, upper)
        end
        math.randomseed = function(seed)
            if not activeStream then return rawMathRandomSeed(seed) end
            activeStream:SetSeed(self.stableSeed(
                activeKey .. ":manual:" .. tostring(seed)), 35)
        end
        RandomVector = function()
            if not activeStream then return rawRandomVector() end
            return Vector.FromAngle(activeStream:RandomFloat() * 360)
        end
        Random = function()
            if not activeStream then return rawRandom() end
            return deterministicRandom(activeStream)
        end
        RNG = function(seed, shift)
            if not activeStream then
                local rng = rawConstructor()
                if seed ~= nil then
                    local normalized = math.floor(math.abs(tonumber(seed) or 1)) % context.modulus
                    rng:SetSeed(normalized > 0 and normalized or 1, shift or 35)
                end
                return rng
            end
            if seed ~= nil then return self.construct(seed, shift) end
            return self.construct(deterministicRandom(activeStream), shift)
        end

        globalsInstalled = true
    end

    function self.scope(stream, key, callback, ...)
        local previousStream, previousKey = activeStream, activeKey
        activeStream, activeKey = stream, key
        local errorHandler = debug and debug.traceback or tostring
        local result = table.pack(xpcall(callback, errorHandler, ...))
        activeStream, activeKey = previousStream, previousKey
        if not result[1] then error(result[2], 0) end
        for index = 2, result.n do
            result[index - 1] = result[index]
        end
        result[result.n] = nil
        result.n = result.n - 1
        return result
    end

    function self.scopeVoid(stream, key, callback, ...)
        local previousStream, previousKey = activeStream, activeKey
        activeStream, activeKey = stream, key
        local errorHandler = debug and debug.traceback or tostring
        local ok, failure = xpcall(callback, errorHandler, ...)
        activeStream, activeKey = previousStream, previousKey
        if not ok then error(failure, 0) end
    end

    function self.setRecords(value)
        records = value or {}
    end

    function self.records()
        return records
    end

    function self.reset()
        records = {}
        activeStream = nil
        activeKey = nil
    end

    return self
end

return RNGService