-------------------------------------------------------------------------------
-- ElvUI-style player aura duration bars.
--
-- Blizzard makes player-aura duration data secret in combat.  This module
-- therefore rides EllesmereUI's AuraKit/Blizzard AuraContainer pipeline rather
-- than querying C_UnitAuras itself.  AuraKit supplies each protected AuraButton;
-- we register a horizontal StatusBar, spell-name text, duration text, icon, and
-- stack count during the button's legal initialization window.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
local AK = EUI and EUI.AuraKit
if not (EUI and AK) then return end

local STYLE_KEY = "EllesmereUICustomTweaks_AuraDurationBars"
local IMPORTANT_GROUP_KEY = "customTweaksImportantBuffs"
local OWN_GROUP_KEY = "customTweaksOwnTimedBuffs"
local TRACKED_GROUP_KEY = "customTweaksTrackedBuffs"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local WELL_RESTED_SPELL_ID = 429959
local SLEEPING_BAG_RESTING_SPELL_ID = 1331671
local WELCOMING_CAMPFIRE_SPELL_ID = 1229739
local CAMP_BENEFITS_SPELL_ID = 1229741
local SLEEP_STACK_SECONDS = 60
local MAX_WELL_RESTED_STACKS = 3
local textures = EUI.BuildBarTextureTables and EUI.BuildBarTextureTables() or {}

local host
local container
local containerSpellSignature
local applyQueued = false
local nativeFiltersHooked = false
local hookedPlayerFrames = setmetatable({}, { __mode = "k" })
local barsActive = false
local visibilityWatcher
local visibilityElapsed = 0
local progressBars = {}
local progressRowCount = -1
local progressElapsed = 0
local auraPollElapsed = 0
local lastWellRestedStacks
local lastWellRestedExpiration
local restingAuraActive = false
local sleepProgress = { active = false, started = 0, targetStacks = 0 }
local campProgress = { active = false, duration = 60, expiration = 0 }

local function Number(key, fallback)
    local value = tonumber(ns.Get(key))
    return value or fallback
end

local function PlayerFrame()
    local frame = EUI.FindPlayerUnitFrame and EUI.FindPlayerUnitFrame()
    return frame or _G.EllesmereUIUnitFrames_Player
end

local function BarWidth()
    local configured = Number("auraDurationBarWidth", 240)
    if ns.Get("auraDurationMatchPlayerWidth") ~= true then return configured end

    local playerFrame = PlayerFrame()
    if not playerFrame then return configured end
    local width = playerFrame:GetWidth()
    if (_G.issecretvalue and _G.issecretvalue(width))
        or type(width) ~= "number" or width <= 0 then
        return configured
    end

    -- The aura host is parented to UIParent. Convert the unit frame's local
    -- width so both frames occupy the same number of on-screen pixels even if
    -- the native unit-frame module applies a different scale.
    local playerScale = playerFrame:GetEffectiveScale()
    local parentScale = UIParent and UIParent:GetEffectiveScale()
    if type(playerScale) == "number" and type(parentScale) == "number"
        and parentScale > 0 then
        width = width * playerScale / parentScale
    end
    return width
end

local function DurationCap()
    if ns.Get("auraDurationLimitDuration") ~= true then return nil end
    return math.max(1, Number("auraDurationMaxSeconds", 60))
end

local function ProgressDurationAllowed()
    local maximum = DurationCap()
    return maximum == nil or SLEEP_STACK_SECONDS <= maximum
end

local function ProcessExclusions()
    if ns.Get("auraDurationCampfireProgress") == true then
        return { [WELCOMING_CAMPFIRE_SPELL_ID] = true }
    end
    return nil
end

local function WatchPlayerWidth(frame)
    if not frame or hookedPlayerFrames[frame] then return end
    frame:HookScript("OnSizeChanged", function()
        if ns.Get("auraDurationMatchPlayerWidth") == true then
            ns.ApplyAuraDurationBars()
        end
    end)
    hookedPlayerFrames[frame] = true
end

local function SyncHostVisibility()
    if not host then return end
    if not barsActive then
        host:SetAlpha(1)
        host:Hide()
        return
    end

    if ns.Get("auraDurationFollowPlayerVisibility") ~= true then
        host:SetAlpha(1)
        host:Show()
        return
    end

    local playerFrame = PlayerFrame()
    if not playerFrame then
        -- Do not strand the bars if the unit-frame addon is being rebuilt.
        host:SetAlpha(1)
        host:Show()
        return
    end

    -- EllesmereUI applies whole-player-frame visibility and out-of-combat fade
    -- to this non-secure wrapper. Its alpha can be secret while health-based
    -- visibility is active, so pass it straight to SetAlpha without inspecting
    -- or comparing it in Lua.
    local alphaSource = playerFrame._visWrap or playerFrame
    host:SetAlpha(alphaSource:GetAlpha())
    host:SetShown(playerFrame:IsVisible())
end

local function UpdateVisibilityWatcher()
    local watching = barsActive
        and ns.Get("auraDurationFollowPlayerVisibility") == true
    if watching and not visibilityWatcher then
        visibilityWatcher = CreateFrame("Frame", nil, UIParent)
        visibilityWatcher:Hide()
        visibilityWatcher:SetScript("OnUpdate", function(_, elapsed)
            visibilityElapsed = visibilityElapsed + elapsed
            if visibilityElapsed < 0.05 then return end
            visibilityElapsed = 0
            SyncHostVisibility()
        end)
    end
    if visibilityWatcher then visibilityWatcher:SetShown(watching) end
    SyncHostVisibility()
