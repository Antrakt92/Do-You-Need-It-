local addonName = ...
local Core = _G.DoYouNeedItCore

local Addon = {
    name = addonName or "DoYouNeedIt",
    rowFrames = {},
    inspectQueue = {},
    inspectActive = nil,
    inspectByGuid = {},
    inspectGeneration = 0,
    combatInspectRows = {},
    equipmentCache = {},
    equipmentScanQueue = {},
    equipmentScanScheduled = false,
    selectedHistoryIndex = nil,
    selectedView = "current",
    contentMode = "loot",
    rowScrollOffset = 0,
    currentHistoryFallbackGroup = nil,
    pendingItems = {},
    lootGeneration = 0,
    recentLootKeys = {},
    recentLootDedupeSeconds = 8,
    challengeCompletedAt = nil,
    challengeFinalizeToken = nil,
    challengeLootFinalizeDelay = 10,
    recentEncounterFinalizeToken = nil,
    encounterLootFinalizeDelay = 10,
    warbandRecheckDelay = 1.5,
    fontStrings = {},
}

local SetAutoWhisper
local SetDelay
local SetWhisperTemplate
local CreateUI
local CreateSettingsUI
local OpenSettings
local RequestInspectForRow
local ScheduleInspectRetry
local StartEquipmentScan
local StartNextInspectRequest
local QueueInspectRequest
local CancelActiveInspectRequest
local CompleteActiveInspectRequest
local RefreshSettingsControls
local RefreshLocalization
local ApplyCurrentFont

local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)

local issecretvalue = _G.issecretvalue or function()
    return false
end

local WINDOW_WIDTH = 540
local WINDOW_HEIGHT = 300
local ROW_WIDTH = 510
local ROW_HEIGHT = 30
local ROW_START_Y = -82
local ROW_STRIDE = 34
local HEADER_HISTORY_WIDTH = 392
local ROW_LOOTER_WIDTH = 90
local ROW_DROP_WIDTH = 180
local ROW_DROP_HOVER_WIDTH = 188
local ROW_EQUIPPED_WIDTH = 150
local ROW_EQUIPPED_HOVER_WIDTH = 158
local ROW_STATUS_WIDTH = 380
local SETTINGS_LABEL_WIDTH = 92
local SETTINGS_CONTROL_X = 126
local SETTINGS_DROPDOWN_WIDTH = 210
local SETTINGS_EDITBOX_WIDTH = 250
local SETTINGS_SLIDER_WIDTH = 210
local MAX_VISIBLE_ROWS = 24
local MAX_ITEM_RETRIES = 5
local ITEM_RETRY_DELAY = 0.7
local MAX_INSPECT_RETRIES = 8
local INSPECT_RETRY_DELAY = 0.8
local MAX_EQUIPMENT_SCAN_ATTEMPTS = 2
local EQUIPMENT_SCAN_DELAY = 1.1
local EQUIPMENT_SCAN_TIMEOUT = 2.5
local EQUIPMENT_CACHE_MAX_AGE = 1800
local MAX_DIAGNOSTICS = 20
local ENCOUNTER_LOOT_GRACE = 120
local UNKNOWN_EQUIPPED = "Equipped: unknown"
local EQUIPPED_PENDING = "Equipped: checking..."
local EQUIPPED_UNAVAILABLE = "Equipped: unavailable"
local CACHED_EQUIPPED_PREFIX = "Cached: "

local DEFAULT_LOOTER_COLOR = { r = 1, g = 0.82, b = 0 }
local FALLBACK_CLASS_COLORS = {
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
    DRUID = { r = 1.00, g = 0.49, b = 0.04 },
    EVOKER = { r = 0.20, g = 0.58, b = 0.50 },
    HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    MONK = { r = 0.00, g = 1.00, b = 0.60 },
    PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
    PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
    ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
    SHAMAN = { r = 0.00, g = 0.44, b = 0.87 },
    WARLOCK = { r = 0.53, g = 0.53, b = 0.93 },
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}

local EQUIP_LOC_SLOTS = {
    INVTYPE_HEAD = { "HeadSlot" },
    INVTYPE_NECK = { "NeckSlot" },
    INVTYPE_SHOULDER = { "ShoulderSlot" },
    INVTYPE_CHEST = { "ChestSlot" },
    INVTYPE_ROBE = { "ChestSlot" },
    INVTYPE_WAIST = { "WaistSlot" },
    INVTYPE_LEGS = { "LegsSlot" },
    INVTYPE_FEET = { "FeetSlot" },
    INVTYPE_WRIST = { "WristSlot" },
    INVTYPE_HAND = { "HandsSlot" },
    INVTYPE_FINGER = { "Finger0Slot", "Finger1Slot" },
    INVTYPE_TRINKET = { "Trinket0Slot", "Trinket1Slot" },
    INVTYPE_CLOAK = { "BackSlot" },
    INVTYPE_WEAPON = { "MainHandSlot", "SecondaryHandSlot" },
    INVTYPE_SHIELD = { "SecondaryHandSlot" },
    INVTYPE_2HWEAPON = { "MainHandSlot" },
    INVTYPE_WEAPONMAINHAND = { "MainHandSlot" },
    INVTYPE_WEAPONOFFHAND = { "SecondaryHandSlot" },
    INVTYPE_HOLDABLE = { "SecondaryHandSlot" },
    INVTYPE_RANGED = { "MainHandSlot" },
    INVTYPE_RANGEDRIGHT = { "MainHandSlot" },
}

for equipLoc, slots in pairs(Core.equipLocOverrides or {}) do
    EQUIP_LOC_SLOTS[equipLoc] = slots
end

local function Print(message)
    DEFAULT_CHAT_FRAME:AddMessage("|cff7ccfffDo You Need It?|r " .. tostring(message))
end

local function IsSecret(value)
    local ok, secret = pcall(issecretvalue, value)
    return not ok or secret == true
end

local function CleanString(value)
    if IsSecret(value) then
        return nil
    end
    if type(value) == "string" and value ~= "" then
        return value
    end
    return nil
end

local function FirstItemLink(text)
    if type(text) ~= "string" or text == "" then
        return nil
    end
    return text:match("(|c%x%x%x%x%x%x%x%x|Hitem:.-|h%[.-%]|h|r)")
        or text:match("(|Hitem:.-|h%[.-%]|h)")
end

local function ShowItemTooltip(owner, itemLink)
    if not owner or type(itemLink) ~= "string" or itemLink == "" or not GameTooltip then
        return
    end
    pcall(GameTooltip.SetOwner, GameTooltip, owner, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, itemLink)
    pcall(GameTooltip.Show, GameTooltip)
end

local function HideItemTooltip()
    if GameTooltip then
        pcall(GameTooltip.Hide, GameTooltip)
    end
end

function Addon.ShowTextTooltip(owner, text)
    if not owner or type(text) ~= "string" or text == "" or not GameTooltip then
        return
    end
    pcall(GameTooltip.SetOwner, GameTooltip, owner, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetText, GameTooltip, text)
    pcall(GameTooltip.Show, GameTooltip)
end

local function OpenItemLink(owner, itemLink)
    if type(itemLink) ~= "string" or itemLink == "" then
        return
    end
    local modifiedOk, modifiedHandled = pcall(HandleModifiedItemClick, itemLink)
    if modifiedOk and modifiedHandled == true then
        return
    end
    ShowItemTooltip(owner, itemLink)
end

local function CleanBoolean(value)
    if IsSecret(value) then
        return nil
    end
    local okTrue, isTrue = pcall(function()
        return value == true
    end)
    if okTrue and isTrue then
        return true
    end
    local okFalse, isFalse = pcall(function()
        return value == false
    end)
    if okFalse and isFalse then
        return false
    end
    return nil
end

local function CleanNumber(value)
    if IsSecret(value) then
        return nil
    end
    local ok, number = pcall(tonumber, value)
    if ok and type(number) == "number" and number == number and number ~= math.huge and number ~= -math.huge then
        return number
    end
    return nil
end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t
end

local function Now()
    -- WHY: both clocks can hand back secret-tagged values in combat; a raw
    -- secret must never flow into arithmetic, comparisons, or SavedVariables.
    -- Each clock is read through pcall plus the secret adapter and must yield
    -- a clean number, otherwise the next clock is tried; nil means "no
    -- trustworthy time" and callers with a fail-closed path (auto-whisper
    -- pump) re-arm instead of dispatching.
    if type(GetServerTime) == "function" then
        local ok, value = pcall(GetServerTime)
        if ok and type(value) == "number" then
            local number = CleanNumber(value)
            if number then return number end
        end
    end
    if type(time) == "function" then
        local ok, value = pcall(time)
        if ok and type(value) == "number" then
            local number = CleanNumber(value)
            if number then return number end
        end
    end
    return nil
end

local function SafeUnitName(unit)
    local name, realm = SafeCall(UnitName, unit)
    name = CleanString(name)
    realm = CleanString(realm)
    if name == nil then
        return nil
    end
    if realm and realm ~= "" then
        return name .. "-" .. realm, name
    end
    return name, name
end

local function SafeUnitGUID(unit)
    local guid = SafeCall(UnitGUID, unit)
    return CleanString(guid)
end

