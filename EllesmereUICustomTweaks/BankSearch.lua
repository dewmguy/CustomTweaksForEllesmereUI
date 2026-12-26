-------------------------------------------------------------------------------
-- Search the open EllesmereUI bank using the same results as the bags.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local bags, bank = _G.EUI_Bags, _G.EUI_BankFrame
if not (bank and bank._searchBox and bank._scrollChild and type(bank.RefreshBank) == "function"
    and bags and type(bags.RegisterItemOverlayIcon) == "function"
    and type(bags.UnregisterItemOverlayIcon) == "function") then return end

local painterName = ADDON_NAME .. ".BankSearch"
local dimmed = {}
local installed, painting = false, false
local dim, shared

local function Restore(slot)
    if dimmed[slot] then
        slot:SetAlpha(dimmed[slot])
        dimmed[slot] = nil
    end
end

-- Ellesmere calls this for every painted item, including later batches and
-- recycled slots. Fade the bank's slot frame, leaving secure buttons alone.
local function PaintSlot(button, data)
    local slot = button:GetParent()
    if not slot or slot:GetParent() ~= bank._scrollChild then return end

    local info = data.info
    local filtered = info and info.isFiltered
    if info and bags._bindKeyword and bags.ApplyBindKeyword then
        -- OneBank can skip keyword evaluation when laying out all slots.
        -- Evaluate on a copy so other overlay painters see the original data.
        local item = { hyperlink = info.hyperlink, isBound = info.isBound }
        bags.ApplyBindKeyword(item, data.bag, data.slot)
        filtered = item.isFiltered
    end
    if not (_G.issecretvalue and issecretvalue(filtered)) and filtered then
        if not dimmed[slot] then
            dimmed[slot] = slot:GetAlpha()
            slot:SetAlpha(dimmed[slot] * 0.2)
        end
    else
        Restore(slot)
    end
end

local function SetPainting(active)
    if painting == active then return end
    painting = active
    if active then
        bags.RegisterItemOverlayIcon(painterName, PaintSlot)
    else
        bags.UnregisterItemOverlayIcon(painterName)
        for slot in pairs(dimmed) do Restore(slot) end
    end
end

-- Both edit boxes write to one game search. The bank decides whether to
-- remove slots based solely on its own box. Give only its layout pass the
-- desired query, without editing either box or submitting a second search.
local layoutSearch = {}
function layoutSearch:GetText()
    return dim and "" or bags._appliedSearch or ""
end

local function Install()
    local refresh = bank.RefreshBank
    bank.RefreshBank = function(self, ...)
        local box = bank._searchBox
        if not (dim or shared) or not bank:IsVisible() or not box or box == layoutSearch then
            return refresh(self, ...)
        end
        local text = box:GetText() or ""
        local applied = bags._appliedSearch or ""
        local active = applied ~= "" and (shared or applied == text)
        SetPainting(dim and active)

        -- RefreshBank builds the entire layout synchronously before painting
        -- it in batches. Restore the real reference even if a refresh fails.
        if (text ~= "") == (layoutSearch:GetText() ~= "") then
            return refresh(self, ...)
        end
        bank._searchBox = layoutSearch
        local ok, err = pcall(refresh, self, ...)
        bank._searchBox = box
        if not ok then error(err, 0) end
    end
    bank:HookScript("OnHide", function(self)
        if not self:IsShown() then SetPainting(false) end
    end)
    installed = true
end

function ns.ApplyBankSearch()
    local fade = ns.Get("dimBankSearch") == true
    local link = ns.Get("searchBankFromBags") == true
    if fade == dim and link == shared then return end
    dim, shared = fade, link
    if not installed then Install() end
    if not dim then SetPainting(false) end
    if bank:IsVisible() then bank:RefreshBank() end
end
