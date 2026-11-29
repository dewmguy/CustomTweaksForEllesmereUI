-------------------------------------------------------------------------------
-- Item tooltip item-level line.
--
-- Uses Blizzard's supported tooltip data processor. EllesmereUI 9.9.6 added
-- its own optional item-level row; while this Custom Tweaks option is enabled,
-- that overlapping native row is disabled and this simple white label/value
-- pair is appended after Ellesmere's ItemID/IconID callbacks.
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = _G.EllesmereUI

local registered = false

local function IsSecret(value)
    return _G.issecretvalue and _G.issecretvalue(value)
end

local function TooltipHasItemLevel(tooltip)
    if not (tooltip and tooltip.GetName and tooltip.NumLines) then return false end
    local ok, name = pcall(tooltip.GetName, tooltip)
    if not ok or not name then return false end

    local count = tooltip:NumLines()
    local first = math.max(1, count - 7)
    for index = count, first, -1 do
        local left = _G[name .. "TextLeft" .. index]
        local text = left and left:GetText()
        if text and not IsSecret(text) and text:find("Item Level", 1, true) then
            return true
        end
    end
    return false
end

local function GetItemLevel(data)
    if not (data and data.id) or IsSecret(data.id) then return nil end

    local item = data.hyperlink or data.id
    local level
    if _G.C_Item and type(_G.C_Item.GetDetailedItemLevelInfo) == "function" then
        level = _G.C_Item.GetDetailedItemLevelInfo(item)
    elseif type(_G.GetDetailedItemLevelInfo) == "function" then
        level = _G.GetDetailedItemLevelInfo(item)
    end
    if (type(level) ~= "number" or level <= 0) and type(_G.GetItemInfo) == "function" then
        level = select(4, _G.GetItemInfo(item))
    end
    if type(level) ~= "number" or level <= 0 then return nil end
    return math.floor(level + 0.5)
end

local function IsEquipment(data)
    if not (data and data.id and _G.C_Item and _G.C_Item.GetItemInfoInstant) then return true end
    local _, _, _, _, _, classID = _G.C_Item.GetItemInfoInstant(data.id)
    local itemClass = _G.Enum and _G.Enum.ItemClass
    if not (classID and itemClass) then return true end
    return classID == itemClass.Weapon or classID == itemClass.Armor
end

local function AddItemLevel(tooltip, data)
    if ns.Get("showTooltipItemLevel") ~= true then return end
    if not tooltip or TooltipHasItemLevel(tooltip) then return end
    if not IsEquipment(data) then return end

    local level = GetItemLevel(data)
    if not level then return end
    tooltip:AddDoubleLine("Item Level", tostring(level), 1, 1, 1, 1, 1, 1)
end

local function Register()
    if registered then return end
    local processor = _G.TooltipDataProcessor
    local itemType = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Item
    if not (processor and type(processor.AddTooltipPostCall) == "function" and itemType) then return end
    registered = true
    processor.AddTooltipPostCall(itemType, AddItemLevel)
end

function ns.ApplyTooltipItemLevel()
    Register()

    -- Prevent EllesmereUI's new optional item-level callback from producing a
    -- second row. Its ItemID and IconID callbacks remain enabled.
    if ns.Get("showTooltipItemLevel") == true and type(_G.EllesmereUIDB) == "table" then
        _G.EllesmereUIDB.tooltipItemLevelItems = false
    end
end

ns.ApplyTooltipItemLevel()