local function SafeUnitClassToken(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    if type(UnitClassBase) == "function" then
        local classToken = CleanString(SafeCall(UnitClassBase, unit))
        if classToken then
            return classToken
        end
    end

    local _, classToken = SafeCall(UnitClass, unit)
    return CleanString(classToken)
end

local function SafePlayerName()
    local fullName, shortName = SafeUnitName("player")
    return fullName or shortName
end

local function SafeRealmName()
    if type(GetNormalizedRealmName) == "function" then
        local normalized = CleanString(SafeCall(GetNormalizedRealmName))
        if normalized then
            return normalized
        end
    end
    if type(GetRealmName) == "function" then
        return CleanString(SafeCall(GetRealmName))
    end
    return nil
end

local function SafePlayerStorageKey()
    local fullName, shortName = SafeUnitName("player")
    local name = shortName or fullName
    if fullName and fullName:find("-", 1, true) then
        return fullName
    end
    local realm = SafeRealmName()
    if name and realm then
        return name .. "-" .. realm
    end
    return name or "__unknown"
end

local function SafeInstanceName()
    local name = SafeCall(GetInstanceInfo)
    return CleanString(name) or "Unknown Instance"
end

function Addon.IsGroupInstanceContext()
    local _, instanceType = SafeCall(GetInstanceInfo)
    instanceType = CleanString(instanceType)
    if instanceType ~= "party" and instanceType ~= "raid" then
        return false
    end

    if CleanBoolean(SafeCall(IsInRaid)) == true then
        return true
    end
    return CleanBoolean(SafeCall(IsInGroup)) == true
end

local function ClientLocale()
    return CleanString(SafeCall(GetLocale)) or "enUS"
end

local function ActiveLocale()
    if Addon.previewLocale then
        return Addon.previewLocale
    end
    local settings = Addon.state and Addon.state.settings or Core.NormalizeSettings({})
    return Core.ResolveActiveLocale(settings.forceLocale, ClientLocale())
end

local function L(key)
    return Core.GetLocaleLabel(key, ActiveLocale())
end

local function SafeSelfLootLooterName()
    local playerName = SafePlayerName()
    if playerName then
        return playerName
    end
    local storageKey = SafePlayerStorageKey()
    if storageKey and storageKey ~= "__unknown" then
        return storageKey
    end
    return L("You")
end

local function RegisterFontString(fontString, size, flags, stable, dynamic, maxSize, fixedFont)
    if not fontString then
        return
    end
    Addon.fontStrings[#Addon.fontStrings + 1] = {
        fontString = fontString,
        size = size,
        flags = flags or "",
        stable = stable == true,
        dynamic = dynamic == true,
        maxSize = maxSize,
        fixedFont = fixedFont,
    }
    if ApplyCurrentFont then
        ApplyCurrentFont()
    end
end

local function KeepOneLine(fontString)
    if not fontString then
        return
    end
    SafeCall(fontString.SetMaxLines, fontString, 1)
    SafeCall(fontString.SetWordWrap, fontString, false)
    SafeCall(fontString.SetNonSpaceWrap, fontString, false)
end

local function RegisterButtonFont(button, size, flags, stable, maxSize)
    if button and type(button.GetFontString) == "function" then
        local fontString = button:GetFontString()
        RegisterFontString(fontString, size, flags, stable, nil, maxSize)
        KeepOneLine(fontString)
    end
end

local function BuildFontsList(locale)
    Core.FontPack.Sync()
    locale = Core.ResolveActiveLocale(locale or ActiveLocale(), ClientLocale())
    -- Paint-pass cache (Addon fields, not new locals): every repaint asks
    -- for the list several times, so reuse it within one RefreshRows pass
    -- for the same locale. The shared-media name fingerprint below is the
    -- version key: a changed font set still rebuilds instead of going stale.
    local pass = Addon.fontListPass or 0
    local cache = Addon.fontListCache
    if cache and cache.pass == pass and cache.locale == locale and cache.generation == Core.FontPack.generation and type(cache.fonts) == "table" then
        return cache.fonts
    end
    local names
    if LSM and type(LSM.List) == "function" and type(LSM.Fetch) == "function" then
        names = LSM:List("font")
    end
    local parts = {}
    if type(names) == "table" then
        for index = 1, #names do
            parts[#parts + 1] = tostring(names[index])
        end
    end
    local namesKey = table.concat(parts, "\001")
    if cache and cache.locale == locale and cache.namesKey == namesKey and cache.generation == Core.FontPack.generation and type(cache.fonts) == "table" then
        cache.pass = pass
        return cache.fonts
    end
    local fonts = {}
    local seen = {}

    local function addFont(name, path)
        if type(name) ~= "string" or name == "" or type(path) ~= "string" or path == "" then
            return
        end
        local key = Core.FontPack.Identity(path)
        if not key then return end
        local index = seen[key]
        if index then
            -- An unavailable bundled projection must not hide a usable registered alias.
            if Core.SameFontPath(fonts[index].path, path) or not Core.SameFontPath(Core.FontPack.Resolve(path), path)
                or Addon.FontAvailable(fonts[index].path) or not Addon.FontAvailable(path) then
                return
            end
        else
            index = #fonts + 1
            seen[key] = index
        end
        fonts[index] = { name = name, path = path }
    end

    local clientLocale = ClientLocale()
    local blizzardFonts = Core.GetBlizzardFonts(clientLocale)
    for index = 1, #blizzardFonts do
        addFont(blizzardFonts[index].name, blizzardFonts[index].path)
    end
    locale = Core.ResolveActiveLocale(locale or ActiveLocale(), clientLocale)
    if locale ~= clientLocale then
        blizzardFonts = Core.GetBlizzardFonts(locale)
        for index = 1, #blizzardFonts do
            addFont(blizzardFonts[index].name, blizzardFonts[index].path)
        end
    end

    for _, font in ipairs(Core.GetBundledFonts()) do
        addFont(font.name, font.path)
    end

    if LSM and type(LSM.List) == "function" and type(LSM.Fetch) == "function" then
        if type(names) == "table" then
            for index = 1, #names do
                local name = names[index]
                local path = SafeCall(function()
                    return LSM:Fetch("font", name, true)
                end)
                addFont(name, path)
            end
        end
    end
    Addon.fontListCache = { generation = Core.FontPack.generation, pass = pass, locale = locale, namesKey = namesKey, fonts = fonts }
    return fonts
end

function Addon.ActivateFontAsset(path)
    if type(_G.CreateFont) ~= "function" then return false end
    Addon.fontAssetObject = Addon.fontAssetObject or _G.CreateFont("DoYouNeedItFontAssetActivator")
    Addon.fontAssetHolder = Addon.fontAssetHolder or UIParent:CreateFontString(nil, "OVERLAY")
    if not Addon.fontAssetObject or not Addon.fontAssetHolder then return false end
    if not Addon.fontAssetAttached then
        local ok = pcall(Addon.fontAssetHolder.SetFontObject, Addon.fontAssetHolder, Addon.fontAssetObject)
        if not ok or SafeCall(Addon.fontAssetHolder.GetFontObject, Addon.fontAssetHolder) ~= Addon.fontAssetObject then
            return false
        end
        Addon.fontAssetHolder:Hide()
        Addon.fontAssetAttached = true
    end
    -- Keep this holder inherited forever: direct SetFont on it would stop
    -- subsequent cold assets from activating through the attached object.
    return pcall(Addon.fontAssetObject.SetFont, Addon.fontAssetObject, path, 12, "")
end

function Addon.FontAvailable(path)
    local key = Core.FontPathKey(path)
    if not key then return false end
    Addon.availableFontPaths = Addon.availableFontPaths or {}
    if Addon.availableFontPaths[key] then return true end
    Addon.fontProbe = Addon.fontProbe or UIParent:CreateFontString(nil, "OVERLAY")
    Addon.fontProbe:Hide()
    local valid = Addon.ApplyRegionFont(Addon.fontProbe, path, 12, "")
    if not valid and Addon.ActivateFontAsset(path) then
        valid = Addon.ApplyRegionFont(Addon.fontProbe, path, 12, "")
    end
    if valid then Addon.availableFontPaths[key] = true end
    return valid
end

function Addon.FontFlagKey(flags)
    if IsSecret(flags) then return nil end
    if flags == nil then return 0 end
    if type(flags) == "string" and flags == "" then return 0 end
    flags = CleanString(flags)
    if not flags or #flags > 128 then return nil end
    flags = flags:match("^%s*(.-)%s*$")
    if flags == "" then return 0 end
    local seen, key = {}, 0
    for token in (flags .. ","):gmatch("(.-),") do
        token = token:match("^%s*(.-)%s*$")
        if seen[token] or (token ~= "OUTLINE" and token ~= "THICKOUTLINE" and token ~= "MONOCHROME") then
            return nil
        end
        seen[token] = true
    end
    -- The client may report the implied thin-outline bit alongside thick.
    if seen.THICKOUTLINE then key = 3 elseif seen.OUTLINE then key = 1 end
    if seen.MONOCHROME then key = key + 4 end
    return key
end

function Addon.RegionFontMatches(region, path, size, flags)
    local actual, actualSize, actualFlags = SafeCall(region.GetFont, region)
    actual, actualSize, size = CleanString(actual), CleanNumber(actualSize), CleanNumber(size)
    if not actual or not actualSize or not size then return false end
    -- Font metrics can round-trip through client floats with tiny differences.
    local actualKey, requestedKey = Addon.FontFlagKey(actualFlags), Addon.FontFlagKey(flags)
    return Core.SameFontPath(actual, path) and math.abs(actualSize - size) <= 0.01
        and actualKey ~= nil and requestedKey ~= nil and actualKey == requestedKey
end

function Addon.ApplyRegionFont(region, path, size, flags)
    local oldPath, oldSize, oldFlags = SafeCall(region.GetFont, region)
    oldPath, oldSize, oldFlags = CleanString(oldPath), CleanNumber(oldSize), CleanString(oldFlags)
    local oldObject = SafeCall(region.GetFontObject, region)
    -- Keep private FontObjects, but avoid resetting unchanged regions on every
    -- loot repaint. Recheck actual state so external font changes are repaired.
    if region._dyniOwnedFont and oldObject == region._dyniOwnedFont
        and Addon.RegionFontMatches(region, path, size, flags) then
        return true
    end
    local oldText = SafeCall(region.GetText, region)
    if type(region.SetFontObject) == "function" and type(_G.CreateFont) == "function" then
        if not region._dyniOwnedFont then
            Addon.ownedFontSequence = (Addon.ownedFontSequence or 0) + 1
            region._dyniOwnedFont = _G.CreateFont("DoYouNeedItOwnedFont" .. Addon.ownedFontSequence)
        end
        if region._dyniOwnedFont then
            -- SetFont has client-dependent pseudo-returns. Configure the owned
            -- object before attaching it, then verify the effective face.
            pcall(region._dyniOwnedFont.SetFont, region._dyniOwnedFont, path, size, flags or "")
            pcall(region.SetFontObject, region, region._dyniOwnedFont)
        end
    end
    local ok = pcall(region.SetFont, region, path, size, flags or "")
    if ok and Addon.RegionFontMatches(region, path, size, flags) then
        SafeCall(region.SetText, region, oldText)
        return true
    end
    -- A direct FontString attempt can reject an otherwise configured object.
    -- Reattach it to discard that failed child override before falling back.
    if region._dyniOwnedFont then
        pcall(region.SetFontObject, region, region._dyniOwnedFont)
        if Addon.RegionFontMatches(region, path, size, flags) then
            SafeCall(region.SetText, region, oldText)
            return true
        end
    end
    if oldObject then SafeCall(region.SetFontObject, region, oldObject) end
    if oldPath and oldSize then SafeCall(region.SetFont, region, oldPath, oldSize, oldFlags or "") end
    SafeCall(region.SetText, region, oldText)
    return false
end

function Addon.LocaleFont(path, locale)
    local fonts = BuildFontsList(locale)
    for _, font in ipairs(fonts) do
        if Core.SameFontPath(path, font.path) and Core.FontSupportsLocale(font.path, locale)
            and Addon.FontAvailable(font.path) then return font.path end
    end
    local default = Core.GetDefaultFont()
    for _, font in ipairs(fonts) do
        if Core.SameFontPath(default, font.path) and Core.FontSupportsLocale(font.path, locale)
            and Addon.FontAvailable(font.path) then return font.path end
    end
    for _, font in ipairs(fonts) do
        if Core.IsBlizzardFontPath(font.path) and Core.FontSupportsLocale(font.path, locale)
            and Addon.FontAvailable(font.path) then return font.path end
    end
    local preferred = ({ ruRU = "DejaVuSans.ttf", koKR = "DoHyeon-Regular.ttf", zhCN = "SourceHanSansCN-Regular.otf", zhTW = "SourceHanSansTW-Regular.otf" })[locale]
    if preferred then
        local preferredKey = preferred:lower()
        for _, font in ipairs(fonts) do
            local key = Core.FontPathKey(font.path)
            if key and key:match("[^\\]+$") == preferredKey and Core.FontSupportsLocale(font.path, locale)
                and Addon.FontAvailable(font.path) then return font.path end
        end
    end
    for _, font in ipairs(fonts) do
        if Core.FontSupportsLocale(font.path, locale) and Addon.FontAvailable(font.path) then return font.path end
    end
    return nil
end

function Addon.FontForRequirements(path, requirements, locale, sample)
    if requirements then
        local exact = Core.FontPack.ExactCoverage(path, sample, locale)
        if exact == true and Addon.FontAvailable(path) then return path end
        -- An unverified glyph can coexist with known requirements. If it is
        -- the only one, preserve the selected face without guessing coverage.
        if exact == nil then
            if requirements.unverified and #requirements == 0 then return path or Core.GetDefaultFont() end
            if path and Core.FontSupportsGlyphRequirements(path, requirements, locale) and Addon.FontAvailable(path) then return path end
        end
        -- Prefer a known match to an estimate when a glyph is missing.
        local estimated
        for _, candidate in ipairs(BuildFontsList(locale)) do
            local covered = Core.FontPack.ExactCoverage(candidate.path, sample, locale)
            if covered == true and Addon.FontAvailable(candidate.path) then return candidate.path end
            if covered == nil and not estimated and Core.FontSupportsGlyphRequirements(candidate.path, requirements, locale)
                and Addon.FontAvailable(candidate.path) then
                if not sample then return candidate.path end
                estimated = candidate.path
            end
        end
        if estimated then return estimated end
    end
    -- When no verified face covers the string, let the client render it with
    -- its standard face without assuming coverage for unknown glyphs.
    local standard = Core.GetDefaultFont()
    if Addon.FontAvailable(standard) then return standard end
    return path
end

function Addon.FontForText(path, text, locale)
    local requirements = Core.GetTextGlyphRequirements(text, locale)
    return Addon.FontForRequirements(path, requirements, locale, requirements and Core.FontPack.Sample(text))
end

local function StableSettingsFont()
    -- Preview the hovered face throughout Settings without changing its normal
    -- readable typography after the preview ends or a loot face is selected.
    if Addon.previewFont then return Addon.ValidatedDisplayFont() end
    return Addon.LocaleFont(Core.GetDefaultFont(), ActiveLocale()) or Core.GetDefaultFont()
end

local function FindAvailableFontPath(path, fonts)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    fonts = type(fonts) == "table" and fonts or BuildFontsList(ActiveLocale())
    for index = 1, #fonts do
        if Core.SameFontPath(fonts[index].path, path) then
            return fonts[index].path
        end
    end
    return nil
end

local function FindFontName(path)
    local fonts = BuildFontsList(ActiveLocale())
    for index = 1, #fonts do
        if Core.SameFontPath(fonts[index].path, path) then
            return fonts[index].name
        end
    end
    return Core.FontPack.Name(path)
end

-- Saved font paths can go stale mid-session (shared-media set replaced by
-- another addon, profile copied from another machine after load repair).
-- Resolve once per paint pass so a broken path never reaches SetFont.
function Addon.ValidatedDisplayFont()
    local settings = Addon.state and Addon.state.settings or Core.NormalizeSettings({})
    local font = Core.FontPack.Resolve(Addon.previewFont or Core.FontPack.Preferred(settings) or Core.GetDefaultFont())
    local active = ActiveLocale()
    local fonts = BuildFontsList(active)
    if Core.FontPack.Identity(font) ~= Core.FontPathKey(font) and Core.FontSupportsLocale(font, active)
        and Addon.FontAvailable(font) then return font end
    if not FindAvailableFontPath(font, fonts) or not Core.FontSupportsLocale(font, active) or not Addon.FontAvailable(font) then
        font = Addon.LocaleFont(font, active) or Core.GetDefaultFont()
    end
    return font
end

ApplyCurrentFont = function()
    local settings = Addon.state and Addon.state.settings or Core.NormalizeSettings({})
    local previewFont = Addon.ValidatedDisplayFont()
    local stableFont
    local dynamicFallbacks = {}
    local locale = ActiveLocale()
    -- Painters follow an uncommitted slider drag; stable readers
    -- (scheduler, status, saves) keep using settings directly.
    local previewSize = Addon.sliderPreview and Addon.sliderPreview.fontSize
    local selectedSize = tonumber(previewSize) or tonumber(settings.fontSize) or 12
    for index = 1, #Addon.fontStrings do
        local entry = Addon.fontStrings[index]
        if entry and entry.fontString and type(entry.fontString.SetFont) == "function" then
            local font = previewFont
            if entry.stable then
                stableFont = stableFont or StableSettingsFont()
                font = entry.fixedFont or stableFont
            end
            if entry.dynamic then
                local text = SafeCall(entry.fontString.GetText, entry.fontString)
                local requirements = Core.GetTextGlyphRequirements(text, locale)
                local sample = requirements and Core.FontPack.Sample(text)
                if sample then
                    -- Names with the same script can need different glyphs.
                    -- Never put their text in a shared cache.
                    font = Addon.FontForRequirements(font, requirements, locale, sample)
                elseif not requirements or requirements.unverified or #requirements > 0 then
                    -- Cache by clean requirements, never by the source string.
                    local signature = "unreadable"
                    if requirements then
                        signature = table.concat(requirements, ",")
                    end
                    local cacheKey = tostring(font) .. "\001" .. signature
                    if dynamicFallbacks[cacheKey] == nil then
                        dynamicFallbacks[cacheKey] = Addon.FontForRequirements(font, requirements, locale)
                    end
                    font = dynamicFallbacks[cacheKey]
                end
            end
            local size = Core.ResolveFontSize(entry.size, selectedSize)
            if entry.maxSize then size = math.min(size, entry.maxSize) end
            Addon.ApplyRegionFont(entry.fontString, font, size, entry.flags)
        end
    end
end

local function ExtractItemLink(message)
    message = CleanString(message)
    if message == nil then
        return nil
    end
    -- WHY: item names may contain "]" (e.g. "Sword [of Doom]"), so the name
    -- is matched non-greedily up to the "]|h" terminator instead of the
    -- first "]".
    return message:match("(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[(.-)%]|h|r)")
        or message:match("(|Hitem:[^|]+|h%[(.-)%]|h)")
end

local function ShouldPersistDiagnostics()
    return Addon.state and Addon.state.settings and Addon.state.settings.debug == true
end

local function PersistDiagnostics()
    if type(DoYouNeedItDB) ~= "table" then DoYouNeedItDB = {} end
    if ShouldPersistDiagnostics() then
        DoYouNeedItDB.diagnostics = Addon.diagnostics or {}
    else
        DoYouNeedItDB.diagnostics = nil
    end
end

local function SavedDropListHasEntries(value)
    return type(value) == "table" and #value > 0
end

local function PreserveLegacyAccountDrops(settings)
    if type(DoYouNeedItDB) ~= "table" then DoYouNeedItDB = {} end
    if type(DoYouNeedItDB.legacyAccountDrops) == "table" then
        return
    end
    if not SavedDropListHasEntries(DoYouNeedItDB.history)
        and not SavedDropListHasEntries(DoYouNeedItDB.sessionRows)
        and not SavedDropListHasEntries(DoYouNeedItDB.sessionAllRows) then
        return
    end

    settings = Core.NormalizeSettings(settings or {})
    DoYouNeedItDB.legacyAccountDrops = {
        history = Core.SnapshotHistoryForSave(
            DoYouNeedItDB.history,
            settings.maxHistoryGroups,
            settings.maxSessionRows,
            ENCOUNTER_LOOT_GRACE,
            Core.ResolveActiveLocale(settings.forceLocale, ClientLocale())
        ),
        sessionRows = Core.SnapshotRowsForSave(DoYouNeedItDB.sessionRows, settings.maxSessionRows),
        sessionAllRows = Core.SnapshotRowsForSave(DoYouNeedItDB.sessionAllRows, settings.maxSessionRows),
    }
end

local function GetCharacterDropsDB(create)
    if type(DoYouNeedItDB) ~= "table" then DoYouNeedItDB = {} end
    local key = Addon.characterKey or SafePlayerStorageKey()
    Addon.characterKey = key
    if type(DoYouNeedItDB.characters) ~= "table" then
        if not create then
            return {}, key
        end
        DoYouNeedItDB.characters = {}
    end

    if type(DoYouNeedItDB.characters[key]) ~= "table" then
        if not create then
            return {}, key
        end
        DoYouNeedItDB.characters[key] = {}
    end
    return DoYouNeedItDB.characters[key], key
end

local function RecordDiagnostic(stage, fields)
    -- Debug-off records nothing anywhere: neither persisted nor in-memory,
    -- so /dyni diag keeps reporting "off" instead of serving stale rows.
    if not ShouldPersistDiagnostics() then
        return nil
    end
    Addon.diagnostics = type(Addon.diagnostics) == "table" and Addon.diagnostics or {}
    fields = type(fields) == "table" and fields or {}

    local entry = {
        stage = CleanString(stage) or "unknown",
        at = Now(),
        instanceName = CleanString(Addon.currentInstanceName) or CleanString(SafeInstanceName()),
        encounterName = CleanString(Addon.currentEncounterName),
    }
    for key, value in pairs(fields) do
        if not IsSecret(value) then
            local valueType = type(value)
            if valueType == "string" or valueType == "number" or valueType == "boolean" then
                entry[key] = value
            end
        end
    end

    local saved = Core.RecordDiagnostic(Addon.diagnostics, entry, MAX_DIAGNOSTICS)
    PersistDiagnostics()

    return saved
end

local function BuildRoster(commitDepartures)
    local previous = Addon.rosterKnownNames or {}
    local entries = {}

    local function addUnit(unit)
        local fullName, shortName = SafeUnitName(unit)
        if fullName and not Core.IsPlaceholderName(fullName) then
            entries[#entries + 1] = {
                unit = unit,
                fullName = fullName,
                shortName = shortName,
                classToken = SafeUnitClassToken(unit),
            }
        end
    end

    addUnit("player")
    for index = 1, 4 do
        addUnit("party" .. index)
    end
    for index = 1, 40 do
        addUnit("raid" .. index)
    end
    local current, memberCount = {}, 0
    for _, entry in ipairs(entries) do
        if type(entry.fullName) == "string" and not current[entry.fullName] then
            current[entry.fullName] = true
            memberCount = memberCount + 1
        end
    end
    Addon.rosterEntries = entries
    Addon.roster = Core.CreateRosterIndex(entries)
    local previousCount = 0
    for _ in pairs(previous) do previousCount = previousCount + 1 end
    local currentSolo = #entries == 1 and entries[1].unit == "player"
    local inGroup = CleanBoolean(SafeCall(IsInGroup))
    local inRaid = CleanBoolean(SafeCall(IsInRaid))
    local expectedCount = CleanNumber(SafeCall(GetNumGroupMembers))
    local maybeGrouped = (inGroup == nil or inRaid == nil)
        and (previousCount > 1 or memberCount > 1 or (expectedCount and expectedCount > 1))
    local stillGrouped = inGroup == true or inRaid == true or maybeGrouped
    local incomplete = type(GetNumGroupMembers) == "function"
        and (not expectedCount or expectedCount < 1 or expectedCount > 40
            or expectedCount ~= math.floor(expectedCount) or memberCount ~= expectedCount)
    if stillGrouped and (incomplete or (previousCount > 1 and currentSolo)) then
        -- Names can disappear individually while membership remains unchanged.
        -- Publish departures only from a complete, readable member snapshot;
        -- the freshly rebuilt unit index still prevents stale-token sends.
        return {}, false
    end
    -- Scans and event lookups refresh the live unit index, but only the roster
    -- event consumes departures. An intervening lookup must not hide a departure.
    local departed = {}
    if commitDepartures or not Addon.rosterKnownNames then
        Addon.rosterKnownNames = current
        for name in pairs(previous) do
            if not current[name] then
                departed[#departed + 1] = name
            end
        end
    end
    if Addon.autoWhisperRosterParked == true then
        Addon.autoWhisperRosterParked = false
        Addon.autoWhisperRosterRetries = nil
        if #Addon.autoWhisperQueue > 0 and not Addon.autoWhisperPumpScheduled then
            Addon.autoWhisperPumpScheduled = true
            C_Timer.After(0, Addon.PumpAutoWhisperQueue)
        end
    end
    return departed, true
end

local function ResolveUnitForName(name)
    if not Addon.roster then
        BuildRoster()
    end
    local canonical = Core.ResolveRosterName(name, Addon.roster)
    local unit = Core.GetRosterUnit(Addon.roster, canonical)
    -- A cached unit token can already belong to a replacement group member.
    if unit and SafeUnitName(unit) == canonical then return unit end
    return nil
end

local function ResolveClassTokenForName(name)
    local unit = ResolveUnitForName(name)
    return SafeUnitClassToken(unit)
end

local function GetClassColor(classToken)
    classToken = CleanString(classToken)
    if not classToken then
        return nil
    end

    local colors = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS or nil
    local color = colors and colors[classToken] or FALLBACK_CLASS_COLORS[classToken]
    if type(color) ~= "table" then
        return nil
    end

    local r = tonumber(color.r)
    local g = tonumber(color.g)
    local b = tonumber(color.b)
    if r == nil or g == nil or b == nil then
        return nil
    end
    return r, g, b
end

local function ApplyLooterClassColor(fontString, classToken)
    if not fontString or type(fontString.SetTextColor) ~= "function" then
        return
    end

    local r, g, b = GetClassColor(classToken)
    if r == nil then
        r, g, b = DEFAULT_LOOTER_COLOR.r, DEFAULT_LOOTER_COLOR.g, DEFAULT_LOOTER_COLOR.b
    end
    SafeCall(fontString.SetTextColor, fontString, r, g, b)
end

function Addon.ApplyTradeStatusColor(fontString, statusKey)
    if not fontString or type(fontString.SetTextColor) ~= "function" then
        return
    end
    local color = Core.TRADE_STATUS_COLORS[statusKey] or Core.TRADE_STATUS_COLORS.trade_unknown
    SafeCall(fontString.SetTextColor, fontString, color[1], color[2], color[3], 1)
end

local function EnsureRowClassToken(row)
    if type(row) ~= "table" then
        return nil
    end
    if type(row.classToken) == "string" and row.classToken ~= "" then
        return row.classToken
    end

    local classToken = ResolveClassTokenForName(row.looter)
    if classToken then
        row.classToken = classToken
    end
    return row.classToken
end

local function UnitMatchesGuid(unit, guid)
    return type(unit) == "string"
        and type(guid) == "string"
        and guid ~= ""
        and SafeUnitGUID(unit) == guid
end

local function IsRowInList(list, row)
    if type(list) ~= "table" or type(row) ~= "table" then
        return false
    end
    for index = 1, #list do
        if list[index] == row then
            return true
        end
    end
    return false
end

local function IsRowStillTracked(row)
    if type(row) ~= "table" or type(Addon.state) ~= "table" then
        return false
    end
    if IsRowInList(Addon.state.currentRows, row)
        or IsRowInList(Addon.state.allRows, row)
        or IsRowInList(Addon.state.sessionRows, row)
        or IsRowInList(Addon.state.sessionAllRows, row)
    then
        return true
    end

    local history = Addon.state.history
    if type(history) == "table" then
        for index = 1, #history do
            local group = history[index]
            if type(group) == "table" and (IsRowInList(group.rows, row) or IsRowInList(group.allRows, row)) then
                return true
            end
        end
    end
    return false
end

-- Full and Ask-only lists can share a row. Visitors may update rows in place.
function Addon.ForEachTrackedLootRow(visit)
    local state = Addon.state
    if type(state) ~= "table" then
        return
    end
    local seen = {}
    local function visitList(rows)
        if type(rows) ~= "table" then
            return
        end
        for index = 1, #rows do
            local row = rows[index]
            if type(row) == "table" and not seen[row] then
                seen[row] = true
                visit(row)
            end
        end
    end
    visitList(state.currentRows)
    visitList(state.allRows)
    visitList(state.sessionRows)
    visitList(state.sessionAllRows)
    local history = state.history
    if type(history) == "table" then
        for index = 1, #history do
            local group = history[index]
            if type(group) == "table" then
                visitList(group.rows)
                visitList(group.allRows)
            end
        end
    end
end

local function ResolveUnitMatchingRequest(request, preferredUnit)
    if type(request) ~= "table" then
        return nil
    end
    if UnitMatchesGuid(preferredUnit, request.guid) then
        request.unit = preferredUnit
        return preferredUnit
    end
    if UnitMatchesGuid(request.unit, request.guid) then
        return request.unit
    end
    return nil
end

local function ResolveRowUnitForRequest(request, row)
    local unit = type(row) == "table" and ResolveUnitForName(row.looter) or nil
    return ResolveUnitMatchingRequest(request, unit)
end

local function ResolveScanUnitForRequest(request)
    local scan = type(request) == "table" and request.scan or nil
    local unit = type(scan) == "table" and ResolveUnitForName(scan.name) or nil
    return ResolveUnitMatchingRequest(request, unit)
end

local function ResolveInspectRequestUnit(request)
    if type(request) ~= "table" then
        return nil
    end
    local rows = type(request.rows) == "table" and request.rows or {}
    for index = 1, #rows do
        local row = rows[index]
        if IsRowStillTracked(row) then
            local unit = ResolveRowUnitForRequest(request, row)
            if unit then
                return unit
            end
        end
    end
    local scanUnit = ResolveScanUnitForRequest(request)
    if scanUnit then
        return scanUnit
    end
    return ResolveUnitMatchingRequest(request, nil)
end

local function FindLooterFromMessage(message, ...)
    local playerName = SafePlayerName()
    local selfLootName = SafeSelfLootLooterName()
    local cleanMessage = CleanString(message)
    local resolved = Core.ResolveLootMessageLooter(cleanMessage, Addon.lootPatterns, playerName or selfLootName)
    if resolved and resolved.isSelf then
        return resolved.name or selfLootName, false, nil, resolved.lootSource, true
    end

    local _, rosterReady = BuildRoster()
    if resolved and resolved.name then
        local cleanName = CleanString(resolved.name)
        if not cleanName then return nil end
        -- A missing explicit hyperlink target must never fall back to its
        -- short display label, which can belong to a same-name player.
        local linkedName = cleanName:match("|Hplayer:([^:|]+)")
        local name = linkedName or cleanName
        local canonical = Core.ResolveRosterName(name, Addon.roster)
        if canonical == name and name:find("-", 1, true) then
            return canonical, false, nil, resolved.lootSource
        end
        if rosterReady == false then
            return name, true, "ambiguous_looter", resolved.lootSource
        end
        if not linkedName and not canonical then
            canonical = Core.FindRosterNameInMessage(name, Addon.roster, playerName)
        end
        if canonical then
            return canonical, false, nil, resolved.lootSource
        end
        if not Core.IsPlaceholderName(name) then
            return name, true, "looter_unresolved", resolved.lootSource
        end
        return nil
    end
    local function resolveLinkedLooter(value)
        local linkedName = value and value:match("|Hplayer:([^:|]+)")
        if not linkedName then return nil end
        local canonical = Core.ResolveRosterName(linkedName, Addon.roster)
        if canonical and (rosterReady ~= false or (canonical == linkedName and linkedName:find("-", 1, true))) then
            return canonical, false
        end
        return linkedName, true, rosterReady == false and "ambiguous_looter" or "looter_unresolved"
    end

    local linkedLooter, unsafe, unsafeReason = resolveLinkedLooter(cleanMessage)
    if linkedLooter then return linkedLooter, unsafe, unsafeReason end
    if rosterReady == false then return nil end

    local looter = Core.FindRosterNameInMessage(cleanMessage, Addon.roster, playerName)
    if looter then
        return looter, false
    end

    for index = 1, select("#", ...) do
        local value = CleanString(select(index, ...))
        if value then
            linkedLooter, unsafe, unsafeReason = resolveLinkedLooter(value)
            if linkedLooter then return linkedLooter, unsafe, unsafeReason end
            looter = Core.FindRosterNameInMessage(value, Addon.roster, playerName)
            if looter then
                return looter, false
            end
        end
    end
    return nil
end

function Addon.RememberEncounterOwner(encounterID)
    local endedAt = Addon.recentEncounterEndedAt
    if not encounterID or encounterID <= 0 or not endedAt
        or (not Addon.recentEncounterToken and not Addon.recentEncounterName) then return end
    local owners = Addon.recentEncounterOwners
    for index = #owners, 1, -1 do
        local owner = owners[index]
        if owner.id == encounterID or endedAt - owner.endedAt > ENCOUNTER_LOOT_GRACE then
            table.remove(owners, index)
        end
    end
    table.insert(owners, 1, {
        id = encounterID,
        name = Addon.recentEncounterName,
        token = Addon.recentEncounterToken,
        startedAt = Addon.recentEncounterStartedAt,
        endedAt = endedAt,
    })
    if #owners > 16 then table.remove(owners) end
end

function Addon.FindRecentEncounterOwner(encounterID, now)
    if now then
        for _, owner in ipairs(Addon.recentEncounterOwners) do
            if owner.id == encounterID and Core.IsRecentEncounter(owner.endedAt, now, ENCOUNTER_LOOT_GRACE) then
                return owner
            end
        end
    end
end

local function BuildDropContext(unsafe, unsafeReason, encounterID)
    local now = Now()
    local encounterName = Addon.currentEncounterName
    local encounterToken, encounterStartedAt = Addon.currentEncounterToken, Addon.currentEncounterStartedAt
    local encounterOwnerUnknown = false
    if encounterID and encounterID > 0 then
        -- A repeated ID during an active attempt belongs to that attempt. An
        -- earlier attempt is attributable only to a matching completed owner.
        if not encounterToken or encounterID ~= Addon.currentEncounterID then
            local owner = Addon.FindRecentEncounterOwner(encounterID, now)
            if owner then
                encounterName, encounterToken, encounterStartedAt = owner.name, owner.token, owner.startedAt
            else
                local inferredOwner = encounterToken or Addon.recentEncounterToken or Addon.recentEncounterName
                encounterName, encounterStartedAt = nil, nil
                encounterToken = inferredOwner and ("unattributed:" .. encounterID) or nil
                encounterOwnerUnknown = true
            end
        end
    elseif not encounterToken and Core.IsRecentEncounter(Addon.recentEncounterEndedAt, now, ENCOUNTER_LOOT_GRACE) then
        encounterName = Addon.recentEncounterName
        encounterToken, encounterStartedAt = Addon.recentEncounterToken, Addon.recentEncounterStartedAt
    end
    return {
        instanceName = Addon.currentInstanceName or SafeInstanceName(),
        encounterName = encounterName,
        encounterToken = encounterToken,
        encounterStartedAt = encounterStartedAt,
        encounterOwnerUnknown = encounterOwnerUnknown or (not encounterToken and not encounterName),
        timestamp = now,
        generation = Addon.lootGeneration or 0,
        isGroupInstance = Addon.IsGroupInstanceContext(),
        unsafe = unsafe == true,
        unsafeReason = unsafeReason,
    }
end

function Addon.CleanupRecentLootKeys(now)
    Addon.recentLootKeys = type(Addon.recentLootKeys) == "table" and Addon.recentLootKeys or {}
    now = type(now) == "number" and now or Now()
    if not now then return end
    for key, seenAt in pairs(Addon.recentLootKeys) do
        if type(seenAt) ~= "number" or now - seenAt > Addon.recentLootDedupeSeconds then
            Addon.recentLootKeys[key] = nil
        end
    end
end

function Addon.RecentLootKeys(looter, itemLink, encounterToken)
    local owner = tostring(encounterToken or 0) .. "\031" .. looter .. "\031"
    local itemID = Core.ExtractItemID(itemLink)
    return "link\031" .. owner .. itemLink, itemID and "item\031" .. owner .. tostring(itemID), itemID
end

function Addon.RememberLootKeys(looter, itemLink, timestamp, encounterToken)
    local linkKey, itemKey = Addon.RecentLootKeys(looter, itemLink, encounterToken)
    Addon.recentLootKeys[linkKey] = timestamp
    if itemKey then Addon.recentLootKeys[itemKey] = timestamp end
end

function Addon.ShouldSkipDuplicateLoot(looter, itemLink, context)
    if type(looter) ~= "string" or looter == "" or type(itemLink) ~= "string" or itemLink == "" then
        return false
    end

    local now = context.timestamp
    if not now then return false, Core.ExtractItemID(itemLink) end
    Addon.CleanupRecentLootKeys(now)
    local linkKey, itemKey, itemID = Addon.RecentLootKeys(looter, itemLink, context.encounterToken)
    if Addon.recentLootKeys[linkKey] or (itemKey and Addon.recentLootKeys[itemKey]) then
        return true, itemID
    end

    Addon.recentLootKeys[linkKey] = now
    if itemKey then Addon.recentLootKeys[itemKey] = now end
    return false, itemID
end

function Addon.ResolveEncounterLootLooter(playerName, classFileName)
    local _, rosterReady = BuildRoster()

    local cleanName = CleanString(playerName)
    if not cleanName or Core.IsPlaceholderName(cleanName) then
        return nil
    end

    local resolved = Core.ResolveRosterName(cleanName, Addon.roster)
    if rosterReady == false then
        if resolved == cleanName and cleanName:find("-", 1, true) then return resolved end
        return cleanName, "ambiguous_looter"
    end
    resolved = resolved or Core.FindRosterNameInMessage(cleanName, Addon.roster, SafePlayerName())
    if resolved then
        return resolved
    end

    if Addon.roster and Addon.roster.ambiguous and Addon.roster.ambiguous[cleanName] == true then
        local classToken = CleanString(classFileName)
        local matches = 0
        local matchedName
        local entries = type(Addon.rosterEntries) == "table" and Addon.rosterEntries or {}
        if classToken then
            for index = 1, #entries do
                local entry = entries[index]
                if type(entry) == "table" and entry.shortName == cleanName then
                    local entryClass = CleanString(entry.classToken) or SafeUnitClassToken(entry.unit)
                    if entryClass == classToken then
                        matches = matches + 1
                        matchedName = entry.fullName
                    end
                end
            end
        end
        if matches == 1 and matchedName then
            return matchedName
        end
        return cleanName, "ambiguous_looter"
    end

    return cleanName
end

function Addon.HasCurrentLootRows()
    return Addon.state and (#(Addon.state.currentRows or {}) > 0 or #(Addon.state.allRows or {}) > 0)
end

function Addon.IsRecentChallengeCompletion()
    local completedAt = Addon.challengeCompletedAt
    local now = Now()
    return type(now) == "number" and type(completedAt) == "number" and now >= completedAt and now - completedAt <= ENCOUNTER_LOOT_GRACE
end

function Addon.ScheduleChallengeHistoryFinalize(reason, rearms)
    if not Addon.state then
        return
    end

    rearms = tonumber(rearms) or 0
    local token = {}
    Addon.challengeFinalizeToken = token
    C_Timer.After(Addon.challengeLootFinalizeDelay, function()
        if Addon.challengeFinalizeToken ~= token then
            return
        end
        Addon.challengeFinalizeToken = nil
        -- Late M+ chest loot can still be resolving when the run closes: drain
        -- every bucket that can complete now so it joins its run inside grace,
        -- then close only a run that actually owns loot rows.
        Addon.DrainCompletablePendingLoot()
        if Addon.HasCurrentLootRows() then
            RecordDiagnostic("challenge_history_complete", {
                reason = reason or "challenge_completed",
            })
            Addon.CompleteCurrentGroup(Addon.currentEncounterName)
        elseif Addon.IsRecentChallengeCompletion() then
            if rearms >= 3 then
                RecordDiagnostic("challenge_history_empty", {
                    reason = reason or "challenge_completed",
                    rearms = rearms,
                })
                return
            end
            Addon.ScheduleChallengeHistoryFinalize(reason, rearms + 1)
        else
            RecordDiagnostic("challenge_history_empty", {
                reason = reason or "challenge_completed",
            })
        end
    end)
end

function Addon.ScheduleChallengeHistoryFinalizeIfRecent(reason)
    if Addon.IsRecentChallengeCompletion() then
        Addon.ScheduleChallengeHistoryFinalize(reason)
        return true
    end
    return false
end

function Addon.IsRecentEncounterEnd()
    local endedAt = Addon.recentEncounterEndedAt
    local now = Now()
    return Addon.currentEncounterToken == nil and type(Addon.currentEncounterName) ~= "string"
        and type(now) == "number"
        and type(Addon.recentEncounterName) == "string"
        and Addon.recentEncounterName ~= ""
        and type(endedAt) == "number"
        and now >= endedAt
        and now - endedAt <= ENCOUNTER_LOOT_GRACE
end

function Addon.ScheduleRecentEncounterHistoryFinalize(reason)
    if not Addon.state then
        return
    end

    local token = {}
    Addon.recentEncounterFinalizeToken = token
    C_Timer.After(Addon.encounterLootFinalizeDelay or Addon.challengeLootFinalizeDelay, function()
        if Addon.recentEncounterFinalizeToken ~= token then
            return
        end
        Addon.recentEncounterFinalizeToken = nil
        if Addon.HasCurrentLootRows() then
            RecordDiagnostic("encounter_history_complete", {
                reason = reason or "post_encounter_loot",
                encounterName = Addon.recentEncounterName,
            })
            Addon.CompleteCurrentGroup(Addon.recentEncounterName)
        end
    end)
end

function Addon.ScheduleRecentEncounterHistoryFinalizeIfRecent(reason)
    if Addon.IsRecentEncounterEnd() then
        Addon.ScheduleRecentEncounterHistoryFinalize(reason)
        return true
    end
    return false
end

local function RequestItemLoad(itemLink, callback)
    local itemID = Core.ExtractItemID(itemLink)
    if not itemID or type(Item) ~= "table" or type(Item.CreateFromItemID) ~= "function" then
        return false
    end

    local item = SafeCall(Item.CreateFromItemID, Item, itemID)
    if type(item) ~= "table" or type(item.ContinueOnItemLoad) ~= "function" then
        return false
    end

    local ok = pcall(function()
        item:ContinueOnItemLoad(callback)
    end)
    return ok == true
end

local function GetItemInfoCompat(itemLink)
    if C_Item and type(C_Item.GetItemInfo) == "function" then
        return SafeCall(C_Item.GetItemInfo, itemLink)
    end
    return SafeCall(GetItemInfo, itemLink)
end

Addon.ItemDisplayColors = {
    [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
    [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff", [8] = "00ccff",
}

function Addon.ItemLinkQuality(link)
    link = CleanString(link)
    local color = link and link:match("|c[fF][fF](%x%x%x%x%x%x)") or nil
    if not color then return nil end
    color = color:lower()
    -- The shared heirloom/token color historically resolves to quality 7.
    for quality = 0, 7 do
        if Addon.ItemDisplayColors[quality] == color then return quality end
    end
    return nil
end

function Addon.ItemDisplayLoadComplete(state, entry, timedOut)
    if timedOut then
        if entry.finished then return end
    else
        if entry.callbackReceived then return end
        entry.callbackReceived = true
    end
    if not entry.finished then
        entry.finished = true
        state.pending = state.pending - 1
        state.completed[#state.completed + 1] = entry
        -- Failed or empty completions also stay remembered, preventing repaint
        -- retry loops. Eviction permits new IDs throughout a long session.
        if #state.completed > 256 then
            local oldest = table.remove(state.completed, 1)
            if state.entries[oldest.id] == oldest then state.entries[oldest.id] = nil end
        end
    end
    -- Free capacity also serves visible links skipped while the loader was
    -- saturated. Coalesce completions so a burst repaints the current view once.
    if state.paintScheduled then return end
    state.paintScheduled = true
    C_Timer.After(0, function()
        state.paintScheduled = nil
        if Addon.itemDisplayLoads ~= state or state.generation ~= Addon.lootGeneration
            or not Addon.frame or not Addon.frame:IsShown() or Addon.contentMode ~= "loot" then return end
        -- Repaint only existing text. Never retain a row, change views, or
        -- invoke loot ingestion from an item-cache completion.
        for _, rowFrame in ipairs(Addon.rowFrames) do
            if rowFrame:IsShown() and rowFrame.row then
                for _, region in ipairs({rowFrame.drop, rowFrame.equipped, rowFrame.equipped2}) do
                    local text = CleanString(SafeCall(region.GetText, region))
                    if text then region:SetText(Addon.ItemDisplayText(text)) end
                end
            end
        end
    end)
end

function Addon.ItemDisplayRequestLoad(link)
    local id = Core.ExtractItemID(link)
    if not id or not C_Timer or type(C_Timer.After) ~= "function" then return end
    local state = Addon.itemDisplayLoads
    if not state or state.generation ~= Addon.lootGeneration then
        state = {generation = Addon.lootGeneration, entries = {}, completed = {}, pending = 0}
        Addon.itemDisplayLoads = state
    end
    if state.entries[id] or state.pending >= 64 then return end
    local entry = {id = id}
    state.entries[id] = entry
    state.pending = state.pending + 1
    local function complete() Addon.ItemDisplayLoadComplete(state, entry) end
    -- Register before requesting: item-cache callbacks can run synchronously.
    if not RequestItemLoad(link, complete) then complete() end
    C_Timer.After(10, function() Addon.ItemDisplayLoadComplete(state, entry, true) end)
end

function Addon.ItemDisplayText(text)
    if type(text) ~= "string" then return "" end
    -- Encounter/history links may omit their color. Repair display only: the
    -- original payload remains authoritative for tooltips, whispers and variants.
    local display = text:gsub("()(|Hitem:[^|]+|h%[.-%]|h)", function(start, link)
        if text:sub(math.max(1, start - 10), start - 1):match("^|c%x%x%x%x%x%x%x%x$") then
            return link
        end
        local _, _, quality = GetItemInfoCompat(link)
        local color = Addon.ItemDisplayColors[CleanNumber(quality)]
        if not color then Addon.ItemDisplayRequestLoad(link) end
        return color and ("|cff" .. color .. link .. "|r") or link
    end)
    return display
end

local function GetItemInfoInstantCompat(itemLink)
    if C_Item and type(C_Item.GetItemInfoInstant) == "function" then
        return SafeCall(C_Item.GetItemInfoInstant, itemLink)
    end
    if type(GetItemInfoInstant) == "function" then
        return SafeCall(GetItemInfoInstant, itemLink)
    end
    return nil
end

local function GetPlayerClassToken()
    if type(UnitClassBase) == "function" then
        local classToken = CleanString(SafeCall(UnitClassBase, "player"))
        if classToken then
            return classToken
        end
    end

    local _, classToken = SafeCall(UnitClass, "player")
    return CleanString(classToken)
end

local function CanPlayerEquipItem(itemLink, classID, subclassID, equipLoc)
    if type(itemLink) ~= "string" or itemLink == "" then
        return nil
    end

    local apiCanEquip
    local isEquippable
    if C_Item and type(C_Item.IsEquippableItem) == "function" then
        isEquippable = CleanBoolean(SafeCall(C_Item.IsEquippableItem, itemLink))
    elseif type(IsEquippableItem) == "function" then
        isEquippable = CleanBoolean(SafeCall(IsEquippableItem, itemLink))
    end
    if isEquippable == false then
        apiCanEquip = false
    elseif isEquippable == true then
        apiCanEquip = true
    end

    local isUsable
    if C_Item and type(C_Item.IsUsableItem) == "function" then
        isUsable = CleanBoolean(SafeCall(C_Item.IsUsableItem, itemLink))
    elseif type(IsUsableItem) == "function" then
        isUsable = CleanBoolean(SafeCall(IsUsableItem, itemLink))
    end
    if isUsable == false then
        apiCanEquip = false
    elseif isUsable == true and apiCanEquip ~= false then
        apiCanEquip = true
    end

    -- IsEquippableItem identifies gear, not a learned player proficiency.
    if Core.flavor == "forever" then
        apiCanEquip = isUsable
        if isEquippable == false then apiCanEquip = false end
    end
    return Core.ResolvePlayerCanEquip({
        classID = CleanNumber(classID),
        subclassID = CleanNumber(subclassID),
        equipLoc = CleanString(equipLoc),
    }, GetPlayerClassToken(), apiCanEquip)
end

local function TooltipHasTradeTimer(itemLink)
    if type(itemLink) ~= "string" or itemLink == "" or not C_TooltipInfo or type(C_TooltipInfo.GetHyperlink) ~= "function" then
        return false
    end

    local data = SafeCall(C_TooltipInfo.GetHyperlink, itemLink)
    if type(data) ~= "table" then
        return false
    end
    if TooltipUtil and type(TooltipUtil.SurfaceArgs) == "function" then
        SafeCall(TooltipUtil.SurfaceArgs, data)
    end

    local tradePrefix
    local tradeFormat = CleanString(_G.BIND_TRADE_TIME_REMAINING)
    if tradeFormat then
        tradePrefix = tradeFormat:match("^(.-)%%s") or tradeFormat
    end

    local lines = type(data.lines) == "table" and data.lines or {}
    for index = 1, #lines do
        local line = lines[index]
        local text = CleanString(type(line) == "table" and line.leftText or nil)
        if text then
            if tradePrefix and tradePrefix ~= "" and text:find(tradePrefix, 1, true) then
                return true
            end
            if text:find("You may trade this item", 1, true) then
                return true
            end
        end
    end
    return false
end

local function ReadAccountBinding(itemLink)
    if type(itemLink) ~= "string" or itemLink == "" or not C_Item then
        return false, false
    end

    -- WHY: warband-until-equipped gear reports the same bind type as ordinary BoE;
    -- these hyperlink-safe APIs distinguish it even when the item is not in our bags.
    local isAccountBound = false
    if type(C_Item.IsItemBindToAccount) == "function" then
        isAccountBound = CleanBoolean(SafeCall(C_Item.IsItemBindToAccount, itemLink)) == true
    end

    local isAccountBoundUntilEquipped = false
    if type(C_Item.IsItemBindToAccountUntilEquip) == "function" then
        isAccountBoundUntilEquipped = CleanBoolean(SafeCall(C_Item.IsItemBindToAccountUntilEquip, itemLink)) == true
    end
    return isAccountBound, isAccountBoundUntilEquipped
end

local function ReadItemMetadata(itemLink)
    local itemID, itemType, itemSubType, itemEquipLoc, icon, classID, subclassID = GetItemInfoInstantCompat(itemLink)
    local itemName, resolvedLink, quality, itemLevel, requiredLevel, itemTypeText, itemSubTypeText, stackCount,
        equipLoc, itemIcon, sellPrice, detailedClassID, detailedSubclassID, bindType, expansionID, setID, isCraftingReagent =
        GetItemInfoCompat(itemLink)
    local instantClassID, instantSubclassID = CleanNumber(classID), CleanNumber(subclassID)
    local metadataClassID = CleanNumber(detailedClassID) or instantClassID
    local metadataSubclassID = CleanNumber(detailedSubclassID) or instantSubclassID
    local metadataEquipLoc = CleanString(equipLoc) or CleanString(itemEquipLoc)
    local isAccountBound, isAccountBoundUntilEquipped = ReadAccountBinding(itemLink)

    return Core.BuildItemMetadata(itemLink, {
        itemID = itemID,
        equipLoc = CleanString(itemEquipLoc),
        classID = instantClassID,
        subclassID = instantSubclassID,
    }, {
        name = CleanString(itemName),
        link = CleanString(resolvedLink),
        quality = CleanNumber(quality),
        itemLevel = Addon.ReadItemLevel(itemLink),
        classID = metadataClassID,
        subclassID = metadataSubclassID,
        equipLoc = metadataEquipLoc,
        bindType = CleanNumber(bindType),
        tradeTimeRemaining = TooltipHasTradeTimer(itemLink),
        isAccountBound = isAccountBound,
        isAccountBoundUntilEquipped = isAccountBoundUntilEquipped,
        playerCanEquip = CanPlayerEquipItem(itemLink, metadataClassID, metadataSubclassID, metadataEquipLoc),
        isCraftingReagent = CleanBoolean(isCraftingReagent) == true,
    })
end

local function ReadEquippedLinks(unit, equipLoc)
    local slotNames = EQUIP_LOC_SLOTS[equipLoc]
    if not slotNames then
        return {}
    end

    local links = {}
    for index = 1, #slotNames do
        local slotReader = C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo or GetInventorySlotInfo
        local slotID = CleanNumber(SafeCall(slotReader, slotNames[index]))
        if slotID then
            local link = SafeCall(GetInventoryItemLink, unit, slotID)
            link = CleanString(link)
            if link then
                links[#links + 1] = link
            end
        end
    end
    return links
end

function Addon.ReadItemLevel(itemLink)
    local itemLevel
    if C_Item and type(C_Item.GetDetailedItemLevelInfo) == "function" then
        itemLevel = CleanNumber(SafeCall(C_Item.GetDetailedItemLevelInfo, itemLink))
    end
    if not itemLevel then
        local _, _, _, fallbackItemLevel = GetItemInfoCompat(itemLink)
        itemLevel = CleanNumber(fallbackItemLevel)
    end
    if not (itemLevel and itemLevel > 0 and itemLevel < math.huge) then
        return nil
    end
    return itemLevel
end

function Addon.ReadEquippedItemLevels(links)
    local levels = {}
    for index = 1, #(links or {}) do
        local itemLevel = Addon.ReadItemLevel(links[index])
        if itemLevel then
            levels[#levels + 1] = itemLevel
        end
    end
    return levels
end

local function FormatEquippedLinks(prefix, links)
    links = type(links) == "table" and links or {}
    if #links == 0 then
        return UNKNOWN_EQUIPPED
    end
    return prefix .. table.concat(links, " / ")
end

local function FormatCachedEquippedTextFromLinks(links)
    return FormatEquippedLinks(CACHED_EQUIPPED_PREFIX, links)
end

local function IsCachedEquippedText(text)
    return type(text) == "string" and text:find(CACHED_EQUIPPED_PREFIX, 1, true) == 1
end

local function DisplayEquippedText(text)
    text = type(text) == "string" and text or UNKNOWN_EQUIPPED
    if text == UNKNOWN_EQUIPPED or text == EQUIPPED_PENDING or text == EQUIPPED_UNAVAILABLE then
        return L(text)
    end
    if IsCachedEquippedText(text) then
        return L(CACHED_EQUIPPED_PREFIX) .. text:sub(#CACHED_EQUIPPED_PREFIX + 1)
    end
    local equippedPrefix = "Equipped: "
    if text:find(equippedPrefix, 1, true) == 1 then
        return L(equippedPrefix) .. text:sub(#equippedPrefix + 1)
    end
    return text
end

local function CanInspectClean(unit)
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    local result = SafeCall(CanInspect, unit, false)
    return CleanBoolean(result) == true
end

-- Returns true when the unit is in inspect range, false when definitely out
-- of range, and nil when range cannot be determined (missing API or a
-- secret-tagged result). Unknown range must never block inspection.
local function CanInspectRangeClean(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    if type(UnitInRange) == "function" then
        local inRange = CleanBoolean(SafeCall(UnitInRange, unit))
        if inRange ~= nil then
            return inRange
        end
    end
    if type(CheckInteractDistance) == "function" then
        local close = CleanBoolean(SafeCall(CheckInteractDistance, unit, 1))
        if close ~= nil then
            return close
        end
    end
    return nil
end

local function CountEquipmentCacheEntries()
    local count = 0
    for _ in pairs(Addon.equipmentCache or {}) do
        count = count + 1
    end
    return count
end

local function ScheduleEquipmentScan(delay)
    if Addon.equipmentScanScheduled then
        return
    end
    Addon.equipmentScanScheduled = true
    local generation = Addon.inspectGeneration or 0
    C_Timer.After(delay or EQUIPMENT_SCAN_DELAY, function()
        -- A cleared scan must not consume a newer queue or clear its timer flag.
        if generation ~= (Addon.inspectGeneration or 0) then return end
        Addon.equipmentScanScheduled = false
        if StartEquipmentScan then
            StartEquipmentScan()
        end
    end)
end

local function CaptureEquipmentForUnit(unit, source)
    local fullName, shortName = SafeUnitName(unit)
    if not fullName and not shortName then
        return false
    end
    if not Addon.roster then
        BuildRoster()
    end

    local equippedByLoc = {}
    for equipLoc in pairs(EQUIP_LOC_SLOTS) do
        local text = FormatCachedEquippedTextFromLinks(ReadEquippedLinks(unit, equipLoc))
        if text ~= UNKNOWN_EQUIPPED then
            equippedByLoc[equipLoc] = text
        end
    end

    local names = {}
    local canonical = Core.ResolveRosterName(fullName, Addon.roster) or Core.ResolveRosterName(shortName, Addon.roster)
    if canonical then
        names[#names + 1] = canonical
        if shortName and shortName ~= canonical and Core.ResolveRosterName(shortName, Addon.roster) == canonical then
            names[#names + 1] = shortName
        end
    elseif fullName and not Core.IsPlaceholderName(fullName) then
        names[#names + 1] = fullName
    end

    local captured = Core.StoreEquipmentCache(Addon.equipmentCache, names, equippedByLoc, Now())
    RecordDiagnostic(captured and "scan_cached" or "scan_empty", {
        reason = source or "scan",
        looter = fullName or shortName,
        slots = captured and "cached" or "none",
    })
    return captured
end

local function RequeueEquipmentScan(scan, reason)
    if type(scan) ~= "table" then
        return
    end
    local attempt = (scan.attempt or 0) + 1
    if attempt > MAX_EQUIPMENT_SCAN_ATTEMPTS then
        RecordDiagnostic("scan_failed", {
            reason = reason or "unknown",
            looter = scan.name,
            attempt = attempt - 1,
        })
        return
    end
    scan.attempt = attempt
    table.insert(Addon.equipmentScanQueue, scan)
    RecordDiagnostic("scan_retry", {
        reason = reason or "unknown",
        looter = scan.name,
        attempt = attempt,
    })
    ScheduleEquipmentScan(EQUIPMENT_SCAN_DELAY)
end

local function RemoveQueuedScanInspectRequests()
    if type(Addon.inspectQueue) ~= "table" then
        return
    end
    for index = #Addon.inspectQueue, 1, -1 do
        local request = Addon.inspectQueue[index]
        local rows = type(request) == "table" and request.rows or nil
        if type(request) == "table" and request.scan and (type(rows) ~= "table" or #rows == 0) then
            Addon.inspectByGuid[request.guid] = nil
            table.remove(Addon.inspectQueue, index)
        end
    end
end

local function AddScanUnit(queue, seen, unit, source)
    local fullName, shortName = SafeUnitName(unit)
    local key = Core.ResolveRosterName(fullName, Addon.roster)
        or Core.ResolveRosterName(shortName, Addon.roster)
        or fullName
        or shortName
    if not key or Core.IsPlaceholderName(key) or seen[key] then
        return
    end
    seen[key] = true
    queue[#queue + 1] = {
        unit = unit,
        name = key,
        source = source,
        attempt = 0,
    }
end

function Addon.InvalidateEquipmentCacheForNames(names)
    if type(names) ~= "table" or type(Addon.equipmentCache) ~= "table" then
        return 0
    end
    local removed = 0
    for index = 1, #names do
        local fullName = names[index]
        if type(fullName) == "string" and fullName ~= "" then
            if Addon.equipmentCache[fullName] ~= nil then
                Addon.equipmentCache[fullName] = nil
                removed = removed + 1
            end
            local shortName = fullName:match("^([^-]+)")
            if shortName and shortName ~= fullName and Addon.equipmentCache[shortName] ~= nil then
                local roster = Addon.roster
                local ambiguous = type(roster) == "table" and type(roster.ambiguous) == "table" and roster.ambiguous[shortName] == true
                local shortOwner = roster and Core.ResolveRosterName(shortName, roster) or nil
                if not ambiguous and (shortOwner == nil or shortOwner == fullName) then
                    Addon.equipmentCache[shortName] = nil
                    removed = removed + 1
                end
            end
        end
    end
    return removed
end

function Addon.RebuildEquipmentScanQueue(source)
    if not Addon.state then
        return 0
    end
    BuildRoster()
    local queue = {}
    local seen = {}
    AddScanUnit(queue, seen, "player", source)
    for index = 1, 4 do
        AddScanUnit(queue, seen, "party" .. index, source)
    end
    for index = 1, 40 do
        AddScanUnit(queue, seen, "raid" .. index, source)
    end
    Addon.equipmentScanQueue = queue
    RemoveQueuedScanInspectRequests()
    return #queue
end

local function QueueEquipmentScan(source)
    if not Addon.state then
        return 0
    end

    local count = Addon.RebuildEquipmentScanQueue(source)
    RecordDiagnostic("scan_queued", {
        reason = source or "manual",
        count = count,
    })
    ScheduleEquipmentScan(0)
    return count
end

StartEquipmentScan = function()
    if #Addon.equipmentScanQueue == 0 then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        RecordDiagnostic("scan_deferred", { reason = "combat_lockdown" })
        -- The shared combat-end wakeup resumes scans and loot without polling.
        return
    end
    if Addon.inspectActive then
        ScheduleEquipmentScan(EQUIPMENT_SCAN_DELAY)
        return
    end

    local scan = table.remove(Addon.equipmentScanQueue, 1)
    if not scan then
        return
    end

    if scan.unit == "player" then
        CaptureEquipmentForUnit(scan.unit, scan.source or "scan")
        ScheduleEquipmentScan(EQUIPMENT_SCAN_DELAY)
        return
    end
    if not CanInspectClean(scan.unit) then
        RequeueEquipmentScan(scan, "inspect_blocked")
        return
    end

    local guid = SafeUnitGUID(scan.unit)
    if not guid then
        RequeueEquipmentScan(scan, "guid_missing")
        return
    end

    scan.guid = guid
    QueueInspectRequest(guid, scan.unit, { scan = scan }, false)
    StartNextInspectRequest()
end

local function RowsForSelectedView()
    if Addon.selectedView == "current" and Addon.demoRows then
        local visible = {}
        for _, row in ipairs(Addon.demoRows) do
            if Core.IsQualityVisible(Addon.state.settings, row) then visible[#visible + 1] = row end
        end
        return visible
    end
    local function unifiedRows(allRows, askableRows)
        local visible = {}
        local rows = type(allRows) == "table" and #allRows > 0 and allRows or askableRows or {}
        for _, row in ipairs(rows) do
            if not Core.IsHiddenLootRow(row) and Core.IsQualityVisible(Addon.state.settings, row) then visible[#visible + 1] = row end
        end
        return visible
    end

    if Addon.selectedView == "session" then
        return unifiedRows(Addon.state.sessionAllRows, Addon.state.sessionRows)
    end
    if Addon.selectedView == "history" and Addon.selectedHistoryIndex then
        local group = Addon.state.history[Addon.selectedHistoryIndex]
        if not group then
            return {}
        end
        return unifiedRows(group.allRows, group.rows)
    end
    if Addon.selectedView == "current" and not Addon.HasCurrentLootRows() then
        local group = Addon.currentHistoryFallbackGroup
        if group then
            return unifiedRows(group.allRows, group.rows)
        end
    end
    return unifiedRows(Addon.state.allRows, Addon.state.currentRows)
end

function Addon.LootRowMetrics()
    local size = Addon.state and Addon.state.settings.fontSize or 12
    local body = Core.ResolveFontSize(11, size)
    local detail = Core.ResolveFontSize(10, size)
    local height = math.max(ROW_HEIGHT, body + detail + 6)
    -- Use one stable row height throughout a view so scrolling cannot clip a
    -- paired comparison or move the status line onto its second item.
    for _, row in ipairs(RowsForSelectedView()) do
        local _, second = Addon.EquippedItemLinks(row.equippedText)
        if second then
            height = math.max(height, body * 2 + math.max(detail, body, 11) + 10)
            break
        end
    end
    local stride = height + 4
    local startY = ROW_START_Y - math.max(0, size - 12) * 2
    local count = math.min(MAX_VISIBLE_ROWS, math.floor(((Addon.frame and Addon.frame:GetHeight() or WINDOW_HEIGHT) + startY - 8) / stride))
    return height, stride, math.max(1, count), body, startY
end

function Addon.GetVisibleRowCount()
    local _, _, count = Addon.LootRowMetrics()
    return count
end

-- Keep the compact font-aware baseline, then distribute added window width
-- across all comparison columns. Headers and item hit targets use the same widths.
function Addon.LootColumnWidths()
    local size = Addon.state and Addon.state.settings.fontSize or 12
    local scale = Core.ResolveFontSize(11, size) / 11
    local function scaled(base, cap)
        return math.min(cap, math.max(base, math.floor(base * scale + 0.5)))
    end
    local extra = math.max(0, (Addon.frame and Addon.frame:GetWidth() or WINDOW_WIDTH) - WINDOW_WIDTH)
    return {
        looter = scaled(ROW_LOOTER_WIDTH, 110) + math.floor(extra * 0.2),
        drop = scaled(ROW_DROP_WIDTH, 200) + math.floor(extra * 0.4),
        equipped = scaled(ROW_EQUIPPED_WIDTH, 160) + math.ceil(extra * 0.4),
    }
end

function Addon.CaptureReadingPosition()
    local rows = RowsForSelectedView()
    local offset = Addon.rowScrollOffset or 0
    return {
        view = Addon.selectedView,
        group = Addon.selectedHistoryIndex and Addon.state.history[Addon.selectedHistoryIndex],
        offset = offset,
        anchor = offset > 0 and rows[#rows - offset] or nil,
    }
end

function Addon.RestoreReadingPosition(saved, newLoot)
    Addon.selectedView = saved.view
    if saved.view == "history" then
        Addon.selectedHistoryIndex = nil
        for index, group in ipairs(Addon.state.history) do
            if group == saved.group then Addon.selectedHistoryIndex = index; break end
        end
        if not Addon.selectedHistoryIndex then Addon.selectedView = "session" end
    end
    Addon.rowScrollOffset = saved.offset
    if saved.anchor then
        local rows = RowsForSelectedView()
        for index, row in ipairs(rows) do
            if row == saved.anchor then Addon.rowScrollOffset = #rows - index; break end
        end
    end
    if newLoot and (saved.view ~= "current" or saved.offset > 0) then
        Addon.newLootPending = true
    end
end

local function NewestRowsWindow(rows)
    local result = {}
    if type(rows) ~= "table" then
        Addon.rowScrollOffset = 0
        return result, 0, 0, 0
    end

    local rowCount = #rows
    local _, _, visibleCount = Addon.LootRowMetrics()
    local maxOffset = math.max(0, rowCount - visibleCount)
    local offset = math.floor(tonumber(Addon.rowScrollOffset) or 0)
    if offset < 0 then
        offset = 0
    elseif offset > maxOffset then
        offset = maxOffset
    end
    Addon.rowScrollOffset = offset

    local startIndex = rowCount - offset
    for index = startIndex, 1, -1 do
        local row = rows[index]
        if type(row) == "table" then
            result[#result + 1] = row
            if #result >= visibleCount then
                break
            end
        end
    end
    return result, offset, maxOffset, rowCount
end

function Addon.HideSettingsTooltip()
    if GameTooltip and ((Addon.settingsButton
        and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, Addon.settingsButton)) == true)
        or (Addon.historyButton and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, Addon.historyButton)) == true)
        or (Addon.demoButton and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, Addon.demoButton)) == true)) then
        HideItemTooltip()
    end
end

function Addon.SetLootChromeShown(shown)
    local function setShown(frame)
        if not frame then
            return
        end
        if shown then
            frame:Show()
        else
            frame:Hide()
        end
    end

    setShown(Addon.historyButton)
    setShown(Addon.demoButton)
    if Addon.settingsButton then
        Addon.settingsButton:Show()
        Addon.settingsButton.returnIcon:SetShown(not shown)
        local texture = shown and "Interface\\Buttons\\UI-OptionsButton" or ""
        Addon.settingsButton:SetNormalTexture(texture)
        Addon.settingsButton:SetPushedTexture(texture)
    end
    if Addon.newLootButton then
        if shown and Addon.newLootPending then Addon.newLootButton:Show()
        else Addon.newLootButton:Hide() end
    end
    for index = 1, #(Addon.columnHeaders or {}) do
        setShown(Addon.columnHeaders[index])
    end
    if not shown then
        Addon.HideSettingsTooltip()
        setShown(Addon.scrollBadge)
        setShown(Addon.scrollText)
    end
end

function Addon.HideRowTooltip(rowFrame)
    if not GameTooltip or not rowFrame then
        return
    end
    for _, owner in ipairs({ rowFrame.dropLink, rowFrame.equippedLink, rowFrame.equippedLink2, rowFrame.tradeInfo }) do
        if CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, owner)) == true then
            HideItemTooltip()
            return
        end
    end
end

function Addon.HideLootRows()
    Addon.HideSettingsTooltip()
    for index = 1, #Addon.rowFrames do
        if Addon.rowFrames[index] then
            Addon.HideRowTooltip(Addon.rowFrames[index])
            Addon.rowFrames[index]:Hide()
        end
    end
    if Addon.emptyText then
        Addon.emptyText:Hide()
    end
    if Addon.emptyHelp then
        Addon.emptyHelp:Hide()
    end
    if Addon.scrollBadge then
        Addon.scrollBadge:Hide()
    end
    if Addon.scrollText then
        Addon.scrollText:Hide()
    end
end

local function RefreshRows()
    Addon.HideHistoryMenu()
    if not Addon.frame then
        return
    end

    -- New paint pass: same-locale font-list lookups below reuse one build.
    Addon.fontListPass = (Addon.fontListPass or 0) + 1

    if Addon.contentMode == "settings" then
        Addon.SetLootChromeShown(false)
        Addon.HideLootRows()
        if Addon.settingsFrame then
            Addon.settingsFrame:Show()
        end
        return
    end

    Addon.SetLootChromeShown(true)
    if Addon.settingsFrame and Addon.settingsFrame:IsShown() then
        Addon.settingsFrame:Hide()
    end

    local rows = RowsForSelectedView()
    local displayRows, offset, _, rowCount = NewestRowsWindow(rows)
    if Addon.newLootPending then
        local current = Addon.state.allRows or {}
        if #current == 0 and Addon.currentHistoryFallbackGroup then
            current = Addon.currentHistoryFallbackGroup.allRows or Addon.currentHistoryFallbackGroup.rows or {}
        end
        local hasVisible = false
        for _, row in ipairs(current) do
            if not Core.IsHiddenLootRow(row) and Core.IsQualityVisible(Addon.state.settings, row) then hasVisible = true; break end
        end
        if not hasVisible or (Addon.selectedView == "current" and offset == 0) then
            Addon.newLootPending = false
            Addon.newLootButton:Hide()
        end
    end
    Addon.EnsureLootRows()
    local rowHeight, rowStride, visibleCount, bodyHeight, rowStartY = Addon.LootRowMetrics()
    local extraSize = math.max(0, Addon.state.settings.fontSize - 12)
    Addon.historyButton:SetWidth(HEADER_HISTORY_WIDTH + Addon.frame:GetWidth() - WINDOW_WIDTH)
    Addon.historyButton:SetHeight(math.max(22, bodyHeight + 6))
    local badgeWidth = 76
    Addon.scrollBadge:SetSize(badgeWidth, math.max(16, bodyHeight + 3))
    Addon.historyButton:GetFontString():SetWidth(Addon.historyButton:GetWidth() - (rowCount > visibleCount and badgeWidth + 40 or 36))
    Addon.newLootButton:SetHeight(math.max(22, bodyHeight + 3))
    Addon.newLootButton:SetWidth(math.max(100, bodyHeight * 6))
    local columnWidths = Addon.LootColumnWidths()
    local dropX = 18 + columnWidths.looter + 8
    local equippedX = dropX + columnWidths.drop + 10
    -- Trade starts exactly where the scaled equipped column ends (456 at
    -- font 12); the fixed header offset above would let a wider equipped
    -- column overlap the Trade header at larger fonts. The trade block
    -- itself scales with the body font like the other columns so longer
    -- transfer labels (ru "Передача: вероятно") keep a fitting box.
    local tradeX = equippedX + columnWidths.equipped
    local tradeScale = Core.ResolveFontSize(11, Addon.state.settings.fontSize) / 11
    local tradeWidth = math.min(220, math.max(110, math.floor(110 * tradeScale + 0.5)))
    local tradeHeaderWidth = math.min(90, math.max(58, math.floor(58 * tradeScale + 0.5)))
    local tradeInfoHeight = math.min(24, math.max(11, math.floor(11 * tradeScale + 0.5)))
    Addon.frame.columnPlayer:SetWidth(columnWidths.looter)
    Addon.frame.columnDrop:SetWidth(columnWidths.drop)
    Addon.frame.columnEquipped:SetWidth(columnWidths.equipped)
    Addon.frame.columnTrade:SetWidth(tradeHeaderWidth)
    Addon.frame.columnPlayer.columnX = 18
    Addon.frame.columnDrop.columnX = dropX
    Addon.frame.columnEquipped.columnX = equippedX
    Addon.frame.columnTrade.columnX = tradeX
    for _, header in ipairs(Addon.columnHeaders) do
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", Addon.frame, "TOPLEFT", header.columnX, -68 - extraSize)
    end

    local title = L("Current")
    if Addon.demoRows then
        title = L("Demo")
    elseif Addon.selectedView == "session" then
        title = L("This Session")
    elseif Addon.selectedView == "history" and Addon.selectedHistoryIndex then
        local group = Addon.state.history[Addon.selectedHistoryIndex]
        title = Core.GetHistoryGroupTitle(group, ActiveLocale()) or L("History")
    end
    Addon.historyButton:SetText(title)
    Addon.demoButton:SetText(L(Addon.demoRows and "Exit demo" or "Demo"))
    Addon.demoButton:SetHeight(math.max(22, bodyHeight + 6))
    if Addon.scrollText then
        if rowCount > visibleCount then
            local newestPosition = rowCount - offset
            local oldestPosition = math.max(1, newestPosition - #displayRows + 1)
            Addon.scrollText:SetText(tostring(oldestPosition) .. "-" .. tostring(newestPosition) .. " / " .. tostring(rowCount))
            if Addon.scrollBadge then
                Addon.scrollBadge:Show()
            end
            Addon.scrollText:Show()
        else
            if Addon.scrollBadge then
                Addon.scrollBadge:Hide()
            end
            Addon.scrollText:Hide()
        end
    end
    for index = 1, #Addon.rowFrames do
        local rowFrame = Addon.rowFrames[index]
        local row = displayRows[index]
        local firstEquipped, secondEquipped = Addon.EquippedItemLinks(row and row.equippedText)
        if rowFrame.row ~= row or not row
            or rowFrame.dropLink.itemLink ~= FirstItemLink(row.itemLink)
            or rowFrame.equippedLink.itemLink ~= firstEquipped
            or rowFrame.equippedLink2.itemLink ~= secondEquipped
            or rowFrame.tradeInfo.tooltipText ~= Core.GetTradeStatusTooltip(row, ActiveLocale())
        then
            Addon.HideRowTooltip(rowFrame)
        end
        if row then
            rowFrame.row = row
            rowFrame:ClearAllPoints()
            rowFrame:SetPoint("TOPLEFT", Addon.frame, "TOPLEFT", 10, rowStartY - ((index - 1) * rowStride))
            rowFrame:SetWidth(ROW_WIDTH + Addon.frame:GetWidth() - WINDOW_WIDTH)
            rowFrame:SetHeight(rowHeight)
            rowFrame.looter:SetHeight(bodyHeight)
            rowFrame.looter:SetWidth(columnWidths.looter)
            rowFrame.dropLink:SetHeight(bodyHeight + 3)
            rowFrame.equippedLink:SetHeight(bodyHeight + 3)
            rowFrame.equippedLink2:SetHeight(bodyHeight + 3)
            rowFrame.whisper:SetHeight(math.max(16, bodyHeight + 3))
            rowFrame.looter:SetText(row.looter or "?")
            ApplyLooterClassColor(rowFrame.looter, EnsureRowClassToken(row))
            rowFrame.drop:ClearAllPoints()
            if row.lootSource == "bonus_roll" then
                rowFrame.rollIcon:Show()
                rowFrame.drop:SetPoint("LEFT", rowFrame.rollIcon, "RIGHT", 4, 0)
                rowFrame.drop:SetWidth(columnWidths.drop - 18)
            else
                rowFrame.rollIcon:Hide()
                rowFrame.drop:SetPoint("LEFT", rowFrame.looter, "RIGHT", 8, 0)
                rowFrame.drop:SetWidth(columnWidths.drop)
            end
            rowFrame.drop:SetText(Addon.ItemDisplayText(row.itemLink))
            -- Hover targets track the scaled columns (defaults reproduce the
            -- creation-time 104/294 anchors exactly at font size 12).
            rowFrame.dropLink:ClearAllPoints()
            rowFrame.dropLink:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", 14 + columnWidths.looter, -1)
            rowFrame.dropLink:SetWidth(columnWidths.drop + 8)
            local equippedLinkX = 24 + columnWidths.looter + columnWidths.drop
            rowFrame.equippedLink:ClearAllPoints()
            rowFrame.equippedLink:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", equippedLinkX, -1)
            rowFrame.equippedLink:SetWidth(columnWidths.equipped + 8)
            rowFrame.equipped:ClearAllPoints()
            rowFrame.equipped:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", equippedLinkX + 2, -2)
            rowFrame.equipped:SetHeight(bodyHeight)
            rowFrame.equipped2:ClearAllPoints()
            rowFrame.equipped2:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", equippedLinkX + 2, -(bodyHeight + 5))
            rowFrame.equipped2:SetHeight(bodyHeight)
            if secondEquipped then
                local prefix = IsCachedEquippedText(row.equippedText) and DisplayEquippedText("Cached: ") or ""
                rowFrame.equipped:SetText(prefix .. Addon.ItemDisplayText(firstEquipped))
                rowFrame.equipped:SetWidth(columnWidths.equipped)
                rowFrame.equipped2:SetWidth(columnWidths.equipped)
                rowFrame.equippedLink2:ClearAllPoints()
                rowFrame.equippedLink2:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", equippedLinkX, -(bodyHeight + 4))
                rowFrame.equippedLink2:SetWidth(columnWidths.equipped + 8)
                rowFrame.equipped2:SetText(Addon.ItemDisplayText(secondEquipped))
                rowFrame.equipped2:Show()
            else
                rowFrame.equipped:SetText(Addon.ItemDisplayText(DisplayEquippedText(row.equippedText)))
                rowFrame.equipped:SetWidth(columnWidths.equipped)
                rowFrame.equippedLink:SetWidth(columnWidths.equipped + 8)
                rowFrame.equipped2:Hide()
            end
            local tradeStatusKey = Core.GetTradeStatusKey(row)
            rowFrame.trade:SetText(Core.GetTradeStatusText(row, ActiveLocale()))
            Addon.ApplyTradeStatusColor(rowFrame.trade, tradeStatusKey)
            -- Trade shares the bottom line with the status text: the
            -- block keeps the row right edge while its scaled width grows
            -- left, and the status yields so the two boxes never overlap.
            rowFrame.trade:ClearAllPoints()
            rowFrame.trade:SetPoint("BOTTOMRIGHT", rowFrame, "BOTTOMRIGHT", -6, 2)
            rowFrame.trade:SetWidth(tradeWidth)
            rowFrame.status:SetWidth((rowFrame:GetWidth() - 6 - tradeWidth) - 8 - 6)
            rowFrame.status:ClearAllPoints()
            rowFrame.status:SetPoint("BOTTOMLEFT", rowFrame, "BOTTOMLEFT", 8, 2)
            rowFrame.tradeInfo:ClearAllPoints()
            rowFrame.tradeInfo:SetPoint("BOTTOMRIGHT", rowFrame, "BOTTOMRIGHT", -6, 1)
            rowFrame.tradeInfo:SetSize(tradeWidth, tradeInfoHeight)
            rowFrame.tradeInfo.tooltipText = Core.GetTradeStatusTooltip(row, ActiveLocale())
            rowFrame.tradeInfo:Show()
            rowFrame.dropLink.itemLink = FirstItemLink(row.itemLink)
            rowFrame.equippedLink.itemLink = firstEquipped
            rowFrame.equippedLink2.itemLink = secondEquipped
            rowFrame.dropLink:SetShown(rowFrame.dropLink.itemLink ~= nil)
            rowFrame.equippedLink:SetShown(rowFrame.equippedLink.itemLink ~= nil)
            rowFrame.equippedLink2:SetShown(secondEquipped ~= nil)
            rowFrame.status:SetText(Core.GetRowStatusText(row, ActiveLocale()))
            local whisperState = Core.GetWhisperButtonState(nil, Addon.selectedView, row)
            rowFrame.accent:SetColorTexture(whisperState.enabled and 0.22 or 0.22, whisperState.enabled and 0.68 or 0.28, whisperState.enabled and 0.88 or 0.34, whisperState.enabled and 0.85 or 0.35)
            rowFrame.status:SetTextColor(0.64, 0.70, 0.77, 1)
            if whisperState.visible then
                rowFrame.whisper:SetText(L(whisperState.text))
                if whisperState.enabled and not row.isTest then
                    rowFrame.whisper:Enable()
                else
                    rowFrame.whisper:Disable()
                end
                rowFrame.whisper:Show()
            else
                rowFrame.whisper:Disable()
                rowFrame.whisper:Hide()
            end
            rowFrame:Show()
        else
            rowFrame.row = nil
            rowFrame.dropLink.itemLink = nil
            rowFrame.equippedLink.itemLink = nil
            rowFrame.equippedLink2.itemLink = nil
            rowFrame.tradeInfo.tooltipText = nil
            rowFrame.rollIcon:Hide()
            rowFrame.dropLink:Hide()
            rowFrame.equippedLink:Hide()
            rowFrame.equippedLink2:Hide()
            rowFrame.equipped2:Hide()
            rowFrame.tradeInfo:Hide()
            rowFrame:Hide()
        end
    end

    ApplyCurrentFont()

    if #rows == 0 then
        local emptyDemo = Core.flavor == "forever" and Addon.demoRows ~= nil
        Addon.emptyText:SetText(L(emptyDemo and (Addon.demoItemLoadPending and "Loading demo items..." or "Demo items are unavailable.") or "No gear drops in this view."))
        Addon.emptyText:Show()
        Addon.emptyHelp:SetText(L(emptyDemo and "Try Demo again after your equipment has loaded." or "Gear from your dungeon or raid will appear here."))
        Addon.emptyHelp:Show()
        if Addon.scrollText then
            Addon.scrollText:Hide()
        end
    else
        Addon.emptyText:Hide()
        Addon.emptyHelp:Hide()
    end
    if RefreshSettingsControls then
        RefreshSettingsControls()
    end
end

local function SaveDB()
    if type(DoYouNeedItDB) ~= "table" then DoYouNeedItDB = {} end
    local settings = Addon.state and Addon.state.settings or Core.NormalizeSettings({})
    local characterDB = GetCharacterDropsDB(true)
    local history = Addon.state and Core.SnapshotHistoryForSave(
        Addon.state.history,
        settings.maxHistoryGroups,
        settings.maxSessionRows,
        ENCOUNTER_LOOT_GRACE,
        ActiveLocale()
    ) or {}
    local sessionRows = Addon.state and Core.SnapshotRowsForSave(Addon.state.sessionRows, settings.maxSessionRows) or {}
    local sessionAllRows = Addon.state and Core.SnapshotRowsForSave(Addon.state.sessionAllRows, settings.maxSessionRows) or {}
    -- Main-side secret sweep: snapshots copy clean primitives by type, but a
    -- secret-tagged string/number/boolean survives type checks, so any saved
    -- row field the secret adapter still flags is dropped before persisting.
    local function sweepSecretsFromSavedRows(list)
        if type(list) ~= "table" then
            return
        end
        for index = 1, #list do
            local row = list[index]
            if type(row) == "table" then
                for key, value in pairs(row) do
                    local valueType = type(value)
                    if (valueType == "string" or valueType == "number" or valueType == "boolean")
                        and IsSecret(value) then
                        row[key] = nil
                    end
                end
            end
        end
    end
    local function sweepSecretsFromSavedHistory(groups)
        if type(groups) ~= "table" then
            return
        end
        for index = 1, #groups do
            local group = groups[index]
            if type(group) == "table" then
                for key, value in pairs(group) do
                    local valueType = type(value)
                    if (valueType == "string" or valueType == "number" or valueType == "boolean")
                        and IsSecret(value) then
                        group[key] = nil
                    end
                end
                sweepSecretsFromSavedRows(group.rows)
                sweepSecretsFromSavedRows(group.allRows)
            end
        end
    end
    sweepSecretsFromSavedRows(sessionRows)
    sweepSecretsFromSavedRows(sessionAllRows)
    sweepSecretsFromSavedHistory(history)
    DoYouNeedItDB.settings = settings
    characterDB.history = history
    characterDB.sessionRows = sessionRows
    characterDB.sessionAllRows = sessionAllRows
    DoYouNeedItDB.currentCharacter = Addon.characterKey
    DoYouNeedItDB.history = history
    DoYouNeedItDB.sessionRows = sessionRows
    DoYouNeedItDB.sessionAllRows = sessionAllRows
    PersistDiagnostics()
end

local function IsIncompleteCharacterKey(key, newKey)
    if type(key) ~= "string" or key == "" or key == "__unknown" then
        return true
    end
    if type(newKey) == "string" and newKey:find("-", 1, true) and not key:find("-", 1, true) then
        return newKey:find(key .. "-", 1, true) == 1
    end
    return false
end

local function StateHasDropRows()
    if type(Addon.state) ~= "table" then
        return false
    end
    return #(Addon.state.currentRows or {}) > 0
        or #(Addon.state.allRows or {}) > 0
        or #(Addon.state.sessionRows or {}) > 0
        or #(Addon.state.sessionAllRows or {}) > 0
        or #(Addon.state.history or {}) > 0
end

function Addon.RowMergeKey(row)
    if type(row) ~= "table" then
        return nil
    end
    -- Identity is id+looter+itemID+timestamp: reloads reuse row IDs, so the
    -- full link is compared only when upgrading an item variant, never to
    -- tell two rows apart.
    local itemID
    do
        local ok, number = pcall(tonumber, row.itemID)
        if ok then
            itemID = number
        end
    end
    itemID = itemID or Core.ExtractItemID(row.itemLink)
    return tostring(row.id or "")
        .. "\031" .. tostring(row.looter or "")
        .. "\031" .. tostring(itemID or "")
        .. "\031" .. tostring(row.timestamp or "")
end

function Addon.AppendUniqueRows(target, seen, rows)
    if type(rows) ~= "table" then
        return
    end
    for index = 1, #rows do
        local row = rows[index]
        local key = Addon.RowMergeKey(row)
        if key and not seen[key] then
            seen[key] = #target + 1
            target[#target + 1] = row
        elseif key then
            local stored = target[seen[key]]
            if type(stored) == "table" then
                Core.UpgradeRowLinkToDetailed(stored, row)
            end
        end
    end
end

function Addon.MergeSavedRowsBeforeLive(savedRows, liveRows, limit)
    local merged = {}
    local seen = {}
    Addon.AppendUniqueRows(merged, seen, savedRows)
    Addon.AppendUniqueRows(merged, seen, liveRows)
    Core.OrderRowsChronologically(merged)
    limit = math.max(1, math.floor(tonumber(limit) or 50))
    while #merged > limit do
        table.remove(merged, 1)
    end
    return merged
end

function Addon.HistoryGroupMergeKey(group)
    if type(group) ~= "table" then
        return nil
    end
    local firstRows = type(group.allRows) == "table" and group.allRows or group.rows
    local firstRow = type(firstRows) == "table" and firstRows[1] or nil
    return tostring(group.title or "")
        .. "\031" .. tostring(group.startedAt or "")
        .. "\031" .. tostring(group.endedAt or "")
        .. "\031" .. tostring(Addon.RowMergeKey(firstRow) or "")
end

function Addon.AppendUniqueHistoryGroups(target, seen, history)
    if type(history) ~= "table" then
        return
    end
    for index = 1, #history do
        local group = history[index]
        local key = Addon.HistoryGroupMergeKey(group)
        if key and not seen[key] then
            seen[key] = true
            target[#target + 1] = group
        end
    end
end

function Addon.MergeSavedHistoryAfterLive(liveHistory, savedHistory, limit)
    local merged = {}
    local seen = {}
    Addon.AppendUniqueHistoryGroups(merged, seen, liveHistory)
    Addon.AppendUniqueHistoryGroups(merged, seen, savedHistory)
    limit = math.max(1, math.floor(tonumber(limit) or 10))
    while #merged > limit do
        table.remove(merged)
    end
    return merged
end

local function RefreshCharacterStorageFromPlayerIdentity()
    local oldKey = Addon.characterKey
    local newKey = SafePlayerStorageKey()
    if type(newKey) ~= "string" or newKey == "" or newKey == "__unknown" or oldKey == newKey then
        return false
    end
    if not IsIncompleteCharacterKey(oldKey, newKey) then
        return false
    end

    Addon.characterKey = newKey
    local characterDB = GetCharacterDropsDB(true)
    if Addon.state then
        local settings = Addon.state.settings or Core.NormalizeSettings({})
        local savedHistory = Core.SnapshotHistoryForSave(
            characterDB.history,
            settings.maxHistoryGroups,
            settings.maxSessionRows,
            ENCOUNTER_LOOT_GRACE,
            ActiveLocale()
        )
        local savedSessionRows = Core.NormalizeSavedRows(characterDB.sessionRows, settings.maxSessionRows)
        local savedSessionAllRows = Core.NormalizeSavedAllRows(
            characterDB.sessionAllRows,
            characterDB.sessionRows,
            settings.maxSessionRows
        )
        if StateHasDropRows() then
            Addon.state.history = Addon.MergeSavedHistoryAfterLive(Addon.state.history, savedHistory, settings.maxHistoryGroups)
            Addon.state.sessionRows = Addon.MergeSavedRowsBeforeLive(savedSessionRows, Addon.state.sessionRows, settings.maxSessionRows)
            Addon.state.sessionAllRows = Addon.MergeSavedRowsBeforeLive(savedSessionAllRows, Addon.state.sessionAllRows, settings.maxSessionRows)
        else
            Addon.state.history = savedHistory
            Addon.state.sessionRows = savedSessionRows
            Addon.state.sessionAllRows = savedSessionAllRows
        end
    end
    SaveDB()
    RefreshRows()
    return true
end

local function SendWhisper(row, isAuto)
    if not row or row.isTest or not row.looter or not row.itemLink
        or not Core.IsQualityVisible(Addon.state.settings, row) then
        return
    end
    if row.manualWhispered == true or row.autoWhispered == true or row.whisperInFlight == true then
        return
    end

    row.pendingAutoWhisper = false
    row.autoToken = nil
    local message, messageError = Core.FormatWhisperMessage(
        Core.ResolveWhisperTemplate(Addon.state.settings, ClientLocale()), row.itemLink)
    if not message then
        row.statusKey = messageError
        row.statusSeconds = nil
        row.statusText = nil
        Print(L(messageError .. "_help"))
        SaveDB()
        RefreshRows()
        return
    end
    local target = row.looter
    if isAuto ~= true then
        -- A manual Ask fired inside the pacing gap of a fresh automatic
        -- dispatch waits out the remainder instead of bursting: same-tick
        -- manual streaks still send immediately (chat-throttle backstop
        -- below keeps them retryable), so only post-auto manuals defer.
        local nowStamp = Now()
        local lastDispatch = Addon.lastDispatchAt
        if Addon.lastDispatchWasAuto == true and type(lastDispatch) == "number"
            and type(nowStamp) == "number" and nowStamp - lastDispatch < 1.5 then
            local token = {}
            row.whisperInFlight = true
            row.whisperToken = token
            row.whisperIsAuto = false
            row.statusKey = "sending"
            row.statusSeconds = nil
            row.statusText = nil
            SaveDB()
            RefreshRows()
            C_Timer.After(lastDispatch + 1.5 - nowStamp, function()
                if row.whisperToken ~= token or not IsRowStillTracked(row) then
                    return
                end
                row.whisperInFlight = false
                row.whisperToken = nil
                row.whisperIsAuto = nil
                SendWhisper(row, false)
            end)
            return
        end
    end
    local token = {}
    row.whisperInFlight = true
    row.whisperToken = token
    row.whisperIsAuto = isAuto == true
    row.dispatchStartedAt = Now()
    Addon.lastDispatchAt = row.dispatchStartedAt
    Addon.lastDispatchWasAuto = isAuto == true
    row.statusKey = isAuto and "auto_sending" or "sending"
    row.statusSeconds = nil
    row.statusText = nil
    RefreshRows()

    C_Timer.After(0, function()
        if row.whisperToken ~= token or row.whisperInFlight ~= true then
            return
        end
        if not IsRowStillTracked(row) then
            row.whisperInFlight = false
            row.whisperToken = nil
            row.whisperIsAuto = nil
            return
        end

        if isAuto then
            -- Party tokens can be reused before the roster event reaches us.
            local _, rosterReady = BuildRoster()
            if rosterReady == false then
                row.whisperInFlight = false
                row.whisperToken = nil
                row.whisperIsAuto = nil
                row.pendingAutoWhisper = true
                row.autoToken = {}
                row.autoDelayReady = true
                row.statusKey = "auto_pending"
                row.statusSeconds = 0
                Addon.AddRowToListOnce(Addon.autoWhisperQueue, row)
                SaveDB()
                RefreshRows()
                Addon.PumpAutoWhisperQueue()
                return
            end
            if row.lootGeneration ~= Addon.lootGeneration or row.instanceName ~= SafeInstanceName()
                or Addon.state.settings.autoWhisper ~= true or not Core.IsQualityVisible(Addon.state.settings, row)
                or not Addon.IsGroupInstanceContext() or not ResolveUnitForName(target) then
                row.whisperInFlight = false
                row.whisperToken = nil
                row.whisperIsAuto = nil
                row.statusKey = "candidate"
                SaveDB()
                RefreshRows()
                return
            end
        end

        local sendFn = SendChatMessage
        if C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" then
            sendFn = C_ChatInfo.SendChatMessage
        end

        local ok = false
        if type(sendFn) == "function" then
            ok = pcall(sendFn, message, "WHISPER", nil, target)
        end

        row.whisperInFlight = false
        row.whisperToken = nil
        row.whisperIsAuto = nil
        if ok then
            -- LIMITATION: pcall proves client acceptance, not delivery.
            -- Sub-second repeat streaks are suspected throttling: keep a
            -- retryable Ask instead of Sent.
            local nowStamp = Now()
            local lastStamp = Addon.lastWhisperSentAt
            Addon.lastWhisperSentAt = nowStamp
            if type(lastStamp) == "number" and type(nowStamp) == "number" and nowStamp - lastStamp < Core.WHISPER_REPEAT_WINDOW then
                Addon.fastWhisperStreak = (Addon.fastWhisperStreak or 0) + 1
            else
                Addon.fastWhisperStreak = 0
            end
            if (Addon.fastWhisperStreak or 0) >= Core.WHISPER_REPEAT_STREAK_LIMIT then
                Addon.fastWhisperStreak = 0
                row.statusKey = "whisper_failed"
                row.whisperRetryable = true
                RecordDiagnostic("whisper_throttled", {
                    looter = target,
                    itemLink = row.itemLink,
                })
            elseif isAuto then
                row.autoWhispered = true
                row.statusKey = "auto_sent"
                row.whisperRetryable = nil
            else
                row.manualWhispered = true
                row.statusKey = "sent"
                row.whisperRetryable = nil
            end
        else
            row.statusKey = "whisper_failed"
            row.whisperRetryable = true
            RecordDiagnostic("whisper_failed", {
                looter = target,
                itemLink = row.itemLink,
            })
        end
        SaveDB()
        RefreshRows()
    end)
    SaveDB()
end

local function CancelPendingAuto(row, cancelManual)
    if row then
        row.pendingAutoWhisper = false
        row.autoToken = nil
        row.autoDelayReady = nil
        if row.whisperInFlight == true and (row.whisperIsAuto == true or cancelManual == true) then
            row.whisperInFlight = false
            row.whisperToken = nil
            row.whisperIsAuto = nil
            row.statusKey = "candidate"
            row.statusSeconds = nil
            row.statusText = nil
        end
        if row.statusKey == "auto_pending" or (row.statusText and row.statusText:find("auto in", 1, true)) then
            row.statusKey = "candidate"
            row.statusSeconds = nil
            row.statusText = nil
        end
    end
end

-- Proactive cleanup: drop the stale "auto in Ns" display for departed
-- looters (the send-boundary guard already blocks delivery lazily).
-- Departed full names match tracked rows by full name AND by short form
-- (before "-"): intake may store either variant depending on whether the
-- realm was known, so both directions are compared.
function Addon.CancelPendingAutoForDeparted(departed)
    if type(departed) ~= "table" or type(Addon.state) ~= "table" then
        return
    end
    local function shortName(name)
        if type(name) ~= "string" or name == "" then
            return nil
        end
        return name:match("^([^-]+)") or name
    end
    local departedFull, departedShort = {}, {}
    for index = 1, #departed do
        local name = departed[index]
        if type(name) == "string" and name ~= "" then
            departedFull[name] = true
            local short = shortName(name)
            if short then
                departedShort[short] = true
            end
        end
    end
    if not next(departedFull) then
        return
    end
    local cancelled = {}
    Addon.ForEachTrackedLootRow(function(row)
        if row.pendingAutoWhisper ~= true and row.statusKey ~= "auto_pending" then
            return
        end
        local looter = row.looter
        local short = shortName(looter)
        if (type(looter) == "string" and departedFull[looter] == true)
            or (short ~= nil and departedShort[short] == true
                and (looter == short or departedFull[short] == true)) then
            CancelPendingAuto(row)
            cancelled[row] = true
        end
    end)
    if next(cancelled) then
        -- Evict cancelled rows from the auto queue like CancelAllPendingAuto
        -- does, but keep survivors dispatchable.
        if type(Addon.autoWhisperQueue) == "table" then
            local kept = {}
            for index = 1, #Addon.autoWhisperQueue do
                local row = Addon.autoWhisperQueue[index]
                if not cancelled[row] then
                    kept[#kept + 1] = row
                end
            end
            Addon.autoWhisperQueue = kept
        end
        SaveDB()
        RefreshRows()
    end
end

function Addon.RemoveRowFromList(list, row)
    if type(list) ~= "table" or type(row) ~= "table" then
        return false
    end
    local removed = false
    for index = #list, 1, -1 do
        if list[index] == row then
            table.remove(list, index)
            removed = true
        end
    end
    return removed
end

function Addon.FindTrackedLootRowMatching(looter, matches)
    if type(Addon.state) ~= "table" or type(looter) ~= "string" or type(matches) ~= "function" then
        return nil
    end
    local function findInLists(lists)
        for listIndex = 1, #lists do
            local list = lists[listIndex]
            if type(list) == "table" then
                for rowIndex = #list, 1, -1 do
                    local row = list[rowIndex]
                    if type(row) == "table" and row.looter == looter and matches(row) then
                        return row
                    end
                end
            end
        end
    end

    local state = Addon.state
    local row = findInLists({ state.allRows, state.currentRows, state.sessionAllRows, state.sessionRows })
    if row then
        return row
    end
    local history = state.history
    if type(history) == "table" then
        for groupIndex = 1, #history do
            local group = history[groupIndex]
            if type(group) == "table" then
                row = findInLists({ group.allRows, group.rows })
                if row then
                    return row
                end
            end
        end
    end
    return nil
end

function Addon.FindTrackedLootRow(looter, itemLink, context)
    if type(itemLink) ~= "string" then
        return nil
    end
    return Addon.FindTrackedLootRowMatching(looter, function(row)
        return row.lootGeneration == context.generation and row.encounterToken == context.encounterToken
            and row.itemLink == itemLink
    end)
end

function Addon.FindTrackedLootRowByItemID(looter, itemID, context)
    do
        local ok, number = pcall(tonumber, itemID)
        if ok then
            itemID = number
        else
            itemID = nil
        end
    end
    if not itemID then
        return nil
    end
    return Addon.FindTrackedLootRowMatching(looter, function(row)
        local rowID
        do
            local ok, number = pcall(tonumber, row.itemID)
            if ok then
                rowID = number
            end
        end
        return row.lootGeneration == context.generation and row.encounterToken == context.encounterToken
            and rowID == itemID
    end)
end

function Addon.UpdateTrackedLootLink(row, itemLink, source)
    if type(row) == "table" and row.lootSource == "bonus_roll" and source ~= "bonus" then
        return false
    end
    if type(row) ~= "table" or type(itemLink) ~= "string" or itemLink == "" or row.itemLink == itemLink then
        return false
    end
    if type(row.itemLink) == "string" and row.itemLink ~= "" then
        -- All sources share longest-wins: a link may only replace the tracked
        -- link when it describes the same item in more detail. Equal-length
        -- duplicates keep the existing link unless the incoming quality color
        -- proves an upgrade (encounter rare vs chat epic for the same drop).
        local oldID = Core.ExtractItemID(row.itemLink)
        local newID = Core.ExtractItemID(itemLink)
        if not newID or newID ~= oldID or #itemLink <= #row.itemLink then
            local oldQuality = Addon.ItemLinkQuality(row.itemLink)
            local newQuality = Addon.ItemLinkQuality(itemLink)
            if newID and newID == oldID and newQuality and oldQuality and newQuality > oldQuality then
                -- Quality upgrade wins despite equal/shorter length; fall through.
            else
                if newID and newID == oldID and #itemLink == #row.itemLink then
                    RecordDiagnostic("duplicate_loot_link_kept", {
                        looter = row.looter,
                        itemLink = itemLink,
                        source = source or "unknown",
                    })
                end
                return false
            end
        end
    end

    row.itemLink = itemLink
    local itemID = Core.ExtractItemID(itemLink)
    if itemID then
        row.itemID = itemID
    end
    Addon.RevalidateTrackedLootMetadata(row)
    return true
end

function Addon.UpgradeTrackedLootToBonus(looter, itemLink, context, source)
    context = type(context) == "table" and context or {}
    if context.lootSource ~= "bonus_roll" then
        return false
    end

    local itemID = Core.ExtractItemID(itemLink)
    local now = context.timestamp or Now()
    if not now then return false end
    -- Delayed source events may update fresh history, but must not rewrite an older run.
    local row = Addon.FindTrackedLootRowMatching(looter, function(candidate)
        return candidate.lootGeneration == context.generation
            and candidate.encounterToken == context.encounterToken
            and type(candidate.timestamp) == "number"
            and now >= candidate.timestamp and now - candidate.timestamp <= ENCOUNTER_LOOT_GRACE
            and (candidate.lootSource ~= "bonus_roll"
                or now - (candidate.bonusConfirmedAt or candidate.timestamp) <= Addon.recentLootDedupeSeconds)
            and (not context.instanceName or candidate.instanceName == context.instanceName)
            and (not context.encounterName or not candidate.encounterName or candidate.encounterName == context.encounterName)
            and (candidate.itemLink == itemLink or (itemID and candidate.itemID == itemID))
    end)
    if not row then
        return false
    end

    local reading = Addon.CaptureReadingPosition()
    Addon.UpdateTrackedLootLink(row, itemLink, source)
    CancelPendingAuto(row)
    row.whisperInFlight = false
    row.whisperToken = nil
    row.whisperIsAuto = nil
    row.bonusConfirmedAt = row.bonusConfirmedAt or now
    -- All event sources share the first confirmation window; repeats must not extend it.
    Addon.RememberLootKeys(looter, itemLink, row.bonusConfirmedAt, context.encounterToken)
    row.lootSource = "bonus_roll"
    row.askable = false
    row.reason = "bonus_roll"
    row.statusKey = "bonus_roll"
    row.statusSeconds = nil
    row.statusText = nil
    Addon.SyncRowAskability(row, false)

    RecordDiagnostic("bonus_loot_upgrade", {
        looter = looter,
        itemLink = itemLink,
        source = source or "unknown",
    })
    Addon.RestoreReadingPosition(reading, false)
    if Addon.contentMode ~= "settings" then Addon.EnterLootMode() end
    SaveDB()
    RefreshRows()
    if not Addon.ScheduleChallengeHistoryFinalizeIfRecent(context.source or source or "bonus_loot_upgrade") then
        Addon.ScheduleRecentEncounterHistoryFinalizeIfRecent(context.source or source or "bonus_loot_upgrade")
    end
    if Core.IsQualityVisible(Addon.state.settings, row) and DoYouNeedItCore.ShouldAutoShowWindow(row, context) then
        CreateUI()
        Addon.frame:Show()
    end
    return true
end

function Addon.UpgradePendingLootToBonus(looter, itemLink, context, source)
    context = type(context) == "table" and context or {}
    if context.lootSource ~= "bonus_roll" or type(Addon.pendingItems) ~= "table" then
        return false
    end

    local bucket = Addon.pendingItems[itemLink]
    local waiters = type(bucket) == "table" and bucket.waiters or nil
    if type(waiters) ~= "table" then
        return false
    end

    local updated = false
    for index = 1, #waiters do
        local waiter = waiters[index]
        if Addon.PendingWaiterMatches(waiter, looter, context) then
            waiter.context.lootSource = "bonus_roll"
            waiter.context.source = waiter.context.source or context.source or source
            updated = true
        end
    end

    if updated then
        RecordDiagnostic("bonus_loot_pending_upgrade", {
            looter = looter,
            itemLink = itemLink,
            source = source or "unknown",
        })
    end
    return updated
end

function Addon.AutoWhisperGap()
    local jitter = 0
    if math and type(math.random) == "function" then
        local ok, value = pcall(math.random)
        if ok and type(value) == "number" and value >= 0 and value < 1 then
            jitter = value * 0.5
        end
    end
    return 1.5 + jitter
end

function Addon.PumpAutoWhisperQueue()
    Addon.autoWhisperPumpScheduled = false
    if Addon.state == nil or Addon.state.settings == nil then
        return
    end
    local now = Now()
    if type(now) ~= "number" then
        if #Addon.autoWhisperQueue == 0 then return end
        -- Fail-closed without trustworthy time: keep the queue untouched and
        -- retry on the pacing gap instead of dispatching blindly.
        Addon.autoWhisperPumpScheduled = true
        C_Timer.After(Addon.AutoWhisperGap(), Addon.PumpAutoWhisperQueue)
        return
    end
    local stalled = false
    local function failStalledWhisper(row)
        -- Backstop for sends whose zero-delay chat callback never ran: free
        -- the row as a retryable failure instead of wedging the pacing cap,
        -- and defuse its pending auto so the pump cannot redispatch it.
        -- 10s is an order of magnitude past the normal same-tick resolve.
        if type(row) ~= "table" or row.whisperInFlight ~= true then
            return
        end
        local startedAt = row.dispatchStartedAt
        if type(startedAt) ~= "number" or now - startedAt <= 10 then
            return
        end
        row.whisperInFlight = false
        row.whisperToken = nil
        row.whisperIsAuto = nil
        row.dispatchStartedAt = nil
        row.pendingAutoWhisper = false
        row.autoToken = nil
        row.statusKey = "whisper_failed"
        row.statusSeconds = nil
        row.statusText = nil
        row.whisperRetryable = true
        RecordDiagnostic("whisper_stalled", {
            looter = row.looter,
            itemLink = row.itemLink,
        })
        stalled = true
    end
    local function sweepStalledWhispers(list)
        if type(list) ~= "table" then
            return
        end
        for index = 1, #list do
            failStalledWhisper(list[index])
        end
    end
    sweepStalledWhispers(Addon.autoWhisperQueue)
    sweepStalledWhispers(Addon.state.currentRows)
    sweepStalledWhispers(Addon.state.allRows)
    sweepStalledWhispers(Addon.state.sessionRows)
    sweepStalledWhispers(Addon.state.sessionAllRows)
    if stalled then
        SaveDB()
        RefreshRows()
    end
    -- Cap in-flight sends at one: a queued row waits while ANY active send
    -- (automatic or manual Ask) has not resolved yet.
    for index = 1, #Addon.autoWhisperQueue do
        local queued = Addon.autoWhisperQueue[index]
        if type(queued) == "table" and queued.whisperInFlight == true then
            Addon.autoWhisperPumpScheduled = true
            C_Timer.After(Addon.AutoWhisperGap(), Addon.PumpAutoWhisperQueue)
            return
        end
    end
    while #Addon.autoWhisperQueue > 0 do
        local row = table.remove(Addon.autoWhisperQueue, 1)
        if type(row) == "table" and row.pendingAutoWhisper == true and row.autoToken ~= nil
            and IsRowStillTracked(row) and Addon.state.settings.autoWhisper == true
            and row.unsafe ~= true and row.askable ~= false and not Core.IsHiddenLootRow(row)
            and Core.IsQualityVisible(Addon.state.settings, row) then
            if row.autoDelayReady ~= true then
                table.insert(Addon.autoWhisperQueue, 1, row)
                break
            end
            -- An unresolved name is not evidence of departure. Keep the due
            -- row queued, then park after bounded retries until a fresh roster
            -- snapshot becomes complete.
            if Addon.autoWhisperRosterToken ~= row.autoToken then
                Addon.autoWhisperRosterToken = row.autoToken
                Addon.autoWhisperRosterRetries = nil
            end
            Addon.autoWhisperRosterParked = false
            local _, rosterReady = BuildRoster()
            if rosterReady == false then
                table.insert(Addon.autoWhisperQueue, 1, row)
                Addon.autoWhisperRosterParked = true
                local retries = Addon.autoWhisperRosterRetries or 0
                if retries < 6 then
                    Addon.autoWhisperRosterRetries = retries + 1
                    Addon.autoWhisperPumpScheduled = true
                    C_Timer.After(Addon.AutoWhisperGap(), Addon.PumpAutoWhisperQueue)
                end
                return
            end
            Addon.autoWhisperRosterRetries = nil
            Addon.autoWhisperRosterToken = nil
            local last = Addon.lastDispatchAt
            if type(last) == "number" and now - last < 1.5 then
                table.insert(Addon.autoWhisperQueue, 1, row)
                Addon.autoWhisperPumpScheduled = true
                C_Timer.After((last + 1.5 - now) + (Addon.AutoWhisperGap() - 1.5), Addon.PumpAutoWhisperQueue)
                return
            end
            SendWhisper(row, true)
            break
        end
    end
    if #Addon.autoWhisperQueue > 0 and not Addon.autoWhisperPumpScheduled then
        Addon.autoWhisperPumpScheduled = true
        C_Timer.After(Addon.AutoWhisperGap(), Addon.PumpAutoWhisperQueue)
    end
end

local function ScheduleAutoWhisper(row)
    local decision = Core.GetAutoWhisperDecision(Addon.state.settings, row)
    if not decision.shouldSchedule then
        return
    end

    local token = {}
    row.pendingAutoWhisper = true
    row.autoToken = token
    row.autoDelayReady = false
    row.statusKey = "auto_pending"
    row.statusSeconds = decision.delay
    row.statusText = nil
    RefreshRows()

    -- Each drop waits its own configured delay before FIFO pacing can send it.
    Addon.autoWhisperQueue[#Addon.autoWhisperQueue + 1] = row
    local ownsPump = not Addon.autoWhisperPumpScheduled
    if ownsPump then
        Addon.autoWhisperPumpScheduled = true
    end
    C_Timer.After(decision.delay, function()
        if row.autoToken == token and row.pendingAutoWhisper == true then
            row.autoDelayReady = true
        end
        if ownsPump or not Addon.autoWhisperPumpScheduled then
            Addon.PumpAutoWhisperQueue()
        end
    end)
end

function Addon.AddRowToListOnce(list, row, chronological)
    if type(list) ~= "table" or type(row) ~= "table" or IsRowInList(list, row) then
        return false
    end
    if chronological then Core.InsertRowChronologically(list, row)
    else list[#list + 1] = row end
    return true
end

function Addon.SyncRowAskability(row, askable)
    row.askable = askable == true
    local state = Addon.state
    local function sync(allRows, rows, limit)
        if row.askable and IsRowInList(allRows, row) then
            Addon.AddRowToListOnce(rows, row, true)
            while type(limit) == "number" and #rows > limit do table.remove(rows, 1) end
        elseif not row.askable then
            Addon.RemoveRowFromList(rows, row)
        end
    end
    sync(state.allRows, state.currentRows)
    sync(state.sessionAllRows, state.sessionRows, state.settings.maxSessionRows)
    for _, group in ipairs(state.history or {}) do
        if type(group) == "table" then sync(group.allRows, group.rows) end
    end
end

function Addon.RevalidateTrackedLootMetadata(row)
    CancelPendingAuto(row, true)
    Addon.SyncRowAskability(row, false)
    row.itemLevel = nil
    row.playerCanEquip = nil
    row.tradeStatusKey = "trade_unknown"
    row.reason = "not_askable"
    row.statusKey = "not_askable"
    row.statusSeconds = nil
    row.statusText = nil
    row.inspectPending = false
    row.inspectToken = nil
    row.inspectRetryCount = nil
    Addon.combatInspectRows[row] = nil
    local token, generation, itemLink = {}, Addon.lootGeneration, row.itemLink
    row.metadataToken = token
    local attempts = 0
    local function refresh()
        if row.metadataToken ~= token or Addon.lootGeneration ~= generation
            or row.itemLink ~= itemLink or not IsRowStillTracked(row) then return end
        local metadata = ReadItemMetadata(itemLink)
        if not metadata then
            attempts = attempts + 1
            if attempts <= MAX_ITEM_RETRIES then
                C_Timer.After(ITEM_RETRY_DELAY, refresh)
            else
                row.metadataToken = nil
            end
            return
        end
        row.metadataToken = nil
        metadata.lootSource = row.lootSource
        local classification = Core.ClassifyTradeCandidate(metadata, row.looter, SafePlayerName(), Core.TrackingSettings(Addon.state.settings))
        if row.unsafe or row.isSelfLoot then
            classification = { visible = false, reason = row.isSelfLoot and "self_loot" or "looter_unresolved" }
        end
        row.quality = metadata.quality
        row.itemLevel = Addon.ReadItemLevel(itemLink)
        row.equipLoc = metadata.equipLoc
        row.playerCanEquip = metadata.playerCanEquip
        row.isAccountBound = metadata.isAccountBound
        row.isAccountBoundUntilEquipped = metadata.isAccountBoundUntilEquipped
        row.tradeStatusKey = Core.ResolveTradeStatus(metadata)
        row.reason = classification.visible and "trade_candidate" or classification.reason
        row.statusKey = classification.visible and "candidate" or classification.reason
        if row.autoWhispered then row.statusKey = "auto_sent"
        elseif row.manualWhispered then row.statusKey = "sent" end
        Addon.SyncRowAskability(row, classification.visible)
        if not row.unsafe and not row.isSelfLoot then RequestInspectForRow(row) end
        if row.askable and row.autoWhisperEligible then ScheduleAutoWhisper(row) end
        SaveDB()
        RefreshRows()
    end
    -- A detailed chat link can change bonus levels even when the base item is cached.
    refresh()
end

function Addon.PromotePersonalLootRowFromEquipped(row, equippedLinks)
    -- Forever does not establish Retail's personal-loot item-level trade rule.
    if Core.flavor == "forever" then return false end
    if type(row) ~= "table"
        or row.askable == true
        or row.reason ~= "bind_on_pickup"
        or row.playerCanEquip ~= true
        or row.unsafe == true
    then
        return false
    end

    local slotNames = EQUIP_LOC_SLOTS[row.equipLoc]
    local requiredSlotCount = type(slotNames) == "table" and #slotNames or 1
    local equippedItemLevels = Addon.ReadEquippedItemLevels(equippedLinks)
    if Core.IsLikelyTradeableFromItemLevels(row.itemLevel, equippedItemLevels, requiredSlotCount) ~= true then
        return false
    end

    row.askable = true
    row.reason = "trade_candidate"
    row.statusKey = "candidate"
    row.statusText = nil
    row.tradeStatusKey = "trade_likely"

    Addon.SyncRowAskability(row, true)

    RecordDiagnostic("trade_likely_item_level", {
        looter = row.looter,
        equipLoc = row.equipLoc,
        itemLink = row.itemLink,
    })
    if row.autoWhisperEligible == true then
        ScheduleAutoWhisper(row)
    end
    return true
end

local function CompleteInspectRow(row, equippedText, equippedLinks)
    if not row then
        return
    end
    Addon.combatInspectRows[row] = nil
    row.equippedText = equippedText
    row.inspectPending = false
    row.inspectToken = nil
    if not row.itemLevel then row.itemLevel = Addon.ReadItemLevel(row.itemLink) end
    Addon.PromotePersonalLootRowFromEquipped(row, equippedLinks)
    if Core.flavor ~= "forever" and row.reason == "bind_on_pickup" and row.playerCanEquip == true and not row.unsafe then
        local slots = EQUIP_LOC_SLOTS[row.equipLoc]
        local requiredCount = type(slots) == "table" and #slots or 1
        local levels = Addon.ReadEquippedItemLevels(equippedLinks)
        if not row.itemLevel or #levels < requiredCount then
            -- Links can arrive before item levels or the second ring/trinket slot.
            -- Keep the same retry budget until the comparison is complete.
            ScheduleInspectRetry(row, "comparison_pending")
            return
        end
    end
    row.inspectRetryCount = nil
    RecordDiagnostic("inspect_ready", {
        looter = row.looter,
        equipLoc = row.equipLoc,
    })
end

local function FailInspectRow(row, reason)
    if not row then
        return
    end
    Addon.combatInspectRows[row] = nil
    row.inspectPending = false
    row.inspectToken = nil
    if IsCachedEquippedText(row.equippedText) then
        -- Keep the pre-scan fallback visible when live inspect fails.
    elseif row.equippedText == EQUIPPED_PENDING or row.equippedText == UNKNOWN_EQUIPPED then
        row.equippedText = EQUIPPED_UNAVAILABLE
    end
    RecordDiagnostic("inspect_failed", {
        reason = reason or "unknown",
        looter = row.looter,
        equipLoc = row.equipLoc,
        attempt = row.inspectRetryCount or 0,
    })
end

ScheduleInspectRetry = function(row, reason)
    if not row then
        return false
    end

    if not IsRowStillTracked(row) then
        Addon.combatInspectRows[row] = nil
        row.inspectPending = false
        row.inspectToken = nil
        return false
    end

    row.inspectPending = false
    if InCombatLockdown and InCombatLockdown() then
        -- Combat duration is not an inspection failure and must not spend retries.
        row.inspectToken = nil
        Addon.combatInspectRows[row] = true
        if row.equippedText == UNKNOWN_EQUIPPED or row.equippedText == EQUIPPED_UNAVAILABLE then
            row.equippedText = EQUIPPED_PENDING
        end
        return true
    end
    Addon.combatInspectRows[row] = nil
    local attempt = (row.inspectRetryCount or 0) + 1
    row.inspectRetryCount = attempt
    if attempt > MAX_INSPECT_RETRIES then
        FailInspectRow(row, reason or "retry_limit")
        SaveDB()
        RefreshRows()
        return false
    end

    if row.equippedText == UNKNOWN_EQUIPPED or row.equippedText == EQUIPPED_UNAVAILABLE then
        row.equippedText = EQUIPPED_PENDING
    end
    local token = {}
    row.inspectToken = token
    RecordDiagnostic("inspect_retry", {
        reason = reason or "unknown",
        looter = row.looter,
        equipLoc = row.equipLoc,
        attempt = attempt,
    })
    SaveDB()
    RefreshRows()

    local generation = Addon.inspectGeneration or 0
    C_Timer.After(INSPECT_RETRY_DELAY, function()
        if row.inspectToken ~= token or generation ~= (Addon.inspectGeneration or 0) or not IsRowStillTracked(row) then
            return
        end
        row.inspectToken = nil
        RequestInspectForRow(row)
        SaveDB()
        RefreshRows()
    end)
    return true
end

local function ClearOwnedInspectState()
    if ClearInspectPlayer then
        SafeCall(ClearInspectPlayer)
    end
end

local function AppendInspectRow(request, row)
    if type(request) ~= "table" or type(row) ~= "table" then
        return
    end
    request.rows = type(request.rows) == "table" and request.rows or {}
    for index = 1, #request.rows do
        if request.rows[index] == row then
            return
        end
    end
    request.rows[#request.rows + 1] = row
end

local function MoveQueuedInspectRequestToFront(request)
    if type(request) ~= "table" or request == Addon.inspectActive then
        return
    end
    for index = 1, #Addon.inspectQueue do
        if Addon.inspectQueue[index] == request then
            table.remove(Addon.inspectQueue, index)
            table.insert(Addon.inspectQueue, 1, request)
            return
        end
    end
end

QueueInspectRequest = function(guid, unit, payload, preferFront)
    if type(guid) ~= "string" or guid == "" or type(unit) ~= "string" or unit == "" then
        return nil
    end
    payload = type(payload) == "table" and payload or {}

    local request = Addon.inspectByGuid[guid]
    if not request then
        request = {
            guid = guid,
            unit = unit,
            rows = {},
        }
        Addon.inspectByGuid[guid] = request
        if preferFront then
            table.insert(Addon.inspectQueue, 1, request)
        else
            Addon.inspectQueue[#Addon.inspectQueue + 1] = request
        end
    elseif preferFront then
        MoveQueuedInspectRequestToFront(request)
    end

    if payload.scan then
        request.scan = request.scan or payload.scan
    end
    if payload.row then
        AppendInspectRow(request, payload.row)
    end
    if type(payload.rows) == "table" then
        for index = 1, #payload.rows do
            AppendInspectRow(request, payload.rows[index])
        end
    end
    return request
end

local function FinishInspectRequestRows(request, reason)
    local rows = type(request.rows) == "table" and request.rows or {}
    for index = 1, #rows do
        local row = rows[index]
        if type(row) == "table" and row.inspectPending == true then
            row.inspectPending = false
            row.inspectToken = nil
            if IsRowStillTracked(row) then
                ScheduleInspectRetry(row, reason)
            end
        end
    end
end

local function FinishInspectRequest(request, reason, clearOwned)
    if type(request) ~= "table" then
        return
    end
    if Addon.inspectActive == request then
        Addon.inspectActive = nil
    end
    Addon.inspectByGuid[request.guid] = nil
    if clearOwned then
        ClearOwnedInspectState()
    end
    FinishInspectRequestRows(request, reason)
    if request.scan then
        RequeueEquipmentScan(request.scan, reason)
    end
    SaveDB()
    RefreshRows()
    StartNextInspectRequest()
end

CancelActiveInspectRequest = function(reason, requeueScan)
    local request = Addon.inspectActive
    if not request then
        return false
    end
    Addon.inspectActive = nil
    Addon.inspectByGuid[request.guid] = nil
    if request.scan then
        RecordDiagnostic("scan_cancelled", {
            reason = reason or "unknown",
            looter = request.scan.name,
            attempt = request.scan.attempt or 0,
        })
        if requeueScan then
            table.insert(Addon.equipmentScanQueue, 1, request.scan)
            ScheduleEquipmentScan(EQUIPMENT_SCAN_DELAY)
        end
    end
    ClearOwnedInspectState()
    StartNextInspectRequest()
    return true
end

local function ClearInspectWorkRows()
    Addon.ForEachTrackedLootRow(function(row)
        row.inspectPending = false
        row.inspectToken = nil
        row.inspectRetryCount = nil
        row.rangeParked = nil
        if row.equippedText == EQUIPPED_PENDING then
            row.equippedText = UNKNOWN_EQUIPPED
        end
    end)
end

local function CancelAllInspectWork()
    Addon.inspectGeneration = (Addon.inspectGeneration or 0) + 1
    Addon.combatInspectRows = {}
    Addon.combatInspectResumeToken = nil
    local hadActive = Addon.inspectActive ~= nil
    Addon.inspectActive = nil
    Addon.inspectQueue = {}
    Addon.inspectByGuid = {}
    Addon.equipmentScanQueue = {}
    Addon.equipmentScanScheduled = false
    ClearInspectWorkRows()
    if hadActive then
        ClearOwnedInspectState()
    end
end

StartNextInspectRequest = function()
    if Addon.inspectActive then
        return
    end

    local request = table.remove(Addon.inspectQueue, 1)
    if not request then
        return
    end
    local unit = ResolveInspectRequestUnit(request)
    if not unit then
        FinishInspectRequest(request, "guid_mismatch", false)
        return
    end
    if not CanInspectClean(unit) then
        FinishInspectRequest(request, "inspect_blocked", false)
        return
    end
    if CanInspectRangeClean(unit) == false then
        -- Out of range spends no retries: rotate to the back, resume later,
        -- and fail over to the normal retry path after repeated passes.
        request.rangePasses = (request.rangePasses or 0) + 1
        if request.rangePasses > MAX_INSPECT_RETRIES then
            request.rangePasses = nil
            local parkedRows = type(request.rows) == "table" and request.rows or {}
            for index = 1, #parkedRows do
                local parkedRow = parkedRows[index]
                if type(parkedRow) == "table" and IsRowStillTracked(parkedRow) then
                    parkedRow.rangeParked = true
                    parkedRow.equippedText = EQUIPPED_PENDING
                end
            end
            if Addon.inspectActive == request then
                Addon.inspectActive = nil
            end
            if request.guid and Addon.inspectByGuid[request.guid] == request then
                Addon.inspectByGuid[request.guid] = nil
            end
            if request.scan then
                RequeueEquipmentScan(request.scan, "out_of_range")
            end
            SaveDB()
            RefreshRows()
            StartNextInspectRequest()
            return
        end
        Addon.inspectQueue[#Addon.inspectQueue + 1] = request
        Addon.inspectByGuid[request.guid] = request
        local deferredRows = type(request.rows) == "table" and request.rows or {}
        for index = 1, #deferredRows do
            local deferredRow = deferredRows[index]
            if type(deferredRow) == "table" and IsRowStillTracked(deferredRow)
                and (deferredRow.equippedText == UNKNOWN_EQUIPPED or deferredRow.equippedText == EQUIPPED_UNAVAILABLE) then
                deferredRow.equippedText = EQUIPPED_PENDING
            end
        end
        RecordDiagnostic("inspect_out_of_range", {
            looter = #deferredRows > 0 and deferredRows[1].looter or request.scan and request.scan.name,
            passes = request.rangePasses,
        })
        local rangeGeneration = Addon.inspectGeneration or 0
        C_Timer.After(INSPECT_RETRY_DELAY * 3, function()
            if rangeGeneration ~= (Addon.inspectGeneration or 0) then return end
            StartNextInspectRequest()
        end)
        SaveDB()
        RefreshRows()
        return
    end
    request.rangePasses = nil

    local rows = type(request.rows) == "table" and request.rows or {}
    request.token = {}
    request.notified = true
    request.unit = unit
    Addon.inspectActive = request
    Addon.inspectByGuid[request.guid] = request

    if request.scan then
        RecordDiagnostic("scan_requested", {
            reason = request.scan.source or "scan",
            looter = request.scan.name,
            attempt = request.scan.attempt or 0,
        })
    end
    if #rows > 0 then
        RecordDiagnostic("inspect_requested", {
            looter = rows[1].looter,
            equipLoc = rows[1].equipLoc,
            count = #rows,
            attempt = rows[1].inspectRetryCount or 0,
        })
    end
    SafeCall(NotifyInspect, unit)

    local token = request.token
    local timeout = #rows > 0 and INSPECT_RETRY_DELAY or EQUIPMENT_SCAN_TIMEOUT
    local generation = Addon.inspectGeneration or 0
    C_Timer.After(timeout, function()
        if Addon.inspectActive ~= request or request.token ~= token or generation ~= (Addon.inspectGeneration or 0) then
            return
        end
        FinishInspectRequest(request, "inspect_timeout", true)
    end)
end

CompleteActiveInspectRequest = function(guid)
    -- WHY this completion path intentionally runs even in combat while the
    -- request path parks: every read here is secret-safe (GUID/unit/links
    -- resolve through SafeCall plus Clean* adapters, never raw comparisons),
    -- and the only protected effect downstream (auto-whisper chat) always
    -- goes through a deferred C_Timer.After(0) clean-stack send per the API
    -- contract. Rows that still lack links re-park via ScheduleInspectRetry
    -- into combatInspectRows, so completing changes no combat behavior.
    local request = Addon.inspectActive
    if not request or request.guid ~= guid then
        return false
    end

    Addon.inspectActive = nil
    Addon.inspectByGuid[request.guid] = nil
    local requestUnit = ResolveInspectRequestUnit(request)

    if request.scan then
        if requestUnit and CaptureEquipmentForUnit(requestUnit, request.scan.source or "scan") then
            ScheduleEquipmentScan(EQUIPMENT_SCAN_DELAY)
        else
            RequeueEquipmentScan(request.scan, requestUnit and "links_missing" or "guid_mismatch")
        end
    end

    local rows = type(request.rows) == "table" and request.rows or {}
    for index = 1, #rows do
        local row = rows[index]
        if type(row) == "table" and row.inspectPending == true then
            row.inspectPending = false
            row.inspectToken = nil
            if IsRowStillTracked(row) then
                local unit = ResolveRowUnitForRequest(request, row) or requestUnit
                if unit then
                    CaptureEquipmentForUnit(unit, "loot_ready")
                    local equippedLinks = ReadEquippedLinks(unit, row.equipLoc)
                    local equippedText = FormatEquippedLinks("Equipped: ", equippedLinks)
                    if equippedText ~= UNKNOWN_EQUIPPED then
                        CompleteInspectRow(row, equippedText, equippedLinks)
                    else
                        ScheduleInspectRetry(row, "links_missing")
                    end
                else
                    ScheduleInspectRetry(row, "unit_missing")
                end
            end
        end
    end

    ClearOwnedInspectState()
    SaveDB()
    RefreshRows()
    StartNextInspectRequest()
    return true
end

RequestInspectForRow = function(row)
    if type(row) == "table" then
        row.rangeParked = nil
        Addon.combatInspectRows[row] = nil
    end
    if not IsRowStillTracked(row) then
        if type(row) == "table" then
            row.inspectPending = false
            row.inspectToken = nil
        end
        return
    end

    local unit = ResolveUnitForName(row.looter)
    if not unit then
        ScheduleInspectRetry(row, "unit_missing")
        return
    end
    if not CanInspectClean(unit) then
        ScheduleInspectRetry(row, InCombatLockdown and InCombatLockdown() and "combat_lockdown" or "inspect_blocked")
        return
    end

    local guid = SafeUnitGUID(unit)
    if not guid then
        ScheduleInspectRetry(row, "guid_missing")
        return
    end

    local active = Addon.inspectActive
    local activeRows = active and type(active.rows) == "table" and active.rows or nil
    if active and active.guid ~= guid and active.scan and (type(activeRows) ~= "table" or #activeRows == 0) then
        CancelActiveInspectRequest("loot_inspect", true)
        active = Addon.inspectActive
    end

    if not active then
        local equippedLinks = ReadEquippedLinks(unit, row.equipLoc)
        local equippedText = FormatEquippedLinks("Equipped: ", equippedLinks)
        if equippedText ~= UNKNOWN_EQUIPPED then
            CaptureEquipmentForUnit(unit, "loot_live")
            CompleteInspectRow(row, equippedText, equippedLinks)
            return
        end
    end

    if not IsCachedEquippedText(row.equippedText) then
        row.equippedText = EQUIPPED_PENDING
    end
    row.inspectPending = true
    row.inspectToken = nil
    QueueInspectRequest(guid, unit, { row = row }, true)
    StartNextInspectRequest()
end

Addon.ResumeInspectWorkAfterCombat = function(retries)
    if InCombatLockdown and InCombatLockdown() then
        if retries > 0 and not Addon.combatInspectResumeToken
            and (next(Addon.combatInspectRows) or #Addon.equipmentScanQueue > 0) then
            local token = {}
            local generation = Addon.inspectGeneration
            Addon.combatInspectResumeToken = token
            -- The regen event may precede the API flip. Both queues share one budget.
            C_Timer.After(0.25, function()
                if Addon.combatInspectResumeToken ~= token
                    or Addon.inspectGeneration ~= generation then return end
                Addon.combatInspectResumeToken = nil
                Addon.ResumeInspectWorkAfterCombat(retries - 1)
            end)
        end
        return
    end
    Addon.combatInspectResumeToken = nil
    local rows = Addon.combatInspectRows
    Addon.combatInspectRows = {}
    for row in pairs(rows) do RequestInspectForRow(row) end
    StartNextInspectRequest()
    StartEquipmentScan()
    if next(rows) then
        SaveDB()
        RefreshRows()
    end
end

function Addon.ScheduleWarbandRecheck(row, metadata)
    -- WHY: ReadAccountBinding runs only at intake, but warband-until-equipped
    -- flags can resolve a moment later while bindType 2/3 still reports BoE.
    -- A single bounded recheck hides a row that confirms as warband-bound
    -- without deleting its history; anything else leaves the row untouched.
    if type(row) ~= "table" or type(metadata) ~= "table" then
        return
    end
    if metadata.bindType ~= Core.BIND_ON_EQUIP and metadata.bindType ~= Core.BIND_ON_USE then
        return
    end
    if metadata.isAccountBound == true or metadata.isAccountBoundUntilEquipped == true then
        return
    end
    if row.tradeStatusKey ~= "trade_likely" then
        return
    end
    local token = {}
    row.warbandRecheckToken = token
    local generation = Addon.lootGeneration or 0
    local itemLink = row.itemLink
    -- One bounded recheck inside the 1-2s binding-resolution window.
    C_Timer.After(Addon.warbandRecheckDelay, function()
        if row.warbandRecheckToken ~= token then
            return
        end
        row.warbandRecheckToken = nil
        if generation ~= (Addon.lootGeneration or 0) then
            return
        end
        if row.itemLink ~= itemLink or not IsRowStillTracked(row) then
            return
        end
        -- WHY: IsRowStillTracked includes finalized history groups, but the
        -- recheck must never mutate history: only live current/session rows
        -- may be hidden; history rows keep their stored verdict.
        if type(Addon.state) ~= "table"
            or not (IsRowInList(Addon.state.currentRows, row)
                or IsRowInList(Addon.state.allRows, row)
                or IsRowInList(Addon.state.sessionRows, row)
                or IsRowInList(Addon.state.sessionAllRows, row)) then
            return
        end
        if row.manualWhispered == true or row.autoWhispered == true then
            return
        end
        local bound, untilEquip = ReadAccountBinding(itemLink)
        if bound ~= true and untilEquip ~= true then
            return
        end
        CancelPendingAuto(row, true)
        row.isAccountBound = bound == true
        row.isAccountBoundUntilEquipped = untilEquip == true
        row.tradeStatusKey = "trade_no"
        row.reason = "warband_bound"
        row.statusKey = "warband_bound"
        Addon.SyncRowAskability(row, false)
        RecordDiagnostic("warband_recheck_hidden", {
            looter = row.looter,
            itemLink = itemLink,
        })
        SaveDB()
        RefreshRows()
    end)
end

local function AddTradeCandidate(looter, itemLink, metadata, context)
    context = type(context) == "table" and context or BuildDropContext(false)
    local playerName = SafePlayerName()
    metadata.lootSource = context.lootSource
    local gearClassification = DoYouNeedItCore.ClassifyGearLoot(metadata, looter, Core.TrackingSettings(Addon.state.settings))
    if not gearClassification.visible then
        RecordDiagnostic("filtered", {
            reason = gearClassification.reason,
            looter = looter,
            itemLink = itemLink,
            equipLoc = metadata and metadata.equipLoc,
            classID = metadata and metadata.classID,
            quality = metadata and metadata.quality,
            bindType = metadata and metadata.bindType,
            playerCanEquip = metadata and metadata.playerCanEquip,
            lootSource = context.lootSource,
        })
        return false, gearClassification.reason
    end

    local classification
    if context.unsafe == true then
        classification = { visible = false, reason = context.unsafeReason or "looter_unresolved" }
    elseif context.isSelfLoot == true then
        classification = { visible = false, reason = "self_loot" }
    else
        classification = DoYouNeedItCore.ClassifyTradeCandidate(metadata, looter, playerName, Core.TrackingSettings(Addon.state.settings))
    end
    local askable = classification.visible == true
    if not askable then
        RecordDiagnostic("all_gear_only", {
            reason = classification.reason,
            looter = looter,
            itemLink = itemLink,
            equipLoc = metadata and metadata.equipLoc,
            classID = metadata and metadata.classID,
            quality = metadata and metadata.quality,
            bindType = metadata and metadata.bindType,
            playerCanEquip = metadata and metadata.playerCanEquip,
            lootSource = context.lootSource,
        })
    end

    local reading = Addon.CaptureReadingPosition()
    local cachedEquippedText = Core.GetCachedEquippedText(Addon.equipmentCache, looter, metadata.equipLoc, Now(), EQUIPMENT_CACHE_MAX_AGE)
    local row = Core.AddVisibleRow(Addon.state, {
        looter = looter,
        classToken = context.classToken or ResolveClassTokenForName(looter),
        itemLink = metadata.link or itemLink,
        equipLoc = metadata.equipLoc,
        itemID = metadata.itemID,
        itemLevel = metadata.itemLevel,
        quality = metadata.quality,
        instanceName = context.instanceName or Addon.currentInstanceName or SafeInstanceName(),
        encounterName = context.encounterName,
        timestamp = context.timestamp or Now(),
        lootSource = context.lootSource,
        reason = askable and "trade candidate" or classification.reason,
        statusKey = askable and "candidate" or (classification.reason or "not_askable"),
        equippedText = cachedEquippedText or UNKNOWN_EQUIPPED,
        tradeStatusKey = Core.ResolveTradeStatus(metadata),
        playerCanEquip = metadata.playerCanEquip,
        isAccountBound = metadata.isAccountBound,
        isAccountBoundUntilEquipped = metadata.isAccountBoundUntilEquipped,
        autoWhisperEligible = context.isGroupInstance == true,
        unsafe = context.unsafe == true,
    }, askable)
    if not row then
        RecordDiagnostic("row_failed", {
            reason = "state_rejected",
            looter = looter,
            itemLink = itemLink,
        })
        return false
    end
    row.lootGeneration = context.generation or Addon.lootGeneration or 0
    row.encounterToken = context.encounterToken
    row.encounterStartedAt = context.encounterStartedAt
    row.encounterOwnerUnknown = context.encounterOwnerUnknown
    if row.lootSource == "bonus_roll" then row.bonusConfirmedAt = row.timestamp end
    row.isSelfLoot = context.isSelfLoot == true

    RecordDiagnostic("row_added", {
        looter = looter,
        itemLink = itemLink,
        equipLoc = metadata.equipLoc,
        itemID = metadata.itemID,
        askable = askable,
        playerCanEquip = metadata.playerCanEquip,
        lootSource = context.lootSource,
    })
    if not row.unsafe and context.isSelfLoot ~= true then
        RequestInspectForRow(row)
    end
    if askable and context.isGroupInstance == true then
        ScheduleAutoWhisper(row)
    end
    Addon.ScheduleWarbandRecheck(row, metadata)
    Addon.demoRows = nil
    Addon.currentHistoryFallbackGroup = nil
    Addon.RestoreReadingPosition(reading, true)
    if Addon.contentMode ~= "settings" then
        Addon.EnterLootMode()
    end
    SaveDB()
    RefreshRows()
    if not Addon.ScheduleChallengeHistoryFinalizeIfRecent(context.source or "post_challenge_loot") then
        Addon.ScheduleRecentEncounterHistoryFinalizeIfRecent(context.source or "post_encounter_loot")
    end
    if Core.IsQualityVisible(Addon.state.settings, row) and DoYouNeedItCore.ShouldAutoShowWindow(row, context) then
        CreateUI()
        Addon.frame:Show()
    end
    return true, askable and "askable" or "all_gear_only"
end

local function AddTestRow()
    -- Keep examples outside live state so they never enter history or chat.
    if Addon.demoRows then
        Addon.demoRows = nil
        local previous = Addon.demoPreviousView or {}
        Addon.selectedView = previous.view or "current"
        Addon.selectedHistoryIndex = nil
        if Addon.selectedView == "history" then
            for index, group in ipairs(Addon.state.history or {}) do
                if group == previous.historyGroup then Addon.selectedHistoryIndex = index; break end
            end
            if not Addon.selectedHistoryIndex then Addon.selectedView = "current" end
        end
        Addon.rowScrollOffset = previous.scrollOffset or 0
        Addon.demoPreviousView = nil
        Addon.EnterLootMode()
        RefreshRows()
        return
    end
    Addon.demoPreviousView = {
        view = Addon.selectedView, scrollOffset = Addon.rowScrollOffset,
        historyGroup = Addon.selectedView == "history" and Addon.state.history[Addon.selectedHistoryIndex] or nil,
    }
    if Core.RefreshForeverDemoNames then Core.RefreshForeverDemoNames() end
    Addon.demoItemLoadPending = Core.flavor == "forever"
    Addon.demoRows = Core.BuildDemoRows(Addon.state.settings, Now())
    Addon.selectedView = "current"
    Addon.selectedHistoryIndex = nil
    Addon.rowScrollOffset = 0
    Addon.EnterLootMode()
    RefreshRows()
    CreateUI()
    Addon.frame:Show()
    if Core.flavor == "forever" then
        local preview = Addon.demoRows
        local remaining = #Core.foreverDemoRequests
        local refreshScheduled = false
        local function refreshPreview()
            if Addon.demoRows ~= preview then return end
            Core.RefreshForeverDemoNames()
            local refreshed = Core.BuildDemoRows(Addon.state.settings, Now())
            for index = #preview, 1, -1 do preview[index] = nil end
            for index, row in ipairs(refreshed) do preview[index] = row end
            Addon.demoItemLoadPending = remaining > 0
            RefreshRows()
        end
        for _, link in ipairs(Core.foreverDemoRequests) do
            RequestItemLoad(link, function()
                if Addon.demoRows ~= preview then return end
                remaining = remaining - 1
                if refreshScheduled then return end
                refreshScheduled = true
                C_Timer.After(0, function()
                    refreshScheduled = false
                    refreshPreview()
                end)
            end)
        end
        C_Timer.After(10, function()
            remaining = 0
            refreshPreview()
        end)
    end
end

local RetryPendingItem

local function FailPendingItem(itemLink, bucket, reason)
    if Addon.pendingItems[itemLink] == bucket then
        Addon.pendingItems[itemLink] = nil
    end
    local waiters = type(bucket) == "table" and type(bucket.waiters) == "table" and bucket.waiters or {}
    for index = 1, #waiters do
        RecordDiagnostic("metadata_failed", {
            reason = reason or "unresolved_item",
            looter = waiters[index].looter,
            itemLink = itemLink,
            attempt = bucket and bucket.attempts or 0,
        })
    end
end

local function ProcessPendingItem(itemLink, bucket)
    bucket = bucket or Addon.pendingItems[itemLink]
    if type(bucket) ~= "table" or Addon.pendingItems[itemLink] ~= bucket then
        return true
    end
    if bucket.generation ~= (Addon.lootGeneration or 0) then
        return true
    end

    local metadata = ReadItemMetadata(itemLink)
    if not metadata then
        return false
    end

    local waiters = Core.DrainPendingItemWaiters(Addon.pendingItems, itemLink, bucket.generation)
    for index = 1, #waiters do
        local waiter = waiters[index]
        if waiter.generation == (Addon.lootGeneration or 0) then
            AddTradeCandidate(waiter.looter, itemLink, metadata, waiter.context)
        end
    end
    return true
end

local function SchedulePendingItemRetry(itemLink, bucket, delay)
    local token = {}
    bucket.retryToken = token
    local generation = bucket.generation
    C_Timer.After(delay or ITEM_RETRY_DELAY, function()
        if Addon.pendingItems[itemLink] ~= bucket or bucket.retryToken ~= token or bucket.generation ~= generation then
            return
        end
        bucket.retryToken = nil
        RetryPendingItem(itemLink)
    end)
end

RetryPendingItem = function(itemLink)
    local bucket = Addon.pendingItems[itemLink]
    if type(bucket) ~= "table" then
        return
    end
    if bucket.generation ~= (Addon.lootGeneration or 0) then
        return
    end
    if ProcessPendingItem(itemLink, bucket) then
        return
    end

    bucket.attempts = (bucket.attempts or 0) + 1
    if bucket.attempts > MAX_ITEM_RETRIES then
        FailPendingItem(itemLink, bucket, "retry_limit")
        return
    end

    if bucket.loadRequested ~= true and RequestItemLoad(itemLink, function()
        local current = Addon.pendingItems[itemLink]
        if type(current) == "table" and current == bucket and not ProcessPendingItem(itemLink, current) then
            SchedulePendingItemRetry(itemLink, current, ITEM_RETRY_DELAY)
        end
    end) then
        bucket.loadRequested = true
        RecordDiagnostic("metadata_requested", {
            itemLink = itemLink,
            itemID = Core.ExtractItemID(itemLink),
            count = #(bucket.waiters or {}),
        })
        SchedulePendingItemRetry(itemLink, bucket, ITEM_RETRY_DELAY * 3)
        return
    end

    SchedulePendingItemRetry(itemLink, bucket, ITEM_RETRY_DELAY)
end

local function RetryItemLater(looter, itemLink, context)
    context = type(context) == "table" and context or BuildDropContext(false)
    local bucket, created = Core.AddPendingItemWaiter(Addon.pendingItems, itemLink, {
        looter = looter,
        context = context,
        generation = context.generation,
    })
    if not bucket then
        return
    end
    if created then
        RetryPendingItem(itemLink)
    end
end

function Addon.PendingWaiterMatches(waiter, looter, context)
    return type(waiter) == "table" and waiter.looter == looter and waiter.generation == context.generation
        and type(waiter.context) == "table" and waiter.context.encounterToken == context.encounterToken
end

local function PendingBucketHasLooter(bucket, looter, context)
    local waiters = type(bucket) == "table" and type(bucket.waiters) == "table" and bucket.waiters or {}
    for index = 1, #waiters do
        local waiter = waiters[index]
        if Addon.PendingWaiterMatches(waiter, looter, context) then
            return true
        end
    end
    return false
end

local function UpdatePendingWaiterContext(bucket, looter, context)
    if type(context) ~= "table" then
        return
    end
    local waiters = type(bucket) == "table" and type(bucket.waiters) == "table" and bucket.waiters or {}
    for index = 1, #waiters do
        local waiter = waiters[index]
        if Addon.PendingWaiterMatches(waiter, looter, context) then
            Core.MergePendingWaiterContext(waiter, context)
        end
    end
end

local function MergeDuplicatePendingLoot(looter, itemLink, context, source)
    if type(Addon.pendingItems) ~= "table" then
        return false
    end
    local itemID = Core.ExtractItemID(itemLink)
    if not itemID then
        return false
    end

    local generation = type(context) == "table" and context.generation or nil
    for pendingLink, bucket in pairs(Addon.pendingItems) do
        if pendingLink ~= itemLink
            and type(bucket) == "table"
            and (generation == nil or bucket.generation == generation)
            and Core.ExtractItemID(bucket.itemLink or pendingLink) == itemID
            and PendingBucketHasLooter(bucket, looter, context)
        then
            if #itemLink <= #(bucket.itemLink or pendingLink) then
                -- Longest-wins for all sources: keep the detailed variant unless
                -- the incoming quality color proves an upgrade (rare encounter
                -- vs epic chat for the same drop).
                local existingQuality = Addon.ItemLinkQuality(bucket.itemLink or pendingLink)
                local incomingQuality = Addon.ItemLinkQuality(itemLink)
                if incomingQuality and existingQuality and incomingQuality > existingQuality then
                    -- Quality upgrade wins; fall through to the split path below.
                else
                    if #itemLink == #(bucket.itemLink or pendingLink) then
                        RecordDiagnostic("pending_duplicate_loot_kept", {
                            looter = looter,
                            itemLink = itemLink,
                            itemID = itemID,
                            source = source or "unknown",
                        })
                    end
                    UpdatePendingWaiterContext(bucket, looter, context)
                    if not ProcessPendingItem(pendingLink, bucket) then
                        SchedulePendingItemRetry(pendingLink, bucket, 0)
                    end
                    return true
                end
            end
            -- A shared generic link can have multiple looters with distinct bonus variants.
            local remaining, target = {}, nil
            for index = 1, #bucket.waiters do
                local waiter = bucket.waiters[index]
                if Addon.PendingWaiterMatches(waiter, looter, context) then
                    target = Core.AddPendingItemWaiter(Addon.pendingItems, itemLink, waiter)
                else
                    remaining[#remaining + 1] = waiter
                end
            end
            bucket.waiters = remaining
            if #remaining == 0 then
                Addon.pendingItems[pendingLink] = nil
            end
            bucket = target
            bucket.retryToken = nil
            UpdatePendingWaiterContext(bucket, looter, context)
            RecordDiagnostic("pending_duplicate_loot", {
                looter = looter,
                itemLink = itemLink,
                itemID = itemID,
                source = source or "unknown",
            })
            if not ProcessPendingItem(itemLink, bucket) then
                SchedulePendingItemRetry(itemLink, bucket, 0)
            end
            return true
        end
    end
    return false
end

function Addon.DrainCompletablePendingLoot()
    -- Finalize paths call this before closing a run: every pending bucket
    -- whose item data resolves now becomes rows; unresolvable buckets keep
    -- their own bounded retries instead of being dropped or duplicated.
    if type(Addon.pendingItems) ~= "table" then
        return
    end
    local links = {}
    for itemLink in pairs(Addon.pendingItems) do
        links[#links + 1] = itemLink
    end
    for index = 1, #links do
        local bucket = Addon.pendingItems[links[index]]
        if type(bucket) == "table" then
            ProcessPendingItem(links[index], bucket)
        end
    end
end

local function InvalidatePendingLoot()
    Addon.lootGeneration = (Addon.lootGeneration or 0) + 1
    Addon.pendingItems = {}
    Addon.recentLootKeys = {}
end

function Addon.HandleResolvedLoot(looter, itemLink, context, source)
    itemLink = ExtractItemLink(itemLink) or CleanString(itemLink)
    if not itemLink then
        RecordDiagnostic("no_item_link", {
            source = source or "unknown",
        })
        return
    end

    if not looter then
        RecordDiagnostic("no_looter", {
            itemLink = itemLink,
            source = source or "unknown",
        })
        return
    end

    if not Addon.roster then
        BuildRoster()
    end
    context = type(context) == "table" and context or BuildDropContext(false)
    if context.unsafe ~= true and type(looter) == "string" and Addon.roster then
        local canonicalLooter = Core.ResolveRosterName(looter, Addon.roster)
        if type(canonicalLooter) == "string" and canonicalLooter ~= "" then
            looter = canonicalLooter
        end
    end

    context.source = source or context.source
    if context.isGroupInstance ~= true then
        RecordDiagnostic("ignored_loot_context", {
            itemLink = itemLink,
            looter = looter,
            source = source or "unknown",
        })
        return
    end

    if context.lootSource == "bonus_roll"
        and (Addon.UpgradeTrackedLootToBonus(looter, itemLink, context, source)
            or Addon.UpgradePendingLootToBonus(looter, itemLink, context, source))
    then
        return
    end

    if context.skipDuplicateLoot ~= true then
        local duplicate, duplicateItemID = Addon.ShouldSkipDuplicateLoot(looter, itemLink, context)
        if duplicate then
            if MergeDuplicatePendingLoot(looter, itemLink, context, source) then
                return
            end
            if context.lootSource == "bonus_roll"
                and (Addon.UpgradeTrackedLootToBonus(looter, itemLink, context, source)
                    or Addon.UpgradePendingLootToBonus(looter, itemLink, context, source))
            then
                return
            end
            local row = Addon.FindTrackedLootRow(looter, itemLink, context)
                or Addon.FindTrackedLootRowByItemID(looter, duplicateItemID, context)
            if not row then
                local function baseName(name)
                    return type(name) == "string" and name:match("^([^-]+)") or nil
                end
                local function lootersCanonicallyEqual(left, right)
                    if left == right then
                        return true
                    end
                    if Addon.roster then
                        local leftCanonical = Core.ResolveRosterName(left, Addon.roster)
                        local rightCanonical = Core.ResolveRosterName(right, Addon.roster)
                        if leftCanonical and leftCanonical == right then
                            return true
                        end
                        if rightCanonical and rightCanonical == left then
                            return true
                        end
                        if leftCanonical and rightCanonical and leftCanonical == rightCanonical then
                            return true
                        end
                    end
                    local leftBase = baseName(left)
                    local rightBase = baseName(right)
                    return leftBase ~= nil and leftBase == rightBase
                end
                local function findLegacyRow()
                    if type(Addon.state) ~= "table" then
                        return nil
                    end
                    local lists = { Addon.state.allRows, Addon.state.currentRows, Addon.state.sessionAllRows, Addon.state.sessionRows }
                    for listIndex = 1, #lists do
                        local list = lists[listIndex]
                        if type(list) == "table" then
                            for rowIndex = #list, 1, -1 do
                                local candidate = list[rowIndex]
                                if type(candidate) == "table" then
                                    local candidateItemID = candidate.itemID or Core.ExtractItemID(candidate.itemLink)
                                    if candidateItemID and candidateItemID == duplicateItemID and candidate.timestamp == context.timestamp
                                        and candidate.lootGeneration == context.generation and candidate.encounterToken == context.encounterToken
                                        and lootersCanonicallyEqual(candidate.looter, looter) then
                                        return candidate
                                    end
                                end
                            end
                        end
                    end
                    return nil
                end
                local legacyRow = findLegacyRow()
                if legacyRow then
                    legacyRow.looter = looter
                    row = legacyRow
                end
            end
            if Addon.UpdateTrackedLootLink(row, itemLink, source) then
                RecordDiagnostic("duplicate_loot_link_updated", {
                    looter = looter,
                    itemLink = itemLink,
                    itemID = duplicateItemID,
                    source = source or "unknown",
                })
                SaveDB()
                RefreshRows()
                local recheckMetadata = ReadItemMetadata(itemLink)
                if recheckMetadata then
                    Addon.ScheduleWarbandRecheck(row, recheckMetadata)
                end
            end
            RecordDiagnostic("duplicate_loot", {
                looter = looter,
                itemLink = itemLink,
                source = source or "unknown",
            })
            return
        end
    end

    if context.skipDuplicateLoot ~= true and MergeDuplicatePendingLoot(looter, itemLink, context, source) then
        return
    end

    local metadata = ReadItemMetadata(itemLink)
    if not metadata then
        RecordDiagnostic("metadata_pending", {
            looter = looter,
            itemLink = itemLink,
            source = source or "unknown",
        })
        RetryItemLater(looter, itemLink, context)
        return
    end

    AddTradeCandidate(looter, itemLink, metadata, context)
end

local function HandleLootMessage(message, ...)
    RecordDiagnostic("loot_event", {
        message = CleanString(message),
        source = "chat",
    })

    local itemLink = ExtractItemLink(message)
    local looter, unsafe, unsafeReason, lootSource, isSelfLoot = FindLooterFromMessage(message, ...)
    local context = BuildDropContext(unsafe, unsafeReason)
    context.lootSource = lootSource
    context.isSelfLoot = isSelfLoot == true
    context.skipDuplicateLoot = unsafeReason == "ambiguous_looter"
    Addon.HandleResolvedLoot(looter, itemLink, context, "chat")
end

function Addon.HandleEncounterLootReceived(encounterID, itemID, itemLink, quantity, playerName, classFileName)
    RecordDiagnostic("loot_event", {
        source = "encounter",
        itemID = CleanNumber(itemID),
        looter = CleanString(playerName),
        classToken = CleanString(classFileName),
    })

    local looter, unsafeReason = Addon.ResolveEncounterLootLooter(playerName, classFileName)
    local context = BuildDropContext(unsafeReason ~= nil, unsafeReason, CleanNumber(encounterID))
    context.classToken = CleanString(classFileName)
    -- Mirror the chat path: encounter loot can be our own (bonus/personal),
    -- and revalidation checks row.isSelfLoot before reopening Ask.
    local selfName = SafePlayerName()
    context.isSelfLoot = type(looter) == "string" and type(selfName) == "string" and looter == selfName
    if unsafeReason == "ambiguous_looter" then
        context.skipDuplicateLoot = true
    end
    Addon.HandleResolvedLoot(looter, itemLink, context, "encounter")
end

function Addon.CompleteCurrentGroup(encounterName)
    if not Addon.HasCurrentLootRows() then
        return
    end
    local reading = Addon.CaptureReadingPosition()
    encounterName = encounterName or Addon.currentEncounterName or Core.FirstRowEncounterName(Addon.state.currentRows)
        or Core.FirstRowEncounterName(Addon.state.allRows)
    local encounterToken, encounterStartedAt = Addon.currentEncounterToken, Addon.currentEncounterStartedAt
    if encounterName and encounterName == Addon.recentEncounterName and encounterName ~= Addon.currentEncounterName then
        encounterToken, encounterStartedAt = Addon.recentEncounterToken, Addon.recentEncounterStartedAt
    end
    Addon.currentHistoryFallbackGroup = Core.CompleteCurrentGroup(Addon.state, {
        instanceName = Addon.currentInstanceName or SafeInstanceName(),
        encounterName = encounterName,
        locale = ActiveLocale(),
        encounterToken = encounterToken,
        encounterStartedAt = encounterStartedAt,
        startedAt = encounterStartedAt,
        endedAt = Now(),
        mergeWindow = ENCOUNTER_LOOT_GRACE,
    })
    Addon.RestoreReadingPosition(reading, false)
    Addon.challengeFinalizeToken = nil
    Addon.recentEncounterFinalizeToken = nil
    if Addon.contentMode ~= "settings" then
        Addon.EnterLootMode()
    end
    SaveDB()
    RefreshRows()
end

local function SelectView(view, historyIndex)
    Addon.demoRows = nil
    Addon.selectedView = view
    Addon.selectedHistoryIndex = historyIndex
    Addon.rowScrollOffset = 0
    if view == "current" then Addon.newLootPending = false end
    Addon.EnterLootMode()
    RefreshRows()
end

function Addon.ShowNewLoot()
    SelectView("current")
end

local function CycleHistoryView()
    if Addon.selectedView == "current" then
        SelectView("session")
    elseif Addon.selectedView == "session" and #Addon.state.history > 0 then
        SelectView("history", 1)
    else
        SelectView("current")
    end
end

function Addon.FormatHistoryTimestamp(timestamp)
    local value = CleanNumber(timestamp)
    if not value or value <= 0 then
        return nil
    end

    local formatter = type(date) == "function" and date or (os and type(os.date) == "function" and os.date)
    local text = CleanString(SafeCall(formatter, "%d.%m %H:%M", value))
    return text ~= "" and text or nil
end

function Addon.HistoryGroupMenuTitle(group, index)
    -- Render from stored instance/encounter names so a language switch
    -- re-localizes the menu instead of showing a frozen completion-time title.
    local title = Core.GetHistoryGroupTitle(group, ActiveLocale())
    if not title then
        title = L("History") .. " " .. tostring(index)
    end

    local timestamp = type(group) == "table" and Addon.FormatHistoryTimestamp(group.endedAt or group.startedAt) or nil
    if timestamp then
        return timestamp .. " - " .. title
    end
    return title
end

function Addon.HideHistoryMenu()
    if Addon.historyPicker and Addon.historyPicker:IsShown() then Addon.historyPicker:Hide() end
    if Addon.historyCatcher then Addon.historyCatcher:Hide() end
end

function Addon.CreateHistoryPicker()
    local picker = CreateFrame("Frame", "DoYouNeedItHistoryPicker", UIParent, "BackdropTemplate")
    Addon.StylePopup(picker)
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker.buttons = {}
    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", Addon.HideHistoryMenu)
    catcher:Hide()
    local scroll = CreateFrame("ScrollFrame", nil, picker)
    scroll:SetPoint("TOPLEFT", 6, -50)
    scroll:SetPoint("BOTTOMRIGHT", -10, 6)
    local content = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(content)
    picker.scroll, picker.content = scroll, content
    picker.track = picker:CreateTexture(nil, "ARTWORK")
    picker.track:SetPoint("TOPRIGHT", -4, -50)
    picker.track:SetWidth(2)
    picker.track:SetColorTexture(0.16, 0.25, 0.30, 1)
    picker.divider = picker:CreateTexture(nil, "ARTWORK")
    picker.divider:SetPoint("TOPLEFT", 10, -42)
    picker.divider:SetHeight(1)
    picker.divider:SetColorTexture(0.20, 0.30, 0.37, 1)
    picker.thumb = picker:CreateTexture(nil, "OVERLAY")
    picker.thumb:SetWidth(2)
    picker.thumb:SetColorTexture(0.38, 0.64, 0.76, 1)
    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel", function(_, delta)
        local offset = CleanNumber(SafeCall(scroll.GetVerticalScroll, scroll)) or 0
        Addon.ScrollHistoryPicker(offset - (CleanNumber(delta) or 0) * 44)
    end)
    picker:SetScript("OnHide", function()
        catcher:Hide()
        for _, button in ipairs(picker.buttons) do
            if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, button)) == true then HideItemTooltip(); break end
        end
    end)
    picker:Hide()
    Addon.historyPicker, Addon.historyCatcher = picker, catcher
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "DoYouNeedItHistoryPicker") end
end

function Addon.ScrollHistoryPicker(offset)
    local picker = Addon.historyPicker
    offset = math.max(0, math.min(picker.maxScroll or 0, offset))
    picker.scroll:SetVerticalScroll(offset)
    picker.thumb:ClearAllPoints()
    local travel = picker.viewportHeight - picker.thumb:GetHeight()
    local y = picker.maxScroll > 0 and offset / picker.maxScroll * travel or 0
    picker.thumb:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -4, -50 - y)
end

local function OpenHistoryMenu(owner)
    if Addon.historyPicker and Addon.historyPicker:IsShown() then Addon.HideHistoryMenu(); return end
    Addon.HideSettingsTooltip()
    if SafeCall(InCombatLockdown) == true then return end
    if not Addon.historyPicker then Addon.CreateHistoryPicker() end
    local picker = Addon.historyPicker
    local entries = {
        {text = L("Current"), primary = L("Current"), view = "current"},
        {text = L("This Session"), primary = L("This Session"), view = "session"},
    }
    for index, group in ipairs(Addon.state.history) do
        local full = Addon.HistoryGroupMenuTitle(group, index)
        local primary = CleanString(group.encounterName) or CleanString(group.instanceName) or CleanString(group.title)
        if not primary or primary == "" then primary = Core.GetHistoryGroupTitle(group, ActiveLocale()) or (L("History") .. " " .. index) end
        local detail = {}
        local timestamp = Addon.FormatHistoryTimestamp(group.endedAt or group.startedAt)
        if timestamp then detail[#detail + 1] = timestamp end
        if group.instanceName and group.instanceName ~= primary then detail[#detail + 1] = group.instanceName end
        local count = (Core.GetHistoryGroupTitle(group, ActiveLocale()) or ""):match("(%([^()]*%))$")
        if count then detail[#detail + 1] = count end
        entries[#entries + 1] = {text = full, primary = primary, secondary = table.concat(detail, " · "), view = "history", group = group}
    end
    local screenWidth = CleanNumber(SafeCall(UIParent.GetWidth, UIParent)) or 1920
    local screenHeight = CleanNumber(SafeCall(UIParent.GetHeight, UIParent)) or 1080
    local width = math.min(CleanNumber(SafeCall(owner.GetWidth, owner)) or HEADER_HISTORY_WIDTH, math.max(160, screenWidth - 24))
    local historyHeight = (#entries - 2) * 44
    local height = historyHeight > 0 and math.min(historyHeight + 56, math.max(100, math.min(364, screenHeight - 24))) or 40
    picker:SetSize(width, height)
    picker.viewportHeight = math.max(1, height - 56)
    picker.scroll:SetShown(historyHeight > 0)
    picker.divider:SetShown(historyHeight > 0)
    picker.divider:SetWidth(width - 20)
    picker.content:SetSize(width - 16, math.max(1, historyHeight))
    picker.maxScroll = math.max(0, historyHeight - picker.viewportHeight)
    picker.track:SetHeight(picker.viewportHeight)
    picker.thumb:SetHeight(math.max(16, picker.viewportHeight * picker.viewportHeight / math.max(1, historyHeight)))
    picker.track:SetShown(picker.maxScroll > 0)
    picker.thumb:SetShown(picker.maxScroll > 0)
    local selectedOffset = 0
    for index, entry in ipairs(entries) do
        local button = picker.buttons[index]
        if not button then
            button = CreateFrame("Button", nil, index <= 2 and picker or picker.content)
            button.bg = button:CreateTexture(nil, "BACKGROUND")
            button.bg:SetAllPoints()
            button.accent = button:CreateTexture(nil, "ARTWORK")
            button.accent:SetPoint("TOPLEFT", 0, -6)
            button.accent:SetSize(2, 32)
            button.accent:SetColorTexture(0.30, 0.67, 0.84, 1)
            button.primary = button:CreateFontString(nil, "OVERLAY")
            button.primary:SetJustifyH("LEFT")
            KeepOneLine(button.primary)
            RegisterFontString(button.primary, index <= 2 and 11 or 12, nil, true, true, index <= 2 and 11 or 12)
            button.secondary = button:CreateFontString(nil, "OVERLAY")
            button.secondary:SetPoint("TOPLEFT", 12, -25)
            button.secondary:SetWidth(width - 42)
            button.secondary:SetJustifyH("LEFT")
            button.secondary:SetTextColor(0.55, 0.66, 0.74, 1)
            KeepOneLine(button.secondary)
            RegisterFontString(button.secondary, 10, nil, true, true, 10)
            button:SetScript("OnEnter", function(self)
                self.bg:SetColorTexture(0.12, 0.21, 0.27, 1)
                Addon.ShowTextTooltip(self, self.text)
            end)
            button:SetScript("OnLeave", function(self)
                self.bg:SetColorTexture(0.08, 0.16, 0.21, self.selected and 1 or 0)
                HideItemTooltip()
            end)
            button:SetScript("OnClick", function(self)
                local view, group = self.view, self.group
                Addon.HideHistoryMenu()
                if view ~= "history" then SelectView(view); return end
                -- Resolve the saved object again; history may have moved since opening.
                for historyIndex, current in ipairs(Addon.state.history) do
                    if current == group then SelectView("history", historyIndex); return end
                end
            end)
            picker.buttons[index] = button
        end
        button.text, button.view, button.group = entry.text, entry.view, entry.group
        button.selected = Addon.selectedView == entry.view and (entry.view ~= "history" or Addon.state.history[Addon.selectedHistoryIndex] == entry.group)
        local mode = index <= 2
        local rowHeight = mode and 28 or 44
        local rowWidth = mode and (width - 16) / 2 or width - 16
        button:SetSize(rowWidth, rowHeight)
        button:ClearAllPoints()
        if mode then
            button:SetPoint("TOPLEFT", picker, "TOPLEFT", 6 + (index - 1) * (rowWidth + 4), -6)
        else
            local offset = (index - 3) * 44
            button:SetPoint("TOPLEFT", 0, -offset)
            if button.selected then selectedOffset = math.max(0, offset - picker.viewportHeight + rowHeight) end
        end
        button.accent:SetHeight(rowHeight - 12)
        button.primary:ClearAllPoints()
        if mode then button.primary:SetPoint("LEFT", 8, 0)
        else button.primary:SetPoint("TOPLEFT", 4, entry.secondary and entry.secondary ~= "" and -7 or -15) end
        button.primary:SetWidth(rowWidth - 16)
        button.primary:SetText(entry.primary)
        button.primary:SetTextColor(button.selected and 0.80 or (mode and 0.64 or 0.87), button.selected and 0.93 or (mode and 0.76 or 0.91), 0.98, 1)
        button.secondary:ClearAllPoints()
        button.secondary:SetPoint("TOPLEFT", 4, -25)
        button.secondary:SetWidth(rowWidth - 16)
        button.secondary:SetShown(not mode)
        button.secondary:SetText(entry.secondary or "")
        button.accent:SetShown(button.selected)
        button.bg:SetColorTexture(0.08, 0.16, 0.21, button.selected and 1 or 0)
        button:Show()
    end
    for index = #entries + 1, #picker.buttons do picker.buttons[index]:Hide() end
    Addon.ScrollHistoryPicker(selectedOffset)
    ApplyCurrentFont()
    Addon.AnchorPopup(picker, owner, Addon.historyCatcher)
    Addon.ShowPopupSafely(picker, Addon.historyCatcher)
end

function Addon.EquippedItemLinks(text)
    text = CleanString(text)
    local first = FirstItemLink(text)
    if not first then
        return nil, nil
    end
    local _, finish = text:find(first, 1, true)
    return first, finish and FirstItemLink(text:sub(finish + 1)) or nil
end

function Addon.StyleButton(button, accent)
    button:SetNormalTexture("")
    button:SetPushedTexture("")
    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    button:SetBackdropColor(accent and 0.08 or 0.075, accent and 0.23 or 0.095, accent and 0.31 or 0.125, 1)
    SafeCall(button.SetBackdropBorderColor, button, 0.22, accent and 0.48 or 0.29, accent and 0.60 or 0.37, 0.8)
    button:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local highlight = button:GetHighlightTexture()
    if highlight then
        highlight:SetVertexColor(0.18, 0.36, 0.48, 0.22)
    end
end

local function CreateRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(ROW_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, ROW_START_Y - ((index - 1) * ROW_STRIDE))

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0.085, 0.108, 0.14, index % 2 == 0 and 0.92 or 0.65)
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.accent:SetWidth(2)
    row.rule = row:CreateTexture(nil, "BORDER")
    row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 0)
    row.rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row.rule:SetHeight(1)
    row.rule:SetColorTexture(0.25, 0.32, 0.40, 0.22)

    row.looter = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.looter:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -2)
    row.looter:SetWidth(ROW_LOOTER_WIDTH)
    row.looter:SetJustifyH("LEFT")
    KeepOneLine(row.looter)
    RegisterFontString(row.looter, 11, nil, false, true)

    row.drop = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.drop:SetPoint("LEFT", row.looter, "RIGHT", 8, 0)
    row.drop:SetWidth(ROW_DROP_WIDTH)
    row.drop:SetJustifyH("LEFT")
    KeepOneLine(row.drop)
    RegisterFontString(row.drop, 11, nil, false, true)

    row.rollIcon = row:CreateTexture(nil, "OVERLAY")
    row.rollIcon:SetSize(14, 14)
    row.rollIcon:SetPoint("LEFT", row.looter, "RIGHT", 6, 0)
    row.rollIcon:SetAtlas("lootroll-toast-icon-need-up")
    row.rollIcon:Hide()

    row.dropLink = CreateFrame("Button", nil, row)
    row.dropLink:SetPoint("TOPLEFT", row, "TOPLEFT", 104, -1)
    row.dropLink:SetSize(ROW_DROP_HOVER_WIDTH, ROW_HEIGHT)
    row.dropLink:RegisterForClicks("AnyUp")
    row.dropLink:SetScript("OnEnter", function(button)
        ShowItemTooltip(button, button.itemLink)
    end)
    row.dropLink:SetScript("OnLeave", HideItemTooltip)
    row.dropLink:SetScript("OnClick", function(button)
        OpenItemLink(button, button.itemLink)
    end)
    row.dropLink:Hide()

    row.equipped = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.equipped:SetPoint("LEFT", row.drop, "RIGHT", 10, 0)
    row.equipped:SetWidth(ROW_EQUIPPED_WIDTH)
    row.equipped:SetJustifyH("LEFT")
    KeepOneLine(row.equipped)
    RegisterFontString(row.equipped, 11, nil, false, true)

    row.equippedLink = CreateFrame("Button", nil, row)
    row.equippedLink:SetPoint("TOPLEFT", row, "TOPLEFT", 294, -1)
    row.equippedLink:SetSize(ROW_EQUIPPED_HOVER_WIDTH, ROW_HEIGHT)
    row.equippedLink:RegisterForClicks("AnyUp")
    row.equippedLink:SetScript("OnEnter", function(button)
        ShowItemTooltip(button, button.itemLink)
    end)
    row.equippedLink:SetScript("OnLeave", HideItemTooltip)
    row.equippedLink:SetScript("OnClick", function(button)
        OpenItemLink(button, button.itemLink)
    end)
    row.equippedLink:Hide()

    row.equipped2 = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.equipped2:SetPoint("TOPLEFT", row.equipped, "BOTTOMLEFT", 0, -3)
    row.equipped2:SetWidth(ROW_EQUIPPED_WIDTH)
    row.equipped2:SetJustifyH("LEFT")
    KeepOneLine(row.equipped2)
    RegisterFontString(row.equipped2, 11, nil, false, true)
    row.equipped2:Hide()
    row.equippedLink2 = CreateFrame("Button", nil, row)
    row.equippedLink2:SetPoint("TOPLEFT", row, "TOPLEFT", 294, -15)
    row.equippedLink2:SetSize(ROW_EQUIPPED_HOVER_WIDTH, ROW_HEIGHT)
    row.equippedLink2:RegisterForClicks("AnyUp")
    row.equippedLink2:SetScript("OnEnter", function(button)
        ShowItemTooltip(button, button.itemLink)
    end)
    row.equippedLink2:SetScript("OnLeave", HideItemTooltip)
    row.equippedLink2:SetScript("OnClick", function(button)
        OpenItemLink(button, button.itemLink)
    end)
    row.equippedLink2:Hide()

    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.status:SetPoint("TOPLEFT", row.looter, "BOTTOMLEFT", 0, -2)
    row.status:SetWidth(ROW_STATUS_WIDTH)
    row.status:SetJustifyH("LEFT")
    KeepOneLine(row.status)
    RegisterFontString(row.status, 10, nil, false, true)

    row.trade = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.trade:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 2)
    row.trade:SetWidth(110)
    row.trade:SetJustifyH("RIGHT")
    KeepOneLine(row.trade)
    RegisterFontString(row.trade, 9, nil, false, true)

    row.tradeInfo = CreateFrame("Button", nil, row)
    row.tradeInfo:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 1)
    row.tradeInfo:SetSize(110, 11)
    row.tradeInfo:SetScript("OnEnter", function(button)
        Addon.ShowTextTooltip(button, button.tooltipText)
    end)
    row.tradeInfo:SetScript("OnLeave", HideItemTooltip)
    row.tradeInfo:Hide()

    row.whisper = CreateFrame("Button", nil, row, "UIPanelButtonTemplate,BackdropTemplate")
    row.whisper:SetSize(48, 16)
    row.whisper:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -2)
    row.whisper:SetText("Ask")
    Addon.StyleButton(row.whisper, true)
    row.whisper:SetScript("OnClick", function(button)
        local data = button:GetParent().row
        if data then
            CancelPendingAuto(data)
            SendWhisper(data, false)
        end
    end)
    -- Keep transient Sending/Sent labels readable inside the compact action column.
    RegisterButtonFont(row.whisper, 11, nil, nil, 12)

    row:Hide()
    return row
end

function Addon.EnsureLootRows()
    -- Reuse rows after shrinking; allocate extra frames only when first needed.
    for index = #Addon.rowFrames + 1, Addon.GetVisibleRowCount() do
        Addon.rowFrames[index] = CreateRow(Addon.frame, index)
    end
end

function Addon.NormalizeWindowSize(value)
    if type(value) ~= "table" then return nil end
    local width, height = CleanNumber(value.width), CleanNumber(value.height)
    if not width or not height or width ~= width or height ~= height
        or width == math.huge or height == math.huge or width == -math.huge or height == -math.huge then return nil end
    return { width = math.max(WINDOW_WIDTH, math.min(1000, width)),
        height = math.max(WINDOW_HEIGHT, math.min(900, height)) }
end

function Addon.SaveWindowSize()
    if not Addon.frame or type(DoYouNeedItDB) ~= "table" then return end
    DoYouNeedItDB.windowSize = Addon.NormalizeWindowSize({width = Addon.frame:GetWidth(), height = Addon.frame:GetHeight()})
end

function Addon.StopWindowResize()
    if not Addon.resizing then return end
    Addon.resizing = nil
    Addon.frame:StopMovingOrSizing()
    Addon.SaveWindowSize()
    Addon.SaveWindowPosition()
end

function Addon.ReflowWindow()
    if not Addon.frame then return end
    RefreshRows()
    Addon.LayoutSettings()
end

function Addon.NormalizeWindowPosition(value)
    if type(value) ~= "table" then return nil end
    local anchors = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true,
        TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }
    local point, relativePoint = CleanString(value.point), CleanString(value.relativePoint)
    local x, y = CleanNumber(value.x), CleanNumber(value.y)
    if not point or not relativePoint or not anchors[point] or not anchors[relativePoint]
        or not x or not y or x ~= x or y ~= y
        or math.abs(x) > 10000 or math.abs(y) > 10000 then return nil end
    return { point = point, relativePoint = relativePoint, x = x, y = y }
end

function Addon.SaveWindowPosition()
    if not Addon.frame or type(DoYouNeedItDB) ~= "table" then return end
    local point, relative, relativePoint, x, y = SafeCall(Addon.frame.GetPoint, Addon.frame)
    if relative and relative ~= UIParent then return end
    local position = Addon.NormalizeWindowPosition({ point = point, relativePoint = relativePoint, x = x, y = y })
    if position then DoYouNeedItDB.windowPosition = position end
end

function Addon.RestoreWindowPosition()
    if not Addon.frame then return end
    local position = Addon.NormalizeWindowPosition(DoYouNeedItDB and DoYouNeedItDB.windowPosition)
        or { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }
    Addon.frame:ClearAllPoints()
    Addon.frame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    Addon.frame:SetUserPlaced(true)
end

function Addon.ResetWindowPosition()
    if type(DoYouNeedItDB) ~= "table" then
        DoYouNeedItDB = {}
    end
    DoYouNeedItDB.windowPosition = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }
    Addon.RestoreWindowPosition()
end

function Addon.StyleCloseButton(button)
    button:SetNormalTexture("")
    button:SetPushedTexture("")
    button:SetHighlightTexture("")
    -- Suppress inherited atlas states even if an empty asset retains their image.
    for _, getter in ipairs({"GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture"}) do
        local texture = SafeCall(button[getter], button)
        if texture then texture:SetAlpha(0) end
    end
    button:SetSize(24, 24)
    local hover = button:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints(button)
    hover:SetColorTexture(1, 0.3, 0.3, 0.14)
    hover:Hide()
    -- Window controls must remain visible even when a font fails to load.
    local first = button:CreateLine(nil, "OVERLAY")
    first:SetThickness(1.5)
    first:SetStartPoint("CENTER", button, -4, -3)
    first:SetEndPoint("CENTER", button, 4, 5)
    local second = button:CreateLine(nil, "OVERLAY")
    second:SetThickness(1.5)
    second:SetStartPoint("CENTER", button, -4, 5)
    second:SetEndPoint("CENTER", button, 4, -3)
    local function refresh()
        if button.closeHovered then hover:Show() else hover:Hide() end
        local r, g, b = 0.62, 0.71, 0.79
        if button.closePressed then r, g, b = 0.95, 0.97, 1
        elseif button.closeHovered then r, g, b = 1, 0.3, 0.3 end
        first:SetColorTexture(r, g, b, 1)
        second:SetColorTexture(r, g, b, 1)
    end
    button.closeLines, button.closeHover = {first, second}, hover
    button:SetScript("OnEnter", function() button.closeHovered = true; refresh() end)
    button:SetScript("OnLeave", function()
        button.closeHovered, button.closePressed = false, false
        refresh()
    end)
    button:SetScript("OnMouseDown", function() button.closePressed = true; refresh() end)
    button:SetScript("OnMouseUp", function() button.closePressed = false; refresh() end)
    button:HookScript("OnHide", function()
        button.closeHovered, button.closePressed = false, false
        refresh()
    end)
    refresh()
end

function Addon.ShowDeveloperLink(url)
    if SafeCall(InCombatLockdown) == true then return end
    if not Addon.linkFrame then
        local frame = CreateFrame("Frame", "DoYouNeedItDeveloperLink", UIParent, "BackdropTemplate")
        frame:SetSize(440, 104)
        frame:SetPoint("CENTER")
        _G.AntraktWindowLayers.Attach(Addon.frame, frame, 80)
        frame:SetClampedToScreen(true)
        frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        frame:SetBackdropColor(0.035, 0.055, 0.07, 1)
        frame:EnableMouse(true)
        local label = frame:CreateFontString(nil, "OVERLAY")
        label:SetPoint("TOPLEFT", 12, -12)
        label:SetFont(Core.GetDefaultFont(), 12, "")
        label:SetText("Ctrl+C")
        frame.editBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        frame.editBox:SetSize(410, 24)
        frame.editBox:SetPoint("TOPLEFT", 16, -36)
        frame.editBox:SetFont(Core.GetDefaultFont(), 12, "")
        frame.editBox:SetAutoFocus(false)
        frame.editBox:SetScript("OnEscapePressed", function() frame:Hide() end)
        frame.editBox:SetScript("OnEnterPressed", function() frame:Hide() end)
        frame:SetScript("OnHide", function() frame.editBox:ClearFocus() end)
        frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        Addon.StyleCloseButton(frame.close)
        frame.close:SetPoint("TOPRIGHT", -4, -4)
        frame.close:SetScript("OnClick", function() frame:Hide() end)
        frame:Hide()
        Addon.linkFrame = frame
        if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "DoYouNeedItDeveloperLink") end
    end
    local frame = Addon.linkFrame
    frame.editBox:SetText(url)
    frame:Show()
    frame.editBox:SetFocus()
    frame.editBox:HighlightText()
end

function Addon.CreateDeveloperLinks(frame)
    local function create(name, neighbor, gap, url, label, texture, atlas)
        local button = CreateFrame("Button", name, frame)
        button:SetSize(24, 24)
        button:SetPoint("LEFT", neighbor, "RIGHT", gap, 0)
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("CENTER", 0, texture and 3 or 0)
        if texture then
            icon:SetTexture(texture)
            SafeCall(icon.SetTexCoord, icon, 0.21875, 0.78125, 0.09375, 0.6875)
            SafeCall(icon.SetVertexColor, icon, 1, 0.36, 0.35, 1)
        elseif type(icon.SetAtlas) == "function" then icon:SetAtlas(atlas) end
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        button:SetScript("OnEnter", function(self) Addon.ShowTextTooltip(self, L(label) .. "\n" .. url) end)
        button:SetScript("OnLeave", HideItemTooltip)
        button:SetScript("OnHide", function(self)
            if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, self)) == true then HideItemTooltip() end
        end)
        button:SetScript("OnClick", function() Addon.ShowDeveloperLink(url) end)
        return button
    end
    local supportButton = create("DoYouNeedItSupportButton", frame.title, 4,
        "https://ko-fi.com/antrakt92", "Support development", "Interface\\COMMON\\friendship-heart")
    create("DoYouNeedItFeedbackButton", supportButton, 2,
        "https://github.com/Antrakt92/Do-You-Need-It-/issues", "Report a bug or suggest a feature",
        nil, "transmog-icon-chat")
end

CreateUI = function()
    if Addon.frame then
        return
    end

    local frame = CreateFrame("Frame", "DoYouNeedItFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    UISpecialFrames = UISpecialFrames or {}
    table.insert(UISpecialFrames, "DoYouNeedItFrame")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(WINDOW_WIDTH, WINDOW_HEIGHT, 1000, 900)
    else frame:SetMinResize(WINDOW_WIDTH, WINDOW_HEIGHT); frame:SetMaxResize(1000, 900) end
    frame:SetScript("OnSizeChanged", function()
        if not Addon.frame or Addon.resizeRefreshPending then return end
        Addon.resizeRefreshPending = true
        C_Timer.After(0, function()
            Addon.resizeRefreshPending = nil
            Addon.ReflowWindow()
        end)
    end)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Addon.SaveWindowPosition()
    end)
    if frame.EnableMouseWheel then
        frame:EnableMouseWheel(true)
    end
    frame:SetScript("OnMouseWheel", function(_, delta)
        -- Settings mode shows no loot rows; scrolling there must not move a
        -- hidden reading position that would surprise the user on return.
        if Addon.contentMode == "settings" then
            return
        end
        local value = CleanNumber(delta) or 0
        if value == 0 then
            return
        end
        local rows = RowsForSelectedView()
        if #rows <= Addon.GetVisibleRowCount() then
            Addon.rowScrollOffset = 0
            RefreshRows()
            return
        end
        Addon.rowScrollOffset = (tonumber(Addon.rowScrollOffset) or 0) + (value < 0 and 1 or -1)
        RefreshRows()
    end)
    frame:SetScript("OnHide", function()
        Addon.StopWindowResize()
        Addon.HideHistoryMenu()
        if Addon.linkFrame then Addon.linkFrame:Hide() end
        if type(Addon.EnterLootMode) == "function" then
            Addon.HideLootRows()
            Addon.EnterLootMode()
        else
            Addon.contentMode = "loot"
        end
    end)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(0.035, 0.047, 0.065, 0.98)
    SafeCall(frame.SetBackdropBorderColor, frame, 0.23, 0.31, 0.40, 0.95)
    frame.headerBackground = frame:CreateTexture(nil, "BACKGROUND")
    frame.headerBackground:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    frame.headerBackground:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    frame.headerBackground:SetHeight(34)
    frame.headerBackground:SetColorTexture(0.075, 0.105, 0.145, 1)
    frame.headerAccent = frame:CreateTexture(nil, "ARTWORK")
    frame.headerAccent:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -34)
    frame.headerAccent:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -34)
    frame.headerAccent:SetHeight(1)
    frame.headerAccent:SetColorTexture(0.22, 0.62, 0.82, 0.55)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -10)
    frame.title:SetJustifyH("LEFT")
    KeepOneLine(frame.title)
    frame.title:SetText(L("Do You Need It?"))
    frame.title:SetTextColor(0.86, 0.94, 1, 1)
    RegisterFontString(frame.title, 16)

    frame.historyButton = Addon.CreateFlatSettingsButton(frame, HEADER_HISTORY_WIDTH)
    frame.historyButton:SetSize(HEADER_HISTORY_WIDTH, 22)
    frame.historyButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -42)
    frame.historyButton:SetText(L("Current"))
    local historyText = frame.historyButton:GetFontString()
    historyText:ClearAllPoints()
    historyText:SetPoint("LEFT", frame.historyButton, "LEFT", 10, 0)
    historyText:SetWidth(HEADER_HISTORY_WIDTH - 100)
    historyText:SetJustifyH("LEFT")
    frame.historyButton:SetScript("OnClick", function(button)
        OpenHistoryMenu(button)
    end)
    RegisterButtonFont(frame.historyButton, 11, nil, true, 12)
    frame.historyButton.arrow = frame.historyButton:CreateFontString(nil, "OVERLAY")
    frame.historyButton.arrow:SetFont(Core.GetDefaultFont(), 10, "")
    frame.historyButton.arrow:SetText("v")
    frame.historyButton.arrow:SetPoint("RIGHT", -9, 0)
    frame.historyButton.arrow:SetTextColor(0.55, 0.71, 0.80, 1)
    frame.historyButton:HookScript("OnEnter", function(button)
        local title = button:GetText()
        if Addon.selectedView == "history" then title = Addon.HistoryGroupMenuTitle(Addon.state.history[Addon.selectedHistoryIndex], Addon.selectedHistoryIndex) end
        Addon.ShowTextTooltip(button, title)
    end)
    frame.historyButton:HookScript("OnLeave", HideItemTooltip)
    Addon.historyButton = frame.historyButton

    frame.demoButton = Addon.CreateFlatSettingsButton(frame, 110)
    frame.demoButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -42)
    frame.demoButton:SetHeight(22)
    frame.demoButton:SetText(L("Demo"))
    frame.demoButton:SetScript("OnClick", function() AddTestRow() end)
    frame.demoButton:SetScript("OnEnter", function(button)
        Addon.ShowTextTooltip(button, L("Preview sample loot. No whispers are sent."))
    end)
    frame.demoButton:SetScript("OnLeave", HideItemTooltip)
    frame.demoButton:SetScript("OnHide", Addon.HideSettingsTooltip)
    RegisterButtonFont(frame.demoButton, 11, nil, true, 12)
    Addon.demoButton = frame.demoButton

    frame.newLootButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate,BackdropTemplate")
    frame.newLootButton:SetSize(100, 22)
    frame.newLootButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -120, -7)
    frame.newLootButton:SetText(L("New loot"))
    Addon.StyleButton(frame.newLootButton, true)
    RegisterButtonFont(frame.newLootButton, 11)
    frame.newLootButton:SetScript("OnClick", function()
        if type(Addon.ShowNewLoot) == "function" then
            Addon.ShowNewLoot()
        end
    end)
    frame.newLootButton:Hide()
    Addon.newLootButton = frame.newLootButton

    local function createColumnHeader(key, x, width, justify)
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        label.columnX = x
        label:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -68)
        label:SetWidth(width)
        label:SetJustifyH(justify or "LEFT")
        label:SetText(L(key))
        label:SetTextColor(0.62, 0.67, 0.74, 1)
        KeepOneLine(label)
        RegisterFontString(label, 9, nil, false, true)
        return label
    end

    frame.columnPlayer = createColumnHeader("Player", 18, ROW_LOOTER_WIDTH)
    frame.columnDrop = createColumnHeader("Dropped", 116, ROW_DROP_WIDTH)
    frame.columnEquipped = createColumnHeader("Equipped now", 306, ROW_EQUIPPED_WIDTH)
    frame.columnTrade = createColumnHeader("Trade", 456, 58, "RIGHT")
    Addon.columnHeaders = {
        frame.columnPlayer,
        frame.columnDrop,
        frame.columnEquipped,
        frame.columnTrade,
    }

    frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    Addon.StyleCloseButton(frame.close)
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -7)

    frame.settingsButton = CreateFrame("Button", nil, frame)
    frame.settingsButton:SetSize(24, 24)
    frame.settingsButton:SetPoint("RIGHT", frame.close, "LEFT", -2, 0)
    frame.settingsButton:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    frame.settingsButton:SetPushedTexture("Interface\\Buttons\\UI-OptionsButton")
    frame.settingsButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    frame.settingsButton.returnIcon = frame.settingsButton:CreateFontString(nil, "OVERLAY")
    frame.settingsButton.returnIcon:SetPoint("CENTER", 0, 1)
    frame.settingsButton.returnIcon:SetFont(Core.GetDefaultFont(), 24, "")
    frame.settingsButton.returnIcon:SetText("‹")
    frame.settingsButton.returnIcon:SetTextColor(0.78, 0.89, 0.96, 1)
    frame.settingsButton.returnIcon:Hide()
    frame.settingsButton:SetScript("OnEnter", function(button)
        Addon.ShowTextTooltip(button, Addon.contentMode == "settings" and (L("Back") .. " — " .. L("Loot")) or L("Settings"))
    end)
    frame.settingsButton:SetScript("OnLeave", HideItemTooltip)
    frame.settingsButton:SetScript("OnClick", function()
        Addon.HideSettingsTooltip()
        if Addon.contentMode == "settings" then Addon.CloseSettings()
        else OpenSettings() end
    end)
    Addon.settingsButton = frame.settingsButton
    Addon.CreateDeveloperLinks(frame)

    frame.emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.emptyText:SetPoint("CENTER", frame, "CENTER", 0, 2)
    frame.emptyText:SetWidth(470)
    frame.emptyText:SetJustifyH("CENTER")
    frame.emptyText:SetText(L("No gear drops in this view."))
    RegisterFontString(frame.emptyText, 12)
    Addon.emptyText = frame.emptyText

    frame.emptyHelp = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.emptyHelp:SetPoint("TOP", frame.emptyText, "BOTTOM", 0, -12)
    frame.emptyHelp:SetWidth(470)
    frame.emptyHelp:SetJustifyH("CENTER")
    frame.emptyHelp:SetTextColor(0.50, 0.59, 0.69, 1)
    frame.emptyHelp:SetText(L("Gear from your dungeon or raid will appear here."))
    RegisterFontString(frame.emptyHelp, 11, nil, false, true)
    Addon.emptyHelp = frame.emptyHelp

    frame.scrollBadge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.scrollBadge:SetSize(76, 16)
    frame.scrollBadge:SetPoint("TOPRIGHT", frame.historyButton, "TOPRIGHT", -26, -3)
    frame.scrollBadge:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        tile = true,
        tileSize = 8,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    frame.scrollBadge:SetBackdropColor(0.10, 0.16, 0.21, 1)
    frame.scrollBadge:Hide()
    Addon.scrollBadge = frame.scrollBadge

    frame.scrollText = frame.scrollBadge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.scrollText:SetAllPoints(frame.scrollBadge)
    frame.scrollText:SetJustifyH("CENTER")
    frame.scrollText:SetTextColor(0.95, 0.95, 0.95, 1)
    KeepOneLine(frame.scrollText)
    RegisterFontString(frame.scrollText, 10, nil, true, nil, 11)
    Addon.scrollText = frame.scrollText

    for index = 1, 6 do
        Addon.rowFrames[index] = CreateRow(frame, index)
    end

    Addon.frame = frame
    frame.resizeGrip = CreateFrame("Button", nil, frame)
    frame.resizeGrip:SetSize(18, 18)
    frame.resizeGrip:SetFrameLevel(frame:GetFrameLevel() + 20)
    frame.resizeGrip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
    frame.resizeGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    frame.resizeGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    frame.resizeGrip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or CleanBoolean(SafeCall(InCombatLockdown)) == true then return end
        Addon.resizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    frame.resizeGrip:SetScript("OnMouseUp", Addon.StopWindowResize)
    local size = Addon.NormalizeWindowSize(DoYouNeedItDB and DoYouNeedItDB.windowSize)
    if size then frame:SetSize(size.width, size.height) end
    _G.AntraktWindowLayers.Register(frame, function()
        if Addon.fontPickerFrame then Addon.fontPickerFrame:Hide() end
        Addon.HideLanguagePicker()
        Addon.HideHistoryMenu()
        if Addon.linkFrame then Addon.linkFrame:Hide() end
        Addon.HideSettingsTooltip()
    end)
    Addon.RestoreWindowPosition()
    frame:Hide()
    RefreshRows()
end

local function StripParenSuffix(text)
    if type(text) ~= "string" then
        return ""
    end
    return text:match("^(.-)%s*%(") or text
end

local function LanguageDisplayLabel(option)
    if option.value ~= "auto" then
        return option.label
    end
    local current = ClientLocale()
    local currentOption = Core.GetLanguageOption(current)
    return string.format(L("Auto (current: %s)"), StripParenSuffix((currentOption and currentOption.label) or current))
end

local function LanguageCompactLabel(option)
    if option.value == "auto" then
        local current = ClientLocale()
        local currentOption = Core.GetLanguageOption(current)
        return (currentOption and (currentOption.compactLabel or StripParenSuffix(currentOption.label))) or current
    end
    return option.compactLabel or StripParenSuffix(option.label)
end

local function CurrentLanguageLabel()
    local option = Core.GetLanguageOption(Addon.state.settings.forceLocale) or Core.GetLanguageOption("auto")
    return LanguageCompactLabel(option)
end

local function GetDropdownChild(dropdown, suffix)
    if not dropdown then
        return nil
    end
    if type(suffix) == "string" and dropdown[suffix] then
        return dropdown[suffix]
    end
    local name = type(dropdown.GetName) == "function" and dropdown:GetName()
    if not name then
        return nil
    end
    return _G[name .. suffix]
end

local function DropdownCaptionFont()
    local settings = Addon.state and Addon.state.settings or Core.NormalizeSettings({})
    return StableSettingsFont(), math.min(12, Core.ResolveFontSize(12, settings.fontSize))
end

local function ShowDropdownPart(dropdown, suffix)
    local part = GetDropdownChild(dropdown, suffix)
    if part then
        SafeCall(part.Show, part)
        SafeCall(part.SetAlpha, part, 1)
    end
    return part
end

local function SetDropdownTextSafe(dropdown, text)
    if not dropdown then
        return
    end
    if not dropdown._dyniCustom then SafeCall(UIDropDownMenu_SetText, dropdown, text or "") end
    local font, size = DropdownCaptionFont()
    local textRegion = ShowDropdownPart(dropdown, "Text")
    if textRegion then
        Addon.ApplyRegionFont(textRegion, font, size, "")
        SafeCall(textRegion.SetText, textRegion, text or "")
    end
    local button = ShowDropdownPart(dropdown, "Button")
    if button then
        SafeCall(button.Enable, button)
    end
    ShowDropdownPart(dropdown, "Left")
    ShowDropdownPart(dropdown, "Middle")
    ShowDropdownPart(dropdown, "Right")
end

local function ConfigureSliderTemplateLabels(slider, lowText, highText)
    if not slider then
        return
    end
    local font, size = DropdownCaptionFont()
    local valueText = GetDropdownChild(slider, "Text")
    if valueText then
        SafeCall(valueText.SetText, valueText, "")
        Addon.ApplyRegionFont(valueText, font, size, "")
        SafeCall(valueText.Hide, valueText)
    end
    -- The adjacent numeric value makes endpoint captions redundant in compact Settings.
    local low = GetDropdownChild(slider, "Low")
    if low then
        SafeCall(low.SetText, low, lowText or "")
        Addon.ApplyRegionFont(low, font, math.min(size, 10), "")
        SafeCall(low.SetTextColor, low, 0.51, 0.61, 0.70, 1)
        SafeCall(low.Hide, low)
    end
    local high = GetDropdownChild(slider, "High")
    if high then
        SafeCall(high.SetText, high, highText or "")
        Addon.ApplyRegionFont(high, font, math.min(size, 10), "")
        SafeCall(high.SetTextColor, high, 0.51, 0.61, 0.70, 1)
        SafeCall(high.Hide, high)
    end
end

local function RefreshFontWarning()
    if not Addon.fontWarning or not Addon.state then
        return
    end
    local active = ActiveLocale()
    local requiredGlyph = Core.GetLocaleGlyphRequirement(active)
    local font = Addon.previewFont or Addon.state.settings.font
    if Core.FontPack.RefreshMarker then Core.FontPack.RefreshMarker(Addon, active) end
    if Core.FontSupportsLocale(font, active) then
        Addon.fontWarning:SetText("")
    else
        Addon.fontWarning:SetText(string.format(L("Font may not render %s glyphs."), requiredGlyph))
    end
end

function Addon.LayoutSettings()
    local frame = Addon.settingsFrame
    if not frame then return end
    frame:SetSize(Addon.frame:GetWidth() - 32, Addon.frame:GetHeight() - 56)
    local left = frame:GetWidth() - 160
    local controlX = 126
    local function place(control, x, y)
        control:ClearAllPoints()
        control:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    end
    frame.title:Hide()
    frame.headerRule:Hide()
    place(frame.whispersHeading, 12, 4)
    place(frame.autoCheck, 12, 38)
    place(frame.delayLabel, 196, 26)
    place(frame.delaySlider, 196, 36)
    place(frame.whisperLabel, 12, 64)
    place(frame.whisperEditBox, 12, 78)
    place(frame.whisperHelp, 12, 105)
    place(frame.appearanceHeading, 12, 132)
    place(frame.fontLabel, 12, 162)
    place(frame.fontDropdown, controlX, 156)
    place(frame.fontSizeLabel, 12, 190)
    place(frame.fontSizeSlider, controlX, 184)
    place(frame.languageLabel, 12, 218)
    place(frame.languageDropdown, controlX, 212)
    place(frame.whispersRule, 12, 20)
    place(frame.appearanceRule, 12, 148)
    for _, label in ipairs({frame.delayLabel, frame.whisperLabel, frame.languageLabel, frame.fontLabel, frame.fontSizeLabel}) do
        label:SetWidth(controlX - 20)
    end
    for _, heading in ipairs({frame.whispersHeading, frame.appearanceHeading}) do heading:SetWidth(left - 24) end
    for _, rule in ipairs({frame.whispersRule, frame.appearanceRule}) do rule:SetWidth(left - 24) end
    frame.autoCheck:SetSize(20, 20)
    -- Keep the toggle and delay together without letting the label hit area
    -- reach over the slider. Extra width belongs to the delay control.
    frame.autoCheckLabel:SetWidth(146)
    frame.autoCheckLabelButton:SetSize(154, 24)
    frame.delayLabel:SetWidth(left - 208)
    frame.delayValue:SetWidth(28)
    local _, resetCharacters = L("Reset"):gsub("[^\128-\191]", "")
    local resetText = frame.whisperResetButton:GetFontString()
    local resetWidth = resetText and CleanNumber(SafeCall(resetText.GetStringWidth, resetText))
    frame.whisperResetButton:SetSize(math.min(100, math.max(60, (resetWidth or resetCharacters * 6.5) + 20)), 24)
    frame.whisperEditBox:SetSize(left - 32 - frame.whisperResetButton:GetWidth(), 24)
    frame.whisperHelp:SetWidth(left - 24)
    -- Reserve the information target even when hidden so availability never shifts the field.
    frame.fontDropdown:SetSize(left - controlX - 44, 24)
    frame.languageDropdown:SetSize(left - controlX - 12, 24)
    frame.delaySlider:SetWidth(left - 246)
    frame.fontSizeSlider:SetWidth(left - controlX - 58)
    frame.whispersSurface:ClearAllPoints()
    frame.whispersSurface:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    frame.whispersSurface:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", left, -120)
    frame.appearanceSurface:ClearAllPoints()
    frame.appearanceSurface:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -128)
    frame.appearanceSurface:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", left, -244)
    place(frame.qualityHeading, left + 22, 4)
    frame.qualityHeading:SetWidth(126)
    for quality = 0, 6 do
        local row = frame.qualityButtons[quality + 1]
        place(row, left + 20, 26 + quality * 25)
        row:SetWidth(132)
        row.text:SetWidth(106)
    end
    place(frame.fontWarning, left + 22, 218)
    frame.fontWarning:SetWidth(126)
end

RefreshSettingsControls = function()
    if not Addon.settingsFrame or not Addon.state then
        return
    end
    local settings = Addon.state.settings
    Addon.LayoutSettings()
    Addon.settingsFrame.qualityHeading:SetText(Core.QualityLabel(nil, ActiveLocale()))
    for quality = 0, 6 do
        local row = Addon.settingsFrame.qualityButtons[quality + 1]
        row.text:SetText("|cff" .. Core.QUALITY_COLORS[quality] .. Core.QualityLabel(quality, ActiveLocale()) .. "|r")
        row.check:SetShown(settings.qualityFilters[quality])
    end
    Addon.settingsFrame.whispersHeading:SetText(L("Whispers"))
    Addon.settingsFrame.appearanceHeading:SetText(L("Appearance"))
    Addon.settingsFrame.whisperHelp:SetText(L("Use {item} for the dropped item."))
    if Addon.settingsTitle then
        Addon.settingsTitle:SetText(L("Settings"))
    end
    if Addon.autoCheck then
        Addon.autoCheck:SetChecked(settings.autoWhisper == true)
    end
    if Addon.autoCheckLabel then
        Addon.autoCheckLabel:SetText(L("Auto whisper"))
    end
    if Addon.delayLabel then
        Addon.delayLabel:SetText(L("Delay"))
    end
    if Addon.delaySlider then
        Addon.updatingControls = true
        Addon.delaySlider:SetValue((Addon.sliderPreview and Addon.sliderPreview.delay) or settings.autoDelay)
        Addon.updatingControls = false
        ConfigureSliderTemplateLabels(Addon.delaySlider, L("Low"), L("High"))
    end
    if Addon.delayValue then
        Addon.delayValue:SetText(((Addon.sliderPreview and Addon.sliderPreview.delay) or settings.autoDelay) .. "s")
    end
    if Addon.whisperLabel then
        Addon.whisperLabel:SetText(L("Whisper text:"))
    end
    if Addon.whisperEditBox then
        local text = Addon.whisperEditBox:GetText()
        local template = Core.GetWhisperTemplateForLocale(settings, ActiveLocale())
        -- An unfocused field can still hold a draft (for example after the
        -- first reset-confirmation click). Only refresh a clean editor.
        if Addon.whisperEditorSavedValue == nil or text == Addon.whisperEditorSavedValue then
            Addon.whisperEditBox:SetText(template)
            Addon.whisperEditorSavedValue = template
        end
    end
    if Addon.whisperResetButton then
        local armedAt = tonumber(Addon.whisperResetArmedAt)
        local now = Now()
        if armedAt and type(now) == "number" and now - armedAt > 5 then
            Addon.whisperResetArmedAt = nil
            armedAt = nil
        end
        if armedAt then
            Addon.whisperResetButton:SetText(L("Reset") .. "?")
        else
            Addon.whisperResetButton:SetText(L("Reset"))
        end
    end
    if Addon.languageLabel then
        Addon.languageLabel:SetText(L("Language:"))
    end
    if Addon.fontLabel then
        Addon.fontLabel:SetText(L("Font:"))
    end
    if Addon.fontSizeLabel then
        Addon.fontSizeLabel:SetText(L("Font Size:"))
    end
    if Addon.fontSizeSlider then
        Addon.updatingControls = true
        Addon.fontSizeSlider:SetValue((Addon.sliderPreview and Addon.sliderPreview.fontSize) or settings.fontSize)
        Addon.updatingControls = false
        ConfigureSliderTemplateLabels(Addon.fontSizeSlider, L("Low"), L("High"))
    end
    if Addon.fontSizeValue then
        Addon.fontSizeValue:SetText((Addon.sliderPreview and Addon.sliderPreview.fontSize) or settings.fontSize)
    end
    if Addon.languageDropdown then
        SetDropdownTextSafe(Addon.languageDropdown, CurrentLanguageLabel())
    end
    if Addon.fontDropdown then
        SetDropdownTextSafe(Addon.fontDropdown, FindFontName(Core.FontPack.Preferred(settings)))
    end
    RefreshFontWarning()
end

RefreshLocalization = function()
    if Addon.frame and Addon.frame.title then
        Addon.frame.title:SetText(L("Do You Need It?"))
        Addon.frame.columnPlayer:SetText(L("Player"))
        Addon.frame.columnDrop:SetText(L("Dropped"))
        Addon.frame.columnEquipped:SetText(L("Equipped now"))
        Addon.frame.columnTrade:SetText(L("Trade"))
        Addon.frame.newLootButton:SetText(L("New loot"))
    end
    RefreshRows()
    RefreshSettingsControls()
end

local function SetFontSize(value, previewOnly)
    local number = tonumber(value)
    if previewOnly then
        -- Drag ticks stage in Addon.sliderPreview: live settings (with
        -- their scheduler/status readers) stay on the saved size while
        -- painters follow the preview. Bounds mirror NormalizeSettings.
        Addon.sliderPreview = Addon.sliderPreview or {}
        Addon.sliderPreview.fontSize = math.floor(math.min(24, math.max(8, number or Addon.state.settings.fontSize)) + 0.5)
        ApplyCurrentFont()
        RefreshSettingsControls()
        return
    end
    Addon.state.settings.fontSize = number or Addon.state.settings.fontSize
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    SaveDB()
    ApplyCurrentFont()
    RefreshSettingsControls()
end

function Addon.CommitSliderChanges()
    local preview = Addon.sliderPreview
    if type(preview) ~= "table" or (preview.delay == nil and preview.fontSize == nil) then
        return
    end
    Addon.sliderPreview = nil
    if preview.delay ~= nil then
        Addon.state.settings.autoDelay = preview.delay
    end
    if preview.fontSize ~= nil then
        Addon.state.settings.fontSize = preview.fontSize
    end
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    SaveDB()
    RefreshRows()
    RefreshSettingsControls()
end

local function SetFontPath(path)
    if type(path) ~= "string" or path == "" then
        return
    end
    if CleanBoolean(SafeCall(InCombatLockdown)) ~= false then return false end
    path = Core.FontPack.Resolve(path)
    if not Core.FontSupportsLocale(path, ActiveLocale()) or not Addon.FontAvailable(path) then return false end
    if Addon.frame and not Addon.ApplyRegionFont(Addon.frame.title, path,
        Core.ResolveFontSize(16, Addon.state.settings.fontSize), "") then return false end
    Addon.previewFont = nil
    Addon.state.settings.font = path
    Addon.state.settings.fontBeforeAutoSwitch = nil
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    SaveDB()
    ApplyCurrentFont()
    RefreshSettingsControls()
    return true
end

local function SetForceLocale(value)
    Addon.previewLocale = nil
    Addon.previewFont = nil
    Addon.state.settings.forceLocale = Core.NormalizeForceLocale(value)
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    SaveDB()
    ApplyCurrentFont()
    RefreshLocalization()
end

local function PreviewLanguage(value)
    local locale = Core.ResolveActiveLocale(value, ClientLocale())
    if Addon.previewLocale == locale then
        return
    end
    Addon.previewLocale = locale
    local fallback = Addon.LocaleFont(Addon.state.settings.font, locale)
    if fallback and not Core.SameFontPath(fallback, Addon.state.settings.font) then
        Addon.previewFont = fallback
    else
        Addon.previewFont = nil
    end
    ApplyCurrentFont()
    RefreshLocalization()
end

local function CancelLanguagePreview()
    if not Addon.previewLocale then
        return
    end
    Addon.previewLocale = nil
    Addon.previewFont = nil
    ApplyCurrentFont()
    RefreshLocalization()
end

local function PreviewFont(path)
    if type(path) ~= "string" or path == "" then
        return
    end
    if Core.SameFontPath(path, Addon.previewFont) then
        return
    end
    Addon.previewFont = path
    ApplyCurrentFont()
    RefreshSettingsControls()
end

local function CancelFontPreview()
    Addon.previewFont = nil
    ApplyCurrentFont()
    RefreshSettingsControls()
end

local function CancelSettingsPreview()
    Addon.previewLocale = nil
    Addon.previewFont = nil
    ApplyCurrentFont()
    RefreshLocalization()
end

local function HideFontPicker()
    if Addon.fontPickerFrame and Addon.fontPickerFrame:IsShown() then
        Addon.fontPickerFrame:Hide()
    end
    if Addon.fontPickerCatcher and Addon.fontPickerCatcher:IsShown() then
        Addon.fontPickerCatcher:Hide()
    end
end

function Addon.FontPickerMetrics()
    local settings = Addon.state and Addon.state.settings or {}
    local pickerPreview = Addon.sliderPreview and Addon.sliderPreview.fontSize
    local buttonHeight = math.max(24, Core.ResolveFontSize(12, tonumber(pickerPreview) or settings.fontSize) + 4)
    local metrics = { cols = 3, buttonWidth = 180, buttonHeight = buttonHeight, pad = 6, scrollbarWidth = 18 }
    local screenWidth = CleanNumber(SafeCall(UIParent.GetWidth, UIParent)) or 1920
    local screenHeight = CleanNumber(SafeCall(UIParent.GetHeight, UIParent)) or 1080
    metrics.cols = math.max(1, math.min(metrics.cols, math.floor((screenWidth - 30) / metrics.buttonWidth)))
    metrics.buttonWidth = math.min(metrics.buttonWidth, math.max(80, screenWidth - 30))
    metrics.visibleRows = math.max(1, math.floor(math.min(308, screenHeight - 16) / buttonHeight))
    metrics.frameWidth = metrics.cols * metrics.buttonWidth + metrics.pad * 2 + metrics.scrollbarWidth
    metrics.frameHeight = metrics.visibleRows * buttonHeight + metrics.pad * 2
    return metrics
end

local function BuildFontPickerFrame()
    local metrics = Addon.FontPickerMetrics()
    local cols, buttonWidth = metrics.cols, metrics.buttonWidth
    local pad, scrollbarWidth = metrics.pad, metrics.scrollbarWidth

    local picker = CreateFrame("Frame", "DoYouNeedItFontPicker", UIParent, "BackdropTemplate")
    picker:SetSize(metrics.frameWidth, metrics.frameHeight)
    picker:SetFrameStrata("DIALOG")
    picker:SetFrameLevel((Addon.settingsFrame and Addon.settingsFrame:GetFrameLevel() or 100) + 50)
    picker:SetClampedToScreen(true)
    picker:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    Addon.StylePopup(picker)
    picker:Hide()

    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:SetFrameLevel(picker:GetFrameLevel() - 1)
    catcher:EnableMouse(true)
    catcher:Hide()
    catcher:SetScript("OnMouseDown", HideFontPicker)

    local scroll = CreateFrame("ScrollFrame", "DoYouNeedItFontPickerScroll", picker, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", pad, -pad)
    scroll:SetPoint("BOTTOMRIGHT", -(pad + scrollbarWidth), pad)

    local content = CreateFrame("Frame", "DoYouNeedItFontPickerContent", scroll)
    content:SetSize(cols * buttonWidth, 1)
    scroll:SetScrollChild(content)

    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel", function(_, delta)
        local current = CleanNumber(SafeCall(scroll.GetVerticalScroll, scroll)) or 0
        local step = Addon.FontPickerMetrics().buttonHeight * 3
        scroll:SetVerticalScroll(math.max(0, math.min(Addon.fontPickerMaxScroll or 0, current - (CleanNumber(delta) or 0) * step)))
    end)
    picker:SetScript("OnHide", function()
        if Addon.fontPickerCatcher then
            Addon.fontPickerCatcher:Hide()
        end
        CancelFontPreview()
    end)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "DoYouNeedItFontPicker")
    end

    Addon.fontPickerFrame = picker
    Addon.fontPickerCatcher = catcher
    Addon.fontPickerScroll = scroll
    Addon.fontPickerContent = content
    Addon.fontPickerButtons = {}
end

function Addon.PopulateFontPicker()
    if not Addon.fontPickerContent then
        return
    end

    local metrics = Addon.FontPickerMetrics()
    local cols, buttonWidth = metrics.cols, metrics.buttonWidth
    local buttonHeight, visibleRows = metrics.buttonHeight, metrics.visibleRows
    local fonts = {}
    for _, candidate in ipairs(BuildFontsList(ActiveLocale())) do
        if (not Core.FontSupportsLocale or Core.FontSupportsLocale(candidate.path, ActiveLocale(), ClientLocale()))
            and Addon.FontAvailable(candidate.path) then fonts[#fonts + 1] = candidate end
    end
    local favorites = Addon.state.settings.fontFavorites or {}
    table.sort(fonts, function(a, b)
        local af, bf = Core.FontPack.IsFavorite(favorites, a.path), Core.FontPack.IsFavorite(favorites, b.path)
        if af ~= bf then return af end
        return a.name < b.name
    end)
    local currentPath = Addon.state and Addon.state.settings and Core.FontPack.Preferred(Addon.state.settings)
    local rows = math.ceil(#fonts / cols)
    local currentRow
    Addon.fontPickerMaxScroll = math.max(0, rows * buttonHeight - visibleRows * buttonHeight)

    Addon.fontPickerFrame:SetSize(metrics.frameWidth, metrics.frameHeight)
    Addon.fontPickerContent:SetSize(cols * buttonWidth, math.max(rows * buttonHeight, 1))

    for index, font in ipairs(fonts) do
        local button = Addon.fontPickerButtons[index]
        if not button then
            button = CreateFrame("Button", nil, Addon.fontPickerContent)

            button.bg = button:CreateTexture(nil, "BACKGROUND")
            button.bg:SetAllPoints()
            button.bg:SetColorTexture(0, 0, 0, 0)

            button:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
            local highlight = SafeCall(button.GetHighlightTexture, button)
            if highlight then
                SafeCall(highlight.SetBlendMode, highlight, "ADD")
                SafeCall(highlight.SetVertexColor, highlight, 1, 1, 1, 0.4)
            end

            button.text = button:CreateFontString(nil, "OVERLAY")
            -- Catalogue labels stay readable independently of the hovered face.
            RegisterFontString(button.text, 12, nil, true, nil, 12, Core.GetDefaultFont())
            button.text:SetPoint("LEFT", 6, 0)
            button.text:SetPoint("RIGHT", -28, 0)
            button.text:SetJustifyH("LEFT")
            if button.text.SetWordWrap then
                button.text:SetWordWrap(false)
            end
            if button.text.SetMaxLines then
                button.text:SetMaxLines(1)
            end

            button.star = CreateFrame("Button", nil, button)
            button.star:SetSize(24, 24)
            button.star:SetPoint("RIGHT", -1, 0)
            button.star.icon = button.star:CreateTexture(nil, "ARTWORK")
            button.star.icon:SetSize(14, 14)
            button.star.icon:SetPoint("CENTER")
            button.star:SetScript("OnEnter", function(self)
                button.bg:SetColorTexture(0.8, 0.65, 0.2, 0.2)
                button.text:SetTextColor(1, 0.87, 0.45, 1)
                local saved = Addon.state.settings.fontFavorites or {}
                Addon.ShowTextTooltip(self, L(Core.FontPack.IsFavorite(saved, button.fontPath) and "Remove favorite" or "Add favorite") .. "\n" .. button.fontName)
            end)
            button.star:SetScript("OnLeave", function()
                HideItemTooltip()
                button.bg:SetColorTexture(0.12, 0.22, 0.28, button.selected and 0.9 or 0)
                button.text:SetTextColor(0.8, 0.87, 0.94, 1)
            end)
            button.star:SetScript("OnClick", function()
                if CleanBoolean(SafeCall(InCombatLockdown)) ~= false then return end
                local settings = Addon.state.settings
                settings.fontFavorites = settings.fontFavorites or {}
                Core.FontPack.ToggleFavorite(settings.fontFavorites, button.fontPath)
                SaveDB()
                Addon.fontPickerHoverGen = (Addon.fontPickerHoverGen or 0) + 1
                CancelFontPreview()
                HideItemTooltip()
                Addon.PopulateFontPicker()
            end)
            button:SetScript("OnEnter", function(btn)
                btn.bg:SetColorTexture(0.8, 0.65, 0.2, 0.18)
                Addon.fontPickerHoverGen = (Addon.fontPickerHoverGen or 0) + 1
                PreviewFont(btn.fontPath)
                Addon.ShowTextTooltip(btn, btn.fontName)
            end)
            button:SetScript("OnLeave", function(btn)
                if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, btn)) == true then HideItemTooltip() end
                btn.bg:SetColorTexture(0.12, 0.22, 0.28, btn.selected and 0.9 or 0)
                local generation = Addon.fontPickerHoverGen or 0
                local function restoreIfStillAway()
                    if generation == (Addon.fontPickerHoverGen or 0) then
                        CancelFontPreview()
                    end
                end
                if C_Timer and type(C_Timer.After) == "function" then
                    C_Timer.After(0, restoreIfStillAway)
                else
                    restoreIfStillAway()
                end
            end)
            button:SetScript("OnHide", function(btn)
                if GameTooltip and (CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, btn)) == true
                    or CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, btn.star)) == true) then HideItemTooltip() end
            end)
            button:SetScript("OnClick", function(btn)
                if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, btn)) == true then HideItemTooltip() end
                SetFontPath(btn.fontPath)
                HideFontPicker()
            end)

            Addon.fontPickerButtons[index] = button
        end

        local row = math.floor((index - 1) / cols)
        local col = (index - 1) % cols
        button:SetSize(buttonWidth, buttonHeight)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", col * buttonWidth, -row * buttonHeight)
        button.fontName = font.name
        button.fontPath = font.path
        button.text:SetText(font.name)
        button.selected = Core.FontPack.Identity(font.path) == Core.FontPack.Identity(currentPath)
        button.star.icon:SetTexture("Interface\\AddOns\\DoYouNeedIt\\media\\font-star-" .. (Core.FontPack.IsFavorite(favorites, font.path) and "filled" or "outline"))
        if Core.FontPack.Identity(font.path) == Core.FontPack.Identity(currentPath) then
            button.bg:SetColorTexture(0.12, 0.22, 0.28, 0.9)
            currentRow = row
        else
            button.bg:SetColorTexture(0, 0, 0, 0)
        end
        button:Show()
    end

    for index = #fonts + 1, #(Addon.fontPickerButtons or {}) do
        Addon.fontPickerButtons[index]:Hide()
    end

    if Addon.fontPickerScroll then
        if currentRow then
            local centerOffset = math.floor(visibleRows / 2)
            local targetScroll = math.max(0, (currentRow - centerOffset) * buttonHeight)
            local maxScroll = math.max(0, rows * buttonHeight - visibleRows * buttonHeight)
            Addon.fontPickerScroll:SetVerticalScroll(math.min(targetScroll, maxScroll))
        else
            Addon.fontPickerScroll:SetVerticalScroll(0)
        end
    end
