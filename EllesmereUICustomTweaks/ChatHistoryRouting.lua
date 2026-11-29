-------------------------------------------------------------------------------
-- Prevent ambiguous numbered-channel history from replaying into every chat
-- window. EllesmereUIChat's session store records CHAT_MSG_CHANNEL but not the
-- original channel number or frame, so that subset cannot be routed safely.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local function PruneAmbiguousChannelHistory()
    if ns.Get("preventCrossWindowChannelReplay") ~= true then return 0 end

    local saved = _G.EllesmereUIChatScrollDB
    local log = type(saved) == "table" and saved.sessionLog
    if type(log) ~= "table" then return 0 end

    local writeIndex, removed = 1, 0
    for readIndex = 1, #log do
        local entry = log[readIndex]
        if type(entry) == "table" and entry.event == "CHAT_MSG_CHANNEL" then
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

-- SavedVariables are available before this dependency-loaded addon executes,
-- while EllesmereUIChat delays its replay for two seconds. Prune immediately
-- so even the first restore after installing this fix is clean.
PruneAmbiguousChannelHistory()

-- EllesmereUIChat snapshots at world-leave/logout. This frame is registered
-- later, so it normally runs after that snapshot; the immediate load-time pass
-- remains the fallback if event dispatch order ever differs.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", PruneAmbiguousChannelHistory)
