local Commands = {}

function Commands.new(context, online, rngService, tracer, overlay, performance)
    local self = {}

    local function words(text)
        local result = {}
        for word in tostring(text or ""):gmatch("%S+") do result[#result + 1] = word end
        return result
    end

    function self.execute(_, name, parameters)
        if name ~= "imc" then return end
        local args = words(parameters)
        local action = string.lower(args[1] or "help")
        if action == "status" then
            local connected, locals, remotes = online.connection()
            context.console(string.format("status=%s frame=%d local=%s remote=%s trace=%s overlay=%s digest=%s",
                connected and "online" or "waiting", context.game:GetFrameCount(),
                table.concat(locals, ","), table.concat(remotes, ","),
                tostring(tracer.isEnabled()), tostring(overlay.isEnabled()), tracer.lastDigest()))
        elseif action == "snapshot" then
            context.console("snapshot written digest=" .. tracer.detailed("manual"))
        elseif action == "dump" then
            tracer.dump("manual")
            context.console("ring written entries=" .. tracer.entryCount())
        elseif action == "trace" and (args[2] == "on" or args[2] == "off") then
            tracer.setEnabled(args[2] == "on")
            context.console("trace=" .. tostring(tracer.isEnabled()))
        elseif action == "overlay" and (args[2] == "on" or args[2] == "off") then
            overlay.setEnabled(args[2] == "on")
            context.console("overlay=" .. tostring(overlay.isEnabled()))
        elseif action == "perf" then
            local mode = string.lower(args[2] or "now")
            if mode == "on" or mode == "off" then
                performance.setEnabled(mode == "on")
                context.console("perf=" .. tostring(performance.isEnabled()))
            elseif mode == "detail" and (args[3] == "on" or args[3] == "off") then
                performance.setDetailed(args[3] == "on")
                context.console("perf_detail=" .. tostring(performance.isDetailed()))
            else
                performance.report("manual")
                context.console("performance report written")
            end
        elseif action == "rng" then
            local records = rngService.records()
            context.console("rng streams=" .. tostring(#records))
            for index, record in ipairs(records) do
                context.log(string.format("RNG_STREAM index=%d seed=%d shift=%d refs=%d identity=%s",
                    index, record.seed, record.shift, record.references, record.identity))
            end
        else
            context.console("imc status | snapshot | dump | rng | perf [now/on/off/detail on|off] | trace on/off | overlay on/off")
        end
    end

    return self
end

return Commands