end

local function DirectSpellIDs()
    local source = ns.Get("auraDurationSpellIDs")
    local result, seen = {}, {}
    if type(source) ~= "table" then return result end
    for i = 1, #source do
        local id = tonumber(source[i])
        if id and id > 0 and not seen[id] then
            seen[id] = true
            result[#result + 1] = id
        end
    end
    return result
end

local function UnitFramesNS()
    return EUI._ModuleNS and EUI._ModuleNS["EllesmereUIUnitFrames"]
end

-- Use the same resolver as native Player Aura Bars.  Besides unioning every
-- selected filter with Extra Spells, it expands rank/talent/state families and
-- ignores preset entries that belong only to the other game client.
local function SpellIDs()
    local unitFrames = UnitFramesNS()
    local resolver = unitFrames and unitFrames.PAB_ResolveSpells
    if type(resolver) == "function" then
        local ok, result = pcall(resolver, {
            showAllBuffs = false,
            filters = ns.Get("auraDurationFilters"),
            spells = ns.Get("auraDurationSpellIDs"),
        })
        if ok and type(result) == "table" then return result end
    end
    return DirectSpellIDs()
end

local function InstallNativeFilterHook()
    if nativeFiltersHooked or type(hooksecurefunc) ~= "function" then return end
    local unitFrames = UnitFramesNS()
    if not (unitFrames and type(unitFrames.PAB_ApplyLiveConfig) == "function") then return end
    hooksecurefunc(unitFrames, "PAB_ApplyLiveConfig", function()
        ns.ApplyAuraDurationBars()
    end)
    nativeFiltersHooked = true
end

local function BarColor()
    local mode = ns.Get("auraDurationBarColorMode") or "accent"
    if mode == "class" and EUI.GetClassColor then
        local classToken = EUI._playerClass
        if not classToken and UnitClass then
            local _, token = UnitClass("player")
            if not (_G.issecretvalue and _G.issecretvalue(token)) then classToken = token end
        end
        local color = classToken and EUI.GetClassColor(classToken)
        if color then return color.r, color.g, color.b, 1 end
    elseif mode == "custom" then
        local color = ns.Get("auraDurationBarColor") or ns.DEFAULTS.auraDurationBarColor
        return color.r or 1, color.g or 1, color.b or 1, color.a == nil and 1 or color.a
    end
    if EUI.GetAccentColor then
        local r, g, b = EUI.GetAccentColor()
        return r, g, b, 1
    end
    return 0.05, 0.75, 0.58, 1
end

local function TexturePath()
    local key = ns.Get("auraDurationBarTexture") or "gradient-lr"
    if EUI.ResolveTexturePath then
        return EUI.ResolveTexturePath(textures, key, WHITE) or WHITE
    end
    return textures[key] or WHITE
end

local function FontPath()
    local name = ns.Get("auraDurationFont") or "__global"
    if name ~= "__global" and EUI.ResolveFontName then
        local path = EUI.ResolveFontName(name)
        if path then return path end
    end
    return (EUI.GetFontPath and EUI.GetFontPath()) or "Fonts\\FRIZQT__.TTF"
end

local function FontFlag()
    local mode = ns.Get("auraDurationFontOutline") or "__global"
    if mode == "__global" then
        return (EUI.GetFontOutlineFlag and EUI.GetFontOutlineFlag()) or "OUTLINE"
    end
    if EUI.OutlineFlagForMode then return EUI.OutlineFlagForMode(mode) end
    if mode == "outline" then return "OUTLINE" end
    if mode == "thick" then return "THICKOUTLINE" end
    return ""
end

local function ApplyFont(fontString, size)
    local flag = FontFlag()
    if EUI.PrimeFontShadow then EUI.PrimeFontShadow(fontString, flag == "") end
    fontString:SetFont(FontPath(), size, flag)
end

local function TextColor(key)
    local color = ns.Get(key) or ns.DEFAULTS[key] or {}
    return color.r or 1, color.g or 1, color.b or 1,
        color.a == nil and 1 or color.a
end

local function MakeBorder(frame, parent)
    frame.top = frame:CreateTexture(nil, "OVERLAY")
    frame.bottom = frame:CreateTexture(nil, "OVERLAY")
    frame.left = frame:CreateTexture(nil, "OVERLAY")
    frame.right = frame:CreateTexture(nil, "OVERLAY")
    local px = (EUI.PP and EUI.PP.mult) or 1
    frame.top:SetPoint("TOPLEFT", parent, "TOPLEFT")
    frame.top:SetPoint("TOPRIGHT", parent, "TOPRIGHT")
    frame.top:SetHeight(px)
    frame.bottom:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT")
    frame.bottom:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT")
    frame.bottom:SetHeight(px)
    frame.left:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -px)
    frame.left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, px)
    frame.left:SetWidth(px)
    frame.right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -px)
    frame.right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, px)
    frame.right:SetWidth(px)
    for _, region in ipairs({ frame.top, frame.bottom, frame.left, frame.right }) do
        region:SetColorTexture(0, 0, 0, 0.95)
    end
end

local function RegisterDurationBar(button, statusBar)
    if not button.SetDurationBar then return end
    local options = {}
    local interpolation = Enum and Enum.StatusBarInterpolation
    local direction = Enum and Enum.StatusBarTimerDirection
    if interpolation and interpolation.Immediate ~= nil then
        options.interpolation = interpolation.Immediate
    end
    if direction and direction.RemainingTime ~= nil then
        options.direction = direction.RemainingTime
    end
    button:SetDurationBar(statusBar, options)
