-- Stat Craft Filter : reglages sauvegardes (StatCraftFilterDB) et panneau Options > AddOns.
local ADDON, ns = ...
local L = ns.L

local DB_VERSION = 2
local DEFAULTS = {
  -- "auto" : le panneau s'ouvre comme le joueur l'a laisse ; "icon" : par l'icone seulement ; "off" : rien
  profMode = "auto",
  auctionMode = "auto",
  profClosed = false,       -- ferme par le joueur en mode "auto" : reste ferme
  auctionClosed = false,
  foldOnApply = true,       -- cases repliees apres Valider
  scale = 100,              -- taille du panneau, en %
  matchMode = "any",        -- "any" : au moins une stat cochee (OU) ; "all" : toutes (ET)
  rememberFilters = false,  -- filtre memorise par metier (et garde apres /reload)
  showMinimap = true,       -- bouton autour de la mini-carte (Minimap.lua)
  minimapAngle = 225,       -- position de ce bouton, en degres
}

-- ---------------------------------------------------------------------------
-- Base de donnees : valeurs par defaut et migration
-- ---------------------------------------------------------------------------
local MODES = { auto = true, icon = true, off = true }
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 80, 120, 10

local function FillDefaults(db)
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil then db[k] = v end
  end
  if db.matchMode ~= "any" and db.matchMode ~= "all" then db.matchMode = "any" end
  if not MODES[db.profMode] then db.profMode = "auto" end
  if not MODES[db.auctionMode] then db.auctionMode = "auto" end
  db.scale = math.max(SCALE_MIN, math.min(SCALE_MAX, tonumber(db.scale) or 100))
  if type(db.disabledProfessions) ~= "table" then db.disabledProfessions = {} end  -- [id] = true si decoche
  if type(db.knownProfessions) ~= "table" then db.knownProfessions = {} end        -- [id] = nom vu en jeu
  if type(db.filters) ~= "table" then db.filters = {} end                          -- [id ou "AH"] = { [cle] = true }
  if type(db.suffixItems) ~= "table" then db.suffixItems = {} end                  -- ["itemID:suffixe"] = bonus (Auction.lua)
end

-- Chaque changement de structure ajoute une etape ici. v0 -> v1 : creation de la base.
-- v1 -> v2 (0.14.0) : cases d'ouverture automatique remplacees par un mode par fenetre, bouton "SCF" par l'icone.
local function Migrate(db)
  local v = tonumber(db.version) or 0
  if v < 1 then v = 1 end
  if v < 2 then
    if db.autoShow == false then db.profMode = "icon" end
    if db.showAuction == false then db.auctionMode = "icon" end
    db.autoShow, db.showAuction, db.showButton = nil, nil, nil
    v = 2
  end
  db.version = math.max(v, DB_VERSION)
end

local function InitDB()
  if type(StatCraftFilterDB) ~= "table" then StatCraftFilterDB = {} end
  local db = StatCraftFilterDB
  Migrate(db)
  FillDefaults(db)
  ns.db = db
end

function ns.Version()
  return C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
end

-- Valeur d'une option (valeur par defaut tant que la base n'est pas chargee)
function ns.Opt(key)
  local db = ns.db
  if db and db[key] ~= nil then return db[key] end
  return DEFAULTS[key]
end

-- Previent le reste de l'addon (Panel.lua definit ns.OnOptionsChanged)
local function Changed(key)
  if ns.UpdateMinimapButton and (key == "showMinimap" or key == "loaded") then
    local ok, err = pcall(ns.UpdateMinimapButton)
    if not ok then ns.RecordError(err) end
  end
  if ns.OnOptionsChanged then
    local ok, err = pcall(ns.OnOptionsChanged, key)
    if not ok then ns.RecordError(err) end
  end
end

function ns.SetOpt(key, value)
  if ns.db then ns.db[key] = value end
  Changed(key)
end

-- ---------------------------------------------------------------------------
-- Metiers : actives / decoches, memoire des filtres
-- ---------------------------------------------------------------------------
function ns.IsProfessionEnabled(key)
  if not key or not ns.db then return true end
  return not ns.db.disabledProfessions[key]
end

-- vrai si le metier ouvert doit avoir le panneau et le filtre de la liste
function ns.IsFilteredProfession()
  if ns.Opt("profMode") == "off" then return false end
  if ns.IsExcludedProfession() then return false end
  return ns.IsProfessionEnabled(ns.CurrentProfessionKey())
end

function ns.RememberProfession(key, name)
  if ns.db and key and type(name) == "string" and name ~= "" and not ns.IsExcludedSkillLine(key) then
    ns.db.knownProfessions[key] = name
  end
end

function ns.SaveFilterFor(key)
  if not (ns.db and key) then return end
  local t = {}
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] then t[k] = true end
  end
  ns.db.filters[key] = t
end

-- remplace selection et filtre applique par ceux memorises pour ce metier (vide si rien)
function ns.LoadFilterFor(key)
  wipe(ns.selected)
  wipe(ns.active)
  local t = ns.db and key and ns.db.filters[key]
  if type(t) ~= "table" then return end
  for _, k in ipairs(ns.STATS) do
    if t[k] then ns.selected[k] = true; ns.active[k] = true end
  end
