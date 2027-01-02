-------------------------------------------------------------------------------
-- Adaptive EllesmereUI Damage Meters height and per-type visibility.
--
-- The native meter owns its data, rows, scrolling, position, and saved manual
-- dimensions.  This layer only changes the live frame height while the normal
-- meter list is visible.  Unlock Mode, the home screen, source breakdowns, and
-- the native options preview all use the native saved height.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local DEFAULT_SAVED_HEIGHT = 150
local states = setmetatable({}, { __mode = "k" })
local visibilityHooked = setmetatable({}, { __mode = "k" })
local reapplyHooked = setmetatable({}, { __mode = "k" })
local mouseoverOwned = setmetatable({}, { __mode = "k" })
local mouseoverType = setmetatable({}, { __mode = "k" })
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

local function NativeConfig(dm)
    return dm and dm.EDM and dm.EDM.DB and dm.EDM.DB()
end

local function WindowConfig(dm, window)
    local cfg = NativeConfig(dm)
    return cfg and cfg.windows and cfg.windows[window.idx]
end

local function TypeKey(dmType)
    return type(dmType) .. ":" .. tostring(dmType)
end

function ns.GetDamageMeterTypeVisibility(dmType)
    local stores = ns.GetMutableTable("damageMetersTypeVisibility")
    if not stores then return nil end
    local key = TypeKey(dmType)
    if type(stores[key]) ~= "table" then
        stores[key] = { visibility = "always" }
    end
    return stores[key]
end

local function InstanceHidden(dm, window)
    local wdb = WindowConfig(dm, window)
    if not wdb then return false end
    local _, instanceType = IsInInstance()
    if wdb.hideInDungeon and instanceType == "party" then return true end
    if wdb.hideInRaid and instanceType == "raid" then return true end
    if wdb.hideInDelve and EUI.IsInDelve and EUI.IsInDelve() then return true end
    if wdb.hideInPvP and (instanceType == "pvp" or instanceType == "arena") then return true end
    if wdb.hideOutOfInstance and (instanceType == "none" or instanceType == nil) then return true end
    return false
end

local function ThreatGatePasses(window)
    if window.curDMType ~= "threat"
        or ns.Get("damageMetersThreatCombatGroupOnly") ~= true then
        return true
    end
    if not (EUI.IsInCombat and EUI.IsInCombat()) then return false end
    if not IsInGroup() then return false end
    local minimum = math.max(2,
        math.floor(tonumber(ns.Get("damageMetersThreatMinGroupSize")) or 2))
    return GetNumGroupMembers() >= minimum
end

local function CommonVisibilityPasses(dm, window)
    if not window or not window.frame or window._parked then return false end
    if dm._toggleHidden or InstanceHidden(dm, window) then return false end
    return true
end

local function ThreatCollapsed(window)
    return window and window.curDMType == "threat"
        and ns.Get("damageMetersThreatCombatGroupOnly") == true
        and not ThreatGatePasses(window)
end

local function TypeVisibility(dm, window)
    if ns.Get("damageMetersPerTypeVisibility") ~= true then return nil end
    local store = ns.GetDamageMeterTypeVisibility(window.curDMType)
    if not store or type(EUI.EvalVisibility) ~= "function" then return true end
    return EUI.EvalVisibility(store)
end

local function ApplyVisibility(dm, window)
    local frame = window and window.frame
    if not frame or window._parked then return end
    if EUI._unlockActive or dm._optionsOpen or dm._dmPreview then
        frame:SetAlpha(1)
        frame:EnableMouse(true)
        frame:Show()
        return
    end

    if not CommonVisibilityPasses(dm, window) then
        frame:Hide()
        return
    end

    local verdict = TypeVisibility(dm, window)
    if verdict == nil then
        -- Per-type rules are disabled. The native updater owns ordinary
        -- visibility; this layer only adjusts the optional Threat gate's size.
        return
    end
    if verdict == true then
        frame:SetAlpha(1)
        frame:EnableMouse(true)
        frame:Show()
    elseif verdict == false then
        frame:Hide()
    end
    -- The shared visibility scanner exclusively owns the shown state for a
    -- "mouseover" verdict. Touching it here would immediately undo a reveal.
end

local function WantsMouseover(dm, window)
    if EUI._unlockActive or dm._optionsOpen or dm._dmPreview then return false end
    if not CommonVisibilityPasses(dm, window) then return false end
    if ns.Get("damageMetersPerTypeVisibility") == true then
        return TypeVisibility(dm, window) == "mouseover"
    end
    -- Match the native scanner's window-specific verdict for empty meters.
    if window._emptyVis ~= nil then return window._emptyVis == "mouseover" end
    local cfg = NativeConfig(dm)
    if cfg and EUI.EvalVisibility then return EUI.EvalVisibility(cfg) == "mouseover" end
    return cfg and EUI.VisWantsMouseover
        and EUI.VisWantsMouseover(cfg, "visibility") or false
end

local function OwnMouseover(dm, window)
    local frame = window and window.frame
    if not frame or not EUI.RegisterMouseoverTarget
        or not EUI.UnregisterMouseoverTarget then return end
    EUI.UnregisterMouseoverTarget(frame)
    EUI.RegisterMouseoverTarget(frame, function()
        return WantsMouseover(dm, window)
    end)
    mouseoverOwned[window] = true
    mouseoverType[window] = window.curDMType
end

local function InstallVisibility(dm, window)
    if not window or not window.frame then return end
    if not visibilityHooked[window] and type(window.UpdateVisibility) == "function" then
        hooksecurefunc(window, "UpdateVisibility", function()
            ApplyVisibility(dm, window)
        end)
        visibilityHooked[window] = true
    end
    if not reapplyHooked[window] and type(window.Reapply) == "function" then
        hooksecurefunc(window, "Reapply", function()
            C_Timer.After(0, function()
                OwnMouseover(dm, window)
                ApplyVisibility(dm, window)
            end)
        end)
        reapplyHooked[window] = true
    end
    if not mouseoverOwned[window] or mouseoverType[window] ~= window.curDMType then
        OwnMouseover(dm, window)
    end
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
    -- The Threat combat/group gate collapses only the result body. It still
    -- needs the adaptive sizing path when general adaptive height is disabled.
    if ns.Get("damageMetersAdaptiveHeight") ~= true
        and not ThreatCollapsed(window) then return false end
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

    local collapsed = ThreatCollapsed(window)
    local count = collapsed and 0
        or math.max(0, math.floor(tonumber(window.visibleCount) or 0))
    local maxRows = math.max(1, math.floor(tonumber(ns.Get("damageMetersMaxRows")) or 8))
    local minRows = collapsed and 0
        or math.max(0, math.floor(tonumber(ns.Get("damageMetersMinRows")) or 0))
    minRows = math.min(minRows, maxRows)
    local rows = math.min(math.max(count, minRows), maxRows)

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
    local headerOnly = headerHeight + (2 * inset)
    local target = headerOnly + (rows * stride)

    if ns.Get("damageMetersUseMaxHeight") == true then
        local cap = math.max(headerOnly, tonumber(ns.Get("damageMetersMaxHeight")) or 250)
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
            InstallVisibility(dm, window)
            ApplyVisibility(dm, window)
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
