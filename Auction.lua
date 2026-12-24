-- Stat Craft Filter : lecture des resultats de l'hotel des ventes (HV) et des stats de leurs objets.
-- Lecture seule : la liste de Blizzard n'est jamais modifiee, aucune enchere ni achat n'est lance.
local ADDON, ns = ...

-- Suffixes ("de l'ours") : l'HV donne l'ID du nom du suffixe, alors qu'un lien d'objet veut la liste de
-- bonus. On cherche le bonus qui redonne le meme nom d'objet ; une enchere ouverte par le joueur donne le
-- vrai bonus de cet objet et l'emporte (db.suffixItems). Valeur = fin du lien, "nombre de bonus:bonus...".
-- shortcut: un meme nom peut avoir d'autres bonus sur quelques objets (environ 3 %), dont les stats seront
-- fausses tant que l'objet n'a pas ete ouvert ; prevoir des exceptions par objet si cela gene.
ns.suffixByName = {}       -- [suffixe] = bonus, false = aucun bonus trouve
local BONUS_RANGES = { { 12718, 12761 }, { 12600, 13800 } }   -- les plus courants d'abord

local CLASSES = { [0] = true, [2] = true, [4] = true, [8] = true }  -- consommable, arme, armure, amelioration
local BATCH = 50           -- objets lus par image, pour ne pas figer le jeu
local MAX_TRIES = 6        -- relectures sans progres quand des objets ne sont pas encore charges

local rows = {}            -- resultats bruts de la derniere recherche du joueur
local dirty = false        -- rows a change depuis la derniere lecture
local scanID = 0           -- une nouvelle lecture annule la precedente
local tries, lastMissing = 0, 0
local ownSearch, hold      -- recherche lancee par un clic dans notre panneau : on garde notre liste
local statsCache = {}      -- [lien] = stats
local suffixDefault        -- [suffixe] = bonus le plus courant, recalcule apres chaque apprentissage

-- etat lu par Panel.lua et /scf debug
ns.auction = { items = {}, total = 0, missing = 0, unknown = 0, unknownNames = {}, scanning = false }

-- ---------------------------------------------------------------------------
-- Suffixes
-- ---------------------------------------------------------------------------
function ns.SuffixDefaults()
  if suffixDefault then return suffixDefault end
  local counts = {}
  for key, bonus in pairs(ns.db and ns.db.suffixItems or {}) do
    local suffix = tonumber(key:match(":(%d+)$"))
    if suffix then
      counts[suffix] = counts[suffix] or {}
      counts[suffix][bonus] = (counts[suffix][bonus] or 0) + 1
    end
  end
  suffixDefault = {}
  for suffix, byBonus in pairs(counts) do
    local best
    for bonus, n in pairs(byBonus) do
      if not best or n > byBonus[best] then best = bonus end
    end
    suffixDefault[suffix] = best
  end
  return suffixDefault
end

-- Nom complet d'un resultat de l'HV, avec son suffixe
local function KeyName(key)
  local tip = C_TooltipInfo and C_TooltipInfo.GetItemKey
    and C_TooltipInfo.GetItemKey(key.itemID, key.itemLevel, key.itemSuffix)
  local line = tip and tip.lines and tip.lines[1]
  return line and line.leftText
end

local searches = 0         -- recherches de bonus faites : Step n'en fait qu'une par image

-- Bonus qui donne a l'objet le meme nom que l'HV, ou nil. L'objet doit etre charge. Une recherche par suffixe.
local function BonusByName(key)
  local known = ns.suffixByName[key.itemSuffix]
  if known ~= nil then return known or nil end
  local name = KeyName(key)
  local base = C_Item.GetItemInfo(key.itemID)
  if not name or not base or name == base then return nil end   -- nom pas encore charge : on reessaiera
  searches = searches + 1
  -- deux suffixes peuvent avoir le meme nom ("de defense" en francais : 14316 et 14333). Les deux series d'ID
  -- se suivent presque partout, a 1579 ou 1580 pres : on garde le bonus le plus proche de cet ecart.
  local expected = key.itemSuffix - 1579.5
  for _, range in ipairs(BONUS_RANGES) do
    local best
    for b = range[1], range[2] do
      if C_Item.GetItemInfo("item:" .. key.itemID .. "::::::::::::1:" .. b) == name
        and (not best or math.abs(b - expected) < math.abs(best - expected)) then best = b end
    end
    if best then
      ns.suffixByName[key.itemSuffix] = "1:" .. best
      return "1:" .. best
    end
  end
  ns.suffixByName[key.itemSuffix] = false
end