end

local function BuildRegions(button, d)
    d.ctBar = CreateFrame("StatusBar", nil, button)
    d.ctBar:SetFrameLevel(button:GetFrameLevel() + 1)
    d.ctBarBg = d.ctBar:CreateTexture(nil, "BACKGROUND")
    d.ctBarBg:SetAllPoints(d.ctBar)

    d.ctIcon = button:CreateTexture(nil, "ARTWORK")
    d.ctIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    d.ctText = CreateFrame("Frame", nil, button)
    d.ctText:SetAllPoints(button)
    d.ctText:SetFrameLevel(d.ctBar:GetFrameLevel() + 1)
    d.ctName = d.ctText:CreateFontString(nil, "OVERLAY")
    d.ctName:SetJustifyH("LEFT")
    d.ctDuration = d.ctText:CreateFontString(nil, "OVERLAY")
    d.ctDuration:SetJustifyH("RIGHT")
    d.ctStacks = d.ctText:CreateFontString(nil, "OVERLAY")
    d.ctStacks:SetJustifyH("RIGHT")

    -- AuraButton registrations immediately write their current values. Give
    -- every target region a valid appearance first; an unfonted FontString can
    -- error when the engine performs that initial SetText.
    ApplyFont(d.ctName, Number("auraDurationNameFontSize", 11))
    ApplyFont(d.ctDuration, Number("auraDurationTimeFontSize", 10))
    ApplyFont(d.ctStacks, Number("auraDurationStackFontSize", 10))
    d.ctBar:SetStatusBarTexture(WHITE)

    d.ctBorder = CreateFrame("Frame", nil, button)
    d.ctBorder:SetAllPoints(button)
    d.ctBorder:SetFrameLevel(d.ctText:GetFrameLevel() + 1)
    d.ctBorder:EnableMouse(false)
    MakeBorder(d.ctBorder, button)

    button:SetIcon(d.ctIcon)
    d.akKickIcon = d.ctIcon
    if button.SetSpellName then button:SetSpellName(d.ctName) end
    RegisterDurationBar(button, d.ctBar)
    if button.SetApplicationCount then button:SetApplicationCount(d.ctStacks, {}) end
    if AK.SetDurationTextSafe then
        local formatter = AK.GetDurationFormatter and AK.GetDurationFormatter(true)
        local options = AK.BuildDurationTextOpts and AK.BuildDurationTextOpts(formatter) or {}
        AK.SetDurationTextSafe(button, d.ctDuration, options)
    elseif button.SetDurationText then
        button:SetDurationText(d.ctDuration, {})
    end
    if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
    d.ctBuilt = true
end

local function StyleRegions(button, d)
    if not d.ctBuilt then BuildRegions(button, d) end
    if AK.AurasRestricted and AK.AurasRestricted()
        and not (AK.InCreationWindow and AK.InCreationWindow(button)) then
        if AK.DeferRestyle then AK.DeferRestyle(STYLE_KEY) end
        return
    end

    local height = Number("auraDurationBarHeight", 20)
    local showIcon = ns.Get("auraDurationBarShowIcon") == true
    local iconGap = showIcon and 2 or 0
    local textInset = 4
    local nameSize = Number("auraDurationNameFontSize", 11)
    local timeSize = Number("auraDurationTimeFontSize", 10)
    local stackSize = Number("auraDurationStackFontSize", 10)

    d.ctIcon:ClearAllPoints()
    if showIcon then
        d.ctIcon:SetPoint("TOPLEFT", button, "TOPLEFT")
        d.ctIcon:SetSize(height, height)
        d.ctIcon:Show()
    else
        d.ctIcon:Hide()
    end

    d.ctBar:ClearAllPoints()
    d.ctBar:SetPoint("TOPLEFT", button, "TOPLEFT", showIcon and (height + iconGap) or 0, 0)
    d.ctBar:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
    d.ctBar:SetStatusBarTexture(TexturePath())
    local r, g, b, a = BarColor()
    d.ctBar:SetStatusBarColor(r, g, b, a)
    d.ctBarBg:SetColorTexture(0.025, 0.025, 0.025, 0.88)

    local barLeft = showIcon and (height + iconGap) or 0
    d.ctDuration:ClearAllPoints()
    d.ctDuration:SetPoint("RIGHT", button, "RIGHT", -textInset, 0)
    ApplyFont(d.ctDuration, timeSize)
    d.ctDuration:SetTextColor(TextColor("auraDurationTimeColor"))

    d.ctName:ClearAllPoints()
    d.ctName:SetPoint("LEFT", button, "LEFT", barLeft + textInset, 0)
    d.ctName:SetPoint("RIGHT", d.ctDuration, "LEFT", -4, 0)
    ApplyFont(d.ctName, nameSize)
    d.ctName:SetTextColor(TextColor("auraDurationNameColor"))

    d.ctStacks:ClearAllPoints()
    d.ctStacks:SetPoint("BOTTOMRIGHT", button, "BOTTOMLEFT", height - 2, 1)
    ApplyFont(d.ctStacks, stackSize)
    d.ctStacks:SetTextColor(TextColor("auraDurationStackColor"))
    d.ctStacks:SetShown(showIcon and ns.Get("auraDurationBarShowStacks") == true)
end

