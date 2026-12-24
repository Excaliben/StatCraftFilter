-- Stat Craft Filter : reglages sauvegardes (StatCraftFilterDB) et panneau Options > AddOns.
local ADDON, ns = ...
local L = ns.L

local DB_VERSION = 1
local DEFAULTS = {
  autoShow = true,          -- panneau ouvert automatiquement avec la fenetre de metiers
  showAuction = true,       -- panneau ouvert automatiquement a l'hotel des ventes
  showButton = true,        -- petit bouton "SCF" sur la fenetre de metiers
  matchMode = "any",        -- "any" : au moins une stat cochee (OU) ; "all" : toutes (ET)
  rememberFilters = false,  -- filtre memorise par metier (et garde apres /reload)
  showMinimap = true,       -- bouton autour de la mini-carte (Minimap.lua)
  minimapAngle = 225,       -- position de ce bouton, en degres
}

-- ---------------------------------------------------------------------------
-- Base de donnees : valeurs par defaut et migration
-- ---------------------------------------------------------------------------
local function FillDefaults(db)
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil then db[k] = v end
  end
  if db.matchMode ~= "any" and db.matchMode ~= "all" then db.matchMode = "any" end
  if type(db.disabledProfessions) ~= "table" then db.disabledProfessions = {} end  -- [id] = true si decoche
  if type(db.knownProfessions) ~= "table" then db.knownProfessions = {} end        -- [id] = nom vu en jeu
  if type(db.filters) ~= "table" then db.filters = {} end                          -- [id ou "AH"] = { [cle] = true }
  if type(db.suffixItems) ~= "table" then db.suffixItems = {} end                  -- ["itemID:suffixe"] = bonus (Auction.lua)
end

-- Chaque changement de structure ajoute une etape ici. v0 -> v1 : creation de la base.
local function Migrate(db)
  local v = tonumber(db.version) or 0
  if v < 1 then v = 1 end
  db.version = math.max(v, DB_VERSION)
end

local function InitDB()
  if type(StatCraftFilterDB) ~= "table" then StatCraftFilterDB = {} end
  local db = StatCraftFilterDB
  Migrate(db)
  FillDefaults(db)
  ns.db = db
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

local function NewHeader(parent, text, anchor, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  fs:SetText(text)
  return fs
end

local function RefreshPanel()
  widgets.autoShow:SetChecked(ns.Opt("autoShow") and true or false)
  widgets.showAuction:SetChecked(ns.Opt("showAuction") and true or false)
  widgets.showButton:SetChecked(ns.Opt("showButton") and true or false)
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

  local h1 = NewHeader(panel, L.OPT_SECTION_DISPLAY, title, -16)
  local autoShow = NewCheck(panel, L.OPT_AUTOSHOW)
  autoShow:SetPoint("TOPLEFT", h1, "BOTTOMLEFT", -2, -4)
  autoShow:SetScript("OnClick", function(self) ns.SetOpt("autoShow", self:GetChecked() and true or false) end)
  local showAuction = NewCheck(panel, L.OPT_AUCTION)
  showAuction:SetPoint("TOPLEFT", autoShow, "BOTTOMLEFT", 0, -2)
  showAuction:SetScript("OnClick", function(self) ns.SetOpt("showAuction", self:GetChecked() and true or false) end)
  local showButton = NewCheck(panel, L.OPT_BUTTON)
  showButton:SetPoint("TOPLEFT", showAuction, "BOTTOMLEFT", 0, -2)
  showButton:SetScript("OnClick", function(self) ns.SetOpt("showButton", self:GetChecked() and true or false) end)
  local showMinimap = NewCheck(panel, L.OPT_MINIMAP)
  showMinimap:SetPoint("TOPLEFT", showButton, "BOTTOMLEFT", 0, -2)
  showMinimap:SetScript("OnClick", function(self) ns.SetOpt("showMinimap", self:GetChecked() and true or false) end)
  local slashHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  slashHint:SetPoint("TOPLEFT", showMinimap, "BOTTOMLEFT", 4, -2)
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

  widgets.autoShow, widgets.showButton, widgets.showMinimap = autoShow, showButton, showMinimap
  widgets.remember, widgets.showAuction = remember, showAuction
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
