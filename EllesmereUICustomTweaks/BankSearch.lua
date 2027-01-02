-------------------------------------------------------------------------------
-- Search the open EllesmereUI bank using the same results as the bags.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local bags, bank = _G.EUI_Bags, _G.EUI_BankFrame
if not (bank and bank._searchBox and type(bank.RefreshBank) == "function"
    and bags and type(bags.RegisterItemOverlayIcon) == "function"
    and type(bags.UnregisterItemOverlayIcon) == "function") then return end

local painterName = ADDON_NAME .. ".BankSearch"
local dimmed = {}
local installed, painting = false, false
local dim, shared

-- 10.2.9 builds _scrollChild on the first bank visit. RefreshBank is now
-- only a forwarding method. Tab changes and button pool rebuilds skip it.
local eui = _G.EllesmereUI
local layout = eui and eui._ModuleNS and eui._ModuleNS.EllesmereUIBags
local internals = layout and layout._bagsInternals
local refreshWindow = internals and rawget(internals, "RefreshWindow")
local sharedLayout = type(refreshWindow) == "function" and type(bank.Containers) == "function"
    and type(layout.RenderGridView) == "function" and type(bags.ApplyBindKeyword) == "function"
if not sharedLayout and (bank.RefreshInventory or not bank._scrollChild) then return end

local function Restore(slot)
    if dimmed[slot] then
        slot:SetAlpha(dimmed[slot])
        dimmed[slot] = nil
    end
end

-- The shared grid dims its own buttons. List rows and older bank versions
-- need a separate fade on the slot frame, leaving secure buttons alone.
local pass
local function PaintSlot(button, data)
    local slot = button:GetParent()
    if not slot or slot:GetParent() ~= bank._scrollChild then return end

    local info = data.info
    local filtered
    if sharedLayout then
        filtered = pass and pass.fade and pass.misses[info]
    elseif info and bags._bindKeyword and bags.ApplyBindKeyword then
        -- OneBank can skip keyword evaluation when laying out all slots.
        -- Evaluate on a copy so other overlay painters see the original data.
        local item = { hyperlink = info.hyperlink, isBound = info.isBound }
        bags.ApplyBindKeyword(item, data.bag, data.slot)
        filtered = item.isFiltered
    else
        filtered = info and info.isFiltered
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

local function RestoreFilters(current)
    for info in pairs(current.misses) do info.isFiltered = true end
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

-- The shared renderer filters twice. Its scan removes nonmatches from
-- category/list views, then the grid drops whole slots in One/All Tabs.
-- Keep the native query, debounce, keyword matching and search events.
local function InstallShared()
    hooksecurefunc(bags, "ApplyBindKeyword", function(info, bag)
        if not (pass and pass.containers[bag] and info) then return end
        local filtered = info.isFiltered
        if not (_G.issecretvalue and issecretvalue(filtered)) and filtered then
            pass.misses[info] = true
            info.isFiltered = false
        end
    end)

    local render = layout.RenderGridView
    layout.RenderGridView = function(win, ...)
        if win ~= bank or not pass then return render(win, ...) end
        -- Reuse the bags' native 20% fade, including counts and overlays.
        -- Only the slot layout needs to see an empty query to retain holes.
        if pass.fade then RestoreFilters(pass) end
        local query = bags._appliedSearch
        bags._appliedSearch = ""
        local ok, height = pcall(render, win, ...)
        bags._appliedSearch = query
        if not ok then error(height, 0) end
        return height
    end

    internals.RefreshWindow = function(win, ...)
        if win ~= bank then return refreshWindow(win, ...) end
        local query = bags._appliedSearch or ""
        local apply = shared or query == bank._searchBox:GetText()
        local fade = dim and apply and query ~= ""
        SetPainting(fade and bank.IsListMode and bank.IsListMode() or false)
        if query == "" or (apply and not fade) then return refreshWindow(win, ...) end

        -- With sharing off, ignore a bags-only query in this bank pass.
        -- Limit changes to the displayed bank containers and put all item
        -- data back even if another renderer fails or requests a new pass.
        local current = { containers = {}, misses = {}, fade = fade }
        for _, c in ipairs(win.Containers()) do current.containers[c.bag] = true end
        local previous = pass
        pass = current
        local ok, result = pcall(refreshWindow, win, ...)
        pass = previous
        RestoreFilters(current)
        if not ok then error(result, 0) end
        return result
    end
end

-- Older releases: both edit boxes write to one game search. The bank decides whether to
-- remove slots based solely on its own box. Give only its layout pass the
-- desired query, without editing either box or submitting a second search.
local layoutSearch = {}
function layoutSearch:GetText()
    return dim and "" or bags._appliedSearch or ""
end

local function InstallLegacy()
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
end

function ns.ApplyBankSearch()
    local fade = ns.Get("dimBankSearch") == true
    local link = ns.Get("searchBankFromBags") == true
    if fade == dim and link == shared then return end
    dim, shared = fade, link
    if not installed then
        if sharedLayout then InstallShared() else InstallLegacy() end
        bank:HookScript("OnHide", function(self)
            if not self:IsShown() then SetPainting(false) end
        end)
        installed = true
    end
    if not dim then SetPainting(false) end
    if bank:IsVisible() then bank:RefreshBank() end
end
