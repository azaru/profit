local addonName, ns = ...

-- Global names (frames, slash commands) are prefixed "Profit". Avoid "Professions...": Blizzard's
-- own profession window is the global ProfessionsFrame.

-- The Profit window (/prof): a sortable, filterable list of recipes with a detail pane,
-- and the export window (/prof export). Built from basic templates that exist in both the
-- Classic and modern UI.

local ROWS, ROW_HEIGHT = 18, 18
-- "disenchant" lists auction house gear to buy and disenchant instead of recipes; only offered
-- to enchanters.
local FILTERS = {
  { "favorites", "Favorites" }, { "known", "Known only" }, { "characters", "Known by my characters" },
  { "available", "Known + available" }, { "all", "All recipes" }, { "disenchant", "Disenchant from AH" },
}
local DEFAULT_FILTER = 2 -- Known only (saved by key, so the order can change)
-- Where crafted items are sold, for revenue and profit (see ns.Evaluate).
-- Safe needs AHledger's sales and usual prices (ns.Evaluate), so it's listed only while Profit uses AHledger.
-- The Disenchant tab sells by disenchanting instead (SellFor).
local SELL_TO = { { "auction", "Sell: AH" }, { "vendor", "Sell: Vendor" }, { "highest", "Sell: Highest" },
  { "safe", "Sell: Safe" } }
local function SellChoices()
  if ns.Uses("AHledger") then return SELL_TO end
  return { SELL_TO[1], SELL_TO[2], SELL_TO[3] }
end
-- The Disenchant tab's: the materials at their lowest auction, or as Sell: Safe counts them (needs AHledger).
local DE_SELL_TO = { { "disenchant", "Sell: AH" }, { "desafe", "Sell: Safe" } }
local function DeSellChoices() return ns.Uses("AHledger") and DE_SELL_TO or { DE_SELL_TO[1] } end
-- What the box next to it sets: a number of crafts for every recipe, or gold to spend or to earn,
-- which gives each recipe its own number of crafts (ns.CraftsFor).
local BATCH_MODES = { { "crafts", "Crafts" }, { "spend", "Gold to spend" }, { "earn", "Gold to earn" },
  { "best", "Best batch" } } -- best: up to each recipe's first big price jump (ns.BatchSteps); no number
