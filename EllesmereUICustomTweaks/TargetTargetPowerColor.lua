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
local wrappedPosts = setmetatable({}, { __mode = "k" })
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

local function PostIsWrapped(power)
    local state = wrappedPosts[power]
    return state and power.PostUpdateColor == state.wrapper
end

local function HookPower(power)
    if not power then return end
    if not hooked[power] then
        hooksecurefunc(power, "SetStatusBarColor", function()
            if not painting and ns.Get("targetTargetClassPower") == true
                and not PostIsWrapped(power) then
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
            if not painting and ns.Get("targetTargetClassPower") == true
                and not PostIsWrapped(power) then
                QueueApply()
            end
        end)
        hookedTextures[texture] = true
    end
end

local function WrapPostUpdate(power)
    if not power then return false end
    if PostIsWrapped(power) then return true end

    local native = power.PostUpdateColor
    if type(native) ~= "function" then return false end

    local wrapper
    wrapper = function(self, ...)
        local uf = UnitFrames()
        local profile = uf and uf.db and uf.db.profile
        local settings = profile and profile.targettarget
        if not settings or ns.Get("targetTargetClassPower") ~= true then
            return native(self, ...)
        end

        -- The eventless target-of-target frame is repainted every 0.5 seconds.
        -- Its power painter applies the normal power color immediately before
        -- PostUpdateColor.  Force the native class-color branch inside that
        -- same paint pass so the intermediate mana-blue frame is never drawn.
        local originalClass = settings.powerClassColored
        local originalPower = settings.powerPercentPowerColor
        settings.powerPercentPowerColor = true
        settings.powerClassColored = true
        painting = true
        local ok, err = pcall(native, self, ...)
        painting = nil
        settings.powerClassColored = originalClass
        settings.powerPercentPowerColor = originalPower
        if not ok then geterrorhandler()(err) end
    end

    wrappedPosts[power] = { native = native, wrapper = wrapper }
    power.PostUpdateColor = wrapper
    return true
end

local function PaintNative(power)
    local painter = power and power.PostUpdateColor
    if type(painter) ~= "function" then return end
    local ok, err = pcall(painter, power)
    if not ok then geterrorhandler()(err) end
end

function ns.ApplyTargetTargetPowerColor()
    local uf = UnitFrames()
    local profile = uf and uf.db and uf.db.profile
    local settings = profile and profile.targettarget
    local power = TargetTargetPower(uf)
    if not (settings and power) then return end

    HookPower(power)
    if not WrapPostUpdate(power) then return end
    PaintNative(power)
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
