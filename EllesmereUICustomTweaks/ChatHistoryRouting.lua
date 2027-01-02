-------------------------------------------------------------------------------
-- Legacy numbered-channel lines lack a destination. Newer EllesmereUIChat
-- records a bit for each original chat window and can replay those lines itself.
-------------------------------------------------------------------------------
local _, ns = ...

local function HasDestination(entry)
    local windows = entry.windows
    -- Ellesmere persists permanent windows 1 through 10. A reset window
    -- loses its bit, and a mask of zero would send the line to General.
    return type(windows) == "number" and windows >= 1 and windows < 1024
        and windows == math.floor(windows)
end

local function PruneAmbiguousChannelHistory()
    if ns.Get("preventCrossWindowChannelReplay") ~= true then return 0 end

    local saved = _G.EllesmereUIChatScrollDB
    local log = type(saved) == "table" and saved.sessionLog
    if type(log) ~= "table" then return 0 end

    local writeIndex, removed = 1, 0
    for readIndex = 1, #log do
        local entry = log[readIndex]
        if type(entry) == "table" and entry.event == "CHAT_MSG_CHANNEL" and not HasDestination(entry) then
            removed = removed + 1
        else
            log[writeIndex] = entry
            writeIndex = writeIndex + 1
        end
    end
    for index = #log, writeIndex, -1 do
        log[index] = nil
    end
    return removed
end

ns.PruneAmbiguousChannelHistory = PruneAmbiguousChannelHistory

function ns.ApplyChatHistoryRoutingFix()
    PruneAmbiguousChannelHistory()
end

-- Wait for Custom Tweaks' own SavedVariables before consulting the toggle.
-- EllesmereUIChat defers replay for two seconds after entering the world.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", PruneAmbiguousChannelHistory)
