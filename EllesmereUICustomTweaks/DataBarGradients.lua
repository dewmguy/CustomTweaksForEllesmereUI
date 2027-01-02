-------------------------------------------------------------------------------
-- XP and reputation data-bar presentation overrides.
--
-- EllesmereUI continues to own bar creation, values, quest scanning, reactive
-- reputation colors, visibility, textures, borders and layout. Custom Tweaks
-- only repaints the exposed textures:
--   * XP quest bands become a continuous four-color progression.
--   * Reputation gets a configurable background and fill-to-background blend.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local hookedXPFrames = setmetatable({}, { __mode = "k" })
local hookedRepFrames = setmetatable({}, { __mode = "k" })
local hooksInstalled
local queued
local repPainting
local xpRestoring
local gradA = CreateColor(1, 1, 1, 1)
local gradB = CreateColor(1, 1, 1, 1)

local function Number(value, fallback)
    value = tonumber(value)
    return value or fallback
end

local function ActionBars()
    return EUI._ModuleNS and EUI._ModuleNS["EllesmereUIActionBars"]
end

local function BarSettings(ab, key)
    local profile = ab and ab.EAB and ab.EAB.db and ab.EAB.db.profile
    return profile and profile.bars and profile.bars[key]
end

local function SetGradient(texture, direction, first, second)
    if not (texture and texture.SetGradient) then return end
    gradA:SetRGBA(Number(first.r, 1), Number(first.g, 1),
        Number(first.b, 1), Number(first.a, 1))
    gradB:SetRGBA(Number(second.r, 1), Number(second.g, 1),
        Number(second.b, 1), Number(second.a, 1))
    texture:SetGradient(direction, gradA, gradB)
end

local function QueueApply(delay)
    if delay and delay > 0 then
        C_Timer.After(delay, function()
            if ns.ApplyDataBarGradients then ns.ApplyDataBarGradients() end
        end)
        return
    end
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = nil
        if ns.ApplyDataBarGradients then ns.ApplyDataBarGradients() end
    end)
end

-------------------------------------------------------------------------------
-- XP quest gradient
-------------------------------------------------------------------------------
local function XPHost(frame)
    local host = frame._ctXPGradientHost
    if host then return host end

    local bar = frame._bar
    if not bar then return end
    host = CreateFrame("Frame", nil, frame)
    host:SetAllPoints(bar)
    host:EnableMouse(false)
    local level = bar:GetFrameLevel() + 1
    if frame._textHost and frame._textHost.GetFrameLevel then
        level = math.min(level, math.max(frame:GetFrameLevel(), frame._textHost:GetFrameLevel() - 1))
    end
    host:SetFrameLevel(level)

    host.done = host:CreateTexture(nil, "ARTWORK", nil, 1)
    host.incomplete = host:CreateTexture(nil, "ARTWORK", nil, 2)
    host.done:SetHorizTile(false)
    host.done:SetVertTile(false)
    host.incomplete:SetHorizTile(false)
    host.incomplete:SetVertTile(false)
    frame._ctXPGradientHost = host
    return host
end

local function HideXPGradient(frame)
    local host = frame and frame._ctXPGradientHost
    if host then host:Hide() end
end

local function PositionSegment(texture, host, orientation, startFraction, endFraction)
    startFraction = math.max(0, math.min(1, startFraction or 0))
    endFraction = math.max(startFraction, math.min(1, endFraction or 0))
    if endFraction - startFraction <= 0.00001 then
        texture:Hide()
        return false
    end

    texture:ClearAllPoints()
    if orientation == "VERTICAL" then
        local height = math.max(0.01, Number(host:GetHeight(), 1))
        texture:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, height * startFraction)
        texture:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, height * startFraction)
        texture:SetHeight(math.max(0.01, height * (endFraction - startFraction)))
    else
        local width = math.max(0.01, Number(host:GetWidth(), 1))
        texture:SetPoint("TOPLEFT", host, "TOPLEFT", width * startFraction, 0)
        texture:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", width * startFraction, 0)
        texture:SetWidth(math.max(0.01, width * (endFraction - startFraction)))
    end
    texture:Show()
    return true
end

local function RestoreNativeXP(ab, frame, s, current, maximum)
    local host = frame._ctXPGradientHost
    if not host or not host:IsShown() then return end
    HideXPGradient(frame)
    if type(ab.ApplyXPQuestOverlay) ~= "function" then return end
    xpRestoring = true
    ab.ApplyXPQuestOverlay(frame, s)
    xpRestoring = nil
    -- Newer overlays restore their own masks and hide empty quest bands.
    if frame._questMax then return end
    local incomplete, done = frame._questBar, frame._questDoneBar
    if not (s.questOverlay and incomplete and done) then return end

    maximum = math.max(1, Number(maximum, UnitXPMax("player")))
    current = math.max(0, Number(current, UnitXP("player")))
    local doneEnd = math.min(current + Number(frame._xpQuestDone, 0), maximum)
    incomplete:SetMinMaxValues(0, maximum)
    incomplete:SetValue(math.min(doneEnd + Number(frame._xpQuestInc, 0), maximum))
    done:SetMinMaxValues(0, maximum)
    done:SetValue(doneEnd)
    incomplete:Show()
    done:Show()
