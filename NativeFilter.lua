-- Stat Craft Filter : filtrage de la liste native de la fenetre de metiers.
-- Methode : hooksecurefunc sur ScrollBox:SetDataProvider, puis retrait des noeuds non conformes.
local ADDON, ns = ...

local nativeRetries = 0
local hooked

-- Force Blizzard a reconstruire sa liste : on change le filtre de nom puis on remet l'original
local function NudgeNative()
  local rl = ns.GetRecipeList()
  local txt = (rl and rl.SearchBox and rl.SearchBox.GetText and rl.SearchBox:GetText()) or ""
  local ok, err = pcall(C_TradeSkillUI.SetRecipeItemNameFilter, txt .. "\001")
  if not ok then ns.RecordError(err) end
  C_Timer.After(0, function()
    local ok2, err2 = pcall(C_TradeSkillUI.SetRecipeItemNameFilter, txt)
    if not ok2 then ns.RecordError(err2) end
  end)
end

local function RecipeIDOf(data)
  if type(data) ~= "table" then return nil end
  if type(data.recipeInfo) == "table" then return data.recipeInfo.recipeID end
end

local function RemoveNode(provider, node)
  -- node:Remove() ne fait rien : il faut passer par le parent (bug v0.2.0)
  if node.parent and node.parent.Remove then
    node.parent:Remove(node)
  else
    provider:Remove(node)
  end
  ns.debugStats.removed = ns.debugStats.removed + 1
end

local function HasRecipe(node)
  if RecipeIDOf(node:GetData()) then return true end
  for _, child in ipairs(node:GetNodes() or {}) do
    if HasRecipe(child) then return true end
  end
  return false
end

local function Prune(provider)
  if not ns.AnyActive() then return end
  if ns.InAuction() then return end      -- le filtre en cours est celui de l'hotel des ventes
  -- recolte, peche, secourisme, ou metier decoche dans les options : liste intacte
  if not ns.IsFilteredProfession() then return end
  if not provider or not provider.EnumerateEntireRange then return end
  local toRemove, missing = {}, false
  for _, node in provider:EnumerateEntireRange() do
    local d = node:GetData()
    local id = RecipeIDOf(d)
    if id then
      local ok, miss = ns.RecipeMatches(id, d.recipeInfo.categoryID)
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
  for i = #empty, 1, -1 do
    local ok, err = pcall(RemoveNode, provider, empty[i])
    if not ok then ns.RecordError(err) end
  end
  if missing and nativeRetries < 5 then
    nativeRetries = nativeRetries + 1
    C_Timer.After(1, NudgeNative)
  end
end

local function SafePrune(provider)
  local ok, err = pcall(Prune, provider)
  if not ok then ns.RecordError(err) end
end

function ns.HookNative()
  if hooked then return end
  local sb = ns.GetRecipeScrollBox()
  if not sb then return end
  hooked = true
  hooksecurefunc(sb, "SetDataProvider", function(_, provider)
    ns.debugStats.hookCalls = ns.debugStats.hookCalls + 1
    SafePrune(provider)
  end)
end

function ns.IsNativeHooked()
  return hooked and true or false
end

-- Appele par Valider / Reinitialiser : filtre tout de suite, puis demande une reconstruction propre
-- (sans filtre actif, Prune ne retire rien et la reconstruction remet la liste complete)
function ns.ApplyNative()
  nativeRetries = 0
  ns.HookNative()
  local sb = ns.GetRecipeScrollBox()
  if sb and sb.GetDataProvider then SafePrune(sb:GetDataProvider()) end
  NudgeNative()
end
