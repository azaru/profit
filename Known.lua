local addonName, ns = ...

-- Tracks this character's professions, into ProfitCharDB (per character):
--   skills[profession] = current skill level
--   known[profession] = { [spellID] = true, ... }  added to each time that profession's window opens
-- Only ever added to: Classic's window filters (e.g. "Have Materials") hide recipes you know.
-- Supports both the modern C_TradeSkillUI API and Classic's trade skill / craft (Enchanting) APIs.

local function RecipesNamed(profession, name)
  local matches = {}
  for spellID, recipe in pairs(ns.Recipes) do
    if recipe.p == profession and recipe.n == name then table.insert(matches, spellID) end
  end
  return matches
end

local function SpellIDFromLink(link)
  return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
end

local function Store(profession, spellIDs)
  if not (profession and ns.ProfessionNames[profession]) then return end
  local known = ProfitCharDB.known[profession] or {}
  for _, spellID in ipairs(spellIDs) do
    if ns.Recipes[spellID] then known[spellID] = true end
  end
  ProfitCharDB.known[profession] = known
  ns.Refresh()
end

local function StoreSkill(profession, rank)
  if profession and rank and ns.ProfessionNames[profession] and ProfitCharDB.skills[profession] ~= rank then
    ProfitCharDB.skills[profession] = rank
    ns.Refresh()
  end
end

-- Current skill in every profession, from the character's skill list. A collapsed header
-- hides its skills, so only drop professions (e.g. after unlearning) on a complete read.
local function ScanSkills()
  local found, complete = {}, true
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, isExpanded, rank = GetSkillLineInfo(i)
      if isHeader and not isExpanded then complete = false end
      if not isHeader and ns.ProfessionNames[name] then found[name] = rank end
    end
  elseif GetProfessions and GetProfessionInfo then
    for _, index in pairs({ GetProfessions() }) do
      local name, _, rank = GetProfessionInfo(index)
      if ns.ProfessionNames[name] then found[name] = rank end
    end
  else
    return
  end
  if complete then
    for name in pairs(ProfitCharDB.skills) do
      if not found[name] then ProfitCharDB.skills[name] = nil end
    end
  end
  for name, rank in pairs(found) do StoreSkill(name, rank) end
  ns.Refresh()
end

-- The game's own materials for a recipe you know, which server hotfixes change before Profit's data does: kept
-- account-wide in ProfitDB.liveRecipes[spellID] = { r = { itemID, count, ... }, n = items made } while they differ
-- from the data, and used in its place (recipe.r, recipe.m); recipe.dataR and recipe.dataN keep the data's.
local materialIDs -- Materials(): rebuilt when the game's materials change a recipe
local function UseLive(spellID, live)
  local recipe = ns.Recipes[spellID]
  recipe.dataR = recipe.dataR or recipe.r
  recipe.dataN = recipe.dataN or recipe.m and recipe.m[2]
  recipe.r = live and live.r or recipe.dataR
  if recipe.m then recipe.m = { recipe.m[1], live and live.n or recipe.dataN } end
end

local function SameReagents(a, b)
  if #a ~= #b then return false end
  local counts = {}
  for i = 1, #a, 2 do counts[a[i]] = a[i + 1] end
  for i = 1, #b, 2 do if counts[b[i]] ~= b[i + 1] then return false end end
  return true
end

-- A known recipe's basic materials and the items it makes, from the profession window (C_TradeSkillUI); nil when the
-- game doesn't say.
local BASIC = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
local function Schematic(spellID)
  local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
  if not (ok and type(s) == "table" and type(s.reagentSlotSchematics) == "table") then return nil end
  local r = {}
  for _, slot in ipairs(s.reagentSlotSchematics) do
    local first = slot.reagents and slot.reagents[1]
    if (slot.reagentType == nil or slot.reagentType == BASIC) and slot.required ~= false and first and first.itemID
      and (slot.quantityRequired or 0) > 0 then
      table.insert(r, first.itemID)
      table.insert(r, slot.quantityRequired)
    end
  end
  local n = s.quantityMin and s.quantityMin > 0 and s.quantityMin == s.quantityMax and s.quantityMin or nil
  return #r > 0 and r or nil, n