AK.styles[STYLE_KEY] = {
    width = BarWidth(),
    height = Number("auraDurationBarHeight", 20),
    noRegions = true,
    noTooltips = false,
    applyExtra = StyleRegions,
}

local function EnsureHost()
    if host then return host end
    host = CreateFrame("Frame", nil, UIParent)
    host:SetClampedToScreen(true)
    host:SetClipsChildren(true)
    host:EnableMouse(false)
    return host
end

local function SafeValue(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return nil end
    return value
end

local function ReadPlayerBuff(spellID)
    if not C_UnitAuras then return nil, false end
    if C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if not ok then return nil, false end
        if aura ~= nil then
            if _G.issecrettable and _G.issecrettable(aura) then return nil, false end
            return aura, true
        end
    end
    if not C_UnitAuras.GetBuffDataByIndex then return nil, true end
    for index = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, "player", index)
        if not ok then return nil, false end
        if aura == nil then return nil, true end
        if not (_G.issecrettable and _G.issecrettable(aura)) then
            local auraSpellID = SafeValue(aura.spellId)
            if auraSpellID == nil then auraSpellID = SafeValue(aura.spellID) end
            if auraSpellID == spellID then return aura, true end
        end
    end
    return nil, true
end

local function AuraApplications(aura)
    local applications = aura and SafeValue(aura.applications)
    if type(applications) ~= "number" then return aura and 1 or 0 end
    return applications
end

local function SpellName(spellID, fallback)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
    return SafeValue(name) or fallback
end

local function SpellTexture(spellID)
    local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
    return SafeValue(texture)
end

local function CreateProgressBar(key)
    local frame = CreateFrame("Frame", nil, EnsureHost())
    frame:EnableMouse(false)
    frame:Hide()
    frame.ctKey = key

    frame.ctBar = CreateFrame("StatusBar", nil, frame)
    frame.ctBar:SetFrameLevel(frame:GetFrameLevel() + 1)
    frame.ctBarBg = frame.ctBar:CreateTexture(nil, "BACKGROUND")
    frame.ctBarBg:SetAllPoints(frame.ctBar)

    frame.ctIcon = frame:CreateTexture(nil, "ARTWORK")
    frame.ctIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    frame.ctText = CreateFrame("Frame", nil, frame)
    frame.ctText:SetAllPoints(frame)
    frame.ctText:SetFrameLevel(frame.ctBar:GetFrameLevel() + 1)
    frame.ctName = frame.ctText:CreateFontString(nil, "OVERLAY")
    frame.ctName:SetJustifyH("LEFT")
    frame.ctDuration = frame.ctText:CreateFontString(nil, "OVERLAY")
    frame.ctDuration:SetJustifyH("RIGHT")
    frame.ctStacks = frame.ctText:CreateFontString(nil, "OVERLAY")
    frame.ctStacks:SetJustifyH("RIGHT")

    frame.ctBorder = CreateFrame("Frame", nil, frame)
    frame.ctBorder:SetAllPoints(frame)
    frame.ctBorder:SetFrameLevel(frame.ctText:GetFrameLevel() + 1)
    frame.ctBorder:EnableMouse(false)
    MakeBorder(frame.ctBorder, frame)

    progressBars[key] = frame
    return frame
end

local function StyleProgressBar(frame)
    local width = BarWidth()
    local height = Number("auraDurationBarHeight", 20)
    local showIcon = ns.Get("auraDurationBarShowIcon") == true
    local iconGap = showIcon and 2 or 0
    local textInset = 4

    frame:SetSize(width, height)
    frame.ctIcon:ClearAllPoints()
    if showIcon then
        frame.ctIcon:SetPoint("TOPLEFT", frame, "TOPLEFT")
        frame.ctIcon:SetSize(height, height)
        frame.ctIcon:Show()
    else
        frame.ctIcon:Hide()
    end

    frame.ctBar:ClearAllPoints()
    frame.ctBar:SetPoint("TOPLEFT", frame, "TOPLEFT", showIcon and (height + iconGap) or 0, 0)
    frame.ctBar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT")
    frame.ctBar:SetStatusBarTexture(TexturePath())
    local r, g, b, a = BarColor()
    frame.ctBar:SetStatusBarColor(r, g, b, a)
    frame.ctBarBg:SetColorTexture(0.025, 0.025, 0.025, 0.88)

    frame.ctDuration:ClearAllPoints()
    frame.ctDuration:SetPoint("RIGHT", frame, "RIGHT", -textInset, 0)
    ApplyFont(frame.ctDuration, Number("auraDurationTimeFontSize", 10))
    frame.ctDuration:SetTextColor(TextColor("auraDurationTimeColor"))

    frame.ctName:ClearAllPoints()
    frame.ctName:SetPoint("LEFT", frame, "LEFT", (showIcon and (height + iconGap) or 0) + textInset, 0)
    frame.ctName:SetPoint("RIGHT", frame.ctDuration, "LEFT", -4, 0)
    ApplyFont(frame.ctName, Number("auraDurationNameFontSize", 11))
    frame.ctName:SetTextColor(TextColor("auraDurationNameColor"))

    frame.ctStacks:ClearAllPoints()
    frame.ctStacks:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", height - 2, 1)
    ApplyFont(frame.ctStacks, Number("auraDurationStackFontSize", 10))
    frame.ctStacks:SetTextColor(TextColor("auraDurationStackColor"))
end

