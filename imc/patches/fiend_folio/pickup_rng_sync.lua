local PickupRNGSync = {}

function PickupRNGSync.new(context, online)
    local self = {}
    local tools = include("imc.patches.fiend_folio.callback_tools")
    local installed = false

    local function entitySeed(entity, salt)
        local seed = context.safe(1, function() return entity.InitSeed end)
        return context.mix(math.abs(seed or 1) % context.modulus, salt)
    end

    local function guardedOverride(target, name, replacement, callback)
        local previous = target[name]
        target[name] = replacement
        local result = table.pack(xpcall(callback, debug.traceback))
        target[name] = previous
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    function self.install()
        if installed or not FiendFolio then return false end
        local patched = tools.patch(context, ModCallbacks.MC_PRE_PICKUP_COLLISION,
            "xalum/pickups/medley_penny.lua", 64, function(original)
                return function(owner, pickup, ...)
                    if not online.isConnected() then return original(owner, pickup, ...) end
                    local args = table.pack(...)
                    return guardedOverride(Isaac, "GetRandomPosition", function()
                        local room = context.game:GetRoom()
                        local size = math.max(1, room:GetGridSize())
                        return room:GetGridPosition(entitySeed(pickup, "medley-position") % size)
                    end, function()
                        return original(owner, pickup, table.unpack(args, 1, args.n))
                    end)
                end
            end)

        local function patchEraser(callbackID, line)
            patched = patched + tools.patch(context, callbackID,
                "catinsurance/pickups/spare_eraser.lua", line, function(original)
                    return function(owner, pickup, ...)
                        if not online.isConnected() then return original(owner, pickup, ...) end
                        local args = table.pack(...)
                        return guardedOverride(EntityPickup, "GetRandomPickupVelocity", function()
                            local seed = entitySeed(pickup, "spare-eraser-velocity")
                            local angle = seed % 360
                            local speed = 2.5 + (math.floor(seed / 360) % 101) / 100
                            return Vector.FromAngle(angle):Resized(speed)
                        end, function()
                            return original(owner, pickup, table.unpack(args, 1, args.n))
                        end)
                    end
                end)
        end
        patchEraser(ModCallbacks.MC_POST_PICKUP_UPDATE, 41)
        patchEraser(ModCallbacks.MC_POST_OPEN_CHEST, 52)
        installed = patched == 3
        context.log(string.format("FF_PICKUP_RNG_SYNC_PATCHED callbacks=%d", patched))
        return patched > 0
    end

    return self
end

return PickupRNGSync
