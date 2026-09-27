local NativeEffectSync = {}

function NativeEffectSync.new(context, online, performance)
    local self = {}
    local DATA_KEY = "IMCNativeEffectSync"
    local adapters = {}
    local activeLogged = {}

    local function register(name, motion, radiusX, radiusY, turnRate)
        local variant = EffectVariant[name]
        if type(variant) ~= "number" or adapters[variant] then return end
        adapters[variant] = {
            name = name,
            motion = motion,
            maxSpeed = math.max(0.35, radiusX * turnRate),
            verticalScale = radiusY / radiusX,
            turnRate = turnRate
        }
    end

    register("WISP", "float", 18, 11, 0.023)
    register("TINY_FLY", "fly", 16, 10, 0.055)
    register("TINY_BUG", "crawl", 13, 8, 0.035)
    register("WALL_BUG", "crawl", 16, 5, 0.029)
    register("BEETLE", "crawl", 11, 7, 0.031)
    register("WORM", "crawl", 9, 5, 0.027)
    register("BUTTERFLY", "fly", 22, 14, 0.041)

    local function stateFor(effect, adapter)
        local data = effect:GetData()
        local state = data[DATA_KEY]
        if state then return state end

        local seed = math.abs(effect.InitSeed or 1)
        local angle = (seed % 6283) / 1000
        local speed = adapter.maxSpeed * (0.88 + (math.floor(seed / 97) % 25) / 100)
        state = {
            angle = angle,
            direction = (math.floor(seed / 17) % 2 == 0) and 1 or -1,
            phase = (math.floor(seed / 41) % 6283) / 1000,
            speed = speed,
            turnRate = adapter.turnRate * (0.88 + (math.floor(seed / 193) % 25) / 100),
            velocity = Vector(math.cos(angle), math.sin(angle)) * speed
        }
        data[DATA_KEY] = state
        return state
    end

    local function desiredVelocity(adapter, state)
        state.angle = state.angle + state.turnRate * state.direction
        local x
        local y
        if adapter.motion == "crawl" then
            x = math.cos(state.angle)
            y = math.sin(state.angle * 0.73 + state.phase) * adapter.verticalScale * 0.65
        elseif adapter.motion == "fly" then
            x = math.cos(state.angle * 1.31)
            y = math.cos(state.angle * 2.17 + state.phase) * adapter.verticalScale
        else
            x = math.cos(state.angle)
            y = math.sin(state.angle * 1.37 + state.phase) * adapter.verticalScale
        end

        local direction = Vector(x, y)
        if direction:LengthSquared() < 0.0001 then return Vector.Zero end
        return direction:Resized(state.speed)
    end

    local function deterministicUpdate(_, effect)
        if not online.isConnected() then return end

        local adapter = adapters[effect.Variant]
        if not adapter then return end

        local sampled = performance and performance.shouldSample()
        local started = sampled and performance.begin()
        if performance then performance.count("imc.native_effect") end
        local state = stateFor(effect, adapter)
        local desired = desiredVelocity(adapter, state)
        state.velocity = state.velocity * 0.88 + desired * 0.12

        local room = context.game:GetRoom()
        local nextPosition = effect.Position + state.velocity
        if not room:IsPositionInRoom(nextPosition, 8) then
            state.direction = -state.direction
            state.angle = state.angle + math.pi
            state.velocity = state.velocity * -0.65
            nextPosition = room:GetClampedPosition(effect.Position + state.velocity, 8)
        end

        effect.Velocity = state.velocity
        effect.Position = nextPosition

        if not activeLogged[effect.Variant] then
            context.log("FF_NATIVE_EFFECT_SYNC_ACTIVE variant=" .. adapter.name)
            activeLogged[effect.Variant] = true
        end

        if sampled then performance.sample("imc.native_effect", started) end
        -- Native updates consume unsynchronised RNG, so movement is integrated here instead.
        return true
    end

    function self.install()
        local count = 0
        for variant in pairs(adapters) do
            context.mod:AddPriorityCallback(
                ModCallbacks.MC_PRE_EFFECT_UPDATE,
                -math.huge,
                deterministicUpdate,
                variant
            )
            count = count + 1
        end
        context.log("FF_NATIVE_EFFECT_SYNC_PATCHED variants=" .. count)
    end

    function self.beginRun()
        activeLogged = {}
    end

    return self
end

return NativeEffectSync