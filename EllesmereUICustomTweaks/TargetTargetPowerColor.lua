-------------------------------------------------------------------------------
-- Class-colored target-of-target power bar.
--
-- EllesmereUI already owns the bar and a secret-safe class-color path for it.
-- The mini-frame options do not expose that path, so Custom Tweaks temporarily
-- enables its native setting only for a paint call, then restores the profile
-- immediately.  No EllesmereUI source or saved profile value is changed.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local hooked = setmetatable({}, { __mode = "k" })
local hookedTextures = setmetatable({}, { __mode = "k" })
local painting
local queued

local function UnitFrames()
    return EUI._ModuleNS and EUI._ModuleNS["EllesmereUIUnitFrames"]
end

local function TargetTargetPower(uf)
    local internals = uf and uf._internals
    local frame = internals and internals.frames and internals.frames.targettarget
    return frame and frame.Power
end

local function QueueApply()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        ns.ApplyTargetTargetPowerColor()
    end)
end

local function HookPower(power)
    if not power then return end
    if not hooked[power] then
        hooksecurefunc(power, "SetStatusBarColor", function()
            if not painting and ns.Get("targetTargetClassPower") == true then
                QueueApply()
            end
        end)
        hooked[power] = true
    end
    -- A native settings refresh may repaint a configured gradient without
    -- calling SetStatusBarColor.  Follow that path as well so class color
    -- remains authoritative after changing other unit-frame options.
    local texture = power:GetStatusBarTexture()
    if texture and not hookedTextures[texture] and type(texture.SetGradient) == "function" then
        hooksecurefunc(texture, "SetGradient", function()
            if not painting and ns.Get("targetTargetClassPower") == true then
                QueueApply()
            end
        end)
        hookedTextures[texture] = true
    end
end

local function PaintNative(power, settings, forceClass)
    local painter = power and power.PostUpdateColor
    if type(painter) ~= "function" then return end

    local originalClass = settings.powerClassColored
    local originalPower = settings.powerPercentPowerColor
    if forceClass then
        settings.powerPercentPowerColor = true
        settings.powerClassColored = true
    end
    painting = true
    local ok, err = pcall(painter, power)
    painting = nil
    settings.powerClassColored = originalClass
    settings.powerPercentPowerColor = originalPower
    if not ok then geterrorhandler()(err) end
end

function ns.ApplyTargetTargetPowerColor()
    local uf = UnitFrames()
    local profile = uf and uf.db and uf.db.profile
    local settings = profile and profile.targettarget
    local power = TargetTargetPower(uf)
    if not (settings and power) then return end

    HookPower(power)
    PaintNative(power, settings, ns.Get("targetTargetClassPower") == true)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UNIT_TARGET")
events:RegisterEvent("UNIT_POWER_UPDATE")
events:RegisterEvent("UNIT_POWER_FREQUENT")
events:RegisterEvent("UNIT_MAXPOWER")
events:RegisterEvent("UNIT_DISPLAYPOWER")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "ADDON_LOADED" then
        if unit == "EllesmereUIUnitFrames" then QueueApply() end
    elseif event == "UNIT_TARGET" then
        if unit == "target" then QueueApply() end
    elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT"
        or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
        if unit == "targettarget" then QueueApply() end
    else
        QueueApply()
    end
end)
