-- Stat Craft Filter : textes visibles (frFR + enUS). Anglais par defaut, francais si client frFR.
local ADDON, ns = ...

local enUS = {
  HINT_PICK_STAT   = "Check a stat to list recipes.",
  RECIPES_COUNT    = "%d recipe(s)",
  LOADING          = " (loading...)",
  FILTER_NATIVE    = "Filter the crafting window list",
  DEBUG_TITLE      = "Stat Craft Filter - Ctrl+A then Ctrl+C",
}

local frFR = {
  HINT_PICK_STAT   = "Coche une stat pour lister les recettes.",
  RECIPES_COUNT    = "%d recette(s)",
  LOADING          = " (chargement...)",
  FILTER_NATIVE    = "Filtrer la liste de la fenêtre de craft",
  DEBUG_TITLE      = "Stat Craft Filter - Ctrl+A puis Ctrl+C",
}

local L = (GetLocale() == "frFR") and frFR or enUS
-- cle absente : on retombe sur l'anglais, puis sur la cle elle-meme (jamais de nil affiche)
setmetatable(L, { __index = function(_, k) return enUS[k] or k end })
ns.L = L
