local ActiveMenuSync = {}

function ActiveMenuSync.new(context, online, rngService)
    local self = {}
    local installed = false
    local activeOwner
    local activeMenu
    local openSequence = 0

    local function ownerIndex(owner)
        if not owner then return 0 end
        local ownerSeed = context.safe(nil, function() return owner.InitSeed end)
        for index = 0, context.game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            if player == owner then return index end
            if ownerSeed and context.safe(nil, function() return player.InitSeed end) == ownerSeed then
                return index
            end
        end
        return 0
    end

    local function menuSeed(owner, salt)
        local seed = math.abs(context.game:GetSeeds():GetStartSeed()) % context.modulus
        seed = context.mix(seed, context.safe(0, function() return owner.InitSeed end))
        seed = context.mix(seed, context.game:GetFrameCount())
        seed = context.mix(seed, openSequence)
        return math.max(context.mix(seed, salt), 1)
    end

    local function scopedCommit(original, menuName)
        return function(...)
            if not online.isConnected() then return original(...) end
            local owner = activeOwner
            local key = string.format("ff-active-menu:%s:%d:%d", menuName,
                context.safe(0, function() return owner.InitSeed end), openSequence)
            local stream = rngService.create(key, 35)
            local result = rngService.scope(stream, key, original, ...)
            return table.unpack(result, 1, result.n)
        end
    end

    local function deterministicGenerate(menu)
        if not menu or type(menu.generate) ~= "function" then return 0 end
        local original = menu.generate
        menu.generate = function(item, ...)
            if not online.isConnected() then return original(item, ...) end
            local rng = RNG()
            rng:SetSeed(menuSeed(item.player or activeOwner, "empty-book-choices"), 35)
            local previousShuffle = FiendFolio.Shuffle
            FiendFolio.Shuffle = function(_, values)
                for index = #values, 2, -1 do
                    local other = rng:RandomInt(index) + 1
                    values[index], values[other] = values[other], values[index]
                end
                return values
            end
            local errorHandler = debug and debug.traceback or tostring
            local arguments = table.pack(...)
            local result = table.pack(xpcall(function()
                return original(item, table.unpack(arguments, 1, arguments.n))
            end, errorHandler))
            FiendFolio.Shuffle = previousShuffle
            if not result[1] then error(result[2], 0) end
            return table.unpack(result, 2, result.n)
        end
        return 1
    end

    local function patchCommit(menu, index, name)
        if not menu or not menu.buttons or not menu.buttons[index]
        or type(menu.buttons[index].func) ~= "function" then return 0 end
        menu.buttons[index].func = scopedCommit(menu.buttons[index].func, name)
        return 1
    end

    local function patchDssRouting(directory, dssmod)
        local originalOpen = DeadSeaScrollsMenu.OpenMenuToPath
        local originalClose = DeadSeaScrollsMenu.CloseMenu
        local originalInput = dssmod.getInput
        if type(originalOpen) ~= "function" or type(originalClose) ~= "function"
        or type(originalInput) ~= "function" then return false end

        DeadSeaScrollsMenu.OpenMenuToPath = function(name, item, ...)
            if online.isConnected() and name == "Fiend Folio"
            and (item == "emptybookactivate" or item == "golemwishlistactivate") then
                local definition = directory[item]
                activeOwner = definition and definition.player or nil
                activeMenu = item
                openSequence = openSequence + 1
            end
            return originalOpen(name, item, ...)
        end

        DeadSeaScrollsMenu.CloseMenu = function(...)
            local result = table.pack(originalClose(...))
            if activeMenu and not DeadSeaScrollsMenu.IsOpen() then
                activeOwner = nil
                activeMenu = nil
            end
            return table.unpack(result, 1, result.n)
        end

        dssmod.getInput = function(playerNumber)
            if online.isConnected() and activeOwner and activeMenu then
                playerNumber = ownerIndex(activeOwner)
            end
            return originalInput(playerNumber)
        end
        return true
    end

    function self.install()
        if installed or not FiendFolio or not DeadSeaScrollsMenu then return false end
        local directory = FiendFolio.DSS_DIRECTORY
        local dssmod = FiendFolio.DSS_MOD
        if not directory or not dssmod then return false end

        local emptyBook = directory.emptybookactivate
        local wishlist = directory.golemwishlistactivate
        local generated = deterministicGenerate(emptyBook)
        local emptyCommit = patchCommit(emptyBook, 13, "empty-book")
        local wishlistCommit = patchCommit(wishlist, 10, "golems-wishlist")
        local routed = patchDssRouting(directory, dssmod)
        installed = routed and generated > 0 and emptyCommit > 0
        context.log(string.format(
            "FF_ACTIVE_MENU_SYNC_PATCHED routing=%s empty_generate=%d empty_commit=%d wishlist_commit=%d",
            tostring(routed), generated, emptyCommit, wishlistCommit))
        return installed
    end

    function self.reset()
        activeOwner = nil
        activeMenu = nil
        openSequence = 0
    end

    return self
end

return ActiveMenuSync

