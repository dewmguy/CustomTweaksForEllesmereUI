-------------------------------------------------------------------------------
-- EllesmereUI nameplate threat bars.
--
-- The native nameplate module continues to own plates, health bars, threat
-- calculations, colors, and lifecycle.  This layer adds only a thin percentage
-- bar inside the bottom edge of each native health bar.  It discovers plates
-- through the module's published namespace and hooks each pooled plate after it
-- is acquired, leaving EllesmereUI's source and saved profile untouched.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local WHITE = "Interface\\Buttons\\WHITE8X8"
local states = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local applyQueued

local function Nameplates()
    return EUI._ModuleNS and EUI._ModuleNS["EllesmereUINameplates"]
end

local function Number(value, fallback)
    value = tonumber(value)
    return value or fallback
end

local function Color(key)
    local color = ns.Get(key) or ns.DEFAULTS[key]
    return Number(color and color.r, 1), Number(color and color.g, 1),
        Number(color and color.b, 1), Number(color and color.a, 1)
end

local function NativeColor(np, key)
    local profile = np.db and np.db.profile
    local color = (profile and profile[key]) or (np.defaults and np.defaults[key])
    if color then return color.r, color.g, color.b end
    return 1, 1, 1
end

local function HidePlate(plate)
    local state = states[plate]
    if state and state.bar then state.bar:Hide() end
end

local function EnsureBar(plate)
    local state = states[plate]
    if state then return state end
    if not (plate and plate.health) then return end

    local bar = CreateFrame("StatusBar", nil, plate.health)
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(0)
    bar:SetStatusBarTexture(WHITE)
    bar:SetFrameLevel(plate.health:GetFrameLevel() + 4)
    bar:EnableMouse(false)
    bar:Hide()

    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(bar)
    background:SetTexture(WHITE)

    state = { bar = bar, background = background }
    state.painter = {
        SetFormattedText = function() end,
        SetTextColor = function(_, r, g, b)
            bar:SetStatusBarColor(r, g, b, 1)
        end,
    }
    states[plate] = state
    return state
end

local function ApplyAppearance(plate, state)
    local height = math.max(1, Number(ns.Get("nameplateThreatBarHeight"), 3))
    local snap = EUI.PP and EUI.PP.Snap
    if snap then height = snap(height) end

    state.bar:ClearAllPoints()
    state.bar:SetPoint("BOTTOMLEFT", plate.health, "BOTTOMLEFT", 0, 0)
    state.bar:SetPoint("BOTTOMRIGHT", plate.health, "BOTTOMRIGHT", 0, 0)
    state.bar:SetHeight(height)
    state.bar:SetFrameLevel(plate.health:GetFrameLevel() + 4)
    state.background:SetColorTexture(Color("nameplateThreatBarBackgroundColor"))
end

local function PaintThreatColor(np, state, unit, pct, status, isTanking)
    if ns.Get("nameplateThreatBarColorMode") == "custom" then
        state.bar:SetStatusBarColor(Color("nameplateThreatBarColor"))
        return
    end

    -- Reuse Ellesmere's role-aware resolver first.  It already accounts for
    -- tank versus damage roles, off-tanks, groups/pets, and the user's current
    -- native threat colors.  Secret-folded components go straight to the
    -- texture setter and are never compared or cached here.
    if type(np.ResolveThreatColor) == "function" then
        local r, g, b = np.ResolveThreatColor(unit)
        if type(r) ~= "nil" then
            state.bar:SetStatusBarColor(r, g, b, 1)
            return
        end
    end

    local plainStatus = UnitThreatSituation("player", unit)
    if type(plainStatus) == "number"
        and not (_G.issecretvalue and _G.issecretvalue(plainStatus)) then
        if np._npThreatColorsOn then
            -- A nil resolver result is the role's normal/safe state: tank with
            -- aggro or damage/healer without it.  Use the corresponding native
            -- safe color even when that color is not painting the health bar.
            local key = plainStatus >= 3 and "tankHasAggro" or "dpsNoAggro"
            state.bar:SetStatusBarColor(NativeColor(np, key))
        elseif GetThreatStatusColor then
            state.bar:SetStatusBarColor(GetThreatStatusColor(plainStatus))
        else
            state.bar:SetStatusBarColor(NativeColor(np, "tankHasAggro"))
        end
        return
    end

    -- Restricted nameplate threat values can be secret.  Ellesmere's native
    -- painter performs the permitted C-side tanking fold; the proxy forwards
    -- only its resolved color to this status bar.
    if type(EUI.PaintThreatPct) == "function" then
        EUI.PaintThreatPct(state.painter, pct, status, isTanking, true)
    else
        state.bar:SetStatusBarColor(NativeColor(np, "tankHasAggro"))
    end
end

local function UpdatePlate(plate)
    if not plate then return end
    if ns.Get("nameplateThreatBars") ~= true then
        HidePlate(plate)
        return
    end

    local unit = plate.unit
    if not (unit and plate.health and UnitExists(unit)) then
        HidePlate(plate)
        return
    end

    local isTanking, status, pct = UnitDetailedThreatSituation("player", unit)
    if type(pct) ~= "number" then
        HidePlate(plate)
        return
    end

    local np = Nameplates()
    if not np then return end
    local state = EnsureBar(plate)
    if not state then return end
    ApplyAppearance(plate, state)
    state.bar:SetValue(pct)
    PaintThreatColor(np, state, unit, pct, status, isTanking)
    state.bar:Show()
end

local function HookPlate(plate)
    if not plate or hooked[plate] then return end
    if type(plate.UpdateHealthColor) == "function" then
        hooksecurefunc(plate, "UpdateHealthColor", UpdatePlate)
    end
    if type(plate.ClearUnit) == "function" then
        hooksecurefunc(plate, "ClearUnit", HidePlate)
    end
    hooked[plate] = true
end

local function UpdateUnit(unit)
    local np = Nameplates()
    local plate = np and np.plates and np.plates[unit]
    if not plate then return end
    HookPlate(plate)
    UpdatePlate(plate)
end

local function UpdateAll()
    local np = Nameplates()
    if not (np and type(np.plates) == "table") then return end
    for _, plate in pairs(np.plates) do
        HookPlate(plate)
        UpdatePlate(plate)
    end
end

local function QueueApply(unit)
    if unit then
        C_Timer.After(0, function() UpdateUnit(unit) end)
        return
    end
    if applyQueued then return end
    applyQueued = true
    C_Timer.After(0, function()
        applyQueued = false
        UpdateAll()
    end)
end

function ns.ApplyNameplateThreatBars()
    UpdateAll()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ROLES_ASSIGNED")
events:RegisterEvent("UNIT_THREAT_LIST_UPDATE")
events:RegisterEvent("UNIT_THREAT_SITUATION_UPDATE")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "ADDON_LOADED" then
        if unit == "EllesmereUINameplates" then QueueApply() end
    elseif event == "NAME_PLATE_UNIT_ADDED"
        or event == "UNIT_THREAT_LIST_UPDATE"
        or event == "UNIT_THREAT_SITUATION_UPDATE" then
        QueueApply(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local np = Nameplates()
        local plate = np and np.plates and np.plates[unit]
        if plate then HidePlate(plate) end
    else
        QueueApply()
    end
end)
