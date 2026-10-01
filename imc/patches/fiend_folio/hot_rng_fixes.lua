local HotRngFixes = {}

function HotRngFixes.new(context, online)
    local self = {}
    local installed = false
    local trailSequence = setmetatable({}, { __mode = "k" })

    local function callWithOverride(container, key, replacement, callback, ...)
        local originalGlobal = container[key]
        container[key] = replacement
        local arguments = table.pack(...)
        local errorHandler = debug and debug.traceback or tostring
        local result = table.pack(xpcall(function()
            return callback(table.unpack(arguments, 1, arguments.n))
        end, errorHandler))
        container[key] = originalGlobal
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end

    local function patchPetPeeve()
        local variant = context.safe(0, function()
            return FiendFolio.ITEM.FAMILIAR.PET_PEEVE
        end)
        if variant == 0 then return 0 end

        local patched = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_FAMILIAR_UPDATE, false)
        end)
        for _, callback in ipairs(callbacks) do
            if callback.Mod == FiendFolio and callback.Param == variant then
                local original = callback.Function
                callback.Function = function(owner, familiar, ...)
                    if not online.isConnected() then
                        return original(owner, familiar, ...)
                    end

                    local data = FiendFolio:GetEntityData(familiar)
                    local selectingTarget = not data.Charging
                        and not data.WaitFrame and not data.targetPos
                    if not selectingTarget then
                        return original(owner, familiar, ...)
                    end

                    local direction, directionCalls = 0, 0
                    local currentRandom = math.random
                    local function optimizedRandom(lower, upper)
                        -- The target scan is 161 radii * 4 directions. FF ignores
                        -- the loop direction and randomly picks a cardinal direction.
                        if upper == nil and lower == 4 and directionCalls < 644 then
                            directionCalls = directionCalls + 1
                            direction = direction % 4 + 1
                            return direction
                        end
                        return currentRandom(lower, upper)
                    end
                    return callWithOverride(math, "random", optimizedRandom,
                        original, owner, familiar, ...)
                end
                patched = patched + 1
            end
        end
        return patched
    end

    local function patchGrabberBlink()
        local variant = context.safe(0, function()
            return FiendFolio.ITEM.FAMILIAR.GRABBER
        end)
        if variant == 0 then return 0 end

        local patched = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_FAMILIAR_UPDATE, false)
        end)
        for _, callback in ipairs(callbacks) do
            if callback.Mod == FiendFolio and callback.Param == variant
            and callback.AddOrder == 37 then
                local original = callback.Function
                callback.Function = function(owner, familiar, ...)
                    if not online.isConnected() then
                        return original(owner, familiar, ...)
                    end

                    local currentRandom = math.random
                    local function blinkRandom(lower, upper)
                        if upper == nil and lower == 100 then
                            local seed = context.safe(1, function()
                                return familiar.InitSeed
                            end)
                            local frame = context.safe(context.game:GetFrameCount(), function()
                                return familiar.FrameCount
                            end)
                            local hash = context.mix(math.abs(seed or 1)
                                % context.modulus, frame)
                            return hash % 100 + 1
                        end
                        return currentRandom(lower, upper)
                    end
                    return callWithOverride(math, "random", blinkRandom,
                        original, owner, familiar, ...)
                end
                patched = patched + 1
            end
        end
        return patched
    end

    local function patchBabyBubbles()
        local patched = 0
        local callbacks = context.safe({}, function()
            return Isaac.GetCallbacks(ModCallbacks.MC_POST_UPDATE, false)
        end)
        for _, callback in ipairs(callbacks) do
            if callback.Mod == FiendFolio and callback.AddOrder == 72 then
                local original = callback.Function
                callback.Function = function(owner, ...)
                    if not online.isConnected() then
                        return original(owner, ...)
                    end

                    local currentRandom = math.random
                    local sequence = 0
                    local frame = context.game:GetFrameCount()
                    local startSeed = context.game:GetSeeds():GetStartSeed()
                    local function bubbleRandom(lower, upper)
                        if upper == nil and (lower == 2 ^ 31 or lower == 360) then
                            sequence = sequence + 1
                            local hash = context.mix(math.abs(startSeed)
                                % context.modulus, frame)
                            hash = context.mix(hash, sequence)
                            hash = context.mix(hash, lower)
                            return hash % lower + 1
                        end
                        return currentRandom(lower, upper)
                    end
                    return callWithOverride(math, "random", bubbleRandom,
                        original, owner, ...)
                end
                patched = patched + 1
            end
        end
        return patched
    end
    local function trailVector(spawnerEntity)
        local frame = context.safe(context.game:GetFrameCount(), function()
            return spawnerEntity.FrameCount
        end)
        local state = trailSequence[spawnerEntity]
        if not state or state.frame ~= frame then
            state = { frame = frame, count = 0 }
            trailSequence[spawnerEntity] = state
        end
        state.count = state.count + 1

        local seed = context.safe(1, function() return spawnerEntity.InitSeed end)
        local hash = context.mix(math.abs(seed or 1) % context.modulus, frame)
        hash = context.mix(hash, state.count)
        return Vector.FromAngle((hash % 36000) / 100)
    end

    local function patchStrangeMatterTrails()
        local original = FiendFolio.spawnStrangeTrail
        if type(original) ~= "function" then return 0 end

        FiendFolio.spawnStrangeTrail = function(owner, position, spawnerEntity, scale)
            if not online.isConnected() or not spawnerEntity then
                return original(owner, position, spawnerEntity, scale)
            end
            return callWithOverride(_G, "RandomVector", function()
                return trailVector(spawnerEntity)
            end, original, owner, position, spawnerEntity, scale)
        end
        return 1
    end

    function self.install()
        if installed or not FiendFolio then return false end
        local petPeeve = patchPetPeeve()
        local grabber = patchGrabberBlink()
        local babyBubbles = patchBabyBubbles()
        local strangeMatter = patchStrangeMatterTrails()
        installed = petPeeve > 0 and grabber > 0
            and babyBubbles > 0 and strangeMatter > 0
        context.log(string.format(
            "FF_HOT_RNG_FIXES_PATCHED pet_peeve=%d grabber=%d baby_bubbles=%d strange_matter=%d",
            petPeeve, grabber, babyBubbles, strangeMatter))
        return petPeeve + grabber + babyBubbles + strangeMatter > 0
    end

    function self.reset()
        trailSequence = setmetatable({}, { __mode = "k" })
    end

    return self
end

return HotRngFixes