-- Lien d'un resultat de l'HV, ou nil si le bonus de son suffixe reste inconnu
function ns.AuctionLink(itemKey)
  local id, suffix = itemKey.itemID, itemKey.itemSuffix or 0
  if suffix == 0 then return "item:" .. id end
  local learned = ns.db and ns.db.suffixItems[id .. ":" .. suffix]
  local bonus = learned or BonusByName(itemKey) or ns.SuffixDefaults()[suffix]
  return bonus and ("item:" .. id .. "::::::::::::" .. bonus) or nil
end

-- "2:111:222" depuis un lien complet, ou nil (champ 13 = nombre de bonus, puis les bonus) ; et l'itemID
function ns.BonusFromLink(link)
  local s = type(link) == "string" and link:match("item:([%-%d:]+)")
  if not s then return nil end
  local fields = {}
  for v in (s .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = v end
  local id, n = tonumber(fields[1]), tonumber(fields[13]) or 0
  if n < 1 or #fields < 13 + n then return nil, id end
  return table.concat(fields, ":", 13, 13 + n), id
end

-- Le joueur a ouvert un objet : ses encheres portent le vrai lien, avec le bonus du suffixe
local function Learn(searchKey)
  if type(searchKey) ~= "table" or not ns.db then return end
  local learned = false
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(searchKey) or 0 do
    local info = C_AuctionHouse.GetItemSearchResultInfo(searchKey, i)
    local key = info and info.itemKey or searchKey
    if info and (key.itemSuffix or 0) ~= 0 then
      ns.auction.lastLink = info.itemLink
      local bonus, id = ns.BonusFromLink(info.itemLink)
      local dbKey = key.itemID .. ":" .. key.itemSuffix
      if bonus and id == key.itemID and ns.db.suffixItems[dbKey] ~= bonus then
        ns.db.suffixItems[dbKey] = bonus
        learned = true
      end
    end
  end
  if learned then
    suffixDefault = nil
    dirty = true
    ns.OnAuctionChanged()
  end
end

-- ---------------------------------------------------------------------------
-- Lecture des resultats, par paquets
-- ---------------------------------------------------------------------------
-- renvoie l'objet lu (nil si sans stat utile), puis "missing" ou "unknown" si on n'a pas pu le lire
local function ReadRow(r)
  local key = r.itemKey
  local id = key and key.itemID
  if not id or (r.minPrice or 0) <= 0 then return nil end   -- plus aucune enchere disponible
  local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
  if not CLASSES[classID] then return nil end
  -- GetItemInfo demande lui-meme l'objet au serveur s'il n'est pas charge
  if not C_Item.GetItemInfo(id) then return nil, "missing" end
  local link = ns.AuctionLink(key)
  if not link then return nil, "unknown" end
  local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(link)
  if not name then return nil, "missing" end
  local stats = statsCache[link]
  if not stats then
    local missing
    stats, missing = ns.GetAllStats(id, link)
    if missing then return nil, "missing" end
    if not stats or not next(stats) then return nil end
    statsCache[link] = stats
  end
  return { itemID = id, link = link, name = name, icon = icon, quality = quality, stats = stats, price = r.minPrice }
end

local function Scan()
  scanID = scanID + 1
  dirty = false
  local id, list, i = scanID, rows, 0
  local items, missing, unknown, names, seen = {}, 0, 0, {}, {}
  local a = ns.auction
  a.scanning = true

  local function Finish()
    a.items, a.total, a.missing, a.unknown, a.unknownNames = items, #list, missing, unknown, names
    a.scanning, a.retrying = false, false
    if missing > 0 then
      if missing < lastMissing then tries = 0 end
      lastMissing = missing
      tries = tries + 1
      a.retrying = tries <= MAX_TRIES
      if a.retrying then
        C_Timer.After(1, function()
          if id == scanID then dirty = true; ns.OnAuctionChanged() end
        end)
      end
    end
    ns.OnAuctionChanged()
  end

  local function Step()
    if id ~= scanID then return end
    local before = searches
    for _ = 1, BATCH do
      i = i + 1
      local r = list[i]
      if not r then return Finish() end
      local ok, item, why = pcall(ReadRow, r)
      if not ok then
        ns.RecordError(item)
      elseif item then
        items[#items + 1] = item
      elseif why == "missing" then
        missing = missing + 1
      elseif why == "unknown" then
        unknown = unknown + 1
        -- un exemple par suffixe, pour dire au joueur quoi ouvrir
        local suffix = r.itemKey.itemSuffix
        if not seen[suffix] then
          seen[suffix] = true
          names[#names + 1] = KeyName(r.itemKey)
        end
      end
      if searches ~= before then break end
    end
    C_Timer.After(0, function()
      local ok, err = pcall(Step)
      if not ok then a.scanning = false; ns.RecordError(err) end
    end)
  end
  Step()
end

-- Appele par le panneau quand il est affiche avec un filtre : sinon on ne lit rien (un scan complet
-- d'Auctionator ferait charger des milliers d'objets pour rien)
function ns.EnsureAuctionScan()
  if dirty then Scan() end
end

function ns.AuctionHasMore()
  return #rows > 0 and not hold and C_AuctionHouse.HasFullBrowseResults and not C_AuctionHouse.HasFullBrowseResults() or false
end

-- ---------------------------------------------------------------------------
-- Fenetre de l'HV
-- ---------------------------------------------------------------------------
local BUY_FRAMES = { "BrowseResultsFrame", "ItemBuyFrame", "CommoditiesBuyFrame" }

-- vrai sur l'onglet Achat (liste ou objet ouvert), faux sur Vente, Encheres et les onglets d'autres addons
function ns.IsAuctionBuyShown()
  local ah = AuctionHouseFrame
  if not (ah and ah:IsShown()) then return false end
  for _, n in ipairs(BUY_FRAMES) do
    if ah[n] and ah[n]:IsShown() then return true end
  end
  return false
end

-- Clic sur une ligne : recherche de l'objet par son nom. Renvoie false si le joueur doit lancer la recherche
-- lui-meme. Ne jamais appeler SetDisplayMode / SelectBrowseResult : le taint bloquerait le clic droit des sacs.
function ns.SearchAuction(name)
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  if not (bar and bar.SearchBox) then return false end
  -- sans guillemets : la recherche exacte echoue sur certains noms ("Meule a aiguiser")
  bar.SearchBox:SetText(name)
  local browse = AuctionHouseFrame.BrowseResultsFrame
  if not (browse and browse:IsShown() and bar.StartSearch) then return false end
  ownSearch = true
  local ok, err = pcall(bar.StartSearch, bar)
  ownSearch = false
  if not ok then ns.RecordError(err) end
  return ok
end

local hooked
local function HookFrames()
  local ah = AuctionHouseFrame
  if hooked or not ah then return end
  hooked = true
  local function changed() C_Timer.After(0, ns.OnAuctionVisibility) end
  for _, n in ipairs(BUY_FRAMES) do
    if ah[n] then
      ah[n]:HookScript("OnShow", changed)
      ah[n]:HookScript("OnHide", changed)
    end
  end
  -- le bouton "Filtre" du jeu ouvre aussi notre panneau (mode automatique) ; son menu (niveau, utilisable, rarete) reste intact
  local filter = ah.SearchBar and ah.SearchBar.FilterButton
  if filter then filter:HookScript("OnMouseDown", function() if ns.Opt("auctionMode") == "auto" then ns.OpenPanel() end end)
  else ns.RecordError("bouton Filtre de l'HV introuvable") end
  hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function() hold = ownSearch end)
  -- favoris et recherche par objets : autres recherches du joueur qui remplissent la meme liste
  for _, n in ipairs({ "SearchForFavorites", "SearchForItemKeys" }) do
    if C_AuctionHouse[n] then hooksecurefunc(C_AuctionHouse, n, function() hold = false end) end
  end
end

local function OnEvent(event, arg)
  if event == "AUCTION_HOUSE_SHOW" then
    -- la fenetre de Blizzard peut etre chargee par ce meme evenement
    C_Timer.After(0.1, function()
      local ok, err = pcall(HookFrames)
      if not ok then ns.RecordError(err) end
      ns.OnAuctionVisibility(true)
    end)
  elseif event == "AUCTION_HOUSE_CLOSED" then
    scanID = scanID + 1
    rows, dirty, hold = {}, false, false
    for suffix, bonus in pairs(ns.suffixByName) do
      if not bonus then ns.suffixByName[suffix] = nil end      -- nouvel essai a la prochaine visite
    end
    local a = ns.auction
    a.items, a.total, a.missing, a.unknown, a.unknownNames = {}, 0, 0, 0, {}
    a.scanning, a.retrying = false, false
    C_Timer.After(0, ns.OnAuctionVisibility)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    Learn(arg)
  elseif not hold then                 -- AUCTION_HOUSE_BROWSE_RESULTS_UPDATED / _ADDED
    rows = C_AuctionHouse.GetBrowseResults() or {}
    dirty, tries, lastMissing = true, 0, 0
    ns.OnAuctionChanged()
  end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
  ev:RegisterEvent(e)
end
ev:SetScript("OnEvent", function(_, event, arg)
  local ok, err = pcall(OnEvent, event, arg)
  if not ok then ns.RecordError(err) end
end)
