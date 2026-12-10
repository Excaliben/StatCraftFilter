-- Stat Craft Filter : textes visibles (frFR + enUS). Anglais par defaut, francais si client frFR.
local ADDON, ns = ...

local enUS = {
  HINT_PICK_STAT   = "Check stats, then click Apply.",
  RECIPES_COUNT    = "%d recipe(s)",
  LOADING          = " (loading...)",
  BTN_APPLY        = "Apply",
  BTN_RESET        = "Reset",
  STATUS_ACTIVE    = "Active filter: %s",
  STATUS_NONE      = "No filter",
  STATUS_PENDING   = "Changes not applied",
  DEBUG_TITLE      = "Stat Craft Filter - Ctrl+A then Ctrl+C",
}

local frFR = {
  HINT_PICK_STAT   = "Coche des stats puis clique sur Valider.",
  RECIPES_COUNT    = "%d recette(s)",
  LOADING          = " (chargement...)",
  BTN_APPLY        = "Valider",
  BTN_RESET        = "Réinitialiser",
  STATUS_ACTIVE    = "Filtre actif : %s",
  STATUS_NONE      = "Aucun filtre",
  STATUS_PENDING   = "Modifications non validées",
  DEBUG_TITLE      = "Stat Craft Filter - Ctrl+A puis Ctrl+C",
}

local L = (GetLocale() == "frFR") and frFR or enUS
-- cle absente : on retombe sur l'anglais, puis sur la cle elle-meme (jamais de nil affiche)
setmetatable(L, { __index = function(_, k) return enUS[k] or k end })
ns.L = L