local Money, Total -- defined below; need state
local CraftsText -- defined below; needs state
local RevenueText -- defined below; needs state
local StockText
local PerHourText -- defined below; needs Money
local MarginText -- defined below; needs Money
local TimeText -- defined below
-- key, title, width, justify, title in "Disenchant from AH" ("" hides the column). fit: shrink to
-- the widest value in the list (width is the most it takes; 0: as wide as it needs, out of the "name" column's room),
-- and give the rest to the "name" column;
-- text(e) is the cell's text. batch: money for the row's whole batch (Total), or per craft (right-click
-- the title, see Each); the title says which, and sorting follows what's shown (e["t_" .. key]).
-- tip: what the column is, in its title's tooltip on the Crafts and Disenchant tabs (text, or a function giving it).
local COLUMNS = {
  { "favorite", "", 20, "CENTER", "" }, -- the favorite star (row.star), not text
  -- how far to trust the batch's profit, 0 to 10 (ns.Confidence), in its color
  { "confidence", "Conf", 40, "CENTER", "", fit = true, text = function(e)
    return e.confidence and string.format("|cff%s%d|r", ns.ConfidenceColors[e.confidence + 1], e.confidence) or "" end,
    tip = "Confidence, 0 to 10: how far to trust this profit. It weighs the chance the item sells against what " ..
      "you lose if it doesn't. Green (7 or more) is a safe bet, red a gamble. Select the recipe for why." },
  -- days for what's listed of the item plus the batch to sell, from AHledger (ns.Pace); "" without it
  { "stock", "Stock", 50, "RIGHT", "", fit = true, text = function(e) return StockText(e) end,
    tip = "Days for what's listed of the item, plus your batch, to sell, from AHledger's sales. Green: fast. " ..
      "White: steady. Yellow: slow. Grey: barely sells. Red: its price is far above the usual, so that pace may not hold." },
  -- each row's crafts, when spending or earning gold (the title is "" otherwise, and the column takes no room)
  { "crafts", "Crafts", 50, "RIGHT", "", fit = true, text = function(e) return CraftsText(e) end,
    tip = "How many crafts this recipe's batch is, for what Batch is set to. A red - means no batch fits: select " ..
      "the recipe for why." },
  { "profit", "Profit", 100, "RIGHT", "Profit", fit = true, batch = true,
    text = function(e) return Money(Total(e, e.profit, "profit"), true) end,
    tip = "What you keep: what the crafted items sell for, less the auction house's cut and the materials." },
  -- profit as a share of the cost (ns.Evaluate's margin): what each gold spent brings back
  { "margin", "%", 60, "RIGHT", "", fit = true, text = function(e) return MarginText(e) end,
    tip = "Profit as a share of what the materials cost. 50%: each gold spent comes back as 1g 50s." },
  -- gold per hour for a batch of state.crafts (ns.PerHour); "!" when the last scan listed too few materials
  { "perHour", "Gold/h", 110, "RIGHT", "", fit = true, text = function(e) return PerHourText(e) end,
    tip = "Profit per hour of crafting: the batch's profit over the time it takes to craft. A red ! means your " ..
      "last scan listed fewer materials than the batch needs." },
  -- how long the batch takes (ns.Batch's seconds)
  { "seconds", "Time", 60, "RIGHT", "", fit = true, text = function(e) return TimeText(e) end,
    tip = "How long the batch takes to craft." },
  { "name", "Recipe", 220, "LEFT", "Item",
    tip = "The recipe, in the color of your chance of a skill point from it: orange (always), yellow, green " ..
      "(rarely) or grey (never). Click one for its details." },
  -- what an item disenchants into (Disenchant from AH only), green what SkillUp Forever's Enchanting route still needs
  { "gives", "", 0, "LEFT", "Gives", fit = true, text = function(e) return e.gives or "" end },
  -- the Disenchant tab's: BoP or BoE, green when one of your characters can (ns.WhoDisenchants), after the Enchanting
  -- it needs when that's more than having it (never in Forever)
  { "enchanting", "", 0, "LEFT", "", fit = true, text = function(e)
    if not e.enchanting then return "" end
    return string.format("%s%s%s|r", e.deCan and "|cff40c040" or "|cffff4040", e.enchanting > 1 and e.enchanting .. " " or "",
      e.deBop and "BoP" or e.deBop == false and "BoE" or "?")
  end, tip = "Whether the item binds on pickup (BoP) or on equip (BoE), green when one of your characters can " ..
    "disenchant it. Select the recipe for who." },
  { "yellow", "Skill", 110, "LEFT", "Skill",
    tip = "\"known\", or where to learn it and the skill that takes: trainer 40, pattern 15. A book: your skill is " ..
      "enough to learn it from its trainer (dim: not yet). A coin: its pattern was on the auction house in " ..
      "Auctionator's last full scan (dim: only seen before). With Known by my characters, who knows it." },
  { "cost", "Cost", 110, "RIGHT", "Buy for", fit = true, batch = true,
    text = function(e) return Money(Total(e, e.cost, "cost")) end,
    tip = "What the materials cost: auction materials from the cheapest auctions seen, vendor materials at the " ..
      "vendor's price." },
  { "revenue", "Sells for", 130, "RIGHT", "Disenchant", fit = true, batch = true,
    text = function(e) return RevenueText(e) end,
    tip = function()
      return "What the crafted items sell for, after the auction house's cut. Red v: a vendor pays more. Red ^: " ..
        "over " .. (ProfitDB.highPricePct or ns.DEFAULT_HIGH_PRICE) .. "% above what it usually sells for (with " ..
        "AHledger). (vendor): counted as sold to a vendor. (DE): disenchanted, and its materials sold."
    end },
}
local LIST_WIDTH = 0
for _, c in ipairs(COLUMNS) do LIST_WIDTH = LIST_WIDTH + c[3] end
-- The Crafts tab's columns the player can hide in Options (ProfitDB.hideColumns), all but the recipe's name:
-- { key, label }.
local COLUMN_LABELS = { favorite = "Favorite star", confidence = "Conf (how sure the profit is)", margin = "% (margin)",
  seconds = "Time", gives = "Gives (Disenchant from AH)", enchanting = "Enchanting (Disenchant tab)", yellow = "Skill", cost = "Cost" }
ns.WindowColumns = {}
for _, c in ipairs(COLUMNS) do
  if c[1] ~= "name" then table.insert(ns.WindowColumns, { c[1], COLUMN_LABELS[c[1]] or c[2] }) end
end
function ns.ColumnShown(key) return not (ProfitDB and ProfitDB.hideColumns and ProfitDB.hideColumns[key]) end
-- Whether one of the window's controls (CONTROLS, below) shows: ProfitDB.hideControls[key], true to hide it, false to
-- show it; when unset, every one shows but those that start hidden (Options' Filters page adds them).
local STARTS_HIDDEN = { craftMode = true }
function ns.ControlShown(key)
  local hidden = ProfitDB and ProfitDB.hideControls and ProfitDB.hideControls[key]
  if hidden == nil then return not STARTS_HIDDEN[key] end
  return not hidden
end
-- Tabs below the window; Upgrades only while Forever Leveling BiS is installed (ns.UpgradesAvailable).
-- Disenchant is Crafts with each craft disenchanted and its materials sold (Sell: Disenchant in ns.Evaluate), while
-- disenchanting is shown (Options).
local TABS = { { "crafts", "Crafts" }, { "disenchant", "Disenchant" }, { "upgrades", "Upgrades" } }
-- The Upgrades tab's columns (ns.Upgrades): COLUMNS key -> { title, text(e) }, or the row's own field; the other
-- columns are empty there.
local UPGRADE_COLUMNS = {
  profit = { "Gain", function(e) return string.format("|cff40c040+%.1f|r", e.profit) end },
  -- the gain as a share of what it replaces ("-" for an empty slot)
  margin = { "%", function(e) return e.margin and string.format("+%d%%", math.floor(e.margin + 0.5)) or "|cff808080-|r" end },
  perHour = { "Per gold", function(e) return e.perHour and string.format("%.2f", e.perHour) or "|cff808080-|r" end },
  seconds = { "Slot" },
  -- "(random)": its gain leaves out the random suffix
  name = { "Item", function(e)
    return e.random and (e.name .. " |cffa0a0a0(random)|r") or e.name end },
  gives = { "For" }, -- the character it's an upgrade for
  -- "AH", or who crafts it in their skill color, "(learn)" when they have to learn the recipe first
  yellow = { "From", function(e)
    if e.source == "auction" then return "AH" end
    local code = e.color and ns.ColorCodes[e.color]
    local text = (e.crafter:match("^(%S+)") or e.crafter) .. (e.known and "" or " (learn)")
    return code and ("|c" .. code .. text .. "|r") or text
  end },
  cost = { "Price", function(e) return Money(e.cost) end }, -- the auction price, or what crafting it costs
}

local state = { filter = DEFAULT_FILTER, profession = nil, sellTo = "auction", deSellTo = "disenchant", search = "", sortKey = "profit", ascending = false,
  offset = 0, crafts = 1, batchMode = "crafts", amount = 5, perCraft = {}, -- amount: gold
  tab = "crafts", sorts = {}, -- sorts: each tab's { sortKey, ascending } while another tab is shown
  upChar = false, upSlot = false, upMaxGold = nil, -- Upgrades' filters: whose (false: all), a slot's name (false:
  -- all), the most to pay in gold,
  upBest = false, -- and the best in each slot: false (all), "gain" (the biggest) or "value" (the most per gold),
  upAvailable = false, -- recipes your characters can learn now too
  upCheapest = true, -- only the cheaper way for items you can buy or craft (ns.Upgrades' cheapest)
  upAnyArmor = false, -- and lighter armor than the wearer's class too
  profitable = false, -- Crafts: only recipes that make a profit with a batch
  skillUps = false, -- and only recipes that can still give a skill point to whoever crafts them
  confident = false, -- and only recipes whose Confidence is CONFIDENT or more
  deSure = false } -- Disenchant: only crafts that disenchant into one material (ns.DisenchantSure)
-- Kept per character in ProfitCharDB.window, so the window opens as it was left; the filter by its key.
local SAVED = { "profession", "sellTo", "deSellTo", "sortKey", "ascending", "crafts", "batchMode", "amount", "perCraft",
  "tab", "sorts", "upChar", "upSlot", "upMaxGold", "upBest", "upAvailable", "upCheapest", "upAnyArmor", "profitable",
  "skillUps", "confident", "deSure" }
local CONFIDENT = 7 -- the lowest Confidence "Confident only" keeps: the greens
local function SaveState()
  local saved = { filter = FILTERS[state.filter][1] }
  for _, key in ipairs(SAVED) do saved[key] = state[key] end
  ProfitCharDB.window = saved
end
local function LoadState()
  local saved = ProfitCharDB.window
  if not saved then return end
  for _, key in ipairs(SAVED) do if saved[key] ~= nil then state[key] = saved[key] end end
  -- "trainable" and "mine" (Known + learnable) were merged into "available".
  local key = (saved.filter == "trainable" or saved.filter == "mine") and "available" or saved.filter
  for i, filter in ipairs(FILTERS) do if filter[1] == key then state.filter = i end end
  if state.tab == "crafted" then state.tab = "upgrades" end -- Crafted upgrades joined Upgrades
  if state.upBest == true then state.upBest = "gain" end -- it was a checkbox
end
local rows, window, Update = {}
local stateLoaded = false -- LoadState once, by the window or Options, whichever comes first
local function EnsureState()
  if not stateLoaded then LoadState() stateLoaded = true end
end

function Money(copper, colorSign)
  if not copper then return "|cff808080-|r" end
  local text = ns.FormatMoney(copper)
  if colorSign then return (copper < 0 and "|cffff4040" or "|cff40c040") .. text .. "|r" end
  return text
end

local function UpgradesTab() return state.tab == "upgrades" end
-- The tabs that list recipes: Crafts, and Disenchant, which sells them by disenchanting.
local function RecipeTab() return state.tab == "crafts" or state.tab == "disenchant" end
local function SellFor() return state.tab == "disenchant" and state.deSellTo or state.sellTo end
-- Whether a column is hidden in the list shown: only the Crafts tab's, in Options.
local function Hidden(col)
  return RecipeTab() and not ns.ColumnShown(col[1])
end
-- The column titles and texts of the tab shown, when it isn't Crafts (UPGRADE_COLUMNS).
local function TabColumns() return UpgradesTab() and UPGRADE_COLUMNS or nil end
-- Upgrades' Best per slot choices (state.upBest; "all" for false).
local BEST_LABELS = { all = "All upgrades", gain = "Best per slot: gain", value = "Best per slot: per gold" }
-- What Upgrades lists (ns.Upgrades' opts).
local function UpgradeOptions()
  return { available = state.upAvailable, anyArmor = state.upAnyArmor, cheapest = state.upCheapest }
end
-- Skill colors that can still give a skill point (ns.Color).
local SKILL_UP = { orange = true, yellow = true, green = true }
local function DisenchantMode() return RecipeTab() and FILTERS[state.filter][1] == "disenchant" end
-- Whether the list is auction house items (one each) instead of recipes.
local function ItemList() return not RecipeTab() or DisenchantMode() end

-- Whether a batch column shows money per craft instead of for the whole batch, in this batch mode:
-- state.perCraft[mode][key] when the player right-clicked its title, else the default. With gold to
-- spend every batch costs about that much, and with gold to earn every batch makes about that much,
-- so those columns default to per craft.
local PER_CRAFT = { spend = { cost = true }, earn = { profit = true } }
local function Each(key)
  local chosen = state.perCraft[state.batchMode]
  if chosen and chosen[key] ~= nil then return chosen[key] end
  return PER_CRAFT[state.batchMode] and PER_CRAFT[state.batchMode][key] or false
end

-- A recipe row's money in column `key` for its batch (e.crafts crafts; nil when none fits), or per
-- craft (Each); items in Disenchant from AH are one each.
function Total(e, copper, key)
  if not copper or ItemList() or Each(key) then return copper end
  return e.crafts and copper * e.crafts
end

-- A column's title: "Profit x20" for 20 crafts, "Profit total" when each row has its own crafts,
-- "Profit each" per craft.
local function HeaderText(col)
  if Hidden(col) then return "" end
  local tab = TabColumns()
  if tab then return tab[col[1]] and tab[col[1]][1] or "" end
  if DisenchantMode() then return col[5] end
  if col[1] == "crafts" then return state.batchMode == "crafts" and "" or col[2] end
  if col[1] == "enchanting" then return state.tab == "disenchant" and "Enchanting" or "" end
  if col[1] == "stock" and not ns.Uses("AHledger") then return "" end
  if not col.batch then return col[2] end
  if state.batchMode == "crafts" and state.crafts == 1 then return col[2] end
  if Each(col[1]) then return col[2] .. " each" end
  return col[2] .. (state.batchMode == "crafts" and (" x" .. state.crafts) or " total")
end

function CraftsText(e)
  if ItemList() or state.batchMode == "crafts" then return "" end
  if e.crafts then return tostring(e.crafts) end
  return e.noBatch == "max" and ("|cffff4040>" .. ns.MAX_CRAFTS .. "|r") or "|cffff4040-|r"
end

-- Why a recipe has no batch for the gold to spend or earn (ns.CraftsFor), for its details.
local NO_BATCH = {
  price = "a material or the crafted item has no price",
  budget = "one craft costs more than that",
  max = "it takes more than " .. ns.MAX_CRAFTS .. " crafts",
  market = "the auctions seen get too dear before it gets there",
  loss = "it loses money",
  slow = "a batch that big doesn't sell fast, so Sell: Safe counts it at the vendor's price",
  flat = "its materials cost the same at any size (only their lowest auction is known, or vendors sell them)",
  gold = "your gold doesn't pay for one craft",
}
local function NoBatchText(e)
  local why = NO_BATCH[e.noBatch] or "no price"
  if e.noBatch == "listed" then
    why = (e.mostCrafts or 0) > 0 and string.format("your last scan listed the materials for %d craft%s",
      e.mostCrafts, e.mostCrafts == 1 and "" or "s") or "your last scan didn't list the materials for one craft"
  end
  if state.batchMode == "crafts" then return string.format("Can't make %d crafts: %s.", state.crafts, why) end
  if state.batchMode == "best" then
    if e.noBatch == "pace" then why = "not one craft's worth sells in " .. ns.PaceDays()[2] .. " days" end
    if e.noBatch == "thin" then why = "one craft makes under " .. ns.MinMarginPct() .. "% on its cost" end
    if e.noBatch == "high" then
      why = "its price is well over the usual, and near the usual one a craft makes under " .. ns.MinMarginPct() .. "%"
    end
    return string.format("No best batch: %s.", why)
  end
  local gold = ns.FormatMoney(math.floor(state.amount * 10000 + 0.5))
  return string.format(state.batchMode == "spend" and "No batch for %s: %s." or "Doesn't make %s: %s.", gold, why)
end

-- What Rank prices each recipe's batch for (see ns.Rank).
local function BatchSpec()
  if state.batchMode == "crafts" then return state.crafts end
  return { mode = state.batchMode, amount = state.batchMode == "best" and 0 or math.floor(state.amount * 10000 + 0.5) }
end

-- The selected recipe's crafts: its row's, or worked out when the list doesn't show it. nil when none fits.
local function SelectedCrafts()
  if state.batchMode == "crafts" then return state.crafts end
  for _, e in ipairs(state.list or {}) do
    if e.key == state.selected then return e.crafts end
  end
  local spec = BatchSpec()
  return state.selected and ns.CraftsFor(state.selected, SellFor(), spec.mode, spec.amount)
end

-- "Sells for": "v" marks an auction price below vendor value; with Sell: Highest, "(vendor)" marks
-- rows where the vendor pays more (and with Sell: Safe, "none" where neither counts); "^" marks an auction price
-- far above AHledger's usual one (ns.UsualPrice), except with Safe, which counts the usual one.
function RevenueText(e)
  if e.soldTo == "nothing" then return "|cffa0a0a0none|r" end
  if e.soldTo == "disenchant" then return Money(Total(e, e.revenue, "revenue")) .. " |cffa0a0a0(DE)|r" end
  if (SellFor() == "highest" or SellFor() == "safe") and e.soldTo == "vendor" then
    return Money(Total(e, e.revenue, "revenue")) .. " |cffa0a0a0(vendor)|r"
  end
  return Money(Total(e, e.revenue, "revenue")) .. (SellFor() == "auction" and e.belowVendor and " |cffff4040v|r" or "")
    .. (e.soldTo == "auction" and e.overUsual and SellFor() ~= "safe" and " |cffff4040^|r" or "")
end

-- "0.3d", colored by ns.PaceTier: green, white, yellow, grey. Red when the auction price is far above the
-- usual one (e.overUsual): the pace was at the usual price, so it says nothing about selling at this one
-- (Sell: Safe counts the usual price, so not there).
local PACE_COLORS = ns.PaceColors
function StockText(e)
  local days = e.stock
  if not days then return "" end
  return (e.overUsual and e.soldTo == "auction" and SellFor() ~= "safe" and "|cffff4040" or PACE_COLORS[ns.PaceTier(days)]) .. (days >= 100 and ">99d" or days < 10 and string.format("%.1fd", days)
    or string.format("%dd", math.floor(days))) .. "|r"
end

function MarginText(e)
  if not e.margin then return "|cff808080-|r" end
  return string.format("%s%d%%|r", e.margin < 0 and "|cffff4040" or "|cff40c040", math.floor(e.margin + 0.5))
end

function PerHourText(e)
  return Money(e.perHour, true) .. (e.short and " |cffff4040!|r" or "")
end

-- "45s", "2m 05s", "1h 05m"; "-" when a cast time is unknown.
function TimeText(e)
  local s = e.seconds and math.floor(e.seconds + 0.5)
  if not s then return "|cff808080-|r" end
  if s < 60 then return s .. "s" end
  if s < 3600 then return string.format("%dm %02ds", math.floor(s / 60), s % 60) end
  return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

-- The profession the list is for. On the Disenchant tab one that makes nothing to disenchant counts as all of them;
-- state.profession stays, for the Crafts tab.
local function Profession()
  local p = state.profession or false
  if p and p ~= "main" and state.tab == "disenchant" and not ns.MakesDisenchantable(p) then return false end
  return p
end

-- Profession dropdown choices: the character's own professions (with "Known by my characters", your other
-- characters' too), or every profession for "All recipes" (and when no professions have been detected yet). state.profession is false for
-- all professions, "main" for the character's primary professions, or a profession's name.
local function ProfessionChoices()
  local list = {}
  local filter = FILTERS[state.filter][1]
  for name in pairs(ns.ProfessionNames) do
    if filter == "all" or ns.HasProfession(name, filter == "characters") then table.insert(list, name) end
  end
  if #list == 0 then for name in pairs(ns.ProfessionNames) do table.insert(list, name) end end
  table.sort(list)
  local choices = { { false, "All professions" } }
  if next(ns.MainProfessions(filter == "characters")) then table.insert(choices, { "main", "Main professions" }) end
  local de = state.tab == "disenchant" -- there, only the professions with something to disenchant
  for _, name in ipairs(list) do
    if not de or ns.MakesDisenchantable(name) then table.insert(choices, { name, name }) end
  end
  return choices
end

local function SellLabel()
  for _, c in ipairs(SELL_TO) do if c[1] == state.sellTo then return c[2] end end
end

local function ProfessionLabel()
  local p = Profession()
  return p == "main" and "Main professions" or p or "All professions"
end

-- The window's controls, shared by the window and Options' Filters page, which sets them too and hides them
-- (ProfitDB.hideControls; a hidden one keeps its choice, but the search empties). By tab, each:
-- { key, label, kind ("dropdown", "check", "box": a number, "batch": a dropdown and a box, or "none"), choices()
-- as CreateDropdown's, get(), set(value) (state only: Apply redraws), text() for a dropdown's or box's label }.
local function FilterChoices()
  local choices = {}
  for i, filter in ipairs(FILTERS) do
    if filter[1] ~= "disenchant" or ns.ShowDisenchant() and ns.SkillLevel("Enchanting") or i == state.filter then
      table.insert(choices, { i, filter[2] })
    end
  end
  return choices
end
local function CharChoices()
  local names = {}
  for name, entry in pairs(ns.AllCharacters()) do
    if entry.gearGains or entry.craftedGains then table.insert(names, name) end
  end
  table.sort(names)
  local choices = { { false, "All characters" } }
  for _, name in ipairs(names) do table.insert(choices, { name, name:match("^(%S+)") or name }) end
  return choices
end
local function SlotChoices()
  local slots, seen = {}, {}
  for _, e in ipairs(ns.Upgrades("", UpgradeOptions())) do
    if not seen[e.slot] then seen[e.slot] = true table.insert(slots, e.slot) end
  end
  table.sort(slots)
  local choices = { { false, "All slots" } }
  for _, slot in ipairs(slots) do table.insert(choices, { slot, slot }) end
  return choices
end
local SOURCE_CHOICES = { { false, "Known by my characters" }, { true, "Known + available" } }
local BEST_CHOICES = { { false, BEST_LABELS.all }, { "gain", BEST_LABELS.gain }, { "value", BEST_LABELS.value } }
local function Label(choices, value)
  for _, c in ipairs(choices) do if c[1] == value then return c[2] end end
end
-- The batch box: crafts (whole, 1 to 999) or gold (decimals, "2.5" or "2,5"). Returns whether it changed.
local function BatchText()
  if state.batchMode == "best" then return "" end
  return state.batchMode == "crafts" and tostring(state.crafts) or string.format("%g", state.amount)
end
local function SetBatchText(text)
  if state.batchMode == "best" then return false end
  local value = tonumber(((text or ""):gsub(",", ".")))
  if state.batchMode == "crafts" then
    value = math.max(1, math.min(999, math.floor(value or state.crafts)))
    local changed = value ~= state.crafts
    state.crafts = value
    return changed
  end
  if not value or value <= 0 then value = state.amount end
  local changed = value ~= state.amount
  state.amount = value
  return changed
end
-- Max gold: empty (or 0) for no limit.
local function MaxGoldText() return state.upMaxGold and string.format("%g", state.upMaxGold) or "" end
local function SetMaxGoldText(text)
  local value = tonumber(((text or ""):gsub(",", ".")))
  value = value and value > 0 and value or nil
  local changed = value ~= state.upMaxGold
  state.upMaxGold = value
  return changed
end
local function Field(key) -- get and set for a state field, the list back at its top
  return function() return state[key] end, function(value) state[key], state.offset = value, 0 end
end
local CONTROLS = {
  { "Crafts and Disenchant tabs", {
    { key = "filter", label = "Filter", kind = "dropdown", choices = FilterChoices,
      get = function() return state.filter end, text = function() return FILTERS[state.filter][2] end,
      tip = "Which recipes to list. Known only: the ones this character knows. Known by my characters: your other " ..
        "characters' too (each one is added when you log in on it). Known + available: also the ones you can learn " ..
        "now, from a trainer or a pattern on sale. All recipes: every recipe in the game. Favorites: the ones you " ..
        "starred. Disenchant from AH (enchanters): gear on the auction house worth more disenchanted than it costs.",
      set = function(value)
        -- Recipes and items are different rows: keep the selection only within one kind.
        if (FILTERS[value][1] == "disenchant") ~= DisenchantMode() then state.selected = nil end
        state.filter, state.offset = value, 0
      end },
    { key = "profession", label = "Profession", kind = "dropdown", choices = ProfessionChoices,
      get = Profession, text = ProfessionLabel,
      set = function(value) state.profession, state.offset = value, 0 end },
    { key = "sell", label = "Sell (Crafts tab)", kind = "dropdown", choices = SellChoices, get = function() return state.sellTo end,
      text = SellLabel, set = function(value) state.sellTo = value end,
      tip = "Where the crafted items are sold, for Sells for and Profit. AH: at the lowest auction, after the cut. " ..
        "Vendor: to a vendor. Highest: whichever pays more. Safe (with AHledger): the auction house only for items " ..
        "that sell fast, at no more than their usual price; else the vendor." },
    { key = "deSell", label = "Sell (Disenchant tab)", kind = "dropdown", choices = DeSellChoices,
      get = function() return state.deSellTo end, text = function() return Label(DE_SELL_TO, state.deSellTo) end,
      set = function(value) state.deSellTo = value end,
      tip = "What the materials each craft disenchants into count for. AH: their lowest auction, after the cut. " ..
        "Safe (with AHledger): the auction house only when they sell fast, at no more than their usual price; else " ..
        "the vendor." },
    -- How the materials you can make are handled: Profit's Craft setting, the same on every character.
    { key = "craftMode", label = "Craft materials", kind = "dropdown", choices = function() return ns.CraftModes end,
      get = ns.CraftSetting, text = function() return Label(ns.CraftModes, ns.CraftSetting()) end,
      set = function(value)
        ProfitDB.craftMode, ProfitDB.craftMaterials = value, nil
        ns.ClearCraftsCache()
      end,
      tip = "Materials you can make. Cheapest: made when that costs less than buying, for the most profit. Best " ..
        "gold/h: made when that gives more gold per hour even at the lowest price it sells for, to craft faster; " ..
        "with Gold to earn or Best batch, as Cheapest, which reaches the gold in step. Fastest: always bought, the quickest. " ..
        "The same on all your characters." },
    { key = "batch", label = "Batch", kind = "batch", choices = function() return BATCH_MODES end,
      get = function() return state.batchMode end, text = function() return Label(BATCH_MODES, state.batchMode) end,
      set = function(value) state.batchMode, state.offset = value, 0 end, boxText = BatchText, setBox = SetBatchText,
      tip = "How big each recipe's batch is: a number of crafts, as many as some gold buys, the fewest that earn some " ..
        "gold, or Best batch: where to stop buying, the first of: one more craft costing 10% more than the one " ..
        "before (a price jump), the next craft making under half the first craft's margin or 10% (all set in " ..
        "/prof config), your gold, the listed materials, and on the auction house what sells in the Stock's steady " ..
        "days (with AHledger). A recipe's details say which, and where its materials get dearer." },
    { key = "search", label = "Search (both tabs; empties when hidden)", kind = "none" },
    { key = "scan", label = "Scan materials button", kind = "none" },
    { key = "profitable", label = "Profitable only", kind = "check" },
    { key = "skillUps", label = "Skill-ups only", kind = "check" },
    { key = "confident", label = "Confident only", kind = "check" },
    { key = "deSure", label = "One result only (Disenchant tab)", kind = "check" },
  } },
  { "Upgrades tab", {
    { key = "upChar", label = "Character", kind = "dropdown", choices = CharChoices,
      text = function() return state.upChar and (state.upChar:match("^(%S+)") or state.upChar) or "All characters" end },
    { key = "upSlot", label = "Slot", kind = "dropdown", choices = SlotChoices,
      text = function() return state.upSlot or "All slots" end },
    { key = "upMaxGold", label = "Max gold", kind = "box", boxText = MaxGoldText, setBox = SetMaxGoldText },
    { key = "upAvailable", label = "Recipes", kind = "dropdown", choices = function() return SOURCE_CHOICES end,
      text = function() return Label(SOURCE_CHOICES, state.upAvailable) end },
    { key = "upBest", label = "Best per slot", kind = "dropdown", choices = function() return BEST_CHOICES end,
      text = function() return BEST_LABELS[state.upBest or "all"] end },
    { key = "upCheapest", label = "Cheapest way", kind = "check" },
    { key = "upAnyArmor", label = "Any armor type", kind = "check" },
  } },
}
local CONTROL = {}
for _, group in ipairs(CONTROLS) do
  for _, c in ipairs(group[2]) do
    if not c.get then c.get, c.set = Field(c.key) end
    CONTROL[c.key] = c
  end
end
ns.WindowControls = CONTROLS

-- Where an unknown recipe is learned: "trainer 40", "pattern 15", "trainer/pattern 15". A pattern says where it
-- comes from when Zockify or SkillUp Forever does (ns.PatternWhere): "vendor 15", "drop/world 15".
local SOURCE_LABELS = { trainer = "trainer", item = "pattern", trainer_inferred = "trainer?",
  drop = "drop", vendor = "vendor", quest = "quest" }
local WHERE_LABELS = { Vendor = "vendor", Drop = "drop", World = "world", Quest = "quest" }
local function PatternLabels(spellID, labels)
  local seen = {}
  for _, where in ipairs(ns.PatternWhere(spellID) or {}) do
    local label = WHERE_LABELS[where:match("^%a+")]
    if label and not seen[label] then seen[label] = true; table.insert(labels, label) end
  end
  if not next(seen) then table.insert(labels, SOURCE_LABELS.item) end
end
-- After an unknown recipe's source, a book for its trainer (ns.TrainerState): bright when the character's
-- skill is enough to learn it now, dim when not yet.
local BOOK = " |TInterface\\Icons\\INV_Misc_Book_09:0:0:2:0:64:64:5:59:5:59%s|t"
local TRAINER_ICONS = { now = BOOK:format(""), later = BOOK:format(":90:90:90") }
-- Then a coin for its patterns on the auction house (ns.PatternState): bright
-- when one was in Auctionator's latest full scan, dim when one was only seen before.
local AH_ICONS = {
  listed = " |TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
  seen = " |TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0:16:16:0:16:0:16:90:90:90|t",
}
local function SkillText(e)
  local text
  if e.known then
    text = "known"
  elseif e.crafter then -- known by another character (Known by my characters)
    text = e.crafter:match("^(%S+)") or e.crafter
  else
    local labels = {}
    for _, source in ipairs(ns.Sources(e.spellID)) do
      if source == "item" then PatternLabels(e.spellID, labels)
      elseif SOURCE_LABELS[source] then table.insert(labels, SOURCE_LABELS[source]) end
    end
    text = (#labels > 0 and table.concat(labels, "/") or "learn") .. " " .. (ns.LearnSkill(e.spellID) or "?")
  end
  local code = e.color and ns.ColorCodes[e.color]
  local trainer = not e.known and ns.TrainerState(e.spellID)
  local pattern = not e.known and ns.PatternState(e.spellID)
  return (code and ("|c" .. code .. text .. "|r") or text) .. (trainer and TRAINER_ICONS[trainer] or "")
    .. (pattern and AH_ICONS[pattern] or "")
end

-- What a new player still has to do, each nil once done: a first Auctionator scan (no material has a price), and
-- opening the profession windows Profit hasn't read. The status line says the one the list is empty or unpriced
-- for; the details say both until a recipe is selected.
local function ScanHint()
  return not ns.HasPrices() and "Open the auction house and run an Auctionator scan: Profit takes every price from it."
    or nil
end
local function ProfessionHint()
  if not next(ProfitCharDB.skills) then
    return ns.EnglishClient and "Open one of your profession windows, so Profit knows your recipes, or choose All " ..
      "recipes in Filter."
      or "Profit reads professions only on an English client for now. All recipes (in Filter) still lists every recipe."
  end
  local unread = ns.UnreadProfessions()
  for i, name in ipairs(unread) do if name == "Mining" then unread[i] = "Mining (Smelting)" end end -- its spell's name
  return #unread > 0 and ("Open your " .. table.concat(unread, ", ") .. " window once, so Profit knows your recipes.")
    or nil
end
local function StartText()
  local lines = {}
  local scan, profession = ScanHint(), ProfessionHint()
  if scan or profession then
    table.insert(lines, "|cffffd100To get started|r")
    if scan then table.insert(lines, "- " .. scan) end
    if profession then table.insert(lines, "- " .. profession) end
    table.insert(lines, "")
  end
  table.insert(lines, "Each row is a recipe: what its materials cost, what it sells for and the profit left, at " ..
    "your last Auctionator scan's prices.")
  table.insert(lines, "")
  table.insert(lines, "- Click a recipe for its materials, where to learn it and whether it's likely to sell. One " ..
    "you know also opens in your profession window.")
  table.insert(lines, "- Point at a column's title, or at a dropdown, for what it means.")
  table.insert(lines, "- Click a column's title to sort by it.")
  table.insert(lines, "- The star on a recipe's left adds it to your favorites.")
  return table.concat(lines, "\n")
end

-- key is a recipe's spell ID, or "item:<id>" for an item in Disenchant from AH.
local function ShowDetail(key)
  state.selected = key
  local itemID = type(key) == "string" and tonumber(key:match("^item:(%d+)"))
  window.favorite:SetShown(key ~= nil and not itemID)
  local canList = key ~= nil and not itemID and Auctionator and Auctionator.API and Auctionator.API.v1
    and Auctionator.API.v1.CreateShoppingList ~= nil
  window.shopping:SetShown(canList)
  local crafts = key and not itemID and SelectedCrafts()
  if key and not itemID then
    window.favorite:SetText(ns.IsFavorite(key) and "Unfavorite" or "Favorite")
    window.shopping:SetText(crafts and crafts > 1 and ("Shopping list x" .. crafts) or "Shopping list")
    window.shopping:SetEnabled(crafts ~= nil)
  end
  local row
  for _, e in ipairs(UpgradesTab() and state.list or {}) do if e.key == key then row = e end end
  local lines = row and ns.UpgradeLines(row) or itemID and not UpgradesTab() and ns.DisenchantLines(itemID) or
    key and not itemID and ns.BreakdownLines(key, SellFor(), crafts or 1)
  -- Without a batch, say why; the details are then for 1 craft (for a set number of crafts, for them).
  if lines and not itemID then
    for _, e in ipairs(state.list or {}) do
      if e.key == key and e.noBatch then
        table.insert(lines, 2, "|cffff4040" .. NoBatchText(e) .. (crafts and "" or " Below: 1 craft.") .. "|r")
      end
    end
  end
  window.detail:SetText(lines and table.concat(lines, "\n") or UpgradesTab() and
    "Every way to upgrade your characters' gear: buying it on the auction house today, or crafting it (who crafts " ..
    "it, and with Known + available, recipes they can learn now). The gains are Forever Leveling BiS's, for each " ..
    "character's main spec over what it wore at its last login: log in on one to add or update it. Best per slot " ..
    "shows the path: the biggest gain in each slot (the hands are one), or the most gain per gold. Cheapest way: for an item you can " ..
    "buy or craft, only the cheaper (crafting stays when it gives skill). Point at an item for its tooltip; click " ..
    "one to search for it on the auction house, or to open a recipe you know." or DisenchantMode() and
    "Gear on the auction house worth more disenchanted than its price, from your last Auctionator " ..
    "scan. Select an item for what it disenchants into; with the auction house open, clicking it " ..
    "also searches for it." or StartText())
  window.detailChild:SetHeight(math.max(1, window.detail:GetStringHeight()))
  -- A new selection starts at the top; redraws of the same one keep the scroll position.
  if key ~= window.detailKey then window.detailScroll:SetVerticalScroll(0) end
  window.detailKey = key
end

-- Column widths for this list: fitted columns as wide as their widest text, "name" takes the rest.
local function ColumnWidths(list)
  local widths, spare = {}, 0
  for _, col in ipairs(COLUMNS) do
    widths[col[1]] = col[3]
    if Hidden(col) then -- its room goes to the name
      widths[col[1]], spare = 0, spare + col[3]
    elseif col.fit then
      local measure = window.measure
      measure:SetText(HeaderText(col))
      local widest = measure:GetStringWidth()
      local tab = TabColumns()
      local upgrade = tab and tab[col[1]]
      for _, e in ipairs(list) do
        measure:SetText(tab and (upgrade and (upgrade[2] and upgrade[2](e) or e[col[1]]) or "") or col.text(e))
        widest = math.max(widest, measure:GetStringWidth())
      end
      widths[col[1]] = widest > 0 and math.min(col[3] > 0 and col[3] or math.huge, math.ceil(widest) + 12) or 0
      spare = spare + col[3] - widths[col[1]]
    end
  end
  widths.name = widths.name + spare
  return widths
end

local function Layout(widths)
  local x = 0
  for i, col in ipairs(COLUMNS) do
    local width = widths[col[1]]
    window.headers[i]:SetWidth(width)
    window.headers[i]:SetPoint("TOPLEFT", 14 + x, -60)
    for _, row in ipairs(rows) do
      row.cells[col[1]]:SetWidth(math.max(0, width - 6))
      row.cells[col[1]]:SetPoint("LEFT", x, 0)
    end
    x = x + width
  end
end

-- The favorite star: always shown on favorites, and faintly on the recipe under the mouse.
local function UpdateStar(row)
  local e = row.e
  local recipe = e and not e.itemID
  local favorite = recipe and ns.IsFavorite(e.spellID)
  row.star:SetShown(recipe and (favorite or row:IsMouseOver()) and ns.ColumnShown("favorite") or false)
  row.star:SetAlpha(favorite and 1 or 0.4)
end

local function SetRow(row, e)
  UpdateStar(row)
  if TabColumns() then
    for _, col in ipairs(COLUMNS) do
      local upgrade = TabColumns()[col[1]]
      row.cells[col[1]]:SetText(upgrade and (upgrade[2] and upgrade[2](e) or e[col[1]]) or "")
    end
  elseif DisenchantMode() then
    row.cells.name:SetText(e.name)
    row.cells.gives:SetText(e.gives)
    row.cells.enchanting:SetText("")
    row.cells.yellow:SetText(e.skill or "?")
    row.cells.cost:SetText(Money(e.cost))
    row.cells.revenue:SetText(Money(e.deValue))
    row.cells.stock:SetText("")
    row.cells.perHour:SetText("")
    row.cells.margin:SetText("")
    row.cells.seconds:SetText("")
    row.cells.crafts:SetText("")
    row.cells.profit:SetText(Money(e.profit, true))
  else
    local code = e.color and ns.ColorCodes[e.color]
    row.cells.name:SetText(code and ("|c" .. code .. e.name .. "|r") or e.name)
    row.cells.yellow:SetText(SkillText(e))
    for _, col in ipairs(COLUMNS) do
      if col.text then row.cells[col[1]]:SetText(col.text(e)) end
    end
  end
  -- A hidden column's cell is 0 wide, which a font string takes as no limit: empty it.
  for _, col in ipairs(COLUMNS) do
    if Hidden(col) then row.cells[col[1]]:SetText("") end
  end
end

-- The visible rows of state.list from state.offset; scrolling only needs this.
local function DrawRows()
  for i, row in ipairs(rows) do
    local e = state.list and state.list[state.offset + i]
    row.e = e
    if e then
      SetRow(row, e)
      if e.key == state.selected then row:LockHighlight() else row:UnlockHighlight() end
      row:Show()
    else
      row:Hide()
    end
  end
end

-- Show tab `key`: each tab keeps its own sort.
local function SelectTab(key)
  if key == state.tab then return end
  state.sorts[state.tab] = { state.sortKey, state.ascending }
  local sort = state.sorts[key] or { "profit", false }
  state.tab, state.sortKey, state.ascending = key, sort[1], sort[2]
  state.selected, state.offset = nil, 0
  if key == "upgrades" then ns.ScanUpgrades(1) end -- today's auctions and this character's gear
  ShowDetail(nil)
  Update()
end

-- Lays a bar's shown controls out left to right from `anchor`, `GAP` apart. A dropdown's frame is wider than what
-- it draws (inset), an input box draws its border outside its frame, and a checkbox ends at its label.
local GAP = 6
local function Flow(anchor, controls)
  local prev
  for _, c in ipairs(controls) do
    if c:IsShown() then
      local left = c.inset and -c.inset or c.GetText and c.SetAutoFocus and 8 or 0
      c:ClearAllPoints()
      if prev then
        local right = prev.inset and -prev.inset or prev.label and 2 or prev.SetAutoFocus and 4 or 0
        c:SetPoint("LEFT", prev.label or prev, "RIGHT", GAP + right + left, 0)
      else
        c:SetPoint("LEFT", anchor, "LEFT", left, 0)
      end
      prev = c
    end
  end
end

function Update()
  if not window then return end
  -- Materials made when cheaper (ns.CraftMode): with gold to earn, or the most profit, "goldh" would leap.
  ns.SetEarning(state.batchMode == "earn" or state.batchMode == "best")
  -- Tabs: Disenchant while disenchanting is shown, Upgrades with Forever Leveling BiS; Crafts alone shows none.
  local shownTab = { crafts = true, disenchant = ns.ShowDisenchant(), upgrades = ns.UpgradesAvailable() }
  if #window.tabs == 0 or not shownTab[state.tab] then
    if state.tab ~= "crafts" then SelectTab("crafts") return end
  end
  local prev, count = nil, 0
  for i, tab in ipairs(window.tabs) do if shownTab[TABS[i][1]] then count = count + 1 end end
  for i, tab in ipairs(window.tabs) do
    local show = count > 1 and shownTab[TABS[i][1]]
    tab:SetShown(show)
    if show then
      tab:ClearAllPoints()
      if prev then tab:SetPoint("LEFT", prev, "RIGHT", window.tabGap, 0) else tab:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 11, 2) end
      prev = tab
    end
    if TABS[i][1] == state.tab and PanelTemplates_SetTab then PanelTemplates_SetTab(window, i) end
  end
  if not ns.ShowDisenchant() then -- turned off in Options
    if DisenchantMode() then state.filter, state.selected = DEFAULT_FILTER, nil end
  end
  if state.sellTo == "safe" and not ns.Uses("AHledger") then state.sellTo = "auction" end -- AHledger is off
  if state.deSellTo == "desafe" and not ns.Uses("AHledger") then state.deSellTo = "disenchant" end
  -- Sorted by a column hidden in Options: by Profit instead, or by name when that's hidden too.
  if RecipeTab() and state.sortKey ~= "name" and (not ns.ColumnShown(state.sortKey)
    or state.sortKey == "deProfit") then -- the Disenchant column, removed: saved sorts by it
    local profit = ns.ColumnShown("profit")
    state.sortKey, state.ascending = profit and "profit" or "name", not profit
  end
  -- A control hidden in Options keeps its choice, which Options shows and sets; a hidden search empties.
  local Shown = ns.ControlShown
  if not Shown("search") and state.search ~= "" then state.search = "" window.search:SetText("") end
  SaveState()
  local filter = FILTERS[state.filter]
  window.filterDropdown:Refresh(filter[2])
  window.filterDropdown:SetShown(RecipeTab())
  window.charDropdown:Refresh(state.upChar and (state.upChar:match("^(%S+)") or state.upChar) or "All characters")
  window.charDropdown:SetShown(UpgradesTab())
  window.sourceDropdown:Refresh(state.upAvailable and "Known + available" or "Known by my characters")
  window.sourceDropdown:SetShown(UpgradesTab())
  window.bestDropdown:Refresh(BEST_LABELS[state.upBest or "all"])
  window.bestDropdown:SetShown(UpgradesTab())
  window.cheapest:SetShown(UpgradesTab())
  window.cheapest:SetChecked(state.upCheapest)
  window.anyArmor:SetShown(UpgradesTab() and ns.UpgradeArmorSwitch())
  window.anyArmor:SetChecked(state.upAnyArmor)
  window.slotDropdown:Refresh(state.upSlot or "All slots")
  window.slotDropdown:SetShown(UpgradesTab())
  window.maxGold:SetShown(UpgradesTab())
  window.professionDropdown:Refresh(ProfessionLabel())
  local deMode, items = DisenchantMode(), ItemList()
  window.professionDropdown:SetShown(not items)
  window.sellDropdown:Refresh(SellLabel())
  window.sellDropdown:SetShown(not items and state.tab == "crafts") -- Disenchant has its own
  window.deSellDropdown:Refresh(CONTROL.deSell.text())
  window.deSellDropdown:SetShown(not items and state.tab == "disenchant")
  window.craftDropdown:Refresh(CONTROL.craftMode.text())
  window.craftDropdown:SetShown(not items)
  window.crafts:SetShown(not items and state.batchMode ~= "best") -- the batch only applies to recipes
  window.batchDropdown:SetShown(not items)
  for _, mode in ipairs(BATCH_MODES) do
    if mode[1] == state.batchMode then window.batchDropdown:Refresh(mode[2]) end
  end
  local searched, total = ns.MaterialScanProgress()
  window.scanButton:SetShown(not items)
  window.profitable:SetShown(not items)
  window.profitable:SetChecked(state.profitable)
  window.skillUps:SetShown(not items)
  window.skillUps:SetChecked(state.skillUps)
  window.confident:SetShown(not items)
  window.confident:SetChecked(state.confident)
  window.deSure:SetShown(not items and state.tab == "disenchant")
  window.deSure:SetChecked(state.deSure)
  window.scanButton:SetEnabled(searched ~= nil or ns.CanScanMaterials())
  window.scanButton:SetText(searched and string.format("Stop (%d/%d)", searched, total) or "Scan materials")
  -- Controls hidden in Options, and the two bars laid out again without them.
  for key, frames in pairs(window.controls) do
    if not Shown(key) then for _, control in ipairs(frames) do control:Hide() end end
  end
  Flow(window.topBar, { window.filterDropdown, window.charDropdown, window.professionDropdown, window.slotDropdown,
    window.maxGold, window.sourceDropdown, window.sellDropdown, window.deSellDropdown, window.craftDropdown, window.search, window.batchDropdown,
    window.crafts })
  Flow(window.bottomBar, { window.scanButton, window.optionsButton, window.bestDropdown, window.profitable,
    window.skillUps, window.confident, window.deSure, window.cheapest, window.anyArmor })
  for _, header in ipairs(window.headers) do header:SetText(HeaderText(header.col)) end

  local list, tooHigh, hidden
  if UpgradesTab() then
    ns.ScanUpgrades(2) -- what's new on the auction house; only what isn't scored yet
    list, hidden = {}, 0
    local maxCopper = state.upMaxGold and state.upMaxGold * 10000
    local shown = {}
    for _, e in ipairs(ns.Upgrades(state.search, UpgradeOptions())) do
      if (state.upChar and e.wearer ~= state.upChar) or (state.upSlot and e.slot ~= state.upSlot)
        or (maxCopper and e.cost and e.cost > maxCopper) then
        hidden = hidden + 1
      else
        table.insert(shown, e)
      end
    end
    -- Best per slot: of what the other filters leave, the biggest gain (or the most per gold) in each character's
    -- slots, two different items for rings and trinkets, which take two slots. The hands are one slot: a two-hander,
    -- a one-hander and an off hand are each scored against what the hands hold, so they're alternatives.
    local best
    if state.upBest then
      best = {}
      local hands = {}
      for _, loc in ipairs({ "INVTYPE_2HWEAPON", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND",
        "INVTYPE_HOLDABLE", "INVTYPE_SHIELD" }) do
        if _G[loc] then hands[_G[loc]] = true end
      end
      local ranked, taken, items = {}, {}, {}
      for _, e in ipairs(shown) do table.insert(ranked, e) end
      local by = state.upBest == "value" and "perGold" or "gain"
      table.sort(ranked, function(a, b) return (a[by] or -1) > (b[by] or -1) end)
      for _, e in ipairs(ranked) do
        local slot = e.wearer .. "|" .. (hands[e.slot] and "hands" or e.slot)
        local room = (e.slot == INVTYPE_FINGER or e.slot == INVTYPE_TRINKET) and 2 or 1
        local item = slot .. "|" .. e.itemID
        if (taken[slot] or 0) < room and not items[item] and e[by] then
          taken[slot], items[item], best[e] = (taken[slot] or 0) + 1, true, true
        end
      end
    end
    for _, e in ipairs(shown) do
      if best and not best[e] then
        hidden = hidden + 1
      else
        e.profit, e.margin, e.perHour, e.seconds, e.gives = e.gain, e.pct, e.perGold, e.slot,
          e.wearer:match("^(%S+)") or e.wearer
        e.yellow = e.source == "auction" and "AH" or e.crafter
        table.insert(list, e)
      end
    end
  elseif deMode then
    list, tooHigh = ns.DisenchantDeals(state.search)
    for _, e in ipairs(list) do e.yellow, e.revenue = e.skill, e.deValue end
  else
    local profession = Profession() or nil
    if profession == "main" then profession = ns.MainProfessions(filter[1] == "characters") end
    list = ns.Rank(filter[1], profession, state.search, SellFor(), BatchSpec())
    for _, e in ipairs(list) do e.yellow = e.recipe.y end
    -- Profitable only: recipes with a batch (one the listed materials can make) that makes a profit. Skill-ups
    -- only: orange, yellow or green for whoever crafts it (you, or the character named in Skill). Confident only:
    -- a Confidence of CONFIDENT or more. One result only (Disenchant tab): no luck in what it disenchants into.
    local sure = state.deSure and state.tab == "disenchant"
    if state.profitable or state.skillUps or state.confident or sure then
      local shown = {}
      hidden = 0
      for _, e in ipairs(list) do
        if (not state.profitable or e.crafts and e.profit and e.profit > 0)
          and (not state.skillUps or SKILL_UP[e.color])
          and (not state.confident or (e.confidence or 0) >= CONFIDENT)
          and (not sure or e.recipe.m and ns.DisenchantSure(e.recipe.m[1])) then
          table.insert(shown, e)
        else
          hidden = hidden + 1
        end
      end
      list = shown
    end
  end
  -- Batch columns sort by what they show.
  local sortKey = state.sortKey
  for _, col in ipairs(COLUMNS) do
    if col.batch then
      for _, e in ipairs(list) do e["t_" .. col[1]] = Total(e, e[col[1]], col[1]) end
      if col[1] == sortKey then sortKey = "t_" .. sortKey end
    end
  end
  ns.SortRows(list, sortKey, state.ascending)
  state.list = list
  Layout(ColumnWidths(list))

  local maxOffset = math.max(0, #list - ROWS)
  state.offset = math.min(state.offset, maxOffset)
  window.scroll:SetMinMaxValues(0, maxOffset)
  window.scroll:SetValue(state.offset)
  if maxOffset > 0 then window.scroll:Show() else window.scroll:Hide() end
  DrawRows()

  local priced = 0
  for _, e in ipairs(list) do if e.profit then priced = priced + 1 end end
  local craftLabel = ""
  for _, mode in ipairs(ns.CraftModes) do
    if mode[1] == ns.CraftMode() then craftLabel = " Craft materials: " .. mode[2]:lower() .. " (Filters in Options)." end
  end
  if ns.CraftMode() ~= ns.CraftSetting() then -- Best gold/h, counted as Cheapest with Gold to earn
    craftLabel = string.format(" Craft materials: cheapest, for %s (best gold/h in Filters).",
      state.batchMode == "best" and "Best batch" or "Gold to earn")
  end
  -- The step a new player is missing, when the list has nothing to show for lack of it.
  local todo = #list == 0 and filter[1] ~= "all" and filter[1] ~= "favorites" and state.search == "" and ProfessionHint()
    or priced == 0 and ScanHint()
  local fromScan = "seen by Auctionator today" -- Upgrades and Disenchant from AH (SeenToday in Core.lua)
  if UpgradesTab() then
    local names = {}
    for name, entry in pairs(ns.AllCharacters()) do
      if entry.gearScanned or entry.craftedScanned then table.insert(names, name:match("^(%S+)") or name) end
    end
    table.sort(names)
    local left, total = ns.UpgradeScanProgress()
    window.status:SetText(string.format("%s%d ways to upgrade%s. Gains for %s, as of each one's last login; prices %s.",
      left and string.format("Scoring your gear (%d/%d)... ", total - left, total) or "", #list,
      hidden > 0 and string.format(" (%d more hidden by the filters)", hidden) or "",
      #names > 0 and table.concat(names, ", ") or "no character yet (scored a few seconds after login)", fromScan))
  elseif deMode then
    window.status:SetText(string.format("%d items worth more disenchanted than their auction price, %s%s.%s", #list,
      fromScan,
      tooHigh > 0 and string.format(" (%d more need more Enchanting skill)", tooHigh) or "",
      ns.Uses("SkillUpForever") and " Gives: green, your SkillUp Forever Enchanting route still needs it." or ""))
  elseif #list == 0 and filter[1] == "favorites" then
    window.status:SetText("No favorites yet: point at a recipe and click the star on its left.")
  elseif todo then
    window.status:SetText("|cffffd100" .. todo .. "|r")
  elseif state.batchMode == "best" then
    local without = 0
    for _, e in ipairs(list) do if not e.crafts then without = without + 1 end end
    window.status:SetText(string.format("%d recipes, %d with a profitable batch: each at the size that makes the " ..
      "most, from the auctions seen of its materials%s. |cffff4040-|r: none (select it for why).%s", #list,
      #list - without, hidden and string.format(" (%d more hidden by the checks)", hidden) or "", craftLabel))
  elseif state.batchMode ~= "crafts" then
    local without = 0
    for _, e in ipairs(list) do if not e.crafts then without = without + 1 end end
    window.status:SetText(string.format("%d recipes, %d with a batch %s %s%s. " ..
      "|cffff4040>%d|r: it takes more crafts; |cffff4040-|r: it can't (select it for why).%s", #list, #list - without,
      state.batchMode == "spend" and "for" or "making", ns.FormatMoney(math.floor(state.amount * 10000 + 0.5)),
      hidden and string.format(" (%d more hidden by the checks)", hidden) or "", ns.MAX_CRAFTS, craftLabel))
  else
    local without = 0
    for _, e in ipairs(list) do if not e.crafts then without = without + 1 end end
    window.status:SetText(string.format("%d recipes, %d fully priced%s%s. Colors show your skill-up chance%s. " ..
      "Data build %s.%s", #list, priced, without > 0 and string.format(", %d without the materials listed for %d crafts",
      without, state.crafts) or "", hidden and string.format(" (%d more hidden by the checks)", hidden) or "",
      SellFor() == "auction" and "; \"v\" = sells for less than vendor value"
      or SellFor() == "safe" and "; Safe counts the AH only for items that sell fast, at no more than the usual price"
      or (SellFor() == "disenchant" or SellFor() == "desafe") and "; each craft disenchanted, its materials sold " ..
        (SellFor() == "desafe" and "on the AH only when they sell fast, at no more than the usual price, else to vendors"
        or "on the AH") .. "; Enchanting: the skill it needs, green when one of your characters can (Stock and Conf: its main material)"
      or "", ns.DataBuild or "?", craftLabel))
  end
  -- Other characters are saved when they log in (their own saved variables can't be read from here), so say
  -- which ones Profit has.
  if filter[1] == "characters" and not items then
    local names = {}
    for name in pairs(ns.OtherCharacters()) do table.insert(names, name:match("^(%S+)") or name) end
    table.sort(names)
    window.status:SetText((#names > 0 and ("Other characters: " .. table.concat(names, ", ")) or "No other characters yet")
      .. " (log in on one to add it). " .. window.status:GetText())
  end
  ShowDetail(state.selected) -- with none selected too: its first steps go as they're done
  if ns.RefreshOptions then ns.RefreshOptions() end -- its Filters page shows the choices
end

-- A dropdown of choices, each { value, label }. Uses the menu system where the client has it
-- (WowStyle1DropdownTemplate), and UIDropDownMenu otherwise. Call :Refresh(label) after the
-- selection or the choices change. d.inset is the transparent padding on each side, to subtract
-- when placing it.
local function CreateDropdown(parent, name, width, choices, selected, onSelect)
  if MenuUtil and DropdownButtonMixin then
    local d = CreateFrame("DropdownButton", name, parent, "WowStyle1DropdownTemplate")
    d:SetWidth(width)
    d:SetupMenu(function(_, root)
      for _, c in ipairs(choices()) do
        root:CreateRadio(c[2], function() return selected() == c[1] end, function() onSelect(c[1]) end)
      end
    end)
    function d:Refresh(label)
      self:SetDefaultText(label)
      self:GenerateMenu()
    end
    d.inset = 0
    return d
  end

  local d = CreateFrame("Frame", name, parent, "UIDropDownMenuTemplate")
  UIDropDownMenu_SetWidth(d, width - 20)
  UIDropDownMenu_Initialize(d, function(_, level)
    for _, c in ipairs(choices()) do
      local info = UIDropDownMenu_CreateInfo()
      info.text, info.checked = c[2], selected() == c[1]
      info.func = function() onSelect(c[1]) end
      UIDropDownMenu_AddButton(info, level)
    end
  end)
  function d:Refresh(label) UIDropDownMenu_SetText(self, label) end
  d.inset = 16
  return d
end
ns.CreateDropdown = CreateDropdown -- for Options

-- After a control's choice changed (CONTROLS, from the window or Options): redraw the window, or just save it.
local function Apply()
  if not window then SaveState() return end
  window.crafts:SetText(BatchText())
  window.maxGold:SetText(MaxGoldText())
  ShowDetail(state.selected)
  Update()
end
-- For Options' Filters page: a control's choice, and setting it.
function ns.ControlGet(key) EnsureState() return CONTROL[key].get() end
function ns.ControlText(key) EnsureState() local c = CONTROL[key] return c.text and c.text() or c.boxText and c.boxText() end
function ns.ControlSet(key, value) EnsureState() CONTROL[key].set(value) Apply() end
function ns.ControlBoxText(key) EnsureState() return CONTROL[key].boxText() end
function ns.ControlSetBox(key, text) EnsureState() if CONTROL[key].setBox(text) then state.offset = 0 end Apply() end

local function CreateWindow()
  EnsureState()
  local f = CreateFrame("Frame", "ProfitWindow", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(LIST_WIDTH + 330, 470)
  f:SetPoint("CENTER")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetFrameStrata("HIGH")
  f:Hide()
  table.insert(UISpecialFrames, "ProfitWindow") -- close with Escape
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.title:SetPoint("TOP", 0, -5)
  f.title:SetText("Profit")

  -- Top bar: filter, profession, search.
  -- A dropdown for one of CONTROLS.
  local function Tip(frame, text)
    frame:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(text, nil, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local function ControlDropdown(key, name, width)
    local c = CONTROL[key]
    local d = CreateDropdown(f, name, width, c.choices, c.get, function(value) c.set(value) Apply() end)
    if c.tip then Tip(d, c.tip) end
    return d
  end
  f.filterDropdown = ControlDropdown("filter", "ProfitFilterDropdown", 140)
  f.filterDropdown:SetPoint("TOPLEFT", 12 - f.filterDropdown.inset, -30)

  -- Upgrades' filters, in the filter's place: whose upgrades, a slot (those in the list), the most to pay, and which
  -- recipes; below the list, the best per slot, the cheapest way and the armor type.
  f.charDropdown = ControlDropdown("upChar", "ProfitCharDropdown", 120)
  f.charDropdown:SetPoint("TOPLEFT", 12 - f.charDropdown.inset, -30)
  f.slotDropdown = ControlDropdown("upSlot", "ProfitSlotDropdown", 120)
  f.slotDropdown:SetPoint("LEFT", f.charDropdown, "RIGHT", 6 - 2 * f.charDropdown.inset, 0)
  local maxGold = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  maxGold:SetSize(60, 20)
  maxGold:SetPoint("LEFT", f.slotDropdown, "RIGHT", 14 - f.slotDropdown.inset, 0)
  maxGold:SetAutoFocus(false)
  maxGold:SetMaxLetters(7)
  maxGold:SetText(MaxGoldText())
  local maxGoldLabel = maxGold:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  maxGoldLabel:SetPoint("BOTTOMLEFT", maxGold, "TOPLEFT", 0, 1)
  maxGoldLabel:SetText("Max gold")
  -- Empty (or 0) for no limit; "2.5" or "2,5" for 2g 50s.
  maxGold:SetScript("OnEditFocusLost", function(self)
    if SetMaxGoldText(self:GetText()) then state.offset = 0 Apply() end
    self:SetText(MaxGoldText())
  end)
  maxGold:SetScript("OnEnterPressed", maxGold.ClearFocus)
  maxGold:SetScript("OnEscapePressed", maxGold.ClearFocus)
  f.maxGold = maxGold
  f.sourceDropdown = ControlDropdown("upAvailable", "ProfitSourceDropdown", 170)
  f.sourceDropdown:SetPoint("LEFT", maxGold, "RIGHT", 8 - f.sourceDropdown.inset, 0)

  f.bestDropdown = ControlDropdown("upBest", "ProfitBestDropdown", 170)
  -- after the Options button (14 + 140 + 4, 80 wide), where Crafts' checkboxes start
  f.bestDropdown:SetPoint("BOTTOMLEFT", 14 + 140 + 4 + 80 + 8 - f.bestDropdown.inset, 34)
  local function Check(anchor, label, tip, key)
    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
    check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    check.label:SetPoint("LEFT", check, "RIGHT", 0, 1)
    check.label:SetText(label)
    check:SetScript("OnClick", function(self)
      state[key], state.offset = self:GetChecked() and true or false, 0
      Update()
    end)
    Tip(check, tip)
    return check
  end
  f.cheapest = Check(f.bestDropdown, "Cheapest way", "For an item you can both buy and craft, only the cheaper " ..
    "way. Crafting stays when it gives the crafter skill.", "upCheapest")
  f.anyArmor = Check(f.cheapest.label, "Any armor type", "Also armor lighter than the wearer's class wears (cloth " ..
    "or leather for a paladin), whatever Forever Leveling BiS's Armor type is set to. Characters scored before " ..
    "this existed count only what BiS's setting let through: log in on them once.", "upAnyArmor")

  f.professionDropdown = ControlDropdown("profession", "ProfitProfessionDropdown", 140)
  f.professionDropdown:SetPoint("LEFT", f.filterDropdown, "RIGHT", 6 - 2 * f.filterDropdown.inset, 0)

  f.sellDropdown = ControlDropdown("sell", "ProfitSellDropdown", 120)
  f.deSellDropdown = ControlDropdown("deSell", "ProfitDeSellDropdown", 120)
  f.craftDropdown = ControlDropdown("craftMode", "ProfitCraftDropdown", 130)
  f.sellDropdown:SetPoint("LEFT", f.professionDropdown, "RIGHT", 6 - 2 * f.professionDropdown.inset, 0)

  local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  search:SetSize(160, 20)
  search:SetPoint("LEFT", f.sellDropdown, "RIGHT", 14 - f.sellDropdown.inset, 0)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function(self)
    state.search, state.offset = self:GetText(), 0
    Update()
  end)
  search:SetScript("OnEscapePressed", search.ClearFocus)
  local searchLabel = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  searchLabel:SetPoint("BOTTOMLEFT", search, "TOPLEFT", 0, 1)
  searchLabel:SetText("Search")
  f.search = search

  -- Column headers; click to sort, click again to reverse. Headers are left-aligned (a right-aligned
  -- first header would run into the next one); Update() sets their titles.
  local x = 14
  f.headers = {}
  for _, col in ipairs(COLUMNS) do
    local header = CreateFrame("Button", nil, f)
    header.col = col
    header:SetSize(col[3], 18)
    header:SetPoint("TOPLEFT", x, -60)
    -- Its own font string: SetText("") on a button doesn't create one (the star column's title).
    header:SetFontString(header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"))
    header:SetNormalFontObject("GameFontNormalSmall")
    header:SetHighlightFontObject("GameFontHighlightSmall")
    header:SetText(col[2])
    header:GetFontString():SetJustifyH("LEFT") -- every title starts at its column's left edge
    header:GetFontString():SetAllPoints()
    table.insert(f.headers, header)
    -- Right-click a money column's title to switch it between the whole batch and per craft.
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", function(_, button)
      if (header:GetText() or "") == "" then return end
      if button == "RightButton" then
        if not col.batch or ItemList() then return end
        state.perCraft[state.batchMode] = state.perCraft[state.batchMode] or {}
        state.perCraft[state.batchMode][col[1]] = not Each(col[1])
        Update()
        header:GetScript("OnEnter")(header) -- refresh the tooltip
        return
      end
      if state.sortKey == col[1] then
        state.ascending = not state.ascending
      else
        state.sortKey, state.ascending = col[1], col[1] == "name" or col[1] == "yellow" or col[1] == "cost"
          or col[1] == "seconds" or col[1] == "stock"
      end
      Update()
    end)
    header:SetScript("OnEnter", function(self)
      if ItemList() or (self:GetText() or "") == "" then return end -- those lists name the columns their own way
      local tip = type(col.tip) == "function" and col.tip() or col.tip
      if not (tip or col.batch) then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self:GetText())
      if tip then GameTooltip:AddLine(tip, 1, 1, 1, true) end
      GameTooltip:AddLine("Click to sort." .. (col.batch and (" Right-click to show it " ..
        (Each(col[1]) and "for the whole batch." or "per craft.")) or ""), 0.7, 0.7, 0.7, true)
      GameTooltip:Show()
    end)
    header:SetScript("OnLeave", function() GameTooltip:Hide() end)
    x = x + col[3]
  end

  -- Rows.
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(LIST_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 14, -78 - (i - 1) * ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.cells = {}
    local cx = 0
    for _, col in ipairs(COLUMNS) do
      local cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      cell:SetSize(math.max(0, col[3] - 6), ROW_HEIGHT)
      cell:SetPoint("LEFT", cx, 0)
      cell:SetJustifyH(col[4])
      cell:SetWordWrap(false)
      row.cells[col[1]] = cell
      cx = cx + col[3]
    end
    -- Click the star to add or remove a favorite.
    local star = CreateFrame("Button", nil, row)
    star:SetSize(14, 14)
    star:SetPoint("CENTER", row.cells.favorite)
    local icon = star:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    star:SetScript("OnClick", function(self)
      if not row.e then return end
      ns.ToggleFavorite(row.e.spellID)
      Update()
      self:GetScript("OnEnter")(self) -- refresh the tooltip
    end)
    -- After a click the row may show another recipe, or none (unfavorited under Favorites).
    star:SetScript("OnEnter", function(self)
      UpdateStar(row)
      if not (self:IsVisible() and row.e and not row.e.itemID) then GameTooltip:Hide() return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(ns.IsFavorite(row.e.spellID) and "Remove from favorites" or "Add to favorites")
      GameTooltip:Show()
    end)
    star:SetScript("OnLeave", function()
      GameTooltip:Hide()
      UpdateStar(row)
    end)
    star:Hide()
    row.star = star
    -- In Upgrades, the item's tooltip, where Forever Leveling BiS compares it with what you wear.
    row:SetScript("OnEnter", function(self)
      UpdateStar(self)
      if not (not RecipeTab() and self.e) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink("item:" .. self.e.itemID)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
      UpdateStar(self)
      if not RecipeTab() then GameTooltip:Hide() end
    end)
    -- Click shows the breakdown, and opens the game's profession window at recipes you know, or
    -- searches the auction house (through Auctionator, when it's open) for an item to disenchant.
    -- Right-click adds or removes a favorite.
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
      if not self.e then return end
      if button == "RightButton" then
        if not self.e.itemID then
          ns.ToggleFavorite(self.e.spellID)
          Update()
        end
        return
      end
      ShowDetail(self.e.key)
      Update()
      if self.e.source == "craft" then
        if self.e.known and self.e.crafter == ns.MyName() then ns.OpenRecipe(self.e.spellID) end
      elseif self.e.itemID then
        -- An item with random suffixes is listed as "<name> of the Bear", which an exact search for its own name misses.
        local search = self.e.random and Auctionator.API.v1.MultiSearch or Auctionator.API.v1.MultiSearchExact
        pcall(search, addonName, { self.e.name })
      elseif self.e.known then
        ns.OpenRecipe(self.e.spellID)
      end
    end)
    rows[i] = row
  end

  -- Scrolling: mouse wheel over the list, or drag the bar.
  local scroll = CreateFrame("Slider", nil, f)
  scroll:SetOrientation("VERTICAL")
  scroll:SetSize(12, ROWS * ROW_HEIGHT)
  scroll:SetPoint("TOPLEFT", 14 + LIST_WIDTH + 2, -78)
  scroll:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  scroll:GetThumbTexture():SetSize(18, 24)
  scroll:SetValueStep(1)
  local track = scroll:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(0, 0, 0, 0.4)
  scroll:SetScript("OnValueChanged", function(_, value)
    value = math.floor(value + 0.5)
    if value ~= state.offset then state.offset = value DrawRows() end
  end)
  f.scroll = scroll
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    local low, high = scroll:GetMinMaxValues()
    scroll:SetValue(math.max(low, math.min(high, state.offset - delta * 3)))
  end)

  -- Detail pane: scrolls when a breakdown is longer than the pane. The scroll bar sits in the
  -- 22px to the right of the text, and hides when everything fits.
  local detailScroll = CreateFrame("ScrollFrame", "ProfitDetailScroll", f, "UIPanelScrollFrameTemplate")
  detailScroll:SetPoint("TOPLEFT", 14 + LIST_WIDTH + 24, -60)
  detailScroll:SetPoint("BOTTOMRIGHT", -36, 66)
  detailScroll.scrollBarHideable = true
  local detailChild = CreateFrame("Frame", nil, detailScroll)
  detailChild:SetSize(330 - 38 - 36, 1) -- the window's width beyond the list, less the margins
  detailScroll:SetScrollChild(detailChild)
  local detail = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  detail:SetPoint("TOPLEFT")
  detail:SetWidth(detailChild:GetWidth())
  detail:SetJustifyH("LEFT")
  detail:SetJustifyV("TOP")
  detail:SetSpacing(2)
  f.detail, f.detailChild, f.detailScroll = detail, detailChild, detailScroll

  local favorite = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  favorite:SetSize(100, 22)
  favorite:SetPoint("BOTTOMLEFT", 14 + LIST_WIDTH + 24, 36)
  favorite:SetScript("OnClick", function()
    ns.ToggleFavorite(state.selected)
    Update()
  end)
  f.favorite = favorite

  -- Shopping list for this many crafts, with crafted materials broken down (ns.CreateShoppingList).
  local shopping = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  shopping:SetSize(130, 22)
  shopping:SetPoint("LEFT", favorite, "RIGHT", 4, 0)
  shopping:SetText("Shopping list")
  -- The batch, in the top bar since it sets the whole list (batch columns, Gold/h, Time): a number of
  -- crafts, or gold to spend or earn (BATCH_MODES).
  local crafts = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.crafts = crafts -- Apply sets its text
  f.batchDropdown = ControlDropdown("batch", "ProfitBatchDropdown", 130)
  f.batchDropdown:SetPoint("LEFT", search, "RIGHT", 12 - f.batchDropdown.inset, 0)
  crafts:SetSize(50, 20)
  crafts:SetPoint("LEFT", f.batchDropdown, "RIGHT", 10 - f.batchDropdown.inset, 0)
  crafts:SetAutoFocus(false)
  crafts:SetMaxLetters(6)
  crafts:SetText(BatchText())
  -- A new number changes every row, so it redraws the list (SetBatchText).
  local function Commit()
    local changed = SetBatchText(crafts:GetText())
    crafts:SetText(BatchText())
    if changed then Update() end
  end
  crafts:SetScript("OnEnterPressed", crafts.ClearFocus)
  crafts:SetScript("OnEscapePressed", crafts.ClearFocus)
  crafts:SetScript("OnEditFocusLost", Commit)
  shopping:SetScript("OnClick", function()
    crafts:ClearFocus()
    Commit()
    local count = SelectedCrafts()
    if not count then return end
    -- Prices may have changed since the details were drawn (Profit hears of some changes late, or not at
    -- all, like AHledger's), and buying or making a material can be a close call: redraw them from the
    -- same prices as the list, so they show what it buys.
    ShowDetail(state.selected)
    local ok, err = pcall(ns.CreateShoppingList, state.selected, count, state.tab == "disenchant")
    if not ok then print("|cffffd100Profit:|r couldn't create the shopping list: " .. tostring(err)) end
  end)
  Tip(shopping, "Create an Auctionator shopping list with the materials for the crafts in the box at " ..
    "the top. Materials you can make are replaced by what they're made from when making that many " ..
    "costs less than buying them. It also searches the crafted item and, on the Disenchant tab, what it " ..
    "disenchants into, to refresh their prices.")
  Tip(crafts, "Crafts: the same number of crafts for every recipe. Gold to spend: as many crafts of each " ..
    "recipe as its materials fit in this much gold. Gold to earn: the fewest crafts of each recipe that make " ..
    "this much profit. Materials cost what buying that many would. Profit, Cost, Sells for and Disenchant " ..
    "are for the whole batch or per craft, as their titles say (right-click a title to switch), Time is how " ..
    "long the batch takes and Gold/h its profit per hour; the shopping list buys for it.")
  f.shopping, f.crafts = shopping, crafts

  -- Searches the listed recipes' auction materials for all their auctions (ns.ScanMaterials).
  local scanButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  scanButton:SetSize(140, 22)
  scanButton:SetPoint("BOTTOMLEFT", 14, 36)
  scanButton:SetScript("OnClick", function()
    if ns.MaterialScanProgress() then return ns.StopMaterialScan() end
    local spellIDs = {}
    for _, e in ipairs(state.list or {}) do table.insert(spellIDs, e.key) end
    ns.ScanMaterials(spellIDs)
  end)
  Tip(scanButton, "With the auction house open, search every auction material of the recipes in the list " ..
    "(and of the materials you can make) for all its auctions, so batches are priced from them. Faster " ..
    "than a full scan; searching in Auctionator meanwhile skips a material.")
  f.scanButton = scanButton

  local profitable = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  profitable:SetSize(24, 24)
  profitable:SetPoint("BOTTOMLEFT", 14 + 140 + 4 + 80 + 8, 35)
  local profitableLabel = profitable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  profitableLabel:SetPoint("LEFT", profitable, "RIGHT", 0, 1)
  profitableLabel:SetText("Profitable only")
  profitable.label = profitableLabel -- where it ends, for Flow
  profitable:SetScript("OnClick", function(self)
    state.profitable, state.offset = self:GetChecked() and true or false, 0
    Update()
  end)
  Tip(profitable, "Only recipes that make a profit, with a batch the auctions in your last scan have the " ..
    "materials for.")
  f.profitable = profitable

  local skillUps = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  skillUps:SetSize(24, 24)
  skillUps:SetPoint("LEFT", profitableLabel, "RIGHT", 8, -1)
  local skillUpsLabel = skillUps:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  skillUpsLabel:SetPoint("LEFT", skillUps, "RIGHT", 0, 1)
  skillUpsLabel:SetText("Skill-ups only")
  skillUps.label = skillUpsLabel
  skillUps:SetScript("OnClick", function(self)
    state.skillUps, state.offset = self:GetChecked() and true or false, 0
    Update()
  end)
  Tip(skillUps, "Only recipes that can still give a skill point (orange, yellow or green) to whoever crafts them: " ..
    "you, or with Known by my characters, the character in Skill. With Profitable only, the ones that pay to level.")
  f.skillUps = skillUps

  local confident = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  confident:SetSize(24, 24)
  confident:SetPoint("LEFT", skillUpsLabel, "RIGHT", 8, -1)
  local confidentLabel = confident:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  confidentLabel:SetPoint("LEFT", confident, "RIGHT", 0, 1)
  confidentLabel:SetText("Confident only")
  confident.label = confidentLabel
  confident:SetScript("OnClick", function(self)
    state.confident, state.offset = self:GetChecked() and true or false, 0
    Update()
  end)
  Tip(confident, string.format("Only recipes with a Confidence (Conf) of %d or more: likely enough to sell that " ..
    "the profit is worth the risk of it not selling.", CONFIDENT))
  f.confident = confident

  local deSure = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  deSure:SetSize(24, 24)
  deSure:SetPoint("LEFT", confidentLabel, "RIGHT", 8, -1)
  local deSureLabel = deSure:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  deSureLabel:SetPoint("LEFT", deSure, "RIGHT", 0, 1)
  deSureLabel:SetText("One result only")
  deSure.label = deSureLabel
  deSure:SetScript("OnClick", function(self)
    state.deSure, state.offset = self:GetChecked() and true or false, 0
    Update()
  end)
  Tip(deSure, "Only crafts that disenchant into the same material every time, or all but 1 in 100: mostly blue " ..
    "and epic gear. Green gear gives dust, an essence or a shard by chance, so its value is an average.")
  f.deSure = deSure

  local options = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  options:SetSize(80, 22)
  options:SetPoint("BOTTOMLEFT", 14 + 140 + 4, 36)
  options:SetText("Options")
  options:SetScript("OnClick", function() ns.OpenOptions() end)
  f.optionsButton = options
  -- Where the two bars of controls start (Flow lays them out in Update), and the frames of each control that
  -- Options can hide (ns.WindowControls).
  f.topBar = CreateFrame("Frame", nil, f)
  f.topBar:SetSize(1, f.filterDropdown:GetHeight() > 0 and f.filterDropdown:GetHeight() or 26)
  f.topBar:SetPoint("TOPLEFT", 12, -30)
  f.bottomBar = CreateFrame("Frame", nil, f)
  f.bottomBar:SetSize(1, 22)
  f.bottomBar:SetPoint("BOTTOMLEFT", 14, 36)
  f.controls = { filter = { f.filterDropdown }, profession = { f.professionDropdown }, sell = { f.sellDropdown }, deSell = { f.deSellDropdown },
    craftMode = { f.craftDropdown },
    batch = { f.batchDropdown, f.crafts }, search = { f.search }, scan = { f.scanButton },
    profitable = { f.profitable }, skillUps = { f.skillUps }, confident = { f.confident }, deSure = { f.deSure },
    upChar = { f.charDropdown },
    upSlot = { f.slotDropdown }, upMaxGold = { f.maxGold }, upAvailable = { f.sourceDropdown },
    upBest = { f.bestDropdown }, upCheapest = { f.cheapest }, upAnyArmor = { f.anyArmor } }
  Tip(options, "Profit's options: how materials you can make are handled, time per recipe, disenchanting, " ..
    "the minimap button. Also /prof config.")

  f.measure = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- for ColumnWidths
  f.measure:SetAlpha(0) -- invisible but laid out, so its width can be measured

  -- Tabs (TABS) under the window; Update shows those that apply and lays them out. PanelTabButtonTemplate where
  -- the client has it, else the Classic character frame's. If neither works the window goes without tabs, and
  -- Disenchant and Upgrades with them.
  f.tabs = {}
  do
    local ok, err = pcall(function()
      local template = C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("PanelTabButtonTemplate")
        and "PanelTabButtonTemplate" or "CharacterFrameTabButtonTemplate"
      f.tabGap = template == "PanelTabButtonTemplate" and 3 or -15
      for i, t in ipairs(TABS) do
        local tab = CreateFrame("Button", "ProfitWindowTab" .. i, f, template)
        tab:Hide()
        f.tabs[i] = tab
        tab:SetID(i)
        tab:SetText(t[2])
        if i == 1 then
          tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 11, 2)
        else
          tab:SetPoint("LEFT", f.tabs[i - 1], "RIGHT", template == "PanelTabButtonTemplate" and 3 or -15, 0)
        end
        tab:SetScript("OnClick", function() SelectTab(t[1]) end)
      end
      if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #TABS) end
    end)
    if not ok then
      for _, tab in ipairs(f.tabs) do tab:Hide() end
      f.tabs = {}
      print("|cffffd100Profit:|r couldn't create the window's tabs, so Disenchant and Upgrades are off: " .. tostring(err))
    elseif ns.Installed("ForeverLevelingBiS") and ForeverLevelingBiS_API.OnChanged then
      ForeverLevelingBiS_API.OnChanged(function() -- gear, level, spec or weights changed: rescored (ns.ScanUpgrades)
        if UpgradesTab() then ns.Refresh() end
      end)
    end
  end

  f.status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.status:SetPoint("BOTTOMLEFT", 14, 14)
  f.status:SetPoint("BOTTOMRIGHT", -14, 14)
  f.status:SetJustifyH("LEFT")

  f:SetScript("OnShow", Update)
  window = f
  ShowDetail(nil)
end

function ns.ToggleWindow()
  if not window then CreateWindow() end
  window:SetShown(not window:IsShown())
end

-- Prices, recordings and known recipes can change many times in a row (e.g. during a scan);
-- redraw at most once per half second.
local pending = false
function ns.Refresh()
  ns.ClearCraftsCache() -- prices or recordings changed
  if not (window and window:IsShown()) or pending then return end
  pending = true
  C_Timer.After(0.5, function()
    pending = false
    Update()
  end)
end

-- A window of selected text for the player to copy with Ctrl+C: the export string, /prof debug.
local textWindow
function ns.ShowText(titleText, helpText, text)
  if not textWindow then
    local f = CreateFrame("Frame", "ProfitTextWindow", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(520, 320)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    table.insert(UISpecialFrames, "ProfitTextWindow")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("TOP", 0, -5)
    f.help = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.help:SetPoint("TOPLEFT", 14, -32)
    f.help:SetPoint("TOPRIGHT", -14, -32)
    f.help:SetJustifyH("LEFT")
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -78)
    scroll:SetPoint("BOTTOMRIGHT", -34, 14)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetFontObject("ChatFontSmall")
    edit:SetWidth(460)
    edit:SetAutoFocus(false)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    -- Keep the text as shown if the player types into it.
    edit:SetScript("OnTextChanged", function(self, userInput)
      if userInput then self:SetText(f.text) self:HighlightText() end
    end)
    scroll:SetScrollChild(edit)
    f.edit = edit
    textWindow = f
  end
  textWindow.title:SetText(titleText)
  textWindow.help:SetText(helpText)
  textWindow.text = text
  textWindow.edit:SetText(text)
  textWindow:Show()
  textWindow.edit:SetFocus()
  textWindow.edit:HighlightText()
end

function ns.ShowExport()
  ns.ShowText("Profit: share your recordings", "Press Ctrl+C (Cmd+C on Mac) to copy, then post it as an issue " ..
    "at github.com/ExcEssIv3/profit/issues. It contains only trainer skill levels, merchant items and " ..
    "disenchant results you've seen.", ns.ExportString())
end

-- How long the game's Create All takes, at the bottom of the recipe's details in the Professions window: the crafts
-- the bags hold materials for times the recipe's cast time. It counts down while crafting, as the materials are used.
local createAllText
local function UpdateCreateAll()
  local page = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  if not (form and form.GetRecipeInfo) then return end
  if not createAllText then
    createAllText = form:CreateFontString(nil, "OVERLAY", "GameFontNormal") -- the game's yellow
    createAllText:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 20, 40)
  end
  local info = form:GetRecipeInfo()
  local ok, count = pcall(C_TradeSkillUI.GetCraftableCount, info and info.recipeID)
  local cast = info and ns.CastSeconds(info.recipeID)
  if not (ok and type(count) == "number") or (issecretvalue and issecretvalue(count)) or count < 1 or not cast then
    createAllText:SetText("")
  else
    -- As the game's own labels: the name in its yellow (the font), the numbers in white.
    createAllText:SetText(string.format("Create All:  |cffffffff%d|r craft%s  ·  |cffffffff~%s|r", count,
      count == 1 and "" or "s", TimeText({ seconds = cast * count })))
  end
end
local function UpdateCreateAllSoon() -- after the window has drawn the change; never breaking the window
  C_Timer.After(0, function() pcall(UpdateCreateAll) end)
end
if EventRegistry and C_TradeSkillUI and C_TradeSkillUI.GetCraftableCount then
  local owner = {}
  for _, event in ipairs({ "ProfessionsRecipeListMixin.Event.OnRecipeSelected", "Professions.CraftingDisplayRefresh" }) do
    pcall(EventRegistry.RegisterCallback, EventRegistry, event, UpdateCreateAllSoon, owner)
  end
  local events = CreateFrame("Frame")
  for _, event in ipairs({ "BAG_UPDATE_DELAYED", "TRADE_SKILL_LIST_UPDATE" }) do pcall(events.RegisterEvent, events, event) end
  events:SetScript("OnEvent", UpdateCreateAllSoon)
end
