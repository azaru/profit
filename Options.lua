local addonName, ns = ...

-- Profit's page in the game's options (Options > AddOns > Profit), also opened with /prof config and
-- the window's Options button. Uses the Settings API where the client has it, else the old interface
-- options, else shows the page as a window of its own. Each control reads its setting when shown.

local panel, mode -- mode: "settings", "interface" or "window"
local category -- the Settings category, in "settings" mode
local refreshers = {}

StaticPopupDialogs.PROFIT_FORGET_MARKET = {
  text = "Forget the auctions Profit has seen on this realm? Batches are priced from Auctionator's lowest " ..
    "prices until a full scan, a search or Scan materials sees them again.",
  button1 = YES, button2 = NO,
  OnAccept = function()
    ns.ForgetMarket()
    if panel and panel:IsShown() then for _, refresh in ipairs(refreshers) do refresh() end end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}

local function Create()
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory and Settings.OpenToCategory then
    mode = "settings"
  elseif InterfaceOptions_AddCategory and InterfaceOptionsFrame_OpenToCategory then
    mode = "interface"
  else
    mode = "window"
  end
  local p
  if mode == "window" then
    p = CreateFrame("Frame", "ProfitOptionsPanel", UIParent, "BasicFrameTemplateWithInset")
    p:SetSize(600, 480)
    p:SetPoint("CENTER")
    p:SetFrameStrata("DIALOG")
    p:SetMovable(true)
    p:EnableMouse(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", p.StartMoving)
    p:SetScript("OnDragStop", p.StopMovingOrSizing)
    p:Hide()
    table.insert(UISpecialFrames, "ProfitOptionsPanel")
  else
    p = CreateFrame("Frame", "ProfitOptionsPanel")
  end
  p.name = "Profit"

  local y = mode == "window" and -32 or -16
  local function Text(parent, font, text, x, dy)
    local s = parent:CreateFontString(nil, "OVERLAY", font)
    s:SetPoint("TOPLEFT", x, y + (dy or 0))
    s:SetJustifyH("LEFT")
    s:SetText(text)
    return s
  end
  local function Help(text) -- a grey line under a setting
    local s = Text(p, "GameFontDisableSmall", text, 44, -20)
    s:SetWidth(520)
  end

  local title = Text(p, "GameFontNormalLarge", "Profit", 16)
  local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
  local version = metadata and metadata(addonName, "Version")
  if version and version:find("^@") then version = "dev" end -- a copy from git, not a release
  local versionText = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  versionText:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
  versionText:SetText((version or "") .. "    /prof config")
  y = y - 34

  local function Section(text, scope)
    local s = Text(p, "GameFontNormal", text, 16)
    local note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", s, "BOTTOMRIGHT", 8, 0)
    note:SetText(scope)
    y = y - 24
  end
  local function Check(text, help, get, set)
    local c = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetPoint("TOPLEFT", 18, y + 4)
    local label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", c, "RIGHT", 2, 1)
    label:SetText(text)
    if help then Help(help) end
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    -- get() is nil when the setting isn't available (the minimap button without LibDBIcon).
    table.insert(refreshers, function()
      local value = get()
      c:SetEnabled(value ~= nil)
      c:SetChecked(value == true)
    end)
    y = y - (help and 40 or 28)
  end

  Section("Prices and crafting", "all characters")
  Text(p, "GameFontHighlight", "Craft materials you can make", 44)
  Help("Cheapest: when that costs less than buying. Best gold/h: when that gives more gold per hour for " ..
    "the batch. Never: always buy.")
  local function CraftLabel()
    for _, m in ipairs(ns.CraftModes) do if m[1] == ns.CraftMode() then return m[2] end end
  end
  local craft
  craft = ns.CreateDropdown(p, "ProfitOptionsCraftDropdown", 160, function() return ns.CraftModes end,
    ns.CraftMode, function(value)
      ProfitDB.craftMode, ProfitDB.craftMaterials = value, nil
      craft:Refresh(CraftLabel())
      ns.Refresh()
    end)
  craft:SetPoint("TOPLEFT", 300 - craft.inset, y + 4)
  table.insert(refreshers, function() craft:Refresh(CraftLabel()) end)
  y = y - 44

  Text(p, "GameFontHighlight", "Seconds to switch recipe", 44)
  Help("Added to a batch's time for each recipe it uses (the crafted item and the materials you make), " ..
    "for Time and Gold/h.")
  local seconds = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  seconds:SetSize(40, 20)
  seconds:SetPoint("TOPLEFT", 306, y + 2)
  seconds:SetAutoFocus(false)
  seconds:SetMaxLetters(3)
  local function SecondsText() seconds:SetText(tostring(ProfitDB.switchSeconds or 5)) end
  seconds:SetScript("OnEditFocusLost", function(self)
    local value = tonumber(self:GetText())
    if value then
      value = math.max(0, math.min(120, math.floor(value)))
      if value ~= (ProfitDB.switchSeconds or 5) then
        ProfitDB.switchSeconds = value
        ns.Refresh()
      end
    end
    SecondsText()
  end)
  seconds:SetScript("OnEnterPressed", seconds.ClearFocus)
  seconds:SetScript("OnEscapePressed", seconds.ClearFocus)
  table.insert(refreshers, SecondsText)
  y = y - 44

  local saved = Text(p, "GameFontHighlight", "", 44)
  Help("Every auction Profit has seen of each material, to price batches cheapest first. Forget them if " ..
    "they look out of date.")
  local forget = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  forget:SetSize(170, 22)
  forget:SetPoint("TOPLEFT", 300, y + 4)
  forget:SetText("Forget saved auctions")
  forget:SetScript("OnClick", function() StaticPopup_Show("PROFIT_FORGET_MARKET") end)
  table.insert(refreshers, function()
    local count = ns.MarketCount()
    saved:SetText(string.format("Saved auctions: %d material%s", count, count == 1 and "" or "s"))
    forget:SetEnabled(count > 0)
  end)
  y = y - 52

  Section("Disenchanting", "all characters")
  Check("Show disenchanting", "The Disenchant column, Disenchant from AH (for enchanters) and what crafted gear " ..
    "disenchants into in recipe details.", ns.ShowDisenchant, function(on)
      if on then ProfitDB.showDisenchant = nil else ProfitDB.showDisenchant = false end
      ns.Refresh()
    end)
  Check("Disenchant value in item tooltips", "Hold Shift for each material with its chance and price.",
    function() return ProfitDB.tooltip ~= false end, function(on)
      if on ~= (ProfitDB.tooltip ~= false) then ns.ToggleTooltip(true) end
    end)
  y = y - 12

  Section("Window", "")
  Check("Minimap button", "On all your characters.", ns.MinimapButtonShown, function(on)
    if on ~= ns.MinimapButtonShown() then ns.ToggleMinimapButton(true) end
  end)
  Text(p, "GameFontDisableSmall", "The filter, profession, where you sell, the sort, the batch box and per craft columns are " ..
    "remembered for each character.", 22):SetWidth(560)
  y = y - 36

  local x = 18
  for _, b in ipairs({ { "What's new", "changelog" }, { "Export recordings", "export" }, { "Debug info", "debug" } }) do
    local button = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", x, y)
    button:SetText(b[1])
    button:SetScript("OnClick", function() SlashCmdList.PROFIT(b[2]) end)
    x = x + 146
  end

  p:SetScript("OnShow", function() for _, refresh in ipairs(refreshers) do refresh() end end)
  if mode == "settings" then
    category = Settings.RegisterCanvasLayoutCategory(p, "Profit")
    Settings.RegisterAddOnCategory(category)
  elseif mode == "interface" then
    InterfaceOptions_AddCategory(p)
  end
  panel = p
end

function ns.OpenOptions()
  if not panel then return end
  if mode == "window" then return panel:Show() end
  if InCombatLockdown() then
    print("|cffffd100Profit:|r the game's options can't open in combat.")
    return
  end
  if mode == "settings" then
    Settings.OpenToCategory(category.GetID and category:GetID() or category)
  else
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel) -- the first call can open the wrong page
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", Create)
