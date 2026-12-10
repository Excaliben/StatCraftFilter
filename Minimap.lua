-- Stat Craft Filter : bouton autour de la mini-carte (deplacable). Clic gauche = options.
local ADDON, ns = ...
local L = ns.L

local ICON = "Interface\\AddOns\\StatCraftFilter\\Media\\minimap"
local btn
local dragging = false

-- Place le bouton sur le bord de la mini-carte selon l'angle sauvegarde (degres).
-- Mini-carte carree (EllesmereUI, etc.) : on suit le bord du carre au lieu d'un cercle.
local function Place()
  local angle = math.rad(tonumber(ns.Opt("minimapAngle")) or 225)
  local hw, hh = (Minimap:GetWidth() / 2) + 5, (Minimap:GetHeight() / 2) + 5
  local x, y = math.cos(angle), math.sin(angle)
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then
    local d = math.sqrt(hw * hw + hh * hh)
    x = math.max(-hw, math.min(x * d, hw))
    y = math.max(-hh, math.min(y * d, hh))
  else
    x, y = x * hw, y * hw
  end
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- Pendant le glisser : angle entre le centre de la mini-carte et le curseur
local function OnDragUpdate()
  local mx, my = Minimap:GetCenter()
  if not mx then return end
  local px, py = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  px, py = px / scale, py / scale
  local angle = math.deg(math.atan2(py - my, px - mx)) % 360
  if ns.db then ns.db.minimapAngle = angle end
  Place()
end

local function Build()
  btn = CreateFrame("Button", "StatCraftFilterMinimapButton", Minimap)
  btn:SetSize(31, 31)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(24, 24)
  bg:SetPoint("CENTER")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER")
  icon:SetTexture(ICON)
  -- icone ronde comme les autres boutons de la mini-carte
  local mask = btn:CreateMaskTexture()
  mask:SetAllPoints(icon)
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  icon:AddMaskTexture(mask)

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetSize(50, 50)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  btn:RegisterForClicks("LeftButtonUp")
  btn:RegisterForDrag("LeftButton")
  btn:SetScript("OnDragStart", function(self)
    dragging = true
    self:SetScript("OnUpdate", OnDragUpdate)
  end)
  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    -- le clic qui suit la fin du glisser ne doit pas ouvrir les options
    C_Timer.After(0, function() dragging = false end)
  end)
  -- bouton masque en plein glisser : on arrete de suivre le curseur
  btn:SetScript("OnHide", function(self)
    self:SetScript("OnUpdate", nil)
    dragging = false
  end)
  btn:SetScript("OnClick", function()
    if dragging then return end
    ns.OpenOptions()
  end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Stat Craft Filter")
    GameTooltip:AddLine(L.MINIMAP_TIP_LEFT, 1, 1, 1)
    GameTooltip:AddLine(L.MINIMAP_TIP_DRAG, 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", GameTooltip_Hide)
end

-- Cree / place / masque le bouton selon l'option (appele aussi par Options.lua)
function ns.UpdateMinimapButton()
  if not Minimap then return end
  if not btn then
    if not ns.Opt("showMinimap") then return end
    Build()
  end
  Place()
  btn:SetShown(ns.Opt("showMinimap") and true or false)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  local ok, err = pcall(ns.UpdateMinimapButton)
  if not ok then ns.RecordError(err) end
end)
