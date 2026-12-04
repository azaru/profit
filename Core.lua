local addonName, ns = ...

-- Data/Recipes.lua, keyed by recipe spell ID:
--   n name, p profession, s {source, ...}: every way to learn it, from "trainer" (including recipes
--     learned automatically, at skill 1; seen in game or listed by Zockify) and "item", or on their own
--     "drop", "vendor", "quest" (Zockify), "trainer_inferred" (no recipe item, so probably a
--     trainer) or "unknown"
--   m {itemID, count} made (nil for enchants), r {itemID, count, itemID, count, ...} reagents
--   l learn skill, t trainer's learn skill, y yellow, g grey (any may be nil)
--   ri {itemID, learnSkill, ...} recipe items, w {text, ...} where it's learned (Zockify), e.g. "Drop: Scholomance"
--   x {issue, ...} data problems; such recipes are likely not obtainable
-- Data/Items.lua, keyed by item ID: n name, q quality, b vendor buy price, v vendor sell price (copper),
--   vs sold by vendors in unlimited supply, vl sold by vendors in limited supply
-- Data/Disenchant.lua, keyed by disenchant bracket: c item class, q quality, lo..hi item level,
--   s Enchanting skill needed (the client's: 1 in Forever, where any Enchanting disenchants anything),
--   r {itemID, chance %, min, max, ...} results (from tools/disenchant.py), i {itemID, ...} items in
--   the client data that disenchant this way; ns.NoDisenchant {itemID, ...} gear that can't be
-- ProfitDB (see Record.lua) adds trainer skills and merchant items seen since the data was built.

local AH_CUT = 0.05 -- faction auction house; neutral auction houses aren't supported

-- What a vendor pays for one of an item: the game's own price once it has the item's data (server hotfixes change it
-- before Profit's data), else the last one it gave (ProfitDB.liveSell, kept while it differs from the data), else
-- the data's. 0: vendors don't buy it. Read only for cached items, so pricing a list asks the server for nothing.
local sellRead = {}
function ns.SellValue(itemID)
  local item = ns.Items[itemID]
  local cached = C_Item and C_Item.IsItemDataCachedByID
  if not sellRead[itemID] and cached and cached(itemID) and ProfitDB then
    local getInfo = C_Item.GetItemInfo or GetItemInfo
    local ok, price = pcall(function() return select(11, getInfo(itemID)) end)
    if ok and type(price) == "number" then
      sellRead[itemID] = true
      ProfitDB.liveSell = ProfitDB.liveSell or {}
      ProfitDB.liveSell[itemID] = (not item or price ~= item.v) and price or nil
    end
  end
  local live = ProfitDB and ProfitDB.liveSell and ProfitDB.liveSell[itemID]
  return live or item and item.v or 0
end

local DisenchantBracket = {} -- itemID -> bracket, or false if it can't be disenchanted
for bracket, de in pairs(ns.Disenchant) do
  for _, itemID in ipairs(de.i) do DisenchantBracket[itemID] = bracket end
end
for _, itemID in ipairs(ns.NoDisenchant) do DisenchantBracket[itemID] = false end

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local ITEM_CLASS_WEAPON, ITEM_CLASS_ARMOR = 2, 4
-- The client data lacks many items (the server sends them), so match those by what the game
-- reports about them, and remember the answer. nil until the item is cached; the second value is
-- true in that case.
local function FindBracket(itemID)
  local known = DisenchantBracket[itemID]
  if known ~= nil then return known or nil end
  -- Only gear disenchants. The item class is in the client, so this needs no server request.
  local okInstant, _, _, _, _, _, instantClass = pcall(GetItemInfoInstant, itemID)
  if okInstant and instantClass and instantClass ~= ITEM_CLASS_WEAPON and instantClass ~= ITEM_CLASS_ARMOR then
    DisenchantBracket[itemID] = false
    return nil
  end
  local ok, _, _, quality, level, _, _, _, _, _, _, _, class = pcall(GetItemInfo, itemID)
  if not (ok and quality and level and class) then return nil, true end
  DisenchantBracket[itemID] = false
  for bracket, de in pairs(ns.Disenchant) do
    if de.c == class and de.q == quality and level >= de.lo and level <= de.hi then
      DisenchantBracket[itemID] = bracket
      return bracket
    end
  end
end

-- Enchanting skill needed to disenchant the item, or nil if unknown or not disenchantable.
function ns.DisenchantSkill(itemID)
  local bracket = FindBracket(itemID)
  return bracket and ns.Disenchant[bracket].s
end

-- Whether disenchanting the item gives the same material every time, or all but 1 in 100 (a rare crystal): no luck
-- in what it gives, only in how many. nil if unknown or not disenchantable.
function ns.DisenchantSure(itemID)
  local bracket = FindBracket(itemID)
  if not bracket then return nil end
  local results = ns.Disenchant[bracket].r
  for i = 2, #results, 4 do
    if results[i] >= 99 then return true end
  end
  return false
end

ns.ProfessionNames = {}
for _, recipe in pairs(ns.Recipes) do ns.ProfessionNames[recipe.p] = true end
ns.SecondaryProfessions = { Cooking = true, ["First Aid"] = true, Fishing = true }

-- Whether the profession makes anything that disenchants: the Disenchant tab offers only those.
function ns.MakesDisenchantable(profession)
  for _, recipe in pairs(ns.Recipes) do
    if recipe.p == profession and recipe.m and not recipe.x and ns.DisenchantSkill(recipe.m[1]) ~= nil then return true end
  end
  return false
end

-- This character's primary professions, as a set, e.g. { Tailoring = true, Enchanting = true }.
function ns.MainProfessions(any) -- with `any`, your other characters' too
  local set = {}
  for name in pairs(ns.ProfessionNames) do
    if ns.HasProfession(name, any) and not ns.SecondaryProfessions[name] then set[name] = true end
  end
  return set
end

local function AuctionPrice(itemID)
  local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, addonName, itemID)
  return ok and price or nil
end

-- Whether Auctionator has a price for any material: not before its first scan. Once true it stays.
local hasPrices
function ns.HasPrices()
  if hasPrices then return true end
  for _, recipe in pairs(ns.Recipes) do
    for i = 1, #(recipe.r or {}), 2 do
      if AuctionPrice(recipe.r[i]) then hasPrices = true return true end
    end
  end
  return false
end

-- Professions are matched by their English names, so only an English client's are read.
ns.EnglishClient = not GetLocale or GetLocale():sub(1, 2) == "en"

-- Days since Auctionator last saw the item on the auction house (0: today); nil if never.
local function AuctionAge(itemID)
  local ok, age = pcall(Auctionator.API.v1.GetAuctionAgeByItemID, addonName, itemID)
  return ok and age or nil
end

-- Other addons Profit reads. Each is optional: without it, or switched off in Options (ProfitDB.off[key]), Profit
-- leaves out what it adds. Auctionator isn't one: Profit needs its prices.
ns.Integrations = {
  { key = "AHledger", name = "AHledger", features = "Stock, usual price, Sell: Safe, how fast the suggested price sells",
    installed = function() return AHledgerAPI and AHledgerAPI.GetPrice end },
  { key = "Journalator", name = "Journalator", features = "Your last sale and return, what you paid for materials, and the suggested price's cap",
    installed = function()
      return Journalator and Journalator.Archiving and Journalator.Archiving.GetRange and Journalator.State
        and Journalator.State.Archive
    end },
  { key = "SkillUpForever", name = "SkillUp Forever", features = "Trainer levels and fees Profit hasn't recorded, where classic patterns come from, and /prof path",
    installed = function() return SkillUpForever and SkillUpForever.API and SkillUpForever.API.RecipeRequirement end },
  { key = "ForeverLevelingBiS", name = "Forever Leveling BiS", features = "The Upgrades tab",
    installed = function()
      local api = ForeverLevelingBiS_API
      return type(api) == "table" and (api.version or 1) >= 2 and api.GetGain
    end },
}
local integrations = {}
for _, integration in ipairs(ns.Integrations) do integrations[integration.key] = integration end
function ns.Installed(key) return integrations[key].installed() and true or false end
function ns.SwitchedOff(key) return ProfitDB and ProfitDB.off and ProfitDB.off[key] == true end
function ns.Uses(key) return ns.Installed(key) and not ns.SwitchedOff(key) end

-- An item's row in AHledger's price table (AHledgerAPI, optional), kept a minute: the list asks for it several
-- times per recipe on every redraw. nil without AHledger or a row.
local ahledgerRows, ahledgerTime = {}, 0
local function AHledgerRow(itemID)
  if not ns.Uses("AHledger") then return nil end
  if time() - ahledgerTime > 60 then ahledgerRows, ahledgerTime = {}, time() end
  if ahledgerRows[itemID] == nil then ahledgerRows[itemID] = AHledgerAPI.GetPrice(itemID) or false end
  return ahledgerRows[itemID] or nil
end

-- How fast an item sells, from AHledger: { listed, perDay, days, yours }, or nil without AHledger or an estimate.
-- days: for what's listed plus `yours` (default 1; a batch's items) to sell (math.huge when none sell).
-- perDay is AHledger's estimate from auctions gone between players' scans, so it's on the high side.
function ns.Pace(itemID, yours)
  local p = AHledgerRow(itemID)
  if not p or not p.soldPerDay then return nil end
  local listed, perDay = p.quantity or 0, p.soldPerDay
  yours = yours or 1
  return { listed = listed, perDay = perDay, yours = yours, days = perDay > 0 and (listed + yours) / perDay or math.huge }
end

-- What an item usually goes for in AHledger: its median over 7 days, or 30 with ProfitDB.usual30 (set in
-- Options), else the other. Also its price row and the days the median is over; nil without one.
function ns.UsualPrice(itemID)
  local p = AHledgerRow(itemID)
  if not p then return nil end
  local order = ProfitDB.usual30 and { 30, 7 } or { 7, 30 }
  for _, days in ipairs(order) do
    local usual = p["median" .. days .. "d"]
    if usual and usual > 0 then return usual, p, days end
  end
end
-- How far over the usual price, in percent, an auction price counts as inflated ("^" in the list, red in recipe
-- details, Sell: Safe counts the vendor, and Best batch counts no more than it: UsualCap), set in Options.
ns.DEFAULT_HIGH_PRICE = 50
local function HighPrice() return 1 + (ProfitDB.highPricePct or ns.DEFAULT_HIGH_PRICE) / 100 end

-- The days of stock where the Stock column's colors end: { fast, steady, slow }, set in Options.
ns.DEFAULT_PACE_DAYS = { 1, 3, 14 }
function ns.PaceDays() return ProfitDB.paceDays or ns.DEFAULT_PACE_DAYS end
-- 1 fast, 2 steady, 3 slow, 4 barely sells.
ns.PaceNames = { "sells fast", "sells steadily", "sells slowly", "barely sells" }
ns.PaceColors = { "|cff40c040", "|cffffffff", "|cffffd100", "|cff808080" }
function ns.PaceTier(days)
  for i, limit in ipairs(ns.PaceDays()) do if days < limit then return i end end
  return 4
end

-- The AHledger price Sell: Safe counts at most (ProfitDB.safePrice, set in Options): "usual" (ns.UsualPrice, the
-- default), "lower" (the lower of the 7 and 30 day medians) or "low" (the lowest in 30 days). The third field is
-- how recipe details name it.
ns.SafePrices = { { "usual", "Usual price", "its usual price" },
  { "lower", "Lower of 7 and 30 days", "the lower of its 7 and 30 day medians" },
  { "low", "Lowest in 30 days", "its lowest price in 30 days" } }
function ns.SafePriceMode()
  local mode = ProfitDB and ProfitDB.safePrice
  for _, m in ipairs(ns.SafePrices) do if m[1] == mode then return mode, m end end
  return "usual", ns.SafePrices[1]
end

-- AHledger's price an auction is listed at most at (ns.SafePrices); nil without one.
local function SafeCap(itemID)
  local usual, p = ns.UsualPrice(itemID)
  if not usual then return nil end
  local mode, cap = ns.SafePriceMode(), usual
  if mode == "lower" then
    for _, median in ipairs({ p.median7d or 0, p.median30d or 0 }) do
      if median > 0 then cap = math.min(cap, median) end
    end
  elseif mode == "low" and p.low30d and p.low30d > 0 then
    cap = math.min(cap, p.low30d)
  end
  return cap
end

-- The price to list a crafted item at, each, which Sell: Safe also counts: 1c under Auctionator's lowest, capped at
-- AHledger's price (SafeCap) and at 1c under your last return (Journalator) when that's under 7 days old, unless you
-- sold at that price or more since, or in the same mailbox visit (part of a lot sold). { price, under (the auction
-- price it undercuts; nil when capped), capBy ("usual" or "return"), floor (what selling to vendors matches, before
-- the cut), vendor = true when the price is under it }; nil without an auction price. It doesn't price above the
-- cheapest auction: AHledger's sales a day count auctions relisted, too high to tell how many cheaper ones go first.
function ns.SuggestedPrice(itemID)
  local low = AuctionPrice(itemID)
  if not low then return nil end
  local sell = ns.SellValue(itemID)
  local floor = sell > 0 and math.ceil(sell / (1 - AH_CUT)) or 1
  local price, under, capBy = math.max(1, low - 1), low, nil
  local cap = SafeCap(itemID)
  if cap and cap < price then price, under, capBy = math.floor(cap), nil, "usual" end
  local mine = ns.YourAuctions(itemID)
  local back = mine and mine.returned
  if back and back.price and time() - back.time < 7 * 86400 and back.price - 1 < price
    and not (mine.sold and mine.sold.time >= back.time - 600 and mine.sold.price >= back.price) then
    price, under, capBy = math.max(1, back.price - 1), nil, "return"
  end
  return { price = price, under = under, capBy = capBy, floor = floor, vendor = price < floor or nil }
end

-- What Sell: Safe counts an item at, each, before the cut: the suggested price, but only for an item that sells fast
-- (Stock, with the `yours` of it a batch makes, under the first limit); nil otherwise. The suggested price is capped at
-- the usual one, so an inflated auction price is counted at that instead.
local function SafePrice(itemID, price, yours)
  local usual, pace = ns.UsualPrice(itemID), ns.Pace(itemID, yours)
  if price and usual and pace and ns.PaceTier(pace.days) == 1 then
    local suggest = ns.SuggestedPrice(itemID)
    return suggest and suggest.price
  end
end

-- The deposit for an auction of `count` of an item, lost if it doesn't sell, and the hours it's for (Auctionator's
-- duration, else the middle one). Auctionator labels its durations 12, 24 and 48 hours, but this client's auction
-- house runs them for 2, 8 and 24, and charges 2.5% of the vendor price an hour (checked in game).
local DURATIONS = { [12] = 2, [24] = 8, [48] = 24 } -- Auctionator's setting -> hours in game
local function Deposit(itemID, count, hours)
  if not hours then
    local ok, setting = pcall(function() return Auctionator.Config.Get(Auctionator.Config.Options.AUCTION_DURATION) end)
    hours = ok and DURATIONS[setting] or 8
  end
  return ns.Items[itemID] and math.floor(ns.SellValue(itemID) * count * 0.025 * hours), hours
end

-- The evening in realm time, when most players are on: an auction that runs through it meets the most buyers. The
-- deposit is the same for every hour, so the best duration is the shortest that covers enough of an evening.
local EVENING, EVENING_HOURS = 19, 6
local function EveningOverlap(hour, hours)
  local n = 0
  for k = -1, 1 do
    local from = EVENING + 24 * k
    n = n + math.max(0, math.min(hour + hours, from + EVENING_HOURS) - math.max(hour, from))
  end
  return n
end
-- Hours to post for at `hour` (realm time, with fractions) for an item at Stock tier `tier`: the shortest duration
-- that runs through 2 hours of an evening for fast sellers, 4 for steady ones. nil for slow ones: none is safe.
function ns.PostHours(hour, tier)
  local need = tier == 1 and 2 or tier == 2 and 4
  if not need then return nil end
  for _, hours in ipairs({ 2, 8, 24 }) do
    if EveningOverlap(hour, hours) >= need then return hours end
  end
end
local function RealmHour()
  local h, m
  if GetGameTime then h, m = GetGameTime() end
  if not h then local t = date("*t"); h, m = t.hour, t.min end
  return h + m / 60
end

