-- Stat Craft Filter : /scf debug (releve de la fenetre de metiers, zone copiable Ctrl+A, Ctrl+C)
-- et commandes slash.
local ADDON, ns = ...
local L = ns.L

local dbg
local function ShowText(text)
  if not dbg then
    dbg = CreateFrame("Frame", "StatCraftFilterDebug", UIParent, "BasicFrameTemplateWithInset")
    dbg:SetSize(560, 420); dbg:SetPoint("CENTER"); dbg:SetFrameStrata("DIALOG")
    dbg:SetMovable(true); dbg:EnableMouse(true)
    dbg:RegisterForDrag("LeftButton")
    dbg:SetScript("OnDragStart", dbg.StartMoving)
    dbg:SetScript("OnDragStop", dbg.StopMovingOrSizing)
    dbg.TitleText:SetText(L.DEBUG_TITLE)
    local sf = CreateFrame("ScrollFrame", "StatCraftFilterDebugScroll", dbg, "InputScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -32); sf:SetPoint("BOTTOMRIGHT", -12, 12)
    sf.EditBox:SetFontObject("ChatFontNormal")
    sf.EditBox:SetWidth(520)
    sf.EditBox:SetMaxLetters(0)
    sf.CharCount:Hide()
    dbg.edit = sf.EditBox
    tinsert(UISpecialFrames, "StatCraftFilterDebug")
  end
  dbg:Show()
  dbg.edit:SetText(text)
  dbg.edit:SetFocus()
  dbg.edit:HighlightText()
end

local function Keys(t, label, out)
  out[#out + 1] = "== " .. label .. " =="
  if type(t) ~= "table" then out[#out + 1] = tostring(t); return end
  local list = {}
  for k, v in pairs(t) do list[#list + 1] = tostring(k) .. " : " .. type(v) end
  table.sort(list)
  for _, l in ipairs(list) do out[#out + 1] = l end
end

local function Debug()
  local out = {}
  out[#out + 1] = "Interface: " .. tostring(select(4, GetBuildInfo()))
  out[#out + 1] = "Version: " .. ns.Version()
  out[#out + 1] = "ProfessionsFrame: " .. tostring(ProfessionsFrame)
  out[#out + 1] = "TradeSkillFrame: " .. tostring(TradeSkillFrame)
  out[#out + 1] = "GetFilteredRecipeIDs: " .. tostring(C_TradeSkillUI and C_TradeSkillUI.GetFilteredRecipeIDs)
  out[#out + 1] = "OpenRecipe: " .. tostring(C_TradeSkillUI and C_TradeSkillUI.OpenRecipe)
  local pf = ProfessionsFrame
  Keys(pf, "ProfessionsFrame", out)
  local cp = pf and pf.CraftingPage
  Keys(cp, "CraftingPage", out)
  local rl = cp and cp.RecipeList
  Keys(rl, "RecipeList", out)
  Keys(rl and rl.ScrollBox, "RecipeList.ScrollBox", out)
  if rl and rl.ScrollBox and rl.ScrollBox.GetDataProvider then
    local prov = rl.ScrollBox:GetDataProvider()
    out[#out + 1] = "DataProvider: " .. tostring(prov)
    Keys(prov, "DataProvider keys", out)
    local ok, err = pcall(function()
      local n = 0
      for _, node in prov:EnumerateEntireRange() do
        n = n + 1
        if n > 6 then break end
        local d = node:GetData()
        Keys(d, "node " .. n .. " data", out)
        if type(d) == "table" and type(d.recipeInfo) == "table" then
          Keys(d.recipeInfo, "node " .. n .. " recipeInfo", out)
        end
      end
    end)
    if not ok then out[#out + 1] = "nodes: erreur " .. tostring(err) end
  end
  -- Tooltip de l'objet cree par la recette selectionnee (diagnostic des consommables)
  local okT, errT = pcall(function()
    local pi = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    out[#out + 1] = "== Metier == " .. (pi and ("profession=" .. tostring(pi.profession) .. " professionID="
      .. tostring(pi.professionID) .. " parent=" .. tostring(pi.parentProfessionID) .. " gathering="
      .. tostring(pi.isGatheringProfession) .. " nom=" .. tostring(pi.professionName)) or "nil")
      .. " exclu=" .. tostring(ns.IsExcludedProfession())
    out[#out + 1] = "== Recette selectionnee =="
    out[#out + 1] = "C_TooltipInfo.GetItemByID: " .. tostring(C_TooltipInfo and C_TooltipInfo.GetItemByID)
      .. "  ITEM_SPELL_TRIGGER_ONUSE: " .. tostring(ITEM_SPELL_TRIGGER_ONUSE)
    local recipeID
    local sf = cp and cp.SchematicForm
    if sf and sf.GetRecipeInfo then
      local info = sf:GetRecipeInfo()
      recipeID = info and info.recipeID
    end
    recipeID = recipeID or ns.lastRecipeID
    out[#out + 1] = "recipeID: " .. tostring(recipeID)
    if not recipeID then return end
    local itemID = ns.GetOutputItemID(recipeID)
    out[#out + 1] = "itemID: " .. tostring(itemID)
    if not itemID then return end
    local data = C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(itemID)
    for i, line in ipairs((data and data.lines) or {}) do
      out[#out + 1] = i .. ": " .. tostring(line.leftText) .. (line.rightText and ("  |  " .. tostring(line.rightText)) or "")
    end
    local rinfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
    local catID = rinfo and rinfo.categoryID
    local cinfo = catID and C_TradeSkillUI.GetCategoryInfo and C_TradeSkillUI.GetCategoryInfo(catID)
    out[#out + 1] = "categorie: " .. tostring(catID) .. " " .. tostring(cinfo and cinfo.name)
      .. " parent=" .. tostring(cinfo and cinfo.parentCategoryID)
    -- cles brutes de GetItemStats : pour confirmer les noms des stats secondaires sur Forever
    local raw = {}
    for k, v in pairs(ns.GetStats(itemID) or {}) do raw[#raw + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(raw)
    out[#out + 1] = "GetItemStats: " .. (#raw > 0 and table.concat(raw, ", ") or "aucune")
    local c = ns.tooltipCache[itemID]
    out[#out + 1] = "cache tooltip: " .. (not c and "vide" or (c.stats and next(c.stats)) and "stats"
      or ("negatif il y a " .. math.floor(GetTime() - c.time) .. " s"))
    local stats, miss = ns.GetRecipeStats(recipeID, catID)
    out[#out + 1] = "stats lues: " .. (stats and ns.StatText(stats) or "aucune") .. "  manquant=" .. tostring(miss)
  end)
  if not okT then out[#out + 1] = "tooltip: erreur " .. tostring(errT); ns.RecordError(errT) end
  local okA, errA = pcall(function()
    local a = ns.auction
    out[#out + 1] = "== HV == achat=" .. tostring(ns.IsAuctionBuyShown()) .. " contexte=" .. tostring(ns.InAuction())
      .. " resultats=" .. a.total .. " avecStats=" .. #a.items .. " manquants=" .. a.missing
      .. " suffixeInconnu=" .. a.unknown .. " lecture=" .. tostring(a.scanning)
    -- un exemple par suffixe, avec les cles de stats que l'addon ne lit pas
    local shown, read = {}, {}
    for _, k in ipairs(ns.STATS) do
      read[k] = true
      for _, alias in ipairs(ns.STAT_ALIASES[k] or {}) do read[alias] = true end
    end
    for _, it in ipairs(a.items) do
      local bonus = it.link:match("^item:%d+(.*)")
      if not shown[bonus] then
        shown[bonus] = true
        local unread = {}
        for k, v in pairs(ns.GetStats(it.link) or {}) do
          if not read[k] then unread[#unread + 1] = tostring(k) .. "=" .. tostring(v) end
        end
        table.sort(unread)
        out[#out + 1] = it.name .. "  " .. it.link .. "  " .. ns.StatText(it.stats)
          .. (#unread > 0 and "  NON LU: " .. table.concat(unread, ", ") or "")
      end
    end
    out[#out + 1] = "derniere enchere a suffixe: " .. tostring(a.lastLink):gsub("|", "||")
    for _, n in ipairs(a.unknownNames) do out[#out + 1] = "suffixe inconnu: " .. n end
    local learned = {}
    for suffix, bonus in pairs(ns.SuffixDefaults()) do learned[#learned + 1] = ("[%d] = \"%s\""):format(suffix, bonus) end
    table.sort(learned)
    out[#out + 1] = "suffixes appris: " .. table.concat(learned, ", ")
    local byName = {}
    for suffix, bonus in pairs(ns.suffixByName) do byName[#byName + 1] = suffix .. "=" .. tostring(bonus) end
    table.sort(byName)
    out[#out + 1] = "suffixes par nom: " .. table.concat(byName, ", ")
  end)
  if not okA then out[#out + 1] = "HV: erreur " .. tostring(errA); ns.RecordError(errA) end
  local okO, errO = pcall(function()
    out[#out + 1] = "== Options == profMode=" .. tostring(ns.Opt("profMode")) .. " (ferme=" .. tostring(ns.Opt("profClosed"))
      .. ") auctionMode=" .. tostring(ns.Opt("auctionMode")) .. " (ferme=" .. tostring(ns.Opt("auctionClosed"))
      .. ") foldOnApply=" .. tostring(ns.Opt("foldOnApply")) .. " scale=" .. tostring(ns.Opt("scale"))
      .. " matchMode=" .. tostring(ns.Opt("matchMode")) .. " rememberFilters=" .. tostring(ns.Opt("rememberFilters"))
      .. " dbVersion=" .. tostring(ns.db and ns.db.version)
    out[#out + 1] = "metier ouvert: " .. tostring(ns.CurrentProfessionKey()) .. " filtre=" .. tostring(ns.IsFilteredProfession())
    local names = {}
    for _, p in ipairs(ns.CharacterProfessions()) do
      names[#names + 1] = p.id .. "=" .. p.name .. (ns.IsProfessionEnabled(p.id) and "" or " (off)")
    end
    out[#out + 1] = "metiers: " .. table.concat(names, ", ")
  end)
  if not okO then out[#out + 1] = "options: erreur " .. tostring(errO); ns.RecordError(errO) end
  local s = ns.debugStats
  out[#out + 1] = "active=[" .. ns.ActiveNames() .. "] pending=" .. tostring(ns.IsPending()) .. " hooked=" .. tostring(ns.IsNativeHooked())
    .. " hookCalls=" .. s.hookCalls .. " removed=" .. s.removed
  out[#out + 1] = "style: " .. (s.skin or "Blizzard")
  out[#out + 1] = "ancrage panneau: " .. (s.anchor or "pas encore ouvert")
  out[#out + 1] = "lastError=" .. s.lastError
  ShowText(table.concat(out, "\n"))
end

SLASH_STATCRAFTFILTER1 = "/scf"
SLASH_STATCRAFTFILTER2 = "/statcraft"
SlashCmdList.STATCRAFTFILTER = function(msg)
  local m = msg and msg:lower() or ""
  if m:find("debug") then Debug(); return end
  if m:find("option") or m:find("config") then ns.OpenOptions(); return end
  ns.TogglePanel()
end
