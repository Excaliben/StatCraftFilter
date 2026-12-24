-- Stat Craft Filter : panneau a droite de la fenetre de metiers ou de l'hotel des ventes (cases de stats + resultats).
local ADDON, ns = ...
local L = ns.L

local ROW_H = 30            -- 2 lignes : nom puis stats
local PANEL_W, LIST_W = 340, 300
local MAX_ROWS = 200        -- shortcut: 200 lignes au plus a l'hotel des ventes, passer a une ScrollBox s'il en faut plus
local results, rows = {}, {}
local retries = 0
local f, box, fold, scroll, content, hint, status, pendingText, note
local folded = false        -- cases repliees : il ne reste que le resume du filtre et la liste
local openY = -300          -- position du resume quand les cases sont depliees (calculee par Build)
local context = "prof"      -- fenetre a laquelle sert le panneau : "prof" (metiers) ou "ah" (hotel des ventes)
local checks = {}          -- [cle de stat] = case a cocher
local modeAny, modeAll, modeAnyEx, modeAllEx   -- choix "au moins une stat" / "toutes les stats"

local function UpdateList()
  content:SetHeight(math.max(#results * ROW_H, 1))
  for i = 1, math.max(#results, #rows) do
    local r = results[i]
    local row = rows[i]
    if r and not row then
      row = CreateFrame("Button", nil, content)
      row:SetSize(LIST_W, ROW_H)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(24, 24); row.icon:SetPoint("LEFT", 2, 0)
      -- une ligne chacun, coupes par "..." si trop longs (le tooltip donne le detail)
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      row.text:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 4, -1)
      row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.price:SetPoint("TOPRIGHT", -2, -1)    -- TOPRIGHT/BOTTOMRIGHT : un point RIGHT centrerait le texte
      row.text:SetPoint("TOPRIGHT", row.price, "TOPLEFT", -4, 0)
      row.stats = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.stats:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 4, 1)
      row.stats:SetPoint("BOTTOMRIGHT", -2, 1)
      row.stats:SetTextColor(0.53, 1, 0.53)
      for _, t in ipairs({ row.text, row.stats }) do t:SetJustifyH("LEFT"); t:SetWordWrap(false) end
      row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
      ns.SkinRow(row)
      row:SetScript("OnClick", function(self)
        if self.link then
          if not ns.SearchAuction(self.name) then hint:SetText(L.AH_PRESS_SEARCH) end
          return
        end
        ns.lastRecipeID = self.recipeID   -- pour /scf debug
        -- selection dans la liste de Blizzard (affiche la recette a droite et fait defiler) ; repli sur OpenRecipe
        local list = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
        local info = C_TradeSkillUI.GetRecipeInfo(self.recipeID)
        if list and list.SelectRecipe and info then
          local ok, res = pcall(list.SelectRecipe, list, info, true)
          if ok and res then return end          -- res = element selectionne, nil si absent de la liste
          if not ok then ns.RecordError(res) end
        end
        if C_TradeSkillUI.OpenRecipe then C_TradeSkillUI.OpenRecipe(self.recipeID) end
      end)
      row:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(self.link or "item:" .. self.itemID)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", GameTooltip_Hide)
      rows[i] = row
    end
    if row then
      if r then
        row.recipeID, row.itemID, row.link, row.name = r.id, r.itemID, r.link, r.name
        row.icon:SetTexture(r.icon)
        row.text:SetText(r.name)
        local color = ITEM_QUALITY_COLORS[r.quality] or NORMAL_FONT_COLOR   -- rarete inconnue : couleur du texte normal
        row.text:SetTextColor(color.r, color.g, color.b)
        row.stats:SetText(r.statText)
        row.price:SetText(r.price and GetMoneyString(r.price, true) or "")
        row:Show()
      else
        row:Hide()
      end
    end
  end
end

-- score de tri = somme des valeurs des stats filtrees (0 = valeur inconnue, en fin de liste)
local function Score(stats)
  local score = 0
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] then score = score + (stats[k] or 0) end
  end
  return score
end

-- Texte sous la liste (hotel des ventes) : la liste s'arrete juste au-dessus
local function SetNote(text)
  note:SetText(text)
  scroll:SetPoint("BOTTOMRIGHT", -30, text ~= "" and note:GetStringHeight() + 16 or 10)
end

