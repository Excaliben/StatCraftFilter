-- Stat Craft Filter : donnees partagees, lecture des stats d'objets et des recettes.
local ADDON, ns = ...

ns.STATS = {
  "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
  "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT",
  -- bonus de combat : offensifs puis defensifs puis "puissances" (libelles longs, seuls sur leur ligne au panneau)
  "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_HIT_RATING_SHORT",
  "RESISTANCE0_NAME", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "SCF_RESISTANCES",
  "ITEM_MOD_ATTACK_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
}
ns.PRIMARY_COUNT = 5      -- les 5 premieres de ns.STATS : stats principales

-- autres cles de GetItemStats comptees pour la meme stat (variantes melee/distance/sorts, 6 ecoles
-- de resistance regroupees). Cles non verifiees sur Forever : /scf debug liste les cles brutes.
ns.STAT_ALIASES = {
  ITEM_MOD_CRIT_RATING_SHORT = { "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT",
    "ITEM_MOD_CRIT_SPELL_RATING_SHORT", "ITEM_MOD_SPELL_CRIT_RATING_SHORT" },
  ITEM_MOD_HIT_RATING_SHORT = { "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT",
    "ITEM_MOD_HIT_SPELL_RATING_SHORT", "ITEM_MOD_SPELL_HIT_RATING_SHORT" },
  ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = { "ITEM_MOD_DEFENSE_SKILL_SHORT" },
  ITEM_MOD_ATTACK_POWER_SHORT = { "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "ITEM_MOD_MELEE_ATTACK_POWER_SHORT" },
  -- "degats et soins des sorts" (puissance des sorts) compte pour les deux
  ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = { "ITEM_MOD_SPELL_DAMAGE_DONE", "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_POWER" },
  ITEM_MOD_SPELL_HEALING_DONE_SHORT = { "ITEM_MOD_SPELL_HEALING_DONE", "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_POWER" },
  SCF_RESISTANCES = { "RESISTANCE1_NAME", "RESISTANCE2_NAME", "RESISTANCE3_NAME",
    "RESISTANCE4_NAME", "RESISTANCE5_NAME", "RESISTANCE6_NAME" },
}

-- Libelle affiche : texte de l'addon pour les secondaires (les globales du client moderne disent
-- "Score de coup critique", faux en Classic), sinon la globale du jeu
function ns.StatLabel(k)
  local l = rawget(ns.L, "STAT_" .. k)
  return l or _G[k] or k
end

ns.selected = {}          -- [cle de stat] = true si cochee (pas encore forcement appliquee)
ns.active = {}            -- [cle de stat] = true si appliquee par "Valider" : c'est le filtre reel
-- compteurs pour /scf debug
ns.debugStats = { hookCalls = 0, removed = 0, lastError = "aucune" }