local function EnsureProgressBars(restyle)
    local sleeping = progressBars.sleeping
    local campfire = progressBars.campfire
    local created = not sleeping or not campfire
    sleeping = sleeping or CreateProgressBar("sleeping")
    campfire = campfire or CreateProgressBar("campfire")
    if created or restyle then
        StyleProgressBar(sleeping)
        StyleProgressBar(campfire)
    end
    sleeping.ctName:SetText(SpellName(WELL_RESTED_SPELL_ID, "Well-Rested"))
    sleeping.ctIcon:SetTexture(SpellTexture(WELL_RESTED_SPELL_ID))
    campfire.ctName:SetText(SpellName(WELCOMING_CAMPFIRE_SPELL_ID, "Welcoming Campfire"))
    campfire.ctIcon:SetTexture(SpellTexture(WELCOMING_CAMPFIRE_SPELL_ID))
end

local function ReanchorProgressRows(force)
    if not host then return end
    local height = Number("auraDurationBarHeight", 20)
    local spacing = Number("auraDurationBarSpacing", 3)
    local row = 0
    for _, key in ipairs({ "sleeping", "campfire" }) do
        local frame = progressBars[key]
        if frame and frame.ctActive then
            frame:ClearAllPoints()
            frame:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, row * (height + spacing))
            row = row + 1
        end
    end
    if force or row ~= progressRowCount then
        progressRowCount = row
        if container then
            -- These timers occur out of combat. Keep this guarded in case an
            -- encounter begins while a process aura is changing.
            pcall(function()
                container:ClearAllPoints()
                container:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, row * (height + spacing))
            end)
        end
    end
end

local function SetProgressBarActive(frame, active)
    active = active and true or false
    if frame.ctActive == active then return false end
    frame.ctActive = active
    frame:SetShown(active)
    return true
end

local function FormatProgressTime(seconds)
    seconds = math.max(0, seconds or 0)
    local rounded = math.ceil(seconds)
    if rounded >= 60 then
        return string.format("%d:%02d", math.floor(rounded / 60), rounded % 60)
    end
    return string.format("%ds", rounded)
end

local function UpdateProgressVisuals(forceLayout)
    EnsureProgressBars()
    local sleeping = progressBars.sleeping
    local campfire = progressBars.campfire
    local now = GetTime()
    local sleepRemaining = SLEEP_STACK_SECONDS - (now - sleepProgress.started)
    local campRemaining = campProgress.expiration - now
    local changed = false

    local showSleeping = sleepProgress.active and sleepRemaining > 0
        and ns.Get("auraDurationBars") == true
        and ns.Get("auraDurationSleepingBagProgress") == true
        and ProgressDurationAllowed()
    changed = SetProgressBarActive(sleeping, showSleeping) or changed
    if showSleeping then
        sleeping.ctBar:SetMinMaxValues(0, SLEEP_STACK_SECONDS)
        sleeping.ctBar:SetValue(math.max(0, math.min(SLEEP_STACK_SECONDS, sleepRemaining)))
        sleeping.ctDuration:SetText(FormatProgressTime(sleepRemaining))
        sleeping.ctStacks:SetText(string.format("%d/%d", sleepProgress.targetStacks, MAX_WELL_RESTED_STACKS))
        sleeping.ctStacks:SetShown(ns.Get("auraDurationBarShowIcon") == true
            and ns.Get("auraDurationBarShowStacks") == true)
    end

    local showCampfire = campProgress.active and campRemaining > 0
        and ns.Get("auraDurationBars") == true
        and ns.Get("auraDurationCampfireProgress") == true
        and ProgressDurationAllowed()
    changed = SetProgressBarActive(campfire, showCampfire) or changed
    if showCampfire then
        campfire.ctBar:SetMinMaxValues(0, campProgress.duration)
        campfire.ctBar:SetValue(math.max(0, math.min(campProgress.duration, campRemaining)))
        campfire.ctDuration:SetText(FormatProgressTime(campRemaining))
        campfire.ctStacks:SetText("")
        campfire.ctStacks:Hide()
    end

    if changed or forceLayout then ReanchorProgressRows(true) end
end

local function StopSleepingProgress()
    if not sleepProgress.active then return end
    sleepProgress.active = false
    UpdateProgressVisuals()
end

local function StartSleepingProgress(stacks)
    if ns.Get("auraDurationBars") ~= true
        or ns.Get("auraDurationSleepingBagProgress") ~= true
        or not ProgressDurationAllowed() then
        StopSleepingProgress()
        return
    end
    if type(stacks) ~= "number" then
        local aura, readable = ReadPlayerBuff(WELL_RESTED_SPELL_ID)
        if not readable then return end
        stacks = AuraApplications(aura)
    end
    sleepProgress.active = true
    sleepProgress.started = GetTime()
    -- At 3/3, another minute refreshes the existing three-stack aura rather
    -- than earning a fourth stack.
    sleepProgress.targetStacks = math.min(MAX_WELL_RESTED_STACKS, stacks + 1)
    UpdateProgressVisuals()
end