end

local function ShowFontPicker()
    if SafeCall(InCombatLockdown) == true then return end
    if not Addon.fontPickerFrame then
        BuildFontPickerFrame()
    end
    Addon.previewFont = nil
    Addon.fontPickerHoverGen = (Addon.fontPickerHoverGen or 0) + 1
    Addon.PopulateFontPicker()

    local frameLevel = (Addon.settingsFrame and Addon.settingsFrame:GetFrameLevel() or 100) + 50
    Addon.fontPickerFrame:SetFrameLevel(frameLevel)
    if Addon.fontPickerCatcher then
        Addon.fontPickerCatcher:SetFrameLevel(frameLevel - 1)
    end

    Addon.AnchorPopup(Addon.fontPickerFrame, Addon.fontDropdown, Addon.fontPickerCatcher)
    Addon.ShowPopupSafely(Addon.fontPickerFrame, Addon.fontPickerCatcher)
end

function Addon.OpenSharedFontPicker()
    local pack, field = Core.FontPack, Addon.fontDropdown
    pack.Sync()
    local open = pack.Method("OpenPicker")
    if not open or CleanBoolean(SafeCall(InCombatLockdown)) ~= false then return false end
    local settings, locale, generation = Addon.state.settings, ActiveLocale(), pack.generation
    local choices, allowed, token = {}, {}, {}
    for _, font in ipairs(pack.rows) do
        if Core.FontSupportsLocale(font.path, locale) and Addon.FontAvailable(font.path) then
            choices[#choices + 1] = {path = font.path, favorite = pack.IsFavorite(settings.fontFavorites, font.path)}
            allowed[font.path] = true
        end
    end
    if #choices == 0 then return false end
    local function selectFont(path)
        if field.sharedSelection ~= token or not CleanString(path) or not allowed[path]
            or not field:IsVisible() or Addon.state.settings ~= settings or ActiveLocale() ~= locale
            or pack.generation ~= generation or pack.Method("OpenPicker") ~= open then return false end
        if not SetFontPath(path) then return false end
        field.sharedSelection = nil
        return true
    end
    local opened = CleanBoolean(SafeCall(open, {
        owner = Addon.settingsFrame, locale = locale, size = settings.fontSize, flags = "",
        selected = pack.Resolve(pack.Preferred(settings)), choices = choices, onSelect = selectFont,
    }))
    if opened then field.sharedSelection = token end
    return opened
end

local function ToggleFontPicker()
    Addon.fontDropdown.sharedSelection = nil
    if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, Addon.fontDropdown)) then HideItemTooltip() end
    if Addon.fontPickerFrame and Addon.fontPickerFrame:IsShown() then
        HideFontPicker()
        return
    end
    SafeCall(CloseDropDownMenus)
    Addon.HideLanguagePicker()
    if CleanBoolean(SafeCall(IsShiftKeyDown)) and Addon.OpenSharedFontPicker() then return end
    ShowFontPicker()
