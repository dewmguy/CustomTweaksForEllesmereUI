-- Working Overtime in the WoW Forever Blizzard Skins+ profession window.
local _, ns = ...
local EUI = _G.EllesmereUI
local skin = EUI and EUI._ModuleNS and EUI._ModuleNS.EllesmereUIBlizzardSkin
if not (EUI and EUI.IS_FOREVER and skin and skin.WSkin and EUI.ProfessionTabs) then return end

local function ActiveRank()
    if not (C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetNodeInfo) then return 0 end
    local ids = Constants and Constants.LegacyConsts
    local ok, config = pcall(C_Traits.GetConfigIDByTreeID, ids and ids.LEGACY_TREE_PROFESSIONS_ID or 1187)
    if not ok or EUI.IsSecret(config) or type(config) ~= "number" or config <= 0 then return 0 end
    -- Node 110290, spell 1225451. A pending edit can change currentRank.
    local found, node = pcall(C_Traits.GetNodeInfo, config, 110290)
    if not found or EUI.IsSecret(node) or type(node) ~= "table" then return 0 end
    local rank = node.activeRank
    if EUI.IsSecret(rank) or type(rank) ~= "number" then return 0 end
    return math.max(0, math.min(5, math.floor(rank)))
end

-- Keep a reference before the skin releases its compressed breakpoint data.
-- Rows show rounded percentages. Multiply the exact chance first, so e.g.
-- 17.5% at full rank becomes 21%, even though the row originally reads 18%.
local encoded = skin.ProfessionSkillUpData
local ranges = {}
local function Range(id)
    if not id then return end
    if type(encoded) == "string" then
        local key = 0
        for step, start, length in encoded:gmatch("(%w+) (%w+) (%w+)") do
            key = key + tonumber(step, 36)
            local yellow, span = tonumber(start, 36), tonumber(length, 36)
            if span > 0 then ranges[key] = { yellow, yellow + span } end
        end
        encoded = nil
    end
    local limits = ranges[id]
    if limits then return limits[1], limits[2] end
end

local function BaseFraction(pct, yellow, grey, skill, unmodified)
    if not (yellow and grey and grey > yellow and skill) then return pct, 100 end
    local span = grey - yellow
    -- Match Ellesmere's choice of effective or unmodified profession skill.
    local function At(level)
        if level and level >= yellow and level < grey then
            -- Match the skin's rounded label, but keep the original fraction.
            local remaining = grey - level
            if math.floor(remaining / span * 100 + 0.5) == pct then return remaining end
        end
    end
    local remaining = At(skill) or At(unmodified)
    if remaining then return remaining, span end
    return pct, 100
end

local page, form, list, recipe, panel, strip
local active, queued, writing, meter
local labels = setmetatable({}, { __mode = "k" })
local Paint
local function Queue()
    if queued or not active or not page or not page:IsVisible() then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        if active and page:IsVisible() then Paint() end
    end)
end

-- Observe only the skin's own percentage labels. Its layout copies the
-- detail text into the narrow strip and reuses list buttons while scrolling.
-- Save every native write, even when it equals our last adjusted value.
local function Original(fs)
    if not labels[fs] then
        labels[fs] = { text = fs:GetText() }
        hooksecurefunc(fs, "SetText", function(self)
            if writing == self then return end
            labels[self].text = self:GetText()
            Queue()
        end)
    end
    return labels[fs].text
end

local function Write(fs, text)
    if EUI.IsSecret(text) or fs:GetText() == text then return end
    writing = fs
    fs:SetText(text or "")
    writing = nil
end

local function Restore()
    if meter then meter:Hide() end
    for fs, saved in pairs(labels) do Write(fs, saved.text) end
end

local function Adjust(fs, rank, yellow, grey, skill, unmodified)
    local text = Original(fs)
    if EUI.IsSecret(text) or type(text) ~= "string" then return end
    local pct = tonumber(text:match("(%d+)%%"))
    if not pct or pct <= 0 or pct >= 100 then return end
    local remaining, span = BaseFraction(pct, yellow, grey, skill, unmodified)
    -- Divide last so an exact whole percent survives flooring. Keep meter widths precise.
    local adjusted = math.min(100, remaining * (100 + 4 * rank) / span)
    Write(fs, (text:gsub("%d+%%", math.floor(adjusted) .. "%%", 1)))
    return remaining * 100 / span, adjusted
end

