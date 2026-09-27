local CallbackTools = {}

local function functionInfo(fn)
    if type(fn) ~= "function" or not debug or not debug.getinfo then return nil end
    local info = debug.getinfo(fn, "S")
    if not info then return nil end
    return (info.source or info.short_src or ""):gsub(string.char(92), "/"):lower(),
        info.linedefined or -1
end

function CallbackTools.find(fn, sourceSuffix, line, visited, depth)
    if type(fn) ~= "function" or (depth or 0) >= 8 then return false end
    visited = visited or {}
    if visited[fn] then return false end
    visited[fn] = true
    local source, defined = functionInfo(fn)
    sourceSuffix = sourceSuffix:lower()
    if source and source:sub(-#sourceSuffix) == sourceSuffix
    and (line == nil or defined == line) then return true end
    if not debug or not debug.getupvalue then return false end
    for index = 1, 64 do
        local name, value = debug.getupvalue(fn, index)
        if not name then break end
        if type(value) == "function"
        and CallbackTools.find(value, sourceSuffix, line, visited, (depth or 0) + 1) then
            return true
        end
    end
    return false
end

function CallbackTools.patch(context, callbackID, sourceSuffix, line, factory)
    local count = 0
    local callbacks = context.safe({}, function() return Isaac.GetCallbacks(callbackID, false) end)
    for _, callback in ipairs(callbacks) do
        local original = callback.Function
        if callback.Mod == FiendFolio
        and CallbackTools.find(original, sourceSuffix, line) then
            callback.Function = factory(original, callback)
            count = count + 1
        end
    end
    return count
end

return CallbackTools
