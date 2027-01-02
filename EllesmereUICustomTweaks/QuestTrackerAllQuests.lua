-------------------------------------------------------------------------------
-- Full quest-log presentation for EllesmereUI's custom quest tracker.
--
-- The client permits 40 accepted quests but only 25 quest watches. Ellesmere's
-- custom tracker already reads the whole quest log for pinned and current-zone
-- quests through two public predicates. Wrap only those read-only predicates so
-- every ordinary accepted quest can be presented without adding quest watches.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI
if not (EUI and EUI.IS_FOREVER) then return end

local wrapped
local originalAutoTrackOn
local originalQuestInArea

local function QuestTracker()
    local module = EUI._ModuleNS and EUI._ModuleNS["EllesmereUIQuestTracker"]
    return module and module.EQT
end

local function Install(qt)
    if not qt then return false end
    if wrapped == qt then return true end
    if type(qt.AutoTrackOn) ~= "function"
        or type(qt.QuestInArea) ~= "function" then
        return false
    end

    originalAutoTrackOn = qt.AutoTrackOn
    originalQuestInArea = qt.QuestInArea
    qt.AutoTrackOn = function(...)
        if ns.Get("questTrackerShowAllAccepted") == true then return true end
        return originalAutoTrackOn(...)
    end
    qt.QuestInArea = function(...)
        if ns.Get("questTrackerShowAllAccepted") == true then return true end
        return originalQuestInArea(...)
    end
    wrapped = qt
    return true
end

function ns.ApplyQuestTrackerAllQuests()
    local qt = QuestTracker()
    if not Install(qt) then return end
    if type(qt.RefreshCustom) == "function" then qt.RefreshCustom() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, addonName)
    if event == "ADDON_LOADED" and addonName ~= "EllesmereUIQuestTracker" then return end
    C_Timer.After(0, ns.ApplyQuestTrackerAllQuests)
end)
