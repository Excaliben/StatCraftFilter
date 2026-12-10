-- Stat Craft Filter : donnees partagees, lecture des stats d'objets et des recettes.
local ADDON, ns = ...

ns.STATS = {
  "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
  "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT",
}

ns.selected = {}          -- [cle de stat] = true si cochee (pas encore forcement appliquee)
ns.active = {}            -- [cle de stat] = true si appliquee par "Valider" : c'est le filtre reel
-- compteurs pour /scf debug
ns.debugStats = { hookCalls = 0, removed = 0, lastError = "aucune" }

-- Enregistre une erreur pour /scf debug (jamais d'erreur silencieuse non tracee)
function ns.RecordError(err)
  ns.debugStats.lastError = tostring(err)
end

function ns.GetStats(itemID)
  local s = "item:" .. itemID
  if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(s) end
  return GetItemStats and GetItemStats(s)
end

function ns.GetOutputItemID(recipeID)
  local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
  if ok and schem and schem.outputItemID then return schem.outputItemID end
  if C_TradeSkillUI.GetRecipeItemLink then
    local link = C_TradeSkillUI.GetRecipeItemLink(recipeID)
    if link then return tonumber(link:match("item:(%d+)")) end
  end
end

function ns.AnySelected()
  for _, k in ipairs(ns.STATS) do if ns.selected[k] then return true end end
  return false
end

function ns.AnyActive()
  for _, k in ipairs(ns.STATS) do if ns.active[k] then return true end end
  return false
end

-- noms localises des stats du filtre applique, separes par des virgules ("" si aucun)
function ns.ActiveNames()
  local t = {}
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] then t[#t + 1] = _G[k] or k end
  end
  return table.concat(t, ", ")
end

-- vrai si les cases cochees different du filtre applique
function ns.IsPending()
  for _, k in ipairs(ns.STATS) do
    if (ns.selected[k] and true or false) ~= (ns.active[k] and true or false) then return true end
  end
  return false
end

-- "Valider" : le filtre applique devient la selection cochee
function ns.ApplySelection()
  wipe(ns.active)
  for _, k in ipairs(ns.STATS) do
    if ns.selected[k] then ns.active[k] = true end
  end
end

-- "Reinitialiser" : plus rien de coche ni d'applique
function ns.ClearSelection()
  wipe(ns.selected)
  wipe(ns.active)
end

function ns.RequestItem(itemID)
  if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
end

-- ---------------------------------------------------------------------------
-- Consommables (cuisine, alchimie...) : pas de stats d'objet, le bonus est dans
-- le texte "Utiliser : ..." du tooltip. Lecture via C_TooltipInfo, mise en cache.
-- ---------------------------------------------------------------------------

-- index de la stat pour SPELL_STATn_NAME (1 Force, 2 Agilite, 3 Endurance, 4 Intelligence, 5 Esprit)
local SPELL_STAT_INDEX = {
  ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_AGILITY_SHORT = 2, ITEM_MOD_STAMINA_SHORT = 3,
  ITEM_MOD_INTELLECT_SHORT = 4, ITEM_MOD_SPIRIT_SHORT = 5,
}

local statWords            -- [cle] = { mots en minuscules }, construit au premier usage
local function GetStatWords()
  if statWords then return statWords end
  statWords = {}
  for _, k in ipairs(ns.STATS) do
    local list, seen = {}, {}
    local function add(w)
      if type(w) == "string" and w ~= "" then
        w = w:lower()
        if not seen[w] then seen[w] = true; list[#list + 1] = w end
      end
    end
    add(_G[k])
    add(_G["SPELL_STAT" .. SPELL_STAT_INDEX[k] .. "_NAME"])
    statWords[k] = list
  end
  return statWords
end

-- vrai si l'octet est une lettre (ASCII ou debut/suite de caractere UTF-8 accentue)
local function IsLetterByte(b)
  return b and (b >= 128 or (b >= 65 and b <= 90) or (b >= 97 and b <= 122))
end

-- Cherche le mot entier dans le texte (deja en minuscules) ; renvoie sa position ou nil.
-- Evite par exemple de trouver "esprit" dans "espritueux".
local function FindWord(text, word)
  local init = 1
  while true do
    local s, e = text:find(word, init, true)
    if not s then return nil end
    if not IsLetterByte(text:byte(s - 1)) and not IsLetterByte(text:byte(e + 1)) then return s, e end
    init = e + 1
  end
end

-- Valeur associee a la stat : dernier nombre juste avant ("gagnerez 12 points d'Endurance"),
-- sinon premier nombre juste apres ("augmente l'Endurance de 12"). 0 = valeur inconnue.
local function ValueNear(text, s, e)
  local before = text:sub(math.max(1, s - 30), s - 1)
  local last
  for n in before:gmatch("(%d+)") do last = n end
  if last then return tonumber(last) end
  local after = text:sub(e + 1, e + 20)
  local n = after:match("(%d+)")
  return n and tonumber(n) or 0
end

-- cache[itemID] = { stats = {[cle] = valeur}, text = "texte Utiliser" } ; false = rien a lire
ns.tooltipCache = {}

-- Renvoie stats (table, eventuellement vide), donneesManquantes
function ns.GetConsumableStats(itemID)
  local cached = ns.tooltipCache[itemID]
  if cached ~= nil then return cached and cached.stats or nil, false end
  if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return nil, false end
  if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
    ns.RequestItem(itemID)
    return nil, true
  end
  local data = C_TooltipInfo.GetItemByID(itemID)
  if not data or not data.lines or #data.lines == 0 then
    ns.RequestItem(itemID)
    return nil, true
  end
  local trigger = (ITEM_SPELL_TRIGGER_ONUSE or "Use:"):lower()
  local useText = {}
  for _, line in ipairs(data.lines) do
    local t = line.leftText
    if type(t) == "string" and t:lower():find(trigger, 1, true) then useText[#useText + 1] = t end
  end
  if #useText == 0 then
    ns.tooltipCache[itemID] = false
    return nil, false
  end
  local text = table.concat(useText, " ")
  local low = text:lower()
  local stats = {}
  for k, words in pairs(GetStatWords()) do
    for _, w in ipairs(words) do
      local s, e = FindWord(low, w)
      if s then stats[k] = ValueNear(low, s, e); break end
    end
  end
  ns.tooltipCache[itemID] = { stats = stats, text = text }
  return stats, false
end

-- Stats d'un objet cree : d'abord les stats d'equipement, sinon le texte "Utiliser :".
-- Renvoie stats ([cle] = valeur, 0 = valeur inconnue) ou nil, donneesManquantes
function ns.GetAllStats(itemID)
  local stats = ns.GetStats(itemID)
  if not stats then
    -- objet charge mais sans stats d'equipement (certains clients renvoient nil) : on lira le tooltip
    if C_Item and C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID) then
      stats = {}
    else
      ns.RequestItem(itemID)
      return nil, true
    end
  end
  local gear, any = {}, false
  for _, k in ipairs(ns.STATS) do
    if stats[k] and stats[k] > 0 then gear[k] = stats[k]; any = true end
  end
  if any then return gear, false end
  return ns.GetConsumableStats(itemID)
end

-- Texte affiche : "+12 Endurance, Esprit" (valeur omise si inconnue)
function ns.StatText(stats)
  local parts = {}
  for _, k in ipairs(ns.STATS) do
    local v = stats[k]
    if v then
      if v > 0 then parts[#parts + 1] = "+" .. v .. " " .. (_G[k] or k)
      else parts[#parts + 1] = _G[k] or k end
    end
  end
  return table.concat(parts, ", ")
end

-- vrai si les stats contiennent une stat du filtre applique
function ns.StatsMatchActive(stats)
  for _, k in ipairs(ns.STATS) do
    -- presence de la cle suffit : 0 veut dire "stat trouvee dans le texte, valeur inconnue"
    if ns.active[k] and stats[k] ~= nil then return true end
  end
  return false
end

-- renvoie matche, donneesManquantes
function ns.RecipeMatches(recipeID)
  local itemID = ns.GetOutputItemID(recipeID)
  if not itemID then return false, false end
  local stats, missing = ns.GetAllStats(itemID)
  if not stats then return false, missing end
  return ns.StatsMatchActive(stats), false
end

-- Cadres de Blizzard (nil si absents)
function ns.GetRecipeList()
  return ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
end

function ns.GetRecipeScrollBox()
  local rl = ns.GetRecipeList()
  return rl and rl.ScrollBox
end