end

-- Compares a known recipe with the game's, and uses the game's while they differ. Returns true when that changed.
local function CheckLive(spellID)
  local recipe = ns.Recipes[spellID]
  if not (recipe and C_TradeSkillUI.GetRecipeSchematic) then return false end
  local r, n = Schematic(spellID)
  if not r then return false end
  local dataR, dataN = recipe.dataR or recipe.r, recipe.dataN or recipe.m and recipe.m[2]
  local live = { r = not SameReagents(r, dataR) and r or nil, n = recipe.m and n and n ~= dataN and n or nil }
  if not (live.r or live.n) then live = nil end
  ProfitDB.liveRecipes = ProfitDB.liveRecipes or {}
  local before = ProfitDB.liveRecipes[spellID]
  ProfitDB.liveRecipes[spellID] = live
  UseLive(spellID, live)
  return (before ~= nil) ~= (live ~= nil) or before and live and not (SameReagents(before.r or dataR, live.r or dataR)
    and before.n == live.n)
end

local function ScanModern()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  local profession = info and info.professionName
  if not profession and C_TradeSkillUI.GetTradeSkillLine then
    profession = select(2, C_TradeSkillUI.GetTradeSkillLine())
  end
  local spellIDs = {}
  local changed = false
  for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if recipe and recipe.learned then
      table.insert(spellIDs, recipeID)
      changed = CheckLive(recipeID) or changed
    end
  end
  if changed then materialIDs = nil end -- Materials() again
  Store(profession, spellIDs)
  if info then StoreSkill(profession, info.skillLevel) end
end

-- Classic lists recipes by index. Take the spell ID from the recipe link when there is one,
-- otherwise match the name within the profession.
local function ScanClassic(count, info, recipeLink, profession)
  local spellIDs = {}
  for i = 1, count do
    local name, kind = info(i)
    if name and kind ~= "header" and kind ~= "subheader" then
      local spellID = SpellIDFromLink(recipeLink and recipeLink(i))
      if spellID and ns.Recipes[spellID] then
        table.insert(spellIDs, spellID)
      else
        for _, match in ipairs(RecipesNamed(profession, name)) do table.insert(spellIDs, match) end
      end
    end
  end
  Store(profession, spellIDs)
end

local function ScanTradeSkill()
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then return ScanModern() end
  local profession, rank = GetTradeSkillLine()
  ScanClassic(GetNumTradeSkills(), GetTradeSkillInfo, GetTradeSkillRecipeLink, profession)
  StoreSkill(profession, rank)
end

local function ScanCraft()
  ScanClassic(GetNumCrafts(), function(i)
    local name, _, kind = GetCraftInfo(i)
    return name, kind
  end, GetCraftRecipeLink or GetCraftItemLink, (GetCraftDisplaySkillLine()))
  local profession, rank = GetCraftDisplaySkillLine()
  StoreSkill(profession, rank)
end

-- Open the game's profession window at a recipe this character knows. Returns true if it did.
-- The modern window can be opened directly. Classic's can't (only a spell cast opens it), so
-- there we can only select the recipe in a window that's already open.
local function SelectInClassicWindow(spellID)
  local recipe = ns.Recipes[spellID]
  local windows = {
    { TradeSkillFrame, GetTradeSkillLine, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillRecipeLink, "TradeSkillFrame_SetSelection", "TradeSkillFrame_Update" },
    { CraftFrame, GetCraftDisplaySkillLine, GetNumCrafts, GetCraftInfo, GetCraftRecipeLink or GetCraftItemLink, "CraftFrame_SetSelection", "CraftFrame_Update" },
  }
  for _, w in ipairs(windows) do
    local frame, line, count, info, link, select, update = unpack(w)
    if frame and frame:IsShown() and line() == recipe.p then
      for i = 1, count() do
        if SpellIDFromLink(link and link(i)) == spellID or info(i) == recipe.n then
          _G[select](i)
          if _G[update] then _G[update]() end
          return true
        end
      end
    end
  end
  return false
