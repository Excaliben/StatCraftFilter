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
  SEP_ANY          = " or ",
  SEP_ALL          = " and ",
  BTN_TOGGLE_TIP   = "Stat Craft Filter: show / hide the panel",
  OPT_SECTION_DISPLAY = "Display",
  OPT_AUTOSHOW     = "Open the panel automatically with the profession window",
  OPT_BUTTON       = "Show an \"SCF\" button on the profession window",
  OPT_HINT_SLASH   = "/scf shows or hides the panel at any time. /scf options opens this page.",
  OPT_SECTION_MODE = "Filter mode",
  OPT_MODE_ANY     = "At least one of the checked stats (OR)",
  OPT_MODE_ALL     = "All checked stats (AND)",
  OPT_REMEMBER     = "Remember the filter of each profession (kept after /reload)",
  OPT_SECTION_PROF = "Professions",
  OPT_PROF_HINT    = "The panel is shown and the list filtered only for checked professions.",
  OPT_PROF_NONE    = "No profession found: open the profession window once.",
  OPTIONS_COMBAT   = "Stat Craft Filter: options are not available in combat.",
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
  SEP_ANY          = " ou ",
  SEP_ALL          = " et ",
  BTN_TOGGLE_TIP   = "Stat Craft Filter : afficher / masquer le panneau",
  OPT_SECTION_DISPLAY = "Affichage",
  OPT_AUTOSHOW     = "Ouvrir le panneau automatiquement avec la fenêtre de métiers",
  OPT_BUTTON       = "Afficher un bouton « SCF » sur la fenêtre de métiers",
  OPT_HINT_SLASH   = "/scf affiche ou masque le panneau à tout moment. /scf options ouvre cette page.",
  OPT_SECTION_MODE = "Mode de filtre",
  OPT_MODE_ANY     = "Au moins une des stats cochées (OU)",
  OPT_MODE_ALL     = "Toutes les stats cochées (ET)",
  OPT_REMEMBER     = "Mémoriser le filtre de chaque métier (conservé après /reload)",
  OPT_SECTION_PROF = "Métiers",
  OPT_PROF_HINT    = "Le panneau s'affiche et la liste est filtrée uniquement pour les métiers cochés.",
  OPT_PROF_NONE    = "Aucun métier trouvé : ouvre une fois la fenêtre de métiers.",
  OPTIONS_COMBAT   = "Stat Craft Filter : options indisponibles en combat.",
}

local L = (GetLocale() == "frFR") and frFR or enUS
-- cle absente : on retombe sur l'anglais, puis sur la cle elle-meme (jamais de nil affiche)
setmetatable(L, { __index = function(_, k) return enUS[k] or k end })
ns.L = L