end

local function PaintXP(ab, frame, s, current, maximum)
    if not (frame and frame._bar and s) then return end
    current = math.max(0, Number(current, frame._ctXPCurrent or UnitXP("player")))
    maximum = math.max(1, Number(maximum, frame._ctXPMaximum or UnitXPMax("player")))
    frame._ctXPCurrent, frame._ctXPMaximum = current, maximum

    local direction, sr, sg, sb, sa, er, eg, eb, ea
    if type(ab.XPBarGradient) == "function" then
        direction, sr, sg, sb, sa, er, eg, eb, ea = ab.XPBarGradient(s)
    end
    local orientation = s.orientation or "HORIZONTAL"
    local progressionGradient = direction == orientation
    if ns.Get("xpQuestGradientBlend") ~= true or not s.questOverlay
        or not progressionGradient then
        RestoreNativeXP(ab, frame, s, current, maximum)
        return
    end

    local host = XPHost(frame)
    if not host then return end
    local incomplete, done = frame._questBar, frame._questDoneBar
    if incomplete then incomplete:Hide() end
    if done then done:Hide() end

    local currentEnd = math.min(current, maximum)
    local doneEnd = math.min(currentEnd + Number(frame._xpQuestDone, 0), maximum)
    local incompleteEnd = math.min(doneEnd + Number(frame._xpQuestInc, 0), maximum)
    local endColor = { r = er, g = eg, b = eb, a = ea }
    local dr, dg, db, da = ab.XPQuestColor(s, true)
    local ir, ig, ib, ia = ab.XPQuestColor(s, false)
    local doneColor = { r = dr, g = dg, b = db, a = da }
    local incompleteColor = { r = ir, g = ig, b = ib, a = ia }
    local texture = (frame._xpArtOn ~= "frame" or s.questOverlayTexture)
        and type(ab.ResolveDataBarTexture) == "function"
        and ab.ResolveDataBarTexture(s.questOverlayTexture or s.barTexture)
        or "Interface\\BUTTONS\\WHITE8X8"

    host.done:SetTexture(texture)
    host.incomplete:SetTexture(texture)
    if PositionSegment(host.done, host, orientation, currentEnd / maximum, doneEnd / maximum) then
        SetGradient(host.done, direction, endColor, doneColor)
    end
    if PositionSegment(host.incomplete, host, orientation, doneEnd / maximum, incompleteEnd / maximum) then
        SetGradient(host.incomplete, direction,
            doneEnd > currentEnd and doneColor or endColor, incompleteColor)
    end
    host:Show()
end

local function HookXPFrame(ab, frame)
    if not (frame and frame._bar) or hookedXPFrames[frame] then return end
    frame._bar:HookScript("OnSizeChanged", function()
        if ns.Get("xpQuestGradientBlend") == true then QueueApply() end
    end)
    hookedXPFrames[frame] = true
end

-------------------------------------------------------------------------------
-- Reputation background and gradient
-------------------------------------------------------------------------------
local function RepBackgroundColor()
    local color = ns.Get("repBarBackgroundColor")
        or ns.DEFAULTS.repBarBackgroundColor
    return {
        r = Number(color.r, 0),
        g = Number(color.g, 0),
        b = Number(color.b, 0),
        a = Number(color.a, 1),
    }
end

local function CacheNativeBackground(frame)
    if frame._ctRepNativeBackground then return end
    local bg = frame._bg
    local r, g, b, a
    if bg and type(bg.GetColorTexture) == "function" then
        r, g, b, a = bg:GetColorTexture()
    end
    frame._ctRepNativeBackground = {
        r = Number(r, 0.06), g = Number(g, 0.06),
        b = Number(b, 0.08), a = Number(a, 0.85),
    }
end

