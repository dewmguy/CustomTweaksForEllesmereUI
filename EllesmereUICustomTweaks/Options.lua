-------------------------------------------------------------------------------
-- EllesmereUI settings-panel integration for EllesmereUI Custom Tweaks.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI then return end

local registered = false

local function RegisterOptions()
    if registered then return true end
    -- Register as soon as the companion addon loads. Ellesmere's widget factory
    -- belongs to the LoadOnDemand options addon, so waiting for EUI.Widgets here
    -- can miss the registration window entirely. The builders are not invoked
    -- until the options surface (and its widgets) is ready.
    if type(EUI.RegisterPlugin) ~= "function"
        and type(EUI.RegisterModule) ~= "function" then
        return false
    end

    local function Toggle(key, text, tooltip)
        return {
            type = "toggle",
            text = text,
            tooltip = tooltip,
            getValue = function() return ns.Get(key) == true end,
            setValue = function(value) ns.Set(key, value) end,
        }
    end

    local function Slider(key, text, minimum, maximum, step, tooltip, disabled)
        return {
            type = "slider",
            text = text,
            tooltip = tooltip,
            min = minimum,
            max = maximum,
            step = step,
            disabled = disabled,
            getValue = function() return ns.Get(key) end,
            setValue = function(value) ns.Set(key, value) end,
        }
    end

    local PAGE_OPTIONS = "Options Window"
    local PAGE_WINDOWS = "Windows"
    local PAGE_MINIMAP = "Minimap"
    local PAGE_QUEST = "Quest Tracker"
    local PAGE_LOOT = "Loot Feed"
    local PAGE_FLIGHT = "Flight Timer"
    local PAGE_PLAYER = "Player Frame"
    local PAGE_TARGETTARGET = "Target of Target"
    local PAGE_DATABARS = "Data Bars"
    local PAGE_AURAS = "Aura Bars"
    local PAGE_NAMEPLATES = "Nameplates"
    local PAGE_DAMAGE = "Damage Meters"
    local PAGE_PALLYPOWER = "PallyPower"
    local PAGE_CHAT_HISTORY = "Chat History"
    local PAGE_CHAT_TABS = "Chat Tabs"
    local PAGE_CHAT_CONTROLS = "Chat Controls"

    local pages = { PAGE_OPTIONS, PAGE_WINDOWS }
    if EUI.IS_FOREVER then
        pages[#pages + 1] = PAGE_MINIMAP
        pages[#pages + 1] = PAGE_QUEST
        pages[#pages + 1] = PAGE_LOOT
    end
    pages[#pages + 1] = PAGE_FLIGHT
    pages[#pages + 1] = PAGE_PLAYER
    pages[#pages + 1] = PAGE_TARGETTARGET
    pages[#pages + 1] = PAGE_DATABARS
    pages[#pages + 1] = PAGE_AURAS
    pages[#pages + 1] = PAGE_NAMEPLATES
    pages[#pages + 1] = PAGE_DAMAGE
    if type(_G.PallyPower) == "table" then pages[#pages + 1] = PAGE_PALLYPOWER end
    pages[#pages + 1] = PAGE_CHAT_HISTORY
    pages[#pages + 1] = PAGE_CHAT_TABS
    pages[#pages + 1] = PAGE_CHAT_CONTROLS

    local function BuildPage(pageName, parent, yOffset)
        local W = EUI.Widgets
        local y = yOffset
        local _, h
        local auraTexturePaths, auraTextureValues, auraTextureOrder = EUI.BuildBarTextureTables()
        if EUI.AppendSharedMediaTextures then
            EUI.AppendSharedMediaTextures(auraTextureValues, auraTextureOrder, nil, auraTexturePaths)
        end
        if EUI.ClearContentHeader then EUI:ClearContentHeader() end
        parent._showRowDivider = true

        if pageName == PAGE_OPTIONS then
        _, h = W:SectionHeader(parent, "OPTIONS WINDOW", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("keepOptionsOpenInCombat", "Keep Open in Combat",
                "Prevents EllesmereUI's options window from automatically closing when combat begins. You can still close it manually during combat."),
            Toggle("restoreOptionsAfterCombat", "Reopen After Combat",
                "Reopens the EllesmereUI options window after combat if entering combat automatically closed it. Manual closes are not reopened."))
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("showGameMenuButtonInCombat", "Show Escape-Menu Button in Combat",
                "Keeps the EllesmereUI button visible and usable in Blizzard's Escape menu during combat. A panel already opened since login reuses its cached page; otherwise its first open is queued until combat ends."),
            nil)
        y = y - h
        end

        if pageName == PAGE_WINDOWS then
        _, h = W:SectionHeader(parent, "BLIZZARD WINDOWS", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("movableTaxiMap", "Movable Taxi Map",
                "Lets you drag the taxi map by its title bar. Its position is retained across reloads and logins."),
            { type = "button", text = "Reset Taxi Map Position",
              tooltip = "Returns the taxi map to Blizzard's centered position.",
              onClick = function()
                  if ns.ResetTaxiMapPosition then ns.ResetTaxiMapPosition() end
              end })
        y = y - h
        if ns.ApplyWorkingOvertime then
            _, h = W:SectionHeader(parent, "PROFESSIONS", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("showWorkingOvertime", "Working Overtime",
                    "Include applied Legacy ranks in recipe and panel estimates. Each rank adds 4% of the base chance, capped at 100%. Percentages round down. The thin bar highlights the bonus in blue. Requires Blizzard Skins+ profession styling."),
                nil)
            y = y - h
        end
        if ns.ApplyBankSearch then
            _, h = W:SectionHeader(parent, "BANK SEARCH", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("dimBankSearch", "Dim Nonmatching Bank Items",
                    "Keep items in their usual slots and fade nonmatches to 20% opacity. Turn off to hide nonmatches."),
                Toggle("searchBankFromBags", "Search Bank from Bags",
                    "Apply inventory searches to the open bank. Searching the bank already searches your bags."))
            y = y - h
        end
        end

        if pageName == PAGE_MINIMAP and EUI.IS_FOREVER then
            _, h = W:SectionHeader(parent, "MINIMAP", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("alwaysGatheringTracking", "Always Enable Gathering Tracking",
                    "Keeps your last-used Find Herbs or Find Minerals minimap tracker enabled after login, zoning, death, or another tracker replacing it."),
                Toggle("alwaysLowLevelQuestTracking", "Always Track Low-Level Quests",
                    "Keeps Low-Level Quests selected in Blizzard's minimap tracking menu after login, zoning, death, leveling, or another tracking-list update."))
            y = y - h
        end

        if pageName == PAGE_QUEST and EUI.IS_FOREVER then
            _, h = W:SectionHeader(parent, "QUEST TRACKER", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("questTrackerShowAllAccepted", "Show All Accepted Quests",
                    "Lists every ordinary accepted quest in EllesmereUI's custom quest tracker without adding it to Blizzard's limited 25-quest watch list. Existing tracker filters, manual Untrack choices, sorting, grouping and super-tracking still apply."),
                nil)
            y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("questTimerFullWidth", "Full-Width Quest Timer Bar",
                    "Extends the timed-quest bar to the full available quest-tracker row instead of matching the Time Remaining text width."),
                { type = "multiSwatch", text = "Empty Timer Color",
                  swatches = {
                      { tooltip = "Empty Timer Color", hasAlpha = true,
                        getValue = function()
                            local c = ns.Get("questTimerEmptyColor") or ns.DEFAULTS.questTimerEmptyColor
                            return c.r or 0.15, c.g or 0.15, c.b or 0.15,
                                c.a == nil and 0.8 or c.a
                        end,
                        setValue = function(r, g, b, a)
                            ns.Set("questTimerEmptyColor", { r = r, g = g, b = b, a = a })
                        end },
                  } })
            y = y - h
        end

        if pageName == PAGE_LOOT and EUI.IS_FOREVER then
            _, h = W:SectionHeader(parent, "LOOT FEED DISPLAY", y); y = y - h
            _, h = W:DualRow(parent, y,
                Slider("lootFeedDisplaySeconds", "Entry Display Time", 1, 30, 1,
                    "Seconds each item, money, reputation, currency, or skill entry remains visible before EllesmereUI begins its normal fade-out animation."),
                Toggle("lootFeedAdaptiveHeight", "Fit Height to Visible Rows",
                    "Shrinks the live Loot Feed to its current number of visible entries, including zero entries. Max Rows remains the upper limit, and the Gold/XP summary remains visible."))
            y = y - h

            _, h = W:SectionHeader(parent, "LOOT FEED SESSION", y); y = y - h
            local durableLoot = Toggle("durableLootSession", "Persist Gold and XP Session",
                "Keeps this character's session across reloads and relogs. Gold earned is the change in your wallet since the session began. Vendor sales, mail and trades count when gold arrives. Spending can make the total negative. Offline time is excluded.")
            durableLoot.setValue = function(value)
                ns.Set("durableLootSession", value)
                EUI:RefreshPage()
            end
            _, h = W:DualRow(parent, y,
                durableLoot,
                { type = "button", text = "Reset Cached Session",
                  tooltip = "Clears the durable Loot Feed gold, spending, XP, elapsed-time counters, and 30-minute prediction history for this character. Character /played averages are lifetime values and are not reset.",
                  disabled = function() return not ns.Get("durableLootSession") end,
                  onClick = function()
                      if ns.ResetLootSession then ns.ResetLootSession() end
                  end })
            y = y - h

            local playedRates = Toggle("lootRatesUsePlayedTime", "Use /played for Hourly Averages",
                "Divide your current wallet and lifetime XP by total character /played time. With this off, hourly rates and goal predictions use a weighted average of gold received and XP earned over the last 30 minutes of play. Spending only reduces the session total in this mode.")
            playedRates.disabled = function() return not ns.Get("durableLootSession") end
            _, h = W:DualRow(parent, y, playedRates, nil)
            y = y - h

            local solidBackground = Toggle(
                "lootSummarySolidBackground", "Solid Widget Background",
                "Replaces the Loot Feed's horizontal background fade with one solid color across the combined Gold and XP widget.")
            _, h = W:DualRow(parent, y,
                solidBackground,
                { type = "multiSwatch", text = "Widget Background Color",
                  disabled = function()
                      return ns.Get("lootSummarySolidBackground") ~= true
                  end,
                  swatches = {
                      { tooltip = "Widget Background Color", hasAlpha = true,
                        getValue = function()
                            local c = ns.Get("lootSummaryBackgroundColor")
                                or ns.DEFAULTS.lootSummaryBackgroundColor
                            return c.r or 0, c.g or 0, c.b or 0,
                                c.a == nil and 1 or c.a
                        end,
                        setValue = function(r, g, b, a)
                            ns.Set("lootSummaryBackgroundColor",
                                { r = r, g = g, b = b, a = a })
                        end },
                  } })
            y = y - h

            local goalRow
            goalRow, h = W:DualRow(parent, y,
                { type = "dropdown", text = "Gold Goal(s)",
                  values = { __placeholder = "..." }, order = { "__placeholder" },
                  getValue = function() return "__placeholder" end,
                  setValue = function() end },
                { type = "dropdown", text = "XP Goal(s)",
                  values = { __placeholder = "..." }, order = { "__placeholder" },
                  getValue = function() return "__placeholder" end,
                  setValue = function() end })
            y = y - h

            local goldGoalItems = {
                { isHeader = true, label = "Recurring Wallet Goals" },
                { key = "next10", label = "Next 10g Multiple",
                  tooltip = "Targets the next multiple of 10 gold above your current wallet balance, then advances when reached." },
                { key = "next100", label = "Next 100g Multiple",
                  tooltip = "Targets the next multiple of 100 gold above your current wallet balance, then advances when reached." },
                { key = "next1000", label = "Next 1,000g Multiple",
                  tooltip = "Targets the next multiple of 1,000 gold above your current wallet balance, then advances when reached." },
                { isHeader = true, label = "Riding Goals" },
                { key = "normalMount", label = "Normal Mount + Training",
                  tooltip = "Paladins and Warlocks get a free mount and Apprentice Riding from their level 40 class quests. Other classes pay 120g before discounts, or 114g at Friendly, 108g at Honored, 102g at Revered, and 96g at Exalted with their racial capital." },
                { key = "epicMount", label = "Epic Mount + Training",
                  tooltip = "Targets Journeyman Riding plus an epic mount: 1,200g base; 1,140g Friendly, 1,080g Honored, 1,020g Revered, or 960g Exalted with your racial-capital faction." },
            }
            local xpGoalItems = {
                { isHeader = true, label = "Recurring Goal" },
                { key = "nextLevel", label = "Next Level",
                  tooltip = "Targets the end of your current level, then advances to the next level." },
                { isHeader = true, label = "Level Milestones" },
                { key = "level30", label = "Level 30" },
                { key = "level40", label = "Level 40" },
                { key = "level50", label = "Level 50" },
                { key = "level60", label = "Level 60" },
            }

            local function BuildGoalDropdown(region, setting, items)
                if region and region._control then region._control:Hide() end
                local function IsSelected(key)
                    local selected = ns.Get(setting)
                    return type(selected) == "table" and selected[key] == true
                end
                local function SetSelected(key, enabled)
                    local source = ns.Get(setting)
                    local selected = {}
                    if type(source) == "table" then
                        for id, on in pairs(source) do
                            if on then selected[id] = true end
                        end
                    end
                    selected[key] = enabled and true or nil
                    ns.Set(setting, selected)
                end
                local function Summary()
                    local count, only = 0, nil
                    for i = 1, #items do
                        local item = items[i]
                        if item.key and IsSelected(item.key) then
                            count, only = count + 1, item.label
                        end
                    end
                    if count == 0 then return EUI.L("None") end
                    if count == 1 then return EUI.L(only) end
                    return EUI.Lf("%d goals", count)
                end
                local dropdown, refresh = EUI.BuildVisOptsCBDropdown(
                    region, 190, region:GetFrameLevel() + 2,
                    items, IsSelected, SetSelected,
                    nil, nil, false, false, nil,
                    { noAllLabel = true, summaryFn = Summary })
                EUI.PanelPP.Point(dropdown, "RIGHT", region, "RIGHT", -20, 0)
                region._control = dropdown
                region._lastInline = nil
                EUI.RegisterWidgetRefresh(refresh)
            end

            BuildGoalDropdown(goalRow._leftRegion, "goldSessionGoals", goldGoalItems)
            BuildGoalDropdown(goalRow._rightRegion, "xpSessionGoals", xpGoalItems)
        end

        if pageName == PAGE_FLIGHT then
        _, h = W:SectionHeader(parent, "FLIGHT TIMER", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("hideFlightYou", "Hide Center 'You' Marker",
                "Removes the centre marker and its redundant You label."),
            Toggle("fixedFlightPoints", "Fixed Flight-Point Markers",
                "Places every point at its route position on the bar. Point names appear only while hovering their markers."))
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("smartFlightExit", "Smart Early Exit",
                "Shows Ellesmere's early-exit button only while the route still has an intermediate flight point ahead."),
            Toggle("hideBlizzardFlightExit", "Hide Blizzard Flight Exit",
                "Hides Blizzard's duplicate early-landing button during taxi flights without affecting vehicle exit buttons."))
        y = y - h
        end

        if pageName == PAGE_PLAYER then
        _, h = W:SectionHeader(parent, "PLAYER UNIT FRAME", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("showPlayerOnMissingHealth", "Show When Health Is Missing",
                "Reveals the Ellesmere player frame whenever your health is below maximum."),
            Toggle("showPlayerOnMissingMana", "Show When Mana Is Missing",
                "Reveals the Ellesmere player frame whenever your mana is below maximum."))
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("showPlayerWhileEating", "Show While Eating or Drinking",
                "Reveals the Ellesmere player frame while a food or drink regeneration aura is active."),
            Toggle("showPlayerWhileChanneling", "Show While Channeling",
                "Reveals the Ellesmere player frame only while you are channeling a spell."))
        y = y - h
        end

        if pageName == PAGE_AURAS then
        _, h = W:SectionHeader(parent, "GENERAL", y); y = y - h
        local auraOff = function() return not ns.Get("auraDurationBars") end
        local auraEnable = Toggle("auraDurationBars", "Enable Aura Duration Bars",
            "Shows selected player buffs as horizontal duration bars above the player unit frame.")
        auraEnable.setValue = function(value)
            ns.Set("auraDurationBars", value)
            EUI:RefreshPage()
        end

        _, h = W:DualRow(parent, y,
            auraEnable,
            Slider("auraDurationBarMax", "Maximum Bars", 1, 20, 1,
                "Maximum number of selected buffs shown at once.", auraOff))
        y = y - h

        _, h = W:SectionHeader(parent, "FILTERS", y); y = y - h
        local assignedRow
        assignedRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Filters",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end, setValue = function() end },
            { type = "dropdown", text = "Extra Spells",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end, setValue = function() end })
        y = y - h

        local function PlayerAuraBarsNS()
            return EUI._ModuleNS and EUI._ModuleNS["EllesmereUIUnitFrames"]
        end
        local function CurrentFilters()
            local source = ns.Get("auraDurationFilters")
            local copy = {}
            if type(source) == "table" then
                for id, enabled in pairs(source) do
                    if enabled then copy[id] = true end
                end
            end
            return copy
        end
        local function HasFilter(id)
            if id == "__custom_tweaks_own_timed" then
                return ns.Get("auraDurationOwnBuffs") == true
            elseif id == "__custom_tweaks_important" then
                return ns.Get("auraDurationImportantBuffs") == true
            elseif id == "__custom_tweaks_sleeping_bag" then
                return ns.Get("auraDurationSleepingBagProgress") == true
            elseif id == "__custom_tweaks_campfire" then
                return ns.Get("auraDurationCampfireProgress") == true
            end
            local filters = ns.Get("auraDurationFilters")
            return type(filters) == "table" and filters[id] == true
        end
        local function NativeFilters()
            local pab = PlayerAuraBarsNS()
            local list = pab and pab.PAB_Filters and pab.PAB_Filters() or {}
            local result, seenNames = {}, {}
            for i = 1, #list do
                local filter = list[i]
                local name = filter.name or ("Filter " .. tostring(filter.id))
                if not seenNames[name] then
                    seenNames[name] = true
                    result[#result + 1] = filter
                end
            end
            return result
        end

        -- Native Player Aura Bars filter assignments.  The selection is saved
        -- by Custom Tweaks, while filter definitions and editing remain owned
        -- by EllesmereUI's shared registry.
        do
            local region = assignedRow._leftRegion
            if region and region._control then region._control:Hide() end

            local function Items()
                local pab = PlayerAuraBarsNS()
                local items = {}
                if pab and pab.PABMP_ShowFilterEditor then
                    items[#items + 1] = {
                        isTopAction = true,
                        label = "Edit Filters",
                        onClick = function() pab.PABMP_ShowFilterEditor() end,
                    }
                end
                items[#items + 1] = { isHeader = true, label = "Sources" }
                items[#items + 1] = {
                    key = "__custom_tweaks_own_timed",
                    label = "My Timed Buffs (you/pet)",
                    tooltip = "Shows every timed helpful aura cast by you or your pet, including class buffs that are not part of EllesmereUI's curated filter lists.",
                }
                items[#items + 1] = {
                    key = "__custom_tweaks_important",
                    label = "Blizzard Important Buffs",
                    tooltip = "Shows timed helpful auras included by Blizzard's IMPORTANT aura filter. This admits important buffs instead of merely sorting buffs already selected.",
                }
                items[#items + 1] = {
                    key = "__custom_tweaks_sleeping_bag",
                    label = "Sleeping Bag Stack Progress",
                    tooltip = "Shows a separate one-minute progress bar for each attainable Well-Rested stack. The bar resets after each stack; entering a bag at 3/3 shows the one-minute duration refresh.",
                }
                items[#items + 1] = {
                    key = "__custom_tweaks_campfire",
                    label = "Useful Campfire Progress",
                    tooltip = "Shows Welcoming Campfire while Camp Benefits can be gained or refreshed. It is suppressed when an existing benefits state is not timed and therefore cannot be refreshed.",
                }
                local filters = NativeFilters()
                if #filters > 0 then
                    items[#items + 1] = { isHeader = true, label = "Assigned Filters" }
                    for i = 1, #filters do
                        items[#items + 1] = {
                            key = filters[i].id,
                            label = filters[i].name or ("Filter " .. tostring(filters[i].id)),
                        }
                    end
                else
                    items[#items + 1] = { isHeader = true, label = "No filters available" }
                end
                return items
            end

            local dropdown, refresh = EUI.BuildVisOptsCBDropdown(
                region, 190, region:GetFrameLevel() + 2,
                Items, HasFilter,
                function(id, enabled)
                    if id == "__custom_tweaks_own_timed" then
                        ns.Set("auraDurationOwnBuffs", enabled)
                        EUI:RefreshPage()
                        return
                    elseif id == "__custom_tweaks_important" then
                        ns.Set("auraDurationImportantBuffs", enabled)
                        EUI:RefreshPage()
                        return
                    elseif id == "__custom_tweaks_sleeping_bag" then
                        ns.Set("auraDurationSleepingBagProgress", enabled)
                        EUI:RefreshPage()
                        return
                    elseif id == "__custom_tweaks_campfire" then
                        ns.Set("auraDurationCampfireProgress", enabled)
                        EUI:RefreshPage()
                        return
                    end
                    local filters = CurrentFilters()
                    filters[id] = enabled and true or nil
                    ns.Set("auraDurationFilters", filters)
                    EUI:RefreshPage()
                end,
                nil, 12, true)
            EUI.PanelPP.Point(dropdown, "RIGHT", region, "RIGHT", -20, 0)
            region._control = dropdown
            region._lastInline = nil
            EUI.RegisterWidgetRefresh(refresh)
        end

        -- Native Extra Spells behaviour: selected custom IDs first, followed
        -- by the searchable curated preset universe, with spells supplied by
        -- an assigned filter omitted as redundant choices.
        do
            local region = assignedRow._rightRegion
            if region and region._control then region._control:Hide() end

            local function CurrentSpells()
                local source = ns.Get("auraDurationSpellIDs")
                local copy = {}
                if type(source) == "table" then
                    for i = 1, #source do copy[#copy + 1] = source[i] end
                end
                return copy
            end
            local function HasSpell(id)
                local spells = ns.Get("auraDurationSpellIDs")
                if type(spells) ~= "table" then return false end
                for i = 1, #spells do
                    if tonumber(spells[i]) == tonumber(id) then return true end
                end
                return false
            end
            local function SetSpells(spells)
                table.sort(spells, function(a, b)
                    return (tonumber(a) or 0) < (tonumber(b) or 0)
                end)
                ns.Set("auraDurationSpellIDs", spells)
            end
            local function AddSpellPopup()
                EUI:ShowInputPopup({
                    title = "Add Extra Spell",
                    message = "Enter a buff spell ID or paste a spell link.",
                    confirmText = "Add", cancelText = "Cancel",
                    onConfirm = function(text)
                        text = tostring(text or "")
                        local id = tonumber(text:match("spell:(%d+)") or text:match("^%s*(%d+)%s*$"))
                        if not (id and id > 0) or HasSpell(id) then return end
                        local spells = CurrentSpells()
                        spells[#spells + 1] = id
                        SetSpells(spells)
                        EUI:RefreshPage(true)
                    end,
                })
            end
            local function SpellEntry(id)
                local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
                local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
                return { key = id, label = name or ("Spell " .. tostring(id)), icon = icon }
            end
            local function PresetUniverse()
                local pab = PlayerAuraBarsNS()
                local source = pab and pab.PAB_AllPresetSpells and pab.PAB_AllPresetSpells() or {}
                local result, seenNames = {}, {}
                for i = 1, #source do
                    local id = source[i]
                    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
                    local key = name or ("id:" .. tostring(id))
                    if not seenNames[key] then
                        seenNames[key] = true
                        result[#result + 1] = id
                    end
                end
                return result
            end
            local function Items()
                local pab = PlayerAuraBarsNS()
                local covered = {}
                local selectedFilters = ns.Get("auraDurationFilters")
                if pab and type(selectedFilters) == "table" and pab.PAB_GetFilter then
                    for filterID, enabled in pairs(selectedFilters) do
                        local filter = enabled and pab.PAB_GetFilter(filterID)
                        if filter and type(filter.spells) == "table" then
                            for id, on in pairs(filter.spells) do
                                if on and not (pab.PAB_OtherClientSpell
                                    and pab.PAB_OtherClientSpell(filter, id)) then
                                    covered[id] = true
                                end
                            end
                        end
                    end
                end

                local selected, presets, seen = {}, {}, {}
                local spells = CurrentSpells()
                for i = 1, #spells do
                    seen[spells[i]] = true
                    selected[#selected + 1] = SpellEntry(spells[i])
                end
                local universe = PresetUniverse()
                for i = 1, #universe do
                    local id = universe[i]
                    if not seen[id] and not covered[id] then
                        presets[#presets + 1] = SpellEntry(id)
                    end
                end
                local function ByLabel(a, b) return a.label < b.label end
                table.sort(selected, ByLabel)
                table.sort(presets, ByLabel)
                local items = {
                    { isTopAction = true, label = "Custom Spell ID", onClick = AddSpellPopup },
                }
                if #selected > 0 then
                    items[#items + 1] = { isHeader = true, label = "Selected" }
                    for i = 1, #selected do items[#items + 1] = selected[i] end
                end
                items[#items + 1] = { isHeader = true, label = "Presets" }
                for i = 1, #presets do items[#items + 1] = presets[i] end
                return items
            end
            local dropdown, refresh = EUI.BuildVisOptsCBDropdown(
                region, 190, region:GetFrameLevel() + 2,
                Items, HasSpell,
                function(id, enabled)
                    local spells = CurrentSpells()
                    if enabled then
                        if not HasSpell(id) then spells[#spells + 1] = id end
                    else
                        local pab = PlayerAuraBarsNS()
                        local family = pab and pab.PAB_SPELL_FAMILY and pab.PAB_SPELL_FAMILY[id]
                        for i = #spells, 1, -1 do
                            local spellID = tonumber(spells[i])
                            if spellID == tonumber(id)
                                or (family and spellID
                                    and pab.PAB_SPELL_FAMILY[spellID] == family) then
                                table.remove(spells, i)
                            end
                        end
                    end
                    SetSpells(spells)
                    EUI:RefreshPage()
                end,
                nil, 10, true)
            EUI.PanelPP.Point(dropdown, "RIGHT", region, "RIGHT", -20, 0)
            region._control = dropdown
            region._lastInline = nil
            EUI.RegisterWidgetRefresh(refresh)
        end

        local limitDuration = Toggle("auraDurationLimitDuration", "Limit Maximum Duration",
            "Hides auras whose total duration is longer than the configured maximum.")
        limitDuration.disabled = auraOff
        limitDuration.setValue = function(value)
            ns.Set("auraDurationLimitDuration", value)
            EUI:RefreshPage()
        end
        _, h = W:DualRow(parent, y,
            limitDuration,
            Slider("auraDurationMaxSeconds", "Maximum Duration (seconds)", 5, 3600, 5,
                "Auras with a total duration longer than this many seconds are hidden.",
                function()
                    return auraOff() or ns.Get("auraDurationLimitDuration") ~= true
                end))
        y = y - h

        _, h = W:SectionHeader(parent, "SORTING", y); y = y - h
        local sortMethodValues = {
            Default = "Default",
            Expiration = "Expiration",
            Name = "Name",
            ImportantOnly = "Important",
        }
        local sortMethodOrder = { "Expiration", "Name", "ImportantOnly", "Default" }
        local descendingSort = {
            type = "toggle",
            text = "Descending Order",
            tooltip = "Off sorts ascending (soonest expiration or A-Z). On sorts descending (latest expiration or Z-A). Default and Important reverse their native order.",
            disabled = auraOff,
            getValue = function()
                return ns.Get("auraDurationSortDirection") == "Reverse"
            end,
            setValue = function(value)
                ns.Set("auraDurationSortDirection", value and "Reverse" or "Normal")
            end,
        }
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Sort Method",
              tooltip = "Orders each aura source group using Blizzard's native aura sorting. Expiration and Name use pure timer or name ordering.",
              values = sortMethodValues, order = sortMethodOrder, disabled = auraOff,
              getValue = function()
                  return ns.Get("auraDurationSortMethod") or "Expiration"
              end,
              setValue = function(value)
                  ns.Set("auraDurationSortMethod", value)
              end },
            descendingSort)
        y = y - h

        _, h = W:SectionHeader(parent, "LAYOUT AND VISIBILITY", y); y = y - h
        _, h = W:DualRow(parent, y,
            Slider("auraDurationBarWidth", "Bar Width", 120, 500, 5,
                "Width of each aura timer bar, including its icon.",
                function()
                    return auraOff() or ns.Get("auraDurationMatchPlayerWidth") == true
                end),
            Slider("auraDurationBarHeight", "Bar Height", 14, 40, 1,
                "Height of each aura timer bar and its icon.", auraOff))
        y = y - h
        local matchPlayerWidth = Toggle("auraDurationMatchPlayerWidth", "Match Player Frame Width",
            "Forces each aura duration bar to use the same on-screen width as the player unit frame.")
        matchPlayerWidth.disabled = auraOff
        matchPlayerWidth.setValue = function(value)
            ns.Set("auraDurationMatchPlayerWidth", value)
            EUI:RefreshPage()
        end
        local followPlayerVisibility = Toggle(
            "auraDurationFollowPlayerVisibility", "Follow Player Frame Visibility",
            "Mirrors the player unit frame's visibility and opacity, including mouseover reveals, out-of-combat fading, health-based reveals, combat/group filters, and explicit hide settings.")
        followPlayerVisibility.disabled = auraOff
        _, h = W:DualRow(parent, y, matchPlayerWidth, followPlayerVisibility)
        y = y - h
        _, h = W:DualRow(parent, y,
            Slider("auraDurationBarSpacing", "Bar Spacing", 0, 20, 1,
                "Vertical space between aura timer bars.", auraOff),
            Slider("auraDurationBarOffsetY", "Vertical Offset", -100, 200, 1,
                "Distance above the player unit frame.", auraOff))
        y = y - h
        _, h = W:DualRow(parent, y,
            Slider("auraDurationBarOffsetX", "Horizontal Offset", -300, 300, 1,
                "Horizontal position relative to the centre of the player unit frame.", auraOff),
            nil)
        y = y - h

        _, h = W:SectionHeader(parent, "BAR STYLE", y); y = y - h
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Bar Texture",
              values = auraTextureValues, order = auraTextureOrder,
              disabled = auraOff,
              getValue = function() return ns.Get("auraDurationBarTexture") end,
              setValue = function(value) ns.Set("auraDurationBarTexture", value) end },
            nil)
        y = y - h

        local function SetAuraColorMode(mode)
            if auraOff() then return end
            ns.Set("auraDurationBarColorMode", mode)
            EUI:RefreshPage()
        end
        local function ClassColor()
            local classToken = EUI._playerClass
            if not classToken and UnitClass then
                local _, token = UnitClass("player")
                classToken = token
            end
            local color = classToken and EUI.GetClassColor and EUI.GetClassColor(classToken)
            if color then return color.r, color.g, color.b, 1 end
            return 1, 1, 1, 1
        end
        _, h = W:DualRow(parent, y,
            { type = "multiSwatch", text = "Bar Color", disabled = auraOff,
              swatches = {
                  { tooltip = "Custom Color", hasAlpha = true,
                    getValue = function()
                        local c = ns.Get("auraDurationBarColor") or ns.DEFAULTS.auraDurationBarColor
                        return c.r, c.g, c.b, c.a == nil and 1 or c.a
                    end,
                    setValue = function(r, g, b, a)
                        ns.Set("auraDurationBarColor", { r = r, g = g, b = b, a = a })
                        ns.Set("auraDurationBarColorMode", "custom")
                    end,
                    onClick = function(self)
                        if ns.Get("auraDurationBarColorMode") ~= "custom" then
                            SetAuraColorMode("custom")
                            return
                        end
                        if self._eabOrigClick then self._eabOrigClick(self) end
                    end,
                    refreshAlpha = function()
                        return ns.Get("auraDurationBarColorMode") == "custom" and 1 or 0.3
                    end },
                  { tooltip = "Accent Color", hasAlpha = false,
                    getValue = function()
                        if EUI.GetAccentColor then return EUI.GetAccentColor() end
                        return 1, 1, 1, 1
                    end,
                    setValue = function() end,
                    onClick = function() SetAuraColorMode("accent") end,
                    refreshAlpha = function()
                        return (ns.Get("auraDurationBarColorMode") or "accent") == "accent" and 1 or 0.3
                    end },
                  { tooltip = "Class Color", hasAlpha = false,
                    getValue = ClassColor,
                    setValue = function() end,
                    onClick = function() SetAuraColorMode("class") end,
                    refreshAlpha = function()
                        return ns.Get("auraDurationBarColorMode") == "class" and 1 or 0.3
                    end },
              } },
            Toggle("auraDurationBarShowIcon", "Show Buff Icon",
                "Shows the buff's icon at the left end of its duration bar."))
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("auraDurationBarShowStacks", "Show Stack Count",
                "Shows stack counts over the buff icon when the aura has more than one application."),
            nil)
        y = y - h

        _, h = W:SectionHeader(parent, "TEXT", y); y = y - h
        local fontValues, fontOrder = EUI.BuildFontDropdownData()
        local outlineValues = {
            ["__global"] = { text = "EUI Global Default" },
            ["none"] = { text = "Drop Shadow" },
            ["outline"] = { text = "Outline" },
            ["thick"] = { text = "Thick Outline" },
        }
        local outlineOrder = { "__global", "none", "outline", "thick" }
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Font",
              tooltip = "Font used by the aura name, remaining duration, and stack count.",
              values = fontValues, order = fontOrder, disabled = auraOff,
              getValue = function() return ns.Get("auraDurationFont") or "__global" end,
              setValue = function(value) ns.Set("auraDurationFont", value) end },
            { type = "dropdown", text = "Font Outline",
              tooltip = "Uses the global EllesmereUI outline setting or a dedicated drop shadow, outline, or thick outline.",
              values = outlineValues, order = outlineOrder, disabled = auraOff,
              getValue = function() return ns.Get("auraDurationFontOutline") or "__global" end,
              setValue = function(value) ns.Set("auraDurationFontOutline", value) end })
        y = y - h
        _, h = W:DualRow(parent, y,
            Slider("auraDurationNameFontSize", "Aura Name Font Size", 6, 60, 1,
                "Text size of the aura's spell name.", auraOff),
            Slider("auraDurationTimeFontSize", "Duration Font Size", 6, 60, 1,
                "Text size of the remaining-duration value.", auraOff))
        y = y - h
        _, h = W:DualRow(parent, y,
            Slider("auraDurationStackFontSize", "Stack Font Size", 6, 60, 1,
                "Text size of the stack count over the aura icon.", auraOff),
            nil)
        y = y - h

        local function TextColorSetting(key, label)
            return {
                type = "multiSwatch", text = label, disabled = auraOff,
                swatches = {
                    { tooltip = label, hasAlpha = true,
                      getValue = function()
                          local color = ns.Get(key) or ns.DEFAULTS[key]
                          return color.r or 1, color.g or 1, color.b or 1,
                              color.a == nil and 1 or color.a
                      end,
                      setValue = function(r, g, b, a)
                          ns.Set(key, { r = r, g = g, b = b, a = a })
                      end },
                },
            }
        end
        _, h = W:DualRow(parent, y,
            TextColorSetting("auraDurationNameColor", "Aura Name Color"),
            TextColorSetting("auraDurationTimeColor", "Duration Color"))
        y = y - h
        _, h = W:DualRow(parent, y,
            TextColorSetting("auraDurationStackColor", "Stack Color"),
            nil)
        y = y - h
        end

        if pageName == PAGE_TARGETTARGET then
            _, h = W:SectionHeader(parent, "POWER BAR", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("targetTargetClassPower", "Use Class Color",
                    "Colors the target-of-target power bar by class when that unit is a player or AI party member. Non-player units keep their normal mana, rage, energy, or focus color."),
                nil)
            y = y - h
        end

        if pageName == PAGE_DATABARS then
            _, h = W:SectionHeader(parent, "EXPERIENCE BAR", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("xpQuestGradientBlend", "Blend Quest XP Colors",
                    "When EllesmereUI's Quest XP Overlay and a progression-aligned gradient Fill Style are enabled, blends Gradient Start into Gradient End, Completed Color, and Incomplete Color across their actual XP segments. Quest values and filters remain native."),
                nil)
            y = y - h

            local customRepBackground = Toggle(
                "repBarCustomBackground", "Custom Reputation Background",
                "Overrides only the empty-track background of EllesmereUI's reputation bar.")
            customRepBackground.setValue = function(value)
                ns.Set("repBarCustomBackground", value)
                EUI:RefreshPage()
            end
            _, h = W:SectionHeader(parent, "REPUTATION BAR", y); y = y - h
            _, h = W:DualRow(parent, y,
                customRepBackground,
                { type = "multiSwatch", text = "Background Color",
                  disabled = function()
                      return ns.Get("repBarCustomBackground") ~= true
                  end,
                  swatches = {
                      { tooltip = "Reputation Background Color", hasAlpha = true,
                        getValue = function()
                            local c = ns.Get("repBarBackgroundColor")
                                or ns.DEFAULTS.repBarBackgroundColor
                            return c.r or 0, c.g or 0, c.b or 0,
                                c.a == nil and 1 or c.a
                        end,
                        setValue = function(r, g, b, a)
                            ns.Set("repBarBackgroundColor", {
                                r = r, g = g, b = b, a = a == nil and 1 or a,
                            })
                        end },
                  } })
            y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("repBarFillGradient", "Fill-to-Background Gradient",
                    "Blends the reputation bar's native reactive, accent, or custom fill color into the selected background color along the direction of progress."),
                nil)
            y = y - h
        end

        if pageName == PAGE_DAMAGE then
            local meterOff = function()
                return ns.Get("damageMetersAdaptiveHeight") ~= true
            end
            local heightLimitOff = function()
                return meterOff() or ns.Get("damageMetersUseMaxHeight") ~= true
            end
            local adaptiveToggle = Toggle("damageMetersAdaptiveHeight", "Fit Height to Visible Bars",
                "Shrinks and grows every Damage Meters window with its current number of result bars. Home and breakdown pages, options previews, and Unlock Mode retain the normal saved height.")
            adaptiveToggle.setValue = function(value)
                ns.Set("damageMetersAdaptiveHeight", value)
                EUI:RefreshPage()
            end
            local heightLimitToggle = Toggle("damageMetersUseMaxHeight", "Also Limit Window Height",
                "Adds a hard pixel-height cap after the visible-bar limit. This can be useful with unusually tall meter bars.")
            heightLimitToggle.setValue = function(value)
                ns.Set("damageMetersUseMaxHeight", value)
                EUI:RefreshPage()
            end

            _, h = W:SectionHeader(parent, "ADAPTIVE HEIGHT", y); y = y - h
            _, h = W:DualRow(parent, y,
                adaptiveToggle,
                Slider("damageMetersMinRows", "Minimum Bar Space", 0, 40, 1,
                    "Keeps room for at least this many bars. Set to 0 to collapse an empty meter to its header.", meterOff))
            y = y - h
            _, h = W:DualRow(parent, y,
                Slider("damageMetersMaxRows", "Maximum Visible Bars", 1, 40, 1,
                    "Limits how many bars determine the window height. Additional results remain available by scrolling.", meterOff),
                heightLimitToggle)
            y = y - h
            _, h = W:DualRow(parent, y,
                Slider("damageMetersMaxHeight", "Maximum Height", 50, 600, 5,
                    "Maximum live meter height in UI pixels. The header itself is never clipped.", heightLimitOff),
                nil)
            y = y - h

            local perTypeOff = function()
                return ns.Get("damageMetersPerTypeVisibility") ~= true
            end
            local threatGateOff = function()
                return ns.Get("damageMetersThreatCombatGroupOnly") ~= true
            end
            local function VisibilityChanged()
                if EUI.RequestVisibilityUpdate then EUI.RequestVisibilityUpdate() end
                if ns.ApplyDamageMeterAdaptiveHeight then ns.ApplyDamageMeterAdaptiveHeight() end
            end
            local perTypeToggle = Toggle("damageMetersPerTypeVisibility", "Use Per-Type Visibility",
                "Replaces the single native Damage Meters visibility rule with separate rules for each active meter type. Native per-window instance exclusions and the hide/show hotkey still apply.")
            perTypeToggle.setValue = function(value)
                ns.Set("damageMetersPerTypeVisibility", value)
                VisibilityChanged()
                EUI:RefreshPage()
            end
            local threatToggle = Toggle("damageMetersThreatCombatGroupOnly", "Threat: Combat Groups Only",
                "Keeps Threat collapsed to its header until you are in combat and your current group contains at least the configured number of players.")
            threatToggle.setValue = function(value)
                ns.Set("damageMetersThreatCombatGroupOnly", value)
                VisibilityChanged()
                EUI:RefreshPage()
            end

            _, h = W:SectionHeader(parent, "PER-TYPE VISIBILITY", y); y = y - h
            _, h = W:DualRow(parent, y, perTypeToggle, threatToggle)
            y = y - h
            _, h = W:DualRow(parent, y,
                Slider("damageMetersThreatMinGroupSize", "Threat Minimum Group Size", 2, 40, 1,
                    "Minimum total players in your party or raid, including you, before a Threat window may appear.", threatGateOff),
                nil)
            y = y - h

            local dm = EUI._ModuleNS and EUI._ModuleNS["EllesmereUIDamageMeters"]
            local names = dm and dm._DM_TYPE_NAMES
            if type(names) == "table" and type(ns.GetDamageMeterTypeVisibility) == "function"
                and type(EUI.BuildVisibilityRow) == "function" then
                local enum = Enum and Enum.DamageMeterType
                local typeOrder = {}
                local function AddType(id)
                    if id ~= nil and names[id] then
                        typeOrder[#typeOrder + 1] = { id = id, name = names[id] }
                    end
                end
                if enum then
                    AddType(enum.DamageDone)
                    AddType(enum.HealingDone)
                    AddType(enum.DamageTaken)
                    AddType(enum.AvoidableDamageTaken)
                    AddType(enum.EnemyDamageTaken)
                    AddType(enum.Interrupts)
                    AddType(enum.Dispels)
                    AddType(enum.Deaths)
                end
                AddType("threat")

                local function VisCfg(def)
                    return {
                        getStore = function()
                            return ns.GetDamageMeterTypeVisibility(def.id)
                        end,
                        legacyKey = "visibility",
                        label = def.name,
                        tooltip = "Visibility rules used whenever a window is displaying " .. def.name .. ".",
                        disabledFn = perTypeOff,
                        caps = { partyIncludesRaid = false, luaDragonriding = true },
                        onChanged = VisibilityChanged,
                        onOptionChanged = VisibilityChanged,
                    }
                end

                for i = 1, #typeOrder, 2 do
                    local left = VisCfg(typeOrder[i])
                    if typeOrder[i + 1] then left.rightVis = VisCfg(typeOrder[i + 1]) end
                    _, h = EUI.BuildVisibilityRow(W, parent, y, left)
                    y = y - h
                end
            end
        end

        if pageName == PAGE_NAMEPLATES then
            local threatBarOff = function()
                return ns.Get("nameplateThreatBars") ~= true
            end
            local threatBars = Toggle("nameplateThreatBars", "Show Threat Bars",
                "Shows a thin threat-percentage bar inside the bottom edge of enemy nameplate health bars. Plates without threat data remain unchanged.")
            threatBars.setValue = function(value)
                ns.Set("nameplateThreatBars", value)
                EUI:RefreshPage()
            end

            _, h = W:SectionHeader(parent, "THREAT BARS", y); y = y - h
            _, h = W:DualRow(parent, y,
                threatBars,
                Slider("nameplateThreatBarHeight", "Bar Height", 1, 8, 1,
                    "Height of the threat bar in UI pixels.", threatBarOff))
            y = y - h

            local function SetThreatBarColorMode(mode)
                if threatBarOff() then return end
                ns.Set("nameplateThreatBarColorMode", mode)
                EUI:RefreshPage()
            end
            _, h = W:DualRow(parent, y,
                { type = "multiSwatch", text = "Bar Color", disabled = threatBarOff,
                  swatches = {
                      { tooltip = "Custom Color", hasAlpha = true,
                        getValue = function()
                            local c = ns.Get("nameplateThreatBarColor") or ns.DEFAULTS.nameplateThreatBarColor
                            return c.r, c.g, c.b, c.a == nil and 1 or c.a
                        end,
                        setValue = function(r, g, b, a)
                            ns.Set("nameplateThreatBarColor", { r = r, g = g, b = b, a = a })
                            ns.Set("nameplateThreatBarColorMode", "custom")
                        end,
                        onClick = function(self)
                            if ns.Get("nameplateThreatBarColorMode") ~= "custom" then
                                SetThreatBarColorMode("custom")
                                return
                            end
                            if self._eabOrigClick then self._eabOrigClick(self) end
                        end,
                        refreshAlpha = function()
                            return ns.Get("nameplateThreatBarColorMode") == "custom" and 1 or 0.3
                        end },
                      { tooltip = "Ellesmere Threat Color", hasAlpha = false,
                        getValue = function()
                            local np = EUI._ModuleNS and EUI._ModuleNS["EllesmereUINameplates"]
                            local db = np and np.db and np.db.profile
                            local defaults = np and np.defaults
                            local c = (db and db.tankHasAggro) or (defaults and defaults.tankHasAggro)
                            if c then return c.r, c.g, c.b, 1 end
                            return 0.05, 0.82, 0.62, 1
                        end,
                        setValue = function() end,
                        onClick = function() SetThreatBarColorMode("threat") end,
                        refreshAlpha = function()
                            return (ns.Get("nameplateThreatBarColorMode") or "threat") == "threat" and 1 or 0.3
                        end },
                  } },
                { type = "multiSwatch", text = "Empty Bar Color", disabled = threatBarOff,
                  swatches = {
                      { tooltip = "Empty Bar Color", hasAlpha = true,
                        getValue = function()
                            local c = ns.Get("nameplateThreatBarBackgroundColor")
                                or ns.DEFAULTS.nameplateThreatBarBackgroundColor
                            return c.r, c.g, c.b, c.a == nil and 0.65 or c.a
                        end,
                        setValue = function(r, g, b, a)
                            ns.Set("nameplateThreatBarBackgroundColor", { r = r, g = g, b = b, a = a })
                        end },
                  } })
            y = y - h
        end

        if pageName == PAGE_PALLYPOWER then
            _, h = W:SectionHeader(parent, "AUTOMATIC ASSIGNMENTS", y); y = y - h
            _, h = W:DualRow(parent, y,
                Toggle("pallyPowerAutoAssignWhenEmpty", "Auto-Assign When Empty",
                    "Runs PallyPower's Auto Assign after login, zoning, spell changes, or roster changes only when your class and individual blessing assignments are entirely empty. Existing manual or partial assignments are never replaced."),
                nil)
            y = y - h
        end

        if pageName == PAGE_CHAT_HISTORY then
        _, h = W:SectionHeader(parent, "CHAT HISTORY", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("fadeChatLines", "Fade Old Chat Lines",
                "Fades each chat line after the selected delay. Hovering or focusing that chat window restores its history."),
            Slider("chatLineSeconds", "Seconds Before Fade", 5, 180, 5,
                "How long chat lines remain fully visible after you leave the window.",
                function() return not ns.Get("fadeChatLines") end))
        y = y - h
        _, h = W:DualRow(parent, y,
            Slider("chatFadeDuration", "Fade Duration", 0, 10, 0.5,
                "How many seconds a chat line takes to fade away.",
                function() return not ns.Get("fadeChatLines") end),
            nil)
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("preventCrossWindowChannelReplay", "Prevent Cross-Window Channel Replay",
                "Stops numbered public-channel history from being restored after reload because EllesmereUI's saved history does not retain its channel number or original chat window. Live messages and other saved chat types are unaffected."),
            nil)
        y = y - h
        end

        if pageName == PAGE_CHAT_TABS then
        _, h = W:SectionHeader(parent, "CHAT TABS", y); y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("autoHideTabs", "Auto-Hide Chat Tabs",
                "Hides docked and floating Ellesmere chat tabs after inactivity and restores them when you hover the chat window."),
            Slider("tabSeconds", "Seconds Before Hiding", 5, 180, 5,
                "How long chat tabs remain visible after you leave the chat area.",
                function() return not ns.Get("autoHideTabs") end))
        y = y - h
        end

        if pageName == PAGE_CHAT_CONTROLS then
        _, h = W:SectionHeader(parent, "CHAT CONTROLS", y); y = y - h
        local showBorder = Toggle("channelInputBorder", "Show Input Border",
            "Shows a configurable border around the active chat input.")
        showBorder.setValue = function(value)
            ns.Set("channelInputBorder", value)
            EUI:RefreshPage()
        end
        _, h = W:DualRow(parent, y,
            Toggle("hideCollapseButtons", "Hide Collapse Buttons",
                "Hides Blizzard's collapse and expand button attached to chat windows."),
            showBorder)
        y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("targetWhisperCommand", "Enable /tt Target Whisper",
                "Type /tt and a space to enter Blizzard's addressed-whisper mode for your targeted player. Pasted /tt messages can still send immediately."),
            nil)
        y = y - h

        local borderDisabled = function() return not ns.Get("channelInputBorder") end
        local function SetBorderColorMode(mode)
            if borderDisabled() then return end
            ns.Set("inputBorderColorMode", mode)
            ns.ApplyAll()
            EUI:RefreshPage()
        end
        local function ChannelColor()
            return ns.GetInputChannelColor(_G.ChatFrame1EditBox)
        end
        _, h = W:DualRow(parent, y,
            { type = "multiSwatch", text = "Input Border Color",
              disabled = borderDisabled,
              swatches = {
                  { tooltip = "Custom Color", hasAlpha = true,
                    getValue = function()
                        local c = ns.Get("inputBorderColor") or ns.DEFAULTS.inputBorderColor
                        return c.r, c.g, c.b, c.a == nil and 1 or c.a
                    end,
                    setValue = function(r, g, b, a)
                        ns.Set("inputBorderColor", { r = r, g = g, b = b, a = a })
                        ns.Set("inputBorderColorMode", "custom")
                        ns.ApplyAll()
                    end,
                    onClick = function(self)
                        if ns.Get("inputBorderColorMode") ~= "custom" then
                            SetBorderColorMode("custom")
                            return
                        end
                        if self._eabOrigClick then self._eabOrigClick(self) end
                    end,
                    refreshAlpha = function()
                        return ns.Get("inputBorderColorMode") == "custom" and 1 or 0.3
                    end },
                  { tooltip = "Accent Color", hasAlpha = false,
                    getValue = function()
                        if EUI.GetAccentColor then return EUI.GetAccentColor() end
                        return 1, 1, 1, 1
                    end,
                    setValue = function() end,
                    onClick = function() SetBorderColorMode("accent") end,
                    refreshAlpha = function()
                        return ns.Get("inputBorderColorMode") == "accent" and 1 or 0.3
                    end },
                  { tooltip = "Channel Color", hasAlpha = false,
                    getValue = ChannelColor,
                    setValue = function() end,
                    onClick = function() SetBorderColorMode("channel") end,
                    refreshAlpha = function()
                        return (ns.Get("inputBorderColorMode") or "channel") == "channel" and 1 or 0.3
                    end },
              } },
            EUI.BorderPxSliderCfg{
              text = "Input Border Size", max = 8,
              disabled = borderDisabled,
              getStep = function() return ns.Get("inputBorderStep") or 1 end,
              setStep = function(value) ns.Set("inputBorderStep", value) end,
              getTex = function() return "solid" end,
              getPx = function() return ns.Get("inputBorderSizePx") end,
              setPx = function(value) ns.Set("inputBorderSizePx", value) end,
              apply = ns.ApplyAll })
        y = y - h
        end

        return math.abs(y)
    end

    local description = "Personal window, data-bar, nameplate, damage-meter, aura-bar, quest-tracker, minimap, unit-frame, PallyPower, flight-timer, and chat refinements for EllesmereUI."
    local function ResetAll()
        ns.Reset()
        if EUI.InvalidatePageCache then EUI:InvalidatePageCache() end
    end

    -- Current EllesmereUI exposes a first-class plugin API. Each module becomes
    -- an ordered child row beneath the Custom Tweaks sidebar section.
    if type(EUI.RegisterPlugin) == "function" then
        local keys = {
            [PAGE_OPTIONS] = "options",
            [PAGE_WINDOWS] = "windows",
            [PAGE_MINIMAP] = "minimap",
            [PAGE_QUEST] = "quest-tracker",
            [PAGE_LOOT] = "loot-feed",
            [PAGE_FLIGHT] = "flight-timer",
            [PAGE_PLAYER] = "player-frame",
            [PAGE_TARGETTARGET] = "target-of-target",
            [PAGE_DATABARS] = "data-bars",
            [PAGE_AURAS] = "aura-bars",
            [PAGE_NAMEPLATES] = "nameplates",
            [PAGE_DAMAGE] = "damage-meters",
            [PAGE_PALLYPOWER] = "pallypower",
            [PAGE_CHAT_HISTORY] = "chat-history",
            [PAGE_CHAT_TABS] = "chat-tabs",
            [PAGE_CHAT_CONTROLS] = "chat-controls",
        }
        local modules = {}
        for i = 1, #pages do
            local page = pages[i]
            modules[i] = {
                key = keys[page],
                title = page,
                description = description,
                pages = { page },
                buildPage = BuildPage,
                onReset = ResetAll,
                -- The live pages use native custom dropdown controls. Index
                -- them after the user visits instead of during a stub prebuild.
                searchPrebuild = false,
            }
        end
        registered = EUI.RegisterPlugin("custom-tweaks", {
            label = "Custom Tweaks",
            position = "bottom",
            modules = modules,
        }) == true
        if EUI.IsPluginRegistered then
            registered = registered or EUI.IsPluginRegistered("custom-tweaks") == true
        end
        return registered
    end

    -- Compatibility fallback for EllesmereUI releases predating RegisterPlugin.
    EUI:RegisterModule(ADDON_NAME, {
        title = "Custom Tweaks",
        description = description,
        pages = pages,
        buildPage = BuildPage,
        searchTerms = "custom tweaks options window escape esc game menu pause button combat reopen windows movable move taxi map flight map position reset aura duration bars buffs my timed player cast pet filter spell timer status elvui sleeping bag well rested stack campfire welcoming camp benefits blizzard important sort sorting expiration name direction reverse layout visibility bar style texture match follow player frame visibility opacity fade mouseover combat health width maximum duration cutoff hide long font typography outline shadow name size color stack target of target targettarget power bar class color quest tracker all accepted quests watch watched tracking 25 40 timed quest time remaining full width empty background color minimap gathering tracking herbs minerals low level trivial quests player unit frame health mana eating drinking channeling damage meters per type visibility adaptive height minimum bars maximum bars zero header threat group size nameplate threat bar aggro tank dps pallypower auto assign assignment blessing empty flight timer you route fixed marker flight point hover early exit blizzard learn actual time clear loot gold xp widget solid gradient background color hourly average played time goal goals wallet level 30 40 50 60 mount training epic 10 100 1000 experience reputation rep quest overlay completed incomplete blend data bars chat fade history duplicate replay reload numbered public channels cross window tabs collapse input border channel target whisper tell tt",
        onReset = ResetAll,
    })
    registered = EUI._modules and EUI._modules[ADDON_NAME] ~= nil or false
    return registered
end

if not RegisterOptions() then
    -- Defensive fallback for an unusual load order.  Dependencies normally
    -- guarantee RegisterModule already exists before this file runs.
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("ADDON_LOADED")
    loader:SetScript("OnEvent", function(self, _, addonName)
        if addonName == "EllesmereUI" and RegisterOptions() then
            self:UnregisterAllEvents()
        end
    end)
    if EUI.RegisterOnShow then EUI:RegisterOnShow(RegisterOptions) end
end