end

function Addon.StylePopup(frame)
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(0.035, 0.055, 0.07, 0.99)
    SafeCall(frame.SetBackdropBorderColor, frame, 0.25, 0.43, 0.54, 1)
end

function Addon.ShowPopupSafely(popup, catcher)
    local ok = pcall(function()
        if catcher then catcher:Show() end
        popup:Show()
        local visible
        if type(popup.IsVisible) == "function" then visible = popup:IsVisible() else visible = popup:IsShown() end
        if not visible then error("Settings popup is hidden") end
    end)
    if not ok then
        SafeCall(popup.Hide, popup)
        if catcher then SafeCall(catcher.Hide, catcher) end
        CancelSettingsPreview()
    end
    return ok
end

function Addon.AnchorPopup(popup, trigger, catcher)
    _G.AntraktWindowLayers.Attach(Addon.frame, popup, 80)
    popup:SetClampedToScreen(true)
    popup:ClearAllPoints()
    local bottom = CleanNumber(SafeCall(trigger.GetBottom, trigger))
    local scale = CleanNumber(SafeCall(trigger.GetEffectiveScale, trigger)) or 1
    local popupScale = CleanNumber(SafeCall(popup.GetEffectiveScale, popup)) or 1
    if bottom and bottom * scale / popupScale < popup:GetHeight() + 8 then
        popup:SetPoint("BOTTOMLEFT", trigger, "TOPLEFT", 0, 4)
    else
        popup:SetPoint("TOPLEFT", trigger, "BOTTOMLEFT", 0, -4)
    end
    if catcher then
        _G.AntraktWindowLayers.Attach(Addon.frame, catcher, 79)
    end
    _G.AntraktWindowLayers.Focus(Addon.frame)
