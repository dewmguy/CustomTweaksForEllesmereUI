-------------------------------------------------------------------------------
-- Movable Blizzard taxi/flight map.
--
-- FlightMapFrame is a centered UIPanel with no drag behavior. This keeps the
-- panel manager and map canvas intact, adding only a narrow title-bar handle
-- and reapplying a Custom Tweaks-owned position after Blizzard shows it.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local configured = setmetatable({}, { __mode = "k" })
local knownFrames = setmetatable({}, { __mode = "k" })

local function IsSafeNumber(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return false end
    return type(value) == "number"
end

local function SavedPosition()
    local position = ns.Get("taxiMapPosition")
    if type(position) ~= "table" then return nil end
    if not IsSafeNumber(position.x) or not IsSafeNumber(position.y) then return nil end
    return position
end

local function ApplyPosition(frame)
    if ns.Get("movableTaxiMap") ~= true then return end
    local position = SavedPosition()
    if not position or not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", position.x, position.y)
end

local function SavePosition(frame)
    local centerX, centerY = frame:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    if not IsSafeNumber(centerX) or not IsSafeNumber(centerY)
        or not IsSafeNumber(parentX) or not IsSafeNumber(parentY) then
        return
    end

    -- GetCenter is expressed in each frame's effective coordinate space.
    -- Convert the taxi frame's center into UIParent coordinates before saving.
    local frameScale = frame:GetEffectiveScale()
    local parentScale = UIParent:GetEffectiveScale()
    if IsSafeNumber(frameScale) and IsSafeNumber(parentScale) and parentScale > 0 then
        centerX = centerX * frameScale / parentScale
        centerY = centerY * frameScale / parentScale
    end

    ns.Set("taxiMapPosition", {
        x = centerX - parentX,
        y = centerY - parentY,
    })
end

local function ConfigureFrame(frame)
    if not frame or configured[frame]
        or (frame.IsForbidden and frame:IsForbidden()) then
        return
    end

    configured[frame] = true
    knownFrames[frame] = true
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -2)
    handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -42, -2)
    handle:SetHeight(30)
    local chrome = frame.BorderFrame
    handle:SetFrameStrata(chrome and chrome:GetFrameStrata() or frame:GetFrameStrata())
    handle:SetFrameLevel(math.max(frame:GetFrameLevel(),
        chrome and chrome:GetFrameLevel() or 0) + 10)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if ns.Get("movableTaxiMap") ~= true then return end
        frame:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition(frame)
    end)

    configured[frame] = handle
    frame:HookScript("OnShow", function()
        C_Timer.After(0, function()
            if frame:IsShown() then ApplyPosition(frame) end
        end)
    end)
    handle:EnableMouse(ns.Get("movableTaxiMap") == true)
    ApplyPosition(frame)
end

function ns.ApplyTaxiMapMover()
    local enabled = ns.Get("movableTaxiMap") == true
    if enabled then
        ConfigureFrame(_G.FlightMapFrame)
        ConfigureFrame(_G.TaxiFrame)
    end
    for frame, handle in pairs(configured) do
        if handle ~= true and handle.EnableMouse then
            handle:EnableMouse(enabled)
        end
        if enabled then ApplyPosition(frame) end
    end
end

function ns.ResetTaxiMapPosition()
    ns.Set("taxiMapPosition", false)
    for frame in pairs(knownFrames) do
        if not (frame.IsForbidden and frame:IsForbidden()) then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, addonName)
    if event == "PLAYER_LOGIN"
        or addonName == "Blizzard_FlightMap"
        or addonName == "Blizzard_TaxiUI" then
        C_Timer.After(0, ns.ApplyTaxiMapMover)
    end
end)

C_Timer.After(0, ns.ApplyTaxiMapMover)
