local RNGService = {}

function RNGService.new(context, native)
    local self = {}
    local rawConstructor = RNG
    local rawMathRandom = math.random
    local rawMathRandomSeed = math.randomseed
    local rawRandomVector = RandomVector
    local rawRandom = Random
    local records = {}
    local activeStream
    local activeKey
    local contextResolver
    local globalsInstalled = false

    local function rawMath(lower, upper)
        if lower == nil then return rawMathRandom() end
        if upper == nil then return rawMathRandom(lower) end
        return rawMathRandom(lower, upper)
    end

    local function resolvedStream(kind)
        if activeStream then return activeStream, activeKey end
        if contextResolver then return contextResolver(kind) end
        return nil, nil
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
            local stream = resolvedStream("math_random")
            if not stream then return rawMath(lower, upper) end
            return deterministicMath(stream, lower, upper)
        end
        math.randomseed = function(seed)
            local stream, key = resolvedStream("math_randomseed")
            if not stream then return rawMathRandomSeed(seed) end
            stream:SetSeed(self.stableSeed(
                key .. ":manual"), 35)
        end
        RandomVector = function()
            local stream = resolvedStream("random_vector")
            if not stream then return rawRandomVector() end
            return Vector.FromAngle(stream:RandomFloat() * 360)
        end
        Random = function()
            local stream = resolvedStream("random")
            if not stream then return rawRandom() end
            return deterministicRandom(stream)
        end
        RNG = function(seed, shift)
            local stream = resolvedStream("rng_constructor")
            if not stream then
                local rng = rawConstructor()
                if seed ~= nil then
                    local normalized = math.floor(math.abs(tonumber(seed) or 1)) % context.modulus
                    rng:SetSeed(normalized > 0 and normalized or 1, shift or 35)
                end
                return rng
            end
            if seed ~= nil then return self.construct(seed, shift) end
            return self.construct(deterministicRandom(stream), shift)
        end

        globalsInstalled = true
    end

    function self.setContextResolver(resolver)
        contextResolver = resolver
    end

    function self.current(kind)
        return resolvedStream(kind or "deferred_capture")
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
