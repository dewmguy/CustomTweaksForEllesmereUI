-------------------------------------------------------------------------------
-- Durable replacement for Forever Essentials' Loot Feed session summary.
--
-- The native tracker keeps its counters in file-local memory, so /reload and
-- relog start it over.  This module owns a per-character cache in the Custom
-- Tweaks SavedVariables, hides the native pinned summary, and draws a custom
-- summary in the same reserved slot.  Ellesmere still owns the feed, settings,
-- placement, fonts, textures, and surrounding layout.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not (EUI and EUI.IS_FOREVER) then return end

local MONEY_ICON = "Interface\\Icons\\INV_Misc_Coin_02"
local XP_ICON = "Interface\\Icons\\XP_Icon"
local RATE_FLOOR = 60
local RECENT_RATE_WINDOW = 30 * 60
local RECENT_RATE_HALF_LIFE = 15 * 60
local RECENT_RATE_BUCKET = 60
local RECENT_RATE_DECAY = math.log(2) / RECENT_RATE_HALF_LIFE
local COMMIT_INTERVAL = 60
local COPPER_PER_GOLD = 10000
local MOUNT_TRAINING_COST = 100 * COPPER_PER_GOLD
local MOUNT_ITEM_COST = 20 * COPPER_PER_GOLD
local MOUNT_BASE_COST = MOUNT_TRAINING_COST + MOUNT_ITEM_COST
local EPIC_MOUNT_TRAINING_COST = 1000 * COPPER_PER_GOLD
local EPIC_MOUNT_ITEM_COST = 200 * COPPER_PER_GOLD
local EPIC_MOUNT_BASE_COST = EPIC_MOUNT_TRAINING_COST + EPIC_MOUNT_ITEM_COST

-- Total experience earned on reaching each level. Forever uses the original
-- 1-60 curve; keeping the cumulative table makes milestone ETAs exact from
-- any current level while UnitXP supplies progress inside that level.
local XP_TOTAL_AT_LEVEL = {
    0, 400, 1300, 2700, 4800, 7600, 11200, 15700, 21100, 27600,
    35200, 44000, 54100, 65500, 78400, 92800, 108800, 126500, 145900, 167200,
    190400, 215600, 242900, 272300, 304000, 338000, 374400, 413300, 454700, 499000,
    546400, 597200, 651700, 710300, 773100, 840200, 911800, 987900, 1068700, 1154400,
    1245100, 1340900, 1441900, 1548200, 1660000, 1777500, 1900700, 2029800, 2164900, 2306100,
    2453600, 2607500, 2767900, 2935000, 3108900, 3289700, 3477600, 3672600, 3874900, 4084700,
}

-- The racial capital faction controls the WoW Forever riding discount.
local HOME_FACTION_BY_RACE = {
    Human = 72,       -- Stormwind
    Dwarf = 47,       -- Ironforge
    NightElf = 69,    -- Darnassus
    Gnome = 54,       -- Gnomeregan Exiles
    Orc = 76,         -- Orgrimmar
    Scourge = 68,     -- Undercity
    Tauren = 81,      -- Thunder Bluff
    Troll = 530,      -- Darkspear Trolls
}

local nativeLoot
local anchor
local nativeSummary
local summary
local tracking = false
local runningSince
local state
local stateKey
local lastMoney
local lastXP, lastMaxXP, lastLevel
local lastCommit = 0
local hooksInstalled = false
local updateTicker
local heightTicker
local heightAdjustmentGeneration = 0
local desiredFeedEdge
local desiredFeedGrow
local CaptureDesiredFeedEdge
local ApplyAdaptiveFeedHeight
local KeepSummaryAttached
local questCfgNative
local questHeightCap
local backgroundTextures
local playedTotal
local playedSnapshotAt
local playedRequestAt = -math.huge
local playedRequestPending = false
local playedMuteGeneration = 0
local mutedPlayedFrames = {}

local function Plain(value, kind)
    if not (_G.issecretvalue and issecretvalue(value)) and type(value) == kind then
        return value
    end
end