end

function ns.OpenRecipe(spellID)
  if not ns.IsKnown(spellID) then return false end
  if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
    C_TradeSkillUI.OpenRecipe(spellID)
    return true
  end
  if SelectInClassicWindow(spellID) then return true end
  print("Profit: open your " .. ns.Recipes[spellID].p .. " window first, then click the recipe again.")
  return false
end

-- Current skill level, or nil if this character doesn't have the profession (or we haven't read it).
function ns.SkillLevel(profession)
  return ProfitCharDB and ProfitCharDB.skills[profession]
end

-- The character's professions whose window Profit hasn't read yet, sorted: their recipes aren't known until then.
function ns.UnreadProfessions()
  local list = {}
  for name in pairs(ProfitCharDB and ProfitCharDB.skills or {}) do
    if not ProfitCharDB.known[name] then table.insert(list, name) end
  end
  table.sort(list)
  return list
end

-- true if known, false if the profession has been scanned and it isn't there, nil if we can't tell.
function ns.IsKnown(spellID)
  if IsPlayerSpell and IsPlayerSpell(spellID) then return true end
  local recipe = ns.Recipes[spellID]
  local known = ProfitCharDB and ProfitCharDB.known[recipe.p]
  if known then return known[spellID] == true end
  return nil
end

-- Every character's professions and materials, account-wide, so the window can show what your other characters
-- craft and hold: ProfitDB.characters["realm-faction"][name] = { skills, known, items }. skills and known are
-- ProfitCharDB's own tables (linked at login); items[itemID] = { bags, bank } counts each material, the bank as of
-- the last bank visit. Characters on another realm or faction aren't listed: they can't trade or mail.
local function Characters()
  ProfitDB.characters = ProfitDB.characters or {}
  local key = (GetRealmName() or "") .. "-" .. (UnitFactionGroup("player") or "")
  ProfitDB.characters[key] = ProfitDB.characters[key] or {}
  return ProfitDB.characters[key]
end
local myName
local function Me() return Characters()[myName] end

-- Your other characters on this realm and faction: { [name] = entry }.
function ns.OtherCharacters()
  local others = {}
  if not (ProfitDB and myName) then return others end
  for name, entry in pairs(Characters()) do if name ~= myName then others[name] = entry end end
  return others
end

-- Every character on this realm and faction, this one included: { [name] = entry }; and this one's name.
function ns.AllCharacters() return ProfitDB and myName and Characters() or {} end
function ns.MyName() return myName end