local function RefreshSleepingProgress(initialize)
    local resting, restingReadable = ReadPlayerBuff(SLEEPING_BAG_RESTING_SPELL_ID)
    local aura, auraReadable = ReadPlayerBuff(WELL_RESTED_SPELL_ID)
    if not (restingReadable and auraReadable) then return end
    local isResting = resting ~= nil
    local stacks = AuraApplications(aura)
    local expiration = aura and SafeValue(aura.expirationTime)
    if type(expiration) ~= "number" then expiration = nil end
    if initialize or lastWellRestedStacks == nil then
        lastWellRestedStacks = stacks
        lastWellRestedExpiration = expiration
        restingAuraActive = isResting
        if not isResting then sleepProgress.active = false end
        UpdateProgressVisuals()
        return
    end

    if not isResting then
        sleepProgress.active = false
    elseif not restingAuraActive then
        -- The dedicated Resting aura is specific to the sleeping bag, so this
        -- also starts correctly inside a party member's bag.
        StartSleepingProgress(stacks)
    elseif sleepProgress.active and stacks > lastWellRestedStacks then
        if stacks < MAX_WELL_RESTED_STACKS then
            -- Each awarded stack begins a fresh one-minute phase.
            sleepProgress.active = true
            sleepProgress.started = GetTime()
            sleepProgress.targetStacks = stacks + 1
        else
            -- The third stack completed the initial sequence. Remaining in the
            -- same bag does not immediately invent a separate refresh phase.
            sleepProgress.active = false
        end
    elseif sleepProgress.active and sleepProgress.targetStacks >= MAX_WELL_RESTED_STACKS
        and stacks >= MAX_WELL_RESTED_STACKS
        and expiration and lastWellRestedExpiration
        and expiration > lastWellRestedExpiration + 1 then
        -- Entering at 3/3 refreshes duration without changing applications.
        sleepProgress.active = false
    elseif stacks < lastWellRestedStacks then
        sleepProgress.active = false
    end
    restingAuraActive = isResting
    lastWellRestedStacks = stacks
    lastWellRestedExpiration = expiration
    UpdateProgressVisuals()
end

local function RefreshCampfireProgress()
    if ns.Get("auraDurationCampfireProgress") ~= true then
        campProgress.active = false
        UpdateProgressVisuals()
        return
    end
    local welcoming, welcomingReadable = ReadPlayerBuff(WELCOMING_CAMPFIRE_SPELL_ID)
    local benefits, benefitsReadable = ReadPlayerBuff(CAMP_BENEFITS_SPELL_ID)
    if not (welcomingReadable and benefitsReadable) then return end
    if not welcoming then
        campProgress.active = false
        UpdateProgressVisuals()
        return
    end

    local now = GetTime()
    if benefits then
        local benefitDuration = SafeValue(benefits.duration)
        local benefitExpiration = SafeValue(benefits.expirationTime)
        local refreshable = type(benefitDuration) == "number" and benefitDuration > 0
            and type(benefitExpiration) == "number" and benefitExpiration > now
        if not refreshable then
            campProgress.active = false
            UpdateProgressVisuals()
            return
        end
    end

    local duration = SafeValue(welcoming.duration)
    local expiration = SafeValue(welcoming.expirationTime)
    if type(duration) ~= "number" or duration <= 0 then duration = SLEEP_STACK_SECONDS end
    if type(expiration) ~= "number" or expiration <= now then
        expiration = now + duration
    end
    campProgress.active = true
    campProgress.duration = duration
    campProgress.expiration = expiration
    UpdateProgressVisuals()
end

local function UpdateProcessTimers(elapsed)
    progressElapsed = progressElapsed + elapsed
    auraPollElapsed = auraPollElapsed + elapsed
    if progressElapsed < 0.1 then return end
    progressElapsed = 0

    if sleepProgress.active
        and GetTime() - sleepProgress.started > SLEEP_STACK_SECONDS + 5 then
        StopSleepingProgress()
    end
    UpdateProgressVisuals()

    if auraPollElapsed >= 0.25 then
        auraPollElapsed = 0
        RefreshSleepingProgress(false)
        RefreshCampfireProgress()
    end
end

local function PositionHost()
    local frame = EnsureHost()
    local width = BarWidth()
    local height = Number("auraDurationBarHeight", 20)
    local spacing = Number("auraDurationBarSpacing", 3)
    local maximum = math.max(1, math.floor(Number("auraDurationBarMax", 8)))
    -- Two extra rows are reserved only in the host's clipping bounds. Hidden
    -- process bars consume no visual space.
    frame:SetSize(width, height * (maximum + 2) + spacing * (maximum + 1))
    frame:ClearAllPoints()

    local playerFrame = PlayerFrame()
    if playerFrame then
        WatchPlayerWidth(playerFrame)
        frame:SetPoint("BOTTOM", playerFrame, "TOP",
            Number("auraDurationBarOffsetX", 0), Number("auraDurationBarOffsetY", 8))
    else
        frame:SetPoint("CENTER", UIParent, "CENTER",
            Number("auraDurationBarOffsetX", 0), Number("auraDurationBarOffsetY", 8) + 80)
    end
end

local function GroupLayout(layoutIndex)
    return {
        elementWidth = BarWidth(),
        elementHeight = Number("auraDurationBarHeight", 20),
        elementSpacing = 0,
        lineSpacing = Number("auraDurationBarSpacing", 3),
        groupSpacing = 0,
        groupLineSpacing = Number("auraDurationBarSpacing", 3),
        layoutIndex = layoutIndex,
    }
end

local function CandidateFilters(ids, fromPlayer, maximumDuration, exclusions)
    local filters = {}
    if ids then
        local include = {}
        for i = 1, #ids do include[ids[i]] = true end
        filters.includeSpellIDs = include
    end
    if exclusions then filters.excludeSpellIDs = exclusions end
    if fromPlayer ~= nil then filters.isFromPlayerOrPlayerPet = fromPlayer end
    if maximumDuration then filters.maxDuration = maximumDuration end
    return filters