local function RestorePlayedChatFrames()
    local frames = {}
    for frame in pairs(mutedPlayedFrames) do
        frames[#frames + 1] = frame
    end
    for i = 1, #frames do
        local frame = frames[i]
        pcall(frame.RegisterEvent, frame, "TIME_PLAYED_MSG")
        mutedPlayedFrames[frame] = nil
    end
end

local function MutePlayedChatFrames()
    RestorePlayedChatFrames()
    local names = _G.CHAT_FRAMES
    if type(names) ~= "table" then return end
    for i = 1, #names do
        local frame = _G[names[i]]
        if frame and frame.IsEventRegistered and frame.UnregisterEvent then
            local ok, registered = pcall(frame.IsEventRegistered, frame, "TIME_PLAYED_MSG")
            if ok and Plain(registered, "boolean") == true then
                local removed = pcall(frame.UnregisterEvent, frame, "TIME_PLAYED_MSG")
                if removed then mutedPlayedFrames[frame] = true end
            end
        end
    end
end

local function RequestPlayedSnapshot()
    if ns.Get("lootRatesUsePlayedTime") ~= true
        or type(RequestTimePlayed) ~= "function" then return end
    if type(playedTotal) == "number" and type(playedSnapshotAt) == "number" then return end
    local now = GetTime()
    if playedRequestPending and now - playedRequestAt < 10 then return end

    playedRequestPending = true
    playedRequestAt = now
    playedMuteGeneration = playedMuteGeneration + 1
    local generation = playedMuteGeneration
    MutePlayedChatFrames()
    local ok = pcall(RequestTimePlayed)
    if not ok then
        playedRequestPending = false
        RestorePlayedChatFrames()
        return
    end
    C_Timer.After(5, function()
        if playedRequestPending and playedMuteGeneration == generation then
            playedRequestPending = false
            RestorePlayedChatFrames()
        end
    end)
end

local function CharacterPlayedTime()
    if type(playedTotal) ~= "number" or type(playedSnapshotAt) ~= "number" then
        RequestPlayedSnapshot()
        return nil
    end
    return math.max(0, playedTotal + (GetTime() - playedSnapshotAt))
end

local function CharacterTotalXP(level, currentXP)
    if type(level) ~= "number" or type(currentXP) ~= "number" then return nil end
    local base = XP_TOTAL_AT_LEVEL[math.max(1, math.min(#XP_TOTAL_AT_LEVEL, level))]
    if type(base) ~= "number" then return nil end
    return math.max(0, base + currentXP)
end

local function RawDB()
    local db = _G.EllesmereUICustomTweaksDB
    if type(db) ~= "table" then
        db = {}
        _G.EllesmereUICustomTweaksDB = db
    end
    return db
end

local function CharacterKey()
    local name, realm
    if UnitFullName then name, realm = UnitFullName("player") end
    if not name then name = UnitName and UnitName("player") end
    if not name or (_G.issecretvalue and issecretvalue(name)) then return stateKey end
    if not realm or realm == "" then realm = GetRealmName and GetRealmName() or "?" end
    return tostring(name or "?") .. "-" .. tostring(realm)
end

local function LegacyCharacterKey()
    local guid = UnitGUID and UnitGUID("player")
    if guid and not (_G.issecretvalue and issecretvalue(guid)) then return guid end
end

local function EmptyState()
    return {
        coin = 0,
        items = 0,
        spent = 0,
        xp = 0,
        elapsed = 0,
        rateBuckets = {},
        rateHistoryStart = 0,
        started = false,
        lastSeen = time and time() or 0,
    }
end

local function NormalizeState(saved)
    if type(saved) ~= "table" then return EmptyState() end
    saved.coin = math.max(0, tonumber(saved.coin) or 0)
    saved.items = math.max(0, tonumber(saved.items) or 0)
    saved.spent = math.max(0, tonumber(saved.spent) or 0)
    saved.xp = math.max(0, tonumber(saved.xp) or 0)
    saved.elapsed = math.max(0, tonumber(saved.elapsed) or 0)
    saved.rateBuckets = type(saved.rateBuckets) == "table" and saved.rateBuckets or {}
    saved.rateHistoryStart = math.max(0, math.min(saved.elapsed,
        tonumber(saved.rateHistoryStart) or saved.elapsed))
    for minute, bucket in pairs(saved.rateBuckets) do
        if type(minute) ~= "number" or type(bucket) ~= "table" then
            saved.rateBuckets[minute] = nil
        else
            bucket.gold = math.max(0, tonumber(bucket.gold) or 0)
            bucket.xp = math.max(0, tonumber(bucket.xp) or 0)
        end
    end
    saved.started = saved.started == true
    saved.lastSeen = tonumber(saved.lastSeen) or 0
    return saved
end

local function SessionState()
    local key = CharacterKey()
    if not key then
        state = state or EmptyState()
        return state
    end
    if state and stateKey == key then return state end

    local db = RawDB()
    db.lootSessions = type(db.lootSessions) == "table" and db.lootSessions or {}
    local saved = db.lootSessions[key]
    local legacyKey = LegacyCharacterKey()
    if type(saved) ~= "table" and legacyKey and legacyKey ~= key then
        saved = db.lootSessions[legacyKey]
    end
    saved = NormalizeState(saved)
    db.lootSessions[key] = saved
    -- Retain the GUID alias as a redundant copy and as a downgrade path for
    -- versions that predate the stable name-realm key.
    if legacyKey and legacyKey ~= key then db.lootSessions[legacyKey] = saved end
    state, stateKey = saved, key
    return saved
end

local function CommitElapsed(stop)
    local s = SessionState()
    if runningSince and s.started then
        local now = GetTime()
        s.elapsed = s.elapsed + math.max(0, now - runningSince)
        runningSince = stop and nil or now
    elseif stop then
        runningSince = nil
    end
    if s.started then s.lastSeen = time and time() or s.lastSeen end
    lastCommit = GetTime()
end

local function Elapsed()
    local s = SessionState()
    local live = runningSince and math.max(0, GetTime() - runningSince) or 0
    return s.elapsed + live
end

local function BeginSession()
    local s = SessionState()
    if not s.started then
        s.started = true
        s.elapsed = 0
        s.lastSeen = time and time() or 0
    end
    runningSince = runningSince or GetTime()
    return s
end

local function AddRateGain(s, kind, amount)
    local field
    if kind == "coin" or kind == "items" then
        field = "gold"
    elseif kind == "xp" then
        field = "xp"
    else
        return
    end

    local elapsed = Elapsed()
    local minute = math.floor(elapsed / RECENT_RATE_BUCKET)
    s.rateBuckets = type(s.rateBuckets) == "table" and s.rateBuckets or {}
    local bucket = s.rateBuckets[minute]
    if type(bucket) ~= "table" then
        bucket = { gold = 0, xp = 0 }
        s.rateBuckets[minute] = bucket
    end
    bucket[field] = (tonumber(bucket[field]) or 0) + amount

    -- Retain only the buckets that can overlap the current 30-minute window.
    local oldest = math.floor(math.max(0, elapsed - RECENT_RATE_WINDOW)
        / RECENT_RATE_BUCKET)
    for index in pairs(s.rateBuckets) do
        if type(index) ~= "number" or index < oldest then
            s.rateBuckets[index] = nil
        end
    end
end

local function Add(kind, amount)
    amount = tonumber(amount)
    if not amount or amount <= 0 then return end
    local s = BeginSession()
    s[kind] = (tonumber(s[kind]) or 0) + amount
    AddRateGain(s, kind, amount)
    s.lastSeen = time and time() or s.lastSeen
end

local function RecentWeightedRate(s, field, elapsed)
    local historyStart = math.max(0, math.min(elapsed,
        tonumber(s.rateHistoryStart) or elapsed))
    local sampleSeconds = math.min(RECENT_RATE_WINDOW, elapsed - historyStart)
    if sampleSeconds <= 0 then return nil, 0 end

    local windowStart = elapsed - sampleSeconds
    local weightedAmount = 0
    local buckets = type(s.rateBuckets) == "table" and s.rateBuckets or {}
    for minute, bucket in pairs(buckets) do
        if type(minute) == "number" and type(bucket) == "table" then
            local bucketStart = minute * RECENT_RATE_BUCKET
            local bucketEnd = bucketStart + RECENT_RATE_BUCKET
            local overlapStart = math.max(windowStart, bucketStart)
            local overlapEnd = math.min(elapsed, bucketEnd)
            if overlapEnd > overlapStart then
                -- Minute buckets keep SavedVariables compact. Their midpoint is
                -- a sufficiently precise timestamp for a 30-minute forecast.
                local midpoint = (overlapStart + overlapEnd) / 2
                local weight = math.exp(-RECENT_RATE_DECAY * (elapsed - midpoint))
                weightedAmount = weightedAmount
                    + math.max(0, tonumber(bucket[field]) or 0) * weight
            end
        end
    end

    -- Integral of the exponential weighting curve across the observed active
    -- play time. Offline time never enters elapsed, so it cannot depress the
    -- forecast or evict useful recent buckets.
    local weightedSeconds = (1 - math.exp(-RECENT_RATE_DECAY * sampleSeconds))
        / RECENT_RATE_DECAY
    if weightedSeconds <= 0 then return nil, sampleSeconds end
    return weightedAmount / weightedSeconds, sampleSeconds
end

local function AdaptiveRate(s, field, amount, elapsed)
    local sessionRate = amount / math.max(elapsed, RATE_FLOOR)
    local recentRate, sampleSeconds = RecentWeightedRate(s, field, elapsed)
    if not recentRate then return sessionRate end

    -- Existing characters begin with only cumulative session totals. Blend the
    -- new estimate in while its 30-minute history fills instead of abruptly
    -- replacing a stable session average with a nearly empty sample.
    local blend = math.min(1, sampleSeconds / RECENT_RATE_WINDOW)
    return sessionRate + (recentRate - sessionRate) * blend
end

local function NativeLoot()
    local loot = EUI._LootFeed
    if type(loot) == "table" and type(loot.Get) == "function" then
        nativeLoot = loot
    end
    return nativeLoot
end

local function ApplyFeedDisplayDuration()
    local loot = NativeLoot()
    if not loot or type(loot.Cfg) ~= "function" then return end
    local cfg = loot.Cfg()
    if type(cfg) ~= "table" then return end
    local seconds = math.max(1, math.min(30,
        math.floor((tonumber(ns.Get("lootFeedDisplaySeconds")) or 10) + 0.5)))
    if cfg.duration == seconds then return end
    cfg.duration = seconds
    -- Restyle existing rows so their native wait-then-fade animation adopts
    -- the new delay. New rows read the same native setting when they are made.
    if type(loot.ApplyStyle) == "function" then loot.ApplyStyle() end
end

local function NativeTrackerEnabled()
    local loot = NativeLoot()
    return loot and loot.Get("enabled") == true and loot.Get("tracker") == true
end

local function TrackerEnabled()
    return ns.Get("durableLootSession") == true and NativeTrackerEnabled()
end

local function SummaryExtraHeight(loot)
    if not loot then return 0 end
    local fontSize = tonumber(loot.Get("textSize")) or 11
    local etaFontSize = math.max(8, fontSize - 2)
    return etaFontSize + 4
end

local function SetBaselines()
    lastMoney = Plain(GetMoney and GetMoney(), "number")
    lastXP = Plain(UnitXP and UnitXP("player"), "number")
    lastMaxXP = Plain(UnitXPMax and UnitXPMax("player"), "number")
    lastLevel = Plain(UnitLevel and UnitLevel("player"), "number")
end

local function SyncTracking()
    local wanted = TrackerEnabled()
    if wanted == tracking then return end
    tracking = wanted
    if tracking then
        local s = SessionState()
        if s.started then runningSince = GetTime() end
        SetBaselines()
    else
        CommitElapsed(true)
        lastMoney, lastXP, lastMaxXP, lastLevel = nil, nil, nil, nil
    end
end

local compiled = {}
local function Compile(formatString, anchored)
    local parts, index, first = {}, 1, nil
    while true do
        local startAt, endAt, position, kind = formatString:find("%%(%d?)%$?([sd])", index)
        parts[#parts + 1] = (formatString:sub(index, startAt and startAt - 1)
            :gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"))
        if not startAt then break end
        first = first or tonumber(position)
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        index = endAt + 1
    end
    return { pattern = (anchored and "^" or "") .. table.concat(parts)
        .. (anchored and "$" or ""), swap = first == 2 }
end

local function Match(globalKey, text, loose)
    local entry = compiled[globalKey]
    if entry == nil then
        local formatString = _G[globalKey]
        entry = type(formatString) == "string" and formatString ~= ""
            and Compile(formatString, not loose) or false
        compiled[globalKey] = entry
    end
    if not entry then return end
    local first, second = text:match(entry.pattern)
    if entry.swap then return second, first end
    return first, second
end

local function TrackMoneyGain(text)
    local copper = 0
    for globalKey, multiplier in pairs({ GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }) do
        local amount = Match(globalKey, text, true)
        if amount then copper = copper + (tonumber(amount) or 0) * multiplier end
    end
    if copper > 0 then Add("coin", copper) end
end

local function AuctionPrice(link)
    local module = EUI._ModuleNS and EUI._ModuleNS["EllesmereUIForeverEssentials"]
    if module and type(module.AuctionPrice) == "function" then
        return module.AuctionPrice(link)
    end
    local api = _G.Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemLink then
        local ok, price = pcall(api.GetAuctionPriceByItemLink, "EllesmereUI", link)
        if ok and type(price) == "number" and price > 0 then return price end
    end
end

local function ItemValue(link, sellPrice, bindType)
    if Enum and Enum.ItemBind and bindType == Enum.ItemBind.Quest then return 0 end
    if Enum and Enum.ItemBind and bindType == Enum.ItemBind.OnAcquire then return sellPrice or 0 end
    local loot = NativeLoot()
    return loot and loot.Get("auctionPrices") and AuctionPrice(link) or sellPrice or 0
end

local function CountItem(link, count, retried)
    local name, _, _, _, _, _, _, _, _, _, sellPrice, _, _, bindType = C_Item.GetItemInfo(link)
    if not name then
        if not retried and Item and Item.CreateFromItemLink then
            Item:CreateFromItemLink(link):ContinueOnItemLoad(function()
                if tracking then CountItem(link, count, true) end
            end)
        end
        return
    end
    Add("items", ItemValue(link, sellPrice, bindType) * count)
end

local ITEM_KEYS = {
    { "LOOT_ITEM_SELF_MULTIPLE", true }, { "LOOT_ITEM_SELF", true },
    { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", false }, { "LOOT_ITEM_PUSHED_SELF", false },
    { "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE", true }, { "LOOT_ITEM_BONUS_ROLL_SELF", true },
    { "LOOT_ITEM_CREATED_SELF_MULTIPLE", false }, { "LOOT_ITEM_CREATED_SELF", false },
}

local function TrackLoot(text)
    for i = 1, #ITEM_KEYS do
        local itemText, count = Match(ITEM_KEYS[i][1], text)
        if itemText then
            if ITEM_KEYS[i][2] then
                local link = itemText:find("|Hitem:", 1, true) and itemText or nil
                if not link then
                    local name = itemText:match("^%[(.-)%]$")
                    local itemID = name and C_Item.GetItemInfoInstant(name)
                    if itemID then link = "item:" .. itemID end
                end
                if link then CountItem(link, tonumber(count) or 1) end
            end
            return
        end
    end
end

local function TrackWallet()
    local current = Plain(GetMoney and GetMoney(), "number")
    if not current then return end
    if lastMoney and current < lastMoney then Add("spent", lastMoney - current) end
    lastMoney = current
end

local function TrackExperience()
    local current = Plain(UnitXP and UnitXP("player"), "number")
    local maximum = Plain(UnitXPMax and UnitXPMax("player"), "number")
    local level = Plain(UnitLevel and UnitLevel("player"), "number")
    if current == nil or maximum == nil or level == nil then return end

    local gained = 0
    if lastXP ~= nil and lastLevel ~= nil then
        if level == lastLevel then
            if current < lastXP then return end
            gained = current - lastXP
        elseif level > lastLevel then
            gained = math.max(0, (lastMaxXP or lastXP) - lastXP) + current
        end
    end
    lastXP, lastMaxXP, lastLevel = current, maximum, level
    if gained > 0 then Add("xp", gained) end
end

local function Money(copper)
    return C_CurrencyInfo.GetCoinTextureString(math.max(0, math.floor(copper)), 12)
end

local function SessionMoney(copper)
    if copper < 0 then return "|cffff4040-" .. Money(-copper) .. "|r" end
    return Money(copper)
end

local function XP(amount)
    return BreakUpLargeNumbers(math.floor(math.max(0, amount))) .. " XP"
end

local function Duration(seconds)
    local minutes = math.ceil(math.max(0, seconds) / 60)
    if minutes < 60 then return string.format(EUI.L("%dm"), minutes) end
    return string.format(EUI.L("%dh %dm"), math.floor(minutes / 60), minutes % 60)
end

local function EstimatedDuration(remaining, perSecond)
    remaining = tonumber(remaining)
    perSecond = tonumber(perSecond)
    if not remaining or not perSecond or remaining <= 0 or perSecond <= 0 then
        return "--"
    end
    local seconds = remaining / perSecond
    if seconds ~= seconds or seconds == math.huge then return "--" end
    return Duration(seconds)
end

local function HomeFactionDiscountRate()
    local _, race = UnitRace and UnitRace("player")
    if _G.issecretvalue and issecretvalue(race) then race = nil end
    local factionID = race and HOME_FACTION_BY_RACE[race]
    if not factionID then
        factionID = UnitFactionGroup and UnitFactionGroup("player") == "Horde" and 76 or 72
    end

    local faction = C_Reputation and C_Reputation.GetFactionDataByID
        and C_Reputation.GetFactionDataByID(factionID)
    local reaction = faction and Plain(faction.reaction, "number")
    if not reaction and GetFactionInfoByID then
        reaction = Plain(select(3, GetFactionInfoByID(factionID)), "number")
    end

    -- Reputation reactions: 4 Neutral, 5 Friendly, 6 Honored, 7 Revered,
    -- 8 Exalted. Vendors discount another 5% at each positive standing.
    if not reaction or reaction <= 4 then return 0 end
    return math.min(0.20, (reaction - 4) * 0.05)
end

local function MountCost(epic)
    -- The level 40 class quests grant both the mount and Apprentice Riding.
    -- A zero target stays complete even when the player spends gold.
    if not epic then
        local class = Plain(EUI._playerClass, "string")
        if not class and UnitClass then
            local _, token = UnitClass("player")
            class = Plain(token, "string")
        end
        if class == "PALADIN" or class == "WARLOCK" then return 0 end
    end

    -- Apply the racial capital discount to both training and the mount.
    local base = epic and EPIC_MOUNT_BASE_COST or MOUNT_BASE_COST
    return math.floor(base * (1 - HomeFactionDiscountRate()) + 0.5)
end

local function GoalEnabled(setting, key)
    local selected = ns.Get(setting)
    return type(selected) == "table" and selected[key] == true
end

local function WholeGold(copper)
    return BreakUpLargeNumbers(math.floor(copper / COPPER_PER_GOLD)) .. "g"
end

local function GoalText(label, remaining, perSecond)
    return EUI.Lf("%s: %s", label, EstimatedDuration(remaining, perSecond))
end

local function SoonestGoldGoal(wallet, perSecond)
    local bestLabel, bestRemaining, selected
    local function Consider(enabled, label, target)
        if not enabled then return end
        selected = true
        local remaining = target - wallet
        if remaining <= 0 then return end
        if not bestRemaining or remaining < bestRemaining then
            bestLabel, bestRemaining = label, remaining
        end
    end
    local function NextMultiple(stepGold)
        local step = stepGold * COPPER_PER_GOLD
        return (math.floor(wallet / step) + 1) * step
    end

    local target = NextMultiple(10)
    Consider(GoalEnabled("goldSessionGoals", "next10"),
        EUI.Lf("To %s", WholeGold(target)), target)
    target = NextMultiple(100)
    Consider(GoalEnabled("goldSessionGoals", "next100"),
        EUI.Lf("To %s", WholeGold(target)), target)
    target = NextMultiple(1000)
    Consider(GoalEnabled("goldSessionGoals", "next1000"),
        EUI.Lf("To %s", WholeGold(target)), target)

    target = MountCost(false)
    Consider(GoalEnabled("goldSessionGoals", "normalMount"),
        EUI.Lf("Mount %s", WholeGold(target)), target)
    target = MountCost(true)
    Consider(GoalEnabled("goldSessionGoals", "epicMount"),
        EUI.Lf("Epic mount %s", WholeGold(target)), target)

    if bestRemaining then return GoalText(bestLabel, bestRemaining, perSecond) end
    return selected and EUI.L("Selected goals complete") or EUI.L("No goal selected")
end

local function SoonestXPGoal(currentLevel, currentXP, maximumXP, perSecond)
    local bestLabel, bestRemaining, selected
    local function Consider(enabled, label, remaining)
        if not enabled then return end
        selected = true
        if not remaining or remaining <= 0 then return end
        if not bestRemaining or remaining < bestRemaining then
            bestLabel, bestRemaining = label, remaining
        end
    end

    if currentLevel and currentXP and maximumXP and currentLevel < 60 then
        Consider(GoalEnabled("xpSessionGoals", "nextLevel"),
            EUI.Lf("Level %d", currentLevel + 1), maximumXP - currentXP)
    elseif GoalEnabled("xpSessionGoals", "nextLevel") then
        selected = true
    end

    if currentLevel and currentXP and XP_TOTAL_AT_LEVEL[currentLevel] then
        local earned = XP_TOTAL_AT_LEVEL[currentLevel] + currentXP
        for _, targetLevel in ipairs({ 30, 40, 50, 60 }) do
            local key = "level" .. targetLevel
            Consider(GoalEnabled("xpSessionGoals", key),
                EUI.Lf("Level %d", targetLevel),
                XP_TOTAL_AT_LEVEL[targetLevel] - earned)
        end
    else
        for _, targetLevel in ipairs({ 30, 40, 50, 60 }) do
            if GoalEnabled("xpSessionGoals", "level" .. targetLevel) then selected = true end
        end
    end

    if bestRemaining then return GoalText(bestLabel, bestRemaining, perSecond) end
    return selected and EUI.L("Selected goals complete") or EUI.L("No goal selected")
end

local function InstallUnlockFootprint(element)
    if not element or element._customTweaksLootFootprint then return end
    element._customTweaksLootFootprint = true

    local nativeBottomExtra = element.getBottomExtra
    local nativeInsets = element.getInsets
    local nativeSavePosition = element.savePosition
    local nativeSetWidth = element.setWidth
    -- A height-only change to the Quest Tracker also propagates width matches.
    -- The native width setter restyles every row and resets the feed to Max
    -- Rows, even when its width is unchanged. Skip only redundant live matches.
    if nativeSetWidth then
        element.setWidth = function(key, width, ...)
            if not (width and EUI._propagatingMatch and not EUI._unlockActive
                and ns.Get("lootFeedAdaptiveHeight") == true) then
                return nativeSetWidth(key, width, ...)
            end
            local loot = NativeLoot()
            local frame = element.getFrame(key)
            if not (loot and frame) then return nativeSetWidth(key, width, ...) end
            local wanted = math.max(150, EUI.PP.Snap(width))
            if math.abs(loot.Get("width") - wanted) < 0.01
                and math.abs(frame:GetWidth() - wanted) < 0.01 then return end

            -- Restore the pre-restyle height before measuring the fixed edge.
            -- The new width may also change the number of icon tray lines.
            local height = frame:GetHeight()
            nativeSetWidth(key, width, ...)
            if height > 0 and frame:GetHeight() ~= height then frame:SetHeight(height) end
            ApplyAdaptiveFeedHeight()
            if summary and TrackerEnabled() then KeepSummaryAttached(frame, loot) end
        end
    end

    -- The native unlock box includes the ordinary pinned-summary row, but our
    -- third goal/ETA line extends beyond that row. Report the extension through
    -- EllesmereUI's published below-frame geometry when the feed grows up.
    element.getBottomExtra = function(key)
        local extra = nativeBottomExtra and tonumber(nativeBottomExtra(key)) or 0
        local loot = NativeLoot()
        if TrackerEnabled() and loot and loot.Get("grow") == "UP" then
            extra = extra + SummaryExtraHeight(loot)
        end
        return extra
    end

    -- A downward-growing feed puts the same extension above its native frame.
    -- A negative top inset expands the mover upward while preserving the live
    -- anchor's position, which is the companion to getBottomExtra above.
    element.getInsets = function(key)
        local left, right, top, bottom
        if nativeInsets then left, right, top, bottom = nativeInsets(key) end
        left, right = tonumber(left) or 0, tonumber(right) or 0
        top, bottom = tonumber(top) or 0, tonumber(bottom) or 0
        local loot = NativeLoot()
        if TrackerEnabled() and loot and loot.Get("grow") ~= "UP" then
            top = top - SummaryExtraHeight(loot)
        end
        return left, right, top, bottom
    end

    -- Save & Exit is the authoritative moment for the user's chosen visual
    -- edge. The live frame later changes height, so remember the full mover's
    -- edge before adaptive sizing can make the frame's stored centre misleading.
    if nativeSavePosition then
        element.savePosition = function(...)
            nativeSavePosition(...)
            local loot = NativeLoot()
            local ok, frame = pcall(element.getFrame)
            if ok and frame and loot and CaptureDesiredFeedEdge then
                CaptureDesiredFeedEdge(frame, loot)
            end
        end
    end
end

local footprintSignature
local function RefreshUnlockFootprint(loot)
    local active = TrackerEnabled()
    local grow = loot and loot.Get("grow") or "UP"
    local extra = active and SummaryExtraHeight(loot) or 0
    local signature = tostring(active) .. ":" .. tostring(grow) .. ":" .. tostring(extra)
    if signature == footprintSignature then return end
    footprintSignature = signature
    if EUI._unlockActive and type(EUI.NotifyElementResized) == "function" then
        EUI.NotifyElementResized("EUI_LootFeed")
    end
end

local function FindAnchor()
    local elements = EUI._unlockRegisteredElements
    local element = elements and elements.EUI_LootFeed
    if element and type(element.getFrame) == "function" then
        InstallUnlockFootprint(element)
        local ok, frame = pcall(element.getFrame)
        if ok and frame then anchor = frame end
    end
    return anchor
end

local function SuppressNativeReset(row)
    local reset = row and row.reset
    if not reset then return end
    if not reset._customTweaksHiddenHook then
        reset._customTweaksHiddenHook = true
        hooksecurefunc(reset, "Show", function(self) self:Hide() end)
    end
    reset:Hide()
    -- Let the native total use the space that the removed button reserved.
    if row.sub and not row._customTweaksResetSpaceRemoved then
        row._customTweaksResetSpaceRemoved = true
        row.sub:ClearAllPoints()
        row.sub:SetPoint("TOPLEFT", row.icon, "RIGHT", 6, -1)
        row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    end
end

local function FindNativeSummary(parent)
    if nativeSummary and nativeSummary:GetParent() == parent then
        SuppressNativeReset(nativeSummary)
        return nativeSummary
    end
    local children = { parent:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        local oldSummary = child.pinned and child.xpSub and child.summaryDivider
        local currentSummary = child.pinned and child.reset and child.data
            and child.data.icon == MONEY_ICON
        if oldSummary or currentSummary then
            nativeSummary = child
            SuppressNativeReset(child)
            if not child._customTweaksDurableHook then
                child._customTweaksDurableHook = true
                hooksecurefunc(child, "Show", function(self)
                    if ns.Get("durableLootSession") == true then self:Hide() end
                end)
            end
            return child
        end
    end
end

local function Text(parent, justify)
    local fontString = parent:CreateFontString(nil, "OVERLAY")
    fontString:SetJustifyH(justify or "LEFT")
    fontString:SetWordWrap(false)
    return fontString
end

local function EnsureSummary(parent)
    if summary then return summary end

    -- Keep the replacement summary out of the native feed's visibility tree.
    -- The native feed briefly changes its own presentation while rows enter or
    -- leave; a UIParent child can still follow its geometry without inheriting
    -- those transient hide/alpha states.
    summary = CreateFrame("Frame", nil, UIParent)
    summary:SetFrameLevel(parent:GetFrameLevel() + 5)
    summary:EnableMouse(false)
    summary.bg = summary:CreateTexture(nil, "BACKGROUND")
    summary.bg:SetAllPoints()
    summary.bar = summary:CreateTexture(nil, "ARTWORK")
    summary.bar:SetPoint("TOPLEFT")
    summary.bar:SetPoint("BOTTOMLEFT")
    summary.iconBg = summary:CreateTexture(nil, "ARTWORK")
    summary.icon = summary:CreateTexture(nil, "ARTWORK", nil, 1)
    summary.icon:SetTexture(MONEY_ICON)
    summary.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    summary.xpIconBg = summary:CreateTexture(nil, "ARTWORK")
    summary.xpIcon = summary:CreateTexture(nil, "ARTWORK", nil, 1)
    summary.xpIcon:SetTexture(XP_ICON)
    summary.xpIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    summary.goldRate = Text(summary)
    summary.goldTotal = Text(summary)
    summary.mountETA = Text(summary)
    summary.xpRate = Text(summary)
    summary.xpTotal = Text(summary)
    summary.xpETA = Text(summary)
    summary.divider = summary:CreateTexture(nil, "OVERLAY")
    summary.divider:SetColorTexture(1, 1, 1, 0.18)
    summary.divider:SetWidth(1)
    summary.divider:SetPoint("TOP", summary, "TOP", 0, -5)
    summary.divider:SetPoint("BOTTOM", summary, "BOTTOM", 0, 5)
    if EUI.PP and EUI.PP.CreateBorder then
        EUI.PP.CreateBorder(summary, 0, 0, 0, 1, 1, "OVERLAY", 2)
    end
    summary:SetScript("OnHide", function(self)
        if self._customTweaksAllowHide or not TrackerEnabled() then return end
        -- If another layout pass hides the replacement, restore it on the next
        -- frame instead of waiting for the five-second data repaint.
        C_Timer.After(0, function()
            if self ~= summary or not TrackerEnabled() or not KeepSummaryAttached then return end
            local owner = FindAnchor()
            local loot = NativeLoot()
            if owner and loot then KeepSummaryAttached(owner, loot) end
        end)
    end)
    return summary
end

local gradientFrom = CreateColor(0, 0, 0, 0)
local gradientTo = CreateColor(0, 0, 0, 0)

local function SetBackground(texture, loot, fade)
    if ns.Get("lootSummarySolidBackground") == true then
        local color = ns.Get("lootSummaryBackgroundColor")
            or ns.DEFAULTS.lootSummaryBackgroundColor
        texture:SetColorTexture(color.r or 0, color.g or 0, color.b or 0,
            color.a == nil and 1 or color.a)
        return
    end

    local key = loot.Get("bgTexture")
    if key == "none" then
        texture:SetColorTexture(1, 1, 1, 1)
    else
        backgroundTextures = backgroundTextures or EUI.BuildBarTextureTables()
        texture:SetTexture(EUI.ResolveTexturePath(backgroundTextures, key,
            "Interface\\Buttons\\WHITE8X8"))
        texture:SetVertexColor(1, 1, 1, 1)
    end
    local r, g, b, a = loot.Get("bgR"), loot.Get("bgG"), loot.Get("bgB"), loot.Get("bgA")
    gradientFrom:SetRGBA(r, g, b, a)
    gradientTo:SetRGBA(r, g, b, fade and 0 or a)
    texture:SetGradient("HORIZONTAL", gradientFrom, gradientTo)
end

local function PositionSummary(row, parent, loot)
    local up = loot.Get("grow") == "UP"
    local extra = SummaryExtraHeight(loot)
    local point = up and "BOTTOMLEFT" or "TOPLEFT"
    local relative, x, y = parent, 0, up and -extra or extra

    -- The two TOP-to-BOTTOM links snap their centres to pixels independently.
    -- When the tracker fills the available space, keep the last pixel fixed.
    -- A shorter tracker, a moved feed or Unlock Mode follows the feed normally.
    if up and questHeightCap and not EUI._unlockActive then
        local bottom = Plain(parent:GetBottom(), "number")
        local left = Plain(parent:GetLeft(), "number")
        local gap = bottom and bottom - extra - (UIParent:GetBottom() or 0)
        if left and gap and math.abs(gap) <= 2 * (EUI.PP.mult or 1) then
            relative, x, y = UIParent, left - (UIParent:GetLeft() or 0), 0
        end
    end

    local p, rel, rp, dx, dy = row:GetPoint(1)
    if p == point and rel == relative and rp == point
        and math.abs(dx - x) < 0.01 and math.abs(dy - y) < 0.01 then return end
    row:ClearAllPoints()
    row:SetPoint(point, relative, point, x, y)
end

local function ApplySummaryStyle(row, parent, loot)
    local width = loot.Get("width")
    local height = loot.Get("rowHeight")
    local fontSize = loot.Get("textSize")
    local etaFontSize = math.max(8, fontSize - 2)
    local extraHeight = SummaryExtraHeight(loot)
    local summaryHeight = height + extraHeight
    local style = loot.Get("style")
    if style == "TRAY" then style = "BAR" end
    local barStyle, toast = style == "BAR", style == "TOAST"
    local barWidth = loot.Get("barWidth")

    row:SetSize(width, summaryHeight)
    PositionSummary(row, parent, loot)

    local iconSize, iconLeft, iconTopInset
    row.icon:ClearAllPoints()
    row.xpIcon:ClearAllPoints()
    if barStyle then
        row.bar:SetWidth(math.max(barWidth, 1))
        row.bar:SetShown(barWidth > 0)
        iconSize = height - 8
        iconLeft = barWidth > 0 and barWidth + 5 or 4
        iconTopInset = 4
    elseif toast then
        row.bar:Hide()
        iconSize = height - 10
        iconLeft = 6
        iconTopInset = 5
    else
        row.bar:Hide()
        iconSize = height
        iconLeft = 0
        iconTopInset = 0
    end
    row.icon:SetSize(iconSize, iconSize)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", iconLeft, -iconTopInset)
    row.xpIcon:SetSize(iconSize, iconSize)
    row.xpIcon:SetPoint("TOPLEFT", row, "TOPLEFT", width / 2 + 8, -iconTopInset)

    local accent = EUI.ELLESMERE_GREEN
    row.bar:SetColorTexture(accent and accent.r or 0.05, accent and accent.g or 0.82,
        accent and accent.b or 0.62, 1)
    SetBackground(row.bg, loot, barStyle)
    row.iconBg:ClearAllPoints()
    row.iconBg:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -1, 1)
    row.iconBg:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 1, -1)
    row.iconBg:SetColorTexture(0, 0, 0, 1)
    row.iconBg:SetShown(barStyle or toast)
    row.xpIconBg:ClearAllPoints()
    row.xpIconBg:SetPoint("TOPLEFT", row.xpIcon, "TOPLEFT", -1, 1)
    row.xpIconBg:SetPoint("BOTTOMRIGHT", row.xpIcon, "BOTTOMRIGHT", 1, -1)
    row.xpIconBg:SetColorTexture(0, 0, 0, 1)
    row.xpIconBg:SetShown(barStyle or toast)

    local borderSize = tonumber(loot.Get("borderSize")) or 0
    if EUI.PP and EUI.PP.UpdateBorder then
        if borderSize > 0 and not barStyle then
            local br, bg, bb = loot.Get("borderR"), loot.Get("borderG"), loot.Get("borderB")
            if toast then br, bg, bb = 0.69, 0.54, 0.23 end
            EUI.PP.UpdateBorder(row, borderSize, br, bg, bb, 1)
            EUI.PP.ShowBorder(row)
        else
            EUI.PP.HideBorder(row)
        end
    end

    for _, fontString in ipairs({ row.goldRate, row.goldTotal, row.xpRate, row.xpTotal }) do
        EUI.ApplyModuleFont(fontString, nil, fontSize, "essentials")
    end
    EUI.ApplyModuleFont(row.mountETA, nil, etaFontSize, "essentials")
    EUI.ApplyModuleFont(row.xpETA, nil, etaFontSize, "essentials")
    row.goldTotal:SetTextColor(0.7, 0.7, 0.7)
    row.xpTotal:SetTextColor(0.7, 0.7, 0.7)
    row.mountETA:SetTextColor(0.55, 0.55, 0.55)
    row.xpETA:SetTextColor(0.55, 0.55, 0.55)

    row.goldRate:ClearAllPoints()
    row.goldTotal:ClearAllPoints()
    row.mountETA:ClearAllPoints()
    row.xpRate:ClearAllPoints()
    row.xpTotal:ClearAllPoints()
    row.xpETA:ClearAllPoints()
    local goldTextLeft = iconLeft + iconSize + 6
    local xpTextLeft = width / 2 + 8 + iconSize + 6
    row.goldRate:SetPoint("TOPLEFT", row, "TOPLEFT", goldTextLeft, -3)
    row.goldRate:SetPoint("RIGHT", row.divider, "LEFT", -8, 0)
    row.goldTotal:SetPoint("LEFT", row, "LEFT", goldTextLeft, 0)
    row.goldTotal:SetPoint("RIGHT", row.divider, "LEFT", -8, 0)
    row.mountETA:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", goldTextLeft, 3)
    row.mountETA:SetPoint("RIGHT", row.divider, "LEFT", -8, 0)
    row.xpRate:SetPoint("TOPLEFT", row, "TOPLEFT", xpTextLeft, -3)
    row.xpRate:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.xpTotal:SetPoint("LEFT", row, "LEFT", xpTextLeft, 0)
    row.xpTotal:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.xpETA:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", xpTextLeft, 3)
    row.xpETA:SetPoint("RIGHT", row, "RIGHT", -6, 0)
end

KeepSummaryAttached = function(parent, loot)
    if not (parent and loot and TrackerEnabled()) then return end
    local row = EnsureSummary(parent)
    row._customTweaksAllowHide = nil
    row:SetFrameStrata(parent:GetFrameStrata())
    row:SetFrameLevel(parent:GetFrameLevel() + 5)
    ApplySummaryStyle(row, parent, loot)
    row:Show()
    return row
end

local function PaintSummary()
    SyncTracking()
    local parent = FindAnchor()
    if not parent then return end
    local native = FindNativeSummary(parent)
    local loot = NativeLoot()
    RefreshUnlockFootprint(loot)

    if not TrackerEnabled() then
        if summary then
            summary._customTweaksAllowHide = true
            summary:Hide()
        end
        if native and NativeTrackerEnabled() then native:Show() end
        return
    end

    if native then native:Hide() end
    if not loot then return end
    local row = KeepSummaryAttached(parent, loot)
    if not row then return end

    local s = SessionState()
    local elapsed = Elapsed()
    local gross = s.coin + s.items
    local net = gross - s.spent
    local wallet = Plain(GetMoney and GetMoney(), "number") or 0
    local currentXP = Plain(UnitXP and UnitXP("player"), "number")
    local maximumXP = Plain(UnitXPMax and UnitXPMax("player"), "number")
    local currentLevel = Plain(UnitLevel and UnitLevel("player"), "number")
    local goldPerSecond = AdaptiveRate(s, "gold", gross, elapsed)
    local xpPerSecond = AdaptiveRate(s, "xp", s.xp, elapsed)
    if ns.Get("lootRatesUsePlayedTime") == true then
        local played = CharacterPlayedTime()
        local lifetimeXP = CharacterTotalXP(currentLevel, currentXP)
        if played and lifetimeXP then
            local divisor = math.max(played, RATE_FLOOR)
            -- WoW exposes lifetime XP progress, but not lifetime gross coin
            -- earned. Current wallet is therefore the honest net-gold basis.
            goldPerSecond = wallet / divisor
            xpPerSecond = lifetimeXP / divisor
        end
    end
    row.goldRate:SetText(EUI.Lf("%s / hr", Money(goldPerSecond * 3600)))
    row.goldTotal:SetText(SessionMoney(net))
    row.mountETA:SetText(SoonestGoldGoal(wallet, goldPerSecond))
    row.xpRate:SetText(EUI.Lf("%s / hr", XP(xpPerSecond * 3600)))
    row.xpTotal:SetText(XP(s.xp))
    row.xpETA:SetText(SoonestXPGoal(currentLevel, currentXP, maximumXP, xpPerSecond))
end

local function VisibleLootRows(parent)
    local count = 0
    local children = { parent:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        -- Native transient rows carry both animation groups. Its pinned summary
        -- carries the same fields but marks itself pinned; our replacement
        -- summary has neither field.
        if child ~= summary and child.pinned ~= true and child.show and child.fade
            and child:IsShown() then
            count = count + 1
        end
    end
    return count
end

local function FeedHeightForRows(loot, count)
    local rowHeight = math.max(1, tonumber(loot.Get("rowHeight")) or 36)
    local spacing = math.max(0, tonumber(loot.Get("spacing")) or 2)
    local style = loot.Get("style") or "BAR"
    local tracker = loot.Get("tracker") == true
    local pin = tracker and rowHeight or 0

    count = math.max(0, math.min(math.floor(tonumber(count) or 0),
        math.max(1, math.floor(tonumber(loot.Get("maxRows")) or 1))))
    if count == 0 then return math.max(1, pin) end

    if style == "TRAY" then
        local columns = math.max(1,
            math.floor(((tonumber(loot.Get("width")) or 300) + spacing)
                / (rowHeight + spacing)))
        local lines = math.ceil(count / columns)
        local calloutGap = 6
        local pinnedSpace = tracker and (rowHeight + calloutGap) or 0
        return pinnedSpace + rowHeight + calloutGap
            + lines * (rowHeight + spacing) - spacing
    end

    local gap = spacing + (style == "TOAST" and 2 or 0)
    local pinnedSpace = tracker and (rowHeight + gap) or 0
    return pinnedSpace + count * (rowHeight + gap) - gap
end

local function VisualFeedEdge(parent, grow)
    -- Measure the native slot including the third line even when the widget
    -- itself is fixed to the screen or hidden by the mover.
    local extra = TrackerEnabled() and SummaryExtraHeight(NativeLoot()) or 0
    if grow == "UP" then
        local bottom = Plain(parent:GetBottom(), "number")
        return bottom and bottom - extra
    end
    local top = Plain(parent:GetTop(), "number")
    return top and top + extra
end

local function ClampVisualFeedEdge(edge, grow)
    if not edge then return nil end
    if grow == "UP" then
        local screenBottom = Plain(UIParent:GetBottom(), "number") or 0
        return math.max(edge, screenBottom)
    end
    local screenTop = Plain(UIParent:GetTop(), "number")
    return screenTop and math.min(edge, screenTop) or edge
end

CaptureDesiredFeedEdge = function(parent, loot)
    if not (parent and loot) then return end
    local grow = loot.Get("grow") or "UP"
    desiredFeedGrow = grow
    desiredFeedEdge = ClampVisualFeedEdge(VisualFeedEdge(parent, grow), grow)
end

local function OffsetFeedY(parent, delta)
    if not delta or math.abs(delta) <= 0.01 then return end
    local point, relative, relativePoint, x, y = parent:GetPoint(1)
    local secret = _G.issecretvalue and (issecretvalue(delta)
        or issecretvalue(x) or issecretvalue(y))
    if not point or secret then return end
    parent:ClearAllPoints()
    parent:SetPoint(point, relative or UIParent, relativePoint or point,
        x or 0, (y or 0) + delta)
end

local function AlignVisualFeedEdge(parent, grow, edge)
    local current = VisualFeedEdge(parent, grow)
    if edge and current then OffsetFeedY(parent, edge - current) end
end

local function LootAnchorInfo()
    local db = _G.EllesmereUIDB
    local anchors = db and db.unlockAnchors
    return anchors and anchors.EUI_LootFeed
end

local function LootFeedIsAnchored()
    local info = LootAnchorInfo()
    return info and info.target and true or false
end

local function LootFeedFollowsQuestTracker()
    local info = LootAnchorInfo()
    return info and info.target == "EQT_Tracker"
end

local function QuestTrackerAPI()
    local modules = EUI._ModuleNS
    local module = modules and modules.EllesmereUIQuestTracker
    return module and module.EQT
end

local function InstallQuestHeightCap()
    local eqt = QuestTrackerAPI()
    if not (eqt and type(eqt.Cfg) == "function") then return nil end
    if questCfgNative then return eqt end

    questCfgNative = eqt.Cfg
    eqt.Cfg = function(key)
        local value = questCfgNative(key)
        -- Unlock Mode must continue to expose the user's configured maximum.
        -- At runtime only, the anchored Loot Feed may reduce the usable viewport.
        if key == "customMaxHeight" and questHeightCap and not EUI._unlockActive then
            local configured = tonumber(value)
            if configured then return math.min(configured, questHeightCap) end
        end
        return value
    end
    return eqt
end

local function RefreshQuestTrackerForCap()
    local eqt = InstallQuestHeightCap()
    if not (eqt and type(eqt.RefreshCustom) == "function") then return end
    eqt.RefreshCustom()
    -- Render is deferred by one frame. Once it has adopted the new viewport,
    -- move the Loot Feed to the tracker's new bottom without an intermediate
    -- absolute-position correction.
    C_Timer.After(0, function()
        if EUI._unlockActive or not LootFeedFollowsQuestTracker() then return end
        if type(EUI.ReapplyOwnAnchor) == "function" then
            EUI.ReapplyOwnAnchor("EUI_LootFeed")
        end
        if type(EUI.PropagateAnchorChain) == "function" then
            EUI.PropagateAnchorChain("EQT_Tracker", "height")
        end
        if summary and anchor and TrackerEnabled() then
            PositionSummary(summary, anchor, NativeLoot())
        end
    end)
end

local function SetQuestHeightCap(cap)
    if cap then cap = math.max(100, math.floor(cap + 0.5)) end
    -- Ignore one-pixel settling differences while the anchor batch finishes.
    -- A real Loot Feed row changes the requirement by an entire row height.
    if cap and questHeightCap and math.abs(cap - questHeightCap) <= 1 then return end
    if cap == questHeightCap then return end
    questHeightCap = cap
    RefreshQuestTrackerForCap()
end

local function SyncQuestTrackerHeightCap(parent, loot)
    if EUI._unlockActive or ns.Get("lootFeedAdaptiveHeight") ~= true
        or not LootFeedFollowsQuestTracker() or not TrackerEnabled() then
        SetQuestHeightCap(nil)
        return
    end

    local eqt = InstallQuestHeightCap()
    local elements = EUI._unlockRegisteredElements
    local element = elements and elements.EQT_Tracker
    local questFrame = element and type(element.getFrame) == "function"
        and element.getFrame("EQT_Tracker") or nil
    if not (eqt and questFrame) then
        SetQuestHeightCap(nil)
        return
    end

    -- This relationship is meaningful when the custom tracker keeps its top
    -- edge below the minimap and grows down toward the Loot Feed.
    if questCfgNative and questCfgNative("customGrowUp") == true then
        SetQuestHeightCap(nil)
        return
    end

    local questTop = Plain(questFrame:GetTop(), "number")
    local screenBottom = Plain(UIParent:GetBottom(), "number") or 0
    local feedHeight = Plain(parent:GetHeight(), "number") or 0
    if not questTop then return end

    -- The third Gold/XP line extends below the native Loot Feed frame. Include
    -- it in the space reserved beneath the Quest Tracker, plus any intentional
    -- gap in the anchor relationship. Read that gap from the saved link rather
    -- than the two live frames: during propagation their edges briefly belong
    -- to different layout generations, which otherwise creates a resize loop.
    feedHeight = feedHeight + SummaryExtraHeight(loot)
    local info = LootAnchorInfo()
    local gap = math.abs(tonumber(info and info.offsetY) or 0)
    SetQuestHeightCap(questTop - screenBottom - feedHeight - gap)
end

ApplyAdaptiveFeedHeight = function()
    local loot = NativeLoot()
    local parent = FindAnchor()
    if not (loot and parent) then return end

    -- Unlock Mode deliberately keeps the configured maximum footprint. That
    -- makes placement honest about how far a full feed can grow and preserves
    -- EllesmereUI's native centre-based position saving across reloads.
    local unlockActive = EUI._unlockActive == true
    local adaptiveEnabled = ns.Get("lootFeedAdaptiveHeight") == true
    local adaptive = adaptiveEnabled and not unlockActive
    local count
    if adaptive then
        count = VisibleLootRows(parent)
    else
        count = math.max(1, math.floor(tonumber(loot.Get("maxRows")) or 1))
    end
    local target = FeedHeightForRows(loot, count)
    local current = parent:GetHeight() or 0
    local grow = loot.Get("grow") or "UP"
    local anchored = LootFeedIsAnchored()
    local questChain = anchored and adaptive and LootFeedFollowsQuestTracker()
    local growChanged = desiredFeedGrow ~= grow
    if growChanged then
        desiredFeedGrow = grow
        desiredFeedEdge = nil
    end

    local currentEdge = VisualFeedEdge(parent, grow)
    local fixedEdge = ClampVisualFeedEdge(desiredFeedEdge or currentEdge, grow)
    if math.abs(current - target) > 0.1 then
        heightAdjustmentGeneration = heightAdjustmentGeneration + 1
        local generation = heightAdjustmentGeneration
        parent:SetHeight(target)
        if questChain then
            -- Hold the widget edge in place for the single deferred frame in
            -- which the Quest Tracker adopts its new viewport cap. The final
            -- callback above then restores the real anchor relationship at the
            -- same visual edge, so neither insertion nor removal can blink the
            -- summary off screen between the two layout generations.
            AlignVisualFeedEdge(parent, grow, fixedEdge)
        elseif anchored then
            if not unlockActive and type(EUI.ReapplyOwnAnchor) == "function" then
                EUI.ReapplyOwnAnchor("EUI_LootFeed")
            end
            if type(EUI.PropagateAnchorChain) == "function" then
                EUI.PropagateAnchorChain("EUI_LootFeed", "height")
            end
        else
            AlignVisualFeedEdge(parent, grow, fixedEdge)
        end
        -- Only a free-standing feed needs to counter a delayed centre restore.
        if not anchored then
            C_Timer.After(0.1, function()
                if generation == heightAdjustmentGeneration then ApplyAdaptiveFeedHeight() end
            end)
        end
    end

    local previousCap = questHeightCap
    SyncQuestTrackerHeightCap(parent, loot)
    -- Moving the third line to the other edge changes the anchor insets
    -- even if no new Quest Tracker render is needed.
    if questChain and previousCap == questHeightCap and growChanged
        and type(EUI.ReapplyOwnAnchor) == "function" then
        EUI.ReapplyOwnAnchor("EUI_LootFeed")
    end

    if anchored then
        -- An anchored element's target is its only position authority. The
        -- absolute edge correction used for free-standing feeds would create a
        -- visible loop with the anchor refresh.
        desiredFeedEdge = nil
    elseif unlockActive then
        -- Follow the mover continuously, and also capture the exact final spot
        -- through the savePosition wrapper above.
        CaptureDesiredFeedEdge(parent, loot)
    elseif adaptive then
        -- Enforce the saved visual edge even when only EllesmereUI's position
        -- changed and the frame height itself did not. This prevents the summary
        -- from jumping back toward the centre of a full Max Rows footprint.
        desiredFeedEdge = fixedEdge
        AlignVisualFeedEdge(parent, grow, desiredFeedEdge)
    elseif not adaptiveEnabled then
        desiredFeedEdge = nil
    end
    if summary and TrackerEnabled() then PositionSummary(summary, parent, loot) end
end

local function SyncAdaptiveHeightTicker()
    if ns.Get("lootFeedAdaptiveHeight") == true then
        if not heightTicker then
            heightTicker = C_Timer.NewTicker(0.25, ApplyAdaptiveFeedHeight)
        end
    elseif heightTicker then
        heightTicker:Cancel()
        heightTicker = nil
    end
    ApplyAdaptiveFeedHeight()
end

local function InstallHooks()
    if hooksInstalled then return end
    local loot = NativeLoot()
    if not loot or type(hooksecurefunc) ~= "function" then return end
    if type(loot.Apply) == "function" then
        hooksecurefunc(loot, "Apply", function() C_Timer.After(0, PaintSummary) end)
    end
    if type(loot.ApplyStyle) == "function" then
        hooksecurefunc(loot, "ApplyStyle", function()
            C_Timer.After(0, PaintSummary)
            C_Timer.After(0, ApplyAdaptiveFeedHeight)
        end)
    end
    hooksInstalled = true
end

function ns.ResetLootSession()
    CommitElapsed(true)
    local db = RawDB()
    db.lootSessions = type(db.lootSessions) == "table" and db.lootSessions or {}
    stateKey = CharacterKey() or stateKey
    state = EmptyState()
    if stateKey then db.lootSessions[stateKey] = state end
    local legacyKey = LegacyCharacterKey()
    if legacyKey and legacyKey ~= stateKey then db.lootSessions[legacyKey] = state end
    if tracking then SetBaselines() end
    PaintSummary()
end

function ns.ApplyLootSessionTracker()
    ApplyFeedDisplayDuration()
    InstallHooks()
    SyncTracking()
    RequestPlayedSnapshot()
    SyncAdaptiveHeightTicker()
    C_Timer.After(0, PaintSummary)
    C_Timer.After(0, ApplyAdaptiveFeedHeight)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("CHAT_MSG_MONEY")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:RegisterEvent("UPDATE_FACTION")
events:RegisterEvent("TIME_PLAYED_MSG")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "TIME_PLAYED_MSG" then
        local totalTime = Plain((...), "number")
        if totalTime then
            playedTotal = math.max(0, totalTime)
            playedSnapshotAt = GetTime()
        end
        if playedRequestPending then
            playedRequestPending = false
            RestorePlayedChatFrames()
        end
        PaintSummary()
        return
    end
    if event == "PLAYER_LOGOUT" then
        CommitElapsed(true)
        RestorePlayedChatFrames()
        return
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(0.5, function()
            InstallHooks()
            SyncTracking()
            RequestPlayedSnapshot()
            PaintSummary()
        end)
        return
    end
    SyncTracking()
    RequestPlayedSnapshot()
    if not tracking then return end
    if event == "CHAT_MSG_MONEY" then
        local text = Plain((...), "string")
        if text then TrackMoneyGain(text) end
    elseif event == "CHAT_MSG_LOOT" then
        local text = Plain((...), "string")
        if text then TrackLoot(text) end
    elseif event == "PLAYER_MONEY" then
        TrackWallet()
    elseif event == "PLAYER_XP_UPDATE" then
        local unit = ...
        if not unit or unit == "player" then TrackExperience() end
    end
    PaintSummary()
end)

updateTicker = C_Timer.NewTicker(5, function()
    InstallHooks()
    SyncTracking()
    if tracking and SessionState().started and GetTime() - lastCommit >= COMMIT_INTERVAL then
        CommitElapsed(false)
    end
    PaintSummary()
end)
