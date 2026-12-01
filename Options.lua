local addonName, ns = ...

-- Profit's options window, opened with /prof config, the window's Options button and a right-click on the
-- minimap button. It's a window of its own because opening the game's options closes the auction house,
-- profession windows, bags and the Profit window; Options > AddOns > Profit only links to it.
-- Each control reads its setting when shown.

local panel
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

-- A page in the game's options that opens the window, where the client has one.
local function RegisterLink()
  local page = CreateFrame("Frame")
  page.name = "Profit"
  local text = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("TOPLEFT", 16, -16)
  text:SetText("Profit's options open in a window of their own, so your other windows stay open.")
  local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
  button:SetSize(160, 22)
  button:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)
  button:SetText("Open Profit options")
  button:SetScript("OnClick", function()
    for _, f in ipairs({ SettingsPanel, InterfaceOptionsFrame }) do
      if f and f:IsShown() then HideUIPanel(f) end
    end
    ns.OpenOptions()
  end)
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(page, "Profit"))
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(page)
  end
end

local function Create()
  local window = CreateFrame("Frame", "ProfitOptionsPanel", UIParent, "BasicFrameTemplateWithInset")
  window:SetSize(850, 796)
  window:SetPoint("CENTER")
  window:SetFrameStrata("DIALOG")
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window:SetClampedToScreen(true)
  window:Hide()
  table.insert(UISpecialFrames, "ProfitOptionsPanel")
  -- Three pages, switched by the tabs under the window: General (p), Columns & details (layout) and Filters.
  local p = CreateFrame("Frame", nil, window)
  p:SetAllPoints()

  local y, col = -32, 0 -- col: the x where the column being laid out starts
  local function Text(parent, font, text, x, dy)
    local s = parent:CreateFontString(nil, "OVERLAY", font)
    s:SetPoint("TOPLEFT", x + col, y + (dy or 0))
    s:SetJustifyH("LEFT")
    s:SetText(text)
    return s
  end
  local lastHelp
  local function Help(text) -- a grey line under a setting
    local s = Text(p, "GameFontDisableSmall", text, 44, -22)
    s:SetWidth(col > 0 and 200 or 520)
    lastHelp = s
    return s
  end
  -- Past a setting's row, its control (`least` tall) and the help under it, however many lines that wraps to.
  local function Step(least)
    local help = lastHelp and lastHelp:GetStringHeight() or 0
    lastHelp = nil
    y = y - math.max(least or 44, 22 + help + 12)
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
    c:SetPoint("TOPLEFT", 18 + col, y + 4)
    local label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", c, "RIGHT", 2, 1)
    label:SetText(text)
    local helpText = help and Help(help)
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    -- get() is nil when the setting isn't available (the minimap button without LibDBIcon).
    table.insert(refreshers, function()
      local value = get()
      c:SetEnabled(value ~= nil)
      c:SetChecked(value == true)
    end)
    y = y - (helpText and math.max(40, 28 + helpText:GetStringHeight()) or 28)
    lastHelp = nil
    return c, label
  end

  Section("Prices and crafting", "all characters")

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
  Step()

  Text(p, "GameFontHighlight", "Best batch stops at a jump of, %", 44)
  Help("Best batch buys until one more craft would cost this much more than the one before, as a material's " ..
    "cheaper auctions run out.")
  local jump = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  jump:SetSize(40, 20)
  jump:SetPoint("TOPLEFT", 306, y + 2)
  jump:SetAutoFocus(false)
  jump:SetMaxLetters(3)
  local function JumpText() jump:SetText(tostring(ns.JumpPct())) end
  jump:SetScript("OnEditFocusLost", function(self)
    local value = tonumber(self:GetText())
    if value then
      value = math.max(1, math.min(500, math.floor(value)))
      if value ~= ns.JumpPct() then
        ProfitDB.jumpPct = value ~= ns.DEFAULT_JUMP_PCT and value or nil
        ns.Refresh()
      end
    end
    JumpText()
  end)
  jump:SetScript("OnEnterPressed", jump.ClearFocus)
  jump:SetScript("OnEscapePressed", jump.ClearFocus)
  table.insert(refreshers, JumpText)
  Step()

  Text(p, "GameFontHighlight", "Best batch: least margin, %", 44)
  Help("Best batch stops buying once the next craft would make less than this on what it costs.")
  local margin = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  margin:SetSize(40, 20)
  margin:SetPoint("TOPLEFT", 306, y + 2)
  margin:SetAutoFocus(false)
  margin:SetMaxLetters(3)
  local function MarginText() margin:SetText(tostring(ns.MinMarginPct())) end
  margin:SetScript("OnEditFocusLost", function(self)
    local value = tonumber(self:GetText())
    if value then
      value = math.max(0, math.min(500, math.floor(value)))
      if value ~= ns.MinMarginPct() then
        ProfitDB.minMarginPct = value ~= ns.DEFAULT_MIN_MARGIN and value or nil
        ns.Refresh()
      end
    end
    MarginText()
  end)
  margin:SetScript("OnEnterPressed", margin.ClearFocus)
  margin:SetScript("OnEscapePressed", margin.ClearFocus)
  table.insert(refreshers, MarginText)
  Step()

  Text(p, "GameFontHighlight", "Best batch: keep of the first margin, %", 44)
  Help("Best batch also stops once the next craft would make less than this share of the first craft's margin: " ..
    "at 50, a first craft making 22% stops when the next makes under 11%.")
  local keep = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  keep:SetSize(40, 20)
  keep:SetPoint("TOPLEFT", 306, y + 2)
  keep:SetAutoFocus(false)
  keep:SetMaxLetters(3)
  local function KeepText() keep:SetText(tostring(ns.KeepMarginPct())) end
  keep:SetScript("OnEditFocusLost", function(self)
    local value = tonumber(self:GetText())
    if value then
      value = math.max(0, math.min(100, math.floor(value)))
      if value ~= ns.KeepMarginPct() then
        ProfitDB.keepMarginPct = value ~= ns.DEFAULT_KEEP_MARGIN and value or nil
        ns.Refresh()
      end
    end
    KeepText()
  end)
  keep:SetScript("OnEnterPressed", keep.ClearFocus)
  keep:SetScript("OnEscapePressed", keep.ClearFocus)
  table.insert(refreshers, KeepText)
  Step()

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
  Step(52)

  Section("Selling pace", "all characters, with AHledger")
  Text(p, "GameFontHighlight", "Stock colors, in days", 44)
  Help("The Stock column: days for what's listed of an item, plus your batch, to sell at AHledger's estimated sales: " ..
    "green under the first, white under the second, yellow under the third, grey beyond. Sell: Safe counts the AH " ..
    "only for green.")
  local paceBoxes, paceColors = {}, { { 0.25, 0.75, 0.25 }, { 1, 1, 1 }, { 1, 0.82, 0 } }
  local function PaceText() for i, box in ipairs(paceBoxes) do box:SetText(tostring(ns.PaceDays()[i])) end end
  for i = 1, 3 do
    local box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    box:SetSize(36, 20)
    box:SetPoint("TOPLEFT", 306 + (i - 1) * 50, y + 2)
    box:SetAutoFocus(false)
    box:SetMaxLetters(4)
    box:SetTextColor(unpack(paceColors[i]))
    box:SetScript("OnEditFocusLost", function(self)
      local value, days = tonumber(self:GetText()), { unpack(ns.PaceDays()) }
      if value and value > 0 and value ~= days[i] then
        days[i] = math.min(999, value)
        -- Keep them in order: the limits after this one at least as high, the ones before at most.
        for j = i + 1, 3 do days[j] = math.max(days[j], days[i]) end
        for j = 1, i - 1 do days[j] = math.min(days[j], days[i]) end
        ProfitDB.paceDays = days
        ns.Refresh()
      end
      PaceText()
    end)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    paceBoxes[i] = box
  end
  table.insert(refreshers, PaceText)
  Step(60)

  Check("Usual price over 30 days", "AHledger's median over 30 days instead of 7: steadier, but slower to follow " ..
    "a real change in price.", function() return ProfitDB.usual30 == true end, function(on)
      ProfitDB.usual30 = on or nil
      ns.Refresh()
    end)
  Text(p, "GameFontHighlight", "Inflated price, % above usual", 44)
  Help("An auction price this far above AHledger's usual one gets a red ^, Sell: Safe counts the vendor, and " ..
    "Best batch counts the sale at no more than it.")
  local high = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  high:SetSize(40, 20)
  high:SetPoint("TOPLEFT", 306, y + 2)
  high:SetAutoFocus(false)
  high:SetMaxLetters(4)
  local function HighText() high:SetText(tostring(ProfitDB.highPricePct or ns.DEFAULT_HIGH_PRICE)) end
  high:SetScript("OnEditFocusLost", function(self)
    local value = tonumber(self:GetText())
    if value then
      value = math.max(1, math.min(1000, math.floor(value)))
      if value ~= (ProfitDB.highPricePct or ns.DEFAULT_HIGH_PRICE) then
        ProfitDB.highPricePct = value
        ns.Refresh()
      end
    end
    HighText()
  end)
  high:SetScript("OnEnterPressed", high.ClearFocus)
  high:SetScript("OnEscapePressed", high.ClearFocus)
  table.insert(refreshers, HighText)
  Step()

  Text(p, "GameFontHighlight", "Sell: Safe counts at most", 44)
  Help("The price Sell: Safe counts for an item that sells fast, when Auctionator's is higher: lower ones are safer " ..
    "against a price that swings.")
  local function SafeLabel() return select(2, ns.SafePriceMode())[2] end
  local safe
  safe = ns.CreateDropdown(p, "ProfitOptionsSafeDropdown", 190, function() return ns.SafePrices end,
    ns.SafePriceMode, function(value)
      ProfitDB.safePrice = value ~= "usual" and value or nil
      safe:Refresh(SafeLabel())
      ns.Refresh()
    end)
  safe:SetPoint("TOPLEFT", 300 - safe.inset, y + 4)
  table.insert(refreshers, function() safe:Refresh(SafeLabel()) end)
  Step()

  Text(p, "GameFontHighlight", "Master Chef ranks (Legacy)", 44)
  Help("Cooking crafts get a 10% chance per rank of an extra item, counted in their profit. Set it to see what " ..
    "the perk would earn before taking it, or to the ranks you have.")
  local function ChefLabel() return ns.MasterChefRanks() == 0 and "None" or (ns.MasterChefRanks() .. (ns.MasterChefRanks() == 1 and " rank" or " ranks")) end
  local chef
  chef = ns.CreateDropdown(p, "ProfitOptionsChefDropdown", 120, function()
    local choices = { { 0, "None" } }
    for rank = 1, ns.MASTER_CHEF_RANKS do table.insert(choices, { rank, rank .. (rank == 1 and " rank" or " ranks") }) end
    return choices
  end, ns.MasterChefRanks, function(value)
    ProfitDB.masterChef = value > 0 and value or nil
    chef:Refresh(ChefLabel())
    ns.Refresh()
  end)
  chef:SetPoint("TOPLEFT", 300 - chef.inset, y + 4)
  table.insert(refreshers, function() chef:Refresh(ChefLabel()) end)
  Step()

  Text(p, "GameFontHighlight", "Bartering ranks (Legacy)", 44)
  Help("Vendors charge 5% less per rank: counted in vendor materials and patterns. Set it to see what the perk " ..
    "would save before taking it, or to the ranks you have.")
  local function BarterLabel() return ns.BarteringRanks() == 0 and "None" or (ns.BarteringRanks() .. (ns.BarteringRanks() == 1 and " rank" or " ranks")) end
  local barter
  barter = ns.CreateDropdown(p, "ProfitOptionsBarterDropdown", 120, function()
    local choices = { { 0, "None" } }
    for rank = 1, ns.BARTERING_RANKS do table.insert(choices, { rank, rank .. (rank == 1 and " rank" or " ranks") }) end
    return choices
  end, ns.BarteringRanks, function(value)
    ProfitDB.bartering = value > 0 and value or nil
    barter:Refresh(BarterLabel())
    ns.Refresh()
  end)
  barter:SetPoint("TOPLEFT", 300 - barter.inset, y + 4)
  table.insert(refreshers, function() barter:Refresh(BarterLabel()) end)
  Step()

  -- What ns.Owned counts, three checkboxes in a row.
  Section("Shopping list: leave out the materials you hold", "all characters")
  local top = y
  for i, held in ipairs({ { "countBags", "In bags" }, { "countBank", "In the bank" }, { "countAlts", "On other characters" } }) do
    y, col = top, (i - 1) * 190
    Check(held[2], nil, function() return ProfitDB[held[1]] ~= false end, function(on)
      if on then ProfitDB[held[1]] = nil else ProfitDB[held[1]] = false end
      ns.Refresh()
    end)
  end
  col = 0
  y = y - 12

  Section("Tooltips", "all characters")
  Check("Craft cost and disenchant value in item tooltips", "Hold Shift for each disenchant material with its chance and price.",
    function() return ProfitDB.tooltip ~= false end, function(on)
      if on ~= (ProfitDB.tooltip ~= false) then ns.ToggleTooltip(true) end
    end)
  y = y - 12

  Section("Window", "")
  Check("Minimap button", "On all your characters.", ns.MinimapButtonShown, function(on)
    if on ~= ns.MinimapButtonShown() then ns.ToggleMinimapButton(true) end
  end)
  y = y - 8

  -- Other addons, in a column on the right: each can be switched off while installed (ns.Uses).
  local bottom = y
  y, col = -66, 600
  Section("Other addons", "all characters")
  Text(p, "GameFontDisableSmall", "All optional: without one, Profit leaves out what it adds.", 16):SetWidth(220)
  y = y - 30
  for _, integration in ipairs(ns.Integrations) do
    local key = integration.key
    local _, label = Check(integration.name, integration.features, function()
      if not ns.Installed(key) then return nil end
      return not ns.SwitchedOff(key)
    end, function(on)
      ProfitDB.off = ProfitDB.off or {}
      ProfitDB.off[key] = not on or nil
      ns.IntegrationChanged()
    end)
    table.insert(refreshers, function()
      label:SetText(integration.name .. (ns.Installed(key) and "" or " |cff808080(not installed)|r"))
    end)
  end
  y, col = bottom, 0

  local x = 18
  for _, b in ipairs({ { "What's new", "changelog" }, { "Export recordings", "export" }, { "Debug info", "debug" } }) do
    local button = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", x, y)
    button:SetText(b[1])
    button:SetScript("OnClick", function() SlashCmdList.PROFIT(b[2]) end)
    x = x + 146
  end
  window:SetHeight(math.max(window:GetHeight(), 40 - y)) -- room for the rows, however tall their help made them

  -- Columns & details: which columns the Crafts tab shows (ns.WindowColumns, ProfitDB.hideColumns) and which parts
  -- of a recipe's details (ns.DetailParts, ProfitDB.hideDetails), all shown at first. A part of a section that's
  -- off is greyed out: it goes with its section.
  local layout = CreateFrame("Frame", nil, window)
  layout:SetAllPoints()
  layout:Hide()
  local function Heading(text, note, x, top, page)
    local s = (page or layout):CreateFontString(nil, "OVERLAY", "GameFontNormal")
    s:SetPoint("TOPLEFT", x, top)
    s:SetText(text)
    local n = (page or layout):CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    n:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -4)
    n:SetText(note)
  end
  local function Toggle(x, top, label, shown, set, parentShown, page)
    local c = CreateFrame("CheckButton", nil, page or layout, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetPoint("TOPLEFT", x, top)
    local text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", c, "RIGHT", 2, 1)
    text:SetText(label)
    c:SetScript("OnClick", function(self)
      set(self:GetChecked() and true or false)
      for _, refresh in ipairs(refreshers) do refresh() end
      ns.Refresh()
    end)
    table.insert(refreshers, function()
      local enabled = not parentShown or parentShown()
      c:SetChecked(shown())
      c:SetEnabled(enabled)
      text:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
    end)
  end
  local function Set(field, key, on)
    ProfitDB[field] = ProfitDB[field] or {}
    ProfitDB[field][key] = not on or nil
  end

  local LEFT, RIGHT, TOP, STEP = 18, 430, -40, 26
  Heading("Columns in Crafts and Disenchant", "The recipe's name always shows; a hidden column's room goes to it.", LEFT, TOP)
  local top = TOP - 40
  for _, c in ipairs(ns.WindowColumns) do
    local key = c[1]
    Toggle(LEFT, top, c[2], function() return ns.ColumnShown(key) end, function(on) Set("hideColumns", key, on) end)
    top = top - STEP
  end
  -- Disenchanting as a whole, under the columns: also Disenchant from AH and the details' Disenchant.
  top = top - 12
  Toggle(LEFT, top, "Disenchanting: the Disenchant tab, Disenchant from AH\nand the details' section", ns.ShowDisenchant,
    function(on) if on then ProfitDB.showDisenchant = nil else ProfitDB.showDisenchant = false end end)
  Heading("Recipe details", "The name and skill lines always show.", RIGHT, TOP)
  top = TOP - 40
  for _, d in ipairs(ns.DetailParts) do
    local key = d[1]
    Toggle(RIGHT, top, d[2], function() return ns.DetailShown(key) end, function(on) Set("hideDetails", key, on) end)
    top = top - STEP
    for _, part in ipairs(d[3] or {}) do
      local partKey = part[1]
      Toggle(RIGHT + 24, top, part[2], function() return ns.DetailShown(partKey) end,
        function(on) Set("hideDetails", partKey, on) end, function() return ns.DetailShown(key) end)
      top = top - STEP
    end
  end
  local showAll = CreateFrame("Button", nil, layout, "UIPanelButtonTemplate")
  showAll:SetSize(140, 22)
  showAll:SetPoint("BOTTOMLEFT", LEFT, 16)
  showAll:SetText("Show everything")
  showAll:SetScript("OnClick", function()
    ProfitDB.hideColumns, ProfitDB.hideDetails = nil, nil
    for _, refresh in ipairs(refreshers) do refresh() end
    ns.Refresh()
  end)

  -- Filters: each of the window's controls (ns.WindowControls) with its choice, set here too, and whether the window
  -- shows it (ProfitDB.hideControls). A hidden one keeps its choice; a hidden search empties.
  local filters = CreateFrame("Frame", nil, window)
  filters:SetAllPoints()
  filters:Hide()
  local ROW = 34
  for i, group in ipairs(ns.WindowControls) do
    local x = i == 1 and LEFT or RIGHT
    Heading(group[1], i == 1 and "Your choices are kept for each character." or "", x, TOP, filters)
    local rowTop = TOP - 40
    for _, c in ipairs(group[2]) do
      local key = c.key
      Toggle(x, rowTop, c.label, function() return ns.ControlShown(key) end, function(on)
        ProfitDB.hideControls = ProfitDB.hideControls or {}
        ProfitDB.hideControls[key] = not on -- false, not nil: some start hidden (ns.ControlShown)
      end, nil, filters)
      local wx = x + 200
      if c.kind == "dropdown" or c.kind == "batch" then
        local d = ns.CreateDropdown(filters, "ProfitOptionsControl_" .. key, c.kind == "batch" and 130 or 170, c.choices,
          function() return ns.ControlGet(key) end, function(value) ns.ControlSet(key, value) end)
        d:SetPoint("LEFT", filters, "TOPLEFT", wx - d.inset, rowTop - 12)
        if c.tip then
          d:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(c.tip, nil, nil, nil, nil, true)
            GameTooltip:Show()
          end)
          d:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        table.insert(refreshers, function() d:Refresh(ns.ControlText(key)) end)
        wx = wx + 130 - 2 * d.inset + 14
      elseif c.kind == "check" then
        local box = CreateFrame("CheckButton", nil, filters, "UICheckButtonTemplate")
        box:SetSize(24, 24)
        box:SetPoint("LEFT", filters, "TOPLEFT", wx, rowTop - 12)
        box:SetScript("OnClick", function(self) ns.ControlSet(key, self:GetChecked() and true or false) end)
        table.insert(refreshers, function() box:SetChecked(ns.ControlGet(key) and true or false) end)
      end
      if c.kind == "box" or c.kind == "batch" then
        local edit = CreateFrame("EditBox", nil, filters, "InputBoxTemplate")
        edit:SetSize(c.kind == "batch" and 50 or 60, 20)
        edit:SetPoint("LEFT", filters, "TOPLEFT", wx + 6, rowTop - 12)
        edit:SetAutoFocus(false)
        edit:SetMaxLetters(7)
        edit:SetScript("OnEnterPressed", edit.ClearFocus)
        edit:SetScript("OnEscapePressed", edit.ClearFocus)
        edit:SetScript("OnEditFocusLost", function(self) ns.ControlSetBox(key, self:GetText()) end)
        table.insert(refreshers, function() if not edit:HasFocus() then edit:SetText(ns.ControlBoxText(key)) end end)
      end
      rowTop = rowTop - ROW
    end
  end
  local showControls = CreateFrame("Button", nil, filters, "UIPanelButtonTemplate")
  showControls:SetSize(140, 22)
  showControls:SetPoint("BOTTOMLEFT", LEFT, 16)
  showControls:SetText("Show them all")
  showControls:SetScript("OnClick", function()
    ProfitDB.hideControls = {}
    for _, group in ipairs(ns.WindowControls) do
      for _, c in ipairs(group[2]) do ProfitDB.hideControls[c.key] = false end
    end
    for _, refresh in ipairs(refreshers) do refresh() end
    ns.Refresh()
  end)

  -- The tabs, as the Profit window's: PanelTabButtonTemplate where the client has it, else the Classic one.
  local template = C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("PanelTabButtonTemplate")
    and "PanelTabButtonTemplate" or "CharacterFrameTabButtonTemplate"
  local pages, tabs = { p, layout, filters }, {}
  for i, name in ipairs({ "General", "Columns & details", "Filters" }) do
    local ok, tab = pcall(CreateFrame, "Button", "ProfitOptionsPanelTab" .. i, window, template)
    if not ok then break end
    tab:SetID(i)
    tab:SetText(name)
    if i == 1 then
      tab:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 11, 2)
    else
      tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", template == "PanelTabButtonTemplate" and 3 or -15, 0)
    end
    if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, tab, 0) end
    tab:SetScript("OnClick", function()
      for k, page in ipairs(pages) do page:SetShown(k == i) end
      if PanelTemplates_SetTab then PanelTemplates_SetTab(window, i) end
    end)
    tabs[i] = tab
  end
  if #tabs == 3 and PanelTemplates_SetNumTabs then
    PanelTemplates_SetNumTabs(window, 3)
    PanelTemplates_SetTab(window, 1)
  end

  window:SetScript("OnShow", function() for _, refresh in ipairs(refreshers) do refresh() end end)
  panel = window
  RegisterLink()
end

-- The window's controls changed: the Filters page shows their choices.
function ns.RefreshOptions()
  if panel and panel:IsShown() then for _, refresh in ipairs(refreshers) do refresh() end end
end

function ns.OpenOptions()
  if panel then panel:Show() end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", Create)
