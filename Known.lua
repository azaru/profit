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

local function ScanModern()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  local profession = info and info.professionName
  if not profession and C_TradeSkillUI.GetTradeSkillLine then
    profession = select(2, C_TradeSkillUI.GetTradeSkillLine())
  end
  local spellIDs = {}
  for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if recipe and recipe.learned then table.insert(spellIDs, recipeID) end
  end
  Store(profession, spellIDs)
  -- The skill comes from the open profession (what SkillUp Forever reads too): the base profession's skillLevel
  -- is 1 on this client, which used to overwrite the right level read at login.
  local ok, open = pcall(function()
    return Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
      or C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
  end)
  if ok and type(open) == "table" and (open.skillLevel or 0) > 0 then StoreSkill(profession, open.skillLevel) end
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

-- Materials (anything a recipe uses), the items whose counts are kept.
local materialIDs
local function Materials()
  if not materialIDs then
    materialIDs = {}
    for _, recipe in pairs(ns.Recipes) do
      for i = 1, #recipe.r, 2 do materialIDs[recipe.r[i]] = true end
    end
  end
  return materialIDs
end

-- Counts this character's materials in its bags, and with `bank` (while it's open) in its bank too.
local function ScanItems(bank)
  local me = Me()
  if not (me and GetItemCount) then return end
  local items = {}
  for itemID in pairs(Materials()) do
    local bags = GetItemCount(itemID) or 0
    local old = me.items and me.items[itemID]
    local inBank = bank and math.max(0, (GetItemCount(itemID, true) or 0) - bags) or old and old[2] or 0
    if bags > 0 or inBank > 0 then items[itemID] = { bags, inBank } end
  end
  me.items = items
end

-- How many of an item you hold: the total, and { [name] = count } by character (this one live from its bags).
function ns.Owned(itemID)
  local total, by = 0, {}
  local function Add(name, count)
    if count > 0 then total, by[name] = total + count, (by[name] or 0) + count end
  end
  local me = myName and Me()
  if me then
    Add(myName, GetItemCount and GetItemCount(itemID) or 0)
    Add(myName, me.items and me.items[itemID] and me.items[itemID][2] or 0)
  end
  for name, entry in pairs(ns.OtherCharacters()) do
    local counts = entry.items and entry.items[itemID]
    if counts then Add(name, counts[1] + counts[2]) end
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
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }) do
  pcall(frame.RegisterEvent, frame, event) -- not every client has every event
end
frame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= addonName then return end
    ProfitCharDB = ProfitCharDB or {}
    ProfitCharDB.known = ProfitCharDB.known or {}
    ProfitCharDB.skills = ProfitCharDB.skills or {}
    ProfitCharDB.favorites = ProfitCharDB.favorites or {}
  elseif event == "PLAYER_LOGIN" then
    myName = GetUnitName and GetUnitName("player") or UnitName("player")
    local me = Characters()[myName] or {}
    Characters()[myName] = me
    me.skills, me.known = ProfitCharDB.skills, ProfitCharDB.known
    ScanSkills()
    ScanItems()
  elseif event == "PLAYER_LOGOUT" then
    ScanItems() -- the bags as you leave, for your other characters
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
