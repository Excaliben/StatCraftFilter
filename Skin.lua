-- Stat Craft Filter : habillage aux couleurs d'EllesmereUI par son API officielle (EllesmereUI/SKINNING_API.md).
-- Sans EllesmereUI, ou si le joueur y coupe l'habillage de notre addon, rien ne s'execute : style de Blizzard.
local ADDON, ns = ...

local S                     -- outils fournis par EllesmereUI, nil sinon

-- une erreur d'habillage ne doit jamais empecher le panneau de s'ouvrir
local function Safe(fn)
  return function(...)
    if not S then return end
    local ok, err = pcall(fn, ...)
    if not ok then ns.RecordError(err) end
  end
end

-- Police du joueur, meme taille ; couleur gardee si r est absent
ns.SkinText = Safe(function(fs, r, g, b) S.Font(fs, r, g, b) end)

ns.SkinRow = Safe(function(row)
  S.SquareIcon(row.icon, row)
  S.Font(row.text); S.Font(row.price); S.Font(row.stats)
  row:GetHighlightTexture():SetColorTexture(1, 1, 1, 0.08)
end)

-- S.ScrollBar ne connait que les barres recentes ; la notre est un Slider (meme traitement que les fenetres d'EllesmereUI)
local function SkinSlider(bar)
  for _, b in ipairs({ bar.ScrollUpButton, bar.ScrollDownButton }) do S.FadeRegions(b) end
  local thumb = bar:GetThumbTexture()
  thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb:SetVertexColor(1, 1, 1, 0.3)
  thumb:SetWidth(4)
end

-- p = { frame, checks, radios, buttons, fold, bar }, a la fin de Build
ns.SkinPanel = Safe(function(p)
  S.Shell(p.frame)
  if p.frame.Inset then S.Inset(p.frame.Inset) end
  S.CloseButton(p.frame.CloseButton)
  S.Font(p.frame.TitleText, 1, 1, 1)
  for _, cb in pairs(p.checks) do S.Checkbox(cb) end
  for _, b in ipairs(p.buttons) do S.Button(b); S.WhiteButtonLabel(b) end
  p.fold:GetHighlightTexture():SetColorTexture(1, 1, 1, 0.08)
  p.fold.icon:SetDesaturated(true)
  -- l'API n'a rien pour les boutons radio : cercle gris, point a la couleur du joueur
  local function Accent()
    local r, g, b = S.GetAccentColor()
    for _, rb in ipairs(p.radios) do
      rb:GetNormalTexture():SetDesaturated(true)
      rb:GetCheckedTexture():SetDesaturated(true)
      rb:GetCheckedTexture():SetVertexColor(r, g, b)
    end
  end
  Accent()
  S.OnLooksChanged(Accent)
  if p.bar then SkinSlider(p.bar) end
end)

if EllesmereUI and EllesmereUI.RegisterSkin then
  EllesmereUI.RegisterSkin(ADDON, function(api)
    -- shortcut: habillage active apres l'ouverture du panneau = visible au prochain /reload
    if StatCraftFilterFrame then return end
    S = api
    ns.debugStats.skin = "EllesmereUI, API " .. tostring(api.apiVersion)
  end)
end