-- A separate probability track fits in the gap above the difficulty scale.
-- The recipe's color transitions and the white skill marker stay accurate.
local function ShowMeter(s, rank, base, adjusted)
    if not meter then
        meter = CreateFrame("Frame", nil, s)
        meter:SetPoint("BOTTOMLEFT", s.bar, "TOPLEFT", 0, 3)
        meter:SetPoint("BOTTOMRIGHT", s.bar, "TOPRIGHT", 0, 3)
        meter:SetHeight(3)
        local bg = meter:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.12)
        meter.base = meter:CreateTexture(nil, "ARTWORK")
        meter.base:SetPoint("LEFT")
        meter.bonus = meter:CreateTexture(nil, "ARTWORK")
        meter.bonus:SetPoint("LEFT", meter.base, "RIGHT")
        meter.bonus:SetColorTexture(0.35, 0.83, 1, 1)
        meter.label = meter:CreateFontString(nil, "OVERLAY")
        skin.WSkin.Font(meter.label, 0.35, 0.83, 1, 10)
        meter.label:SetPoint("TOPRIGHT", s, "TOPRIGHT")
    end
    local width = s.bar:GetWidth()
    local r, g, b = s.chance:GetTextColor()
    meter.base:SetColorTexture(r, g, b, 0.9)
    meter.base:SetSize(width * base / 100, 3)
    meter.bonus:SetSize(width * (adjusted - base) / 100, 3)
    meter.label:SetText("Working Overtime " .. rank .. "/5")
    meter.label:SetShown(meter.label:GetStringWidth() + s.head:GetStringWidth() + 8 <= width)
    meter:Show()
end

local function FindPanel()
    for _, child in ipairs({ form:GetChildren() }) do
        if not child:IsForbidden() then
            local s = child.skill
            if type(s) == "table" and s.chance and s.you and s.marks and s.marks[2] and s.marks[4]
                and s.bar and s.head then
                panel = child
            elseif type(s) == "table" and s.GetText and child.head and child.head.GetText
                and child.head:GetText() == EUI.L("SKILL UP") then
                strip = child
            end
        end
    end
    if panel and strip then
        panel:HookScript("OnShow", Queue)
        strip:HookScript("OnShow", Queue)
    end
end

local rowLabels = setmetatable({}, { __mode = "k" })
local function RowLabel(btn)
    if rowLabels[btn] then return rowLabels[btn] end
    if not (btn.Label and btn.SkillUps) or btn:IsForbidden() then return end
    for _, fs in ipairs({ btn:GetRegions() }) do
        if fs.GetText and fs ~= btn.Label and not fs:IsForbidden() then
            local point, rel, side, x = fs:GetPoint(1)
            local text = fs:GetText()
            if point == "RIGHT" and rel == btn and side == "RIGHT" and x and math.abs(x + 4) < 0.1
                and not EUI.IsSecret(text) and type(text) == "string" and text:match("^%d+%%$") then
                rowLabels[btn] = fs
                return fs
            end
        end
    end
end

Paint = function()
    local rank = ActiveRank()
    if rank == 0 then Restore() return end
    if meter then meter:Hide() end
    if not panel or not strip then FindPanel() end
    if panel and strip and (panel:IsVisible() or strip:IsVisible()) then
        local s = panel.skill
        local skill = tonumber((s.you:GetText() or ""):match("%d+"))
        local yellow, grey = Range(recipe and recipe.skillLineAbilityID)
        if panel:IsVisible() then
            yellow, grey = tonumber(s.marks[2]:GetText()), tonumber(s.marks[4]:GetText())
        end
        local base, adjusted = Adjust(s.chance, rank, yellow, grey, skill)
        Adjust(strip.skill, rank, yellow, grey, skill)
        if base and panel:IsVisible() and s.head:IsShown() and s.bar:GetWidth() > 0 then
            ShowMeter(s, rank, base, adjusted)
        end
    end
    if not (EUI._refreshProfessionRows and list and list:IsVisible() and list.ForEachFrame) then return end
    local info = Professions.GetProfessionInfo()
    local unmodified = info and info.skillLevel
    local skill = unmodified and (unmodified + (info.skillModifier or 0))
    list:ForEachFrame(function(btn, node)
        local data = node and node.GetData and node:GetData()
        local row = data and data.recipeInfo
        local fs = row and RowLabel(btn)
        if not fs or not fs:IsShown() then return end
        local shown = Professions.GetHighestLearnedRecipe(row) or row
        local yellow, grey = Range(shown.skillLineAbilityID)
        Adjust(fs, rank, yellow, grey, skill, unmodified)
    end)
end

local function Install()
    if page then return end
    local cp = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if not (cp and cp.SchematicForm and cp.SchematicForm.Init) then return end
    page, form = cp, cp.SchematicForm
    list = cp.RecipeList and cp.RecipeList.ScrollBox
    page:HookScript("OnShow", Queue)
    hooksecurefunc(form, "Init", function(_, info)
        recipe = info
        Queue()
    end)
    if list and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        ScrollUtil.AddInitializedFrameCallback(list, Queue, nil, false)
    end
    Queue()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon == "Blizzard_Professions" then Install() end
    else
        Queue()
    end
end)

function ns.ApplyWorkingOvertime()
    local enabled = ns.Get("showWorkingOvertime") == true
    if enabled == active then return end
    active = enabled
    events:UnregisterAllEvents()
    if not enabled then Restore() return end
    for _, event in ipairs({ "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "TRAIT_NODE_CHANGED",
        "TRAIT_TREE_CHANGED", "SKILL_LINES_CHANGED", "TRADE_SKILL_LIST_UPDATE" }) do
        pcall(events.RegisterEvent, events, event)
    end
    Install()
    if not page then events:RegisterEvent("ADDON_LOADED") end
    Queue()
end