-- Enregistre une erreur pour /scf debug (jamais d'erreur silencieuse non tracee)
function ns.RecordError(err)
  ns.debugStats.lastError = tostring(err)
end

-- item : itemID, ou lien complet (objet a suffixe de l'hotel des ventes)
function ns.GetStats(item)
  local s = type(item) == "number" and "item:" .. item or item
  if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(s) end
  return GetItemStats and GetItemStats(s)
end

-- objet produit par la recette : fixe, mis en cache (le panneau parcourt tout le metier a chaque mise a jour)
local outputCache = {}
function ns.GetOutputItemID(recipeID)
  if outputCache[recipeID] then return outputCache[recipeID] end
  local id
  local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
  if ok and schem and schem.outputItemID then
    id = schem.outputItemID
  elseif C_TradeSkillUI.GetRecipeItemLink then
    local link = C_TradeSkillUI.GetRecipeItemLink(recipeID)
    if link then id = tonumber(link:match("item:(%d+)")) end
  end
  outputCache[recipeID] = id
  return id
end

function ns.AnySelected()
  for _, k in ipairs(ns.STATS) do if ns.selected[k] then return true end end
  return false
end

function ns.AnyActive()
  for _, k in ipairs(ns.STATS) do if ns.active[k] then return true end end
  return false
end

-- vrai si le mode de filtre est "toutes les stats" (ET) ; ns.Opt est defini dans Options.lua
function ns.MatchAll()
  return ns.Opt and ns.Opt("matchMode") == "all" or false
end

-- noms localises des stats du filtre applique, relies par "ou" / "et" selon le mode ("" si aucun)
function ns.ActiveNames()
  local t = {}
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] then t[#t + 1] = ns.StatLabel(k) end
  end
  return table.concat(t, ns.MatchAll() and ns.L.SEP_ALL or ns.L.SEP_ANY)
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
  for i, k in ipairs(ns.STATS) do
    local list, seen = {}, {}
    local function add(w)
      if type(w) == "string" and w ~= "" then
        w = w:lower()
        if not seen[w] then seen[w] = true; list[#list + 1] = w end
      end
    end
    if i <= ns.PRIMARY_COUNT then
      add(_G[k])
      add(_G["SPELL_STAT" .. SPELL_STAT_INDEX[k] .. "_NAME"])
    else
      -- secondaires : mots du fichier de locale (WORDS_<cle>, separes par "|")
      local w = rawget(ns.L, "WORDS_" .. k)
      if type(w) == "string" then for word in w:gmatch("[^|]+") do add(word) end end
    end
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

-- Minuscules + apostrophes/espaces typographiques ramenees en ASCII. Le jeu ecrit "d'endurance"
-- avec l'apostrophe typographique, dont les octets (>= 128) passaient pour des lettres (bug v0.5.0 :
-- seule la Force, "de Force", etait trouvee).
local function Normalize(text)
  local t = text:lower()
  t = t:gsub("\226\128\153", "'")   -- apostrophe typographique droite
  t = t:gsub("\226\128\152", "'")   -- apostrophe typographique gauche
  t = t:gsub("\194\160", " ")   -- espace insecable
  t = t:gsub("\226\128\175", " ")   -- espace fine insecable
  return t
end

-- Stats citees dans un texte : [cle] = valeur (0 si withValue est faux ou valeur introuvable).
-- primaryOnly : seulement les 5 stats principales (titres de categorie : "Armure" y est trop courant)
function ns.FindStatsInText(text, withValue, primaryOnly)
  local low = Normalize(text)
  local stats = {}
  local words = GetStatWords()
  for i, k in ipairs(ns.STATS) do
    if primaryOnly and i > ns.PRIMARY_COUNT then break end
    for _, w in ipairs(words[k]) do
      local s, e = FindWord(low, w)
      if s then stats[k] = withValue and ValueNear(low, s, e) or 0; break end
    end
  end
  return stats
end

-- cache[itemID] = { stats = {[cle] = valeur}, text = "texte Utiliser", time = GetTime() }.
-- Un resultat negatif (pas de ligne "Utiliser :" ou aucune stat lue) expire : le texte du sort peut
-- arriver apres l'objet (bug v0.11.0 : un plat lu trop tot restait sans stat jusqu'au /reload).
ns.tooltipCache = {}
local NEG_TTL = 10   -- secondes avant de relire un tooltip sans stat

-- Renvoie stats (table, eventuellement vide), donneesManquantes
function ns.GetConsumableStats(itemID)
  local cached = ns.tooltipCache[itemID]
  if cached and ((cached.stats and next(cached.stats)) or GetTime() - cached.time < NEG_TTL) then
    return cached.stats, false
  end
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
    ns.tooltipCache[itemID] = { time = GetTime() }
    return nil, false
  end
  local text = table.concat(useText, " ")
  local stats = ns.FindStatsInText(text, true)
  ns.tooltipCache[itemID] = { stats = stats, text = text, time = GetTime() }
  return stats, false
end

-- Stats d'un objet cree : d'abord les stats d'equipement, sinon le texte "Utiliser :".
-- link (facultatif) : lien complet, pour les stats d'un suffixe.
-- Renvoie stats ([cle] = valeur, 0 = valeur inconnue) ou nil, donneesManquantes
function ns.GetAllStats(itemID, link)
  local stats = ns.GetStats(link or itemID)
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
    -- valeur = la plus forte parmi la cle et ses variantes (ex. meilleure resistance)
    local v = stats[k] or 0
    for _, a in ipairs(ns.STAT_ALIASES[k] or {}) do
      if (stats[a] or 0) > v then v = stats[a] end
    end
    if v > 0 then gear[k] = v; any = true end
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
      if v > 0 then parts[#parts + 1] = "+" .. v .. " " .. ns.StatLabel(k)
      else parts[#parts + 1] = ns.StatLabel(k) end
    end
  end
  return table.concat(parts, ", ")
end

-- vrai si les stats contiennent une stat du filtre applique (mode OU) ou toutes (mode ET)
function ns.StatsMatchActive(stats)
  -- presence de la cle suffit : 0 veut dire "stat trouvee dans le texte, valeur inconnue"
  if ns.MatchAll() then
    local any = false
    for _, k in ipairs(ns.STATS) do
      if ns.active[k] then
        if stats[k] == nil then return false end
        any = true
      end
    end
    return any
  end
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] and stats[k] ~= nil then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Titres de categorie : en Cuisine, "Nourriture modifiant l'endurance", etc.
-- On lit le nom de la categorie de la recette et de ses parents.
-- ---------------------------------------------------------------------------
local categoryCache = {}   -- [categoryID] = stats trouvees dans le nom (table, eventuellement vide)

local function CategoryOwnStats(categoryID)
  local c = categoryCache[categoryID]
  if c then return c end
  local info = C_TradeSkillUI.GetCategoryInfo and C_TradeSkillUI.GetCategoryInfo(categoryID)
  if not info then return {}, nil end           -- pas mis en cache : peut-etre pas encore charge
  c = { stats = (info.name and ns.FindStatsInText(info.name, false, true)) or {}, parent = info.parentCategoryID }
  categoryCache[categoryID] = c
  return c
end

-- stats citees par le nom de la categorie ou de l'un de ses parents (au plus 5 niveaux)
function ns.GetCategoryStats(categoryID)
  local stats = {}
  local id, depth = categoryID, 0
  while id and id ~= 0 and depth < 5 do
    local c = CategoryOwnStats(id)
    for k in pairs(c.stats or {}) do stats[k] = 0 end
    id, depth = c.parent, depth + 1
  end
  return stats
end

-- Stats d'une recette : objet cree (equipement ou "Utiliser :") + titre de categorie.
-- Renvoie stats ou nil, donneesManquantes, itemID
function ns.GetRecipeStats(recipeID, categoryID)
  if not categoryID then
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    categoryID = info and info.categoryID
  end
  local catStats = categoryID and ns.GetCategoryStats(categoryID) or {}
  local itemID = ns.GetOutputItemID(recipeID)
  local itemStats, missing
  if itemID then itemStats, missing = ns.GetAllStats(itemID) end
  local merged, any = {}, false
  for k, v in pairs(catStats) do merged[k] = v; any = true end
  -- la valeur lue sur l'objet l'emporte sur le 0 ("valeur inconnue") de la categorie
  for k, v in pairs(itemStats or {}) do
    if not merged[k] or v > 0 then merged[k] = v end
    any = true
  end
  if not any and (missing or not itemStats) then return nil, missing and true or false, itemID end
  return merged, missing and true or false, itemID
end

-- renvoie matche, donneesManquantes
function ns.RecipeMatches(recipeID, categoryID)
  local stats, missing = ns.GetRecipeStats(recipeID, categoryID)
  if not stats then return false, missing end
  if ns.StatsMatchActive(stats) then return true, false end
  return false, missing
end

-- ---------------------------------------------------------------------------
-- Metiers sans interet pour le filtre : recolte, peche, secourisme, archeologie
-- ---------------------------------------------------------------------------
local EXCLUDED_SKILLLINES = {
  [182] = true, [186] = true, [393] = true,   -- Herboristerie, Minage, Depecage
  [356] = true, [129] = true, [794] = true,   -- Peche, Secourisme, Archeologie
}

local function ExcludedEnum(p)
  local E = Enum and Enum.Profession
  if not E or p == nil then return false end
  return p == E.Herbalism or p == E.Mining or p == E.Skinning or p == E.Fishing
    or p == E.FirstAid or p == E.Archaeology
end

-- vrai si le metier ouvert doit masquer le panneau et ne pas etre filtre
function ns.IsExcludedProfession()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  if not info then return false end
  if info.isGatheringProfession then return true end
  if ExcludedEnum(info.profession) then return true end
  if EXCLUDED_SKILLLINES[info.professionID] or EXCLUDED_SKILLLINES[info.parentProfessionID] then return true end
  return false
end

function ns.IsExcludedSkillLine(id)
  return EXCLUDED_SKILLLINES[id] and true or false
end

-- Identifiant du metier ouvert (ligne de competence de base) et son nom, ou nil
function ns.CurrentProfessionKey()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  if not info then return nil end
  local id = info.professionID
  if info.parentProfessionID and info.parentProfessionID ~= 0 then id = info.parentProfessionID end
  if not id or id == 0 then return nil end
  return id, info.professionName
end

-- Cadres de Blizzard (nil si absents)
function ns.GetRecipeList()
  return ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
end

function ns.GetRecipeScrollBox()
  local rl = ns.GetRecipeList()
  return rl and rl.ScrollBox
end