-- Rested XP, saved while you play (at logout the game no longer says: no XP bar) so other characters' can be worked
-- out: entry.rested = { xp, bar (the level's XP), level, resting, at (time()) }, or { max = true } at the top level. It caps at a level and a half and
-- grows 5% of a level per 8 hours resting (an inn or a city), a quarter of that elsewhere. The Legacy perk Well Rested
-- adds 4% to both per rank (up to 5); the game doesn't tell addons the rank, so it's set by hand, once for every
-- character: ProfitDB.wellRested.
local RESTED_CAP, RESTED_PER_HOUR, WELL_RESTED, WELL_RESTED_RANKS = 1.5, 0.05 / 8, 0.04, 5
local function ScanRested()
  local me = Me()
  if not (me and GetXPExhaustion and UnitXPMax and IsResting) then return end
  if UnitClass then me.class = select(2, UnitClass("player")) or me.class end -- for its color in /prof rested
  local bar = UnitXPMax("player")
  if not bar or bar <= 0 then return end -- not loaded yet, or logging out: keep the last reading
  if GetMaxPlayerLevel and UnitLevel("player") >= GetMaxPlayerLevel() then me.rested = { max = true } return end
  me.rested = { xp = GetXPExhaustion() or 0, bar = bar, level = UnitLevel("player"),
    resting = IsResting() and true or false, at = time() }
end

-- Sets the Well Rested rank (0 to 5) for every character; false when it isn't one.
function ns.SetWellRested(rank)
  if not (ProfitDB and rank and rank >= 0 and rank <= WELL_RESTED_RANKS and rank % 1 == 0) then return false end
  ProfitDB.wellRested = rank > 0 and rank or nil
  return true
end

-- A line per character on this realm and faction, in color: its name in its class color, a bar of how full its
-- rested XP is now (others' worked out since they logged out), and the days until it's full.
local GREY, GREEN, YELLOW, ORANGE, WHITE = "ffa0a0a0", "ff40c040", "ffffd100", "ffff8040", "ffffffff"
local function Paint(color, text) return "|c" .. color .. text .. "|r" end
local function Bar(share) -- ten marks, the full ones green
  local full = math.floor(share * 10 + 0.5)
  return Paint(GREY, "[") .. Paint(GREEN, string.rep("||", full)) .. Paint(GREY, string.rep("||", 10 - full) .. "]")
end
function ns.RestedLines()
  ScanRested()
  local names, lines = {}, {}
  if (ProfitDB.wellRested or 0) > 0 then
    lines[1] = Paint(GREY, "With Well Rested rank " .. ProfitDB.wellRested .. " (set with /prof rested <0-5>)")
  end
  for name in pairs(ns.AllCharacters()) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local entry, line = ns.AllCharacters()[name], nil
    local r, well = entry.rested, ProfitDB.wellRested or 0
    if not r or not r.max and not (r.bar and r.bar > 0) then
      line = Paint(GREY, "no data yet: log in on it once")
    elseif r.max then
      line = Paint(GREY, "top level, no rested XP")
    else
      local bonus = 1 + well * WELL_RESTED
      local cap, rate = r.bar * RESTED_CAP * bonus, r.bar * RESTED_PER_HOUR * bonus
      local xp = math.min(cap, r.xp + (time() - r.at) / 3600 * rate * (r.resting and 1 or 0.25))
      local days, share = (cap - xp) / rate / 24, xp / cap
      local where = name == myName and (r.resting and "resting" or "not resting")
        or (r.resting and "logged out resting" or "logged out away from an inn")
      line = string.format("%s %s %s %s ", Paint(GREY, "level " .. r.level), Bar(share),
        Paint(share >= 1 and GREEN or share >= 0.5 and YELLOW or WHITE, string.format("%.0f%%", share * 100)),
        Paint(GREY, string.format("(%.1f levels, %d / %d)", xp / r.bar, math.floor(xp), math.floor(cap))))
      if xp >= cap then
        line = line .. Paint(GREEN, "full")
      elseif r.resting then
        line = line .. string.format("full in %s %s", Paint(WHITE, string.format("%.1f days", days)), Paint(GREEN, where))
      else
        line = line .. string.format("full in %s %s%s", Paint(WHITE, string.format("%.1f days", days * 4)),
          Paint(ORANGE, where), Paint(GREY, string.format(" (%.1f in an inn)", days)))
      end
    end
    local color = entry.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[entry.class]
    lines[#lines + 1] = (color and color.colorStr and Paint(color.colorStr, name) or name) .. ": " .. line
  end
  return lines
end

-- The other character who knows a recipe this one doesn't, and their skill in its profession; nil if none
-- (the highest skill when several do).
function ns.KnownByOther(spellID)
  local recipe, who, skill = ns.Recipes[spellID], nil, nil
  for name, entry in pairs(ns.OtherCharacters()) do
    local known = entry.known and entry.known[recipe.p]
    local level = entry.skills and entry.skills[recipe.p]
    if known and known[spellID] and (not who or (level or 0) > (skill or 0)) then who, skill = name, level end
  end
  return who, skill
end

-- Whether this character or, with `any`, another one has a profession.
function ns.HasProfession(profession, any)
  if ns.SkillLevel(profession) then return true end
  if not any then return false end
  for _, entry in pairs(ns.OtherCharacters()) do
    if entry.skills and entry.skills[profession] then return true end
  end
  return false
end

-- Materials (anything a recipe uses), the items whose counts are kept (materialIDs, declared above).
local function Materials()
  if not materialIDs then
    materialIDs = {}
    for _, recipe in pairs(ns.Recipes) do
      for i = 1, #recipe.r, 2 do materialIDs[recipe.r[i]] = true end
    end
  end
  return materialIDs
end

-- How many of an item are in the bags, or with `bank` in the bank too; 0 when the game won't say (a secret value).
-- C_Item's first: Forever has no global GetItemCount.
local GetCount = C_Item and C_Item.GetItemCount or GetItemCount
local function Count(itemID, bank)
  if not GetCount then return 0 end
  local ok, count = pcall(GetCount, itemID, bank or false)
  return ok and not (issecretvalue and issecretvalue(count)) and type(count) == "number" and count or 0
end

-- Counts this character's materials in its bags, and with `bank` (while it's open) in its bank too.
local function ScanItems(bank)
  local me = Me()
  if not (me and GetCount) then return end
  local items = {}
  for itemID in pairs(Materials()) do
    local bags = Count(itemID)
    local old = me.items and me.items[itemID]
    local inBank = bank and math.max(0, Count(itemID, true) - bags) or old and old[2] or 0
    if bags > 0 or inBank > 0 then items[itemID] = { bags, inBank } end
  end
  me.items = items
end

-- How many of an item you hold: the total, and { [name] = count } by character (this one live from its bags).
-- Options can leave out the bags, the banks or the other characters (ProfitDB.countBags, countBank, countAlts: false).
function ns.Owned(itemID)
  local total, by = 0, {}
  local function Add(name, count)
    if count > 0 then total, by[name] = total + count, (by[name] or 0) + count end
  end
  local bags, bank = ProfitDB.countBags ~= false, ProfitDB.countBank ~= false
  local me = myName and Me()
  if me then
    Add(myName, bags and Count(itemID) or 0)
    Add(myName, bank and me.items and me.items[itemID] and me.items[itemID][2] or 0)
  end
  for name, entry in pairs(ProfitDB.countAlts ~= false and ns.OtherCharacters() or {}) do
    local counts = entry.items and entry.items[itemID]
    if counts then Add(name, (bags and counts[1] or 0) + (bank and counts[2] or 0)) end
  end
  return total, by
end

-- Favorite recipes, per character: ProfitCharDB.favorites[spellID] = true.
function ns.IsFavorite(spellID)
  return ProfitCharDB and ProfitCharDB.favorites and ProfitCharDB.favorites[spellID] or false
end

function ns.ToggleFavorite(spellID)
  ProfitCharDB.favorites[spellID] = not ns.IsFavorite(spellID) or nil
  ns.Refresh()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("SKILL_LINES_CHANGED")
frame:RegisterEvent("PLAYER_LOGOUT")
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION",
  "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" }) do
  pcall(frame.RegisterEvent, frame, event) -- not every client has every event
end
frame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= addonName then return end
    ProfitCharDB = ProfitCharDB or {}
    ProfitCharDB.known = ProfitCharDB.known or {}
    ProfitCharDB.skills = ProfitCharDB.skills or {}
    ProfitCharDB.favorites = ProfitCharDB.favorites or {}
    for spellID, live in pairs(ProfitDB.liveRecipes or {}) do
      if ns.Recipes[spellID] then UseLive(spellID, live) end
    end
  elseif event == "PLAYER_LOGIN" then
    myName = GetUnitName and GetUnitName("player") or UnitName("player")
    local me = Characters()[myName] or {}
    Characters()[myName] = me
    me.skills, me.known = ProfitCharDB.skills, ProfitCharDB.known
    ScanSkills()
    ScanItems()
    ScanRested()
  elseif event == "PLAYER_LOGOUT" then
    ScanItems() -- the bags as you leave, for your other characters
    ScanRested()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_UPDATE_RESTING" or event == "UPDATE_EXHAUSTION"
    or event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then
    ScanRested()
  elseif event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED" then -- closing: after what you moved
    ScanItems(true)
  elseif event == "SKILL_LINES_CHANGED" then
    ScanSkills()
  elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then
    ScanCraft()
  else
    ScanTradeSkill()
  end
end)