end

function Addon.SetQualityVisible(quality, enabled)
    Addon.state.settings.qualityFilters[quality] = enabled == true
    Addon.rowScrollOffset = 0
    if enabled ~= true then
        Addon.ForEachTrackedLootRow(function(row)
            if not Core.IsQualityVisible(Addon.state.settings, row)
                and (row.pendingAutoWhisper == true or row.whisperInFlight == true) then
                CancelPendingAuto(row, true)
            end
        end)
    end
    SaveDB()
    RefreshRows()
    RefreshSettingsControls()
end

function Addon.HideLanguagePicker()
    if Addon.languagePicker then Addon.languagePicker:Hide() end
    if Addon.languageCatcher then Addon.languageCatcher:Hide() end
end

function Addon.CreateFlatSettingsButton(parent, width, warning)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width, 26)
    Addon.StylePopup(button)
    button:SetBackdropColor(0.075, 0.105, 0.14, 1)
    local text = button:CreateFontString(nil, "OVERLAY")
    text:SetPoint("LEFT", 8, 0)
    text:SetPoint("RIGHT", -8, 0)
    text:SetJustifyH("CENTER")
    text:SetTextColor(0.87, 0.93, 0.98, 1)
    KeepOneLine(text)
    button:SetFontString(text)
    button:SetScript("OnEnter", function(self)
        if SafeCall(self.IsEnabled, self) == false then return end
        self:SetBackdropColor(0.11, 0.17, 0.22, 1)
        SafeCall(self.SetBackdropBorderColor, self, warning and 0.72 or 0.42, warning and 0.53 or 0.64, warning and 0.22 or 0.77, 1)
        text:SetTextColor(warning and 1 or 0.95, warning and 0.84 or 0.98, warning and 0.47 or 1, 1)
    end)
    button:SetScript("OnLeave", function(self)
        if SafeCall(self.IsEnabled, self) == false then return end
        self:SetBackdropColor(0.075, 0.105, 0.14, 1)
        SafeCall(self.SetBackdropBorderColor, self, 0.25, 0.43, 0.54, 1)
        text:SetTextColor(0.87, 0.93, 0.98, 1)
    end)
    button:SetScript("OnDisable", function(self)
        self:SetBackdropColor(0.055, 0.075, 0.095, 1)
        text:SetTextColor(0.45, 0.53, 0.60, 1)
    end)
    button:SetScript("OnEnable", function(self)
        self:SetBackdropColor(0.075, 0.105, 0.14, 1)
        text:SetTextColor(0.87, 0.93, 0.98, 1)
    end)
    return button
