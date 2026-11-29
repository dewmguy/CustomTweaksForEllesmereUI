-------------------------------------------------------------------------------
-- Item tooltip item-level line.
--
-- Queue the line for the end of the current tooltip update so tooltip addons
-- such as TradeSkillMaster can finish adding their ItemID/IconID rows first.
-------------------------------------------------------------------------------
local _, ns = ...

local hooked = setmetatable({}, { __mode = "k" })
local generations = setmetatable({}, { __mode = "k" })
local tooltips = {}

local function GetItemLevel(itemLink)
    local level

    if _G.C_Item and type(_G.C_Item.GetDetailedItemLevelInfo) == "function" then
        level = _G.C_Item.GetDetailedItemLevelInfo(itemLink)
    elseif type(_G.GetDetailedItemLevelInfo) == "function" then
        level = _G.GetDetailedItemLevelInfo(itemLink)
    end

    if type(level) ~= "number" or level <= 0 then
        local getItemInfo = _G.GetItemInfo
        if type(getItemInfo) == "function" then
            level = select(4, getItemInfo(itemLink))
        end
    end

    if type(level) ~= "number" or level <= 0 then return nil end
    return math.floor(level + 0.5)
end

local function CurrentItemLink(tooltip)
    if not tooltip or type(tooltip.GetItem) ~= "function" then return nil end
    local _, itemLink = tooltip:GetItem()
    return itemLink
end

local function AddItemLevel(tooltip, itemLink, generation)
    if generations[tooltip] ~= generation then return end
    if ns.Get("showTooltipItemLevel") ~= true then return end
    if type(tooltip.IsShown) == "function" and not tooltip:IsShown() then return end
    if CurrentItemLink(tooltip) ~= itemLink then return end
    if tooltip.__EllesmereCustomItemLevelLink == itemLink then return end

    local level = GetItemLevel(itemLink)
    if not level then return end

    tooltip:AddDoubleLine("Item Level", tostring(level), 1, 1, 1, 1, 1, 1)
    tooltip.__EllesmereCustomItemLevelLink = itemLink
    tooltip:Show()
end

local function QueueItemLevel(tooltip)
    local itemLink = CurrentItemLink(tooltip)
    if not itemLink then return end

    local generation = (generations[tooltip] or 0) + 1
    generations[tooltip] = generation

    -- Two zero-delay passes place our line after synchronous additions and
    -- the common one-pass deferred additions used by tooltip addons.
    _G.C_Timer.After(0, function()
        _G.C_Timer.After(0, function()
            AddItemLevel(tooltip, itemLink, generation)
        end)
    end)
end

local function HookTooltip(tooltip)
    if not tooltip or hooked[tooltip] then return end
    if type(tooltip.HookScript) ~= "function" then return end

    hooked[tooltip] = true
    tooltips[#tooltips + 1] = tooltip
    tooltip:HookScript("OnTooltipSetItem", QueueItemLevel)
    tooltip:HookScript("OnTooltipCleared", function(self)
        generations[self] = (generations[self] or 0) + 1
        self.__EllesmereCustomItemLevelLink = nil
    end)
end

function ns.ApplyTooltipItemLevel()
    HookTooltip(_G.GameTooltip)
    HookTooltip(_G.ItemRefTooltip)

    if ns.Get("showTooltipItemLevel") == true then
        for i = 1, #tooltips do
            local tooltip = tooltips[i]
            if tooltip and tooltip:IsShown() then QueueItemLevel(tooltip) end
        end
    end
end

local itemInfoEvents = _G.CreateFrame("Frame")
itemInfoEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
itemInfoEvents:SetScript("OnEvent", function()
    if ns.Get("showTooltipItemLevel") ~= true then return end
    for i = 1, #tooltips do
        local tooltip = tooltips[i]
        if tooltip and tooltip:IsShown() then QueueItemLevel(tooltip) end
    end
end)

ns.ApplyTooltipItemLevel()
