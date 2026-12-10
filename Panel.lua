-- Stat Craft Filter : panneau a droite de la fenetre de metiers (cases de stats + liste de resultats).
local ADDON, ns = ...
local L = ns.L

local ROW_H = 22
local results, rows = {}, {}
local retries = 0
local f, scroll, content, hint, status, pendingText
local checks = {}          -- [cle de stat] = case a cocher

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
  if not ns.AnyActive() then
    hint:SetText(L.HINT_PICK_STAT)
    UpdateList(); return
  end
  local missing = false
  for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local info = C_TradeSkillUI.GetRecipeInfo(id)
    if info and info.learned then
      local itemID = ns.GetOutputItemID(id)
      if itemID then
        local stats = ns.GetStats(itemID)
        if stats then
          local parts, match = {}, false
          for _, k in ipairs(ns.STATS) do
            local v = stats[k]
            if v and v > 0 then
              parts[#parts + 1] = "+" .. v .. " " .. (_G[k] or k)
              if ns.active[k] then match = true end
            end
          end
          if match then
            results[#results + 1] = { id = id, itemID = itemID, name = info.name,
              icon = info.icon, statText = table.concat(parts, ", ") }
          end
        else
          missing = true
          ns.RequestItem(itemID)
        end
      end
    end
  end
  table.sort(results, function(a, b) return a.name < b.name end)
  hint:SetText(L.RECIPES_COUNT:format(#results) .. (missing and L.LOADING or ""))
  UpdateList()
  if missing and retries < 6 then
    retries = retries + 1
    C_Timer.After(1, Refresh)
  end
end

-- Ligne d'etat : filtre applique + avertissement si les cases ne correspondent plus
local function UpdateStatus()
  if not status then return end
  if ns.AnyActive() then
    status:SetText(L.STATUS_ACTIVE:format(ns.ActiveNames()))
    status:SetTextColor(0.4, 1, 0.4)
  else
    status:SetText(L.STATUS_NONE)
    status:SetTextColor(0.8, 0.8, 0.8)
  end
  pendingText:SetShown(ns.IsPending())
end

-- Refresh protege : une erreur est enregistree pour /scf debug au lieu d'etre perdue
local function SafeRefresh()
  local ok, err = pcall(Refresh)
  if not ok then ns.RecordError(err) end
  local ok2, err2 = pcall(UpdateStatus)
  if not ok2 then ns.RecordError(err2) end
end

-- Valider / Reinitialiser : met a jour le filtre applique, le panneau et la liste de Blizzard
local function OnApply()
  ns.ApplySelection()
  retries = 0
  SafeRefresh()
  ns.ApplyNative()
end

local function OnReset()
  ns.ClearSelection()
  for _, cb in pairs(checks) do cb:SetChecked(false) end
  retries = 0
  SafeRefresh()
  ns.ApplyNative()
end

local function Build()
  f = CreateFrame("Frame", "StatCraftFilterFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(260, 460)
  f:SetFrameStrata("HIGH")
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f.TitleText:SetText("Stat Craft Filter")
  f:Hide()

  local y = -30
  for i, k in ipairs(ns.STATS) do
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", 12 + ((i - 1) % 2) * 120, y - math.floor((i - 1) / 2) * 26)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    fs:SetText(_G[k] or k)
    cb:SetChecked(ns.selected[k] and true or false)
    -- cocher ne filtre plus : on note la selection, seul "Valider" l'applique
    cb:SetScript("OnClick", function(self)
      ns.selected[k] = self:GetChecked() and true or nil
      local ok, err = pcall(UpdateStatus)
      if not ok then ns.RecordError(err) end
    end)
    checks[k] = cb
  end

  local apply = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  apply:SetSize(110, 22)
  apply:SetPoint("TOPLEFT", 12, -112)
  apply:SetText(L.BTN_APPLY)
  apply:SetScript("OnClick", OnApply)

  local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  reset:SetSize(110, 22)
  reset:SetPoint("LEFT", apply, "RIGHT", 8, 0)
  reset:SetText(L.BTN_RESET)
  reset:SetScript("OnClick", OnReset)

  status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  status:SetPoint("TOPLEFT", 14, -142)
  status:SetPoint("RIGHT", -14, 0)
  status:SetJustifyH("LEFT")
  status:SetWordWrap(false)

  pendingText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  pendingText:SetPoint("TOPLEFT", 14, -158)
  pendingText:SetTextColor(1, 0.6, 0.2)
  pendingText:SetText(L.STATUS_PENDING)
  pendingText:Hide()

  hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 14, -174)

  scroll = CreateFrame("ScrollFrame", "StatCraftFilterScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -190)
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

-- /scf sans argument : affiche ou masque le panneau
function ns.TogglePanel()
  if not f then Build() end
  if f:IsShown() then f:Hide() else Anchor(); f:Show(); SafeRefresh() end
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
    ns.HookNative()
    C_Timer.After(0.1, function() Anchor(); f:Show(); SafeRefresh() end)
  elseif event == "TRADE_SKILL_CLOSE" then
    if f then f:Hide() end
  elseif f and f:IsShown() and not pending then
    pending = true
    C_Timer.After(0.4, function() pending = false; SafeRefresh() end)
  end
end)