-- Your latest sale and return of each item over 90 days on this realm and faction, from Journalator's logs, by
-- item name: { sold = { price, time }, returned = { price, time, how }, bought = { count, spent, price, time } (what
-- you bought on the auction house, any of your characters: how many, for how much, and the latest one's price) },
-- kept a minute; nil without Journalator.
-- Its API has no prices, so this reads the logs with Journalator.Archiving.GetRange. A return's log has no
-- price: it's the posting it came back from, the oldest one of that item with some left after the sales (matched
-- by price) and earlier returns took theirs.
local yours, yoursTime = nil, 0
local function YourAuctions()
  if not ns.Uses("Journalator") then return nil end
  local getRange = Journalator.Archiving.GetRange
  if yours and time() - yoursTime < 60 then return yours end
  -- The realm as Journalator logs it: its regional ruleset ("PvP") where the client has regional names, when
  -- GetRealmName() is empty.
  local source = Journalator.State.Source
  local since, realm, faction, events = time() - 90 * 86400, source and source.realm or GetRealmName(),
    UnitFactionGroup("player"), {}
  for _, section in ipairs({ "Posting", "Invoices", "Failures" }) do
    local ok, entries = pcall(getRange, since, section)
    for _, e in ipairs(ok and type(entries) == "table" and entries or {}) do
      local s = type(e) == "table" and e.source
      if s and s.realm == realm and (not s.faction or s.faction == faction) and e.itemName and e.time
        and (e.count or 0) > 0 and (section ~= "Invoices" or (e.invoiceType == "seller" or e.invoiceType == "buyer")
        and e.value) then
        table.insert(events, { section = section, e = e })
      end
    end
  end
  table.sort(events, function(a, b) return a.e.time < b.e.time end)
  -- Takes `count` from the item's postings left, oldest first (only those at `price` when given); the first one.
  local function Take(posted, count, price)
    local first
    for _, lot in ipairs(posted) do
      if lot.left > 0 and (not price or lot.price and math.abs(lot.price - price) < 1) then
        first = first or lot
        local n = math.min(count, lot.left)
        lot.left, count = lot.left - n, count - n
        if count == 0 then break end
      end
    end
    return first
  end
  yours, yoursTime = {}, time()
  for _, event in ipairs(events) do
    local e = event.e
    local item = yours[e.itemName] or { posted = {} }
    yours[e.itemName] = item
    if event.section == "Posting" then
      table.insert(item.posted, { price = e.buyout and e.buyout > 0 and e.buyout or nil, left = e.count })
    elseif event.section == "Invoices" and e.invoiceType == "buyer" then
      local b = item.bought or { count = 0, spent = 0 }
      b.count, b.spent, b.price, b.time = b.count + e.count, b.spent + e.value, e.value / e.count, e.time
      item.bought = b
    elseif event.section == "Invoices" then
      local price = e.value / e.count
      if not Take(item.posted, e.count, price) then Take(item.posted, e.count) end
      item.sold = { price = price, time = e.time }
    else
      local lot = Take(item.posted, e.count)
      item.returned = { price = lot and lot.price, time = e.time, how = e.failedType }
    end
  end
  return yours
end
function ns.YourAuctions(itemID)
  local all = YourAuctions()
  local name = GetItemInfo and GetItemInfo(itemID) or ns.ItemName(itemID)
  return all and all[name]
end

-- The latest full scan's patterns (SavePatternScan), for this realm and faction; nil before one.
local function PatternScan()
  return ProfitDB and ProfitDB.patternScan and ProfitDB.patternScan[(GetRealmName() or "") .. "-" ..
    (UnitFactionGroup("player") or "")]
end

-- Whether one of a recipe's patterns is on the auction house: "listed" when it was in Auctionator's
-- latest full scan, "seen" when Auctionator saw it before but not then, nil when never.
function ns.PatternState(spellID)
  local r, scan = ns.Recipes[spellID], PatternScan()
  local state
  for i = 1, r and r.ri and #r.ri or 0, 2 do
    if scan and scan.items[r.ri[i]] then return "listed" end
    if AuctionPrice(r.ri[i]) then state = "seen" end
  end
  return state
end

-- "45 min", "3 h", "2 days".
local function Ago(seconds)
  if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min" end
  if seconds < 86400 then return math.floor(seconds / 3600) .. " h" end
  local days = math.floor(seconds / 86400)
  return days .. (days == 1 and " day" or " days")
end

local function Recorded(section, key)
  return ProfitDB and ProfitDB[section] and ProfitDB[section][key]
end

-- "unlimited", "limited" or nil.
function ns.VendorSupply(itemID)
  local item, seen = ns.Items[itemID], Recorded("merchant", itemID)
  if (item and item.vs) or (seen and not seen.limited) then return "unlimited" end
  if (item and item.vl) or seen then return "limited" end
end

-- Bartering, a Legacy perk: vendors' gold prices 5% lower per rank (2 at most). Set in Options (ProfitDB.bartering),
-- so its worth can be seen before taking it.
ns.BARTERING_RANKS = 2
function ns.BarteringRanks() return ProfitDB and ProfitDB.bartering or 0 end
-- What a vendor charges for something listed at `copper`, with Bartering.
local function VendorCost(copper)
  return copper and math.floor(copper * (1 - 0.05 * ns.BarteringRanks()) + 0.5)
end

-- Vendor materials cost their list price everywhere (reputation discounts aside; Bartering counted); everything
-- else is priced from the auction house. Returns price, "vendor" | "auction".
local function BuyPrice(itemID)
  if ns.VendorSupply(itemID) == "unlimited" then
    local item, seen = ns.Items[itemID], Recorded("merchant", itemID)
    return VendorCost((item and item.b > 0 and item.b) or (seen and seen.price)), "vendor"
  end
  return AuctionPrice(itemID), "auction"
end

-- How materials the character can make are handled (the Craft setting in Options), saved as
-- ProfitDB.craftMode: "buy" (always bought, "Fastest"), "cheapest" (made when that costs less, the default) or
-- "goldh" (made when that gives more gold per hour of crafting, see ns.Evaluate and ns.Batch).
-- ProfitDB.craftMaterials = false, from an earlier checkbox, counts as "buy".
-- With Gold to earn (ns.SetEarning), "goldh" counts as "cheapest": its batches buy what's quicker while that pays
-- more per hour, so the profit leaps when a bigger batch turns to making a material, and the fewest crafts that
-- reach the gold to earn could make twice that. Making what's cheaper reaches it in step.
local CRAFT_MODES = { buy = true, cheapest = true, goldh = true }
local earning = false
function ns.SetEarning(on) earning = on and true or false end
function ns.CraftSetting() -- the Craft setting itself, as Options shows it
  local mode = ProfitDB and ProfitDB.craftMode
  if CRAFT_MODES[mode] then return mode end
  if ProfitDB and ProfitDB.craftMaterials == false then return "buy" end
  return "cheapest"
end
function ns.CraftMode()
  local mode = ns.CraftSetting()
  return mode == "goldh" and earning and "cheapest" or mode
end

-- Whether materials the character can make may be made at all (any mode but "buy").
function ns.CraftMaterials() return ns.CraftMode() ~= "buy" end
-- The modes in menu order, with their labels (Options and the window's status line).
ns.CraftModes = { { "cheapest", "Cheapest" }, { "goldh", "Best gold/h" }, { "buy", "Fastest" } }

-- Whether the window shows disenchanting: the Disenchant tab, Disenchant from AH and the details'
-- disenchant lines. ProfitDB.showDisenchant = false (Options) hides them; tooltips have their own setting.
function ns.ShowDisenchant() return not (ProfitDB and ProfitDB.showDisenchant == false) end

-- Item ID -> spell IDs of the recipes that make it.
local MadeBy = {}
for spellID, recipe in pairs(ns.Recipes) do
  if recipe.m and not recipe.x then
    MadeBy[recipe.m[1]] = MadeBy[recipe.m[1]] or {}
    table.insert(MadeBy[recipe.m[1]], spellID)
  end
end

-- A recipe's cast time in seconds, from the game's spell data; nil if the game doesn't say.
local castSeconds = {}
local function CastSeconds(spellID)
  if castSeconds[spellID] == nil then
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
      local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
      ms = ok and info and info.castTime
    elseif GetSpellInfo then
      local ok, _, _, _, castTime = pcall(GetSpellInfo, spellID)
      ms = ok and castTime
    end
    if not ms then return nil end
    castSeconds[spellID] = ms / 1000
  end
  return castSeconds[spellID]
end
ns.CastSeconds = CastSeconds

-- A material costs its buy price, or its crafting cost when the character knows a recipe for it
-- and that's cheaper (e.g. Bolt of Woolen Cloth from Wool Cloth), down any chain of crafts.
-- Returns price, "vendor" | "auction" | "crafted", and for "crafted" the recipe's spell ID.
-- `visiting` holds the items being priced further up, so recipe loops (essence conversions) end.
-- Master Chef, a Legacy perk: a cooking craft has a 10% chance per rank (5 at most) to make an extra result, counted
-- as one more item. Set in Options (ProfitDB.masterChef), so its worth can be seen before taking it.
ns.MASTER_CHEF_RANKS = 5
function ns.MasterChefRanks() return ProfitDB and ProfitDB.masterChef or 0 end

-- The items a craft of a recipe makes on average.
function ns.Yield(recipe)
  return recipe.m[2] + (recipe.p == "Cooking" and ns.MasterChefRanks() * 0.1 or 0)
end

local ReagentPrice
local function MaterialsCost(spellID, visiting) -- per craft
  local recipe, cost = ns.Recipes[spellID], 0
  for i = 1, #recipe.r, 2 do
    local price = ReagentPrice(recipe.r[i], visiting)
    if not price then return nil end
    cost = cost + price * recipe.r[i + 1]
  end
  return cost
end
local function CraftCost(spellID, visiting) -- per item made
  local cost = MaterialsCost(spellID, visiting)
  return cost and cost / ns.Yield(ns.Recipes[spellID])
end
function ReagentPrice(itemID, visiting)
  local price, source = BuyPrice(itemID)
  local makers, craftedBy = MadeBy[itemID]
  if makers and ns.CraftMaterials() and not (visiting and visiting[itemID]) then
    visiting = visiting or {}
    visiting[itemID] = true
    for _, spellID in ipairs(makers) do
      if ns.IsKnown(spellID) then
        local cost = CraftCost(spellID, visiting)
        if cost and (not price or cost < price) then price, source, craftedBy = cost, "crafted", spellID end
      end
    end
    visiting[itemID] = nil
  end
  return price, source, craftedBy
end

-- How to craft an item, for tooltips: the cheapest recipe this character knows, else the cheapest
-- of any. nil if no recipe makes it. { spellID, known, cost (per item, nil if a reagent has no
-- price), profit (per item after the AH cut, nil without prices), reagents {itemID, count, price} per craft }
function ns.CraftInfo(itemID)
  local best
  for _, spellID in ipairs(MadeBy[itemID] or {}) do
    local known, cost = ns.IsKnown(spellID) == true, CraftCost(spellID, { [itemID] = true })
    -- Known beats unknown, priced beats unpriced, then cheaper wins.
    if not best or (known and not best.known)
      or (known == best.known and cost and (not best.cost or cost < best.cost)) then
      best = { spellID = spellID, known = known, cost = cost }
    end
  end
  if not best then return nil end
  local recipe, price = ns.Recipes[best.spellID], AuctionPrice(itemID)
  if price and best.cost then best.profit = price * (1 - AH_CUT) - best.cost end
  best.reagents = {}
  for i = 1, #recipe.r, 2 do
    table.insert(best.reagents, { itemID = recipe.r[i], count = recipe.r[i + 1], price = ReagentPrice(recipe.r[i]) })
  end
  return best
end

-- A trainer's required skill and base fee for a recipe from SkillUp Forever (its public API, optional): { skill,
-- cost } like a recorded trainer, or nil without SkillUp or a trainer for it. Kept for the session, except while
-- SkillUp is still loading. It fills what Profit's data and trainer visits don't have.
local skillUpTrainers = {}
local function SkillUpTrainer(spellID)
  if not ns.Uses("SkillUpForever") then return nil end
  local api = SkillUpForever.API
  if skillUpTrainers[spellID] == nil then
    local ok, req, reason = pcall(api.RecipeRequirement, spellID)
    if not ok or reason == "loading" then return nil end
    skillUpTrainers[spellID] = type(req) == "table" and req.source == "trainer" and req.skill
      and { skill = req.skill, cost = req.trainerFee } or false
  end
  return skillUpTrainers[spellID] or nil
end

-- Where a recipe's pattern comes from, as lines like Zockify's ("Vendor: ...", "Drop: ...", "Quest: ...",
-- "World drop"): the recipe's own (r.w, from Zockify), else SkillUp Forever's RecipeSources (API minor 15, from
-- classic data, so it knows some classic patterns Zockify doesn't). Second value: true when from SkillUp. Cached
-- like SkillUpTrainer.
local skillUpSources = {}
local function SkillUpSources(spellID)
  if not (ns.Uses("SkillUpForever") and SkillUpForever.API.RecipeSources) then return nil end
  if skillUpSources[spellID] == nil then
    local ok, src, reason = pcall(SkillUpForever.API.RecipeSources, spellID)
    if not ok or reason == "loading" then return nil end
    local lines = {}
    local function other(row) return row.usable == false and " (other faction)" or "" end
    for _, v in ipairs(type(src) == "table" and src.vendors or {}) do
      table.insert(lines, string.format("Vendor: %s%s%s", v.name, v.zone and (" (" .. v.zone .. ")") or "", other(v)))
    end
    for _, q in ipairs(type(src) == "table" and src.quests or {}) do
      table.insert(lines, string.format("Quest: %s%s", q.title, other(q)))
    end
    for _, d in ipairs(type(src) == "table" and src.drops or {}) do
      table.insert(lines, string.format("Drop: %s (%s%s)%s", d.zone or "?", d.name,
        d.chance and string.format(", %s%%", d.chance) or "", other(d)))
    end
    if type(src) == "table" and src.world then table.insert(lines, "World drop") end
    skillUpSources[spellID] = #lines > 0 and lines or false
  end
  return skillUpSources[spellID] or nil
end
function ns.PatternWhere(spellID)
  local recipe = ns.Recipes[spellID]
  if recipe.w then return recipe.w end
  local lines = recipe.ri and SkillUpSources(spellID)
  return lines, lines and true
end

-- An addon switched on or off in Options: forget what was read from it, and redraw.
function ns.IntegrationChanged()
  ahledgerRows, ahledgerTime, yours, skillUpTrainers, skillUpSources = {}, 0, nil, {}, {}
  ns.Refresh()
end

-- Lowest skill the recipe can be learned at, or nil if no trainer visit has recorded it.
function ns.LearnSkill(spellID)
  local recipe = ns.Recipes[spellID]
  local seen = Recorded("trainer", spellID) or not recipe.t and SkillUpTrainer(spellID)
  if seen and (not recipe.l or seen.skill < recipe.l) then return seen.skill end
  return recipe.l
end

-- Every way to learn the recipe, adding "trainer" once a trainer has been seen teaching it.
function ns.Sources(spellID)
  local recipe = ns.Recipes[spellID]
  local sources, hasTrainer = {}, false
  for _, source in ipairs(recipe.s) do
    if source == "trainer" then hasTrainer = true end
    table.insert(sources, source)
  end
  if not hasTrainer and (Recorded("trainer", spellID) or SkillUpTrainer(spellID)) then
    if sources[1] == "trainer_inferred" or sources[1] == "unknown" then sources = {} end
    table.insert(sources, "trainer")
  end
  return sources
end

local function TrainerSkill(spellID)
  local seen, recipe = Recorded("trainer", spellID), ns.Recipes[spellID]
  local skillUp = not (seen or recipe.t) and SkillUpTrainer(spellID)
  return seen and seen.skill or recipe.t or skillUp and skillUp.skill
end

-- Whether a trainer can teach this character the recipe: "now" when its skill reaches the trainer's
-- level, "later" when not yet; nil when no trainer teaches it, the level isn't known, or the character
-- doesn't have the profession. Second value: the trainer's level.
function ns.TrainerState(spellID)
  local hasTrainer = false
  for _, source in ipairs(ns.Sources(spellID)) do
    if source == "trainer" then hasTrainer = true end
  end
  local trainer, skill = hasTrainer and TrainerSkill(spellID), ns.SkillLevel(ns.Recipes[spellID].p)
  if not (trainer and skill) then return nil end
  return skill >= trainer and "now" or "later", trainer
end

function ns.ItemName(itemID)
  local item = ns.Items[itemID]
  return item and item.n or ("item:" .. itemID)
end
local ItemName = ns.ItemName

local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
function ns.FormatMoney(copper)
  if not copper then return "no price" end
  local sign = copper < 0 and "-" or ""
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then return string.format("%s%d%s %d%s %d%s", sign, g, GOLD, s, SILVER, c, COPPER) end
  if s > 0 then return string.format("%s%d%s %d%s", sign, s, SILVER, c, COPPER) end
  return string.format("%s%d%s", sign, c, COPPER)
end
local FormatMoney = ns.FormatMoney

-- Expected auction value (after the cut) of disenchanting one item. Returns value or nil if any
-- result has no price, the results as { itemID, chance, min, max, price }, and the unpriced item IDs.
-- Returns nil if the item can't be disenchanted.
-- With `safe`, each material as Sell: Safe counts it, for `count` items disenchanted: the auction house only while
-- what they give sells fast, at no more than its usual price (SafePrice), the vendor otherwise. Each outcome then
-- has `safe`, the price counted, and `to`, "auction" or "vendor".
function ns.DisenchantValue(itemID, safe, count)
  local bracket = FindBracket(itemID)
  if not bracket then return nil end
  local results = ns.Disenchant[bracket].r
  local value, outcomes, missing = 0, {}, {}
  for i = 1, #results, 4 do
    local matID, chance, low, high = results[i], results[i + 1], results[i + 2], results[i + 3]
    local price, each = AuctionPrice(matID), chance / 100 * (low + high) / 2
    local o = { itemID = matID, chance = chance, min = low, max = high, price = price }
    table.insert(outcomes, o)
    if safe then
      local ah = price and SafePrice(matID, price, each * (count or 1))
      o.safe, o.to = ah or ns.SellValue(matID), ah and "auction" or "vendor"
      value = value + each * (ah and ah * (1 - AH_CUT) or o.safe)
    elseif price then
      value = value + each * price * (1 - AH_CUT)
    else
      table.insert(missing, matID)
    end
  end
  return #missing == 0 and value or nil, outcomes, missing
end

-- Whether one of your characters can disenchant an item: the Enchanting it needs, and who has it (the best skill among
-- your characters; when it binds on pickup and so can't be passed on, among those who know `spellID`, the recipe that
-- makes it, Enchanting or not). Returns can, need, who (name, or nil), bop. Binding is read once the game has the item.
local DISENCHANT_SPELL = 13262
function ns.WhoDisenchants(itemID, spellID)
  local need = ns.DisenchantSkill(itemID)
  if not need then return false end
  local bop
  local cached = C_Item and C_Item.IsItemDataCachedByID
  if not cached or cached(itemID) then
    local ok, bind = pcall(function() return select(14, GetItemInfo(itemID)) end)
    bop = ok and bind == 1
  end
  local recipe = spellID and ns.Recipes[spellID]
  local who, best
  for name, entry in pairs(ns.AllCharacters()) do
    local skill = entry.skills and entry.skills.Enchanting
    if bop then -- only a crafter
      local known = recipe and entry.known and entry.known[recipe.p]
      skill = known and known[spellID] and (skill or 0) or nil
    end
    if skill and (not best or skill > best) then who, best = name, skill end
  end
  if not ns.MyName() then best = ns.SkillLevel("Enchanting") end -- before login: this character's
  return best ~= nil and best >= need, need, who, bop
end

-- The material disenchanting an item is worth most for, and how many of it a disenchant gives on average.
function ns.DisenchantMain(itemID)
  local _, outcomes = ns.DisenchantValue(itemID)
  local main, best, count
  for _, o in ipairs(outcomes or {}) do
    local each = o.chance / 100 * (o.min + o.max) / 2
    local worth = each * (o.price or 0)
    if not best or worth > best then main, best, count = o.itemID, worth, each end
  end
  return main, count
end

-- The seconds disenchanting a batch's items adds with Sell: Disenchant, from the game's cast time (3 s without it).
function ns.SellSeconds(e, crafts)
  if e.soldTo ~= "disenchant" then return 0 end
  return (CastSeconds(DISENCHANT_SPELL) or 3) * ns.Yield(e.recipe) * crafts
end

-- What a batch's sale depends on selling: the crafted item, or with Sell: Disenchant its main material. itemID, count.
function ns.SaleItem(e, crafts)
  local r = e.recipe
  if e.soldTo == "disenchant" then
    local main, each = ns.DisenchantMain(r.m[1])
    return main, each and each * ns.Yield(r) * crafts
  end
  return r.m[1], ns.Yield(r) * crafts
end

-- What one craft of a batch of `crafts` sells for with `sellTo` (see ns.Evaluate), and to whom: "auction", "vendor", or
-- "nothing" (0) when Sell: Safe counts neither; nil when it has no price. With Safe it depends on the batch: the
-- auction house counts only while the batch sells fast.
local function Sale(spellID, sellTo, crafts)
  local r = ns.Recipes[spellID]
  if not r.m then return nil end
  local itemID, count = r.m[1], ns.Yield(r)
  if sellTo == "disenchant" or sellTo == "desafe" then -- its materials sold, after the cut, whoever can disenchant it
    local value = ns.DisenchantValue(itemID, sellTo == "desafe", count * crafts)
    return value and value * count, value and "disenchant"
  end
  local price = AuctionPrice(itemID)
  local sell = ns.SellValue(itemID)
  local vendor = sell > 0 and sell * count or nil -- items with no sell price can't be vendored
  local ah = price and price * count * (1 - AH_CUT)
  if sellTo == "safe" then
    local safe = price and SafePrice(itemID, price, count * crafts)
    ah = safe and safe * count * (1 - AH_CUT)
  end
  if sellTo == "vendor" then return vendor, vendor and "vendor" end
  if (sellTo == "highest" or sellTo == "safe") and vendor and (not ah or vendor > ah) then return vendor, "vendor" end
  if ah then return ah, "auction" end
  if sellTo == "safe" then return 0, "nothing" end -- not safe on the auction house, and vendors don't buy it
end

-- Price out one recipe. Any field that depends on a missing price is nil, and the
-- item IDs without prices are listed in `missing`. `crafts` is the batch size for "goldh" mode. sellTo: "auction" (default), "vendor",
-- "highest" (whichever pays more) or "safe" (the auction house only for items that sell fast at a normal price,
-- and at no more than their usual price; else the vendor). revenue and profit are for that choice, soldTo says which it was ("auction",
-- "vendor", or "nothing" with Safe when neither counts); ahRevenue is always the auction house's.
function ns.Evaluate(spellID, sellTo, crafts)
  local recipe = ns.Recipes[spellID]
  if not recipe then return nil end
  local result = { spellID = spellID, recipe = recipe, missing = {}, reagents = {} }

  local cost = 0
  for i = 1, #recipe.r, 2 do
    local itemID, count = recipe.r[i], recipe.r[i + 1]
    local price, priceSource, craftedBy = ReagentPrice(itemID)
    table.insert(result.reagents,
      { itemID = itemID, count = count, price = price, priceSource = priceSource, craftedBy = craftedBy })
    if not price then
      table.insert(result.missing, itemID)
    elseif cost then
      cost = cost + price * count
    end
  end
  if #result.missing > 0 then cost = nil end
  result.cost = cost

  if recipe.m then
    local itemID, count = recipe.m[1], ns.Yield(recipe)
    local price = AuctionPrice(itemID)
    -- Items with no sell price can't be sold to vendors.
    local sell = ns.SellValue(itemID)
    result.vendorValue = sell > 0 and sell * count or nil
    if price then
      result.ahRevenue = price * count * (1 - AH_CUT)
      -- Selling to a vendor pays more than the auction house would.
      result.belowVendor = result.vendorValue ~= nil and result.ahRevenue < result.vendorValue
      -- How many times the usual price it's listed at, when that's HighPrice() or more: it may not sell.
      local usual = ns.UsualPrice(itemID)
      result.overUsual = usual and price > usual * HighPrice() and price / usual or nil
    end
    result.revenue, result.soldTo = Sale(spellID, sellTo, crafts or 1)
    if not result.revenue and sellTo ~= "vendor" then table.insert(result.missing, itemID) end
    -- Cost and Profit are per craft of the batch (ns.Batch), so they agree with Gold/h: its buy-or-make
    -- choices, whole crafts of the materials and the auctions it buys from (AuctionCost) included.
    do
      local batch = ns.Batch(spellID, crafts or 1)
      result.batch = batch
      if batch.cost then
        result.cost = batch.cost / (crafts or 1)
        for i, node in ipairs(batch.nodes) do
          local g = result.reagents[i]
          g.price, g.craftedBy, g.node = node.cost and node.cost / node.count, node.spellID, node
          g.priceSource = node.spellID and "crafted" or select(2, BuyPrice(node.itemID))
        end
      end
    end
    if result.revenue and result.cost then
      result.profit = result.revenue - result.cost
      -- Profit per copper spent on materials, in percent: the best use of a small budget.
      if result.cost > 0 then result.margin = result.profit / result.cost * 100 end
    end
    -- Crafting to disenchant: each made item is disenchanted separately.
    local deValue, outcomes = ns.DisenchantValue(itemID, sellTo == "desafe", count * (crafts or 1))
    result.disenchant = outcomes
    if deValue then
      result.deValue = deValue * count
      if result.cost then result.deProfit = result.deValue - result.cost end
    end
  end
  return result
end

-- Market depth: every auction of each material, kept from Auctionator's full scans and from item
-- searches (Auctionator itself saves only the lowest price), so a batch's materials cost what buying
-- that many would. ProfitDB.market["realm-faction"] = { time, items = { [itemID] = rungs } }, where
-- rungs is { unit price, count, unit price, count, ..., t = when seen } by price, cheapest first. The
-- full scan event is Auctionator's, not part of its API; without it prices are Auctionator's lowest.
local materials, market = {}, nil
for _, recipe in pairs(ns.Recipes) do
  for i = 1, #recipe.r, 2 do materials[recipe.r[i]] = true end
end

local function MarketKey()
  return (GetRealmName() or "") .. "-" .. (UnitFactionGroup("player") or "")
end

-- Full scan entries -> { [itemID] = rungs }, materials only. Each entry holds the auction's
-- GetAuctionItemInfo (legacy auction house) or GetReplicateItemInfo values, which share indexes.
local function Rungs(entries)
  local counts = {}
  for _, entry in ipairs(entries) do
    local info = type(entry) == "table" and (entry.replicateInfo or entry.auctionInfo)
    info = type(info) == "table" and info
    local itemID, count, buyout = info and info[17], info and info[3], info and info[10]
    if materials[itemID] and type(count) == "number" and count > 0 and type(buyout) == "number" and buyout > 0
      and ns.VendorSupply(itemID) ~= "unlimited" then
      local price = math.ceil(buyout / count)
      counts[itemID] = counts[itemID] or {}
      counts[itemID][price] = (counts[itemID][price] or 0) + count
    end
  end
  local byItem, now = {}, time()
  for itemID, byPrice in pairs(counts) do
    local prices, rungs = {}, { t = now }
    for price in pairs(byPrice) do table.insert(prices, price) end
    table.sort(prices)
    for _, price in ipairs(prices) do
      table.insert(rungs, price)
      table.insert(rungs, byPrice[price])
    end
    byItem[itemID] = rungs
  end
  return byItem
end

local function SaveMarket(items)
  market = { time = time(), items = items }
  ProfitDB.market = ProfitDB.market or {}
  ProfitDB.market[MarketKey()] = market
end

-- Options: how many materials have auctions kept for this realm and faction, and forgetting them.
function ns.MarketCount()
  local n = 0
  for _ in pairs(market and market.items or {}) do n = n + 1 end
  return n
end
function ns.ForgetMarket()
  market = nil
  if ProfitDB.market then ProfitDB.market[MarketKey()] = nil end
  ns.Refresh()
end

-- A full scan sees every auction, so it replaces what was kept. Only the full scan that reads every
-- auction (legacy auction house, or "Use alternate slower scan mode" in Auctionator's Advanced options
-- on the modern one) fires this; the fast one sees only each item's lowest price and total.
-- Which patterns (recipe items) were on the auction house in Auctionator's latest full scan, of either
-- kind, per realm and faction: ProfitDB.patternScan[MarketKey()] = { time, items = { [itemID] = true } }.
-- Entries are auctions (auctionInfo/replicateInfo, item ID at 17) or browse results (itemKey).
local patternItems
local function SavePatternScan(entries)
  if not patternItems then
    patternItems = {}
    for _, r in pairs(ns.Recipes) do
      for i = 1, r.ri and #r.ri or 0, 2 do patternItems[r.ri[i]] = true end
    end
  end
  local present = {}
  for _, entry in ipairs(entries) do
    if type(entry) == "table" then
      local info = entry.replicateInfo or entry.auctionInfo
      local itemID = type(info) == "table" and info[17] or type(entry.itemKey) == "table" and entry.itemKey.itemID
      if patternItems[itemID] then present[itemID] = true end
    end
  end
  ProfitDB.patternScan = ProfitDB.patternScan or {}
  ProfitDB.patternScan[MarketKey()] = { time = time(), items = present }
end

local function OnFullScan(rawFullScan)
  SaveMarket(Rungs(rawFullScan))
  SavePatternScan(rawFullScan)
  ns.Refresh()
end

-- Auctionator's quick full scan (browse results, no single auctions) on the modern auction house.
local function OnQuickScan(rawScan)
  SavePatternScan(rawScan)
  ns.Refresh()
end

-- A commodity search (selecting an item in Auctionator's search results, or the selling tab) lists the
-- item's auctions by unit price, cheapest first. When not all have loaded, its rungs replace the kept ones
-- up to its dearest price (where loading may stop partway) and the kept ones above that stay.
local function OnCommoditySearch(itemID)
  if not (materials[itemID] and ns.VendorSupply(itemID) ~= "unlimited") then return end
  local rungs = { t = time() }
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if info and info.unitPrice and info.unitPrice > 0 and info.quantity and info.quantity > 0 then
      if rungs[#rungs - 1] == info.unitPrice then
        rungs[#rungs] = rungs[#rungs] + info.quantity
      else
        table.insert(rungs, info.unitPrice)
        table.insert(rungs, info.quantity)
      end
    end
  end
  if #rungs == 0 then return end
  if not market then SaveMarket({}) end
  local old = market.items[itemID]
  if old and not C_AuctionHouse.HasFullCommoditySearchResults(itemID) then
    local top = rungs[#rungs - 1]
    for i = 1, #old, 2 do
      if old[i] == top then
        rungs[#rungs] = math.max(rungs[#rungs], old[i + 1])
      elseif old[i] > top then
        table.insert(rungs, old[i])
        table.insert(rungs, old[i + 1])
      end
    end
  end
  market.items[itemID], market.time = rungs, time()
  ns.Refresh()
end

-- Material scan: searches materials one at a time through Auctionator's search queue (which waits
-- out the server's throttle and retries searches the server drops), so each one's auctions reach
-- OnCommoditySearch, as if selected in Auctionator. scan = { items, index, token } while running; a
-- material whose results don't arrive within SEARCH_TIMEOUT seconds is skipped.
local SEARCH_TIMEOUT = 10
local scan, auctionHouseOpen = nil, false

function ns.CanScanMaterials()
  return auctionHouseOpen and C_AuctionHouse and C_AuctionHouse.MakeItemKey and Auctionator.AH
    and Auctionator.AH.SendSearchQueryByItemKey and Auctionator.Constants
    and Auctionator.Constants.CommodityResultsSorts and true or false
end

-- Materials searched so far and how many in all, or nil when not scanning.
function ns.MaterialScanProgress()
  if scan then return scan.index, #scan.items end
end

function ns.StopMaterialScan()
  scan = nil
  ns.Refresh()
end

local function NextSearch()
  if not scan then return end
  scan.index = scan.index + 1
  local itemID = scan.items[scan.index]
  if not (itemID and ns.CanScanMaterials()) then return ns.StopMaterialScan() end
  local token = {}
  scan.token = token
  Auctionator.AH.SendSearchQueryByItemKey(C_AuctionHouse.MakeItemKey(itemID),
    Auctionator.Constants.CommodityResultsSorts, false)
  C_Timer.After(SEARCH_TIMEOUT, function()
    if scan and scan.token == token then NextSearch() end
  end)
  ns.Refresh()
end

-- The material scan's current search got an answer: search the next material. Deferred, so Auctionator handles the
-- same event first; once per search, whichever answer comes first.
local function Searched(itemID)
  if not (scan and scan.items[scan.index] == itemID) then return end
  local token = scan.token
  C_Timer.After(0, function()
    if scan and scan.token == token then NextSearch() end
  end)
end

-- Searches the auction materials of these recipes, and of the recipes making their materials when
-- materials may be made, skipping unlimited vendor items and items Auctionator has no price for
-- (Profit only uses auctions next to that price, see Ladder).
function ns.ScanMaterials(spellIDs)
  local items, seen = {}, {}
  local function Add(spellID)
    local recipe = ns.Recipes[spellID]
    for i = 1, #recipe.r, 2 do
      local itemID = recipe.r[i]
      if not seen[itemID] then
        seen[itemID] = true
        if ns.VendorSupply(itemID) ~= "unlimited" and AuctionPrice(itemID) then table.insert(items, itemID) end
        if ns.CraftMaterials() then
          for _, maker in ipairs(MadeBy[itemID] or {}) do Add(maker) end
        end
      end
    end
  end
  for _, spellID in ipairs(spellIDs) do Add(spellID) end
  scan = { items = items, index = 0 }
  NextSearch()
end

function ns.WatchMarket()
  market = ProfitDB.market and ProfitDB.market[MarketKey()]
  -- Errors here must not break Auctionator's own handling of the scan.
  local function Safely(handler)
    return function(data)
      local ok, err = pcall(handler, data)
      if not ok then print("|cffffd100Profit:|r couldn't read the auction house results: " .. tostring(err)) end
    end
  end
  local onFullScan = Safely(OnFullScan)
  pcall(function()
    Auctionator.EventBus:Register({ ReceiveEvent = function(_, _, rawFullScan)
      if type(rawFullScan) == "table" then onFullScan(rawFullScan) end
    end }, { Auctionator.FullScan.Events.ScanComplete })
  end)
  local onQuickScan = Safely(OnQuickScan)
  pcall(function()
    Auctionator.EventBus:Register({ ReceiveEvent = function(_, _, rawScan)
      if type(rawScan) == "table" then onQuickScan(rawScan) end
    end }, { Auctionator.IncrementalScan.Events.ScanComplete })
  end)
  if C_AuctionHouse and C_AuctionHouse.GetCommoditySearchResultInfo then
    local onSearch, events = Safely(OnCommoditySearch), CreateFrame("Frame")
    for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
      "ITEM_SEARCH_RESULTS_UPDATED" }) do
      pcall(events.RegisterEvent, events, event)
    end
    -- The material scan moves on as soon as the server answers its search, even with no auctions: Auctionator
    -- searches an empty answer again and never says it's done, which left the scan waiting SEARCH_TIMEOUT.
    events:SetScript("OnEvent", function(_, event, arg)
      if type(arg) == "number" then onSearch(arg) end
      if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then Searched(arg) end
      if event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg) == "table" then Searched(arg.itemID) end
    end)
  end
  -- Material scan: also the next search once Auctionator has any search's results (one the player starts
  -- replaces ours).
  pcall(function()
    Auctionator.EventBus:Register({ ReceiveEvent = function()
      if scan then Searched(scan.items[scan.index]) end
    end }, { Auctionator.AH.Events.CommoditySearchResultsReady, Auctionator.AH.Events.ItemSearchResultsReady })
  end)
  local house = CreateFrame("Frame")
  for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do pcall(house.RegisterEvent, house, event) end
  house:SetScript("OnEvent", function(_, event)
    auctionHouseOpen = event == "AUCTION_HOUSE_SHOW"
    if not auctionHouseOpen then scan = nil end
    ns.Refresh()
  end)
end

-- An item's kept rungs and the index of the first one to use. When Auctionator has done a full scan
-- since they were seen, its lowest price is newer, so rungs below it are gone (sold or expired).
-- nil when nothing's kept.
local function Ladder(itemID)
  local rungs = market and market.items[itemID]
  local low = rungs and AuctionPrice(itemID)
  if not low then return nil end
  local state = type(Auctionator.SavedState) == "table" and Auctionator.SavedState or {}
  local fresh = (rungs.t or 0) >= math.max(state.TimeOfLastBrowseScan or 0, state.TimeOfLastReplicateScan or 0,
    state.TimeOfLastGetAllScan or 0)
  for i = 1, #rungs, 2 do
    if fresh or rungs[i] >= low then return rungs, i end
  end
end

-- What buying `count` of an auction item costs once `from` have been bought for the same batch: its
-- auctions cheapest first (part of the last stack, pro rata), anything past them at the dearest
-- price seen. Without kept auctions, Auctionator's lowest price for all of them.
local function AuctionCost(itemID, from, count)
  local rungs, first = Ladder(itemID)
  if not rungs then
    local price = AuctionPrice(itemID)
    return price and price * count
  end
  local cost, finish, seen = 0, from + count, 0
  for i = first, #rungs, 2 do
    local price, n = rungs[i], rungs[i + 1]
    local lo, hi = math.max(from, seen), math.min(finish, seen + n)
    if hi > lo then cost = cost + (hi - lo) * price end
    seen = seen + n
    if seen >= finish then return cost end
  end
  return cost + (finish - math.max(from, seen)) * rungs[#rungs - 1]
end

-- How many of an item are listed: the kept auctions' total, else the last Auctionator scan's count
-- (its highest that day) from its price database, or nil if unknown.
function ns.Listed(itemID)
  local rungs, first = Ladder(itemID)
  if rungs then
    local count = 0
    for i = first, #rungs, 2 do count = count + rungs[i + 1] end
    return count
  end
  local ok, entry = pcall(function() return Auctionator.Database.db[tostring(itemID)] end)
  if not (ok and type(entry) == "table" and type(entry.a) == "table") then return nil end
  local day, count
  for d, n in pairs(entry.a) do
    local num = tonumber(d)
    if num and (not day or num > day) then day, count = num, n end
  end
  return count
end

-- Cheapest way to get `count` of an item: buy it, or make it with a known recipe. Unlike
-- ReagentPrice's per-item price, this counts whole crafts: 3 Bronze Bars take 2 smelts (4 bars),
-- which can cost more than buying 3. Returns { cost, buys = { { itemID, count, vendor }, ... },
-- casts = { [spellID] = crafts }, seconds, node }; node is the choice as a tree, { itemID, count,
-- cost, and when made spellID, times (crafts) and children (the materials' nodes) }; cost is nil when a price is missing, and then crafting
-- is only chosen over an unpriced purchase. seconds is the casting it takes (nil if a cast time is
-- unknown), plus SwitchSeconds() per recipe; with `lambda` > 0 (copper per second) the time counts
-- as cost when choosing, as in ReagentPrice. Auction buys cost AuctionCost after `used` (item ID ->
-- count already bought for the batch), which the chosen plan's buys are added to.
-- Picking a recipe and starting its queue; queued casts follow each other. ProfitDB.switchSeconds (Options).
local function SwitchSeconds() return ProfitDB and ProfitDB.switchSeconds or 5 end
local function Plan(itemID, count, visiting, lambda, used)
  local price, source = BuyPrice(itemID)
  if source == "auction" and price then price = AuctionCost(itemID, used[itemID] or 0, count) / count end
  local best = { cost = price and price * count, casts = {}, seconds = 0,
    buys = { { itemID = itemID, count = count, vendor = source == "vendor" } } }
  best.node = { itemID = itemID, count = count, cost = best.cost }
  local bestScore = best.cost
  local makers = MadeBy[itemID]
  if makers and ns.CraftMaterials() and not visiting[itemID] then
    visiting[itemID] = true
    for _, spellID in ipairs(makers) do
      if ns.IsKnown(spellID) then
        local recipe, buys, before = ns.Recipes[spellID], {}, {}
        for id, n in pairs(used) do before[id] = n end
        local times, cost = math.ceil(count / ns.Yield(recipe)), 0
        local casts, cast, children = { [spellID] = times }, CastSeconds(spellID), {}
        local seconds = cast and cast * times + SwitchSeconds()
        for i = 1, #recipe.r, 2 do
          local sub = Plan(recipe.r[i], recipe.r[i + 1] * times, visiting, lambda, used)
          cost = cost and sub.cost and cost + sub.cost
          seconds = seconds and sub.seconds and seconds + sub.seconds
          for _, b in ipairs(sub.buys) do table.insert(buys, b) end
          for id, n in pairs(sub.casts) do casts[id] = (casts[id] or 0) + n end
          table.insert(children, sub.node)
        end
        local score = cost and cost + ((lambda or 0) > 0 and seconds and lambda * seconds or 0)
        if cost and (not bestScore or score < bestScore) then
          best, bestScore = { cost = cost, buys = buys, casts = casts, seconds = seconds,
            node = { itemID = itemID, count = count, cost = cost, spellID = spellID, times = times, children = children } }, score
        end
        for id in pairs(used) do used[id] = before[id] end -- undo this option's buys
      end
    end
    visiting[itemID] = nil
  end
  for _, b in ipairs(best.buys) do used[b.itemID] = (used[b.itemID] or 0) + b.count end
  return best
end

-- `crafts` crafts of a recipe made as one batch, making materials where that's cheaper for the
-- amount needed (see Plan), or in "goldh" mode where that gives more gold per hour for the batch,
-- at the least one craft sells for (PlanRevenue): { cost, seconds, auction, vendor, short, nodes }. auction and vendor list
-- { itemID, count } to buy, in the order first needed; short lists auction materials needing more
-- than were listed, as { itemID, count, listed }; nodes has Plan's tree for each material, in order. seconds counts every cast (the recipe's and the
-- materials') plus SwitchSeconds() for each recipe used. cost or seconds is nil when a price or a
-- cast time is missing.
local function BuildBatch(spellID, crafts, lambda)
  local recipe, cost, casts = ns.Recipes[spellID], 0, { [spellID] = crafts }
  local byItem, auction, vendor, short, nodes, used = {}, {}, {}, {}, {}, {}
  for i = 1, #recipe.r, 2 do
    local plan = Plan(recipe.r[i], recipe.r[i + 1] * crafts, {}, lambda, used)
    table.insert(nodes, plan.node)
    cost = cost and plan.cost and cost + plan.cost
    for id, n in pairs(plan.casts) do casts[id] = (casts[id] or 0) + n end
    for _, b in ipairs(plan.buys) do
      local entry = byItem[b.itemID]
      if not entry then
        entry = { itemID = b.itemID, count = 0 }
        byItem[b.itemID] = entry
        table.insert(b.vendor and vendor or auction, entry)
      end
      entry.count = entry.count + b.count
    end
  end
  for _, m in ipairs(auction) do
    local listed = ns.Listed(m.itemID)
    if listed and m.count > listed then table.insert(short, { itemID = m.itemID, count = m.count, listed = listed }) end
  end
  local seconds = 0
  for id, n in pairs(casts) do
    local cast = CastSeconds(id)
    seconds = seconds and cast and seconds + cast * n + SwitchSeconds()
  end
  return { cost = cost, seconds = seconds, auction = auction, vendor = vendor, short = short, nodes = nodes }
end
-- What one craft of a batch of `crafts` sells for at the least, for "goldh" to plan with: the suggested price after
-- the cut (the lowest any Sell counts on the auction house) or a vendor's, and nothing when Sell: Safe would count
-- neither (it doesn't sell fast and vendors don't buy it). The same whichever Sell is chosen, so Sell changes only what
-- a batch is sold for, never how its materials are made. At the least, because a faster, dearer plan that pays more per
-- hour at one price pays more at any higher one: so whatever Sell is chosen, "goldh" never gives less gold per hour
-- than "cheapest".
local function PlanRevenue(spellID, crafts)
  local r = ns.Recipes[spellID]
  if not r.m then return nil end
  local itemID, count = r.m[1], ns.Yield(r)
  local suggest = ns.SuggestedPrice(itemID)
  local ah = suggest and suggest.price * count * (1 - AH_CUT)
  local sell = ns.SellValue(itemID)
  local vendor = sell > 0 and sell * count
  if not vendor and not SafePrice(itemID, AuctionPrice(itemID), count * crafts) then return 0 end
  return (ah or vendor) and math.min(ah or vendor, vendor or ah)
end
function ns.Batch(spellID, crafts)
  local batch = BuildBatch(spellID, crafts, 0)
  -- "goldh": charge time at the batch's rate and re-plan while the rate improves.
  local revenue = ns.CraftMode() == "goldh" and PlanRevenue(spellID, crafts)
  if revenue and batch.cost and batch.seconds and batch.seconds > 0 then
    local rate = (revenue * crafts - batch.cost) / batch.seconds
    for _ = 1, 5 do
      if rate <= 0 then break end
      local nextBatch = BuildBatch(spellID, crafts, rate)
      if not (nextBatch.cost and nextBatch.seconds and nextBatch.seconds > 0) then break end
      local nextRate = (revenue * crafts - nextBatch.cost) / nextBatch.seconds
      if nextRate <= rate + 1e-9 then break end
      batch, rate = nextBatch, nextRate
    end
  end
  return batch
end

-- Profit per hour of crafting for a batch of `crafts` (see ns.Batch), given what one craft sells
-- for. nil when the revenue, a price or a cast time is missing. `batch` reuses one already built.
function ns.PerHour(spellID, crafts, revenue, batch, extra) -- extra: seconds selling takes (ns.SellSeconds)
  batch = batch or ns.Batch(spellID, crafts)
  if not (revenue and batch.cost and batch.seconds and batch.seconds > 0) then return nil, batch end
  return (revenue * crafts - batch.cost) * 3600 / (batch.seconds + (extra or 0)), batch
end

-- What to buy for `crafts` crafts of a recipe: the auction house and vendor lists of ns.Batch.
function ns.Materials(spellID, crafts)
  local batch = ns.Batch(spellID, crafts)
  return batch.auction, batch.vendor
end

-- Lines warning about auction materials a batch needs more of than were listed (ns.Batch's short).
function ns.ShortLines(short)
  local lines = {}
  for _, s in ipairs(short) do
    table.insert(lines, string.format("|cffff4040Only %d %s listed in your last scan; this needs %d.|r",
      s.listed, ns.ItemName(s.itemID), s.count))
  end
  return lines
end

-- Replaces the Auctionator shopping list "Profit: <recipe>" with the auction house materials for
-- `crafts` crafts (see ns.Batch; `revenue` as there), and says in chat what to buy from vendors. The crafted item
-- goes last with no quantity: searching the list then refreshes its price too, since Auctionator
-- saves what its searches find. With `disenchant` (the Disenchant tab), so does what it disenchants into.
-- "Indur 20, Khamul 4" from ns.Owned's counts by character, with first names.
local function OwnedBy(by)
  local parts = {}
  for name, count in pairs(by) do table.insert(parts, (name:match("^(%S+)") or name) .. " " .. count) end
  table.sort(parts)
  return table.concat(parts, ", ")
end
ns.OwnedBy = OwnedBy

function ns.CreateShoppingList(spellID, crafts, disenchant)
  local batch = ns.Batch(spellID, crafts)
  local auction, vendor = batch.auction, batch.vendor
  local recipe = ns.Recipes[spellID]
  local name = "Profit: " .. recipe.n
  local function Names(list)
    local parts = {}
    for _, m in ipairs(list) do table.insert(parts, m.count .. "x " .. ns.ItemName(m.itemID)) end
    return table.concat(parts, ", ")
  end
  -- What you already hold (ns.Owned, as Options has it) comes off: the costs stay at market prices.
  local have = {}
  local function ToBuy(list)
    local left = {}
    for _, m in ipairs(list) do
      local owned, by = ns.Owned(m.itemID)
      if owned > 0 then
        table.insert(have, string.format("%dx %s (%s)", math.min(owned, m.count), ns.ItemName(m.itemID), OwnedBy(by)))
      end
      if m.count > owned then table.insert(left, { itemID = m.itemID, count = m.count - owned }) end
    end
    return left
  end
  auction, vendor = ToBuy(auction), ToBuy(vendor)
  local terms, listed = {}, {}
  for _, m in ipairs(auction) do
    listed[m.itemID] = true
    table.insert(terms, Auctionator.API.v1.ConvertToSearchString(addonName,
      { searchString = ns.ItemName(m.itemID), isExact = true, quantity = m.count }))
  end
  local gives = {} -- names of what it disenchants into, less the ones the list buys anyway
  if recipe.m then
    table.insert(terms, Auctionator.API.v1.ConvertToSearchString(addonName,
      { searchString = ns.ItemName(recipe.m[1]), isExact = true }))
    for _, o in ipairs(disenchant and select(2, ns.DisenchantValue(recipe.m[1])) or {}) do
      if not listed[o.itemID] then
        table.insert(gives, ns.ItemName(o.itemID))
        table.insert(terms, Auctionator.API.v1.ConvertToSearchString(addonName,
          { searchString = ns.ItemName(o.itemID), isExact = true }))
      end
    end
  end
  if #terms > 0 then Auctionator.API.v1.CreateShoppingList(addonName, name, terms) end
  if #auction > 0 then
    print(string.format("|cffffd100Profit:|r Auctionator list \"%s\" for %d craft%s: %s", name, crafts,
      crafts == 1 and "" or "s", Names(auction)))
  else
    print(string.format("|cffffd100Profit:|r %s needs nothing from the auction house.", recipe.n))
  end
  if recipe.m then
    print(string.format("|cffffd100Profit:|r The list also searches %s%s, to refresh %s.", ns.ItemName(recipe.m[1]),
      #gives > 0 and " and what it disenchants into (" .. table.concat(gives, ", ") .. ")" or "",
      #gives > 0 and "their prices" or "its price"))
  end
  if #vendor > 0 then print("|cffffd100Profit:|r From vendors: " .. Names(vendor)) end
  if #have > 0 then print("|cffffd100Profit:|r You already have: " .. table.concat(have, ", ")) end
  for _, line in ipairs(ns.ShortLines(batch.short)) do print("|cffffd100Profit:|r " .. line) end
end

-- Skill color of a recipe at this character's current skill: "red" (can't learn yet), "orange",
-- "yellow", "green", "grey", or nil when the skill or the recipe's ranges aren't known.
ns.ColorCodes = { red = "ffff4040", orange = "ffff8040", yellow = "ffffff00", green = "ff40c040", grey = "ff808080" }
-- With `skill`, at another character's skill, for a recipe they know.
function ns.Color(spellID, skill)
  local recipe, other = ns.Recipes[spellID], skill ~= nil
  skill = skill or ns.SkillLevel(recipe.p)
  if not skill then return nil end
  local learn = ns.LearnSkill(spellID)
  if learn and skill < learn and not other and not ns.IsKnown(spellID) then return "red" end
  local yellow, grey = recipe.y, recipe.g
  if not (yellow and grey) then return nil end
  if skill < yellow then return "orange" end
  if skill < (yellow + grey) / 2 then return "yellow" end
  if skill < grey then return "green" end
  return "grey"
end

-- Can this character learn it now? true, false, or nil when the learn level isn't recorded.
function ns.CanLearn(spellID)
  local skill, learn = ns.SkillLevel(ns.Recipes[spellID].p), ns.LearnSkill(spellID)
  if not (skill and learn) then return nil end
  return skill >= learn
end

-- A trainer teaches it (or probably does: "trainer_inferred").
local function Taught(spellID)
  for _, source in ipairs(ns.Sources(spellID)) do
    if source == "trainer" or source == "trainer_inferred" then return true end
  end
  return false
end

-- A pattern of the recipe is on sale: a vendor's, or in Auctionator's latest full scan.
local function PatternSold(spellID)
  local r, scan = ns.Recipes[spellID], PatternScan()
  for i = 1, r.ri and #r.ri or 0, 2 do
    local itemID = r.ri[i]
    if ns.VendorSupply(itemID) or scan and scan.items[itemID] then return true end
  end
  return false
end

-- The same, to a character with the profession.
local function Trainable(spellID) return ns.SkillLevel(ns.Recipes[spellID].p) ~= nil and Taught(spellID) end
local function PatternOnSale(spellID) return ns.SkillLevel(ns.Recipes[spellID].p) ~= nil and PatternSold(spellID) end

-- Whether the character's skill is enough to learn it. With no learn level recorded, only once its skill reaches
-- the recipe's yellow level, which is never below the learn level.
local function LearnableNow(spellID)
  local can = ns.CanLearn(spellID)
  if can ~= nil then return can end
  local recipe = ns.Recipes[spellID]
  local skill = ns.SkillLevel(recipe.p)
  return skill ~= nil and recipe.y ~= nil and skill >= recipe.y
end

-- Recipes to rank, each with its evaluation. Filters:
--   "mine"  (default, for /prof top) this character's professions: known recipes plus ones learnable now,
--           including ones whose learn level hasn't been recorded (learnable = nil)
--   "known" known recipes only
--   "available" known recipes plus ones you can learn now, in the character's professions: taught by
--           a trainer (or probably, "trainer_inferred"), or with a pattern on sale: sold by a vendor, or in
--           Auctionator's latest full scan (PatternScan), that the character's skill can learn (LearnableNow).
--   "favorites" this character's favorite recipes
--   "all"   every recipe
-- `profession` is one profession's name, a set of names (see ns.MainProfessions), or nil for all.
-- Recipes that make no item (enchants) or look unobtainable (data issues) are left out.
-- Grey recipes are kept: they can still be profitable.
-- `sellTo` is passed to ns.Evaluate.
-- How many crafts make a batch for a budget or a profit goal (`amount` copper), at the batch's own
-- prices (ns.Batch: auctions bought cheapest first, whole crafts of the materials): "spend", the most
-- whose materials cost at most `amount`; "earn", the fewest whose profit reaches it. When none does,
-- nil and why: "price" (a price is missing), "budget" (one craft costs more), "max" (it takes more than
-- MAX_CRAFTS), "market" (dearer auctions eat the profit first), "loss" (no batch makes a profit), "slow" (with Sell:
-- Safe, a batch big enough doesn't sell fast and loses at the vendor's price) or "listed"
-- (the last scan listed too few of a material; the third value is the most crafts it has them for). A batch
-- never needs more of a material than was listed (ns.Batch's short).
-- Searches from the per-craft estimate. Answers are kept while one craft's sale and cost stay the same
-- (Auctionator doesn't announce every price it saves) and until ns.ClearCraftsCache (auctions seen).
local MAX_CRAFTS = 999
ns.MAX_CRAFTS = MAX_CRAFTS
local craftsCache, stepsCache = {}, {}
function ns.ClearCraftsCache() craftsCache, stepsCache = {}, {} end
local CraftsFor
function ns.CraftsFor(spellID, sellTo, mode, amount)
  if mode == "best" then -- the size with the most profit (ns.BatchSteps)
    local steps = ns.BatchSteps(spellID, sellTo)
    if not steps then return nil, "price" end
    return steps.best, steps.why, steps.why == "listed" and 0 or nil
  end
  local one = ns.Evaluate(spellID, sellTo, 1)
  local key = table.concat({ spellID, sellTo or "", mode, amount, ns.CraftMode(), one.revenue or "",
    one.cost or "" }, ":")
  -- What one craft of n sells for: with Safe it can drop to the vendor's as the batch grows too big to sell fast.
  local function Revenue(n) return (Sale(spellID, sellTo, n)) end
  if craftsCache[key] == nil then craftsCache[key] = { CraftsFor(spellID, mode, amount, Revenue) } end
  return craftsCache[key][1], craftsCache[key][2], craftsCache[key][3]
end
function CraftsFor(spellID, mode, amount, Revenue)
  if mode == "earn" and not Revenue(1) then return nil, "price" end
  local batches = {}
  local function Batch(n)
    if not batches[n] then batches[n] = ns.Batch(spellID, n) end
    return batches[n]
  end
  local function Cost(n) return Batch(n).cost end
  local function Listed(n) return #Batch(n).short == 0 end -- enough of every material listed for n crafts
  local function Fits(n)
    local cost = Cost(n)
    if not cost or not Listed(n) then return false end
    if mode == "spend" then return cost <= amount end
    return (Revenue(n) or 0) * n - cost >= amount
  end
  -- The most crafts the listed materials allow, between lo (enough) and hi (too few).
  local function MostListed(lo, hi)
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if Listed(mid) then lo = mid else hi = mid end
    end
    return lo
  end
  -- Binary search between lo and hi, where Fits(lo) ~= Fits(hi): the last n that fits when spending,
  -- the first when earning.
  local function Between(lo, hi)
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if Fits(mid) == (mode == "spend") then lo = mid else hi = mid end
    end
    return mode == "spend" and lo or hi
  end
  local one = Cost(1)
  if not one then return nil, "price" end
  if not Listed(1) then return nil, "listed", 0 end
  if mode == "spend" then
    if not Fits(1) then return nil, "budget" end
    local n = math.max(1, math.min(MAX_CRAFTS, math.floor(amount / math.max(one, 1))))
    if not Fits(n) then return Between(1, n) end
    while n < MAX_CRAFTS do -- whole crafts can make more fit than the estimate
      local bigger = math.min(MAX_CRAFTS, n * 2)
      if not Fits(bigger) then return Between(n, bigger) end
      n = bigger
    end
    return n
  end
  if Fits(1) then return 1 end
  -- With Safe, a craft's price drops to the vendor's once the batch is too big to sell fast, so the profit can fall as
  -- the batch grows. Drop(lo, hi): the biggest size from lo below hi still sold at lo's price, when hi's is lower.
  local function Drop(lo, hi)
    local first = Revenue(lo) or 0
    if (Revenue(hi) or 0) >= first then return nil end
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if (Revenue(mid) or 0) >= first then lo = mid else hi = mid end
    end
    return lo
  end
  local each = Revenue(1) - one
  local lo, n = 1, each > 0 and math.max(2, math.min(MAX_CRAFTS, math.ceil(amount / each))) or 2
  local gained = each > 0 -- some batch tried makes a profit
  while not Fits(n) do -- dearer auctions can make it take more than the estimate, or never get there
    local cost = Cost(n)
    if not cost then return nil, "price" end
    if not Listed(n) then -- the listed materials run out first: the most they allow, if that gets there
      local most = MostListed(lo, n)
      if Fits(most) then return Between(lo, most) end
      return nil, "listed", most
    end
    local profit = (Revenue(n) or 0) * n - cost
    gained = gained or profit > 0
    -- Past a few crafts, whole crafts of the materials no longer lower the cost per craft, and
    -- dearer auctions only raise it: losing money now means never getting there.
    if n >= 8 and profit <= 0 then
      local drop = Drop(lo, n) -- a smaller batch that still sells fast may get there
      if drop and Fits(drop) then return Between(lo, drop) end
      return nil, drop and "slow" or gained and "market" or "loss"
    end
    if n >= MAX_CRAFTS then return nil, "max" end
    lo, n = n, math.min(MAX_CRAFTS, n * 2)
  end
  local drop = Drop(lo, n) -- the fewest is below the drop if any size there gets there: Between needs it monotonic
  if drop and Fits(drop) then return Between(lo, drop) end
  return Between(drop or lo, n)
end

-- Batch sizes from the market depth: where buying more gets dearer, and the size that makes the most profit (the
-- "Best batch" mode). The cost per craft changes only where an auction material's cheaper auctions run out (Ladder's
-- rungs), and only rises with the batch, so within sizes selling at one price the best is the last rung end whose
-- crafts still cost less than they sell for: a binary search over every rung end, not a few sizes. One craft's sale
-- only falls with the batch (Sell: Safe drops to the vendor's past what sells fast), so the sizes split where it
-- falls and each part is searched. Sales on the auction house (the crafted item, or with Sell: Disenchant its main
-- material) are capped at what sells in the Stock's "steady" days (ns.PaceDays()[2], with AHledger). Returns
-- { best, why, cap = { crafts, by }, paceItem, steps }, or nil for a recipe that makes no item. steps (only with
-- `rows`, for the details): up to MAX_ROWS of { from, to, each (what those crafts cost each), revenue (one craft's
-- sale), profit (the batch's, at `to`), jump = { itemID, from, to } (a material's price rising there) }, through the
-- best and one more. why, when there's no best: "price", "listed", "loss", "thin", "gold", "pace" (not one craft
-- sells in those days), "high" (it only pays at today's price, well over the usual one) or "flat" (no material gets
-- dearer with the batch: only their lowest auction is known, or vendors sell them). cap.by: "listed" (the last
-- scan's materials), "pace" or "max". An auction price well over the usual one (HighPrice, with AHledger) may not
-- hold for a batch, so the sale counts no more than that: `counted` is then { sale, today }, one craft's, and
-- `revenue(n)` is what one craft of n counts for.
local MAX_ROWS = 8
-- How much dearer one more craft can get at once before Best batch stops buying, in percent (set in Options).
ns.DEFAULT_JUMP_PCT = 10
function ns.JumpPct() return ProfitDB.jumpPct or ns.DEFAULT_JUMP_PCT end
-- The least margin, in percent of its cost, the next craft must still make (Options); it must also keep a share of
-- the first craft's (KeepMarginPct), so buying stops well before the last craft barely pays.
ns.DEFAULT_MIN_MARGIN = 10
function ns.MinMarginPct() return ProfitDB.minMarginPct or ns.DEFAULT_MIN_MARGIN end
-- The share of the first craft's margin, in percent, the next craft must keep (Options).
ns.DEFAULT_KEEP_MARGIN = 50
function ns.KeepMarginPct() return ProfitDB.keepMarginPct or ns.DEFAULT_KEEP_MARGIN end
-- The character's gold, in copper; nil where the game can't say.
function ns.Money()
  local ok, money = pcall(GetMoney)
  return ok and type(money) == "number" and money or nil
end
-- Where one more craft first costs JumpPct more than the one before: { crafts (the last before it), itemID, from, to
-- (the material that rose most, its price before and after), pct }, or nil. A craft's cost is one craft's, with each
-- auction material at the price of the auction its last unit comes from. `list`: the sizes, ascending, which include
-- every size just past a rung, so the cost only changes at them.
local function FirstJump(one, list)
  local mats, fixed = {}, one.cost
  for _, m in ipairs(one.auction) do
    local rungs, first = Ladder(m.itemID)
    if rungs then
      table.insert(mats, { itemID = m.itemID, count = m.count, rungs = rungs, at = first, seen = rungs[first + 1] })
      fixed = fixed - m.count * rungs[first]
    end
  end
  if #mats == 0 then return nil end
  local limit, prevLevel, prevN = 1 + ns.JumpPct() / 100
  for _, n in ipairs(list) do
    local level = fixed
    for _, m in ipairs(mats) do
      m.before = m.rungs[m.at]
      while m.seen < n * m.count and m.at + 2 < #m.rungs do
        m.at = m.at + 2
        m.seen = m.seen + m.rungs[m.at + 1]
      end
      level = level + m.count * m.rungs[m.at]
    end
    if prevLevel and level > prevLevel * limit then
      local jump = { crafts = prevN, pct = math.floor((level / prevLevel - 1) * 100 + 0.5) }
      local most = 0
      for _, m in ipairs(mats) do
        local rise = m.count * (m.rungs[m.at] - m.before)
        if rise > most then most, jump.itemID, jump.from, jump.to = rise, m.itemID, m.before, m.rungs[m.at] end
      end
      return jump
    end
    prevLevel, prevN = level, n
  end
end

-- An auction price, at most HighPrice over the item's usual one (AHledger).
local function UsualCap(itemID, price)
  local usual = ns.UsualPrice(itemID)
  return usual and math.min(price, usual * HighPrice()) or price
end

local function BestBatch(spellID, sellTo, one, rev1, soldTo)
  local r = ns.Recipes[spellID]
  local result = { steps = {} }
  if not (one.cost and rev1) then result.why = "price" return result end
  if #one.short > 0 then result.why = "listed" return result end
  local limit, by = MAX_CRAFTS, "max"
  local sizes, jumps, deep = { [1] = true }, {}, false
  for _, m in ipairs(one.auction) do
    local listed = ns.Listed(m.itemID)
    if listed and math.floor(listed / m.count) < limit then limit, by = math.floor(listed / m.count), "listed" end
    local rungs, first = Ladder(m.itemID)
    if rungs then
      deep = true
      local seen = 0
      for i = first, #rungs - 2, 2 do
        seen = seen + rungs[i + 1]
        local at = math.floor(seen / m.count) -- the crafts this rung and the cheaper ones last
        if at >= MAX_CRAFTS then break end
        if at >= 1 then
          sizes[at] = true
          if rungs[i + 2] > rungs[i] and not jumps[at] then
            jumps[at] = { itemID = m.itemID, from = rungs[i], to = rungs[i + 2] }
          end
        end
        sizes[at + 1] = true
      end
    end
  end
  -- Sold on the auction house without Safe (with Safe the sale falls to the vendor's by itself): no more than sells in
  -- the steady days, after what's listed (as ns.PaceTier counts).
  local saleItem, perCraft = r.m[1], ns.Yield(r)
  if soldTo == "disenchant" then
    local main, each = ns.DisenchantMain(r.m[1])
    saleItem, perCraft = main, each and each * perCraft
  end
  local pace = saleItem and perCraft and perCraft > 0 and ns.Pace(saleItem)
  -- Sold on the auction house with no sales data: nothing says how many sell (the details say so).
  result.blind = not pace and (soldTo == "auction" or soldTo == "disenchant")
  if pace and (soldTo == "auction" or soldTo == "disenchant") and sellTo ~= "safe" and sellTo ~= "desafe" then
    local n = pace.perDay > 0 and math.ceil((pace.perDay * ns.PaceDays()[2] - pace.listed) / perCraft) - 1 or 0
    result.paceItem = soldTo == "disenchant" and saleItem or nil
    if n < 1 then result.why = "pace" return result end
    if n < limit then limit, by = n, "pace" end
  end
  result.cap = { crafts = limit, by = by }
  -- The share of an auction sale counted (Safe caps its own), and the vendor's where Highest would take it instead.
  local keep, floor = 1, 0
  if sellTo == "disenchant" then
    local value, outcomes = ns.DisenchantValue(r.m[1])
    local capped = 0
    for _, o in ipairs(outcomes) do
      capped = capped + o.chance / 100 * (o.min + o.max) / 2 * UsualCap(o.itemID, o.price) * (1 - AH_CUT)
    end
    if value > 0 then keep = capped / value end
  elseif soldTo == "auction" and sellTo ~= "safe" then
    local price = AuctionPrice(r.m[1])
    keep = UsualCap(r.m[1], price) / price
    if sellTo == "highest" then floor = ns.SellValue(r.m[1]) * ns.Yield(r) end
  end
  local function Revenue(n) return math.max((Sale(spellID, sellTo, n) or 0) * keep, floor) end
  result.revenue = Revenue
  local today = rev1
  rev1 = Revenue(1)
  if rev1 < today then result.counted = { sale = rev1, today = today } end
  -- Where one craft's sale falls: the last size of each price, found by bisection.
  local n, ends = 1, {}
  while n <= limit do
    local rev, lo, hi = Revenue(n), n, limit
    if Revenue(hi) < rev then
      while hi - lo > 1 do
        local mid = math.floor((lo + hi) / 2)
        if Revenue(mid) >= rev then lo = mid else hi = mid end
      end
    else
      lo = hi
    end
    sizes[n], sizes[lo], ends[lo] = true, true, true
    n = lo + 1
  end
  local list = {}
  for s in pairs(sizes) do if s <= limit then table.insert(list, s) end end
  table.sort(list)
  result.sizes, result.jumps = list, jumps
  -- Stop buying before the first big jump in what a craft costs.
  local jump = FirstJump(one, list)
  local search = list
  if jump then
    result.jump, search = jump, {}
    for _, s in ipairs(list) do if s <= jump.crafts then table.insert(search, s) end end
  end
  local batches = {}
  local function Cost(s)
    batches[s] = batches[s] or ns.Batch(spellID, s)
    return #batches[s].short == 0 and batches[s].cost or nil
  end
  -- The margin each further craft needs: the share of the first's kept, at least the least set.
  local least = ns.MinMarginPct() / 100
  local firstMargin = one.cost > 0 and (rev1 - one.cost) / one.cost or math.huge
  result.firstMargin, result.need = firstMargin, math.max(least, firstMargin * ns.KeepMarginPct() / 100)
  if firstMargin < least then
    -- "high": it would pay at today's price; else as today's price has it
    result.why = today >= one.cost * (1 + least) and "high" or today > one.cost and "thin" or "loss"
    return result
  end
  local most = 1 / (1 + result.need) -- the dearest a craft may cost, as a share of what it sells for
  local bestProfit
  local list = search
  local i = 1
  while i <= #list do
    local rev = Revenue(list[i])
    if rev <= 0 then break end
    local j = i -- this price's last size
    while j < #list and not ends[list[j]] do j = j + 1 end
    -- The last size whose crafts since the size before still make the margin needed.
    local function Pays(k)
      local hi, lo = Cost(list[k]), k > 1 and Cost(list[k - 1]) or 0
      -- a hair over, so crafts costing the same as the first still pay when all of its margin must be kept
      return hi and lo and (hi - lo) / (list[k] - (k > 1 and list[k - 1] or 0)) <= rev * most * (1 + 1e-9)
    end
    if i > 1 and not Pays(i) then break end -- a lower sale from here on: no further crafts pay
    local a, b = i, j
    while a < b do
      local mid = math.ceil((a + b) / 2)
      if Pays(mid) then a = mid else b = mid - 1 end
    end
    local cost = Cost(list[a])
    local profit = cost and rev * list[a] - cost
    if profit and profit > 0 and (not bestProfit or profit > bestProfit) then result.best, bestProfit = list[a], profit end
    i = j + 1
  end
  -- No more than the character's gold buys.
  local money = ns.Money()
  if result.best and money and Cost(result.best) > money then
    if Cost(1) > money then result.best, result.why = nil, "gold" return result end
    local lo, hi = 1, result.best
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if Cost(mid) <= money then lo = mid else hi = mid end
    end
    result.best, result.stop = lo, "gold"
    local sizes = {} -- the details' table lists it too (its own copy: `list` may be this table)
    for _, s in ipairs(result.sizes) do if s ~= lo then table.insert(sizes, s) end end
    table.insert(sizes, lo)
    table.sort(sizes)
    result.sizes = sizes
  end
  if not deep and by ~= "pace" then result.best, result.why, result.stop = nil, "flat", nil
  elseif not result.best then result.why = "loss"
  elseif not result.stop then
    result.stop = jump and result.best == jump.crafts and "jump" or result.best == limit and by or "margin"
  end
  if result.stop == "margin" then -- the next size's margin, for the details
    for k, s in ipairs(list) do
      if s == result.best and list[k + 1] then
        local hi, lo = Cost(list[k + 1]), Cost(s)
        local each = hi and lo and (hi - lo) / (list[k + 1] - s)
        local rev = Revenue(list[k + 1])
        result.nextMargin = each and each > 0 and (rev - each) / each
      end
    end
  end
  return result
end

-- The details' rows: sizes through the best and the one after it (or the first few without a best), spread over them.
local function BatchRows(spellID, result)
  local list, rows = result.sizes, {}
  local top = math.min(#list, MAX_ROWS - 1) -- the best's index, else the first few
  for k, s in ipairs(list) do if s == result.best then top = k end end
  local picks, seen = {}, {}
  local function Pick(k) if not seen[k] then seen[k] = true table.insert(picks, k) end end
  for k = 1, MAX_ROWS - 1 do Pick(math.max(1, math.floor(top * k / (MAX_ROWS - 1)))) end
  Pick(math.min(#list, top + 1))
  local prevN, prevCost = 0, 0
  for _, k in ipairs(picks) do
    local n = list[k]
    local batch = ns.Batch(spellID, n)
    if not batch.cost or #batch.short > 0 then break end
    local revenue = result.revenue(n)
    local profit = revenue * n - batch.cost
    local step = { from = prevN + 1, to = n, each = (batch.cost - prevCost) / (n - prevN), revenue = revenue,
      profit = profit, jump = result.jumps[prevN] }
    local prev = rows[#rows]
    -- Rows alike are one, but not past the best: its row ends at it.
    if prev and not step.jump and math.abs(prev.each - step.each) < 1 and prev.revenue == revenue
      and prev.to ~= result.best then
      prev.to, prev.profit = n, profit
    else
      table.insert(rows, step)
    end
    prevN, prevCost = n, batch.cost
  end
  return rows
end

function ns.BatchSteps(spellID, sellTo, rows)
  local r = ns.Recipes[spellID]
  if not (r and r.m) then return nil end
  local one, rev1, soldTo = ns.Batch(spellID, 1), Sale(spellID, sellTo, 1)
  local key = table.concat({ spellID, sellTo or "", ns.CraftMode(), ns.JumpPct(), ns.MinMarginPct(), ns.KeepMarginPct(),
    math.floor((ns.Money() or 0) / 10000), rev1 or "", one.cost or "" }, ":")
  local result = stepsCache[key]
  if not result then
    result = BestBatch(spellID, sellTo, one, rev1, soldTo)
    stepsCache[key] = result
  end
  if rows and result.sizes and not result.rows then result.rows, result.steps = true, BatchRows(spellID, result) end
  return result
end

-- With `crafts`, each row also gets perHour, short and seconds for a batch of that many (see ns.PerHour).
-- `crafts` may instead be { mode = "spend" | "earn", amount = copper }: each row's batch is then
-- ns.CraftsFor's, in e.crafts (nil when none fits, with why in e.noBatch; the row is priced for 1 craft,
-- without a batch). A set number of crafts the listed materials can't supply has no batch either
-- (e.noBatch "listed"); e.mostCrafts is then how many they can.
function ns.Rank(filter, profession, search, sellTo, crafts)
  filter = filter or "mine"
  search = search and search ~= "" and search:lower() or nil
  local rows = {}
  for spellID, recipe in pairs(ns.Recipes) do
    local include = recipe.m and not recipe.x
      and (not profession or recipe.p == profession or (type(profession) == "table" and profession[recipe.p]))
      and (not search or recipe.n:lower():find(search, 1, true))
      -- the Disenchant tab lists only what disenchants
      and (sellTo ~= "disenchant" and sellTo ~= "desafe" or ns.DisenchantSkill(recipe.m[1]) ~= nil)
    if include and filter ~= "all" then
      local known = ns.IsKnown(spellID)
      if filter == "known" then
        include = known
      elseif filter == "characters" then
        include = known or ns.KnownByOther(spellID) ~= nil
      elseif filter == "favorites" then
        include = ns.IsFavorite(spellID)
      elseif filter == "available" then
        include = known or (Trainable(spellID) or PatternOnSale(spellID)) and LearnableNow(spellID)
      else
        include = ns.SkillLevel(recipe.p) ~= nil and (known or ns.CanLearn(spellID) ~= false)
      end
    end
    if include then
      local n = crafts
      local why, most
      if type(crafts) == "table" then n, why, most = ns.CraftsFor(spellID, sellTo, crafts.mode, crafts.amount) end
      local e = ns.Evaluate(spellID, sellTo, n or 1)
      e.known, e.canLearn, e.color = ns.IsKnown(spellID), ns.CanLearn(spellID), ns.Color(spellID)
      if filter == "characters" and not e.known then -- another character's: who, at their skill
        local skill
        e.crafter, skill = ns.KnownByOther(spellID)
        e.color = ns.Color(spellID, skill)
      end
      e.key, e.name, e.crafts, e.noBatch, e.mostCrafts = spellID, recipe.n, n, why, most
      if sellTo == "disenchant" or sellTo == "desafe" then -- the Disenchant tab's Enchanting column
        e.deCan, e.enchanting, e.deWho, e.deBop = ns.WhoDisenchants(recipe.m[1], spellID)
      end
      e.confidence = recipe.m and ns.Confidence(spellID, e, n or 1, sellTo)
      local saleItem, saleCount = recipe.m and ns.SaleItem(e, n or 1)
      local pace = saleItem and ns.Pace(saleItem, saleCount)
      e.stock = pace and pace.days
      if n then
        local batch
        e.perHour, batch = ns.PerHour(spellID, n, e.revenue, e.batch, ns.SellSeconds(e, n))
        e.short, e.seconds = #batch.short > 0, batch.seconds and batch.seconds + ns.SellSeconds(e, n)
        if e.short then -- a set number of crafts (ns.CraftsFor's batches never run short)
          e.crafts, e.noBatch, e.perHour, e.mostCrafts = nil, "listed", nil, n
          for _, s in ipairs(batch.short) do e.mostCrafts = math.min(e.mostCrafts, math.floor(s.listed * n / s.count)) end
        end
      end
      table.insert(rows, e)
    end
  end
  return rows
end

-- Upgrades and Disenchant from AH list only gear Auctionator saw today: it keeps an item's price after its
-- auctions are gone.
local function SeenToday(itemID) return AuctionAge(itemID) == 0 end

-- Item IDs Auctionator has prices for. Reads its price database, which isn't part of its API,
-- so fall back to every item in our data if that changes. Second value: true if from Auctionator.
local function PricedItemIDs()
  local ok, db = pcall(function() return Auctionator.Database.db end)
  if ok and type(db) == "table" then
    local ids = {}
    for key in pairs(db) do
      local id = type(key) == "string" and tonumber(key:match("^(%d+)$"))
      if id then table.insert(ids, id) end
    end
    return ids, true
  end
  local ids = {}
  for _, de in pairs(ns.Disenchant) do
    for _, itemID in ipairs(de.i) do table.insert(ids, itemID) end
  end
  return ids, false
end

-- Items not loaded yet are requested once; GET_ITEM_INFO_RECEIVED refreshes the window.
local requested = {}
local function RequestItem(itemID)
  if requested[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  requested[itemID] = true
  pcall(C_Item.RequestLoadItemDataByID, itemID)
end

-- Names are kept once the game has given them: it drops data of items it hasn't used lately, and a name
-- would turn back into "item:<id>" on the next redraw.
local itemNames = {}
function ns.ItemDisplayName(itemID)
  if itemNames[itemID] then return itemNames[itemID] end
  local ok, name = pcall(GetItemInfo, itemID)
  if ok and name then itemNames[itemID] = name return name end
  return ns.ItemName(itemID)
end

-- Materials SkillUp Forever's Enchanting route still needs (more than you hold), as a set: its API's reagents for the
-- route to the targets on its route page. Empty without SkillUp or an Enchanting route.
local function RouteNeeds()
  local needs = {}
  if not (ns.Uses("SkillUpForever") and SkillUpForever.API.Professions) then return needs end
  local ok, list = pcall(SkillUpForever.API.Professions, { steps = 1, recipes = 1 })
  for _, entry in ipairs(ok and type(list) == "table" and list or {}) do
    if entry.name == "Enchanting" then
      for _, reagent in ipairs(entry.reagents or {}) do
        if (reagent.need or 0) > (reagent.have or 0) then needs[reagent.itemID] = true end
      end
    end
  end
  return needs
end

-- Gear on the auction house worth more disenchanted than it costs, for an enchanter. Each row:
-- { key, itemID, name, cost (auction price), deValue, profit, skill, gives }. gives: what it disenchants into, by
-- name, in green what SkillUp Forever's Enchanting route still needs (RouteNeeds). Leaves out items needing
-- more Enchanting skill than the character has; their count is the second value.
function ns.DisenchantDeals(search)
  search = search and search ~= "" and search:lower() or nil
  local enchanting = ns.SkillLevel("Enchanting") or 0
  local rows, tooHigh, needs = {}, 0, RouteNeeds()
  for _, itemID in ipairs((PricedItemIDs())) do
    local bracket, loading
    if SeenToday(itemID) then bracket, loading = FindBracket(itemID) end
    if loading then RequestItem(itemID) end
    local price = bracket and AuctionPrice(itemID)
    local deValue, outcomes
    if price then deValue, outcomes = ns.DisenchantValue(itemID) end
    if deValue and deValue > price then
      local skill = ns.Disenchant[bracket].s
      local name = ns.ItemDisplayName(itemID)
      if skill and skill > enchanting then
        tooHigh = tooHigh + 1
      elseif not search or name:lower():find(search, 1, true) then
        local gives = {}
        for _, o in ipairs(outcomes) do
          local mat = ItemName(o.itemID)
          table.insert(gives, needs[o.itemID] and ("|cff40c040" .. mat .. "|r") or mat)
        end
        table.insert(rows, { key = "item:" .. itemID, itemID = itemID, name = name, cost = price, deValue = deValue,
          profit = deValue - price, skill = skill, gives = table.concat(gives, ", ") })
      end
    end
  end
  return rows, tooHigh
end

-- For a local patch to SkillUp Forever (tools/skillup_patch.lua), which counts a craft's disenchant value in its
-- routes: what disenchanting one item gives, only if this character's Enchanting skill can disenchant it, every
-- material has a price and disenchanting isn't hidden in Options. The patch sets ProfitSkillUpPatched.
ProfitAPI = {
  DisenchantValue = function(itemID)
    local bracket, loading = FindBracket(itemID)
    if loading then RequestItem(itemID) end
    local need, skill = bracket and ns.Disenchant[bracket].s, ns.SkillLevel("Enchanting")
    if not (need and skill and skill >= need and ns.ShowDisenchant()) then return nil end
    return (ns.DisenchantValue(itemID))
  end,
}

-- Breakdown of buying one item to disenchant, as display lines.
function ns.DisenchantLines(itemID)
  local lines = {}
  local function add(fmt, ...) table.insert(lines, string.format(fmt, ...)) end
  local price, skill = AuctionPrice(itemID), ns.DisenchantSkill(itemID)
  local value, outcomes = ns.DisenchantValue(itemID)
  add("|cffffd100%s|r", ns.ItemDisplayName(itemID))
  add("Enchanting skill to disenchant: %s", skill or "unknown")
  add("Auction price: %s", FormatMoney(price))
  add(" ")
  add("Disenchants into:")
  for _, o in ipairs(outcomes or {}) do
    add("  %s%% %sx %s: %s each", o.chance, o.min == o.max and o.min or (o.min .. "-" .. o.max),
      ItemName(o.itemID), FormatMoney(o.price))
  end
  add("Disenchant value (after cut): %s", FormatMoney(value))
  add("Profit: %s", FormatMoney(value and price and value - price))
  add(" ")
  add("Click the item with the auction house open to search for it.")
  return lines
end

-- Upgrades: the ways to upgrade each of your characters' gear, buying it on the auction house or crafting it, from
-- Forever Leveling BiS's gains (its public API, ForeverLevelingBiS_API, version 2). BiS scores only for the character
-- logged in, so each character's gains are kept in its entry (ns.AllCharacters): gearGains[itemID] = { gain, pct,
-- lighter }, for gear seen on the auction house today and gear any of your characters makes or can learn to, scored
-- a few seconds after login, when BiS says something changed, and while the tab is open; gearScanned is when. Only
-- items not scored yet for the gear worn (GearKey) are scored again, unless the gear changed. craftedGains: the same
-- from the tab's earlier version, until the character logs in. Other characters' gains are as of their last login; prices and crafters are today's.
-- lighter: lighter armor than the character's class wears, which BiS's "Armor type: Class type" leaves out.
function ns.UpgradesAvailable() return ns.Uses("ForeverLevelingBiS") end

local MIN_GAIN = 0.05 -- the gain BiS's tooltips show as an upgrade
local SKILL_UP = { orange = true, yellow = true, green = true }

-- The gain as a share of what the item replaces, as BiS's tooltip shows it ("+6.1 (+8%)"): what it
-- replaces scores the item's score less the gain. nil for an empty slot (nothing to compare with).
local function GainPercent(item, gain) -- item: an item ID or link
  local ok, score = pcall(ForeverLevelingBiS_API.ScoreItem, item)
  local base = ok and type(score) == "number" and gain and score - gain
  return base and base > 0 and gain / base * 100 or nil
end

local function SlotName(itemID)
  local ok, _, _, _, equipLoc = pcall(GetItemInfoInstant, itemID)
  return ok and equipLoc and _G[equipLoc] or "?"
end

-- Items Auctionator prices per random suffix too ("gr:<id>:of the Bear"); their plain price is for any suffix.
local function SuffixedItemIDs()
  local ids = {}
  local ok, db = pcall(function() return Auctionator.Database.db end)
  if ok and type(db) == "table" then
    for key in pairs(db) do
      local id = type(key) == "string" and tonumber(key:match("^gr:(%d+):"))
      if id then ids[id] = true end
    end
  end
  return ids
end

-- Items with a random suffix are scored once per suffix seen on the auction house today, keyed "<itemID>:<label>"
-- ("2578:of the Bear") in a character's gains, each priced at its own: Auctionator keeps a price per suffix,
-- "gr:<itemID>:<label>". To score one, BiS needs a link with the suffix's bonus ID, which Auctionator's Forever suffix
-- tables give for each label (not its API, so only while they're there): { [label] = { bonusID, ... } }, two for
-- "of Intellect", "of Spirit" and "of Stamina": an item takes only one of them, and BiS scores it with the other as
-- if it had no suffix.
local suffixBonuses
local function SuffixBonuses()
  if suffixBonuses then return suffixBonuses end
  local ok, ids, labels = pcall(function()
    return Auctionator.Utilities.SuffixBonusIDs, Auctionator.Utilities.SuffixLabels
  end)
  suffixBonuses = {}
  if ok and type(ids) == "table" and type(labels) == "table" then
    for bonusID, index in pairs(ids) do
      local label = labels[index]
      if label then
        suffixBonuses[label] = suffixBonuses[label] or {}
        table.insert(suffixBonuses[label], bonusID)
      end
    end
  end
  return suffixBonuses
end

-- A gains key's item ID and suffix label (nil for an item without one).
local function KeyItem(key)
  if type(key) == "number" then return key end
  local id, label = key:match("^(%d+):(.+)$")
  return tonumber(id), label
end

-- The link BiS scores an item with a random suffix by: the game's, once it has loaded it, else the item string.
local function SuffixLink(itemID, bonusID)
  local itemString = string.format("item:%d::::::::::::1:%d", itemID, bonusID)
  local ok, _, link = pcall(GetItemInfo, itemString)
  return ok and link or itemString
end

-- Auctionator's price for an item with a suffix, and whether it saw it today.
local function SuffixPrice(itemID, label)
  local key = "gr:" .. itemID .. ":" .. label
  local ok, price, age = pcall(function()
    return Auctionator.Database:GetPrice(key), Auctionator.Database:GetPriceAge(key)
  end)
  return ok and price or nil, ok and age == 0
end

-- The suffixed items Auctionator saw today, as gains keys.
local function SuffixKeysToday()
  local keys = {}
  if not next(SuffixBonuses()) then return keys end
  local ok, db = pcall(function() return Auctionator.Database.db end)
  if not (ok and type(db) == "table") then return keys end
  for key in pairs(db) do
    local id, label
    if type(key) == "string" then id, label = key:match("^gr:(%d+):(.+)$") end
    if id and SuffixBonuses()[label] and select(2, SuffixPrice(id, label)) then
      table.insert(keys, id .. ":" .. label)
    end
  end
  return keys
end

-- Whether a character at `skill` in the recipe's profession can learn it now: a trainer teaches it or its pattern is
-- on sale, and the skill is enough (as LearnableNow).
local function LearnableBy(spellID, skill)
  local learn, recipe = ns.LearnSkill(spellID), ns.Recipes[spellID]
  local enough = learn and skill >= learn or not learn and recipe.y ~= nil and skill >= recipe.y
  return enough and (Taught(spellID) or PatternSold(spellID))
end

-- The recipes that make each item: { [itemID] = { spellID, ... } }.
local makers
local function Makers()
  if not makers then
    makers = {}
    for spellID, recipe in pairs(ns.Recipes) do
      if recipe.m and not recipe.x then
        makers[recipe.m[1]] = makers[recipe.m[1]] or {}
        table.insert(makers[recipe.m[1]], spellID)
      end
    end
  end
  return makers
end

local function Before(a, b) -- lists of numbers, compared in order
  for i = 1, #a do if a[i] ~= b[i] then return a[i] < b[i] end end
  return false
end

-- Which of your characters crafts a recipe's item for `wearer`: { name, known, skill, color, order }, or nil. The
-- wearer first (the only one when the item binds on pickup), then who knows it over who'd learn it (with
-- `available`), then who still gets skill from it, then the highest skill.
local function Crafter(spellID, wearer, available, bop)
  local p, best = ns.Recipes[spellID].p, nil
  for name, entry in pairs(ns.AllCharacters()) do
    local skill = entry.skills and entry.skills[p]
    local known = skill and entry.known and entry.known[p] and entry.known[p][spellID] == true or false
    if skill and (not bop or name == wearer) and (known or available and LearnableBy(spellID, skill)) then
      local c = { name = name, known = known, skill = skill, color = ns.Color(spellID, skill) }
      c.order = { name == wearer and 0 or 1, known and 0 or 1, SKILL_UP[c.color] and 0 or 1, -skill }
      if not best or Before(c.order, best.order) then best = c end
    end
  end
  return best
end

-- Whether items are scored both ways for lighter armor: through BiS's own "Armor type: Class type" setting
-- (ForeverLevelingBiSDB.classArmorOnly), which isn't part of its API, so only while it's there.
function ns.UpgradeArmorSwitch()
  return type(ForeverLevelingBiSDB) == "table" and type(ForeverLevelingBiSDB.classArmorOnly) == "boolean"
end

-- BiS's gain for an item with any armor type, whether only lighter armor makes it one, and whether it's loading:
-- scored with "Class type" off and on, the player's setting put back right after. The player's setting goes first:
-- BiS keeps the gear it compares with (the best in the bags, for some specs) under it.
local function GearGain(item) -- an item ID or link
  if not ns.UpgradeArmorSwitch() then
    local ok, gain, loading = pcall(ForeverLevelingBiS_API.GetGain, item)
    return ok and gain, false, ok and loading
  end
  local db = ForeverLevelingBiSDB
  local was = db.classArmorOnly
  local ok, gain, loading = pcall(ForeverLevelingBiS_API.GetGain, item)
  db.classArmorOnly = not was
  local okOther, other, otherLoading = pcall(ForeverLevelingBiS_API.GetGain, item)
  db.classArmorOnly = was
  if not (ok and okOther) then return nil, false, false end
  local any, class = gain, other -- not `was and gain or other`: a nil gain would fall through to the other
  if was then any, class = other, gain end
  return any, any and class == nil, loading or otherLoading
end

-- What this character's gains depend on: level, BiS's spec and weapon setup, and the worn gear.
local function GearKey()
  local ok, spec, setup = pcall(ForeverLevelingBiS_API.GetSpec)
  local parts = { UnitLevel("player"), ok and tostring(spec) or "", ok and tostring(setup) or "" }
  for slot = 1, 19 do parts[#parts + 1] = GetInventoryItemLink("player", slot) or "" end
  return table.concat(parts, "|")
end

-- queue: items still to score; next: the gains a full scan builds (nil: scoring into the character's own); waiting:
-- items scored once they load; total: queued; key: the GearKey scored for; scored[itemID]: the key it was scored
-- for; craftable: the gear your characters make or can learn to, from the last full scan.
local scan = { waiting = {}, waitingBy = {}, scored = {}, wearable = {} }
local notGear = {}

-- The hand items only one of BiS's weapon setups holds. BiS judges one that the chosen setup doesn't hold against what
-- you wear (a two-hander for a Protection warrior), so it can be a gain; Upgrades leaves those out.
local SETUP_ONLY = { INVTYPE_2HWEAPON = "twohand", INVTYPE_SHIELD = "shield", INVTYPE_HOLDABLE = "held",
  INVTYPE_WEAPONOFFHAND = "dualwield" }

local function ScoreGear(key)
  local itemID, label = KeyItem(key)
  if notGear[itemID] then return end
  local okInstant, _, _, _, equipLoc, _, class = pcall(GetItemInfoInstant, itemID)
  if okInstant and class and class ~= ITEM_CLASS_WEAPON and class ~= ITEM_CLASS_ARMOR then
    notGear[itemID] = true
    return
  end
  local me = ns.AllCharacters()[ns.MyName()]
  local gains = scan.next or me and me.gearGains
  if not gains then return end
  local okSpec, _, setup = pcall(ForeverLevelingBiS_API.GetSpec)
  local only = okInstant and SETUP_ONLY[equipLoc]
  if only and okSpec and setup and only ~= setup then
    scan.waiting[key], scan.scored[key], gains[key] = nil, scan.key, nil
    return
  end
  local function Wait()
    scan.waiting[key] = true
    scan.waitingBy[itemID] = scan.waitingBy[itemID] or {}
    scan.waitingBy[itemID][key] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  end
  -- A suffix only for an item the character can wear at all (wearable: per item, for the gear scored for).
  if label and scan.wearable[itemID] == nil then
    local base, _, waiting = GearGain(itemID)
    if waiting then return Wait() end
    scan.wearable[itemID] = base ~= nil
  end
  if label and not scan.wearable[itemID] then
    scan.waiting[key], scan.scored[key], gains[key] = nil, scan.key, nil
    return
  end
  -- With a suffix that has two bonus IDs, the item's (the higher gain).
  local gain, lighter, loading, item = nil, nil, false, itemID
  for _, bonusID in ipairs(label and SuffixBonuses()[label] or { false }) do
    local link = bonusID and SuffixLink(itemID, bonusID) or itemID
    local g, l, waiting = GearGain(link)
    loading = loading or waiting
    if g and (not gain or g > gain) then gain, lighter, item = g, l, link end
  end
  if loading then return Wait() end
  if not label then scan.wearable[itemID] = gain ~= nil end
  scan.waiting[key], scan.scored[key] = nil, scan.key
  gains[key] = gain and gain >= MIN_GAIN and { gain, GainPercent(item, gain) or false, lighter or nil } or nil
end

-- An item the scan waited for has loaded: score it.
function ns.UpgradeItemLoaded(itemID)
  local keys = scan.waitingBy[itemID]
  if not keys then return end
  scan.waitingBy[itemID] = nil
  for key in pairs(keys) do
    if scan.waiting[key] then ScoreGear(key) end
  end
  ns.Refresh()
end

local function ScanStep()
  local me = ns.AllCharacters()[ns.MyName()]
  if not (scan.queue and me) then scan.queue, scan.next, scan.running = nil, nil, nil return end
  for _ = 1, 25 do -- a few items per frame: scoring makes the game load them
    local itemID = table.remove(scan.queue)
    if not itemID then
      if scan.next then
        me.gearGains, scan.next = scan.next, nil
        me.craftedGains, me.craftedScanned = nil, nil -- the tab's earlier version
      end
      me.gearScanned, scan.queue, scan.running = time(), nil, nil
      ns.Refresh()
      return
    end
    ScoreGear(itemID)
  end
  C_Timer.After(0.1, ScanStep)
end

-- Scores, for this character, the gear seen on the auction house today and the gear any of your characters makes or
-- can learn to, `delay` seconds from now (5 by default; once for several calls): everything when the gear worn
-- changed (or nothing was scored yet), else only what isn't scored yet.
function ns.ScanUpgrades(delay)
  if scan.pending or not (ns.Uses("ForeverLevelingBiS") and ForeverLevelingBiS_API.GetGain) then return end
  scan.pending = true
  C_Timer.After(delay or 5, function()
    scan.pending = false
    local me = ns.AllCharacters()[ns.MyName()]
    if not me then return end
    local key = GearKey()
    local full = key ~= scan.key or not me.gearGains
    if full or not scan.craftable then
      scan.craftable = {}
      local characters = ns.AllCharacters()
      for itemID, spellIDs in pairs(Makers()) do
        local found = false
        for _, spellID in ipairs(spellIDs) do
          local p = ns.Recipes[spellID].p
          for _, entry in pairs(characters) do
            local skill = entry.skills and entry.skills[p]
            if skill and (entry.known and entry.known[p] and entry.known[p][spellID] == true
              or LearnableBy(spellID, skill)) then found = true break end
          end
          if found then break end
        end
        if found then table.insert(scan.craftable, itemID) end
      end
    end
    local queue, seen = {}, {}
    local function Add(item) -- a gains key
      if not (seen[item] or notGear[item] or scan.waiting[item]) and (full or scan.scored[item] ~= key) then
        seen[item] = true
        table.insert(queue, item)
      end
    end
    for _, itemID in ipairs((PricedItemIDs())) do
      if SeenToday(itemID) then Add(itemID) end
    end
    for _, itemID in ipairs(scan.craftable) do Add(itemID) end
    for _, key in ipairs(SuffixKeysToday()) do Add(key) end
    if full then
      scan.key, scan.queue, scan.next, scan.total, scan.wearable = key, queue, {}, #queue, {}
    elseif #queue == 0 or scan.running then -- a scan running gets to the rest next time
      return
    else
      scan.queue, scan.total = queue, #queue
    end
    if scan.running then return end
    scan.running = true
    ScanStep()
  end)
end

-- The items the scan still has to score and how many it started with; nil when it isn't scanning.
function ns.UpgradeScanProgress()
  if scan.queue then return #scan.queue, scan.total end
end

-- The ways to upgrade your characters' gear: a row for each item that's an upgrade for one of them, from the auction
-- house (on it today) and from a crafter (Crafter), so an item can have two; an item with random suffixes gets a
-- row for each suffix on the auction house instead of its own (only when it's crafted, or when there are no suffix
-- prices: then random, its gain without one). Each row: { key, itemID, name, slot, wearer, gain, pct, lighter,
-- suffix (the label), random, cost (auction price or one craft's cost; nil when unknown), perGold (gain per
-- gold of it), source ("auction" or "craft"), and for a craft spellID, crafter, known (false: learn it first),
-- skill, color, bop, and price (the auction price, when it's on the auction house too) }.
-- opts: available (recipes your characters can learn now too), anyArmor (lighter armor than the wearer's class too),
-- cheapest (where an item can be bought or crafted, only the cheaper way, but crafting stays when it gives skill).
function ns.Upgrades(search, opts)
  search = search and search ~= "" and search:lower() or nil
  opts = opts or {}
  local rows, suffixed, perSuffix = {}, SuffixedItemIDs(), next(SuffixBonuses()) ~= nil
  for wearer, entry in pairs(ns.AllCharacters()) do
    for gainsKey, scored in pairs(entry.gearGains or entry.craftedGains or {}) do
      local itemID, label = KeyItem(gainsKey)
      local name = ns.ItemDisplayName(itemID) .. (label and " " .. label or "")
      if (not search or name:lower():find(search, 1, true)) and (opts.anyArmor or not scored[3]) then
        local function Row(source, cost)
          return { key = "item:" .. gainsKey .. ":" .. wearer .. ":" .. source, itemID = itemID, name = name,
            slot = SlotName(itemID), wearer = wearer, gain = scored[1], pct = scored[2] or nil, lighter = scored[3],
            suffix = label, random = not label and suffixed[itemID] or nil, cost = cost,
            perGold = cost and cost > 0 and scored[1] / cost * 10000 or nil, source = source }
        end
        local price
        if label then
          local suffixPrice, today = SuffixPrice(itemID, label)
          price = today and suffixPrice or nil
        elseif not (perSuffix and suffixed[itemID]) then
          price = SeenToday(itemID) and AuctionPrice(itemID) or nil
        end
        local buy = price and price > 0 and Row("auction", price) or nil
        local craft
        local ok, bind = pcall(function() return select(14, GetItemInfo(itemID)) end)
        if not (ok and bind) then RequestItem(itemID) end
        local bop, best = ok and bind == 1, nil
        for _, spellID in ipairs(not label and Makers()[itemID] or {}) do
          local c = Crafter(spellID, wearer, opts.available, bop)
          if c and (not best or Before(c.order, best.order)) then best, c.spellID = c, spellID end
        end
        if best then
          craft = Row("craft", ns.Evaluate(best.spellID, "auction", 1).cost)
          craft.spellID, craft.crafter, craft.known, craft.skill, craft.color, craft.bop, craft.price =
            best.spellID, best.name, best.known, best.skill, best.color, bop, price
        end
        if opts.cheapest and buy and craft then
          if craft.cost and craft.cost < buy.cost then buy = nil elseif not SKILL_UP[craft.color] then craft = nil end
        end
        if buy then table.insert(rows, buy) end
        if craft then table.insert(rows, craft) end
      end
    end
  end
  return rows
end

-- Details of a row in Upgrades, as display lines.
function ns.UpgradeLines(e)
  local lines = {}
  local function add(fmt, ...) table.insert(lines, string.format(fmt, ...)) end
  add("|cffffd100%s|r", e.name)
  add("Slot: %s", e.slot)
  add("Gain for %s: +%.1f%s", e.wearer, e.gain,
    e.pct and string.format(" (+%d%%)", math.floor(e.pct + 0.5)) or " (fills an empty slot)")
  if e.source == "auction" then
    add("Buy it on the auction house: %s", FormatMoney(e.cost))
  else
    local recipe = ns.Recipes[e.spellID]
    add("Crafted by %s (%s %d)%s, with %s", e.crafter, recipe.p, e.skill, e.known and "" or " once they learn it",
      recipe.n)
    add("Craft cost: %s", FormatMoney(e.cost))
    add("On the auction house today: %s", e.price and FormatMoney(e.price) or "no")
    if SKILL_UP[e.color] then add("It can still give %s a skill point (%s).", e.crafter, e.color) end
    if e.price and e.cost and e.cost < e.price then
      add("Crafting it saves %s over buying it.", FormatMoney(e.price - e.cost))
    elseif e.price and e.cost then
      add("Buying it costs %s less than crafting it.", FormatMoney(e.cost - e.price))
    end
    if e.bop then add("It binds when picked up, so %s has to craft it.", e.wearer) end
  end
  if e.perGold then add("Gain per gold: %.2f", e.perGold) end
  if e.lighter then add("Lighter armor than %s's class wears.", e.wearer) end
  if e.suffix then
    add(" ")
    add("Its gain and price are for this random suffix; the item's other suffixes on the auction house have rows of " ..
      "their own.")
  elseif e.random then
    add(" ")
    add("It comes with random suffixes (\"of the Bear\"). The gain is without one, so the suffix adds to it%s.",
      e.source == "auction" and "; the price is for any suffix, so check which one you buy" or "")
  end
  local entry = ns.AllCharacters()[e.wearer] or {}
  local scanned = entry.gearScanned or entry.craftedScanned
  add(" ")
  add("The gain is Forever Leveling BiS's score for %s's main spec over what they wore%s.", e.wearer,
    scanned and date(" on %d %b at %H:%M", scanned) or "")
  if e.source == "auction" then
    add("Click it with the auction house open to search for it.")
  elseif e.known and e.crafter == ns.MyName() then
    add("Click it to open the recipe.")
  end
  return lines
end

-- Sort helper: rows missing the sort value go last.
function ns.SortRows(rows, key, ascending)
  table.sort(rows, function(a, b)
    local x, y = a[key], b[key]
    if x == nil or y == nil then
      if x == y then return a.name < b.name end
      return y == nil
    end
    if x == y then return a.name < b.name end
    if ascending then return x < y end
    return x > y
  end)
end

-- What learning a recipe this character doesn't know costs at the cheapest: a trainer's fee, or a pattern from a
-- vendor or the auction house. nil when known, or nothing is priced.
local function LearnCost(spellID)
  if ns.IsKnown(spellID) then return nil end
  local r, best = ns.Recipes[spellID], nil
  local function Consider(cost) if cost and cost > 0 and (not best or cost < best) then best = cost end end
  for _, source in ipairs(ns.Sources(spellID)) do
    if source == "trainer" then
      local seen = Recorded("trainer", spellID)
      local skillUp = not (seen and seen.cost) and SkillUpTrainer(spellID)
      Consider(seen and seen.cost or skillUp and skillUp.cost)
    elseif source == "item" then
      for i = 1, #r.ri, 2 do
        local itemID = r.ri[i]
        Consider(ns.VendorSupply(itemID) and VendorCost(ns.Items[itemID].b) or AuctionPrice(itemID))
      end
    end
  end
  return best
end

-- How far to trust a batch's profit, 0 to 10, and why. It weighs the chance it sells against the chance it needs to
-- sell to break even. The chance is a guess by Stock (SELL_CHANCE; no AHledger sales data: 60%), lowered for a price
-- from a previous day, an inflated price (not with Sell: Safe, which counts the usual price instead), a falling price
-- and your last one coming back in the last 7 days. Break-even is the loss if it doesn't sell (vendor price less the deposit and the
-- materials) over that loss plus the profit: 0% when vendoring it pays back the materials. Confidence is how far the
-- chance is above break-even, from 0 (at or under it) to 10 (certain). A vendor sale is 10; no profit is 0. Learning
-- the recipe isn't counted (it pays over many batches) but is given as a reason. Also returns the chance and break-even.
local SELL_CHANCE = { 0.9, 0.7, 0.4, 0.1 } -- by Stock: fast, steady, slow, barely
ns.ConfidenceColors = { "ff4040", "ff4040", "ff4040", "ff8000", "ff8000", "ffd100", "ffd100", "a0e040", "a0e040", "40c040", "40c040" }
function ns.Confidence(spellID, e, crafts, sellTo)
  local r = e.recipe
  local profit = e.revenue and e.batch and e.batch.cost and e.revenue * crafts - e.batch.cost
  if e.soldTo == "nothing" then return 0, { "nothing buys it" } end
  if not profit then return nil, { "no price" } end
  if profit <= 0 then return 0, { "no profit at these prices" } end
  if e.soldTo == "vendor" then return 10, { "a vendor buys it" } end
  local itemID, count = ns.SaleItem(e, crafts) -- with Sell: Disenchant, its main material
  local why = {}
  local pace = ns.Pace(itemID, count)
  local tier = pace and ns.PaceTier(pace.days)
  local chance = tier and SELL_CHANCE[tier] or 0.6
  table.insert(why, tier and ns.PaceNames[tier] or ns.Uses("AHledger") and "no sales data"
    or "a guess, sales data needs AHledger")
  local age = AuctionAge(itemID)
  if age and age > 0 then
    chance = chance * (age == 1 and 0.7 or 0.5)
    table.insert(why, string.format("price from %s", age == 1 and "yesterday" or age .. " days ago"))
  end
  if e.overUsual and sellTo ~= "safe" and e.soldTo == "auction" then
    chance = chance * 0.5
    table.insert(why, string.format("price %d%% over the usual", math.floor((e.overUsual - 1) * 100 + 0.5)))
  end
  local _, ah = ns.UsualPrice(itemID)
  if ah and ah.median7d and ah.median30d and ah.median7d < ah.median30d * 0.85 then
    chance = chance * 0.85
    table.insert(why, string.format("price falling (7 days %d%% under 30)", math.floor((1 - ah.median7d / ah.median30d) * 100 + 0.5)))
  end
  local mine = ns.YourAuctions(itemID)
  local back = mine and mine.returned -- recent, and none sold since or in that mailbox visit (as ns.SuggestedPrice)
  if back and time() - back.time < 7 * 86400 and not (mine.sold and mine.sold.time >= back.time - 600) then
    chance = chance * 0.75
    table.insert(why, "your last one came back")
  end
  local hours = pace and ns.PostHours(RealmHour(), tier)
  -- Unsold, the item goes to a vendor; disenchanted, there's no item left to.
  local back = e.soldTo == "disenchant" and 0 or (e.vendorValue or 0) * crafts
  local loss = e.batch.cost + (Deposit(itemID, count, hours) or 0) - back
  local needed = loss > 0 and loss / (loss + profit) or 0
  local learn = LearnCost(spellID)
  if learn and learn > profit then
    table.insert(why, string.format("learning it costs %s (%d crafts to pay back)", FormatMoney(learn),
      math.ceil(learn / (profit / crafts))))
  end
  local score = chance <= needed and 0 or math.floor(10 * (chance - needed) / (1 - needed) + 0.5)
  return math.min(score, 10), why, chance, needed
end

-- Breakdown of one recipe as display lines, shared by chat and the window. `sellTo` as in ns.Evaluate.
-- `crafts` (default 1) is the batch size for the gold per hour.
-- A pattern on the auction house: its price and when Auctionator last saw it, which says whether to look.
local function AuctionWhere(itemID)
  local price, scan = AuctionPrice(itemID), PatternScan()
  if not price then return "never seen on the auction house by Auctionator" end
  local age = AuctionAge(itemID)
  local seen = age == 0 and "seen today" or age == 1 and "seen yesterday" or age and string.format("seen %d days ago", age)
  local listed = scan and (scan.items[itemID] and "in" or "not in") .. " the last full scan, " ..
    Ago(time() - scan.time) .. " ago"
  local notes = {}
  if listed then table.insert(notes, listed) end
  if seen and not (scan and scan.items[itemID]) then table.insert(notes, seen) end
  return "auction " .. FormatMoney(price) .. (#notes > 0 and " (" .. table.concat(notes, "; ") .. ")" or "")
end

-- The parts of a recipe's details the player can hide in Options (ProfitDB.hideDetails): { key, label, parts }, a
-- section's parts going with it. The name and skill lines always show.
ns.DetailParts = {
  { "confidence", "Confidence" },
  { "cost", "Cost per craft, now and at what you paid" },
  { "profit", "Profit", { { "goldh", "Gold per hour" }, { "sells", "What it sells for" },
    { "unsold", "If it doesn't sell" } } },
  { "sell", "Will it sell?", { { "suggested", "Suggested price" }, { "pace", "Stock: how fast it sells" },
    { "post", "How long to post for" }, { "usual", "Usual price" }, { "yours", "Your last sale and return" } } },
  { "materials", "Materials", { { "madeFrom", "What made materials take" },
    { "paid", "What you paid" }, { "notes", "Notes: auctions seen, what you hold" } } },
  { "batchSizes", "Batch sizes: where materials get dearer, the best size" },
  { "disenchant", "Disenchant" },
  { "learn", "Learn" },
}
function ns.DetailShown(key) return not (ProfitDB and ProfitDB.hideDetails and ProfitDB.hideDetails[key]) end

function ns.BreakdownLines(spellID, sellTo, crafts)
  crafts = crafts or 1
  local e = ns.Evaluate(spellID, sellTo, crafts)
  local r = e.recipe
  local lines = {}
  local skip = false -- in a section hidden in Options (ns.DetailShown)
  local function add(fmt, ...) if not skip then table.insert(lines, string.format(fmt, ...)) end end
  local function header(key, fmt, ...)
    skip = not ns.DetailShown(key)
    add(" ")
    add("|cffffd100" .. fmt .. "|r", ...)
  end
  local function on(key) return not skip and ns.DetailShown(key) end -- a part of the section shown
  -- How a price now compares with what you paid, e.g. "  +25% paid": green below, red above, none within
  -- MARK_PCT. `resume`: the line's color, back after the mark.
  local MARK_PCT = 5
  local function Pct(now, ref) return now and ref and ref > 0 and math.floor((now - ref) / ref * 100 + 0.5) or nil end
  local function Colored(pct, text, resume)
    if not pct or math.abs(pct) < MARK_PCT then return text end
    return string.format("|cff%s%s|r%s", pct < 0 and "40c040" or "ff4040", text, resume)
  end
  local function MarkText(now, paid, resume)
    local pct = Pct(now, paid)
    if not pct or math.abs(pct) < MARK_PCT then return "" end
    return "  " .. Colored(pct, string.format("%+d%%", pct), resume) .. " paid"
  end
  local boughtNow, boughtPaid = 0, 0 -- the materials you've bought, now and at what you paid, for the total's mark
  local function signed(copper)
    return copper and ((copper < 0 and "|cffff4040" or "|cff40c040") .. FormatMoney(copper) .. "|r") or FormatMoney(copper)
  end

  -- Line 1 stays the name: the window puts why there's no batch under it.
  local color, skill = ns.Color(spellID), ns.SkillLevel(r.p)
  local sources = ns.IsKnown(spellID) and {} or ns.Sources(spellID)
  local crafter, theirs
  if #sources > 0 then crafter, theirs = ns.KnownByOther(spellID) end
  add("|cffffd100%s|r (%s)", r.n, r.p)
  if crafter then -- the skill color at the other character's skill
    local other = ns.Color(spellID, theirs)
    add("Known by %s. Skill points: yellow from %s, grey from %s%s", crafter:match("^(%S+)") or crafter, r.y or "?", r.g or "?", other and theirs
      and string.format(" (|c%s%s|r at their %d)", ns.ColorCodes[other], other, theirs) or "")
  else
    add("%sSkill points: yellow from %s, grey from %s%s", #sources == 0 and "Known. " or "", r.y or "?", r.g or "?",
      color and string.format(" (|c%s%s|r at your %d)", ns.ColorCodes[color], color, skill) or "")
  end
  local adviceAt = #lines + 1 -- Confidence goes under the skill line, once the batch is priced
  if r.x then add("|cffff4040Data issue: %s|r", table.concat(r.x, ", ")) end

  local perHour, batch
  if r.m then
    perHour, batch = ns.PerHour(spellID, crafts, e.revenue, e.batch, ns.SellSeconds(e, crafts))
    -- What the batch makes: the same numbers as the recipe's row.
    local revenue = e.revenue and e.revenue * crafts
    local profit = revenue and batch.cost and revenue - batch.cost
    header("profit", "Profit, %d craft%s", crafts, crafts == 1 and "" or "s")
    add("Profit: %s%s", profit and signed(profit) or "|cffff4040unknown|r: " .. (revenue and "a material has no price"
      or (sellTo == "disenchant" or sellTo == "desafe") and "what it disenchants into has no price"
      or "the crafted item has no price"), profit and batch.cost and batch.cost > 0
      and string.format(" (%d%% of the cost)", math.floor(profit / batch.cost * 100 + 0.5)) or "")
    if on("goldh") then
      local seconds = batch.seconds and batch.seconds + ns.SellSeconds(e, crafts)
      add("Gold per hour: %s%s", perHour and FormatMoney(perHour) or seconds and "no price"
        or "unknown (the game gave no cast time)", seconds and string.format(" (%dm %02ds crafting%s)",
        math.floor(seconds / 60), math.floor(seconds % 60), e.soldTo == "disenchant" and " and disenchanting" or "")
        or "")
    end
    local sells = on("sells")
    if not sells then
    elseif e.soldTo == "nothing" then
      add("|cffff4040Sells for nothing|r: vendors don't buy it")
    elseif e.soldTo == "disenchant" then
      add("Disenchanted: %s (%s each, its materials %s)", FormatMoney(revenue),
        FormatMoney(e.revenue and e.revenue / ns.Yield(r)), sellTo == "desafe"
        and "as Sell: Safe counts them, under Disenchant" or "on the auction house after the cut")
    elseif sellTo == "disenchant" or sellTo == "desafe" then
      add("|cffff4040Not priced|r: a material it disenchants into has no price")
    elseif not revenue and e.soldTo ~= "vendor" then
      add("Sells on the auction house: |cffff4040no price|r, Auctionator has seen none on sale")
    else
      add("Sells %s: %s (%s each%s)", e.soldTo == "vendor" and "to vendors" or "on the auction house",
        FormatMoney(revenue), FormatMoney(e.revenue and e.revenue / ns.Yield(r)), e.soldTo == "vendor" and "" or ", after the cut")
    end
    if sells and r.p == "Cooking" and ns.MasterChefRanks() > 0 then
      add("  Master Chef %d: %.1f made per craft on average (set in Options)", ns.MasterChefRanks(), ns.Yield(r))
    end
    -- Auctionator keeps an item's last price after the listings are gone, so an old one may no longer be there.
    local age = sells and e.soldTo == "auction" and AuctionAge(r.m[1])
    if age and age > 0 then
      add("  |cffff4040Price from %s|r: none listed in Auctionator's scans since, so search for it before crafting",
        age == 1 and "yesterday" or age .. " days ago")
    end
    -- The other way to sell it, whichever Sell counts, so the details read the same for every Sell.
    if sells and e.soldTo ~= "vendor" and e.soldTo ~= "nothing" then
      add("  Vendors pay %s%s", e.vendorValue and (FormatMoney(e.vendorValue / ns.Yield(r)) .. " each") or "nothing",
        e.belowVendor and sellTo ~= "highest" and sellTo ~= "safe" and "  |cffff4040(vendor it instead)|r" or "")
    elseif sells and e.ahRevenue then
      add("  On the auction house: %s each after the cut%s", FormatMoney(e.ahRevenue / ns.Yield(r)),
        e.ahRevenue > (e.vendorValue or 0) and "  |cff40c040(more than vendors pay)|r" or "")
    end
    -- What Sell: Safe counted, and why not the auction house when it didn't.
    if sells and sellTo == "safe" and e.soldTo ~= "auction" then
      local pace = ns.Pace(r.m[1], ns.Yield(r) * crafts)
      add("  |cffa0a0a0Sell: Safe counts no auction sale: %s|r", not AuctionPrice(r.m[1]) and "it has no auction price"
        or not (pace and ns.UsualPrice(r.m[1])) and "AHledger has no sales for it"
        or ns.PaceTier(pace.days) > 1 and "it doesn't sell fast" or "the vendor pays more")
    end
    add("Materials: %s", FormatMoney(batch.cost))
    -- What's left if it doesn't sell on the auction house: vendor it, and the deposit is lost.
    -- For the duration "Post for" recommends below, so both lines name one deposit.
    local postPace = ns.Pace(r.m[1], ns.Yield(r) * crafts)
    local postHours = postPace and ns.PostHours(RealmHour(), ns.PaceTier(postPace.days))
    if on("unsold") and e.soldTo == "auction" and batch.cost then
      local deposit, hours = Deposit(r.m[1], ns.Yield(r) * crafts, postHours)
      add("If it doesn't sell: %s%s, profit %s%s", e.vendorValue and ("vendor it for " .. FormatMoney(e.vendorValue * crafts))
        or "it can't be vendored", deposit and deposit > 0 and string.format(", lose the %s deposit (%d h)",
        FormatMoney(deposit), hours) or "", signed((e.vendorValue or 0) * crafts - (deposit or 0) - batch.cost),
        deposit and "" or string.format(", less the deposit (%d h)", hours))
    end

    local confidence, why, chance, needed = ns.Confidence(spellID, e, crafts, sellTo)
    if not ns.DetailShown("confidence") then confidence = nil end
    if confidence then
      table.insert(lines, adviceAt, string.format("|cff%sConfidence: %d/10|r  |cffa0a0a0%s%s|r",
        ns.ConfidenceColors[confidence + 1], confidence, chance and string.format("about %d%% chance it sells, %s: ",
        math.floor(chance * 100 + 0.5), needed < 0.005 and "and no loss if it doesn't"
        or string.format("worth the risk above %d%%", math.floor(needed * 100 + 0.5))) or "", table.concat(why, "; ")))
    end
    -- Under it, what a craft's materials cost now and at what you paid for them on the auction house (Journalator,
    -- ns.YourAuctions): each auction material at your average price, those you never bought at today's.
    local paid, bought = 0, {}
    local function Leaf(itemID, count, each, source)
      local mine = source == "auction" and ns.YourAuctions(itemID)
      local yours = mine and mine.bought and mine.bought.spent / mine.bought.count
      if yours then table.insert(bought, ItemName(itemID)) end
      if yours and each then boughtNow, boughtPaid = boughtNow + each * count, boughtPaid + yours * count end
      paid = paid and (yours or each) and paid + (yours or each) * count
    end
    local function Walk(node, per)
      for _, child in ipairs(node.children) do
        if child.spellID then Walk(child, per) else
          Leaf(child.itemID, child.count / per, child.cost and child.cost / child.count,
            select(2, BuyPrice(child.itemID)))
        end
      end
    end
    for _, reagent in ipairs(e.reagents) do
      if reagent.node and reagent.node.spellID then Walk(reagent.node, crafts)
      else Leaf(reagent.itemID, reagent.count, reagent.price, reagent.craftedBy and "crafted" or reagent.priceSource) end
    end
    if e.cost and ns.DetailShown("cost") then
      local text = "Cost per craft: " .. FormatMoney(e.cost)
      if paid and #bought > 0 then
        local pct = math.floor((paid - e.cost) / e.cost * 100 + 0.5)
        text = text .. string.format(" now; %s at what you paid%s  |cffa0a0a0(%s)|r", FormatMoney(paid),
          pct == 0 and "" or ", " .. Colored(-pct, string.format("%d%% %s", math.abs(pct), pct < 0 and "less" or "more"), ""),
          table.concat(bought, ", "))
      end
      table.insert(lines, adviceAt + (confidence and 1 or 0), text)
    end

    -- Whether it sells on the auction house: AHledger's pace and usual price, and your own sales (Journalator), for
    -- every Sell, so the details read the same; when Sell counts the vendor, it's for listing it anyway.
    local pace, mine = ns.Pace(r.m[1], ns.Yield(r) * crafts), ns.YourAuctions(r.m[1])
    local usual, ah, days = ns.UsualPrice(r.m[1])
    local suggest = ns.SuggestedPrice(r.m[1])
    if pace or usual or suggest or (mine and (mine.sold or mine.returned)) then header("sell", "Will it sell?")
    else skip = true end -- nothing to say
    if not on("suggested") then
    elseif suggest and suggest.vendor then
      add("|cffff4040Suggested: vendor it.|r Listed at %s each, you'd get less than vendors pay", FormatMoney(suggest.price))
    elseif suggest then
      -- Sell counted no auction sale (said under Sells): what follows is for listing it anyway.
      if e.soldTo ~= "auction" then add("|cffa0a0a0Sell counts no auction sale. To list it anyway:|r") end
      add("Suggested price: list at |cff40c040%s|r each, you get %s after the cut", FormatMoney(suggest.price),
        FormatMoney(suggest.price * (1 - AH_CUT)))
      add("  |cffa0a0a0%s%s|r", suggest.under and ("1c under the cheapest auction, " .. FormatMoney(suggest.under))
        or suggest.capBy == "return" and "1c under your last return" or "capped at " .. select(2, ns.SafePriceMode())[3],
        sellTo == "safe" and e.soldTo == "auction" and "; Sell: Safe counts it" or "")
    end
    if pace and (on("pace") or on("post")) then
      local tier = ns.PaceTier(pace.days)
      if on("pace") then add("Stock: %s%s|r with your %d, %s%s (%d listed, ~%s sold a day)", ns.PaceColors[tier], pace.days == math.huge
        and "never sells" or string.format("%.1f days", pace.days), pace.yours, ns.PaceNames[tier],
        e.overUsual and " at its usual price" or "", pace.listed, pace.perDay >= 10
        and string.format("%d", pace.perDay) or string.format("%.1f", pace.perDay)) end
      -- How long to post for, so the deposit pays for hours with buyers. Not when vendors pay more.
      local count, now = ns.Yield(r) * crafts, RealmHour()
      local dayDeposit = Deposit(r.m[1], count, 24)
      if on("post") and dayDeposit and not (suggest and suggest.vendor) then
        if dayDeposit == 0 then
          add("Post for 24 h: no deposit to lose, vendors don't buy it")
        elseif postHours then
          local ends = (now + postHours) % 24
          add("Post for %d h now, until %s%02d:%02d, to run through the evening (%02d:00-%02d:00 realm time): deposit %s",
            postHours, now + postHours >= 24 and "tomorrow " or "", math.floor(ends), math.floor(ends % 1 * 60), EVENING,
            (EVENING + EVENING_HOURS) % 24,
            FormatMoney((Deposit(r.m[1], count, postHours))))
          if tier == 1 and postHours == 24 then
            add("  |cffa0a0a0or wait until %02d:00 and post for 2 h: deposit %s|r", EVENING,
              FormatMoney((Deposit(r.m[1], count, 2))))
          end
        else
          add("|cffffd100No duration is likely to sell all of it:|r post fewer, or vendor it (24 h deposit: %s)",
            FormatMoney(dayDeposit))
        end
      end
    end
    if usual and on("usual") then
      add("Usual price: %s (median over %d days)%s", FormatMoney(usual), days,
        ah.low30d and ah.high30d and string.format(", 30 days %s to %s", FormatMoney(ah.low30d),
        FormatMoney(ah.high30d)) or "")
      if e.overUsual then
        add("|cffff4040Auctionator's price %s is %d%% above it: it may not sell at that.|r",
          FormatMoney(AuctionPrice(r.m[1])), math.floor((e.overUsual - 1) * 100 + 0.5))
      end
    end
    if on("yours") and mine and mine.sold then
      add("Your last sale: %s each, %s ago", FormatMoney(mine.sold.price), Ago(time() - mine.sold.time))
    end
    if on("yours") and mine and mine.returned then
      add("Your last return: %s, %s %s ago", mine.returned.price and (FormatMoney(mine.returned.price) .. " each")
        or "price unknown", mine.returned.how or "returned", Ago(time() - mine.returned.time))
    end
    if pace and (on("pace") or on("post")) or usual and on("usual") then
      add("|cffa0a0a0%s|r", AHledgerAPI.CREDIT or "Prices from AHledger (ahledger.com)")
    end
  end

  -- What it's made from, per craft, down the chain of materials you make.
  header("materials", "Materials, per craft: %s%s", FormatMoney(e.cost), ns.DetailShown("paid")
    and MarkText(boughtNow, boughtPaid, "|cffffd100") or "")
  -- Under a material bought on the auction house: what you paid for it (Journalator), e.g. "you paid 1s 20c on
  -- average (40, the latest 1s 30c 3 days ago)". The mark after its price compares it with `each`, the price the
  -- cost counts, which buys past the lowest auction when that one is short.
  local function Marks(itemID, each, resume) -- after an auction material's price
    if not on("paid") then return "" end
    local mine = ns.YourAuctions(itemID)
    local bought = mine and mine.bought
    return MarkText(each, bought and bought.spent / bought.count, resume)
  end
  local function AddPaid(itemID, depth, each)
    if not on("paid") then return end
    local mine = ns.YourAuctions(itemID)
    local bought = mine and mine.bought
    if bought then
      add("|cffa0a0a0%syou paid %s on average (%d, the latest %s %s ago)|r", string.rep("    ", depth),
        FormatMoney(bought.spent / bought.count), bought.count, FormatMoney(bought.price), Ago(time() - bought.time))
    end
  end
  -- What a material priced at its crafting cost is made from, down the chain, with the same choices
  -- and prices as the cost, e.g. "    from 9x Wool Cloth: 1s 80c (20c each)". `visiting` as in
  -- ReagentPrice: the materials being made further up.
  local function AddMadeFrom(itemID, count, spellID, depth, visiting)
    if not on("madeFrom") then return end
    local sub = ns.Recipes[spellID]
    visiting[itemID] = true
    for i = 1, #sub.r, 2 do
      local subID, subCount = sub.r[i], sub.r[i + 1] * count / ns.Yield(sub)
      local price, source, craftedBy = ReagentPrice(subID, visiting)
      add("|cffa0a0a0%sfrom %gx %s: %s%s%s%s|r", string.rep("    ", depth), subCount, ItemName(subID),
        price and FormatMoney(price * subCount) or "no price",
        price and string.format(" (%s each)", FormatMoney(price)) or "",
        source == "vendor" and " (vendor)" or source == "crafted" and " (crafted)" or "",
        source == "auction" and not craftedBy and Marks(subID, price, "|cffa0a0a0") or "")
      if craftedBy then AddMadeFrom(subID, subCount, craftedBy, depth + 1, visiting)
      elseif source == "auction" then AddPaid(subID, depth + 1, price) end
    end
    visiting[itemID] = nil
  end
  -- The same from the batch's tree (Plan's nodes), per craft of the batch. AddMadeFrom stays for
  -- materials not priced from a batch (recipes that make no item, or a batch missing a price).
  local function AddNode(node, depth)
    if not on("madeFrom") then return end
    for _, child in ipairs(node.children) do
      local each = child.cost and child.cost / child.count
      local source = child.spellID and "crafted" or select(2, BuyPrice(child.itemID))
      add("|cffa0a0a0%sfrom %gx %s: %s%s%s%s|r", string.rep("    ", depth), child.count / crafts, ItemName(child.itemID),
        child.cost and FormatMoney(child.cost / crafts) or "no price",
        each and string.format(" (%s each)", FormatMoney(each)) or "",
        source == "vendor" and " (vendor)" or source == "crafted" and " (crafted)" or "",
        source == "auction" and Marks(child.itemID, each, "|cffa0a0a0") or "")
      if child.spellID then AddNode(child, depth + 1) elseif source == "auction" then AddPaid(child.itemID, depth + 1, each) end
    end
  end
  for _, reagent in ipairs(e.reagents) do
    local note = reagent.priceSource == "vendor" and " (vendor)" or reagent.craftedBy and " (crafted)" or ""
    local auction = reagent.priceSource == "auction" and not (reagent.node and reagent.node.spellID or reagent.craftedBy)
    add("%dx %s: %s%s%s", reagent.count, ItemName(reagent.itemID),
      reagent.price and FormatMoney(reagent.price * reagent.count) or "no price", note,
      auction and Marks(reagent.itemID, reagent.price, "") or "")
    if reagent.node and reagent.node.spellID then
      AddNode(reagent.node, 1)
    elseif reagent.craftedBy then
      AddMadeFrom(reagent.itemID, reagent.count, reagent.craftedBy, 1, {})
    elseif reagent.priceSource == "auction" then
      AddPaid(reagent.itemID, 1, reagent.price)
    end
  end
  if not r.m then add("Makes no item (e.g. an enchant); not priced.") end
  for _, line in ipairs(ns.ShortLines(batch and batch.short or {})) do add("%s", line) end
  -- Which auction materials are priced from all their auctions (Ladder) and which only from the lowest.
  local seen, unseen = {}, {}
  for _, m in ipairs(batch and batch.auction or {}) do
    local rungs = Ladder(m.itemID)
    if rungs then table.insert(seen, rungs.t or 0) else table.insert(unseen, ItemName(m.itemID)) end
  end
  local notes = on("notes")
  if notes and #seen > 0 then
    add("|cffa0a0a0Auction materials are priced from every auction seen of them, cheapest first (the oldest %s ago).|r",
      Ago(time() - math.min(unpack(seen))))
  end
  -- What you already hold of the batch's materials to buy (costs stay at market prices).
  local have = {}
  for _, list in ipairs({ batch and batch.auction or {}, batch and batch.vendor or {} }) do
    for _, m in ipairs(list) do
      local owned, by = ns.Owned(m.itemID)
      if owned > 0 then
        table.insert(have, string.format("%d of %d %s (%s)", math.min(owned, m.count), m.count, ItemName(m.itemID),
          OwnedBy(by)))
      end
    end
  end
  if notes and #have > 0 then add("You have: %s. The shopping list leaves them out.", table.concat(have, ", ")) end
  if notes and #unseen > 0 then
    add("|cffa0a0a0Only the lowest price known for %s: select it in Auctionator's search results, or do a " ..
      "full scan with \"alternate slower scan mode\" on, to price every auction.|r", table.concat(unseen, ", "))
  end

  -- Batch sizes (ns.BatchSteps): what more crafts cost each as the cheaper auctions run out, and the best size.
  local steps = r.m and ns.BatchSteps(spellID, sellTo, true)
  local why = steps and steps.why
  if steps and (#steps.steps > 0 or why == "pace" or why == "thin" or why == "gold" or why == "high") then
    local was = skip
    -- With no sales data (steps.blind) no size is the best: only how far the materials are worth buying.
    header("batchSizes", "Batch sizes%s", steps.best and string.format(": %s %d craft%s",
      steps.blind and "worth buying up to" or "best", steps.best, steps.best == 1 and "" or "s")
      or why == "loss" and ": none makes a profit" or "")
    if #steps.steps > 0 then
      add("|cffa0a0a0What each craft costs as the cheaper auctions run out, and the batch's profit up to there.|r")
    end
    if steps.best and steps.blind then
      add("|cffffd100How many will sell isn't known (%s): this is only how far the materials are worth buying.|r",
        ns.Uses("AHledger") and "AHledger has no sales of it" or "sales data needs AHledger")
    end
    for i, s in ipairs(steps.steps) do
      if i > 8 then add("|cffa0a0a0  and %d more|r", #steps.steps - 8) break end
      local range = s.from == s.to and tostring(s.to) or (s.from .. "-" .. s.to)
      local jump = s.jump and string.format(" (%s %s to %s)", ItemName(s.jump.itemID), FormatMoney(s.jump.from),
        FormatMoney(s.jump.to)) or ""
      if s.each > s.revenue then -- these crafts lose; past the best, so do all after them: the table stops
        add("  |cffff4040%s: %s each%s, more than the %s one sells for|r", range, FormatMoney(s.each), jump,
          FormatMoney(s.revenue))
        if not steps.best or s.from > steps.best then break end
      else
        local isBest = steps.best and s.from <= steps.best and steps.best <= s.to
        local past = steps.best and s.from > steps.best -- left out: why is under the table
        add("  %s%s: %s each%s, profit %s%s", isBest and "|cff40c040" or past and "|cffa0a0a0" or "", range,
          FormatMoney(s.each), jump, FormatMoney(s.profit), isBest and (steps.blind and " (up to here)|r" or " (best)|r")
          or past and "|r" or "")
      end
    end
    local jump, stop = steps.jump, steps.stop
    local function Note(text, ...) add("|cffa0a0a0" .. text .. "|r", ...) end
    local paceItem = steps.paceItem and " (" .. ItemName(steps.paceItem) .. ")" or ""
    if stop == "jump" then
      Note("Stops at %d: the next craft costs %d%% more (%s %s to %s).", jump.crafts, jump.pct,
        ItemName(jump.itemID), FormatMoney(jump.from), FormatMoney(jump.to))
    elseif stop == "margin" then
      Note("Stops at %d: the next craft makes %s, under the %d%% it needs (%d%% of the first craft's %d%%, at least %d%%).",
        steps.best, steps.nextMargin and math.floor(steps.nextMargin * 100 + 0.5) .. "%" or "less",
        math.floor(steps.need * 100 + 0.5), ns.KeepMarginPct(), math.floor(steps.firstMargin * 100 + 0.5),
        ns.MinMarginPct())
    elseif stop == "gold" then
      Note("Stops at %d: what your gold buys (%s).", steps.best, FormatMoney(ns.Money() or 0))
    elseif stop == "listed" then
      Note("Stops at %d: the materials your last scan listed.", steps.best)
    elseif stop == "pace" then
      Note("Stops at %d: what sells in %s days%s, at AHledger's pace.", steps.best, ns.PaceDays()[2], paceItem)
    elseif stop == "max" then
      Note("Stops at %d, the most crafts Profit works out.", steps.best)
    elseif why == "thin" or why == "high" then
      Note("No best size: one craft makes %d%%, under the least %d%% set in /prof config.", math.floor(steps.firstMargin * 100 + 0.5),
        ns.MinMarginPct())
    elseif why == "gold" then
      Note("Your gold (%s) doesn't pay for one craft.", FormatMoney(ns.Money() or 0))
    elseif why == "pace" then
      Note("Not one craft's worth%s sells in %s days (AHledger's pace).",
        steps.paceItem and " of " .. ItemName(steps.paceItem) or "", ns.PaceDays()[2])
    elseif why == "flat" then
      Note("Its materials cost the same at any size: only their lowest auction is known (Scan materials " ..
        "prices every auction), or vendors sell them.")
    end
    local counted = steps.counted
    if counted then -- what the table and the notes above count the sale at
      Note("One craft's sale counts for %s, not today's %s: a price more than %d%% over the usual may not hold " ..
        "for a batch.", FormatMoney(counted.sale), FormatMoney(counted.today), math.floor((HighPrice() - 1) * 100 + 0.5))
    end
    if why == "pace" or stop == "pace" or counted then
      Note("%s", AHledgerAPI.CREDIT or "Prices from AHledger (ahledger.com)")
    end
    skip = was
  end

  if e.disenchant and ns.ShowDisenchant() then
    header("disenchant", "Disenchant%s", r.m[2] > 1 and string.format(", each of %d", r.m[2]) or "")
    for _, o in ipairs(e.disenchant) do
      add("  %s%% %s%s: %s each%s", o.chance, o.min == o.max and o.min or (o.min .. "-" .. o.max),
        "x " .. ItemName(o.itemID), FormatMoney(o.price), o.to == "vendor"
        and string.format("  |cffa0a0a0(Safe: the vendor's %s, it doesn't sell fast)|r", FormatMoney(o.safe))
        or o.safe and o.price and o.safe < o.price and string.format("  |cffa0a0a0(Safe: %s)|r", FormatMoney(o.safe))
        or "")
    end
    add("Disenchant value (after cut): %s", FormatMoney(e.deValue))
    -- Who can: one of your characters with the Enchanting it needs; only the crafter for an item bound on pickup.
    local can, need, who, bop = ns.WhoDisenchants(r.m[1], spellID)
    if need then
      local name = who and who:match("^(%S+)")
      local skill = who and (ns.AllCharacters()[who].skills or {}).Enchanting or 0
      add("Needs Enchanting %d, %s: %s", need, bop and "binds on pickup, so whoever crafts it disenchants it"
        or bop == false and "binds on equip, so any of your characters can" or "binding not known yet",
        can and string.format("|cff40c040%s can|r", name) or string.format("|cffff4040%s|r",
        bop and (name and string.format("%s crafts it, with Enchanting %d", name, skill)
          or "none of your characters knows the recipe")
        or name and string.format("your best, %s, has Enchanting %d", name, skill)
        or "none of your characters has Enchanting"))
    end
    add("Disenchant profit: %s%s", FormatMoney(e.deProfit),
      e.deProfit and e.profit and e.deProfit > e.profit and "  |cff40c040(better than selling)|r" or "")
  end

  -- Where to learn it only matters if this character doesn't know it yet.
  if #sources > 0 then header("learn", "Learn") end
  for _, source in ipairs(sources) do
    if source == "trainer" then
      local trainer = TrainerSkill(spellID)
      add(trainer and ("Trainer: learn at skill " .. trainer .. (skill and skill < trainer
        and string.format(" (needs %d more skill)", trainer - skill) or ""))
        or "Trainer: learn level unknown (visit a trainer to record it)")
      -- What the trainer charges (recorded at a trainer, else SkillUp Forever's base fee), and how many crafts at
      -- this batch's profit pay it back.
      local seen = Recorded("trainer", spellID)
      local skillUp = not (seen and seen.cost) and SkillUpTrainer(spellID)
      local cost = seen and seen.cost or skillUp and skillUp.cost
      if cost and cost > 0 then
        local payback = e.profit and e.profit > 0 and math.ceil(cost / e.profit)
        add("  Training: %s%s, %s", FormatMoney(cost), skillUp and " (SkillUp Forever, before discounts)" or "", payback
          and string.format("paid back after %d craft%s", payback, payback == 1 and "" or "s")
          or "not paid back at these prices")
      end
    elseif source == "trainer_inferred" then
      add("Probably a trainer: learn level unknown (visit a trainer to record it)")
    elseif source == "unknown" then
      add("Source unknown; the game data looks incomplete, so it may not be obtainable")
    elseif source == "item" then
      for i = 1, #r.ri, 2 do
        local itemID, supply = r.ri[i], ns.VendorSupply(r.ri[i])
        local where = supply == "unlimited" and ("vendor " .. FormatMoney(VendorCost(ns.Items[itemID].b)))
          or supply == "limited" and ("vendor (limited) " .. FormatMoney(VendorCost(ns.Items[itemID].b)))
          or AuctionWhere(itemID)
        add("%s: learn at skill %d, %s", ItemName(itemID), r.ri[i + 1], where)
      end
    end
  end
  local where, fromSkillUp = ns.PatternWhere(spellID)
  if #sources > 0 and where then
    for _, line in ipairs(where) do add("  %s", line) end
    if fromSkillUp then add("  |cffa0a0a0(where from SkillUp Forever)|r") end
  end
  return lines
end

local function FindRecipe(query)
  query = query:lower()
  local partial
  for spellID, recipe in pairs(ns.Recipes) do
    local name = recipe.n:lower()
    if name == query then return spellID end
    if not partial and name:find(query, 1, true) then partial = spellID end
  end
  return partial
end

local function PrintTop(limit, profession)
  local filter = "mine"
  local hasSkills = false
  for name in pairs(ns.ProfessionNames) do if ns.SkillLevel(name) then hasSkills = true end end
  if not hasSkills then filter = "all" end
  local rows = {}
  for _, e in ipairs(ns.Rank(filter, profession)) do
    if e.profit then table.insert(rows, e) end
  end
  ns.SortRows(rows, "profit")
  print(string.format("|cffffd100Top %d crafts%s|r (%d fully priced%s)", limit,
    profession and (" for " .. profession) or "", #rows,
    filter == "all" and "; no professions detected, showing all recipes" or ", known or learnable"))
  for i = 1, math.min(limit, #rows) do
    local e = rows[i]
    local color = e.color and ("|c" .. ns.ColorCodes[e.color]) or ""
    print(string.format("%2d. %s%s|r (%s): %s%s%s", i, color, e.recipe.n, e.recipe.p, FormatMoney(e.profit),
      e.known and "" or "  (not learned)", e.belowVendor and "  |cffff4040(vendor)|r" or ""))
  end
end

-- Case-insensitive profession name match, e.g. "leatherworking" -> "Leatherworking".
local function ProfessionName(text)
  if text == "" then return nil end
  for name in pairs(ns.ProfessionNames) do
    if name:lower() == text:lower() then return name end
  end
  return false
end

-- /prof debug: which game API each feature uses on this client. Each feature lists alternatives
-- in the order the code tries them, as { name, function, ... }; the first whose functions all
-- exist is in use. Keep in step with the code when adding or changing an API call.
local API_FEATURES = {
  { "Prices", { "Auctionator", "Auctionator.API.v1.GetAuctionPriceByItemID" } },
  { "Price updates", { "Auctionator", "Auctionator.API.v1.RegisterForDBUpdate" }, optional = true },
  { "Skill levels", { "skill list", "GetNumSkillLines", "GetSkillLineInfo" },
    { "professions", "GetProfessions", "GetProfessionInfo" } },
  { "Known recipes", { "C_TradeSkillUI", "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo" },
    { "Classic trade skills", "GetTradeSkillLine", "GetNumTradeSkills", "GetTradeSkillInfo" } },
  { "Known recipes (craft window)", { "Classic crafts", "GetCraftDisplaySkillLine", "GetNumCrafts", "GetCraftInfo" },
    optional = true },
  { "Open recipe", { "C_TradeSkillUI", "C_TradeSkillUI.OpenRecipe" },
    { "select in open Classic window", "GetTradeSkillLine", "GetNumTradeSkills", "GetTradeSkillInfo" } },
  { "Trainer recording", { "trainer services", "GetNumTrainerServices", "GetTrainerServiceInfo",
    "GetTrainerServiceSkillReq" } },
  { "Trainer filters", { "trainer filters", "GetTrainerServiceTypeFilter", "SetTrainerServiceTypeFilter" },
    optional = true },
  { "Rested XP", { "rested XP", "GetXPExhaustion", "UnitXPMax", "IsResting" }, optional = true },
  { "Materials you hold", { "C_Item", "C_Item.GetItemCount" }, { "global", "GetItemCount" }, optional = true },
  { "Client language", { "GetLocale", "GetLocale" }, optional = true },
  { "Upgrades per random suffix", { "Auctionator's Forever suffixes", "Auctionator.Utilities.SuffixBonusIDs",
    "Auctionator.Utilities.SuffixLabels", "Auctionator.Database.GetPrice", "Auctionator.Database.GetPriceAge" },
    optional = true },
  { "Merchant recording", { "C_MerchantFrame", "C_MerchantFrame.GetItemInfo", "GetMerchantNumItems", "GetMerchantItemID" },
    { "Classic merchant", "GetMerchantItemInfo", "GetMerchantNumItems", "GetMerchantItemID" } },
  { "Disenchant (items not in data)", { "C_Item", "C_Item.GetItemInfo" }, { "GetItemInfo", "GetItemInfo" } },
  { "Disenchant recording", { "loot source", "GetLootSourceInfo", "C_Item.GetItemIDByGUID", "GetNumLootItems",
    "GetLootSlotLink", "GetLootSlotInfo" },
    { "bag click", "C_Container.UseContainerItem", "C_Container.GetContainerItemID", "SpellIsTargeting",
      "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo" },
    { "bag click (old API)", "UseContainerItem", "GetContainerItemID", "SpellIsTargeting", "GetNumLootItems",
      "GetLootSlotLink", "GetLootSlotInfo" } },
  { "Disenchant deals (item list)", { "Auctionator price database", "Auctionator.Database.db" },
    { "Profit's item data", "Auctionator.API.v1.GetAuctionPriceByItemID" } },
  { "Disenchant deals (load items)", { "C_Item", "C_Item.RequestLoadItemDataByID" }, optional = true },
  { "Disenchant (skip non-gear)", { "C_Item", "C_Item.GetItemInfoInstant" }, { "GetItemInfoInstant", "GetItemInfoInstant" },
    optional = true },
  { "Disenchant deals (AH search)", { "Auctionator", "Auctionator.API.v1.MultiSearchExact" }, optional = true },
  { "Pattern last seen", { "Auctionator", "Auctionator.API.v1.GetAuctionAgeByItemID" }, optional = true },
  { "Stock column", { "AHledger", "AHledgerAPI.GetPrice" }, optional = true, integration = "AHledger" },
  { "Posting duration (realm time)", { "GetGameTime", "GetGameTime" }, optional = true },
  { "Best batch: your gold", { "GetMoney", "GetMoney" }, optional = true },
  { "Your last sale and return", { "Journalator logs", "Journalator.Archiving.GetRange" }, optional = true,
    integration = "Journalator" },
  { "Trainer levels and fees", { "SkillUp Forever", "SkillUpForever.API.RecipeRequirement" }, optional = true,
    integration = "SkillUpForever" },
  { "Where patterns come from", { "SkillUp Forever", "SkillUpForever.API.RecipeSources" }, optional = true,
    integration = "SkillUpForever" },
  { "Leveling path (/prof path)", { "SkillUp Forever", "SkillUpForever.API.Professions" }, optional = true,
    integration = "SkillUpForever" },
  { "Patterns in quick scans", { "Auctionator scan event", "Auctionator.EventBus.Register",
    "Auctionator.IncrementalScan.Events.ScanComplete" }, optional = true },
  { "Vendor prices from the game", { "C_Item", "C_Item.IsItemDataCachedByID", "C_Item.GetItemInfo" },
    { "GetItemInfo", "C_Item.IsItemDataCachedByID", "GetItemInfo" }, optional = true },
  { "Recipe materials from the game", { "C_TradeSkillUI", "C_TradeSkillUI.GetRecipeSchematic" }, optional = true },
  { "Upgrades tab", { "Forever Leveling BiS", "ForeverLevelingBiS_API.GetGain", "ForeverLevelingBiS_API.OnChanged",
    "ForeverLevelingBiS_API.GetSpec", "ForeverLevelingBiS_API.ScoreItem", "GetInventoryItemLink", "UnitLevel" },
    optional = true, integration = "ForeverLevelingBiS" },
  { "Window tabs", { "panel tabs", "C_XMLUtil.GetTemplateInfo", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab" },
    { "Classic tabs", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab" }, optional = true },
  { "Shopping lists", { "Auctionator", "Auctionator.API.v1.CreateShoppingList", "Auctionator.API.v1.ConvertToSearchString" },
    optional = true },
  { "Create All time", { "Professions window", "C_TradeSkillUI.GetCraftableCount", "EventRegistry.RegisterCallback" },
    optional = true },
  { "Link in the game's options", { "Settings", "Settings.RegisterCanvasLayoutCategory", "Settings.RegisterAddOnCategory" },
    { "Interface options", "InterfaceOptions_AddCategory" }, optional = true },
  { "Cast times (gold per hour)", { "C_Spell", "C_Spell.GetSpellInfo" }, { "GetSpellInfo", "GetSpellInfo" },
    optional = true },
  { "Listed quantities", { "Auctionator price database", "Auctionator.Database.db" }, optional = true },
  { "Market depth (full scans)", { "Auctionator scan event", "Auctionator.EventBus.Register",
    "Auctionator.FullScan.Events.ScanComplete" }, optional = true },
  { "Market depth (item searches)", { "C_AuctionHouse", "C_AuctionHouse.GetNumCommoditySearchResults",
    "C_AuctionHouse.GetCommoditySearchResultInfo", "C_AuctionHouse.HasFullCommoditySearchResults" }, optional = true },
  { "Material scan", { "Auctionator search queue", "Auctionator.AH.SendSearchQueryByItemKey",
    "C_AuctionHouse.MakeItemKey", "Auctionator.AH.Events.CommoditySearchResultsReady" }, optional = true },
  { "Item tooltip", { "tooltip data", "TooltipDataProcessor.AddTooltipPostCall", "Enum.TooltipDataType" },
    { "OnTooltipSetItem", "GameTooltip.HookScript", "GameTooltip.GetItem" } },
  { "Addon version", { "C_AddOns", "C_AddOns.GetAddOnMetadata" }, { "GetAddOnMetadata", "GetAddOnMetadata" },
    optional = true },
  { "Minimap button", { "LibDBIcon", "LibDBIcon10_Profit" }, optional = true },
  { "Dropdowns", { "menu system", "MenuUtil", "DropdownButtonMixin" },
    { "UIDropDownMenu", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetText" } },
}

local function Exists(path)
  local value = _G
  for key in path:gmatch("[^.]+") do
    if type(value) ~= "table" then return false end
    value = value[key]
  end
  return value ~= nil
end

-- Plain text (no color codes) so it pastes cleanly into a bug report.
local function DebugText()
  local lines = {}
  local function add(fmt, ...) table.insert(lines, string.format(fmt, ...)) end
  local version, build, _, interface = GetBuildInfo()
  local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
  local addonVersion = metadata and metadata(addonName, "Version")
  -- The packager fills in the version from the release tag; a copy from git still has the placeholder.
  if addonVersion and addonVersion:find("^@") then addonVersion = "dev" end
  add("Profit %s: client %s.%s, interface %s, data build %s", addonVersion or "?", version, build,
    tostring(interface), ns.DataBuild or "?")
  local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
  add("From the game instead of the data: %d vendor prices, %d recipes' materials", Count(ProfitDB.liveSell),
    Count(ProfitDB.liveRecipes))
  for _, feature in ipairs(API_FEATURES) do
    local using, missing = nil, {}
    for a = 2, #feature do
      local alternative = feature[a]
      local absent = {}
      for i = 2, #alternative do
        if not Exists(alternative[i]) then table.insert(absent, alternative[i]) end
      end
      if #absent == 0 then using = alternative[1] break end
      table.insert(missing, alternative[1] .. " (no " .. table.concat(absent, ", ") .. ")")
    end
    if using then
      add("  %s: %s%s", feature[1], using, feature.integration and ns.SwitchedOff(feature.integration)
        and " (switched off in Options)" or "")
    else
      add("  %s: %s%s", feature[1], feature.optional and "not available, " or "MISSING, ", table.concat(missing, "; "))
    end
  end
  local professions, known = {}, 0
  for name, skill in pairs(ProfitCharDB.skills) do table.insert(professions, name .. " " .. skill) end
  for _, recipes in pairs(ProfitCharDB.known) do for _ in pairs(recipes) do known = known + 1 end end
  local trainer, merchant, disenchants = 0, 0, 0
  for _ in pairs(ProfitDB.trainer) do trainer = trainer + 1 end
  for _ in pairs(ProfitDB.merchant) do merchant = merchant + 1 end
  for _, d in pairs(ProfitDB.disenchant) do disenchants = disenchants + d.n end
  table.sort(professions)
  add("  Character: %s; %d known recipes", #professions > 0 and table.concat(professions, ", ")
    or "no professions detected", known)
  add("  Recorded: %d trainer recipes, %d merchant items, %d disenchant%s", trainer, merchant, disenchants,
    disenchants == 1 and "" or "s")
  if SkillUpForever then
    add("  SkillUp Forever disenchant patch: %s", ProfitSkillUpPatched and "applied" or "not applied")
  end
  return table.concat(lines, "\n")
end

SLASH_PROFIT1 = "/profit"
SLASH_PROFIT2 = "/prof"
SlashCmdList.PROFIT = function(msg)
  msg = strtrim(msg or "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  if cmd == "" then
    if ns.ToggleWindow then ns.ToggleWindow() end
  elseif cmd == "help" then
    print("/prof - open the Profit window")
    print("/prof config - Profit's options")
    print("/prof top [count] [profession] - most profitable known or learnable crafts")
    print("/prof <recipe name> - cost and profit breakdown for one recipe")
    print("/prof path - level Enchanting and your other profession together, from SkillUp Forever's routes")
    print("/prof rested - your characters' rested XP and when it's full")
    print("/prof rested <0-5> - your Well Rested rank (Legacy) for every character, which the game doesn't tell addons")
    print("/prof tooltip - show or hide craft costs and disenchant values in item tooltips")
    print("/prof minimap - show or hide the minimap button")
    print("/prof changelog - what's new in each update")
    print("For bug reports and sharing data:")
    print("/prof export - copy what you've recorded (trainers, merchants and disenchants) to share")
    print("/prof debug - details to include in a bug report")
    print("/prof testdisenchant - show the \"didn't expect\" popup after your next disenchant")
  elseif cmd == "top" then
    local count, profession = rest:match("^(%d*)%s*(.-)$")
    local name = ProfessionName(profession)
    if name == false then print("Unknown profession \"" .. profession .. "\"") return end
    PrintTop(tonumber(count) or 10, name)
  elseif cmd == "path" then
    ns.ShowPath()
  elseif cmd == "export" then
    if ns.ShowExport then ns.ShowExport() end
  elseif cmd == "changelog" then
    if ns.ShowChangelog then ns.ShowChangelog() end
  elseif cmd == "testdisenchant" then
    if ns.TestNextDisenchant then ns.TestNextDisenchant() end
  elseif cmd == "debug" then
    if ns.ShowText then
      ns.ShowText("Profit: debug info", "Press Ctrl+C (Cmd+C on Mac) to copy, then paste it into your bug report " ..
        "at github.com/ExcEssIv3/profit/issues.", DebugText())
    else
      print(DebugText())
    end
  elseif cmd == "config" or cmd == "options" then
    if ns.OpenOptions then ns.OpenOptions() end
  elseif cmd == "minimap" then
    if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
  elseif cmd == "tooltip" then
    if ns.ToggleTooltip then ns.ToggleTooltip() end
  elseif cmd == "rested" then
    if rest ~= "" and not ns.SetWellRested(tonumber(rest)) then
      print("Profit: /prof rested <0-5> sets your Well Rested rank (the Legacy perk) for every character")
      return
    end
    print("|cffffd100Profit:|r rested XP")
    for _, line in ipairs(ns.RestedLines()) do print("  " .. line) end
  else
    local spellID = FindRecipe(msg)
    if not spellID then print("No recipe matching \"" .. msg .. "\"") return end
    for i, line in ipairs(ns.BreakdownLines(spellID)) do
      if line ~= " " then print((i == 1 and "" or "  ") .. line) end
    end
  end
end

-- Called when prices, recordings or known recipes change; the window replaces it.
function ns.Refresh() end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
frame:SetScript("OnEvent", function(_, event, itemID)
  if event == "GET_ITEM_INFO_RECEIVED" then
    ns.UpgradeItemLoaded(itemID)
    -- Only the first time: the game drops and reloads items, and each reload would redraw the window.
    if requested[itemID] == true then
      requested[itemID] = "loaded"
      ns.Refresh()
    end
    return
  end
  if Auctionator.API.v1.RegisterForDBUpdate then
    Auctionator.API.v1.RegisterForDBUpdate(addonName, function() ns.Refresh() end)
  end
  ns.WatchMarket()
  -- A game newer than the data: say so once per build. Vendor prices and your recipes' materials come from the game
  -- (ns.SellValue, Known.lua); the rest may be out of date until Profit's data is regenerated.
  local _, build = GetBuildInfo()
  local dataBuild = tonumber(ns.DataBuild and ns.DataBuild:match("(%d+)$"))
  if tonumber(build) and dataBuild and tonumber(build) > dataBuild and ProfitDB.buildWarned ~= build then
    ProfitDB.buildWarned = build
    print(string.format("|cffffd100Profit:|r its data is from client build %d, and your game is %s. It takes vendor " ..
      "prices and your recipes' materials from the game; skill levels and other recipes may be out of date until " ..
      "Profit is updated.", dataBuild, build))
  end
  -- Upgrades: score this character's after login, and again when BiS says its gear, level or spec changed.
  ns.ScanUpgrades()
  if ns.Installed("ForeverLevelingBiS") and ForeverLevelingBiS_API.OnChanged then
    ForeverLevelingBiS_API.OnChanged(function() ns.ScanUpgrades() end)
  end
end)
