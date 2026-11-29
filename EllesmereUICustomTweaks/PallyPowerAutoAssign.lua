-------------------------------------------------------------------------------
-- Recover an unassigned PallyPower setup without changing PallyPower itself.
--
-- AutoAssign clears and republishes assignments before rebuilding them, so it
-- is deliberately invoked only when this character has no class blessing and
-- no individual blessing assignment at all. Any real assignment, including a
-- partial/manual setup, is left alone.
-------------------------------------------------------------------------------
local _, ns = ...

local driver = CreateFrame("Frame")
local queueGeneration = 0
local lastAttempt = -100
local deferredForCombat = false

local function Positive(value)
    value = tonumber(value)
    return value and value > 0
end

local function HasClassAssignment(assignments)
    if type(assignments) ~= "table" then return false end
    for _, blessing in pairs(assignments) do
        if Positive(blessing) then return true end
    end
    return false
end

local function HasIndividualAssignment(assignments)
    if type(assignments) ~= "table" then return false end
    for _, targets in pairs(assignments) do
        if type(targets) == "table" then
            for _, blessing in pairs(targets) do
                if Positive(blessing) then return true end
            end
        end
    end
    return false
end

local function AssignmentsAreEmpty(pp)
    local player = pp.player
    if type(player) ~= "string" or player == "" then return false end
    local classAssignments = _G.PallyPower_Assignments
    local individualAssignments = _G.PallyPower_NormalAssignments
    return not HasClassAssignment(type(classAssignments) == "table" and classAssignments[player])
        and not HasIndividualAssignment(type(individualAssignments) == "table"
            and individualAssignments[player])
end

local function TryAutoAssign()
    if ns.Get("pallyPowerAutoAssignWhenEmpty") ~= true then return end
    if UnitClassBase("player") ~= "PALADIN" then return end

    local pp = _G.PallyPower
    if type(pp) ~= "table" or type(pp.AutoAssign) ~= "function" then return end
    if type(pp.opt) ~= "table" or type(_G.PallyPower_Assignments) ~= "table" then return end
    if not AssignmentsAreEmpty(pp) then return end
    if InCombatLockdown() then
        deferredForCombat = true
        return
    end
    -- PallyPower interprets Shift as a request for its alternate assignment
    -- template. Wait until the modifier is released so automation is stable.
    if IsShiftKeyDown and IsShiftKeyDown() then
        ns.ApplyPallyPowerAutoAssign(0.5)
        return
    end
    local now = GetTime()
    if now - lastAttempt < 5 then return end
    lastAttempt = now
    deferredForCombat = false

    local ok, err = pcall(pp.AutoAssign, pp)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

function ns.ApplyPallyPowerAutoAssign(delay)
    queueGeneration = queueGeneration + 1
    local generation = queueGeneration
    C_Timer.After(tonumber(delay) or 3, function()
        if generation == queueGeneration then TryAutoAssign() end
    end)
end

driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
driver:RegisterEvent("GROUP_ROSTER_UPDATE")
driver:RegisterEvent("SPELLS_CHANGED")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
driver:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        ns.ApplyPallyPowerAutoAssign(4)
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.ApplyPallyPowerAutoAssign(3)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if deferredForCombat then ns.ApplyPallyPowerAutoAssign(0.5) end
    else
        -- PallyPower buckets the same roster/spell events for one second. Run
        -- after its scan has populated the paladin and spell data AutoAssign uses.
        ns.ApplyPallyPowerAutoAssign(2)
    end
end)
