-------------------------------------------------------------------------------
-- Adaptive EllesmereUI Damage Meters height.
--
-- The native meter owns its data, rows, scrolling, position, and saved manual
-- dimensions.  This layer only changes the live frame height while the normal
-- meter list is visible.  Unlock Mode, the home screen, source breakdowns, and
-- the native options preview all use the native saved height.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local MIN_HEIGHT_FALLBACK = 50
local DEFAULT_SAVED_HEIGHT = 150
local states = setmetatable({}, { __mode = "k" })
local ticker

local function DamageMeters()
    return EUI._ModuleNS and EUI._ModuleNS["EllesmereUIDamageMeters"]
end

local function SavedHeight(dm, window)
    local cfg = dm.EDM and dm.EDM.DB and dm.EDM.DB()
    local windows = cfg and cfg.windows
    local wdb = windows and windows[window.idx]
    return tonumber(wdb and wdb.height) or DEFAULT_SAVED_HEIGHT
end

local function SetHeight(frame, height)
    local snap = EUI.PP and EUI.PP.Snap
    if snap then height = snap(height) else height = math.floor(height + 0.5) end
    if math.abs((frame:GetHeight() or 0) - height) > 0.1 then
        frame:SetHeight(height)
    end
    return height
end

local function RestoreWindow(dm, window)
    local state = states[window]
    if not state or not state.adaptive then return end
    state.adaptive = false
    state.height = SetHeight(window.frame, SavedHeight(dm, window))
end

local function CanAdapt(dm, window)
    if ns.Get("damageMetersAdaptiveHeight") ~= true then return false end
    if EUI._unlockActive or dm._optionsOpen or dm._dmPreview then return false end
    if window._parked or window.resizing or window.sourceOpen then return false end
    -- The viewport is hidden by the native home page.  Its own scrollable cards
    -- need the full manually configured window height.
    if not window.viewport or not window.viewport:IsShown() then return false end
    return window.frame ~= nil
end

local function AdaptiveHeight(dm, window)
    local frame = window.frame
    local cfg = dm.EDM and dm.EDM.DB and dm.EDM.DB()
    if not cfg then return end

    local count = math.max(0, math.floor(tonumber(window.visibleCount) or 0))
    local maxRows = math.max(1, math.floor(tonumber(ns.Get("damageMetersMaxRows")) or 8))
    local rows = math.min(count, maxRows)

    local stride = (cfg.barHeight or 18) + (cfg.barSpacing or 2)
    -- The native content height is exactly visibleCount * its pixel-snapped
    -- stride. Reading it keeps this layer aligned with every bar-height, scale,
    -- and spacing combination without copying the meter's layout math.
    if count > 0 and window.content then
        local contentHeight = window.content:GetHeight()
        if contentHeight and contentHeight > 0 then stride = contentHeight / count end
    end

    local headerHeight = window.header and window.header:GetHeight() or cfg.hdrHeight or 22
    local inset = type(dm.DMClassicInset) == "function" and dm.DMClassicInset() or 0
    local minHeight = MIN_HEIGHT_FALLBACK
    local target = math.max(minHeight, headerHeight + (2 * inset) + (rows * stride))

    if ns.Get("damageMetersUseMaxHeight") == true then
        local cap = math.max(minHeight, tonumber(ns.Get("damageMetersMaxHeight")) or 250)
        target = math.min(target, cap)
    end

    local state = states[window]
    if not state then
        state = {}
        states[window] = state
    end
    state.adaptive = true
    state.height = SetHeight(frame, target)
end

local function UpdateAll()
    local dm = DamageMeters()
    if not dm or type(dm._windows) ~= "table" then return end

    for _, window in ipairs(dm._windows) do
        if window and window.frame then
            if CanAdapt(dm, window) then
                AdaptiveHeight(dm, window)
            else
                RestoreWindow(dm, window)
            end
        end
    end
end

function ns.ApplyDamageMeterAdaptiveHeight()
    UpdateAll()
    if ticker then return end
    -- The native row count changes on its own refresh cadence.  A light poll
    -- follows that published count and also notices Unlock/options transitions.
    ticker = C_Timer.NewTicker(0.25, UpdateAll)
end