end

function Addon.StyleSettingsSlider(slider)
    Addon.StylePopup(slider)
    slider:SetBackdropColor(0, 0, 0, 0)
    SafeCall(slider.SetBackdropBorderColor, slider, 0, 0, 0, 0)
    slider.track = slider:CreateTexture(nil, "BACKGROUND")
    slider.track:SetPoint("LEFT", slider, "LEFT", 0, 0)
    slider.track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    slider.track:SetHeight(6)
    slider.track:SetColorTexture(0.12, 0.21, 0.28, 1)
    SafeCall(slider.SetThumbTexture, slider, "Interface\\Buttons\\WHITE8X8")
    local thumb = SafeCall(slider.GetThumbTexture, slider)
    if thumb then
        thumb:SetSize(9, 16)
        SafeCall(thumb.SetVertexColor, thumb, 0.38, 0.68, 0.84, 1)
    end
end

function Addon.CreateSettingsDropdown(name, parent, onClick)
    local button = CreateFrame("Button", name, parent, "BackdropTemplate")
    button:SetSize(SETTINGS_DROPDOWN_WIDTH, 26)
    Addon.StylePopup(button)
    button._dyniCustom = true
    button.Button = button
    button.Text = button:CreateFontString(nil, "OVERLAY")
    button.Text:SetPoint("LEFT", 10, 0)
    button.Text:SetPoint("RIGHT", -24, 0)
    button.Text:SetJustifyH("LEFT")
    KeepOneLine(button.Text)
    button.arrow = button:CreateFontString(nil, "OVERLAY")
    button.arrow:SetFont(Core.GetDefaultFont(), 12, "")
    button.arrow:SetText("v")
    button.arrow:SetPoint("RIGHT", -9, 0)
    button:RegisterForClicks("LeftButtonUp")
    button:SetScript("OnClick", function()
        if SafeCall(InCombatLockdown) == true then return end
        onClick()
    end)
    button:SetScript("OnEnter", function(self) SafeCall(self.SetBackdropBorderColor, self, 0.55, 0.75, 0.85, 1) end)
    button:SetScript("OnLeave", function(self) SafeCall(self.SetBackdropBorderColor, self, 0.25, 0.43, 0.54, 1) end)
    return button