local function RefreshAuction()
  ns.EnsureAuctionScan()
  local a = ns.auction
  for _, it in ipairs(a.items) do
    if ns.StatsMatchActive(it.stats) then
      results[#results + 1] = { itemID = it.itemID, link = it.link, name = it.name, icon = it.icon, quality = it.quality,
        price = it.price, statText = ns.StatText(it.stats), score = Score(it.stats) }
    end
  end
  table.sort(results, function(x, y)
    if x.score ~= y.score then return x.score > y.score end
    if x.name ~= y.name then return x.name < y.name end
    return x.price < y.price
  end)
  local found = #results
  for i = found, MAX_ROWS + 1, -1 do results[i] = nil end
  local text
  if a.total == 0 and not a.scanning then text = L.AH_NO_SEARCH
  elseif found > MAX_ROWS then text = L.AH_COUNT_MAX:format(found, a.total, MAX_ROWS)
  else text = L.AH_COUNT:format(found, a.total) end
  hint:SetText(text .. ((a.scanning or a.retrying) and L.LOADING or ""))
  local notes = {}
  if a.unknown > 0 then notes[1] = L.AH_UNKNOWN:format(a.unknown, a.unknownNames[1] or "?") end
  if ns.AuctionHasMore() then notes[#notes + 1] = L.AH_MORE end
  SetNote(table.concat(notes, "\n"))
  UpdateList()
end

local function Refresh()
  if not f or not f:IsShown() then return end
  wipe(results)
  SetNote("")
  if not ns.AnyActive() then
    hint:SetText(L.HINT_PICK_STAT)
    UpdateList(); return
  end
  if context == "ah" then RefreshAuction(); return end
  local missing = false
  for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local info = C_TradeSkillUI.GetRecipeInfo(id)
    if info and info.learned then
      -- stats d'equipement, texte "Utiliser :" (consommables) et titre de categorie
      local stats, miss, itemID = ns.GetRecipeStats(id, info.categoryID)
      if miss then missing = true end
      if stats and ns.StatsMatchActive(stats) then
        results[#results + 1] = { id = id, itemID = itemID, name = info.name,
          icon = info.icon, statText = ns.StatText(stats), score = Score(stats),
          quality = itemID and C_Item.GetItemQualityByID(itemID) }
      end
    end
  end
  table.sort(results, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.name < b.name
  end)
  hint:SetText(L.RECIPES_COUNT:format(#results) .. (missing and L.LOADING or ""))
  UpdateList()
  if missing and retries < 6 then
    retries = retries + 1
    C_Timer.After(1, function()
      local ok, err = pcall(Refresh)
      if not ok then ns.RecordError(err) end
    end)
  end
end

-- Mode de filtre : boutons radio + exemple construit avec les stats cochees,
-- pour comprendre avant de cliquer ("Force ou Endurance : une seule suffit")
local function UpdateMode()
  if not modeAny then return end
  local all = ns.MatchAll()
  modeAny:SetChecked(not all)
  modeAll:SetChecked(all)
  local names = {}
  for _, k in ipairs(ns.STATS) do
    if ns.selected[k] then names[#names + 1] = ns.StatLabel(k) end
  end
  local example = #names < 2
  if example then names = { _G.ITEM_MOD_STRENGTH_SHORT or "Strength", _G.ITEM_MOD_STAMINA_SHORT or "Stamina" } end
  local anyText = table.concat(names, L.SEP_ANY)
  local allText = table.concat(names, L.SEP_ALL)
  if example then anyText = L.MODE_EXAMPLE:format(anyText); allText = L.MODE_EXAMPLE:format(allText) end
  modeAnyEx:SetText(L.MODE_ANY_EX:format(anyText))
  modeAllEx:SetText(L.MODE_ALL_EX:format(allText))
end

local function FilterText()
  return ns.AnyActive() and L.STATUS_ACTIVE:format(ns.ActiveNames()) or L.STATUS_NONE
end

-- Le resume, le compteur et la liste remontent sous le titre quand les cases sont repliees
local function SetFolded(value)
  folded = value and true or false
  if not fold then return end
  local y = folded and -28 or openY
  box:SetShown(not folded)
  fold.icon:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
  fold:SetPoint("TOPLEFT", 14, y)
  pendingText:SetPoint("TOPLEFT", 14, y - 18)
  hint:SetPoint("TOPLEFT", 14, y - 34)
  scroll:SetPoint("TOPLEFT", 10, y - 50)
end

-- Apres Valider ou le chargement d'un filtre ; sans filtre, les cases restent visibles
local function AutoFold()
  SetFolded(ns.Opt("foldOnApply") and ns.AnyActive())
end

-- Icone de chaque fenetre (metiers, hotel des ventes) : grise sans filtre, en couleur si un filtre est actif
local icons = {}            -- [contexte] = bouton
local function PaintIcons()
  local active = ns.AnyActive()
  for _, b in pairs(icons) do
    b.icon:SetDesaturated(not active)
    b.icon:SetAlpha(active and 1 or 0.7)
  end
end

-- Ligne d'etat : filtre applique + avertissement si les cases ne correspondent plus
local function UpdateStatus()
  UpdateMode()
  PaintIcons()
  if not status then return end
  status:SetText(FilterText())
  if ns.AnyActive() then status:SetTextColor(0.4, 1, 0.4) else status:SetTextColor(0.8, 0.8, 0.8) end
  pendingText:SetShown(ns.IsPending())
end

-- Refresh protege : une erreur est enregistree pour /scf debug au lieu d'etre perdue
local function SafeRefresh()
  local ok, err = pcall(Refresh)
  if not ok then ns.RecordError(err) end
  local ok2, err2 = pcall(UpdateStatus)
  if not ok2 then ns.RecordError(err2) end
end

-- Option "memoriser le filtre de chaque metier" : metier dont le filtre est charge
local loadedKey
-- ouvert a la main (/scf ou icone) : reste ouvert meme en mode "icone seulement"
local manualOpen = false

-- vrai si le panneau accompagne une fenetre du jeu (faux pour /scf sans fenetre ouverte)
local function HasWindow()
  return context == "ah" or (ProfessionsFrame and ProfessionsFrame:IsShown()) or false
end

-- Le joueur ouvre ou ferme le panneau : retenu pour cette fenetre, meme apres /reload
local function SetUserClosed(closed)
  manualOpen = not closed
  if ns.db and HasWindow() then ns.db[context == "ah" and "auctionClosed" or "profClosed"] = closed end
end

local function SaveCurrentFilter()
  local key = context == "ah" and "AH" or context == "prof" and loadedKey
  if key and ns.Opt("rememberFilters") then ns.SaveFilterFor(key) end
end

-- cases a cocher alignees sur ns.selected (apres chargement d'un filtre memorise)
local function SyncChecks()
  for k, cb in pairs(checks) do cb:SetChecked(ns.selected[k] and true or false) end
end

function ns.InAuction() return context == "ah" end

-- Fenetre servie par le panneau : les metiers sont prioritaires si les deux sont ouvertes (sauf desactives)
local function CurrentContext()
  if ProfessionsFrame and ProfessionsFrame:IsShown() and ns.Opt("profMode") ~= "off" then return "prof" end
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then return "ah" end
  return "prof"
end

local function Copy(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

-- Metiers et hotel des ventes ont chacun leur filtre : on range celui qu'on quitte, on reprend l'autre
local stash = {}            -- [contexte] = { selected =, active = }
local function SyncContext()
  local new = CurrentContext()
  if new == context then return end
  stash[context] = { selected = Copy(ns.selected), active = Copy(ns.active) }
  context = new
  manualOpen = false          -- l'ouverture a la main ne vaut que pour la fenetre ou elle a ete faite
  local s = stash[new]
  if s then
    wipe(ns.selected); wipe(ns.active)
    for k in pairs(s.selected) do ns.selected[k] = true end
    for k in pairs(s.active) do ns.active[k] = true end
  elseif new == "ah" and ns.Opt("rememberFilters") then
    ns.LoadFilterFor("AH")
  else
    ns.ClearSelection()
  end
  SyncChecks()
  AutoFold()
  retries = 0
  if f then f:Hide() end      -- reaffiche et reancre par UpdateVisibility
  if new == "prof" and ProfessionsFrame and ProfessionsFrame:IsShown() then ns.ApplyNative() end
end

local function SafeSyncContext()
  local ok, err = pcall(SyncContext)
  if not ok then ns.RecordError(err) end
end

-- Valider / Reinitialiser : met a jour le filtre applique, le panneau et la liste de Blizzard
local function OnApply()
  ns.ApplySelection()
  SaveCurrentFilter()
  AutoFold()
  retries = 0
  SafeRefresh()
  if context == "prof" then ns.ApplyNative() end
end

local function OnReset()
  ns.ClearSelection()
  SaveCurrentFilter()
  SyncChecks()
  retries = 0
  SafeRefresh()
  if context == "prof" then ns.ApplyNative() end
end

local SavePosition, WatchLists          -- definies plus bas, avec Anchor
local function Build()
  f = CreateFrame("Frame", "StatCraftFilterFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(PANEL_W, 618)   -- hauteur : celle de la fenetre de metiers quand elle est ouverte (Anchor)
  f:SetFrameStrata("HIGH")
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self)
    self:SetHeight(self:GetHeight())      -- ancre en haut et en bas : garder la hauteur visible en se detachant
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)
  f.TitleText:SetText("Stat Craft Filter")
  -- fermeture par le X : le panneau reste ferme pour cette fenetre jusqu'a ce que le joueur le rouvre
  if f.CloseButton then f.CloseButton:HookScript("OnClick", function() SetUserClosed(true) end) end
  if EllesmereUI then f:SetScript("OnUpdate", function(_, elapsed) WatchLists(elapsed) end) end
  f:Hide()

  -- deux groupes (principales / bonus de combat), 2 colonnes ; un libelle trop large pour une
  -- demi-colonne prend toute la ligne (mesure en jeu : marche en FR comme en EN)
  box = CreateFrame("Frame", nil, f)     -- tout ce qui se replie
  box:SetAllPoints()
  local ROW, HALF, COL_W = 24, 132, 160
  local y, col = -28, 0
  local function Header(text)
    if col == 1 then y = y - ROW; col = 0 end
    local h = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ns.SkinText(h)
    h:SetPoint("TOPLEFT", 14, y)
    h:SetText(text)
    y = y - 14
  end
  Header(L.SECTION_PRIMARY)
  for i, k in ipairs(ns.STATS) do
    if i == ns.PRIMARY_COUNT + 1 then
      if col == 1 then y = y - ROW; col = 0 end
      y = y - 4
      Header(L.SECTION_COMBAT)
    end
    local cb = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    ns.SkinText(fs, 1, 1, 1)      -- avant la mesure du libelle
    fs:SetText(ns.StatLabel(k))
    local wide = fs:GetStringWidth() > HALF
    if wide and col == 1 then y = y - ROW; col = 0 end
    cb:SetPoint("TOPLEFT", 12 + col * COL_W, y)
    if wide or col == 1 then y = y - ROW; col = 0 else col = 1 end
    cb:SetChecked(ns.selected[k] and true or false)
    -- cocher ne filtre plus : on note la selection, seul "Valider" l'applique
    cb:SetScript("OnClick", function(self)
      ns.selected[k] = self:GetChecked() and true or nil
      local ok, err = pcall(UpdateStatus)
      if not ok then ns.RecordError(err) end
    end)
    checks[k] = cb
  end
  if col == 1 then y = y - ROW end
  -- la suite etait placee pour des cases finissant a -184 : on decale d'autant et le panneau grandit
  local d = -184 - y
  f:SetHeight(618 + d)

  -- Mode de filtre : s'applique tout de suite (pas besoin de Valider), memorise dans StatCraftFilterDB
  local modeTitle = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  modeTitle:SetPoint("TOPLEFT", 14, -190 - d)
  ns.SkinText(modeTitle)
  modeTitle:SetText(L.MODE_TITLE)
  local function NewRadio(yOff, label, value)
    local rb = CreateFrame("CheckButton", nil, box, "UIRadioButtonTemplate")
    rb:SetPoint("TOPLEFT", 16, yOff)
    rb:SetHitRectInsets(0, -(PANEL_W - 50), -2, -14)   -- le texte et l'exemple sont cliquables aussi
    local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", rb, "RIGHT", 4, 0)
    fs:SetText(label)
    local ex = rb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ex:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -2)
    ex:SetWidth(PANEL_W - 50); ex:SetJustifyH("LEFT"); ex:SetWordWrap(false)
    ns.SkinText(fs); ns.SkinText(ex)
    rb:SetScript("OnClick", function()
      ns.SetOpt("matchMode", value)    -- Options.lua -> ns.OnOptionsChanged : liste et panneau mis a jour
      local ok, err = pcall(UpdateMode)
      if not ok then ns.RecordError(err) end
    end)
    return rb, ex
  end
  modeAny, modeAnyEx = NewRadio(-206 - d, L.MODE_ANY, "any")
  modeAll, modeAllEx = NewRadio(-238 - d, L.MODE_ALL, "all")

  local apply = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
  apply:SetSize(110, 22)
  apply:SetPoint("TOPLEFT", 12, -272 - d)
  apply:SetText(L.BTN_APPLY)
  apply:SetScript("OnClick", OnApply)

  local reset = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
  reset:SetSize(110, 22)
  reset:SetPoint("LEFT", apply, "RIGHT", 8, 0)
  reset:SetText(L.BTN_RESET)
  reset:SetScript("OnClick", OnReset)

  -- resume du filtre : toujours visible, un clic replie ou deplie les cases
  fold = CreateFrame("Button", nil, f)
  fold:SetSize(PANEL_W - 28, 18)
  fold.icon = fold:CreateTexture(nil, "ARTWORK")
  fold.icon:SetSize(14, 14); fold.icon:SetPoint("LEFT", 0, 0)
  fold:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  fold:SetScript("OnClick", function() SetFolded(not folded) end)
  fold:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:SetText("Stat Craft Filter")
    GameTooltip:AddLine(FilterText(), 1, 1, 1, true)     -- en entier : la ligne coupe les longs filtres
    GameTooltip:AddLine(L.FOLD_TIP, 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  fold:SetScript("OnLeave", GameTooltip_Hide)
  status = fold:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  status:SetPoint("LEFT", fold.icon, "RIGHT", 4, 0)
  status:SetPoint("RIGHT", 0, 0)
  status:SetJustifyH("LEFT")
  status:SetWordWrap(false)

  pendingText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  pendingText:SetTextColor(1, 0.6, 0.2)
  pendingText:SetText(L.STATUS_PENDING)
  pendingText:Hide()

  hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")

  scroll = CreateFrame("ScrollFrame", "StatCraftFilterScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(LIST_W, 1)
  scroll:SetScrollChild(content)

  note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  note:SetPoint("BOTTOMLEFT", 14, 10)
  note:SetWidth(PANEL_W - 28)
  note:SetJustifyH("LEFT")
  for _, t in ipairs({ status, pendingText, hint, note }) do ns.SkinText(t) end
  ns.SkinPanel({ frame = f, checks = checks, radios = { modeAny, modeAll }, buttons = { apply, reset }, fold = fold,
    bar = scroll.ScrollBar or _G.StatCraftFilterScrollScrollBar })
  f.fullHeight = f:GetHeight()
  openY = -300 - d
  f:SetScale(ns.Opt("scale") / 100)
  AutoFold()
end

-- Les onglets a icones debordent a droite de ProfessionsFrame : on se place apres eux.
-- shortcut: ne cherche que dans les enfants (2 niveaux) de ProfessionsFrame, sinon ecart fixe de 45 px.
local TAB_FALLBACK, TAB_MAX = 45, 80
local function TabsOffset(pf, fallback)
  local scale, edge = pf:GetEffectiveScale(), pf:GetRight()
  if not edge then return fallback, "repli (bord inconnu)" end
  local best, bestName
  local function scan(parent, depth)
    for _, c in ipairs({ parent:GetChildren() }) do
      if c ~= f and c:IsShown() then
        local l, r = c:GetLeft(), c:GetRight()
        if l and r then
          local k = c:GetEffectiveScale() / scale
          l, r = l * k - edge, r * k - edge
          -- un cadre qui commence pres du bord droit et depasse un peu (pas un cadre lointain)
          if l > -10 and r > 0 and r <= TAB_MAX and (not best or r > best) then
            best, bestName = r, c:GetName() or c:GetDebugName() or "?"
          end
        end
        if depth < 2 then scan(c, depth + 1) end
      end
    end
  end
  local ok, err = pcall(scan, pf, 1)
  if not ok then ns.RecordError(err); return fallback, "repli (erreur)" end
  if not best then return fallback, "repli (aucun onglet trouve)" end
  return math.ceil(best) + 4, bestName
end

-- Position choisie par le joueur, une par fenetre (en pixels d'ecran : valable a toute taille du panneau)
local function PositionKey()
  return HasWindow() and (context == "ah" and "auctionPos" or "profPos") or nil
end

-- Listes qu'EllesmereUI ouvre a droite des metiers ("Unlearned", "Most profitable") : bords gauche, droit, haut et bas
-- en pixels d'ecran, nil si aucune. Elles n'ont pas de nom : on les reconnait a leur place, au-dela des onglets.
local function SideLists()
  local pf = ProfessionsFrame
  local cp = pf and pf.CraftingPage
  if not (EllesmereUI and context == "prof" and cp and cp:IsVisible() and pf:GetRight()) then return end
  local unit = pf:GetEffectiveScale()
  local edge = pf:GetRight() * unit
  local left, right, top, bottom
  for _, c in ipairs({ cp:GetChildren() }) do
    if c ~= cp.CraftingOutputLog and not c:IsForbidden() and c:IsShown() and c:GetLeft() then
      local k = c:GetEffectiveScale()
      local l, r = c:GetLeft() * k, c:GetRight() * k
      if l >= edge and l < edge + 200 * unit and r > edge + TAB_MAX * unit then
        local t, b = c:GetTop() * k, c:GetBottom() * k
        left, right = math.min(left or l, l), math.max(right or r, r)
        top, bottom = math.max(top or t, t), math.min(bottom or b, b)
      end
    end
  end
  return left, right, top, bottom
end

-- Bord gauche du panneau (pixels) : apres les listes si elles le touchent, sinon celui demande
local listEdge              -- bord droit des listes au dernier placement (WatchLists)
local function AvoidLists(x, y, scale)
  local ok, left, right, top, bottom = pcall(SideLists)
  if not ok then ns.RecordError(left); return x end
  listEdge = right
  if right and x < right and x + PANEL_W * scale > left and y > bottom and y - f:GetHeight() * scale < top then
    f:SetClampedToScreen(true)      -- ecran trop etroit : contre le bord plutot que dehors
    ns.debugStats.anchor = ns.debugStats.anchor .. ", apres les listes d'EllesmereUI"
    return right + 4 * scale
  end
  return x
end

local function Anchor()
  listEdge = nil
  f:ClearAllPoints()
  f:SetHeight(f.fullHeight)
  local key = PositionKey()
  local pos = key and ns.db and ns.db[key]
  local scale = f:GetEffectiveScale()
  f:SetClampedToScreen(context == "ah" or pos ~= nil)
  if type(pos) == "table" and pos.x and pos.y then
    if context == "prof" then
      f:SetHeight(ProfessionsFrame:GetHeight() * ProfessionsFrame:GetEffectiveScale() / scale)
    end
    ns.debugStats.anchor = "position du joueur"
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", AvoidLists(pos.x, pos.y, scale) / scale, pos.y / scale)
  elseif context == "ah" then
    -- fenetre trop basse pour les cases + la liste : le panneau garde sa hauteur et depasse en bas
    local x, src = TabsOffset(AuctionHouseFrame, 4)
    ns.debugStats.anchor = "HV " .. x .. " px, " .. src
    f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", x * AuctionHouseFrame:GetEffectiveScale() / scale, 0)
  elseif ProfessionsFrame and ProfessionsFrame:IsShown() then
    local x, src = TabsOffset(ProfessionsFrame, TAB_FALLBACK)
    ns.debugStats.anchor = x .. " px, " .. src
    local unit, edge, top = ProfessionsFrame:GetEffectiveScale(), ProfessionsFrame:GetRight(), ProfessionsFrame:GetTop()
    x = x * unit
    if edge and top then x = AvoidLists(edge * unit + x, top * unit, scale) - edge * unit end
    x = x / scale
    f:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", x, 0)
    f:SetPoint("BOTTOMLEFT", ProfessionsFrame, "BOTTOMRIGHT", x, 0)   -- meme hauteur que la fenetre de metiers
  elseif TradeSkillFrame and TradeSkillFrame:IsShown() then
    f:SetPoint("TOPLEFT", TradeSkillFrame, "TOPRIGHT", 4, 0)
  else
    f:SetPoint("CENTER", 300, 0)
  end
end

-- Rien ne previent de l'ouverture de ces listes : on regarde 10 fois par seconde, panneau affiche seulement
local wait = 0
function WatchLists(elapsed)
  wait = wait + elapsed
  if wait < 0.1 then return end
  wait = 0
  local ok, err = pcall(function()
    local _, right = SideLists()
    if right ~= listEdge then Anchor() end
  end)
  if not ok then ns.RecordError(err) end
end

function SavePosition()
  local key, left, top = PositionKey(), f:GetLeft(), f:GetTop()
  if not (key and ns.db and left and top and f:IsShown()) then return end
  local scale = f:GetEffectiveScale()
  ns.db[key] = { x = left * scale, y = top * scale }
  Anchor()
end

-- Bouton des options : le panneau revient a droite de sa fenetre
function ns.ResetPosition()
  if ns.db then ns.db.profPos, ns.db.auctionPos = nil, nil end
  if f and f:IsShown() then Anchor() end
end

-- Le panneau n'a de sens que sur l'onglet des recettes d'un metier de fabrication
-- (pas en recolte, peche, secourisme, ni sur les onglets Specialisations / Commandes,
-- ni pour un metier decoche dans les options)
local function CanShow()
  if context == "ah" then return ns.Opt("auctionMode") ~= "off" and ns.IsAuctionBuyShown() end
  if ns.Opt("profMode") == "off" then return false end
  if not ProfessionsFrame then return TradeSkillFrame and TradeSkillFrame:IsShown() or false end
  if not ProfessionsFrame:IsShown() then return false end
  local cp = ProfessionsFrame.CraftingPage
  if cp and not cp:IsShown() then return false end
  return ns.IsFilteredProfession()
end

-- Icone dans la barre de titre de la fenetre, a gauche de ses boutons (notre propre cadre)
local function UpdateIcon(ctx, host, ref, shown)
  if not host then return end
  local b = icons[ctx]
  if not b then
    if not shown then return end
    b = CreateFrame("Button", nil, host)
    b:SetSize(20, 20)
    if ref then b:SetPoint("RIGHT", ref, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", host, "TOPRIGHT", -60, -2) end
    b:SetFrameLevel(host:GetFrameLevel() + 10)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\AddOns\\StatCraftFilter\\Media\\minimap")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, button)
      if button == "RightButton" then ns.OpenOptions() else ns.TogglePanel() end
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText("Stat Craft Filter")
      GameTooltip:AddLine(FilterText(), 1, 1, 1, true)
      GameTooltip:AddLine(L.ICON_TIP_LEFT, 0.7, 0.7, 0.7)
      GameTooltip:AddLine(L.ICON_TIP_RIGHT, 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    icons[ctx] = b
  end
  b:SetShown(shown and true or false)
end

local function UpdateIcons(can)
  local pf, ah = ProfessionsFrame, AuctionHouseFrame
  UpdateIcon("prof", pf, pf and (pf.MaximizeMinimize or pf.CloseButton), can and context == "prof")
  UpdateIcon("ah", ah, ah and ah.CloseButton, can and context == "ah")
  PaintIcons()
end

-- Affiche ou masque le panneau (et l'icone) selon la fenetre de metiers (erreurs tracees)
local function UpdateVisibility()
  if not f then return end
  SafeSyncContext()
  local ok, can = pcall(CanShow)
  if not ok then ns.RecordError(can); return end
  local okB, errB = pcall(UpdateIcons, can)
  if not okB then ns.RecordError(errB) end
  local auto
  if context == "ah" then auto = ns.Opt("auctionMode") == "auto" and not ns.Opt("auctionClosed")
  else auto = ns.Opt("profMode") == "auto" and not ns.Opt("profClosed") end
  if can and (auto or manualOpen) then
    if not f:IsShown() then Anchor(); f:Show(); SafeRefresh() end
  elseif f:IsShown() then
    f:Hide()
  end
end

-- Changement de metier : note son nom pour les options et, si l'option est active,
-- charge le filtre memorise pour ce metier
local function OnProfessionMaybeChanged()
  if context ~= "prof" then return end
  local key, name = ns.CurrentProfessionKey()
  if not key then return end
  if ns.IsExcludedProfession() then return end   -- peche, recolte... : on garde le filtre en memoire
  ns.RememberProfession(key, name)
  if not ns.Opt("rememberFilters") or key == loadedKey then return end
  loadedKey = key
  ns.LoadFilterFor(key)
  SyncChecks()
  AutoFold()
  retries = 0
  SafeRefresh()
  ns.ApplyNative()
end

local function SafeProfessionChanged()
  SafeSyncContext()
  local ok, err = pcall(OnProfessionMaybeChanged)
  if not ok then ns.RecordError(err) end
  UpdateVisibility()
end

-- Appele par Options.lua a chaque reglage modifie
function ns.OnOptionsChanged(key)
  local open = ProfessionsFrame and ProfessionsFrame:IsShown()
  if key == "rememberFilters" then
    -- on garde le filtre en cours comme filtre memorise du metier ouvert (ou de l'hotel des ventes)
    loadedKey = ns.Opt("rememberFilters") and open and ns.CurrentProfessionKey() or nil
    SaveCurrentFilter()
  end
  if key == "profMode" or key == "auctionMode" then
    -- choisir "Automatique" doit rouvrir un panneau ferme auparavant
    if ns.db then ns.db[key == "profMode" and "profClosed" or "auctionClosed"] = false end
    manualOpen = false
  end
  if not f then return end
  if key == "foldOnApply" then AutoFold() end
  if key == "scale" then
    f:SetScale(ns.Opt("scale") / 100)
    if f:IsShown() then Anchor() end
  end
  UpdateVisibility()
  if context == "ah" and key == "matchMode" then SafeRefresh() end
  if open and (key == "profMode" or key == "matchMode" or key == "disabledProfessions") then
    retries = 0
    SafeRefresh()
    ns.ApplyNative()
  end
end

-- Onglets de ProfessionsFrame : HookScript ne remplace rien (pas de taint)
local pageHooked
local function HookCraftingPage()
  if pageHooked then return end
  local cp = ProfessionsFrame and ProfessionsFrame.CraftingPage
  if not cp then return end
  pageHooked = true
  cp:HookScript("OnShow", function() C_Timer.After(0, UpdateVisibility) end)
  cp:HookScript("OnHide", function() C_Timer.After(0, UpdateVisibility) end)
end

-- /scf sans argument : affiche ou masque le panneau
function ns.TogglePanel()
  if not f then Build() end
  SafeSyncContext()
  if f:IsShown() then
    SetUserClosed(true)
    f:Hide()
  else
    -- fenetre de metiers ouverte sur un metier exclu ou decoche : pas de panneau
    local ok, can = pcall(CanShow)
    if not ok then ns.RecordError(can) end
    if HasWindow() and not (ok and can) then
      if ns.Opt(context == "ah" and "auctionMode" or "profMode") == "off" then print(L.DISABLED_HERE) end
      return
    end
    SetUserClosed(false)
    Anchor(); f:Show(); SafeRefresh()
  end
end

-- Appele par Auction.lua : onglet change, hotel des ventes ouvert (opened) ou ferme
function ns.OnAuctionVisibility(opened)
  if opened and not f then Build() end
  UpdateVisibility()
end

-- Actualisation groupee : plusieurs evenements rapproches = une seule lecture
local pending
local function RefreshSoon()
  if not (f and f:IsShown()) or pending then return end
  pending = true
  C_Timer.After(0.4, function() pending = false; SafeRefresh() end)
end

-- Appele par Auction.lua : nouveaux resultats, lecture terminee ou suffixe appris
function ns.OnAuctionChanged()
  if context == "ah" then RefreshSoon() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("TRADE_SKILL_SHOW")
ev:RegisterEvent("TRADE_SKILL_CLOSE")
ev:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
ev:SetScript("OnEvent", function(_, event)
  if event == "TRADE_SKILL_SHOW" then
    if not f then Build() end
    retries = 0
    ns.HookNative()
    HookCraftingPage()
    SafeSyncContext()         -- quitte tout de suite le filtre de l'hotel des ventes, s'il est ouvert
    C_Timer.After(0.1, SafeProfessionChanged)
  elseif event == "TRADE_SKILL_CLOSE" then
    manualOpen = false
    if f then f:Hide() end
    C_Timer.After(0, UpdateVisibility)      -- hotel des ventes encore ouvert : le panneau y revient
  elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    -- changement de metier : peut passer d'un metier de fabrication a la peche, etc.
    retries = 0
    C_Timer.After(0.1, SafeProfessionChanged)
  else
    RefreshSoon()
  end
end)