end

local function SpellSignature(ids, importantBuffs, ownBuffs, maximumDuration, exclusions)
    local cap = maximumDuration and tostring(maximumDuration) or "any"
    local campfireExcluded = exclusions and exclusions[WELCOMING_CAMPFIRE_SPELL_ID] and "camp-off" or "camp-on"
    return (importantBuffs and "important:" or "ordinary:")
        .. (ownBuffs and "own:" or "tracked:") .. cap .. ":" .. campfireExcluded
        .. ":" .. table.concat(ids, ",")
end

-- AuraContainer candidate filters are declaration-fixed: changing them later
-- with SetAuraGroupCandidateFilters does not make the engine retake the new
-- spell-ID map.  Retire our dedicated container whenever the resolved filter
-- selection changes, matching native Player Aura Bars' custom-buff lifecycle.
local function RetireContainer()
    if not container then return end
    if AK.SetGroupCap then
        pcall(AK.SetGroupCap, container, IMPORTANT_GROUP_KEY, 0)
        pcall(AK.SetGroupCap, container, OWN_GROUP_KEY, 0)
        pcall(AK.SetGroupCap, container, TRACKED_GROUP_KEY, 0)
    end
    if AK.ReleaseContainer then
        AK.ReleaseContainer(container)
    else
        container:Hide()
    end
    container = nil
    containerSpellSignature = nil
end

local function SortMethod()
    local methods = _G.AuraContainerSortMethod
    if not methods then return nil end
    local key = ns.Get("auraDurationSortMethod") or "Expiration"
    -- The unqualified Expiration and Name variants prioritize player-cast
    -- auras before applying their named criterion.  The Only variants give
    -- the user the pure timer/name ordering advertised by the settings UI.
    local native = (key == "Expiration" and "ExpirationOnly")
        or (key == "Name" and "NameOnly") or nil
    return (native and methods[native]) or methods[key]
        or methods.ExpirationOnly or methods.Expiration or methods.Default
end

local function SortDirection()
    local directions = _G.AuraContainerSortDirection
    if not directions then return nil end
    local key = ns.Get("auraDurationSortDirection") == "Reverse"
        and "Reverse" or "Normal"
    return directions[key]
end