end

function Addon.ToggleLanguagePicker()
    if SafeCall(InCombatLockdown) == true then return end
    if Addon.languagePicker and Addon.languagePicker:IsShown() then Addon.HideLanguagePicker(); return end
    HideFontPicker()
    CancelSettingsPreview()
    if not Addon.languagePicker then
        local picker = CreateFrame("Frame", "DoYouNeedItLanguagePicker", UIParent, "BackdropTemplate")
        picker:Hide()
        Addon.StylePopup(picker)
        local catcher = CreateFrame("Frame", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:EnableMouse(true)
        catcher:Hide()
        catcher:SetScript("OnMouseDown", Addon.HideLanguagePicker)
        picker:SetScript("OnHide", function() catcher:Hide(); CancelLanguagePreview() end)
        picker.buttons = {}
        Addon.languagePicker, Addon.languageCatcher = picker, catcher
        if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "DoYouNeedItLanguagePicker") end
    end
    local picker = Addon.languagePicker
    local options = Core.GetLanguageOptions()
    local size = math.min(16, Core.ResolveFontSize(12, Addon.state.settings.fontSize))
    local pitch = math.max(24, size + 8)
    picker:SetSize(252, #options * pitch + 12)
    for index, option in ipairs(options) do
        local button = picker.buttons[index]
        if not button then
            button = CreateFrame("Button", nil, picker)
            button.bg = button:CreateTexture(nil, "BACKGROUND"); button.bg:SetAllPoints()
            button.text = button:CreateFontString(nil, "OVERLAY")
            button.text:SetPoint("LEFT", 10, 0); button.text:SetPoint("RIGHT", -24, 0)
            button.text:SetJustifyH("LEFT"); KeepOneLine(button.text)
            button.check = button:CreateTexture(nil, "OVERLAY")
            button.check:SetSize(14, 14)
            button.check:SetPoint("RIGHT", -7, 0)
            button:SetScript("OnEnter", function(self)
                Addon.languageHoverGeneration = (Addon.languageHoverGeneration or 0) + 1
                self.bg:SetColorTexture(0.8, 0.65, 0.2, 0.18)
                PreviewLanguage(self.value)
            end)
            button:SetScript("OnLeave", function(self)
                self.bg:SetColorTexture(0.12, 0.22, 0.28, self.selected and 0.9 or 0)
                local generation = Addon.languageHoverGeneration
                local function restore()
                    if Addon.languageHoverGeneration == generation then CancelLanguagePreview() end
                end
                if C_Timer and C_Timer.After then C_Timer.After(0, restore) else restore() end
            end)
            button:SetScript("OnClick", function(self) SetForceLocale(self.value); Addon.HideLanguagePicker() end)
            picker.buttons[index] = button
        end
        button.value = option.value
        button.selected = Addon.state.settings.forceLocale == option.value
        button:SetSize(240, pitch); button:ClearAllPoints(); button:SetPoint("TOPLEFT", 6, -6 - (index - 1) * pitch)
        local locale = Core.ResolveActiveLocale(option.value, ClientLocale())
        local label = LanguageDisplayLabel(option)
        local labelLocale = option.value == "auto" and ActiveLocale() or locale
        if option.value == "auto" and locale == "zhTW" then labelLocale = "zhTW" end
        local font = Addon.LocaleFont(Core.GetDefaultFont(), locale)
        font = Addon.FontForText(font, label, labelLocale)
        local englishNames = {
            auto = "Automatic (game language)", enUS = "English", deDE = "German", esES = "Spanish (Spain)",
            esMX = "Spanish (Latin America)", frFR = "French", itIT = "Italian", ptBR = "Portuguese (Brazil)",
            ruRU = "Russian", koKR = "Korean", zhCN = "Chinese (Simplified)", zhTW = "Chinese (Traditional)",
        }
        if not font or not Core.FontSupportsText(font, label, labelLocale)
            or not Addon.ApplyRegionFont(button.text, font, size, "") then
            label = englishNames[option.value] or option.value
            Addon.ApplyRegionFont(button.text, Core.GetDefaultFont(), size, "")
        end
        button.text:SetText(label)
        button.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        if button.selected then button.check:Show() else button.check:Hide() end
        button.bg:SetColorTexture(0.12, 0.22, 0.28, button.selected and 0.9 or 0)
        button:Show()
    end
    Addon.AnchorPopup(picker, Addon.languageDropdown, Addon.languageCatcher)
    Addon.ShowPopupSafely(picker, Addon.languageCatcher)
end

-- Leaving settings saves a real editor draft. The construction-time Hide
-- happens before the editor is populated, so an uninitialized field is clean.
function Addon.CommitFocusedWhisperTemplate()
    if Addon.whisperEditBox and not Addon.committingWhisperTemplate
        and (Addon.whisperTemplateFocused or (Addon.whisperEditorSavedValue ~= nil and Addon.state
            and Addon.whisperEditBox:GetText() ~= Addon.whisperEditorSavedValue)) then
        Addon.committingWhisperTemplate = true
        Addon.whisperTemplateFocused = false
        Addon.whisperResetArmedAt = nil
        SetWhisperTemplate(Addon.whisperEditBox:GetText())
        Addon.committingWhisperTemplate = false
    end
end

function Addon.EnterLootMode()
    local leavingSettings = Addon.contentMode == "settings" or (Addon.settingsFrame and Addon.settingsFrame:IsShown())
    if leavingSettings then
        Addon.CommitFocusedWhisperTemplate()
        Addon.CommitSliderChanges()
        -- An armed template reset belongs to the settings screen.
        Addon.whisperResetArmedAt = nil
        HideFontPicker()
        Addon.HideLanguagePicker()
        SafeCall(CloseDropDownMenus)
        CancelSettingsPreview()
    end
    Addon.contentMode = "loot"
    if Addon.settingsFrame and Addon.settingsFrame:IsShown() then
        Addon.settingsFrame:Hide()
    end
end

function Addon.CloseSettings()
    Addon.EnterLootMode()
    RefreshRows()
end

CreateSettingsUI = function()
    if Addon.settingsFrame then
        return
    end

    if not Addon.frame then
        CreateUI()
    end

    local frame = CreateFrame("Frame", "DoYouNeedItSettingsFrame", Addon.frame)
    frame:SetSize(Addon.frame:GetWidth() - 32, Addon.frame:GetHeight() - 56)
    frame:SetPoint("TOPLEFT", Addon.frame, "TOPLEFT", 16, -44)
    frame:SetFrameLevel((Addon.frame and Addon.frame:GetFrameLevel() or 0) + 5)
    frame:EnableMouse(true)
    frame:SetScript("OnHide", function()
        if Addon.linkFrame then Addon.linkFrame:Hide() end
        Addon.CommitFocusedWhisperTemplate()
        if GameTooltip and (CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, frame.autoCheck)) == true
            or CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, frame.autoCheckLabelButton)) == true) then
            HideItemTooltip()
        end
        HideFontPicker()
        Addon.HideLanguagePicker()
        CancelSettingsPreview()
    end)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -2)
    frame.title:SetWidth(300)
    KeepOneLine(frame.title)
    frame.title:SetText(L("Settings"))
    frame.title:SetTextColor(0.87, 0.94, 1, 1)
    frame.title:SetJustifyH("LEFT")
    RegisterFontString(frame.title, 14, "", true, nil, 16)
    Addon.settingsTitle = frame.title

    frame.whispersSurface = frame:CreateTexture(nil, "BACKGROUND")
    frame.whispersSurface:SetColorTexture(0.045, 0.065, 0.085, 0.95)
    frame.appearanceSurface = frame:CreateTexture(nil, "BACKGROUND")
    frame.appearanceSurface:SetColorTexture(0.045, 0.065, 0.085, 0.95)
    for _, surface in ipairs({frame.whispersSurface, frame.appearanceSurface}) do
        local band = frame:CreateTexture(nil, "BORDER")
        band:SetPoint("TOPLEFT", surface, "TOPLEFT", 0, 0)
        band:SetPoint("TOPRIGHT", surface, "TOPRIGHT", 0, 0)
        band:SetHeight(20)
        band:SetColorTexture(0.075, 0.105, 0.14, 0.95)
        local accent = frame:CreateTexture(nil, "ARTWORK")
        accent:SetPoint("TOPLEFT", band, "TOPLEFT", 0, 0)
        accent:SetSize(2, 20)
        accent:SetColorTexture(0.22, 0.62, 0.82, 0.9)
    end

    local function sectionLabel(key)
        local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetWidth(470)
        text:SetText(L(key))
        text:SetTextColor(0.78, 0.89, 0.96, 1)
        text:SetJustifyH("LEFT")
        KeepOneLine(text)
        RegisterFontString(text, 12, nil, true, nil, 14)
        return text
    end
    frame.whispersHeading = sectionLabel("Whispers")
    frame.appearanceHeading = sectionLabel("Appearance")
    frame.whispersRule = frame:CreateTexture(nil, "ARTWORK")
    frame.whispersRule:SetSize(480, 1)
    frame.whispersRule:SetColorTexture(0.26, 0.34, 0.42, 0.4)
    frame.appearanceRule = frame:CreateTexture(nil, "ARTWORK")
    frame.appearanceRule:SetSize(480, 1)
    frame.appearanceRule:SetColorTexture(0.26, 0.34, 0.42, 0.55)
    frame.whisperHelp = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.whisperHelp:SetWidth(370)
    frame.whisperHelp:SetJustifyH("LEFT")
    frame.whisperHelp:SetTextColor(0.51, 0.61, 0.70, 1)
    frame.whisperHelp:SetText(L("Use {item} for the dropped item."))
    KeepOneLine(frame.whisperHelp)
    RegisterFontString(frame.whisperHelp, 10, nil, true, nil, 10)

    frame.headerRule = frame:CreateTexture(nil, "BACKGROUND")
    frame.headerRule:SetColorTexture(0.26, 0.34, 0.42, 0.55)
    frame.headerRule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -28)
    frame.headerRule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -28)
    frame.headerRule:SetHeight(1)

    local y = -44
    frame.autoCheck = CreateFrame("CheckButton", nil, frame, "BackdropTemplate")
    Addon.StylePopup(frame.autoCheck)
    SafeCall(frame.autoCheck.SetCheckedTexture, frame.autoCheck, "Interface\\RaidFrame\\ReadyCheck-Ready")
    frame.autoCheck:SetSize(24, 24)
    frame.autoCheck:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, y)
    frame.autoCheck:SetScript("OnClick", function(check)
        SetAutoWhisper(check:GetChecked() == true)
    end)
    frame.autoCheck:SetScript("OnEnter", function(check)
        Addon.ShowTextTooltip(check, L("Only eligible new drops. Off by default."))
    end)
    frame.autoCheck:SetScript("OnLeave", HideItemTooltip)
    Addon.autoCheck = frame.autoCheck

    frame.autoCheckLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.autoCheckLabel:SetPoint("LEFT", frame.autoCheck, "RIGHT", 4, 0)
    frame.autoCheckLabel:SetWidth(330)
    frame.autoCheckLabel:SetJustifyH("LEFT")
    frame.autoCheckLabel:SetTextColor(0.87, 0.93, 0.98, 1)
    KeepOneLine(frame.autoCheckLabel)
    RegisterFontString(frame.autoCheckLabel, 12, nil, true)
    Addon.autoCheckLabel = frame.autoCheckLabel
    frame.autoCheckLabelButton = CreateFrame("Button", nil, frame)
    frame.autoCheckLabelButton:SetPoint("LEFT", frame.autoCheck, "RIGHT", 0, 0)
    frame.autoCheckLabelButton:SetSize(338, 24)
    frame.autoCheckLabelButton:SetScript("OnClick", function()
        SetAutoWhisper(Addon.state.settings.autoWhisper ~= true)
    end)
    frame.autoCheckLabelButton:SetScript("OnEnter", function(self)
        frame.autoCheckLabel:SetTextColor(1, 0.86, 0.48, 1)
        Addon.ShowTextTooltip(self, L("Only eligible new drops. Off by default."))
    end)
    frame.autoCheckLabelButton:SetScript("OnLeave", function()
        frame.autoCheckLabel:SetTextColor(0.87, 0.93, 0.98, 1)
        HideItemTooltip()
    end)


    y = y - 34
    frame.delayLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.delayLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.delayLabel:SetWidth(SETTINGS_LABEL_WIDTH)
    frame.delayLabel:SetTextColor(0.67, 0.76, 0.84, 1)
    frame.delayLabel:SetJustifyH("LEFT")
    KeepOneLine(frame.delayLabel)
    RegisterFontString(frame.delayLabel, 12, nil, true, nil, 12)
    Addon.delayLabel = frame.delayLabel

    frame.delaySlider = CreateFrame("Slider", "DoYouNeedItDelaySlider", frame, "OptionsSliderTemplate,BackdropTemplate")
    frame.delaySlider:SetPoint("TOPLEFT", frame, "TOPLEFT", SETTINGS_CONTROL_X, y - 4)
    frame.delaySlider:SetSize(SETTINGS_SLIDER_WIDTH, 24)
    Addon.StyleSettingsSlider(frame.delaySlider)
    frame.delaySlider:SetMinMaxValues(3, 30)
    frame.delaySlider:SetValueStep(1)
    if frame.delaySlider.SetObeyStepOnDrag then
        frame.delaySlider:SetObeyStepOnDrag(true)
    end
    frame.delaySlider:SetScript("OnValueChanged", function(_, value)
        if Addon.updatingControls then
            return
        end
        SetDelay(math.floor((tonumber(value) or 10) + 0.5), true, true)
    end)
    -- Slider ticks apply instantly on screen but reach SavedVariables only on
    -- release (or when settings close), so a single drag is one disk write.
    frame.delaySlider:SetScript("OnMouseUp", function()
        Addon.CommitSliderChanges()
    end)
    Addon.delaySlider = frame.delaySlider

    frame.delayValue = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.delayValue:SetPoint("LEFT", frame.delaySlider, "RIGHT", 12, 0)
    frame.delayValue:SetWidth(40)
    frame.delayValue:SetJustifyH("LEFT")
    RegisterFontString(frame.delayValue, 12, nil, true)
    Addon.delayValue = frame.delayValue

    y = y - 39
    frame.whisperLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.whisperLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.whisperLabel:SetWidth(SETTINGS_LABEL_WIDTH)
    frame.whisperLabel:SetTextColor(0.67, 0.76, 0.84, 1)
    frame.whisperLabel:SetJustifyH("LEFT")
    KeepOneLine(frame.whisperLabel)
    RegisterFontString(frame.whisperLabel, 12, nil, true, nil, 12)
    Addon.whisperLabel = frame.whisperLabel

    frame.whisperEditBox = CreateFrame("EditBox", "DoYouNeedItWhisperEditBox", frame, "BackdropTemplate")
    Addon.StylePopup(frame.whisperEditBox)
    frame.whisperEditBox:SetBackdropColor(0.055, 0.085, 0.11, 1)
    SafeCall(frame.whisperEditBox.SetTextInsets, frame.whisperEditBox, 8, 8, 0, 0)
    frame.whisperEditBox:SetPoint("TOPLEFT", frame, "TOPLEFT", SETTINGS_CONTROL_X, y - 3)
    frame.whisperEditBox:SetSize(SETTINGS_EDITBOX_WIDTH, 22)
    if frame.whisperEditBox.SetAutoFocus then
        frame.whisperEditBox:SetAutoFocus(false)
    end
    if frame.whisperEditBox.SetMaxLetters then
        frame.whisperEditBox:SetMaxLetters(Core.MAX_WHISPER_TEMPLATE_LENGTH)
    end
    frame.whisperEditBox:SetScript("OnEditFocusGained", function()
        Addon.whisperTemplateFocused = true
    end)
    frame.whisperEditBox:SetScript("OnTextChanged", function(editBox, userInput)
        if userInput then
            Addon.whisperResetArmedAt = nil
            if frame.whisperResetButton then frame.whisperResetButton:SetText(L("Reset")) end
        end
        if editBox.dyniApplyingTextFont then return end
        local font = Addon.FontForText(StableSettingsFont(), SafeCall(editBox.GetText, editBox), ActiveLocale())
        local _, size = SafeCall(editBox.GetFont, editBox)
        size = CleanNumber(size) or 12
        if font and not Addon.RegionFontMatches(editBox, font, size, "") then
            local cursor = CleanNumber(SafeCall(editBox.GetCursorPosition, editBox))
            editBox.dyniApplyingTextFont = true
            Addon.ApplyRegionFont(editBox, font, size, "")
            editBox.dyniApplyingTextFont = nil
            if cursor then SafeCall(editBox.SetCursorPosition, editBox, cursor) end
        end
    end)
    frame.whisperEditBox:SetScript("OnEnterPressed", function(editBox)
        if Addon.committingWhisperTemplate then
            return
        end
        Addon.committingWhisperTemplate = true
        Addon.whisperTemplateFocused = false
        Addon.whisperResetArmedAt = nil
        SetWhisperTemplate(editBox:GetText())
        SafeCall(editBox.ClearFocus, editBox)
        Addon.committingWhisperTemplate = false
    end)
    frame.whisperEditBox:SetScript("OnEditFocusLost", function(editBox)
        if Addon.committingWhisperTemplate then
            return
        end
        Addon.committingWhisperTemplate = true
        Addon.whisperTemplateFocused = false
        Addon.whisperResetArmedAt = nil
        SetWhisperTemplate(editBox:GetText())
        Addon.committingWhisperTemplate = false
    end)
    frame.whisperEditBox:SetScript("OnEscapePressed", function(editBox)
        Addon.whisperTemplateFocused = false
        local template = Core.GetWhisperTemplateForLocale(Addon.state.settings, ActiveLocale())
        editBox:SetText(template)
        Addon.whisperEditorSavedValue = template
        SafeCall(editBox.ClearFocus, editBox)
    end)
    frame.whisperEditBox:HookScript("OnEditFocusGained", function(self)
        SafeCall(self.SetBackdropBorderColor, self, 0.42, 0.68, 0.84, 1)
    end)
    frame.whisperEditBox:HookScript("OnEditFocusLost", function(self)
        SafeCall(self.SetBackdropBorderColor, self, 0.25, 0.43, 0.54, 1)
    end)
    RegisterFontString(frame.whisperEditBox, 12, nil, true, true)
    Addon.whisperEditBox = frame.whisperEditBox

    frame.whisperResetButton = Addon.CreateFlatSettingsButton(frame, 100, true)
    frame.whisperResetButton:SetPoint("LEFT", frame.whisperEditBox, "RIGHT", 8, 0)
    frame.whisperResetButton:SetScript("OnClick", function()
        -- Two-click reset: the first click arms ("Reset?"), the second
        -- inside 5s restores the default; typing disarms.
        local armedAt = tonumber(Addon.whisperResetArmedAt)
        local now = Now()
        if armedAt and type(now) == "number" and now - armedAt <= 5 then
            Addon.whisperResetArmedAt = nil
            Addon.whisperTemplateFocused = false
            SetWhisperTemplate(nil)
            SafeCall(frame.whisperEditBox.ClearFocus, frame.whisperEditBox)
        else
            Addon.whisperResetArmedAt = Now()
            Addon.whisperTemplateFocused = false
            frame.whisperResetButton:SetText(L("Reset") .. "?")
        end
    end)
    RegisterButtonFont(frame.whisperResetButton, 11, nil, true, 11)
    Addon.whisperResetButton = frame.whisperResetButton

    y = y - 39
    frame.languageLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.languageLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.languageLabel:SetWidth(SETTINGS_LABEL_WIDTH)
    frame.languageLabel:SetTextColor(0.67, 0.76, 0.84, 1)
    frame.languageLabel:SetJustifyH("LEFT")
    KeepOneLine(frame.languageLabel)
    RegisterFontString(frame.languageLabel, 12, nil, true, nil, 12)
    Addon.languageLabel = frame.languageLabel

    frame.languageDropdown = Addon.CreateSettingsDropdown("DoYouNeedItLanguageDropdown", frame, Addon.ToggleLanguagePicker)
    frame.languageDropdown:SetPoint("TOPLEFT", frame, "TOPLEFT", SETTINGS_CONTROL_X, y - 8)
    Addon.languageDropdown = frame.languageDropdown

    y = y - 39
    frame.fontLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.fontLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.fontLabel:SetWidth(SETTINGS_LABEL_WIDTH)
    frame.fontLabel:SetTextColor(0.67, 0.76, 0.84, 1)
    frame.fontLabel:SetJustifyH("LEFT")
    KeepOneLine(frame.fontLabel)
    RegisterFontString(frame.fontLabel, 12, nil, true, nil, 12)
    Addon.fontLabel = frame.fontLabel

    frame.fontDropdown = Addon.CreateSettingsDropdown("DoYouNeedItFontDropdown", frame, ToggleFontPicker)
    frame.fontDropdown:SetPoint("TOPLEFT", frame, "TOPLEFT", SETTINGS_CONTROL_X, y - 8)
    frame.fontDropdown:HookScript("OnEnter", function(control)
        if Core.FontPack.Method("OpenPicker") then
            local hint = CleanString(SafeCall(Core.FontPack.Method("PickerHint"), ActiveLocale()))
            if hint and #hint <= 256 and not hint:find("[|%c]") then Addon.ShowTextTooltip(control, hint) end
        end
    end)
    local function hideHint(control)
        if GameTooltip and CleanBoolean(SafeCall(GameTooltip.IsOwned, GameTooltip, control)) then HideItemTooltip() end
    end
    frame.fontDropdown:HookScript("OnLeave", hideHint)
    frame.fontDropdown:HookScript("OnHide", function(control) control.sharedSelection = nil; hideHint(control) end)
    Addon.fontDropdown = frame.fontDropdown

    y = y - 39
    frame.fontSizeLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.fontSizeLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.fontSizeLabel:SetWidth(SETTINGS_LABEL_WIDTH)
    frame.fontSizeLabel:SetTextColor(0.67, 0.76, 0.84, 1)
    frame.fontSizeLabel:SetJustifyH("LEFT")
    KeepOneLine(frame.fontSizeLabel)
    RegisterFontString(frame.fontSizeLabel, 12, nil, true, nil, 12)
    Addon.fontSizeLabel = frame.fontSizeLabel

    frame.fontSizeSlider = CreateFrame("Slider", "DoYouNeedItFontSizeSlider", frame, "OptionsSliderTemplate,BackdropTemplate")
    frame.fontSizeSlider:SetPoint("TOPLEFT", frame, "TOPLEFT", SETTINGS_CONTROL_X, y - 4)
    frame.fontSizeSlider:SetSize(SETTINGS_SLIDER_WIDTH, 24)
    Addon.StyleSettingsSlider(frame.fontSizeSlider)
    frame.fontSizeSlider:SetMinMaxValues(8, 24)
    frame.fontSizeSlider:SetValueStep(1)
    if frame.fontSizeSlider.SetObeyStepOnDrag then
        frame.fontSizeSlider:SetObeyStepOnDrag(true)
    end
    frame.fontSizeSlider:SetScript("OnValueChanged", function(_, value)
        if Addon.updatingControls then
            return
        end
        SetFontSize(math.floor((tonumber(value) or 12) + 0.5), true)
    end)
    -- See the delay slider above: ticks preview, release persists.
    frame.fontSizeSlider:SetScript("OnMouseUp", function()
        Addon.CommitSliderChanges()
    end)
    Addon.fontSizeSlider = frame.fontSizeSlider

    frame.fontSizeValue = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.fontSizeValue:SetPoint("LEFT", frame.fontSizeSlider, "RIGHT", 12, 0)
    frame.fontSizeValue:SetWidth(40)
    frame.fontSizeValue:SetJustifyH("LEFT")
    RegisterFontString(frame.fontSizeValue, 12, nil, true)
    Addon.fontSizeValue = frame.fontSizeValue

    frame.fontWarning = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.fontWarning:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -304)
    frame.fontWarning:SetWidth(460)
    frame.fontWarning:SetJustifyH("LEFT")
    KeepOneLine(frame.fontWarning)
    frame.fontWarning:SetTextColor(1, 0.6, 0.2)
    RegisterFontString(frame.fontWarning, 11, nil, true)
    Addon.fontWarning = frame.fontWarning

    frame.qualityHeading = sectionLabel("Item quality")
    frame.qualityButtons = {}
    for quality = 0, 6 do
        local value = quality
        local row = CreateFrame("Button", nil, frame)
        row:SetSize(144, 24)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.box = CreateFrame("Frame", nil, row, "BackdropTemplate")
        row.box:SetSize(16, 16)
        row.box:SetPoint("LEFT", 2, 0)
        Addon.StylePopup(row.box)
        row.check = row.box:CreateTexture(nil, "OVERLAY")
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.check:SetSize(20, 20)
        row.check:SetPoint("CENTER", row.box, "CENTER", 0, 0)
        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetPoint("LEFT", 26, 0)
        row.text:SetWidth(118)
        row.text:SetJustifyH("LEFT")
        RegisterFontString(row.text, 12, nil, true, nil, 12)
        row:SetScript("OnClick", function()
            Addon.SetQualityVisible(value, not Addon.state.settings.qualityFilters[value])
            row.check:SetShown(Addon.state.settings.qualityFilters[value])
        end)
        frame.qualityButtons[quality + 1] = row
    end
    -- Settings stays readable and compact independently of the loot text size.
    for _, entry in ipairs(Addon.fontStrings) do
        local parent = entry.fontString
        while parent and parent ~= frame do parent = SafeCall(parent.GetParent, parent) end
        if parent == frame then entry.maxSize = math.min(entry.maxSize or 12, 12) end
    end
    Addon.settingsFrame = frame
    frame:Hide()
    RefreshSettingsControls()
    ApplyCurrentFont()
end

OpenSettings = function()
    Core.FontPack.RefreshMetadata()
    CreateUI()
    CreateSettingsUI()
    Addon.contentMode = "settings"
    Addon.frame:Show()
    Addon.settingsFrame:Show()
    RefreshRows()
    RefreshSettingsControls()
    if Core.FontPack.registerNotice then Core.FontPack.registerNotice() end
    _G.AntraktWindowLayers.Focus(Addon.frame)
end

local function CancelAllPendingAuto(cancelManual)
    if type(Addon.state) ~= "table" then
        return
    end

    -- Drop queued automatic rows with the flags below; an armed pump then
    -- finds an empty queue and stops by itself.
    Addon.autoWhisperQueue = {}
    Addon.ForEachTrackedLootRow(function(row)
        CancelPendingAuto(row, cancelManual)
    end)
end

SetAutoWhisper = function(enabled)
    Addon.state.settings.autoWhisper = enabled == true
    if not Addon.state.settings.autoWhisper then
        CancelAllPendingAuto()
    end
    SaveDB()
    RefreshRows()
    RefreshSettingsControls()
end

SetDelay = function(value, quiet, previewOnly)
    local number = tonumber(value)
    if previewOnly then
        -- See SetFontSize: drag ticks stage here, release/close commits.
        Addon.sliderPreview = Addon.sliderPreview or {}
        local bounds = Addon.state.settings
        Addon.sliderPreview.delay = math.floor(math.min(bounds.maxDelay, math.max(bounds.minDelay, number or bounds.autoDelay)) + 0.5)
        RefreshRows()
        RefreshSettingsControls()
        return
    end
    local old = Addon.state.settings.autoDelay
    Addon.state.settings.autoDelay = number or old
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    SaveDB()
    RefreshRows()
    RefreshSettingsControls()
    if not quiet and Addon.state.settings.autoDelay ~= number then
        Print("delay must be between " .. Addon.state.settings.minDelay .. " and " .. Addon.state.settings.maxDelay .. " seconds")
    end
end

SetWhisperTemplate = function(value)
    -- Clean localized/preview text is a view of the default, not a custom edit.
    if type(value) ~= "string" or not value:match("%S") then
        Addon.state.settings.whisperTemplate = Core.DEFAULT_WHISPER_TEMPLATE
        Addon.state.settings.whisperTemplateMode = "auto"
    elseif value ~= Addon.whisperEditorSavedValue then
        Addon.state.settings.whisperTemplate = Core.NormalizeWhisperTemplate(value)
        Addon.state.settings.whisperTemplateMode = "custom"
    end
    Addon.state.settings = Core.NormalizeSettings(Addon.state.settings)
    if Addon.whisperEditBox then
        local template = Core.GetWhisperTemplateForLocale(Addon.state.settings, ActiveLocale())
        Addon.whisperEditBox:SetText(template)
        Addon.whisperEditorSavedValue = template
    end
    SaveDB()
    RefreshSettingsControls()
end

