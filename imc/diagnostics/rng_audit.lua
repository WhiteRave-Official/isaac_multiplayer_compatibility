local json = require("json")
local allowlist = include("imc.patches.fiend_folio.rng_allowlist")

local MAX_SAVE_BYTES = 1024 * 1024

local RngAudit = {}

function RngAudit.new(context, online, native)
    local self = {}
    local enabled = native.isAvailable()
    local runActive = false
    local root = { rng_audit = { version = 1, runs = 0, checkpoints = 0, callbacks = {} } }
    local fields = {
        "calls", "rng_callbacks", "rng_calls", "math_random", "math_randomseed",
        "random_vector", "random", "rng_constructor"
    }

    local function data()
        return root.rng_audit
    end

    local function load()
        if not context.mod:HasData() then return end
        local encoded = context.mod:LoadData()
        if #encoded > MAX_SAVE_BYTES then
            context.log("RNG_AUDIT_LEGACY_SAVE_DISCARDED bytes=" .. tostring(#encoded))
            return
        end
        local ok, decoded = pcall(json.decode, encoded)
        if ok and type(decoded) == "table" then
            root = decoded
            if type(root.rng_audit) ~= "table" then
                root.rng_audit = { version = 1, runs = 0, checkpoints = 0, callbacks = {} }
            end
            root.rng_audit.callbacks = root.rng_audit.callbacks or {}
            local pruned = 0
            for identity in pairs(root.rng_audit.callbacks) do
                if allowlist.contains(identity) then
                    root.rng_audit.callbacks[identity] = nil
                    pruned = pruned + 1
                end
            end
            if pruned > 0 then
                context.log("RNG_AUDIT_ALLOWLIST_PRUNED count=" .. tostring(pruned))
            end
        else
            context.log("RNG_AUDIT_LOAD_FAILED error=" .. tostring(decoded))
        end
    end

    local function save()
        local ok, encoded = pcall(json.encode, root)
        if not ok then
            context.log("RNG_AUDIT_SAVE_FAILED error=" .. tostring(encoded))
            return false
        end
        context.mod:SaveData(encoded)
        return true
    end

    local function mergeSnapshot()
        local snapshot = native.auditSnapshot()
        local merged, rngUsers = 0, 0
        for identity, current in pairs(snapshot) do
            if (current.rng_calls or 0) > 0 and not allowlist.contains(identity) then
                local record = data().callbacks[identity]
                if not record then
                    record = { source = current.source or "unknown" }
                    data().callbacks[identity] = record
                end
                record.source = current.source or record.source or "unknown"
                for _, field in ipairs(fields) do
                    record[field] = (record[field] or 0) + (current[field] or 0)
                end
                merged = merged + 1
                rngUsers = rngUsers + 1
            end
        end
        native.resetAudit()
        return merged, rngUsers
    end

    function self.isEnabled()
        return enabled
    end

    function self.isActive()
        return enabled and not online.isConnected()
    end

    function self.setEnabled(value)
        enabled = value == true
        if not enabled and runActive then self.checkpoint("disabled") end
        context.log("RNG_AUDIT_ENABLED value=" .. tostring(enabled))
    end

    function self.beginRun()
        runActive = self.isActive()
        native.resetAudit()
        if runActive then
            context.log(string.format(
                "RNG_AUDIT_RUN_BEGIN all_unlocked=true allowlisted=%d",
                allowlist.size))
        end
    end

    function self.checkpoint(reason)
        if not runActive then return false end
        local merged, rngUsers = mergeSnapshot()
        data().checkpoints = (data().checkpoints or 0) + 1
        save()
        context.log(string.format(
            "RNG_AUDIT_CHECKPOINT reason=%s callbacks=%d rng_users=%d total_checkpoints=%d",
            tostring(reason), merged, rngUsers, data().checkpoints))
        return true
    end

    function self.finishRun(reason)
        if not runActive then
            native.resetAudit()
            return false
        end
        self.checkpoint(reason or "game_exit")
        data().runs = (data().runs or 0) + 1
        runActive = false
        save()
        context.log("RNG_AUDIT_RUN_END runs=" .. tostring(data().runs))
        return true
    end

    function self.reset()
        root.rng_audit = { version = 1, runs = 0, checkpoints = 0, callbacks = {} }
        native.resetAudit()
        save()
        context.log("RNG_AUDIT_RESET")
    end

    function self.summary()
        local observed, rngUsers, calls, rngCalls = 0, 0, 0, 0
        for _, record in pairs(data().callbacks) do
            observed = observed + 1
            calls = calls + (record.calls or 0)
            rngCalls = rngCalls + (record.rng_calls or 0)
            if (record.rng_calls or 0) > 0 then rngUsers = rngUsers + 1 end
        end
        return data().runs or 0, observed, rngUsers, calls, rngCalls
    end

    function self.dump()
        local records = {}
        for identity, record in pairs(data().callbacks) do
            if (record.rng_calls or 0) > 0 then
                records[#records + 1] = { identity = identity, value = record }
            end
        end
        table.sort(records, function(a, b)
            if (a.value.rng_calls or 0) ~= (b.value.rng_calls or 0) then
                return (a.value.rng_calls or 0) > (b.value.rng_calls or 0)
            end
            return a.identity < b.identity
        end)
        local runs, observed, rngUsers, calls, rngCalls = self.summary()
        context.log(string.format(
            "RNG_AUDIT_REPORT runs=%d observed=%d rng_users=%d callback_calls=%d rng_calls=%d",
            runs, observed, rngUsers, calls, rngCalls))
        for _, entry in ipairs(records) do
            local value = entry.value
            context.log(string.format(
                "RNG_AUDIT_CALLBACK identity=%s source=%s calls=%d rng_callbacks=%d rng_calls=%d math_random=%d math_randomseed=%d random_vector=%d random=%d rng_constructor=%d",
                entry.identity, tostring(value.source), value.calls or 0,
                value.rng_callbacks or 0, value.rng_calls or 0,
                value.math_random or 0, value.math_randomseed or 0,
                value.random_vector or 0, value.random or 0,
                value.rng_constructor or 0))
        end
        return #records
    end

    load()
    return self
end

return RngAudit