local function EnsureContainer(ids, importantBuffs, ownBuffs, maximumDuration, exclusions)
    local signature = SpellSignature(ids, importantBuffs, ownBuffs, maximumDuration, exclusions)
    if container and containerSpellSignature ~= signature then
        RetireContainer()
    end
    if container then return container end
    if not importantBuffs and not ownBuffs and #ids == 0 then return nil end
    local frame = EnsureHost()
    local Flow = AnchorUtil and AnchorUtil.FlowDirection
    local maximum = math.max(1, math.floor(Number("auraDurationBarMax", 8)))
    local trackedSourceFilter
    if ownBuffs then trackedSourceFilter = false end
    local groups = {}
    local layoutIndex = 1
    if importantBuffs then
        groups[#groups + 1] = {
            key = IMPORTANT_GROUP_KEY,
            filter = { "HELPFUL", "IMPORTANT" },
            style = STYLE_KEY,
            maxFrameCount = maximum,
            -- IMPORTANT is Blizzard's combat-safe helpful-aura importance
            -- filter. The duration candidate keeps permanent buffs out.
            candidateFilters = CandidateFilters(nil, nil, maximumDuration or math.huge, exclusions),
            sortMethod = SortMethod(),
            sortDirection = SortDirection(),
            layout = GroupLayout(layoutIndex),
        }
        layoutIndex = layoutIndex + 1
    end
    if ownBuffs then
        groups[#groups + 1] = {
            key = OWN_GROUP_KEY,
            -- The important group owns this overlap when enabled.
            filter = importantBuffs and { "HELPFUL", "!IMPORTANT" } or { "HELPFUL" },
            style = STYLE_KEY,
            maxFrameCount = maximum,
            -- math.huge retains the existing timed-only behavior when the
            -- optional user cutoff is disabled.
            candidateFilters = CandidateFilters(nil, true, maximumDuration or math.huge, exclusions),
            sortMethod = SortMethod(),
            sortDirection = SortDirection(),
            layout = GroupLayout(layoutIndex),
        }
        layoutIndex = layoutIndex + 1
    end
    if #ids > 0 then
        groups[#groups + 1] = {
            key = TRACKED_GROUP_KEY,
            -- The important group owns this overlap when enabled.
            filter = importantBuffs and { "HELPFUL", "!IMPORTANT" } or { "HELPFUL" },
            style = STYLE_KEY,
            maxFrameCount = maximum,
            -- The own-buff group already owns these when enabled. Restricting
            -- this group to other sources prevents the same aura appearing twice.
            candidateFilters = CandidateFilters(ids, trackedSourceFilter, maximumDuration, exclusions),
            sortMethod = SortMethod(),
            sortDirection = SortDirection(),
            layout = GroupLayout(layoutIndex),
        }
    end
    local spec = {
        point = { "BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0 },
        layout = {
            anchorPoint = "BOTTOMLEFT",
            padding = { 0, 0, 0, 0 },
            rowWidth = BarWidth(),
            growthH = Flow and Flow.Right,
            growthV = Flow and Flow.Up,
        },
        groups = groups,
    }
    AK.RequestContainer(frame, "player", spec, function(value)
        container = value
        containerSpellSignature = signature
    end)
    return container
end

local function ApplyNow()
    applyQueued = false
    local width = BarWidth()
    local height = Number("auraDurationBarHeight", 20)
    -- AuraKit's group elementWidth/elementHeight control only flow spacing.
    -- The engine aura buttons take their physical dimensions from the style.
    local style = AK.styles[STYLE_KEY]
    style.width = width
    style.height = height
    PositionHost()
    local ids = SpellIDs()
    local importantBuffs = ns.Get("auraDurationImportantBuffs") == true
    local ownBuffs = ns.Get("auraDurationOwnBuffs") == true
    local maximumDuration = DurationCap()
    local exclusions = ProcessExclusions()
    local processEnabled = ns.Get("auraDurationSleepingBagProgress") == true
        or ns.Get("auraDurationCampfireProgress") == true
    local barsEnabled = ns.Get("auraDurationBars") == true
    local realBarsEnabled = importantBuffs or ownBuffs or #ids > 0
    local active = barsEnabled and (realBarsEnabled or processEnabled)
    local auraContainer
    if realBarsEnabled then
        auraContainer = EnsureContainer(ids, importantBuffs, ownBuffs, maximumDuration, exclusions)
    elseif container then
        RetireContainer()
    end

    local maximum = math.max(1, math.floor(Number("auraDurationBarMax", 8)))
    if auraContainer then
        auraContainer:ClearAllPoints()
        auraContainer:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, 0)
        if AK.SetContainerAnchor then AK.SetContainerAnchor(auraContainer, "BOTTOMLEFT") end
        if AK.SetContainerAxis then AK.SetContainerAxis(auraContainer, false) end
        if AK.SetContainerGrowth and AnchorUtil and AnchorUtil.FlowDirection then
            AK.SetContainerGrowth(auraContainer, AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Up)
        end
        if AK.SetContainerPadding then AK.SetContainerPadding(auraContainer, 0, 0, 0, 0) end
        if AK.SetContainerRowWidth then AK.SetContainerRowWidth(auraContainer, width) end
        local method, direction = SortMethod(), SortDirection()
        local trackedSourceFilter
        if ownBuffs then trackedSourceFilter = false end
        local layoutIndex = 1
        local function UpdateGroup(key, filters, layoutIndex, enabled)
            if auraContainer.SetAuraGroupLayout then
                auraContainer:SetAuraGroupLayout(key, GroupLayout(layoutIndex))
            end
            if auraContainer.SetAuraGroupCandidateFilters then
                auraContainer:SetAuraGroupCandidateFilters(key, filters)
            end
            if auraContainer.SetAuraGroupSortMethod and method ~= nil and direction ~= nil then
                auraContainer:SetAuraGroupSortMethod(key, method, direction)
            end
            if AK.SetGroupCap then
                AK.SetGroupCap(auraContainer, key, active and enabled and maximum or 0)
            end
        end
        if importantBuffs then
            UpdateGroup(IMPORTANT_GROUP_KEY,
                CandidateFilters(nil, nil, maximumDuration or math.huge, exclusions), layoutIndex, true)
            layoutIndex = layoutIndex + 1
        end
        if ownBuffs then
            UpdateGroup(OWN_GROUP_KEY,
                CandidateFilters(nil, true, maximumDuration or math.huge, exclusions), layoutIndex, true)
            layoutIndex = layoutIndex + 1
        end
        if #ids > 0 then
            UpdateGroup(TRACKED_GROUP_KEY,
                CandidateFilters(ids, trackedSourceFilter, maximumDuration, exclusions), layoutIndex, true)
        end
        if active and auraContainer.UpdateAllAuras then auraContainer:UpdateAllAuras() end
    end

    barsActive = active
    EnsureProgressBars(true)
    if not active then
        sleepProgress.active = false
        campProgress.active = false
    else
        RefreshSleepingProgress(lastWellRestedStacks == nil)
        RefreshCampfireProgress()
    end
    UpdateProgressVisuals(true)
    UpdateVisibilityWatcher()
    if AK.RestyleSoon then AK.RestyleSoon(STYLE_KEY) end
end

function ns.ApplyAuraDurationBars()
    InstallNativeFilterHook()
    if applyQueued then return end
    applyQueued = true
    C_Timer.After(0, function()
        local ok, err = pcall(ApplyNow)
        if not ok then geterrorhandler()(err) end
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, addonName)
    if event ~= "ADDON_LOADED" or addonName == "EllesmereUIUnitFrames" then
        InstallNativeFilterHook()
        ns.ApplyAuraDurationBars()
    end
end)

local processEvents = CreateFrame("Frame")
processEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
processEvents:RegisterEvent("UNIT_AURA")
processEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
processEvents:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_ENTERING_WORLD" then
        sleepProgress.active = false
        campProgress.active = false
        lastWellRestedStacks = nil
        lastWellRestedExpiration = nil
        restingAuraActive = false
        RefreshSleepingProgress(true)
        RefreshCampfireProgress()
        UpdateProgressVisuals(true)
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        RefreshSleepingProgress(false)
        RefreshCampfireProgress()
        UpdateProgressVisuals(true)
        return
    end

    if event == "UNIT_AURA" then
        if unit ~= "player" then return end
        RefreshSleepingProgress(false)
        RefreshCampfireProgress()
        return
    end
end)
processEvents:SetScript("OnUpdate", function(_, elapsed)
    UpdateProcessTimers(elapsed)
end)
