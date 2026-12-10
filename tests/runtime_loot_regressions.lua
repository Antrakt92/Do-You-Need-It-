local Harness = dofile("tests/runtime_harness.lua")

local function equal(actual, expected, message)
    if actual ~= expected then
        error(message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function fresh(auto)
    local h = Harness.new({ db = { settings = { autoWhisper = auto, autoDelay = 5 } } })
    h:loadAddon()
    h.timers = {}
    h:resetSideEffects()
    return h
end

local tests = {}

function tests.lateStructuredLootCorrelatesToUnnamedEncounter()
    local h = fresh(false)
    local item = h:addItem(44203, { cacheLoaded = false })
    h:fire("ENCOUNTER_START", 201, nil)
    h:fireLoot("Otherplayer", item)
    h:fire("ENCOUNTER_END", 201, nil)
    h:fireLoot("Otherplayer", item)
    h.now = h.now + 1
    h:fire("ENCOUNTER_START", 202, "Known Boss")
    h:fire("ENCOUNTER_LOOT_RECEIVED", 201, 44203, item, 1, "Otherplayer", "PALADIN")
    h.items[44203].cacheLoaded = true
    h:runTimers(6, 100)
    h:fire("ENCOUNTER_END", 202, "Known Boss")
    h:runTimers(10, 100)
    local db = h.env.DoYouNeedItDB
    equal(#db.sessionAllRows, 1, "sources for the same unnamed encounter retain one drop")
    equal(#db.history, 1, "sources for the same unnamed encounter retain one history group")
    equal(db.history[1].encounterName, nil, "missing display name is still unknown")
end

function tests.pendingUnnamedAndAmbientLootKeepTheirCapturedOwners()
    for _, owner in ipairs({ "ambient", "unnamed" }) do
        local h = fresh(false)
        local old = h:addItem(44201, { cacheLoaded = false })
        if owner == "ambient" then
            h:fireLoot("Otherplayer", old)
        else
            h:fire("ENCOUNTER_START", 201, nil)
            h:fire("ENCOUNTER_LOOT_RECEIVED", 201, 44201, old, 1, "Otherplayer", "PALADIN")
            h:fire("ENCOUNTER_END", 201, nil)
        end
        h.now = h.now + 1
        h:fire("ENCOUNTER_START", 202, "Known Boss")
        h.items[44201].cacheLoaded = true
        h:runTimers(4, 100)
        h:fireLoot("Otherplayer", h:addItem(44202))
        h:fire("ENCOUNTER_END", 202, "Known Boss")
        h:runTimers(10, 100)
        local history = h.env.DoYouNeedItDB.history
        equal(#history, 2, owner .. " loot stays separate from a later boss")
        local groupsByItem = {}
        for _, group in ipairs(history) do
            for _, row in ipairs(group.allRows) do groupsByItem[row.itemID] = group end
        end
        equal(groupsByItem[44201].encounterName, nil, owner .. " loot remains unnamed")
        equal(groupsByItem[44202].encounterName, "Known Boss", "boss loot retains the explicit owner")
    end
end

function tests.identicalLootInConsecutiveEncountersIsNotDeduplicated()
    for _, cacheLoaded in ipairs({ true, false }) do
        local h = fresh(false)
        local generic = "|cffa335ee|Hitem:29401:::::::::::::|h[Repeated Loot]|h|r"
        local full = "|cffa335ee|Hitem:29401::::::::::::1:9999:|h[Repeated Loot]|h|r"
        h:addItem(29401, { cacheLoaded = cacheLoaded })
        -- Distinct attempts can begin inside the duplicate window, even with
        -- the same encounter name and second-resolution server clock.
        h:fire("ENCOUNTER_START", 401, "Repeated Boss")
        h:fire("ENCOUNTER_LOOT_RECEIVED", 401, 29401, generic, 1, "Otherplayer", "PALADIN")
        h:fire("ENCOUNTER_END", 401, "Repeated Boss")
        h:fire("ENCOUNTER_START", 401, "Repeated Boss")
        h:fire("ENCOUNTER_LOOT_RECEIVED", 401, 29401, generic, 1, "Otherplayer", "PALADIN")
        h:fireLoot("Otherplayer", full)
        h:runTimers(0, 100)
        h:fire("ENCOUNTER_END", 401, "Repeated Boss")
        h:runTimers(10, 100)
        local rows = h.env.DoYouNeedItDB.sessionAllRows
        equal(#rows, 2, "distinct encounters retain both drops")
        equal(rows[1].itemLink, generic, "the first encounter keeps its own link")
        equal(rows[2].itemLink, full, "the second encounter upgrades from its chat event")
        local history = h.env.DoYouNeedItDB.history
        equal(#history, 2, "two same-name encounters retain separate history groups")
        for _, group in ipairs(history) do
            equal(#group.allRows, 1, "each attempt owns exactly one drop")
        end
    end
end

function tests.lateStructuredLootKeepsItsPriorBoss()
    local h = fresh(false)
    local item = h:addItem(29402)
    h:fire("ENCOUNTER_START", 401, "Prior Boss")
    h:fire("ENCOUNTER_END", 401, "Prior Boss")
    h.now = h.now + 1
    h:fire("ENCOUNTER_START", 402, "Active Boss")
    h:fire("ENCOUNTER_LOOT_RECEIVED", 401, 29402, item, 1, "Otherplayer", "PALADIN")
    h:fireLoot("Otherplayer", item)
    local rows = h.env.DoYouNeedItDB.sessionAllRows
    equal(#rows, 2, "older structured event does not deduplicate new boss chat loot")
    equal(rows[1].encounterName, "Prior Boss", "late structured loot uses its matching prior encounter")
    equal(rows[2].encounterName, "Active Boss", "unstructured chat remains owned by the active encounter")
    h:fire("ENCOUNTER_END", 402, "Active Boss")
    h:runTimers(10, 100)
    equal(#h.env.DoYouNeedItDB.history, 2, "late structured and active loot finalize separately")
end

function tests.olderStructuredLootUsesBoundedOwnershipOrStaysUnattributed()
    for _, boundary in ipairs({ "within_grace", "expired", "instance_change", "no_active" }) do
        local h = fresh(false)
        local item = h:addItem(29403)
        h:fire("ENCOUNTER_START", 401, "First Boss")
        h:fire("ENCOUNTER_END", 401, "First Boss")
        h.now = h.now + 1
        h:fire("ENCOUNTER_START", 402, "Second Boss")
        h:fire("ENCOUNTER_END", 402, "Second Boss")
        if boundary == "expired" or boundary == "no_active" then h.now = h.now + 121 end
        if boundary == "instance_change" then
            h.instanceName = "The Azure Vault"
            h:fire("PLAYER_ENTERING_WORLD")
        end
        if boundary ~= "no_active" then h:fire("ENCOUNTER_START", 403, "Third Boss") end
        h:fire("ENCOUNTER_LOOT_RECEIVED", 401, 29403, item, 1, "Otherplayer", "PALADIN")
        if boundary ~= "no_active" then
            h:fire("ENCOUNTER_LOOT_RECEIVED", 0, 29403, item, 1, "Otherplayer", "PALADIN")
            h:fire("ENCOUNTER_END", 403, "Third Boss")
            h:runTimers(10, 100)
        end
        local rows = h.env.DoYouNeedItDB.sessionAllRows
        local expectedOwner = boundary == "within_grace" and "First Boss" or nil
        equal(#rows, boundary == "no_active" and 1 or 2, boundary .. " counts each distinct row")
        equal(rows[1].encounterName, expectedOwner, boundary .. " preserves supported certainty only")
        if boundary ~= "no_active" then
            equal(rows[2].encounterName, "Third Boss", boundary .. " treats unspecified ID as ordinary intake")
            local history = h.env.DoYouNeedItDB.history
            equal(#history, 2, boundary .. " finalizes separate groups")
            local matchingGroups = 0
            for _, group in ipairs(history) do
                if group.encounterName == expectedOwner then matchingGroups = matchingGroups + 1 end
            end
            equal(matchingGroups, 1, boundary .. " global finalization never invents a named owner")
        end
    end
end

function tests.pendingOldBossLootDoesNotEnterNextBossGroup()
    local h = fresh(false)
    h:fire("ENCOUNTER_START", 401, "First Boss")
    local old = h:addItem(29301, { name = "Delayed First Boss Drop", cacheLoaded = false })
    h:fireLoot("Otherplayer", old)
    h:fire("ENCOUNTER_END", 401, "First Boss")
    h:fire("ENCOUNTER_START", 402, "Second Boss")
    h:fireLoot("Secondplayer", h:addItem(29302, { name = "Second Boss Drop" }))
    h:runTimers(0, 30)
    h:fire("ENCOUNTER_END", 402, "Second Boss")
    h:runTimers(10, 100)
    local owners = {}
    for _, group in ipairs(h.env.DoYouNeedItDB.history) do
        for _, row in ipairs(group.allRows) do owners[row.itemID] = group.encounterName end
    end
    equal(owners[29301], "First Boss", "delayed metadata preserves its original history owner")
    equal(owners[29302], "Second Boss", "new encounter keeps its own loot")
    equal(h.env.DoYouNeedItDB.history[1].encounterName, "Second Boss", "late metadata cannot reorder the latest encounter")
end

function tests.oldItemLoadAfterNextBossHistoryKeepsBothGroups()
    local h = fresh(false)
    local held
    local function finalize()
        h:runTimers(0, 100)
        for index, timer in ipairs(h.timers) do
            if timer.delay == 10 then table.remove(h.timers, index).callback(); return end
        end
        error("missing encounter finalization timer")
    end
    local originalFactory = h.env.Item.CreateFromItemID
    h.env.Item.CreateFromItemID = function(owner, itemID)
        if itemID == 29312 then
            return { ContinueOnItemLoad = function(_, callback) held = callback end }
        end
        return originalFactory(owner, itemID)
    end
    h:fire("ENCOUNTER_START", 411, "First Boss")
    h:fireLoot("Otherplayer", h:addItem(29311, { name = "Cached First Drop" }))
    local late = h:addItem(29312, { name = "Late First Drop", cacheLoaded = false })
    h:fireLoot("Otherplayer", late)
    h:fire("ENCOUNTER_END", 411, "First Boss")
    finalize()
    equal(#h.env.DoYouNeedItDB.history, 1, "first boss history is already stored")
    h.now = h.now + 20
    h:fire("ENCOUNTER_START", 412, "Second Boss")
    h:fireLoot("Secondplayer", h:addItem(29313, { name = "Cached Second Drop" }))
    h:fire("ENCOUNTER_END", 412, "Second Boss")
    finalize()
    equal(h.env.DoYouNeedItDB.history[1].encounterName, "Second Boss", "second history stored before old load")
    h.items[29312].cacheLoaded = true
    held()
    finalize()
    local history = h.env.DoYouNeedItDB.history
    equal(#history, 2, "late old item does not create a duplicate boss group")
    equal(history[1].encounterName, "Second Boss", "new boss stays first after old item load")
    equal(history[2].encounterName, "First Boss", "old item merges into its original boss")
    equal(#history[2].allRows, 2, "old group retains cached and late drops")
end

function tests.autoOffCancelsDeferredSend()
    local h = fresh(true)
    local item = h:addItem(29001, { name = "Deferred Auto Sword" })
    h:fireLoot("Otherplayer", item)
    for index, timer in ipairs(h.timers) do
        if timer.delay == 5 then table.remove(h.timers, index).callback(); break end
    end
    equal(h:visibleRows()[1].row.whisperInFlight, true, "send has reached its deferred boundary")
    h:slash("auto off")
    h:slash("auto on")
    h:runTimers(0, 10)
    equal(#h.sentMessages, 0, "turning auto off invalidates an in-flight send even if enabled again")
    equal(h:visibleRows()[1].row.statusKey, "candidate", "cancelled send restores Ask status")
end

function tests.clearCancelsHistoryDeferredManualSend()
    local h = fresh(false)
    local item = h:addItem(29002, { name = "History Deferred Sword" })
    h:fireLoot("Otherplayer", item)
    h:fire("ENCOUNTER_END", 123, "History Boss")
    h:runTimers(10, 100)
    equal(#h.env.DoYouNeedItDB.history, 1, "row remains in retained history")
    h:visibleRows()[1].whisper:FireScript("OnClick")
    h:slash("clear")
    h:runTimers(0, 10)
    equal(#h.sentMessages, 0, "clear cancels deferred sends for retained history rows")
end

function tests.pendingBonusVariantPreservesSourceAndLink()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29003:::::::::::::|h[Drop]|h|r"
    local full = "|cffa335ee|Hitem:29003::::::::::::1:9999:|h[Drop]|h|r"
    h:addItem(29003, { cacheLoaded = false })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29003, generic, 1, "Otherplayer", "PALADIN")
    h:fireBonusLoot("Otherplayer", full)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "pending variants produce one drop")
    local row = h.env.DoYouNeedItDB.sessionAllRows[1]
    equal(row.lootSource, "bonus_roll", "pending variant preserves bonus source")
    equal(row.askable, false, "bonus variant cannot become askable")
    equal(row.itemLink, full, "pending variant preserves full chat link")
end

function tests.pendingOrdinaryVariantPreservesLink()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29004:::::::::::::|h[Drop]|h|r"
    local full = "|cffa335ee|Hitem:29004::::::::::::1:9999:|h[Drop]|h|r"
    h:addItem(29004, { cacheLoaded = false })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29004, generic, 1, "Otherplayer", "PALADIN")
    h:fireLoot("Otherplayer", full)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "ordinary pending variants produce one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "ordinary pending variant keeps full link")
end

function tests.pendingChatVariantSurvivesLaterGenericEncounterLink()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29012:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29012::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29012, { cacheLoaded = false })
    h:fireLoot("Otherplayer", full)
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29012, generic, 1, "Otherplayer", "PALADIN")
    h:runTimers(0, 30)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "reversed loot event order still produces one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "later generic encounter data cannot downgrade a pending chat variant")
end

function tests.pendingVariantOnlyUpdatesItsOwnLooter()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29008:::::::::::::|h[Shared Drop]|h|r"
    local full = "|cffa335ee|Hitem:29008::::::::::::1:9999:|h[Shared Drop]|h|r"
    h:addItem(29008, { cacheLoaded = false })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29008, generic, 1, "Otherplayer", "PALADIN")
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29008, generic, 1, "Secondplayer", "MAGE")
    h:fireLoot("Otherplayer", full)
    h:runTimers(0, 10)
    local rows = h.env.DoYouNeedItDB.sessionAllRows
    equal(#rows, 2, "both looters retain a pending drop")
    local links = {}
    for _, row in ipairs(rows) do links[row.looter] = row.itemLink end
    equal(links["Otherplayer-Ravencrest"], full, "source looter receives their full item variant")
    equal(links["Secondplayer-Ravencrest"], generic, "another looter keeps their own pending item variant")
end

function tests.pendingVariantMergesWithExistingDestination()
    local h = fresh(false)
    h:setUnit("party3", { name = "Thirdplayer", realm = "Ravencrest", guid = "ThirdGUID", classToken = "MAGE" })
    local generic = "|cffa335ee|Hitem:29012:::::::::::::|h[Shared Drop]|h|r"
    local full = "|cffa335ee|Hitem:29012::::::::::::1:9999:|h[Shared Drop]|h|r"
    h:addItem(29012, { cacheLoaded = false })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29012, generic, 1, "Otherplayer", "PALADIN")
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29012, generic, 1, "Secondplayer", "MAGE")
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29012, full, 1, "Thirdplayer", "MAGE")
    h:fireLoot("Otherplayer", full)
    h:runTimers(0, 10)
    local rows = h.env.DoYouNeedItDB.sessionAllRows
    equal(#rows, 3, "existing source and destination waiters each survive once")
    local links = {}
    for _, row in ipairs(rows) do links[row.looter] = row.itemLink end
    equal(links["Otherplayer-Ravencrest"], full, "moving looter receives their detailed variant")
    equal(links["Secondplayer-Ravencrest"], generic, "remaining source looter retains generic link")
    equal(links["Thirdplayer-Ravencrest"], full, "existing destination looter retains detailed link")
end

function tests.newBonusLootDoesNotRewriteOldHistory()
    local h = fresh(false)
    local item = h:addItem(29005, { name = "Repeated Sword" })
    h:fire("ENCOUNTER_START", 123, "Old Boss")
    h:fireLoot("Otherplayer", item)
    h:fire("ENCOUNTER_END", 123, "Old Boss")
    h:runTimers(10, 100)
    h.now = h.now + 3600
    h:fire("ENCOUNTER_START", 124, "New Boss")
    h:fireBonusLoot("Otherplayer", item)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 2, "new bonus drop creates its own row")
    equal(#h.env.DoYouNeedItDB.history[1].rows, 1, "old history retains its askable drop")
    equal(h.env.DoYouNeedItDB.history[1].allRows[1].lootSource, nil, "old history source is unchanged")
end

function tests.newEncounterSeparatesRecentSameItemBonusLoot()
    local h = fresh(false)
    local item = h:addItem(29006, { name = "Consecutive Boss Sword" })
    h:fire("ENCOUNTER_START", 123, "First Boss")
    h:fireLoot("Otherplayer", item)
    h:fire("ENCOUNTER_END", 123, "First Boss")
    h:runTimers(10, 100)
    h.now = h.now + 20
    h:fire("ENCOUNTER_START", 124, "Second Boss")
    h:fireBonusLoot("Otherplayer", item)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 2, "a new encounter separates otherwise recent identical loot")
    equal(#h.env.DoYouNeedItDB.history[1].rows, 1, "recent prior encounter history is unchanged")
end

function tests.oldSameEncounterLootIsNotReclassified()
    local h = fresh(false)
    local item = h:addItem(29007, { name = "Repeated Later Sword" })
    h:fireLoot("Otherplayer", item)
    h.now = h.now + 121
    h:fireBonusLoot("Otherplayer", item)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 2, "expired source-correlation window preserves separate drops")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].lootSource, nil, "old same-context loot is unchanged")
end

function tests.distinctLaterBonusDropIsNotMerged()
    local h = fresh(false)
    local item = h:addItem(29009, { name = "Repeated Bonus Sword" })
    h:fireBonusLoot("Otherplayer", item)
    h.now = h.now + 20
    h:fireBonusLoot("Otherplayer", item)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 2, "a later confirmed bonus drop creates a separate row")
end

local function variantHarness(loaded)
    local h = fresh(true)
    local generic = "|cffa335ee|Hitem:29010:::::::::::::|h[Generic Neck]|h|r"
    local full = "|cffa335ee|Hitem:29010::::::::::::1:9999:|h[Full Neck]|h|r"
    h:addItem(29010, { equipLoc = "INVTYPE_NECK", classID = 4, subclassID = 0, bindType = 1, itemLevel = 500 })
    local equipped = h:addItem(29011, { equipLoc = "INVTYPE_NECK", classID = 4, subclassID = 0, itemLevel = 500 })
    h:setInventoryLink("party1", "NeckSlot", equipped)
    local getInfo = h.env.C_Item.GetItemInfo
    h.variantLoaded = loaded
    h.env.C_Item.GetItemInfo = function(link)
        if link == full and not h.variantLoaded then return nil end
        local values = { getInfo(link) }
        if link == full then values[4] = 600 end
        return unpack(values, 1, 17)
    end
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29010, generic, 1, "Otherplayer", "PALADIN")
    equal(h:visibleRows()[1].row.askable, true, "generic variant initially meets equipped comparison")
    return h, full
end

function tests.detailedVariantRevalidatesItemLevelAndAutoSend()
    local h, full = variantHarness(true)
    for index, timer in ipairs(h.timers) do
        if timer.delay == 5 then table.remove(h.timers, index).callback(); break end
    end
    h:fireLoot("Otherplayer", full)
    local row = h:visibleRows()[1].row
    equal(row.itemLevel, 600, "detailed variant replaces generic item level")
    equal(row.askable, false, "higher detailed variant loses Ask")
    equal(row.tradeStatusKey, "trade_unknown", "higher detailed variant loses likely transfer claim")
    h:runTimers(5, 100)
    equal(#h.sentMessages, 0, "detailed variant cancels an already deferred automatic send")
end

function tests.unloadedDetailedVariantCannotUseOldComparison()
    local h, full = variantHarness(false)
    h:fireLoot("Otherplayer", full)
    equal(h:visibleRows()[1].row.askable, false, "unloaded detailed variant immediately loses stale Ask")
    equal(h:visibleRows()[1].row.itemLevel, nil, "unloaded detailed variant cannot retain generic level")
    h.variantLoaded = true
    h:runTimers(5, 100)
    equal(h:visibleRows()[1].row.itemLevel, 600, "detailed variant recovers when metadata loads")
    equal(h:visibleRows()[1].row.askable, false, "loaded higher variant remains review only")
    equal(#h.sentMessages, 0, "pending auto sends never use old variant evidence")
end

function tests.clearInvalidatesDetailedMetadataRecovery()
    local h, full = variantHarness(false)
    h:fireLoot("Otherplayer", full)
    local row = h:visibleRows()[1].row
    h:slash("clear")
    h.variantLoaded = true
    h:runTimers(5, 100)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 0, "late variant metadata cannot restore cleared loot")
    equal(row.itemLevel, nil, "cleared row rejects stale metadata callbacks")
    equal(#h.sentMessages, 0, "cleared metadata recovery cannot start a whisper")
end

function tests.autoWhisperQueuePacesSends()
    local h = Harness.new({ db = { settings = { autoWhisper = true, autoDelay = 3 } } })
    h:loadAddon()
    h.timers = {}
    h:resetSideEffects()
    for id = 29121, 29123 do
        h:fireLoot("Otherplayer", h:addItem(id, { name = "Paced Sword " .. tostring(id) }))
    end
    equal(#h:visibleRows(), 3, "three automatic rows queue in the same tick")
    h:runTimers(3, 10)
    h:runTimers(0, 10)
    equal(#h.sentMessages, 1, "first automatic whisper sends on schedule")
    h:runTimers(3, 5)
    equal(#h.sentMessages, 1, "no same-tick automatic spam while the pacing gap holds")
    h.now = h.now + 2
    h:runTimers(3, 5)
    h:runTimers(0, 10)
    equal(#h.sentMessages, 2, "second automatic whisper sends after the pacing gap")
    h.now = h.now + 2
    h:runTimers(3, 5)
    h:runTimers(0, 10)
    equal(#h.sentMessages, 3, "third automatic whisper sends after its own gap")
    for _, frame in ipairs(h:visibleRows()) do
        equal(frame.row.statusKey, "auto_sent", "paced automatic rows all report sent")
    end
end

function tests.rapidRepeatsSuspectThrottling()
    local h = fresh(false)
    for id = 29111, 29113 do
        h:fireLoot("Otherplayer", h:addItem(id, { name = "Throttle Sword " .. tostring(id) }))
    end
    local frames = h:visibleRows()
    equal(#frames, 3, "three manual asks start in the same tick")
    for _, frame in ipairs(frames) do
        frame.whisper:FireScript("OnClick")
    end
    h:runTimers(0, 10)
    equal(#h.sentMessages, 3, "every repeat still reaches the chat API")
    local sent, failed, failedFrame = 0, 0, nil
    for _, frame in ipairs(h:visibleRows()) do
        if frame.row.statusKey == "sent" then
            sent = sent + 1
        elseif frame.row.statusKey == "whisper_failed" then
            failed = failed + 1
            failedFrame = frame
        end
    end
    equal(sent, 2, "paced repeats are accepted by the client")
    equal(failed, 1, "a third same-tick repeat is suspected throttling")
    equal(failedFrame.row.whisperRetryable, true, "suspected throttling stays retryable")
    equal(failedFrame.row.manualWhispered, nil, "suspected throttling never marks the row sent")
    equal(failedFrame.whisper:IsEnabled(), true, "suspected throttling leaves Ask enabled")
end

function tests.reloadKeepsSingleDetailedRowForVariantTwins()
    local generic = "|cffa335ee|Hitem:29203:::::::::::::|h[Reload Drop]|h|r"
    local detailed = "|cffa335ee|Hitem:29203::::::::::::1:9999:|h[Reload Drop]|h|r"
    local h = Harness.new()
    h.units.player.realm = nil
    h:loadAddon()
    h:addItem(29203, { name = "Reload Drop" })
    h:fireLoot("Otherplayer", generic)
    local liveRow = h:visibleRows()[1].row
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29203, detailed, 1, "Otherplayer", "PALADIN")
    h:runTimers(0, 10)
    equal(liveRow.itemLink, detailed, "live side upgrades to the detailed variant")
    -- Plant what a pre-reload save held: the generic twin of the same drop.
    local twin = { id = liveRow.id, looter = liveRow.looter, itemLink = generic, itemID = 29203, timestamp = liveRow.timestamp }
    h.env.DoYouNeedItDB.characters["Player-Ravencrest"] = {
        sessionRows = { twin },
        sessionAllRows = { twin },
        history = {},
    }
    h.units.player.realm = "Ravencrest"
    h:fire("PLAYER_ENTERING_WORLD")
    local merged = h.env.DoYouNeedItDB.characters["Player-Ravencrest"].sessionAllRows
    equal(#merged, 1, "reload merge keeps one row for saved generic and live detailed twins")
    equal(merged[1].itemLink, detailed, "reload merge keeps the detailed item variant")
end

function tests.lateChestLootWithinGraceStaysInOneGroup()
    local h = fresh(false)
    h:fireLoot("Otherplayer", h:addItem(29101, { name = "Dungeon Drop" }))
    h:fire("CHALLENGE_MODE_COMPLETED")
    h:runTimers(3, 100)
    equal(#h.env.DoYouNeedItDB.history, 0, "challenge run waits past the old finalize delay for chest loot")
    h.now = h.now + 5
    h:fireLoot("Otherplayer", h:addItem(29102, { name = "Chest Drop" }))
    h:runTimers(10, 100)
    equal(#h.env.DoYouNeedItDB.history, 1, "challenge run closes as one group")
    equal(#(h.env.DoYouNeedItDB.history[1].allRows or {}), 2, "late chest loot joins its challenge run instead of splitting")
end

function tests.challengeFinalizeDrainsCompletablePending()
    local h = fresh(false)
    h:addItem(29104, { name = "Pending Chest Drop", cacheLoaded = false })
    local generic = "|cffa335ee|Hitem:29104:::::::::::::|h[Pending Drop]|h|r"
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29104, generic, 1, "Otherplayer", "PALADIN")
    equal(#(h.env.DoYouNeedItDB.sessionAllRows or {}), 0, "unresolved chest loot waits in its pending bucket")
    h:fire("CHALLENGE_MODE_COMPLETED")
    h.items[29104].cacheLoaded = true
    local finalizeCount = 0
    for index = #h.timers, 1, -1 do
        if h.timers[index].delay == 10 then
            finalizeCount = finalizeCount + 1
            table.remove(h.timers, index).callback()
        end
    end
    equal(finalizeCount, 1, "exactly one challenge finalize is armed")
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "challenge finalize drains a bucket whose item data just resolved")
end

function tests.challengeFinalizeCapsRearmsWithoutLoot()
    local h = fresh(false)
    h:slash("debug on")
    h:fire("CHALLENGE_MODE_COMPLETED")
    local runs = h:runTimers(10, 100)
    equal(runs <= 4, true, "challenge finalize caps re-arms at three (initial plus three)")
    equal(#h.timers, 0, "capped finalize stops scheduling")
    equal(#(h.env.DoYouNeedItDB.history or {}), 0, "empty run creates no history group")
    local foundEmpty = false
    for _, entry in ipairs(h.env.DoYouNeedItDB.diagnostics or {}) do
        if entry.stage == "challenge_history_empty" then
            foundEmpty = true
            break
        end
    end
    equal(foundEmpty, true, "empty finalize records challenge_history_empty")
end

function tests.challengeFinalizeEmptyWhenGraceExpired()
    local h = fresh(false)
    h:slash("debug on")
    h:fire("CHALLENGE_MODE_COMPLETED")
    h.now = h.now + 200
    h:runTimers(10, 10)
    equal(#(h.env.DoYouNeedItDB.history or {}), 0, "expired run creates no history")
    local foundEmpty = false
    for _, entry in ipairs(h.env.DoYouNeedItDB.diagnostics or {}) do
        if entry.stage == "challenge_history_empty" then
            foundEmpty = true
            break
        end
    end
    equal(foundEmpty, true, "expired finalize records challenge_history_empty")
end

function tests.instanceChangeCancelsChallengeFinalize()
    local h = fresh(false)
    h:fireLoot("Otherplayer", h:addItem(29105, { name = "M+ Drop" }))
    h:fire("CHALLENGE_MODE_COMPLETED")
    h.instanceName = "Next Dungeon"
    h:fire("PLAYER_ENTERING_WORLD")
    h:runTimers(10, 100)
    equal(#(h.env.DoYouNeedItDB.history or {}), 1, "instance change finalizes current loot once and cancels pending challenge finalize")
end

function tests.legacyRowsWithoutIdsMergeToDetailed()
    local generic = "|cffa335ee|Hitem:29204:::::::::::::|h[Legacy Drop]|h|r"
    local h = Harness.new()
    h.units.player.realm = nil
    h:loadAddon()
    h:addItem(29204, { name = "Legacy Drop" })
    h.env.DoYouNeedItDB.characters["Player-Ravencrest"] = {
        sessionRows = {
            { looter = "Otherplayer-Ravencrest", itemLink = generic, itemID = 29204 },
        },
        sessionAllRows = {
            { looter = "Otherplayer-Ravencrest", itemLink = generic, itemID = 29204 },
        },
        history = {},
    }
    h.units.player.realm = "Ravencrest"
    h:fire("PLAYER_ENTERING_WORLD")
    local merged = h.env.DoYouNeedItDB.characters["Player-Ravencrest"].sessionAllRows
    equal(#merged, 1, "legacy row without ids survives reload")
    equal(type(merged[1].id), "string", "legacy row defaults to a string id for stable merge keys")
    equal(type(merged[1].timestamp), "number", "legacy row defaults to a numeric timestamp for stable merge keys")
end

function tests.trackedEncounterDetailUpgradesChatGeneric()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29020:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29020::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29020, { name = "Detailed Drop" })
    h:fireLoot("Otherplayer", generic)
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29020, full, 1, "Otherplayer", "PALADIN")
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "detail upgrade keeps one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "encounter detail upgrades tracked chat generic")
end

function tests.trackedGenericEncounterCannotDowngradeChatDetail()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29021:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29021::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29021, { name = "Detailed Drop" })
    h:fireLoot("Otherplayer", full)
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29021, generic, 1, "Otherplayer", "PALADIN")
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "downgrade attempt keeps one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "generic encounter data cannot downgrade tracked chat detail")
end

function tests.trackedChatDetailSurvivesLaterChatGeneric()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29061:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29061::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29061, { name = "Detailed Drop" })
    h:fireLoot("Otherplayer", full)
    h:fireLoot("Otherplayer", generic)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "chat downgrade keeps one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "later chat generic cannot downgrade tracked chat detail")
end

function tests.trackedChatGenericUpgradesToLaterChatDetail()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29062:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29062::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29062, { name = "Detailed Drop" })
    h:fireLoot("Otherplayer", generic)
    h:fireLoot("Otherplayer", full)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "chat upgrade keeps one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "later chat detail upgrades tracked chat generic")
end

function tests.duplicateHealsLegacyShortLooterToCanonical()
    local h = fresh(false)
    local item = h:addItem(29070, { name = "Canonical Drop" })
    h:fireLoot("Otherplayer", item)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "canonical drop is tracked")
    local row = h:visibleRows()[1].row
    equal(row.looter, "Otherplayer-Ravencrest", "fresh loot uses canonical looter")
    row.looter = "Otherplayer"
    h:fireLoot("Otherplayer", item)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "duplicate keeps one drop")
    equal(row.looter, "Otherplayer-Ravencrest", "duplicate heals legacy short looter to canonical")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].looter, "Otherplayer-Ravencrest", "saved row uses canonical looter")
end

function tests.pendingEncounterDetailSurvivesLaterChatGeneric()
    local h = fresh(false)
    local generic = "|cffa335ee|Hitem:29063:::::::::::::|h[Generic Drop]|h|r"
    local full = "|cffa335ee|Hitem:29063::::::::::::1:9999:|h[Detailed Drop]|h|r"
    h:addItem(29063, { name = "Pending Detail", cacheLoaded = false })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29063, full, 1, "Otherplayer", "PALADIN")
    h:fireLoot("Otherplayer", generic)
    h.items[29063].cacheLoaded = true
    h:runTimers(0, 30)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "pending downgrade keeps one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, full, "later chat generic cannot downgrade pending encounter detail")
end

function tests.outsideGroupInstanceBonusCannotRewriteRecentLoot()
    for _, instanceType in ipairs({ "none", "scenario" }) do
        for _, cached in ipairs({ true, false }) do
            local h = fresh(false)
            local original = "|cffa335ee|Hitem:29051:::::::::::::|h[Timewalking Drop]|h|r"
            local unrelated = "|cffa335ee|Hitem:29051::::::::::::1:9999:|h[Other Reward]|h|r"
            h:addItem(29051, { name = "Timewalking Drop", cacheLoaded = cached })
            h.instanceName = "Waycrest Manor"
            h:fire("PLAYER_ENTERING_WORLD")
            h:fire("ENCOUNTER_START", 123, "Timewalking Boss")
            h:fireLoot("Otherplayer", original)

            -- Loot can arrive before PLAYER_ENTERING_WORLD refreshes the old instance name.
            h.instanceType = instanceType
            h:fireBonusLoot("Otherplayer", unrelated)
            h.items[29051].cacheLoaded = true
            h:runTimers(0, 30)

            local rows = h.env.DoYouNeedItDB.sessionAllRows
            equal(#rows, 1, "only the Timewalking drop is recorded")
            equal(rows[1].itemLink, original, "out-of-context bonus cannot replace the Timewalking link")
            equal(rows[1].lootSource, nil, "out-of-context bonus cannot change the loot source")
        end
    end
end

function tests.bonusLinkSurvivesAllSourceOrders()
    local generic = "|cffa335ee|Hitem:29050:::::::::::::|h[Generic Drop]|h|r"
    local detailed = "|cffa335ee|Hitem:29050::::::::::::1:9999:|h[Detailed Drop]|h|r"
    local orders = {
        { "encounter", "chat", "bonus" },
        { "encounter", "bonus", "chat" },
        { "chat", "encounter", "bonus" },
        { "chat", "bonus", "encounter" },
        { "bonus", "encounter", "chat" },
        { "bonus", "chat", "encounter" },
    }
    for _, order in ipairs(orders) do
        local h = fresh(false)
        h:addItem(29050, { name = "Bonus Guard Drop" })
        for _, kind in ipairs(order) do
            if kind == "encounter" then
                h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29050, generic, 1, "Otherplayer", "PALADIN")
            elseif kind == "chat" then
                h:fireLoot("Otherplayer", generic)
            else
                h:fireBonusLoot("Otherplayer", detailed)
            end
        end
        h:runTimers(0, 30)
        local label = "order " .. table.concat(order, ",")
        equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, label .. " keeps one drop")
        equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, detailed, label .. " preserves bonus link")
        equal(h.env.DoYouNeedItDB.sessionAllRows[1].lootSource, "bonus_roll", label .. " preserves bonus source")
    end
end

function tests.bracketItemNameExtractsFullLink()
    local h = fresh(false)
    local item = h:addItem(29030, { name = "Bracker] Blade" })
    h:fireLoot("Otherplayer", item)
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "bracket name still produces one drop")
    equal(h.env.DoYouNeedItDB.sessionAllRows[1].itemLink, item, "bracket name preserves full link")
end

function tests.encounterOwnLootNeverAskable()
    local h = fresh(false)
    local item = h:addItem(29031, { name = "Own Boss Sword" })
    h:fire("ENCOUNTER_LOOT_RECEIVED", 123, 29031, item, 1, "Player", "WARRIOR")
    h:runTimers(0, 10)
    equal(#h.env.DoYouNeedItDB.sessionAllRows, 1, "own encounter loot is tracked once")
    -- isSelfLoot lives on the live row (DB snapshots persist only askable
    -- state; the name-based Core fallback re-derives it after reload).
    local live = h:visibleRows()[1].row
    equal(live.isSelfLoot, true, "own encounter loot is flagged self")
    equal(live.askable, false, "own encounter loot never shows Ask")
end

local failed = 0
for name, test in pairs(tests) do
    local ok, failure = pcall(test)
    if ok then
        print("PASS " .. name)
    else
        failed = failed + 1
        print("FAIL " .. name .. ": " .. tostring(failure))
    end
end
if failed > 0 then error(tostring(failed) .. " loot lifecycle regressions failed") end
print("Runtime loot lifecycle regressions passed")
