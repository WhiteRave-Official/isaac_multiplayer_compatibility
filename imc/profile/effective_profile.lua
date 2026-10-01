local EffectiveAchievementProfile = {}

function EffectiveAchievementProfile.new(context, online, soloAudit)
    local self = {}
    local installed = false
    local active = false
    local originals = setmetatable({}, { __mode = "k" })
    local achievementByRepentogonID = {}
    local originalAvailability = {}

    local function soloAllUnlocked()
        return soloAudit and soloAudit.isActive() and not online.isConnected()
    end

    local function effectiveAchievements()
        if not FiendFolio or type(FiendFolio.savedata) ~= "table" then return nil end
        local achievements = FiendFolio.savedata.achievements
        if type(achievements) ~= "table" then return nil end
        return achievements
    end

    local function effectiveUnlocked(achievement)
        if achievement.Unobtainable then return false end
        if achievement.AlwaysUnlocked then return true end

        local achievements = effectiveAchievements()
        if not achievements then return nil end
        return achievements[achievement.ID] == true
    end

    local function wrapAchievement(achievement)
        if type(achievement) ~= "table"
        or type(achievement.ID) ~= "string"
        or type(achievement.IsUnlocked) ~= "function"
        or originals[achievement] then
            return false
        end

        local original = achievement.IsUnlocked
        originals[achievement] = original
        achievement.IsUnlocked = function(current, ignoreModifiers)
            if soloAllUnlocked() then return not current.Unobtainable end
            if not active or not online.isConnected() then
                return original(current, ignoreModifiers)
            end

            if not ignoreModifiers then
                local canLock = context.safe(true, function()
                    return FiendFolio.AreAchievementsEnabled()
                end)
                if not canLock then return true end
            end

            local unlocked = effectiveUnlocked(current)
            if unlocked == nil then
                return original(current, ignoreModifiers)
            end
            return unlocked
        end
        return true
    end

    local function achievementID(conf, xml)
        local id = conf and conf.AchievementID or -1
        if id <= 0 and xml and xml.achievement then
            id = tonumber(xml.achievement) or context.safe(-1, function()
                return Isaac.GetAchievementIdByName(xml.achievement)
            end)
        end
        return id or -1
    end

    local function effectiveLocked(conf, xml)
        local id = achievementID(conf, xml)
        local achievement = achievementByRepentogonID[id]
        if not achievement then return nil end

        local unlocked = effectiveUnlocked(achievement)
        if unlocked == nil then return nil end
        return not unlocked
    end

    local function wrapAvailability()
        if originalAvailability.collectibleLocked then return end

        originalAvailability.collectibleLocked = FiendFolio.IsCollectibleLocked
        originalAvailability.collectibleUnlocked = FiendFolio.IsCollectibleUnlocked
        originalAvailability.itemUnlocked = FiendFolio.IsItemUnlocked
        originalAvailability.trinketLocked = FiendFolio.IsTrinketLocked
        originalAvailability.trinketUnlocked = FiendFolio.IsTrinketUnlocked
        originalAvailability.cardLocked = FiendFolio.IsCardLocked
        originalAvailability.cardUnlocked = FiendFolio.IsCardUnlocked

        FiendFolio.IsCollectibleLocked = function(id)
            if soloAllUnlocked() then return false end
            if active and online.isConnected() then
                local locked = effectiveLocked(
                    Isaac.GetItemConfig():GetCollectible(id),
                    XMLData.GetEntryById(XMLNode.ITEM, id))
                if locked ~= nil then return locked end
            end
            return originalAvailability.collectibleLocked(id)
        end
        FiendFolio.IsCollectibleUnlocked = function(id)
            return not FiendFolio.IsCollectibleLocked(id)
        end
        FiendFolio.IsItemUnlocked = FiendFolio.IsCollectibleUnlocked

        FiendFolio.IsTrinketLocked = function(id)
            if soloAllUnlocked() then return false end
            if active and online.isConnected() then
                local locked = effectiveLocked(
                    Isaac.GetItemConfig():GetTrinket(id),
                    XMLData.GetEntryById(XMLNode.TRINKET, id))
                if locked ~= nil then return locked end
            end
            return originalAvailability.trinketLocked(id)
        end
        FiendFolio.IsTrinketUnlocked = function(id)
            return not FiendFolio.IsTrinketLocked(id)
        end

        FiendFolio.IsCardLocked = function(id)
            if soloAllUnlocked() then return false end
            if active and online.isConnected() then
                local locked = effectiveLocked(
                    Isaac.GetItemConfig():GetCard(id),
                    XMLData.GetEntryById(XMLNode.CARD, id))
                if locked ~= nil then return locked end
            end
            return originalAvailability.cardLocked(id)
        end
        FiendFolio.IsCardUnlocked = function(id)
            return not FiendFolio.IsCardLocked(id)
        end
    end

    local function profileSummary()
        local persistentData = Isaac.GetPersistentGameData()
        local vanillaMaximum = Achievement and Achievement.DEAD_GOD or 0
        local vanillaUnlocked = 0
        for id = 1, vanillaMaximum do
            if context.safe(false, function() return persistentData:Unlocked(id) end) then
                vanillaUnlocked = vanillaUnlocked + 1
            end
        end

        local effective = effectiveAchievements() or {}
        local ffUnlocked = 0
        local hash = 5381
        local mirrorUnlocked = 0
        local mirrorHash = 5381
        for _, achievement in ipairs(FiendFolio.ACHIEVEMENT_ORDERED or {}) do
            if achievement.AlwaysUnlocked or effective[achievement.ID] == true then
                ffUnlocked = ffUnlocked + 1
                hash = context.mix(hash, achievement.ID)
            end

            local id = context.safe(-1, function()
                return Isaac.GetAchievementIdByName("FF_" .. achievement.ID)
            end)
            if id > vanillaMaximum
            and context.safe(false, function() return persistentData:Unlocked(id) end) then
                mirrorUnlocked = mirrorUnlocked + 1
                mirrorHash = context.mix(mirrorHash, achievement.ID)
            end
        end

        return vanillaUnlocked, vanillaMaximum, ffUnlocked, hash, mirrorUnlocked, mirrorHash
    end

    function self.install()
        if installed then return true end
        if not FiendFolio or type(FiendFolio.ACHIEVEMENT) ~= "table" then
            return false
        end

        local patched = 0
        for _, achievement in pairs(FiendFolio.ACHIEVEMENT) do
            if wrapAchievement(achievement) then
                patched = patched + 1
                local id = context.safe(-1, function()
                    return Isaac.GetAchievementIdByName("FF_" .. achievement.ID)
                end)
                if id and id > 0 then
                    achievementByRepentogonID[id] = achievement
                end
            end
        end
        wrapAvailability()

        installed = patched > 0
        if installed then
            context.log(string.format(
                "FF_EFFECTIVE_ACHIEVEMENT_PROFILE_PATCHED achievements=%d availability=true",
                patched))
        end
        return installed
    end

    function self.activate(reason)
        if not self.install() or not online.isConnected() then return false end
        if active then return true end
        if not effectiveAchievements() then return false end

        active = true
        local vanillaUnlocked, vanillaTotal, ffUnlocked, hash, mirrorUnlocked, mirrorHash = profileSummary()
        context.log(string.format(
            "FF_EFFECTIVE_ACHIEVEMENT_PROFILE_ACTIVE reason=%s source=fiendfolio_savedata vanilla=%d/%d ff=%d hash=%d mirror=%d mirrorHash=%d",
            tostring(reason), vanillaUnlocked, vanillaTotal, ffUnlocked, hash, mirrorUnlocked, mirrorHash))
        return true
    end

    function self.deactivate()
        active = false
    end

    function self.reset()
        active = false
    end

    return self
end

return EffectiveAchievementProfile