end

-- Metiers de fabrication de WoW Forever (les 6 de fabrication d'origine + Cuisine), par ligne de competence.
-- Joaillerie / Calligraphie : non confirmes dans Forever, ils n'apparaissent que si le personnage les a
-- appris ou ouverts (via GetProfessions / knownProfessions).
local CRAFT_PROFESSIONS = { 171, 164, 333, 202, 165, 197, 185 }
-- Alchimie, Forge, Enchantement, Ingenierie, Travail du cuir, Couture, Cuisine

-- Nom localise d'un metier : API du client, sinon notre table de locales
local function ProfessionName(id)
  local name = C_TradeSkillUI.GetTradeSkillDisplayName and C_TradeSkillUI.GetTradeSkillDisplayName(id)
  if type(name) == "string" and name ~= "" then return name end
  return L["PROF_" .. id]
end

-- Tous les metiers utiles : liste fixe ci-dessus + metiers du personnage + ceux deja ouverts ;
-- sans recolte/peche/secourisme/archeologie. Renvoie { {id =, name =, learned =}, ... } trie par nom.
function ns.CharacterProfessions()
  local byID, learned = {}, {}
  if GetProfessions and GetProfessionInfo then
    local function add(...)
      for i = 1, select("#", ...) do
        local index = select(i, ...)
        if index then
          local name, _, _, _, _, _, skillLine = GetProfessionInfo(index)
          if skillLine and name and not ns.IsExcludedSkillLine(skillLine) then
            byID[skillLine] = name
            learned[skillLine] = true
          end
        end
      end
    end
    add(GetProfessions())
  end
  for id, name in pairs(ns.db and ns.db.knownProfessions or {}) do
    if not byID[id] then byID[id] = name end
  end
  for _, id in ipairs(CRAFT_PROFESSIONS) do
    if not byID[id] then byID[id] = ProfessionName(id) end
  end
  local list = {}
  for id, name in pairs(byID) do list[#list + 1] = { id = id, name = name, learned = learned[id] } end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

-- ---------------------------------------------------------------------------
-- Panneau Options > AddOns (mise en page libre "canvas")
-- ---------------------------------------------------------------------------
local panel = CreateFrame("Frame")
local widgets = {}
local profChecks = {}

local function NewCheck(parent, label)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(26, 26)
  cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb.label:SetText(label)
  return cb
end

-- Une ligne "fenetre : Automatique / Icone / Desactive"
local MODE_LIST = { { "auto", 130 }, { "icon", 260 }, { "off", 440 } }
local function NewModeRow(label, key, anchor, y)
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  title:SetText(label)
  local radios = {}
  for _, m in ipairs(MODE_LIST) do
    local mode, x = m[1], m[2]
    local rb = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
    rb:SetPoint("LEFT", title, "LEFT", x, 0)
    local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", rb, "RIGHT", 4, 0)
    fs:SetText(L["OPT_MODE_" .. mode])
    rb:SetHitRectInsets(0, -fs:GetStringWidth() - 6, -3, -3)
    rb:SetScript("OnClick", function()
      ns.SetOpt(key, mode)
      for k, other in pairs(radios) do other:SetChecked(k == mode) end
    end)
    radios[mode] = rb
  end
  widgets[key] = radios
  return title
end

local function NewButton(text, width)
  local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  return b
end

local function UpdateScaleText()
  widgets.scaleText:SetText(ns.Opt("scale") .. " %")
end

local function StepScale(step)
  ns.SetOpt("scale", math.max(SCALE_MIN, math.min(SCALE_MAX, ns.Opt("scale") + step)))
  UpdateScaleText()
end

local function NewHeader(parent, text, anchor, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  fs:SetText(text)
  return fs
end

local function RefreshPanel()
  for _, key in ipairs({ "profMode", "auctionMode" }) do
    for mode, rb in pairs(widgets[key]) do rb:SetChecked(ns.Opt(key) == mode) end
  end
  widgets.fold:SetChecked(ns.Opt("foldOnApply") and true or false)
  UpdateScaleText()
  widgets.showMinimap:SetChecked(ns.Opt("showMinimap") and true or false)
  widgets.remember:SetChecked(ns.Opt("rememberFilters") and true or false)

  local list = ns.CharacterProfessions()
  for i, p in ipairs(list) do
    local cb = profChecks[i]
    if not cb then
      cb = NewCheck(panel, "")
      cb:SetPoint("TOPLEFT", widgets.profHint, "BOTTOMLEFT", ((i - 1) % 2) * 260, -6 - math.floor((i - 1) / 2) * 28)
      cb:SetScript("OnClick", function(self)
        if not ns.db or not self.profID then return end
        ns.db.disabledProfessions[self.profID] = (not self:GetChecked()) or nil
        Changed("disabledProfessions")
      end)
      profChecks[i] = cb
    end
    cb.profID = p.id
    cb.label:SetText(p.learned and (p.name .. L.OPT_PROF_LEARNED) or p.name)
    cb:SetChecked(ns.IsProfessionEnabled(p.id))
    cb:Show()
  end
  for i = #list + 1, #profChecks do profChecks[i]:Hide() end
  widgets.profNone:SetShown(#list == 0)
end

local function BuildPanel()
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Stat Craft Filter")
  local version = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 0)
  version:SetText("v" .. ns.Version())

  local h1 = NewHeader(panel, L.OPT_SECTION_DISPLAY, title, -16)
  local prof = NewModeRow(L.OPT_WINDOW_PROF, "profMode", h1, -10)
  local auction = NewModeRow(L.OPT_WINDOW_AH, "auctionMode", prof, -10)
  local modeHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  modeHint:SetPoint("TOPLEFT", auction, "BOTTOMLEFT", 0, -8)
  modeHint:SetText(L.OPT_MODE_HINT)

  local fold = NewCheck(panel, L.OPT_FOLD)
  fold:SetPoint("TOPLEFT", modeHint, "BOTTOMLEFT", -2, -6)
  fold:SetScript("OnClick", function(self) ns.SetOpt("foldOnApply", self:GetChecked() and true or false) end)
  local showMinimap = NewCheck(panel, L.OPT_MINIMAP)
  showMinimap:SetPoint("TOPLEFT", fold, "BOTTOMLEFT", 0, -2)
  showMinimap:SetScript("OnClick", function(self) ns.SetOpt("showMinimap", self:GetChecked() and true or false) end)

  local scaleLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  scaleLabel:SetPoint("TOPLEFT", showMinimap, "BOTTOMLEFT", 2, -10)
  scaleLabel:SetText(L.OPT_SCALE)
  local minus = NewButton("-", 24)
  minus:SetPoint("LEFT", scaleLabel, "RIGHT", 10, 0)
  minus:SetScript("OnClick", function() StepScale(-SCALE_STEP) end)
  local scaleText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  scaleText:SetPoint("LEFT", minus, "RIGHT", 4, 0)
  scaleText:SetWidth(50)
  local plus = NewButton("+", 24)
  plus:SetPoint("LEFT", scaleText, "RIGHT", 4, 0)
  plus:SetScript("OnClick", function() StepScale(SCALE_STEP) end)
  local resetPos = NewButton(L.OPT_RESET_POS, 220)
  resetPos:SetPoint("LEFT", plus, "RIGHT", 24, 0)
  resetPos:SetScript("OnClick", function() ns.ResetPosition() end)

  local slashHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  slashHint:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -12)
  slashHint:SetText(L.OPT_HINT_SLASH)

  -- le mode de filtre (au moins une stat / toutes) est dans le panneau de filtrage, pas ici
  local h2 = NewHeader(panel, L.OPT_SECTION_FILTER, slashHint, -16)
  local remember = NewCheck(panel, L.OPT_REMEMBER)
  remember:SetPoint("TOPLEFT", h2, "BOTTOMLEFT", -2, -4)
  remember:SetScript("OnClick", function(self) ns.SetOpt("rememberFilters", self:GetChecked() and true or false) end)

  local h3 = NewHeader(panel, L.OPT_SECTION_PROF, remember, -16)
  local profHint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  profHint:SetPoint("TOPLEFT", h3, "BOTTOMLEFT", 0, -4)
  profHint:SetText(L.OPT_PROF_HINT)
  local profNone = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  profNone:SetPoint("TOPLEFT", profHint, "BOTTOMLEFT", 0, -8)
  profNone:SetText(L.OPT_PROF_NONE)
  profNone:Hide()

  widgets.fold, widgets.showMinimap, widgets.scaleText = fold, showMinimap, scaleText
  widgets.remember = remember
  widgets.profHint, widgets.profNone = profHint, profNone
end

panel:SetScript("OnShow", function()
  local ok, err = pcall(RefreshPanel)
  if not ok then ns.RecordError(err) end
end)

local category
local function RegisterPanel()
  BuildPanel()
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, "Stat Craft Filter")
    Settings.RegisterAddOnCategory(category)
  elseif InterfaceOptions_AddCategory then
    panel.name = "Stat Craft Filter"
    InterfaceOptions_AddCategory(panel)
  else
    ns.RecordError("Options : ni Settings ni InterfaceOptions_AddCategory")
  end
end

-- /scf options
function ns.OpenOptions()
  if InCombatLockdown() then print(L.OPTIONS_COMBAT); return end
  local ok, err = pcall(function()
    if category and Settings and Settings.OpenToCategory then
      Settings.OpenToCategory(category.GetID and category:GetID() or category)
    elseif InterfaceOptionsFrame_OpenToCategory then
      InterfaceOptionsFrame_OpenToCategory(panel)
    end
  end)
  if not ok then ns.RecordError(err) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  self:UnregisterEvent("ADDON_LOADED")
  local ok, err = pcall(InitDB)
  if not ok then ns.RecordError(err) end
  local ok2, err2 = pcall(RegisterPanel)
  if not ok2 then ns.RecordError(err2) end
  Changed("loaded")
end)
