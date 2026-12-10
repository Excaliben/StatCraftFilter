-- Stat Craft Filter : panneau a droite de la fenetre de metiers, filtre les recettes par stat.
local STATS = {
  "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
  "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT",
}
local ROW_H, ROWS = 22, 14
local selected, results, rows = {}, {}, {}
local retries = 0
local f, scroll, content, hint

local function GetStats(itemID)
  local s = "item:" .. itemID
  if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(s) end
  return GetItemStats and GetItemStats(s)
end

local function GetOutputItemID(recipeID)
  local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
  if ok and schem and schem.outputItemID then return schem.outputItemID end
  if C_TradeSkillUI.GetRecipeItemLink then
    local link = C_TradeSkillUI.GetRecipeItemLink(recipeID)
    if link then return tonumber(link:match("item:(%d+)")) end
  end
end

local function UpdateList()
  content:SetHeight(math.max(#results * ROW_H, 1))
  for i = 1, math.max(#results, #rows) do
    local r = results[i]
    local row = rows[i]
    if r and not row then
      row = CreateFrame("Button", nil, content)
      row:SetSize(210, ROW_H)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(18, 18); row.icon:SetPoint("LEFT", 2, 0)
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
      row.text:SetPoint("RIGHT", -2, 0); row.text:SetJustifyH("LEFT")
      row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
      row:SetScript("OnClick", function(self)
        if C_TradeSkillUI.OpenRecipe then C_TradeSkillUI.OpenRecipe(self.recipeID) end
      end)
      row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink("item:" .. self.itemID)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", GameTooltip_Hide)
      rows[i] = row
    end
    if row then
      if r then
        row.recipeID, row.itemID = r.id, r.itemID
        row.icon:SetTexture(r.icon)
        row.text:SetText(r.name .. "  |cff88ff88" .. r.statText .. "|r")
        row:Show()
      else
        row:Hide()
      end
    end
  end
end

local function Refresh()
  if not f or not f:IsShown() then return end
  wipe(results)
  local any = false
  for _, k in ipairs(STATS) do if selected[k] then any = true end end
  if not any then
    hint:SetText("Coche une stat pour lister les recettes.")
    UpdateList(); return
  end
  local missing = false
  for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local info = C_TradeSkillUI.GetRecipeInfo(id)
    if info and info.learned then
      local itemID = GetOutputItemID(id)
      if itemID then
        local stats = GetStats(itemID)
        if stats then
          local parts, match = {}, false
          for _, k in ipairs(STATS) do
            local v = stats[k]
            if v and v > 0 then
              parts[#parts + 1] = "+" .. v .. " " .. (_G[k] or k)
              if selected[k] then match = true end
            end
          end
          if match then
            results[#results + 1] = { id = id, itemID = itemID, name = info.name,
              icon = info.icon, statText = table.concat(parts, ", ") }
          end
        else
          missing = true
          if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        end
      end
    end
  end
  table.sort(results, function(a, b) return a.name < b.name end)
  hint:SetText(#results .. " recette(s)" .. (missing and " (chargement...)" or ""))
  UpdateList()
  if missing and retries < 6 then
    retries = retries + 1
    C_Timer.After(1, Refresh)
  end
end

-- ===== Filtrage de la liste native =====
local nativeFilter = true
local nativeRetries = 0
local stats_ = { hookCalls = 0, removed = 0, lastError = "aucune" }

local function AnySelected()
  for _, k in ipairs(STATS) do if selected[k] then return true end end
  return false
end

-- renvoie matche, donneesManquantes
local function RecipeMatches(recipeID)
  local itemID = GetOutputItemID(recipeID)
  if not itemID then return false, false end
  local stats = GetStats(itemID)
  if not stats then
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    return false, true
  end
  for _, k in ipairs(STATS) do
    if selected[k] and stats[k] and stats[k] > 0 then return true, false end
  end
  return false, false
end

-- Force Blizzard a reconstruire sa liste : on change le filtre de nom puis on remet l'original
local function NudgeNative()
  local rl = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
  local txt = (rl and rl.SearchBox and rl.SearchBox.GetText and rl.SearchBox:GetText()) or ""
  pcall(C_TradeSkillUI.SetRecipeItemNameFilter, txt .. "\001")
  C_Timer.After(0, function() pcall(C_TradeSkillUI.SetRecipeItemNameFilter, txt) end)
end

local function RecipeIDOf(data)
  if type(data) ~= "table" then return nil end
  if type(data.recipeInfo) == "table" then return data.recipeInfo.recipeID end
end

local function RemoveNode(provider, node)
  if node.parent and node.parent.Remove then
    node.parent:Remove(node)
  else
    provider:Remove(node)
  end
  stats_.removed = stats_.removed + 1
end

local function HasRecipe(node)
  if RecipeIDOf(node:GetData()) then return true end
  for _, child in ipairs(node:GetNodes() or {}) do
    if HasRecipe(child) then return true end
  end
  return false
end

local function Prune(provider)
  if not nativeFilter or not AnySelected() then return end
  if not provider or not provider.EnumerateEntireRange then return end
  local toRemove, missing = {}, false
  for _, node in provider:EnumerateEntireRange() do
    local id = RecipeIDOf(node:GetData())
    if id then
      local ok, miss = RecipeMatches(id)
      if miss then missing = true end
      if not ok then toRemove[#toRemove + 1] = node end
    end
  end
  for _, n in ipairs(toRemove) do RemoveNode(provider, n) end
  -- retire les categories sans recette (elles gardent parfois des lignes d'espacement)
  local empty = {}
  for _, node in provider:EnumerateEntireRange() do
    local d = node:GetData()
    if type(d) == "table" and d.categoryInfo and not HasRecipe(node) then
      empty[#empty + 1] = node
    end
  end
  for i = #empty, 1, -1 do pcall(RemoveNode, provider, empty[i]) end
  if missing and nativeRetries < 5 then
    nativeRetries = nativeRetries + 1
    C_Timer.After(1, NudgeNative)
  end
end

local function SafePrune(provider)
  local ok, err = pcall(Prune, provider)
  if not ok then stats_.lastError = tostring(err) end
end

local hooked
local function HookNative()
  if hooked then return end
  local sb = ProfessionsFrame and ProfessionsFrame.CraftingPage
    and ProfessionsFrame.CraftingPage.RecipeList and ProfessionsFrame.CraftingPage.RecipeList.ScrollBox
  if not sb then return end
  hooked = true
  hooksecurefunc(sb, "SetDataProvider", function(_, provider)
    stats_.hookCalls = stats_.hookCalls + 1
    SafePrune(provider)
  end)
end

-- Appele quand on coche/decoche : filtre tout de suite, puis demande une reconstruction propre
local function ApplyNative()
  nativeRetries = 0
  HookNative()
  local sb = ProfessionsFrame and ProfessionsFrame.CraftingPage
    and ProfessionsFrame.CraftingPage.RecipeList and ProfessionsFrame.CraftingPage.RecipeList.ScrollBox
  if sb and sb.GetDataProvider then SafePrune(sb:GetDataProvider()) end
  NudgeNative()
end

local function Build()
  f = CreateFrame("Frame", "StatCraftFilterFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(260, 430)
  f:SetFrameStrata("HIGH")
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f.TitleText:SetText("Stat Craft Filter")
  f:Hide()

  local y = -30
  for _, k in ipairs(STATS) do
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", 12 + ((_ - 1) % 2) * 120, y - math.floor((_ - 1) / 2) * 26)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    fs:SetText(_G[k] or k)
    cb:SetScript("OnClick", function(self)
      selected[k] = self:GetChecked() and true or nil
      retries = 0
      Refresh()
      ApplyNative()
    end)
  end

  local ncb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  ncb:SetSize(24, 24)
  ncb:SetPoint("TOPLEFT", 12, -108)
  ncb:SetChecked(nativeFilter)
  local nfs = ncb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  nfs:SetPoint("LEFT", ncb, "RIGHT", 2, 0)
  nfs:SetText("Filtrer la liste de la fenetre de craft")
  ncb:SetScript("OnClick", function(self)
    nativeFilter = self:GetChecked() and true or false
    ApplyNative()
  end)

  hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 14, -140)

  scroll = CreateFrame("ScrollFrame", "StatCraftFilterScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -156)
  scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(210, 1)
  scroll:SetScrollChild(content)
end

local function Anchor()
  f:ClearAllPoints()
  if ProfessionsFrame and ProfessionsFrame:IsShown() then
    f:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 4, 0)
  elseif TradeSkillFrame and TradeSkillFrame:IsShown() then
    f:SetPoint("TOPLEFT", TradeSkillFrame, "TOPRIGHT", 4, 0)
  else
    f:SetPoint("CENTER", 300, 0)
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("TRADE_SKILL_SHOW")
ev:RegisterEvent("TRADE_SKILL_CLOSE")
ev:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local pending
ev:SetScript("OnEvent", function(_, event)
  if event == "TRADE_SKILL_SHOW" then
    if not f then Build() end
    retries = 0
    HookNative()
    C_Timer.After(0.1, function() Anchor(); f:Show(); Refresh() end)
  elseif event == "TRADE_SKILL_CLOSE" then
    if f then f:Hide() end
  elseif f and f:IsShown() and not pending then
    pending = true
    C_Timer.After(0.4, function() pending = false; Refresh() end)
  end
end)

-- /scf debug : releve de la fenetre de metiers, dans une zone copiable (Ctrl+A, Ctrl+C)
local dbg
local function ShowText(text)
  if not dbg then
    dbg = CreateFrame("Frame", "StatCraftFilterDebug", UIParent, "BasicFrameTemplateWithInset")
    dbg:SetSize(560, 420); dbg:SetPoint("CENTER"); dbg:SetFrameStrata("DIALOG")
    dbg:SetMovable(true); dbg:EnableMouse(true)
    dbg:RegisterForDrag("LeftButton")
    dbg:SetScript("OnDragStart", dbg.StartMoving)
    dbg:SetScript("OnDragStop", dbg.StopMovingOrSizing)
    dbg.TitleText:SetText("Stat Craft Filter - Ctrl+A puis Ctrl+C")
    local sf = CreateFrame("ScrollFrame", "StatCraftFilterDebugScroll", dbg, "InputScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -32); sf:SetPoint("BOTTOMRIGHT", -12, 12)
    sf.EditBox:SetFontObject("ChatFontNormal")
    sf.EditBox:SetWidth(520)
    sf.EditBox:SetMaxLetters(0)
    sf.CharCount:Hide()
    dbg.edit = sf.EditBox
    tinsert(UISpecialFrames, "StatCraftFilterDebug")
  end
  dbg:Show()
  dbg.edit:SetText(text)
  dbg.edit:SetFocus()
  dbg.edit:HighlightText()
end

local function Keys(t, label, out)
  out[#out + 1] = "== " .. label .. " =="
  if type(t) ~= "table" then out[#out + 1] = tostring(t); return end
  local list = {}
  for k, v in pairs(t) do list[#list + 1] = tostring(k) .. " : " .. type(v) end
  table.sort(list)
  for _, l in ipairs(list) do out[#out + 1] = l end
end

local function Debug()
  local out = {}
  out[#out + 1] = "Interface: " .. tostring(select(4, GetBuildInfo()))
  out[#out + 1] = "ProfessionsFrame: " .. tostring(ProfessionsFrame)
  out[#out + 1] = "TradeSkillFrame: " .. tostring(TradeSkillFrame)
  out[#out + 1] = "GetFilteredRecipeIDs: " .. tostring(C_TradeSkillUI and C_TradeSkillUI.GetFilteredRecipeIDs)
  out[#out + 1] = "OpenRecipe: " .. tostring(C_TradeSkillUI and C_TradeSkillUI.OpenRecipe)
  local pf = ProfessionsFrame
  Keys(pf, "ProfessionsFrame", out)
  local cp = pf and pf.CraftingPage
  Keys(cp, "CraftingPage", out)
  local rl = cp and cp.RecipeList
  Keys(rl, "RecipeList", out)
  Keys(rl and rl.ScrollBox, "RecipeList.ScrollBox", out)
  if rl and rl.ScrollBox and rl.ScrollBox.GetDataProvider then
    local prov = rl.ScrollBox:GetDataProvider()
    out[#out + 1] = "DataProvider: " .. tostring(prov)
    Keys(prov, "DataProvider keys", out)
    pcall(function()
      local n = 0
      for _, node in prov:EnumerateEntireRange() do
        n = n + 1
        if n > 6 then break end
        local d = node:GetData()
        Keys(d, "node " .. n .. " data", out)
        if type(d) == "table" and type(d.recipeInfo) == "table" then
          Keys(d.recipeInfo, "node " .. n .. " recipeInfo", out)
        end
      end
    end)
  end
  out[#out + 1] = "nativeFilter=" .. tostring(nativeFilter) .. " hooked=" .. tostring(hooked)
    .. " hookCalls=" .. stats_.hookCalls .. " removed=" .. stats_.removed
  out[#out + 1] = "lastError=" .. stats_.lastError
  ShowText(table.concat(out, "\n"))
end

SLASH_STATCRAFTFILTER1 = "/scf"
SLASH_STATCRAFTFILTER2 = "/statcraft"
SlashCmdList.STATCRAFTFILTER = function(msg)
  if msg and msg:lower():find("debug") then Debug(); return end
  if not f then Build() end
  if f:IsShown() then f:Hide() else Anchor(); f:Show(); Refresh() end
end
