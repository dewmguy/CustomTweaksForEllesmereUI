-------------------------------------------------------------------------------
-- Always-on low-level quest minimap tracking.
--
-- This is Blizzard's TrivialQuests minimap filter, independent of Ellesmere's
-- quest-tracker filters and the spell-backed gathering tracker in Core.lua.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local events
local timer
local lastAttempt = 0

local function IsSecret(value)
    return _G.issecretvalue and _G.issecretvalue(value)
end

-- Identify the entry by its stable filter ID so localization and menu ordering
-- cannot matter. The localized name is a compatibility fallback for clients
-- that expose tracking info but not GetTrackingFilter.
local function TrackingEntry()
    if not (C_Minimap and C_Minimap.GetNumTrackingTypes
        and C_Minimap.GetTrackingInfo) then
        return
    end

    local trivialFilter = Enum and Enum.MinimapTrackingFilter
        and Enum.MinimapTrackingFilter.TrivialQuests
    local trivialName = _G.MINIMAP_TRACKING_TRIVIAL_QUESTS
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local matches = false
        if trivialFilter ~= nil and C_Minimap.GetTrackingFilter then
            local ok, filter = pcall(C_Minimap.GetTrackingFilter, index)
            if ok and type(filter) == "table"
                and not IsSecret(filter.filterID)
                and filter.filterID == trivialFilter then
                matches = true
            end
        end

        local ok, info = pcall(C_Minimap.GetTrackingInfo, index)
        if ok and type(info) == "table" then
            if not matches and type(trivialName) == "string"
                and not IsSecret(info.name) and info.name == trivialName then
                matches = true
            end
            if matches then return index, info.active end
        end
    end
end

local function Restore()
    timer = nil
    if not ns.Get("alwaysLowLevelQuestTracking") or not EUI.IS_FOREVER then return end
    if InCombatLockdown and InCombatLockdown() then return end

    local index, active = TrackingEntry()
    if not index or IsSecret(active) or active == true then return end
    if not (C_Minimap and C_Minimap.SetTracking) then return end

    local now = GetTime()
    if now - lastAttempt < 0.75 then return end
    lastAttempt = now
    pcall(C_Minimap.SetTracking, index, true)
end

local function QueueRestore(delay)
    if timer then timer:Cancel() end
    timer = C_Timer.NewTimer(delay or 0.20, Restore)
end

function ns.ApplyLowLevelQuestTracking()
    if not events then
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", function(_, event)
            QueueRestore(event == "PLAYER_ENTERING_WORLD" and 1 or 0.20)
        end)
    end

    events:UnregisterAllEvents()
    if timer then timer:Cancel(); timer = nil end
    if not ns.Get("alwaysLowLevelQuestTracking") or not EUI.IS_FOREVER then return end

    for _, event in ipairs({
        "PLAYER_ENTERING_WORLD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
        "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "MINIMAP_UPDATE_TRACKING",
    }) do
        events:RegisterEvent(event)
    end
    QueueRestore(0)
end

C_Timer.After(0, ns.ApplyLowLevelQuestTracking)
