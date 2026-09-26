local Context = {}

function Context.new(mod, version, prefix)
    local self = {
        mod = mod,
        game = Game(),
        version = version,
        prefix = prefix,
        modulus = 2147483647
    }

    function self.safe(defaultValue, callback)
        local ok, value = pcall(callback)
        if ok and value ~= nil then return value end
        return defaultValue
    end

    function self.rounded(value, scale)
        value = tonumber(value) or 0
        return math.floor(value * (scale or 1) + (value >= 0 and 0.5 or -0.5))
    end

    function self.mix(hash, value)
        local text = tostring(value or "")
        for i = 1, #text do
            hash = (hash * 65599 + string.byte(text, i)) % self.modulus
        end
        return hash
    end

    function self.log(message)
        Isaac.DebugString(self.prefix .. " " .. tostring(message))
    end

    function self.console(message)
        self.log(message)
        self.safe(nil, function()
            Isaac.ConsoleOutput(self.prefix .. " " .. tostring(message) .. "\n")
        end)
    end

    return self
end

return Context