-- In-game self-check for human verification: out-of-combat only, read-only,
-- never drives real loot. Prints a short human summary plus chunked DYNI1:
-- machine-readable key=value lines, and persists one compact report to the
-- dedicated _G.DoYouNeedItSelfTest table (never DoYouNeedItDB.diagnostics,
-- which keeps its debug-off purge privacy semantics).
function Addon.RunSelfTest(mode)
    local sub = string.lower(CleanString(mode) or "")
    if sub == "stop" or Addon.selfTestActive == true then
        Addon.selfTestActive = false
        Addon.HideSelfTestCopy()
        Addon.selfTestCopyPendingAfterCombat = false
        Addon.selfTestCopyText = nil
        _G.DoYouNeedItSelfTest = nil
        Print("selftest stopped; stored report discarded")
        return
    end
    if CleanBoolean(SafeCall(InCombatLockdown)) == true then
        Print("selftest needs out-of-combat; run /dyni selftest after combat ends")
        return
    end
    Addon.selfTestActive = true

    local build = CleanString(Core.VERSION) or "unknown"
    -- WHY C_AddOns: the bare GetAddOnMetadata global is gone in Midnight;
    -- only C_AddOns.GetAddOnMetadata exists. Guarded read, "unknown" fallback.
    local tocVersion = "unknown"
    local metadataTable = C_AddOns
    if type(metadataTable) == "table" and type(metadataTable.GetAddOnMetadata) == "function" then
        tocVersion = CleanString(SafeCall(metadataTable.GetAddOnMetadata, Addon.name, "Version")) or "unknown"
    end
    local _ignoredA, _ignoredB, _ignoredC, interfaceBuild = SafeCall(GetBuildInfo)
    local iface = CleanNumber(interfaceBuild) or 0
    local clientLocale = ClientLocale()
    local activeLocale = CleanString(ActiveLocale()) or "unknown"

    local dbOk = type(DoYouNeedItDB) == "table"
    local settings = Addon.state and Addon.state.settings
    local settingsOk = type(settings) == "table"
        and CleanNumber(settings.autoDelay) ~= nil
        and CleanBoolean(settings.autoWhisper) ~= nil

    local storedPosition = dbOk and DoYouNeedItDB.windowPosition
    local storedOk = dbOk and (storedPosition == nil or Addon.NormalizeWindowPosition(storedPosition) ~= nil)
    local liveWidth, liveHeight = WINDOW_WIDTH, WINDOW_HEIGHT
    local livePoint, liveRelative, liveRelativePoint, liveX, liveY
    if Addon.frame then
        liveWidth = SafeCall(Addon.frame.GetWidth, Addon.frame) or liveWidth
        liveHeight = SafeCall(Addon.frame.GetHeight, Addon.frame) or liveHeight
        livePoint, liveRelative, liveRelativePoint, liveX, liveY = SafeCall(Addon.frame.GetPoint, Addon.frame)
    end
    liveWidth = CleanNumber(liveWidth) or 0
    liveHeight = CleanNumber(liveHeight) or 0
    local cleanX, cleanY = CleanNumber(liveX), CleanNumber(liveY)
    local liveOk = CleanString(livePoint) ~= nil
        and (liveRelative == nil or liveRelative == UIParent)
        and cleanX ~= nil and cleanY ~= nil
        and math.abs(cleanX) <= 10000 and math.abs(cleanY) <= 10000
    local geomOk = storedOk and liveOk

    -- The "2" suffix is concatenated so this file carries no literal
    -- second slash name (the static suite forbids the joined form).
    local secondSlash = rawget(_G, "SLASH_DOYOUNEEDIT" .. "2")
    local slashOk = CleanString(SLASH_DOYOUNEEDIT1) == "/dyni"
        and type(SlashCmdList) == "table"
        and type(SlashCmdList.DOYOUNEEDIT) == "function"
        and secondSlash == nil

    -- Reuse the RecordDiagnostic sanitizer as the buffer health probe: NaN,
    -- infinite, or non-scalar fields are dropped there, so any lost field
    -- means the in-memory buffer is unhealthy. Stages are counted by name
    -- only; no diagnostic payload leaves this summary.
    local diagnostics = Addon.diagnostics
    local diagCount = (type(diagnostics) == "table" and #diagnostics) or 0
    local diagHealthy = type(diagnostics) == "table"
    local stageCounts = {}
    local stageTotal = 0
    if type(diagnostics) == "table" then
        for index = 1, diagCount do
            local entry = diagnostics[index]
            if type(entry) ~= "table" then
                diagHealthy = false
            else
                local probe = Core.RecordDiagnostic({}, entry, MAX_DIAGNOSTICS)
                local wantFields, keptFields = 0, 0
                for wantKey in pairs(entry) do wantFields = wantFields + 1 end
                if type(probe) == "table" then
                    for keptKey in pairs(probe) do keptFields = keptFields + 1 end
                end
                if type(probe) ~= "table" or keptFields < wantFields then
                    diagHealthy = false
                end
                local stage = CleanString(entry.stage) or "unknown"
                stage = string.sub(stage, 1, 40):gsub("%s", "_")
                if stageCounts[stage] == nil then
                    if stageTotal >= 24 then
                        stage = "other"
                    else
                        stageTotal = stageTotal + 1
                    end
                end
                stageCounts[stage] = (stageCounts[stage] or 0) + 1
            end
        end
    end

    local cacheEntries = CountEquipmentCacheEntries()
    local pendingBuckets = 0
    if type(Addon.pendingItems) == "table" then
        for pendingKey in pairs(Addon.pendingItems) do pendingBuckets = pendingBuckets + 1 end
    end

    BuildRoster()
    local rosterSize = #(Addon.rosterEntries or {})
    local inRaid = CleanBoolean(SafeCall(IsInRaid)) == true
    local inGroup = inRaid or CleanBoolean(SafeCall(IsInGroup)) == true
    local groupKind = inRaid and "raid" or (inGroup and "party" or "solo")

    -- Existing counters only: queue depths, throttle streak, and generation
    -- liveness numbers. No new counters are introduced anywhere.
    local scanQueue = #(Addon.equipmentScanQueue or {})
    local inspectQueue = #(Addon.inspectQueue or {})
    local inspectActive = Addon.inspectActive ~= nil
    local autoQueue = #(Addon.autoWhisperQueue or {})
    local whisperStreak = CleanNumber(Addon.fastWhisperStreak) or 0
    local lastSentAt = CleanNumber(Addon.lastWhisperSentAt) or 0
    local sessionRows = (Addon.state and #(Addon.state.sessionRows or {})) or 0
    local sessionAll = (Addon.state and #(Addon.state.sessionAllRows or {})) or 0
    local historyGroups = (Addon.state and #(Addon.state.history or {})) or 0
    local scanScheduled = Addon.equipmentScanScheduled == true
    local inspectGen = CleanNumber(Addon.inspectGeneration) or 0
    local lootGen = CleanNumber(Addon.lootGeneration) or 0

    -- Demo render phase: isolated demo rows through the real client render
    -- path (window, fonts, geometry, tooltips), then full cleanup. Live
    -- history, session, whisper queue, and pending loot are only read, never
    -- written: rows are built on a detached state like /dyni test examples,
    -- so inspect, whisper, history, and chat pipelines are never entered.
    -- Skipped while the settings screen owns the window (EnterLootMode
    -- would commit and close the user's settings draft).
    local demoStatus, demoReason = "skipped", "settings-open"
    local demoBuilt, demoRendered = 0, 0
    local demoCleaned, demoUntouched = true, true
    if Addon.contentMode ~= "settings" then
        demoCleaned, demoUntouched = false, false
        local histBefore = #(Addon.state and Addon.state.history or {})
        local sessBefore = #(Addon.state and Addon.state.sessionRows or {})
        local sessAllBefore = #(Addon.state and Addon.state.sessionAllRows or {})
        local autoqBefore = #(Addon.autoWhisperQueue or {})
        local pendingBefore = 0
        if type(Addon.pendingItems) == "table" then
            for demoKey in pairs(Addon.pendingItems) do pendingBefore = pendingBefore + 1 end
        end
        local viewBefore, histIndexBefore, scrollBefore = Addon.selectedView, Addon.selectedHistoryIndex, Addon.rowScrollOffset
        local demoBefore = Addon.demoRows
        local wasShown = Addon.frame and CleanBoolean(SafeCall(Addon.frame.IsShown, Addon.frame)) == true or false
        local phaseOk = pcall(function()
            CreateUI()
            local demoState = Core.CreateState(Addon.state.settings)
            local function addDemoRow(entry, askable)
                entry.isTest = true
                entry.instanceName = Addon.currentInstanceName or SafeInstanceName()
                entry.timestamp = Now()
                entry.unsafe = false
                return Core.AddVisibleRow(demoState, entry, askable)
            end
            addDemoRow({
                looter = "Demolooter",
                itemLink = "|cff0070dd|Hitem:49101:::::::::::::|h[Demo Askable Axe]|h|r",
                equipLoc = "INVTYPE_WEAPON",
                itemID = 49101,
                reason = "candidate",
                statusKey = "test_row",
                equippedText = "Equipped: |cff1eff00|Hitem:25:::::::::::::|h[Worn Shortsword]|h|r",
                tradeStatusKey = "trade_likely",
            }, true)
            addDemoRow({
                looter = "Demolooter",
                itemLink = "|cffa335ee|Hitem:49102:::::::::::::|h[Demo Bound Chest]|h|r",
                equipLoc = "INVTYPE_CHEST",
                itemID = 49102,
                reason = "bind_on_pickup",
                statusKey = "bind_on_pickup",
                equippedText = UNKNOWN_EQUIPPED,
                tradeStatusKey = "trade_unknown",
            }, false)
            addDemoRow({
                looter = "Демолутер",
                itemLink = "|cffa335ee|Hitem:49103:::::::::::::|h[Тестовый меч]|h|r",
                equipLoc = "INVTYPE_WEAPON",
                itemID = 49103,
                reason = "candidate",
                statusKey = "test_row",
                equippedText = UNKNOWN_EQUIPPED,
                tradeStatusKey = "trade_likely",
            }, true)
            addDemoRow({
                looter = "Demolooter",
                itemLink = "|cffa335ee|Hitem:49104::::::::120:253::5:1:2:3:4:5|h[Demo Long Link Item With A Very Long Name]|h|r",
                equipLoc = "INVTYPE_CLOAK",
                itemID = 49104,
                reason = "candidate",
                statusKey = "test_row",
                equippedText = UNKNOWN_EQUIPPED,
                tradeStatusKey = "trade_unknown",
            }, false)
            demoBuilt = #(demoState.allRows or {})
            if demoBuilt ~= 4 then
                error("demo build mismatch")
            end
            Addon.demoRows = demoState.allRows
            Addon.selectedView = "current"
            Addon.selectedHistoryIndex = nil
            Addon.rowScrollOffset = 0
            Addon.EnterLootMode()
            local expectedRows = NewestRowsWindow(RowsForSelectedView())
            RefreshRows()
            Addon.frame:Show()
            demoRendered = 0
            local firstLink, firstOwner = nil, nil
            for index = 1, #Addon.rowFrames do
                local rowFrame = Addon.rowFrames[index]
                if rowFrame and CleanBoolean(SafeCall(rowFrame.IsShown, rowFrame)) == true and rowFrame.row then
                    demoRendered = demoRendered + 1
                    if rowFrame.row ~= expectedRows[index] then error("demo row mismatch") end
                    if not firstLink and rowFrame.dropLink and rowFrame.dropLink.itemLink then
                        firstLink, firstOwner = rowFrame.dropLink.itemLink, rowFrame.dropLink
                    end
                end
            end
            if demoRendered ~= #expectedRows then
                error("demo render mismatch")
            end
            if not Addon.frame:IsShown() then
                error("demo window hidden")
            end
            -- Tooltip code path directly (no mouse): show plus hide.
            if firstOwner and firstLink then
                ShowItemTooltip(firstOwner, firstLink)
                HideItemTooltip()
            end
        end)
        Addon.demoRows = demoBefore
        Addon.selectedView = viewBefore
        Addon.selectedHistoryIndex = histIndexBefore
        Addon.rowScrollOffset = scrollBefore or 0
        local cleanupOk = pcall(RefreshRows)
        if Addon.frame and not wasShown then
            Addon.frame:Hide()
        end
        local histAfter = #(Addon.state and Addon.state.history or {})
        local sessAfter = #(Addon.state and Addon.state.sessionRows or {})
        local sessAllAfter = #(Addon.state and Addon.state.sessionAllRows or {})
        local autoqAfter = #(Addon.autoWhisperQueue or {})
        local pendingAfter = 0
        if type(Addon.pendingItems) == "table" then
            for demoKey in pairs(Addon.pendingItems) do pendingAfter = pendingAfter + 1 end
        end
        local queueClean = true
        for queueIndex = 1, #(Addon.autoWhisperQueue or {}) do
            if type(Addon.autoWhisperQueue[queueIndex]) == "table" and Addon.autoWhisperQueue[queueIndex].isTest then
                queueClean = false
            end
        end
        demoStatus = phaseOk and cleanupOk and "ok" or "failed"
        if not phaseOk then demoReason = "render-failed"
        elseif not cleanupOk then demoReason = "cleanup-failed"
        elseif demoRendered == 0 then demoStatus, demoReason = "skipped", "quality-filters"
        else demoReason = nil end
        demoCleaned = phaseOk and cleanupOk and Addon.demoRows == demoBefore
        demoUntouched = histBefore == histAfter and sessBefore == sessAfter
            and sessAllBefore == sessAllAfter and autoqBefore == autoqAfter
            and pendingBefore == pendingAfter and queueClean
    end
    -- Live equipment scan kick: the same QueueEquipmentScan the /dyni scan
    -- branch uses, only the source tag is honest about the caller. Queued
    -- only — completion lands async in diagnostics (see /dyni diag), so the
    -- report records the queued depth; cache/pending above stay pre-kick.
    local scanKickQueued = QueueEquipmentScan("selftest")
    local finishedAt = CleanNumber(Now()) or 0

    local report = {
        build = build,
        toc = tocVersion,
        iface = iface,
        locale = activeLocale,
        client = clientLocale,
        sv = dbOk,
        settings = settingsOk,
        geom = geomOk,
        slash = slashOk,
        diag = diagHealthy,
        diagN = diagCount,
        cache = cacheEntries,
        pending = pendingBuckets,
        group = groupKind,
        roster = rosterSize,
        rows = sessionRows,
        all = sessionAll,
        hist = historyGroups,
        scanq = scanQueue,
        inspq = inspectQueue,
        inspActive = inspectActive,
        autoq = autoQueue,
        streak = whisperStreak,
        sentAt = lastSentAt,
        scanSched = scanScheduled,
        inspGen = inspectGen,
        lootGen = lootGen,
        stages = stageCounts,
        demo = {
            status = demoStatus,
            reason = demoReason,
            rows = demoBuilt,
            rendered = demoRendered,
            cleaned = demoCleaned,
            untouched = demoUntouched,
        },
        scan = {
            queued = scanKickQueued,
        },
    }
    _G.DoYouNeedItSelfTest = { version = 1, finishedAt = finishedAt, report = report }

    Print("selftest: build=" .. build .. " toc=" .. tocVersion
        .. " iface=" .. tostring(iface) .. " locale=" .. activeLocale
        .. " group=" .. groupKind .. ":" .. tostring(rosterSize))
    Print("selftest: settings=" .. (settingsOk and "ok" or "FAIL")
        .. " geom=" .. (geomOk and "ok" or "FAIL")
        .. " slash=" .. (slashOk and "ok" or "FAIL")
        .. " diag=" .. (diagHealthy and ("ok(" .. tostring(diagCount) .. ")") or "FAIL")
        .. " cache=" .. tostring(cacheEntries))
    Print("selftest: rows=" .. tostring(sessionRows) .. "/" .. tostring(sessionAll)
        .. " hist=" .. tostring(historyGroups)
        .. " scanq=" .. tostring(scanQueue) .. " inspq=" .. tostring(inspectQueue)
        .. " autoq=" .. tostring(autoQueue))
    Print("selftest: NOT checked: live loot,inspect timing,whisper delivery,roster changes (demo rows only)")
    if demoReason == "settings-open" then
        Print("selftest: demo skipped; close Settings and run /dyni selftest again")
    elseif demoReason == "quality-filters" then
        Print("selftest: demo skipped; loot quality filters hide every demo row")
    end
    Print("selftest: demo rows=" .. tostring(demoBuilt) .. " rendered=" .. tostring(demoRendered)
        .. " cleaned=" .. (demoCleaned and "ok" or "FAIL")
        .. " untouched=" .. (demoUntouched and "ok" or "FAIL"))
    Print("selftest: scan queued=" .. tostring(scanKickQueued)
        .. " (completion lands async in diagnostics — see /dyni diag)")
    Print("selftest: re-show this report with /dyni selftest show")
    Addon.ShowSelfTestCopy()
    Addon.selfTestActive = false
end

-- Builds the full DYNI1 export block from a stored selftest report. Report
-- fields are re-cleaned on the way out, so only plain values can reach the
-- copy window or the chat fallback.
function Addon.BuildSelfTestCopyLines(saved)
    if type(saved) ~= "table" or type(saved.report) ~= "table" then
        return nil
    end
    local report = saved.report
    local build = CleanString(report.build) or "unknown"
    local tocVersion = CleanString(report.toc) or "unknown"
    local iface = CleanNumber(report.iface) or 0
    local activeLocale = CleanString(report.locale) or "unknown"
    local finishedAt = CleanNumber(saved.finishedAt) or 0
    local groupKind = CleanString(report.group) or "unknown"
    local rosterSize = CleanNumber(report.roster) or 0
    local sessionRows = CleanNumber(report.rows) or 0
    local sessionAll = CleanNumber(report.all) or 0
    local historyGroups = CleanNumber(report.hist) or 0
    local cacheEntries = CleanNumber(report.cache) or 0
    local pendingBuckets = CleanNumber(report.pending) or 0
    local scanQueue = CleanNumber(report.scanq) or 0
    local inspectQueue = CleanNumber(report.inspq) or 0
    local autoQueue = CleanNumber(report.autoq) or 0
    local diagCount = CleanNumber(report.diagN) or 0

    local copyLines = {
        "DYNI1: v=1 build=" .. build .. " toc=" .. tocVersion
            .. " iface=" .. tostring(iface) .. " locale=" .. activeLocale
            .. " at=" .. tostring(finishedAt),
        "DYNI1: sv=" .. ((report.sv == true) and "ok" or "FAIL")
            .. " settings=" .. ((report.settings == true) and "ok" or "FAIL")
            .. " geom=" .. ((report.geom == true) and "ok" or "FAIL")
            .. " slash=" .. ((report.slash == true) and "ok" or "FAIL")
            .. " diag=" .. ((report.diag == true) and "ok" or "FAIL"),
        "DYNI1: group=" .. groupKind .. " size=" .. tostring(rosterSize)
            .. " rows=" .. tostring(sessionRows) .. " all=" .. tostring(sessionAll)
            .. " hist=" .. tostring(historyGroups),
        "DYNI1: cache=" .. tostring(cacheEntries) .. " pending=" .. tostring(pendingBuckets)
            .. " scanq=" .. tostring(scanQueue) .. " inspq=" .. tostring(inspectQueue)
            .. " autoq=" .. tostring(autoQueue) .. " dgn=" .. tostring(diagCount),
    }
    local demoBlock = (type(report.demo) == "table") and report.demo or {}
    copyLines[#copyLines + 1] = "DYNI1: demo rows=" .. tostring(CleanNumber(demoBlock.rows) or 0)
        .. " rendered=" .. tostring(CleanNumber(demoBlock.rendered) or 0)
        .. " status=" .. (CleanString(demoBlock.status) or "unknown")
        .. " reason=" .. (CleanString(demoBlock.reason) or "none")
        .. " cleaned=" .. ((demoBlock.cleaned == true) and "ok" or "FAIL")
        .. " untouched=" .. ((demoBlock.untouched == true) and "ok" or "FAIL")
    local scanBlock = (type(report.scan) == "table") and report.scan or {}
    copyLines[#copyLines + 1] = "DYNI1: scan queued=" .. tostring(CleanNumber(scanBlock.queued) or 0)
        .. " (async completion in diagnostics — see /dyni diag)"
    local stageTokens = {}
    if type(report.stages) == "table" then
        for stageName, stageCount in pairs(report.stages) do
            local cleanStage = CleanString(stageName)
            local cleanCount = CleanNumber(stageCount)
            if cleanStage and cleanCount then
                cleanStage = string.sub(cleanStage, 1, 40):gsub("%s", "_")
                stageTokens[#stageTokens + 1] = cleanStage .. "=" .. tostring(cleanCount)
            end
        end
    end
    table.sort(stageTokens)
    local stageLine = "DYNI1: stages"
    if #stageTokens == 0 then
        copyLines[#copyLines + 1] = stageLine .. "=none"
    else
        for tokenIndex = 1, #stageTokens do
            local piece = ((tokenIndex == 1) and " " or ",") .. stageTokens[tokenIndex]
            if string.len(stageLine) + string.len(piece) > 170 then
                copyLines[#copyLines + 1] = stageLine
                stageLine = "DYNI1: stages+" .. stageTokens[tokenIndex]
            else
                stageLine = stageLine .. piece
            end
        end
        copyLines[#copyLines + 1] = stageLine
    end
    copyLines[#copyLines + 1] = "DYNI1: nocheck=live-loot,inspect-timing,whisper-delivery,roster"
    return copyLines
end

-- Shows the stored selftest report in a copy-friendly dialog. Combat defers
-- through the existing PLAYER_REGEN_ENABLED resume path (no new ticker);
-- when the popup API is unavailable the full block falls back to chat.
-- Pours report text into a copy dialog. Returns true only when the text is
-- visibly in the box. The box is resolved defensively (editBox/EditBox/
-- global name) because the field name varies across client builds, and the
-- text travels as StaticPopup data so re-shows cannot serve stale content.
-- Separated for tests and for the re-show path.
function Addon.PourSelfTestCopy(frame, text)
    if type(frame) ~= "table" then return false end
    local box = frame.editBox or frame.EditBox
    if type(box) ~= "table" and type(frame.GetName) == "function" then
        local frameName = SafeCall(frame.GetName, frame)
        if type(frameName) == "string" and frameName ~= "" then
            box = _G[frameName .. "EditBox"]
        end
    end
    if type(box) ~= "table" or type(box.SetText) ~= "function" then return false end
    box:SetText(text or "")
    SafeCall(box.SetFocus, box)
    SafeCall(box.HighlightText, box)
    Addon.selfTestCopyFrame = frame
    Addon.selfTestCopyPoured = true
    return true
end

function Addon.HideSelfTestCopy()
    Addon.selfTestCopyPoured = false
    local frame = Addon.selfTestCopyFrame
    Addon.selfTestCopyFrame = nil
    if type(frame) == "table" and type(frame.Hide) == "function" then
        SafeCall(frame.Hide, frame)
    end
end

-- Frame visibility across client builds (IsVisible) and the test harness
-- (IsShown only). Method (not local) to respect the Lua 5.1 chunk budget.
function Addon.SelfTestCopyFrameVisible(frame)
    if type(frame) ~= "table" then return false end
    if type(frame.IsVisible) == "function" then
        return SafeCall(frame.IsVisible, frame) == true
    end
    if type(frame.IsShown) == "function" then
        return SafeCall(frame.IsShown, frame) == true
    end
    return false
end

function Addon.ShowSelfTestCopy()
    local saved = _G.DoYouNeedItSelfTest
    if type(saved) ~= "table" or type(saved.report) ~= "table" then
        Print("selftest: no stored report; run /dyni selftest")
        return
    end
    if CleanBoolean(SafeCall(InCombatLockdown)) == true then
        Addon.selfTestCopyPendingAfterCombat = true
        Print("selftest: copy window deferred until combat ends")
        return
    end
    Addon.selfTestCopyPendingAfterCombat = false
    local copyLines = Addon.BuildSelfTestCopyLines(saved)
    if type(copyLines) ~= "table" or #copyLines == 0 then
        Print("selftest: stored report is unreadable; run /dyni selftest")
        return
    end
    local copyText = table.concat(copyLines, "\n")
    Addon.selfTestCopyText = copyText
    Addon.selfTestCopyPoured = false
    -- Already visible (for example a re-show): pour straight into the box,
    -- because StaticPopup_Show skips OnShow for a visible dialog.
    local oldFrame = Addon.selfTestCopyFrame
    Addon.selfTestCopyFrame = nil
    if Addon.SelfTestCopyFrameVisible(oldFrame) then
        if Addon.PourSelfTestCopy(oldFrame, copyText) then
            Print("selftest: copy window opened; select all and press Ctrl+C to copy")
            return
        end
    end
    if type(StaticPopupDialogs) == "table" and type(StaticPopup_Show) == "function" then
        if StaticPopupDialogs["DOYOUNEED_SELFTEST_COPY"] == nil then
            StaticPopupDialogs["DOYOUNEED_SELFTEST_COPY"] = {
                text = "Do You Need It? self-check report (select all, Ctrl+C):",
                button1 = (type(CLOSE) == "string" and CLOSE) or "Close",
                hasEditBox = true,
                editBoxWidth = 320,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                OnShow = function(self, data)
                    local showText = (type(data) == "string" and data ~= "") and data or Addon.selfTestCopyText
                    Addon.PourSelfTestCopy(self, showText)
                end,
                OnHide = function()
                    Addon.selfTestCopyPoured = false
                    Addon.selfTestCopyFrame = nil
                end,
            }
        end
        SafeCall(StaticPopup_Show, "DOYOUNEED_SELFTEST_COPY", nil, nil, copyText)
        if Addon.selfTestCopyPoured == true then
            Print("selftest: copy window opened; select all and press Ctrl+C to copy")
            return
        end
        Print("selftest: copy window did not accept text; full report above")
    end
    for lineIndex = 1, #copyLines do
        Print(copyLines[lineIndex])
    end
    Print("selftest: copy window unavailable; full report above")
end

function Addon.RunFontDiagnostics()
    if CleanBoolean(SafeCall(InCombatLockdown)) == true then
        Print("fontdiag: run outside combat")
        return
    end
    local lines = {}
    local function emit(line)
        lines[#lines + 1] = line
    end
    emit("DYNI FONT3: bundled=" .. #(Core.GetBundledFonts() or {}) .. " locale=" .. ActiveLocale())
    for index, file in ipairs({"DejaVuSans.ttf", "Hack-Regular.ttf"}) do
        local path = "Interface\\AddOns\\DoYouNeedIt\\fonts\\" .. file
        local object = _G.CreateFont("DoYouNeedItDiagnosticFont" .. index)
        local text = UIParent:CreateFontString(nil, "OVERLAY")
        text:Hide()
        local function snapshot(region)
            local face, size, flags = SafeCall(region.GetFont, region)
            face, size, flags = CleanString(face), CleanNumber(size), CleanString(flags)
            return tostring(face and face:match("[^\\]+$") or face)
                .. "/size=" .. (size and string.format("%.17g", size) or "unknown")
                .. "/same=" .. tostring(Core.SameFontPath(face, path)) .. "/flags=" .. string.format("%q", flags or "")
        end
        local ok, result = pcall(object.SetFont, object, path, 12, "")
        emit("DYNI FONT3 " .. file .. ": compat=" .. tostring(Core.FontSupportsLocale(path, ActiveLocale()))
            .. " available=" .. tostring(Addon.FontAvailable(path)))
        emit("DYNI FONT3 object=" .. tostring(ok) .. "/" .. tostring(result) .. " " .. snapshot(object))
        text:SetFontObject(object)
        emit("DYNI FONT3 attached=" .. snapshot(text))
        local directOK, directResult = pcall(text.SetFont, text, path, 12, "")
        emit("DYNI FONT3 direct=" .. tostring(directOK) .. "/" .. tostring(directResult) .. " " .. snapshot(text))
        text:SetText("Aa 123")
        text:SetFontObject(object)
        emit("DYNI FONT3 text+attach=" .. snapshot(text))
    end
    _G.DoYouNeedItSelfTest = type(_G.DoYouNeedItSelfTest) == "table" and _G.DoYouNeedItSelfTest or {}
    _G.DoYouNeedItSelfTest.fontDiagnostics = { version = 3, lines = lines }
    Print("DYNI FONT3: recorded; reload to save the report")
end

local function HandleSlash(message)
    message = CleanString(message) or ""
    local command, rest = message:match("^(%S*)%s*(.-)$")
    command = string.lower(command or "")

    if command == "" then
        CreateUI()
        if Addon.frame:IsShown() then
            Addon.frame:Hide()
        else
            Addon.frame:Show()
            RefreshRows()
        end
    elseif command == "auto" then
        rest = string.lower(rest or "")
        if rest == "on" then
            SetAutoWhisper(true)
        elseif rest == "off" then
            SetAutoWhisper(false)
        else
            Print("usage: /dyni auto on|off")
        end
    elseif command == "delay" then
        SetDelay(rest)
    elseif command == "resetpos" then
        Addon.ResetWindowPosition()
    elseif command == "clear" then
        Addon.demoRows = nil
        CancelAllPendingAuto(true)
        InvalidatePendingLoot()
        CancelAllInspectWork()
        Addon.equipmentCache = {}
        Addon.state.currentRows = {}
        Addon.state.allRows = {}
        Addon.state.sessionRows = {}
        Addon.state.sessionAllRows = {}
        Addon.selectedView = "current"
        Addon.newLootPending = false
        Addon.selectedHistoryIndex = nil
        Addon.currentHistoryFallbackGroup = nil
        Addon.EnterLootMode()
        SaveDB()
        RefreshRows()
    elseif command == "history" then
        CycleHistoryView()
        CreateUI()
        Addon.frame:Show()
    elseif command == "fontdiag" then
        Addon.RunFontDiagnostics()
    elseif command == "settings" then
        OpenSettings()
    elseif command == "test" then
        CreateUI()
        AddTestRow()
    elseif command == "scan" then
        QueueEquipmentScan("manual")
    elseif command == "debug" then
        rest = string.lower(rest or "")
        if rest == "on" then
            Addon.state.settings.debug = true
            Addon.diagnostics = {}
            SaveDB()
        elseif rest == "off" then
            Addon.state.settings.debug = false
            Addon.diagnostics = {}
            SaveDB()
        else
            Print("debug=" .. tostring(Addon.state.settings.debug)
                .. ", diagnostics=" .. tostring(#(Addon.diagnostics or {}))
                .. "; usage: /dyni debug on|off")
        end
    elseif command == "diag" then
        if not ShouldPersistDiagnostics() then
            Print("debug diagnostics are off; use /dyni debug on to record diagnostics")
            return
        end
        local diagnostics = type(Addon.diagnostics) == "table" and Addon.diagnostics or {}
        local shown = 0
        for index = 1, #diagnostics do
            local entry = diagnostics[index]
            if not IsSecret(entry) and type(entry) == "table" then
                local reason, looter = CleanString(entry.reason), CleanString(entry.looter)
                local equipLoc, attempt = CleanString(entry.equipLoc), CleanNumber(entry.attempt)
                local itemLink = CleanString(entry.itemLink)
                shown = shown + 1
                Print("diag " .. tostring(shown) .. ": " .. (CleanString(entry.stage) or "?")
                    .. (reason and (" reason=" .. reason) or "")
                    .. (looter and (" looter=" .. looter) or "")
                    .. (equipLoc and (" slot=" .. equipLoc) or "")
                    .. (attempt and (" attempt=" .. tostring(attempt)) or "")
                    .. (itemLink and (" item=" .. itemLink) or ""))
                if shown == 5 then break end
            end
        end
        if shown == 0 then
            Print("no diagnostics recorded yet")
        end
    elseif command == "status" then
        local layoutWidth, layoutHeight = WINDOW_WIDTH, WINDOW_HEIGHT
        if Addon.frame then
            layoutWidth = SafeCall(Addon.frame.GetWidth, Addon.frame) or layoutWidth
            layoutHeight = SafeCall(Addon.frame.GetHeight, Addon.frame) or layoutHeight
        end
        Print("auto=" .. tostring(Addon.state.settings.autoWhisper)
            .. ", delay=" .. tostring(Addon.state.settings.autoDelay)
            .. "s, saved groups=" .. tostring(#Addon.state.history)
            .. ", session drops=" .. tostring(#Addon.state.sessionRows)
            .. ", all gear=" .. tostring(#(Addon.state.sessionAllRows or {}))
            .. ", cache=" .. tostring(CountEquipmentCacheEntries())
            .. ", scan queue=" .. tostring(#(Addon.equipmentScanQueue or {}))
            .. ", debug=" .. tostring(Addon.state.settings.debug)
            .. ", diagnostics=" .. tostring(#(Addon.diagnostics or {}))
            .. ", flavor=" .. Core.flavor .. ", build=" .. tostring(Core.VERSION)
            .. ", locale=" .. tostring(Core.ResolveActiveLocale(Addon.state.settings.forceLocale, ClientLocale()))
            .. ", font=" .. tostring(FindFontName(Addon.ValidatedDisplayFont()))
            .. ", fontSize=" .. tostring(Addon.state.settings.fontSize)
            .. ", layout=" .. tostring(layoutWidth) .. "x" .. tostring(layoutHeight))
    elseif command == "selftest" then
        local sub = string.lower(CleanString(rest) or "")
        if sub == "show" then
            Addon.ShowSelfTestCopy()
        else
            Addon.RunSelfTest(sub)
        end
    else
        Print("commands: /dyni, /dyni settings, /dyni scan, /dyni history, /dyni clear, /dyni resetpos, /dyni auto on|off, /dyni selftest [show|stop]; full list: README")
    end
end

local function Initialize()
    if Core.flavor == "forever" and not Core.IsSupportedForeverClient() then
        Print("Forever Beta requires the WoW Forever beta client (Interface 16001).")
        return
    end
    local existingFontInstall = type(DoYouNeedItDB) == "table" and next(DoYouNeedItDB) ~= nil
    if type(DoYouNeedItDB) ~= "table" then DoYouNeedItDB = {} end
    local settings = Core.NormalizeSettings(DoYouNeedItDB.settings or {})
    Addon.characterKey = SafePlayerStorageKey()
    PreserveLegacyAccountDrops(settings)
    local characterDB = GetCharacterDropsDB(true)
    if type(DoYouNeedItDB.settings) ~= "table" or type(DoYouNeedItDB.settings.font) ~= "string" or DoYouNeedItDB.settings.font == "" then
        settings.font = Core.LocaleAwareDefaultFont(STANDARD_TEXT_FONT)
    end
    Addon.state = Core.CreateState(settings)
    Addon.state.history = Core.SnapshotHistoryForSave(
        characterDB.history,
        Addon.state.settings.maxHistoryGroups,
        Addon.state.settings.maxSessionRows,
        ENCOUNTER_LOOT_GRACE,
        ActiveLocale()
    )
    Addon.state.sessionRows = Core.NormalizeSavedRows(characterDB.sessionRows, Addon.state.settings.maxSessionRows)
    Addon.state.sessionAllRows = Core.NormalizeSavedAllRows(
        characterDB.sessionAllRows,
        characterDB.sessionRows,
        Addon.state.settings.maxSessionRows
    )
    Addon.diagnostics = Addon.state.settings.debug == true and type(DoYouNeedItDB.diagnostics) == "table" and DoYouNeedItDB.diagnostics or {}
    PersistDiagnostics()
    Addon.equipmentCache = {}
    Addon.inspectQueue = {}
    Addon.inspectActive = nil
    Addon.inspectByGuid = {}
    Addon.inspectGeneration = 0
    Addon.combatInspectRows = {}
    Addon.combatInspectResumeToken = nil
    Addon.pendingItems = {}
    Addon.lootGeneration = 0
    Addon.recentLootKeys = {}
    Addon.lastWhisperSentAt = nil
    Addon.fastWhisperStreak = 0
    Addon.autoWhisperQueue = {}
    Addon.autoWhisperPumpScheduled = false
    Addon.currentHistoryFallbackGroup = nil
    Addon.challengeCompletedAt = nil
    Addon.challengeFinalizeToken = nil
    Addon.recentEncounterFinalizeToken = nil
    Addon.recentEncounterOwners = {}
    Addon.equipmentScanQueue = {}
    Addon.equipmentScanScheduled = false
    Addon.rosterScanPendingAfterCombat = nil
    Addon.lootPatterns = Core.CreateLootMessagePatterns({
        lootSelf = LOOT_ITEM_SELF,
        lootSelfMultiple = LOOT_ITEM_SELF_MULTIPLE,
        lootOther = LOOT_ITEM,
        lootOtherMultiple = LOOT_ITEM_MULTIPLE,
        bonusSelf = LOOT_ITEM_BONUS_ROLL_SELF,
        bonusOther = LOOT_ITEM_BONUS_ROLL,
    })
    while #Addon.state.history > Addon.state.settings.maxHistoryGroups do
        table.remove(Addon.state.history)
    end
    Addon.currentInstanceName = SafeInstanceName()
    BuildRoster()
    Addon.FontAvailable(Core.GetDefaultFont())
    CreateUI()
    ApplyCurrentFont()
    Core.FontPack.InstallUI(Addon, existingFontInstall, ApplyCurrentFont, RefreshSettingsControls)

    SLASH_DOYOUNEEDIT1 = "/dyni"
    SlashCmdList.DOYOUNEEDIT = HandleSlash
    QueueEquipmentScan("addon_loaded")
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
pcall(eventFrame.RegisterEvent, eventFrame, "CHALLENGE_MODE_START")
pcall(eventFrame.RegisterEvent, eventFrame, "CHALLENGE_MODE_COMPLETED")
pcall(eventFrame.RegisterEvent, eventFrame, "CHALLENGE_MODE_RESET")
eventFrame:RegisterEvent("ENCOUNTER_START")
eventFrame:RegisterEvent("ENCOUNTER_END")
eventFrame:RegisterEvent("ENCOUNTER_LOOT_RECEIVED")
eventFrame:RegisterEvent("CHAT_MSG_LOOT")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("INSPECT_READY")

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" and not Addon.state then return end
    if event == "ADDON_LOADED" then
        local loadedName = ...
        if loadedName == Addon.name then
            Initialize()
        end
    elseif event == "PLAYER_LOGOUT" then
        Addon.CommitFocusedWhisperTemplate()
        Addon.CommitSliderChanges()
        Addon.StopWindowResize()
        Addon.SaveWindowSize()
        Addon.SaveWindowPosition()
        if Addon.HasCurrentLootRows() then
            Addon.CompleteCurrentGroup(Addon.currentEncounterName)
        end
        SaveDB()
    elseif event == "PLAYER_ENTERING_WORLD" then
        Addon.demoRows = nil
        RefreshCharacterStorageFromPlayerIdentity()
        local instanceName = SafeInstanceName()
        local instanceChanged = Addon.currentInstanceName and Addon.currentInstanceName ~= instanceName
        if instanceChanged then
            CancelAllPendingAuto()
            CancelAllInspectWork()
            if Addon.HasCurrentLootRows() then
                Addon.CompleteCurrentGroup(Addon.currentEncounterName)
            end
            Addon.recentEncounterName = nil
            Addon.recentEncounterOwners = {}
            Addon.recentEncounterEndedAt = nil
            Addon.recentEncounterStartedAt = nil
            Addon.recentEncounterToken = nil
            Addon.currentEncounterName = nil
            Addon.currentEncounterStartedAt = nil
            Addon.currentEncounterToken = nil
            Addon.currentEncounterID = nil
            Addon.challengeCompletedAt = nil
            Addon.challengeFinalizeToken = nil
            Addon.recentEncounterFinalizeToken = nil
            InvalidatePendingLoot()
        end
        Addon.currentInstanceName = instanceName
        BuildRoster()
        QueueEquipmentScan("entering_world")
    elseif event == "PLAYER_REGEN_DISABLED" then
        Addon.StopWindowResize()
        HideFontPicker()
        Addon.HideLanguagePicker()
        Addon.HideHistoryMenu()
        if Addon.linkFrame then Addon.linkFrame:Hide() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        Addon.ResumeInspectWorkAfterCombat(3)
        if Addon.selfTestCopyPendingAfterCombat then
            Addon.selfTestCopyPendingAfterCombat = nil
            Addon.ShowSelfTestCopy()
        end
        if Addon.rosterScanPendingAfterCombat then
            Addon.rosterScanPendingAfterCombat = nil
            QueueEquipmentScan("group_roster_update")
        end
    elseif event == "CHALLENGE_MODE_START" then
        Addon.challengeCompletedAt = nil
        Addon.challengeFinalizeToken = nil
        Addon.recentEncounterFinalizeToken = nil
        QueueEquipmentScan("challenge_start")
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        Addon.challengeCompletedAt = Now()
        Addon.ScheduleChallengeHistoryFinalize("challenge_completed")
    elseif event == "CHALLENGE_MODE_RESET" then
        Addon.challengeCompletedAt = nil
        Addon.challengeFinalizeToken = nil
        Addon.recentEncounterFinalizeToken = nil
    elseif event == "GROUP_ROSTER_UPDATE" then
        local departed, rosterReady = BuildRoster(true)
        if rosterReady == false then
            return
        end
        Addon.CancelPendingAutoForDeparted(departed)
        Addon.InvalidateEquipmentCacheForNames(departed)
        local parked = {}
        Addon.ForEachTrackedLootRow(function(row)
            if row.rangeParked == true then
                parked[#parked + 1] = row
            end
        end)
        for index = 1, #parked do
            RequestInspectForRow(parked[index])
        end
        if InCombatLockdown and InCombatLockdown() then
            -- Pause in combat: cache is already trimmed, the shared combat-end
            -- wakeup requeues the scan.
            Addon.rosterScanPendingAfterCombat = true
        elseif Addon.equipmentScanScheduled then
            -- Coalesce roster storms into the already armed scan: refresh
            -- membership without arming another timer.
            Addon.RebuildEquipmentScanQueue("group_roster_update")
        else
            QueueEquipmentScan("group_roster_update")
        end
    elseif event == "ENCOUNTER_START" then
        local encounterID, encounterName = ...
        if Addon.HasCurrentLootRows() then
            Addon.CompleteCurrentGroup(Addon.currentEncounterName)
        end
        Addon.recentEncounterFinalizeToken = nil
        Addon.currentEncounterID = CleanNumber(encounterID)
        Addon.encounterSequence = (Addon.encounterSequence or 0) + 1
        Addon.currentEncounterToken = Addon.encounterSequence
        Addon.currentEncounterName = CleanString(encounterName)
        Addon.currentEncounterStartedAt = Now()
        QueueEquipmentScan("encounter_start")
    elseif event == "ENCOUNTER_END" then
        local encounterID, encounterName = ...
        Addon.currentEncounterName = CleanString(encounterName) or Addon.currentEncounterName
        Addon.recentEncounterName = Addon.currentEncounterName
        Addon.recentEncounterEndedAt = Now()
        Addon.recentEncounterToken = Addon.currentEncounterToken
        Addon.recentEncounterStartedAt = Addon.currentEncounterStartedAt
        Addon.RememberEncounterOwner(CleanNumber(encounterID) or Addon.currentEncounterID)
        Addon.currentEncounterName = nil
        Addon.currentEncounterStartedAt = nil
        Addon.currentEncounterToken = nil
        Addon.currentEncounterID = nil
        if Addon.HasCurrentLootRows() then
            Addon.ScheduleRecentEncounterHistoryFinalize("encounter_end")
        end
    elseif event == "ENCOUNTER_LOOT_RECEIVED" then
        Addon.HandleEncounterLootReceived(...)
    elseif event == "CHAT_MSG_LOOT" then
        HandleLootMessage(...)
    elseif event == "INSPECT_READY" then
        local guid = ...
        guid = CleanString(guid)
        if guid then
            CompleteActiveInspectRequest(guid)
        end
    end
end)
