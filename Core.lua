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

-- renvoie matche, donneesManquantes
function ns.RecipeMatches(recipeID)
  local itemID = ns.GetOutputItemID(recipeID)
  if not itemID then return false, false end
  local stats = ns.GetStats(itemID)
  if not stats then
    ns.RequestItem(itemID)
    return false, true
  end
  for _, k in ipairs(ns.STATS) do
    if ns.active[k] and stats[k] and stats[k] > 0 then return true, false end
  end
  return false, false
end

-- Cadres de Blizzard (nil si absents)
function ns.GetRecipeList()
  return ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
end

function ns.GetRecipeScrollBox()
  local rl = ns.GetRecipeList()
  return rl and rl.ScrollBox
end