local function HookRepFrame(ab, frame, s)
    if not (frame and frame._bar) or hookedRepFrames[frame] then return end
    CacheNativeBackground(frame)
    local bar = frame._bar
    if not frame._ctRepReactive and not (s.gradientEnabled and type(ab.PaintDataBarFill) == "function") then
        local r, g, b, a = bar:GetStatusBarColor()
        frame._ctRepReactive = {
            r = Number(r, 0.8), g = Number(g, 0.7),
            b = Number(b, 0.2), a = Number(a, 1),
        }
    end
    if type(ab.PaintDataBarFill) ~= "function" then
        hooksecurefunc(bar, "SetStatusBarColor", function(_, nr, ng, nb, na)
            if repPainting then return end
            frame._ctRepReactive = {
                r = Number(nr, 0.8), g = Number(ng, 0.7),
                b = Number(nb, 0.2), a = Number(na, 1),
            }
            QueueApply()
        end)
    end
    hooksecurefunc(bar, "SetStatusBarTexture", function()
        if not repPainting then QueueApply() end
    end)
    hookedRepFrames[frame] = true
end

local function PaintRep(ab, frame, s)
    if not (frame and frame._bar and frame._bg and s) then return end
    HookRepFrame(ab, frame, s)
    local nativeBackground = frame._ctRepNativeBackground
    local background = ns.Get("repBarCustomBackground") == true
        and RepBackgroundColor() or nativeBackground
    frame._bg:SetColorTexture(background.r, background.g, background.b, background.a)

    -- A gradient painted before our hook was installed has a white base.
    -- Ask the native updater to resolve the start color on first use.
    if not frame._ctRepReactive and frame._updateFunc and ns.Get("repBarFillGradient") == true then
        frame._updateFunc()
        return
    end
    local reactive = frame._ctRepReactive
    if not reactive then return end
    local bar = frame._bar
    repPainting = true
    if ns.Get("repBarFillGradient") == true then
        bar:SetStatusBarColor(1, 1, 1, 1)
        local texture = bar:GetStatusBarTexture()
        if EUI.Gradient and EUI.Gradient.Forget then EUI.Gradient.Forget(texture) end
        SetGradient(texture, (s.orientation == "VERTICAL") and "VERTICAL" or "HORIZONTAL",
            reactive, background)
        frame._ctRepGradientActive = true
    elseif frame._ctRepGradientActive then
        frame._ctRepGradientActive = nil
        if type(ab.PaintDataBarFill) == "function" then
            ab.PaintDataBarFill(bar, s, reactive.r, reactive.g, reactive.b)
        else
            bar:SetStatusBarColor(reactive.r, reactive.g, reactive.b, reactive.a)
        end
    end
    repPainting = nil
end

local function InstallHooks(ab)
    if hooksInstalled then return end
    if type(hooksecurefunc) ~= "function" then return end
    if type(ab.PaintDataBarFill) == "function" then
        -- The native gradient writes white to SetStatusBarColor. Capture the
        -- resolved faction, custom or accent color at the painter instead.
        hooksecurefunc(ab, "PaintDataBarFill", function(bar, s, r, g, b)
            local frame = ab.dataBarFrames and ab.dataBarFrames.RepBar
            if repPainting or not frame or frame._bar ~= bar then return end
            frame._ctRepReactive = { r = r, g = g, b = b, a = 1 }
            frame._ctRepGradientActive = nil
            if ns.Get("repBarFillGradient") == true then PaintRep(ab, frame, s) end
        end)
    end
    if type(ab.PaintXPFill) == "function" then
        hooksecurefunc(ab, "PaintXPFill", function(frame, s, current, maximum)
            PaintXP(ab, frame, s, current, maximum)
        end)
    end
    if type(ab.ApplyXPQuestOverlay) == "function" then
        hooksecurefunc(ab, "ApplyXPQuestOverlay", function(frame, s)
            if xpRestoring then return end
            C_Timer.After(0, function()
                PaintXP(ab, frame, s, frame._ctXPCurrent, frame._ctXPMaximum)
            end)
        end)
    end
    if type(ab.ApplyDataBarLayout) == "function" then
        hooksecurefunc(ab, "ApplyDataBarLayout", function(key)
            if key == "XPBar" or key == "RepBar" then QueueApply() end
        end)
    end
    hooksInstalled = true
end

function ns.ApplyDataBarGradients()
    local ab = ActionBars()
    local frames = ab and ab.dataBarFrames
    if not (ab and frames) then return end
    InstallHooks(ab)

    local xp = frames.XPBar
    local xpSettings = BarSettings(ab, "XPBar")
    if xp and xpSettings then
        HookXPFrame(ab, xp)
        PaintXP(ab, xp, xpSettings, xp._ctXPCurrent, xp._ctXPMaximum)
    end

    local rep = frames.RepBar
    local repSettings = BarSettings(ab, "RepBar")
    if rep and repSettings then PaintRep(ab, rep, repSettings) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("UPDATE_EXHAUSTION")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("UPDATE_FACTION")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 ~= "EllesmereUIActionBars" then return end
    QueueApply()
    if event == "QUEST_LOG_UPDATE" then QueueApply(0.15) end
end)
