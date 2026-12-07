-- Brewmaster's Buddy: a drunk tracker for OctoWoW's "Path of the Brewmaster" challenge.
-- WoW 1.12 / Lua 5.0. Uses globals event/arg1 in handlers, table.getn, string.find, math.mod.

local SOBER, TIPSY, DRUNK, SMASHED, UNKNOWN = 0, 1, 2, 3, -1

local LEVEL_NAME = {
  [UNKNOWN] = "Unknown",
  [SOBER]   = "Sober",
  [TIPSY]   = "Tipsy",
  [DRUNK]   = "Drunk",
  [SMASHED] = "Completely Smashed",
}
local LEVEL_COLOR = {
  [UNKNOWN] = { 0.6, 0.6, 0.6 },
  [SOBER]   = { 1.0, 0.2, 0.2 },
  [TIPSY]   = { 1.0, 0.5, 0.1 },
  [DRUNK]   = { 1.0, 0.9, 0.1 },
  [SMASHED] = { 0.2, 1.0, 0.2 },
}

local DEFAULTS = {
  locked = false,
  sound = true,
  combatWarn = true,       -- warn when entering combat while not smashed
  remind = 30,             -- seconds between repeat reminders while not smashed (0 = off)
  lowBooze = 3,            -- warn when booze in bags drops to this many (0 = off)
  debug = false,
  point = nil,             -- saved frame position {point, relPoint, x, y}
  level = UNKNOWN,         -- last known level
}

-- Known alcoholic drinks and a rough strength guess (1 weak .. 3 strong).
-- The strength only matters until the addon has learned real timings.
-- Anything else you drink that changes your drunk level is learned too.
local KNOWN_BOOZE = {
  ["Watered-down Beer"] = 1, ["Cheap Beer"] = 1, ["Thunder Ale"] = 1,
  ["Rhapsody Malt"] = 1, ["Southshore Stout"] = 1, ["Skin of Dwarven Stout"] = 1,
  ["Flagon of Mead"] = 1, ["Junglevine Wine"] = 1, ["Bottle of Pinot Noir"] = 1,
  ["Cherry Grog"] = 1, ["Egg Nog"] = 1, ["Greatfather's Winter Ale"] = 1,
  ["Darkmoon Special Reserve"] = 1, ["Dark Dwarven Lager"] = 1,
  ["Wizbang's Special Brew"] = 1, ["Rumsey Rum Light"] = 1,
  ["Flask of Port"] = 2, ["Cask of Merlot"] = 2, ["Skin of Sweet Rum"] = 2,
  ["Jug of Bourbon"] = 2, ["Rumsey Rum"] = 2, ["Rumsey Rum Dark"] = 2,
  ["Volatile Rum"] = 2, ["Molasses Firewater"] = 2, ["Evermurky"] = 2,
  ["Kreeg's Stout Beatdown"] = 2, ["Gordok Green Grog"] = 2,
  ["Bottle of Moonshine"] = 3, ["Cuergo's Gold"] = 3, ["Cuergo's Gold with Worm"] = 3,
  ["Rumsey Rum Black Label"] = 3,
}

-- Innkeepers by zone, used when pfQuest isn't installed (no coordinates).
local INNKEEPERS = {
  ["Elwynn Forest"] = "Innkeeper Farley (Goldshire)",
  ["Stormwind City"] = "Innkeeper Allison (Trade District)",
  ["Westfall"] = "Innkeeper Heather (Sentinel Hill)",
  ["Redridge Mountains"] = "Innkeeper Brianna (Lakeshire)",
  ["Duskwood"] = "Innkeeper Trelayne (Darkshire)",
  ["Dun Morogh"] = "Innkeeper Belm (Kharanos)",
  ["Ironforge"] = "Innkeeper Firebrew (The Commons)",
  ["Loch Modan"] = "Innkeeper Hearthstove (Thelsamar)",
  ["Wetlands"] = "Innkeeper Helbrek (Menethil Harbor)",
  ["Teldrassil"] = "Innkeeper Keldamyr (Dolanaar)",
  ["Darnassus"] = "Innkeeper Saelienne (Craftsmen's Terrace)",
  ["Darkshore"] = "Innkeeper Shaussiy (Auberdine)",
  ["Ashenvale"] = "Innkeeper Kimlya (Astranaar)",
  ["Stonetalon Mountains"] = "Innkeeper Faralia (Stonetalon Peak)",
  ["Hillsbrad Foothills"] = "Innkeeper Anderson (Southshore) / Innkeeper Shay (Tarren Mill)",
  ["Arathi Highlands"] = "Innkeeper Adegwa (Hammerfall)",
  ["The Hinterlands"] = "Innkeeper Thulfram (Aerie Peak)",
  ["Desolace"] = "Innkeeper Lyshaerya (Nijel's Point) / Innkeeper Sikewa (Shadowprey Village)",
  ["Dustwallow Marsh"] = "Innkeeper Janene (Theramore)",
  ["Stranglethorn Vale"] = "Innkeeper Skindle (Booty Bay) / Innkeeper Thulbek (Grom'gol)",
  ["Tanaris"] = "Innkeeper Fizzgrimble (Gadgetzan)",
  ["Feralas"] = "Innkeeper Shyria (Feathermoon) / Innkeeper Greul (Camp Mojache)",
  ["Winterspring"] = "Innkeeper Vizzie (Everlook)",
  ["Silithus"] = "Calandrath (Cenarion Hold)",
  ["Durotar"] = "Innkeeper Grosk (Razor Hill)",
  ["Orgrimmar"] = "Innkeeper Gryshka (Valley of Strength)",
  ["Mulgore"] = "Innkeeper Kauth (Bloodhoof Village)",
  ["Thunder Bluff"] = "Innkeeper Pala (Lower Rise)",
  ["The Barrens"] = "Innkeeper Boorand Plainswind (Crossroads) / Innkeeper Wiley (Ratchet)",
  ["Tirisfal Glades"] = "Innkeeper Renee (Brill)",
  ["Undercity"] = "Innkeeper Norman (Trade Quarter)",
  ["Silverpine Forest"] = "Innkeeper Bates (The Sepulcher)",
  ["Thousand Needles"] = "Innkeeper Abeqwa (Freewind Post)",
  ["Swamp of Sorrows"] = "Innkeeper Karakul (Stonard)",
}

local db, bdb
local level = UNKNOWN
local smashedAt = nil      -- GetTime() when we became smashed this session
local lastRemind = 0
local active = false

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00Brewmaster's Buddy:|r " .. msg)
end

local function FormatTime(sec)
  if sec < 0 then sec = 0 end
  sec = math.floor(sec)
  return string.format("%d:%02d", math.floor(sec / 60), math.mod(sec, 60))
end

local function NameFromLink(link)
  if not link then return nil end
  local _, _, name = string.find(link, "%[(.+)%]")
  return name
end

----------------------------------------------------------------------
-- Message parsing
----------------------------------------------------------------------

-- Turn a GlobalStrings format string ("You feel %s.") into a Lua pattern.
-- Anchored at both ends so only the whole message can match.
local function ToPattern(s)
  s = string.gsub(s, "([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  s = string.gsub(s, "%%s", ".+")
  s = string.gsub(s, "%%d", "%%d+")
  return "^" .. s .. "$"
end

-- Patterns built from the client's own strings (works on any locale).
-- DRUNK_MESSAGE_SELF1..4 = sober/tipsy/drunk/smashed for yourself.
-- DRUNK_MESSAGE_ITEM_SELF1..4 = the same when caused by drinking an item.
local patterns = {}
local function BuildPatterns()
  patterns = {}
  local prefixes = { "DRUNK_MESSAGE_SELF", "DRUNK_MESSAGE_ITEM_SELF" }
  for p = 1, table.getn(prefixes) do
    for i = 1, 4 do
      local s = getglobal(prefixes[p] .. i)
      if type(s) == "string" and s ~= "" then
        table.insert(patterns, { pat = ToPattern(s), level = i - 1 })
      end
    end
  end
end

-- Returns a level (0-3) or nil if the message isn't about our drunk state.
local function ParseMessage(msg)
  if not msg then return nil end
  -- Other players' drunk messages ("Name seems drunk.", "Name drinks the X and
  -- seems drunk.") are never about you, whoever they come from.
  local m = string.lower(msg)
  if string.find(m, "seems") then return nil end
  for i = 1, table.getn(patterns) do
    if string.find(msg, patterns[i].pat) then
      return patterns[i].level
    end
  end
  -- Fallback for English text, in case OctoWoW words things differently.
  -- Only messages about you ("You are ...", "You feel ...", "You drink ...")
  -- count. Anything that starts with another player's name is ignored.
  if not string.find(m, "^you ") then return nil end
  if string.find(m, "smashed") then return SMASHED end
  if string.find(m, "sober") then return SOBER end
  if string.find(m, "drunk") then return DRUNK end
  if string.find(m, "tipsy") then return TIPSY end
  return nil
end

----------------------------------------------------------------------
-- Booze knowledge (account wide, BrewmastersBuddyBoozeDB)
----------------------------------------------------------------------
-- items[name] = { booze = true, s = {n, avg}, l = {n, avg} }
--   s: seconds you stayed smashed after drinking it while already smashed
--   l: seconds you stayed smashed after drinking it while below smashed

local function Entry(name)
  local e = bdb.items[name]
  if not e then
    e = { s = { n = 0, avg = 0 }, l = { n = 0, avg = 0 } }
    bdb.items[name] = e
  end
  return e
end

local function IsBooze(name)
  if not name then return false end
  if KNOWN_BOOZE[name] then return true end
  local e = bdb and bdb.items[name]
  return e and e.booze or false
end

-- Learned seconds of smashed for this drink, or nil if never measured.
local function Estimate(name, fromSmashed)
  local e = bdb and bdb.items[name]
  if not e then return nil end
  local first, second = e.l, e.s
  if fromSmashed then first, second = e.s, e.l end
  if first.n > 0 then return first.avg end
  if second.n > 0 then return second.avg end
  return nil
end

local function Record(name, fromSmashed, seconds)
  local e = Entry(name)
  e.booze = true
  local t = fromSmashed and e.s or e.l
  t.n = t.n + 1
  t.avg = t.avg + (seconds - t.avg) / t.n
  return t
end

-- How good a drink is for staying smashed: learned seconds, else a guess.
local function Score(name)
  return Estimate(name, true) or Estimate(name, false) or (KNOWN_BOOZE[name] or 1) * 300
end

-- Counts booze in bags and finds the best one to drink.
local function ScanBags()
  local total, best, bestScore = 0, nil, -1
  for bag = 0, 4 do
    local slots = GetContainerNumSlots(bag) or 0
    for slot = 1, slots do
      local name = NameFromLink(GetContainerItemLink(bag, slot))
      if name and IsBooze(name) then
        local _, count = GetContainerItemInfo(bag, slot)
        count = count or 1
        total = total + count
        local sc = Score(name)
        if sc > bestScore then
          bestScore = sc
          best = { bag = bag, slot = slot, name = name }
        end
      end
    end
  end
  return total, best
end

----------------------------------------------------------------------
-- Innkeepers and booze vendors (uses pfQuest's database when installed)
----------------------------------------------------------------------

local innkeepers, vendorNames, innkeeperNames -- built on first use

local function HasPfQuest()
  return type(pfDB) == "table" and pfDB.units and pfDB.units.loc and pfDB.units.data
end

local function BuildVendorData()
  if innkeepers then return end
  innkeepers, vendorNames, innkeeperNames = {}, {}, {}
  if not HasPfQuest() then return end
  for id, name in pairs(pfDB.units.loc) do
    if type(name) == "string" and string.find(name, "^Innkeeper ") then
      table.insert(innkeepers, id)
      innkeeperNames[name] = true
    end
  end
  if pfDB.items and pfDB.items.loc and pfDB.items.data then
    for itemId, itemName in pairs(pfDB.items.loc) do
      if IsBooze(itemName) then
        local data = pfDB.items.data[itemId]
        if data and data.V then
          for npcId in pairs(data.V) do
            local npcName = pfDB.units.loc[npcId]
            if npcName then vendorNames[npcName] = true end
          end
        end
      end
    end
  end
end

-- Returns a description of the nearest innkeeper in your zone.
local function NearestInnkeeper()
  local zone = GetRealZoneText()
  BuildVendorData()
  if HasPfQuest() and pfDB.zones and pfDB.zones.loc then
    local px, py
    if not (WorldMapFrame and WorldMapFrame:IsVisible()) then
      SetMapToCurrentZone()
      px, py = GetPlayerMapPosition("player")
      if px then px, py = px * 100, py * 100 end
    end
    local bestName, bestDist, bx, by
    for i = 1, table.getn(innkeepers) do
      local id = innkeepers[i]
      local data = pfDB.units.data[id]
      if data and data.coords then
        for _, c in pairs(data.coords) do
          if pfDB.zones.loc[c[3]] == zone then
            local d = 0
            if px and px > 0 then d = (c[1] - px) * (c[1] - px) + (c[2] - py) * (c[2] - py) end
            if not bestDist or d < bestDist then
              bestDist, bestName, bx, by = d, pfDB.units.loc[id], c[1], c[2]
            end
          end
        end
      end
    end
    if bestName then
      return string.format("%s at %d, %d", bestName, bx, by)
    end
  end
  if INNKEEPERS[zone] then return INNKEEPERS[zone] end
  return nil
end

----------------------------------------------------------------------
-- UI: movable status indicator
----------------------------------------------------------------------

local frame = CreateFrame("Frame", "BrewmastersBuddyFrame", UIParent)
frame:SetWidth(220)
frame:SetHeight(58)
frame:SetPoint("TOP", UIParent, "TOP", 0, -120)
frame:SetBackdrop({
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
frame:SetBackdropColor(0, 0, 0, 0.75)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetClampedToScreen(true)
frame:Hide() -- shown once we know the challenge is active

-- The drink icon is a button: click it to drink your best booze.
local drinkButton = CreateFrame("Button", "BrewmastersBuddyDrinkButton", frame)
drinkButton:SetWidth(30)
drinkButton:SetHeight(30)
drinkButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -6)
drinkButton:SetNormalTexture("Interface\\Icons\\INV_Drink_08")
drinkButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
drinkButton:RegisterForClicks("LeftButtonUp")
drinkButton:RegisterForDrag("LeftButton")

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOPLEFT", drinkButton, "TOPRIGHT", 6, -1)
title:SetText("Path of the Brewmaster")

local boozeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
boozeText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -7)

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
status:SetPoint("BOTTOMLEFT", drinkButton, "BOTTOMRIGHT", 6, 1)
status:SetJustifyH("LEFT")

-- Countdown bar: empties when you're expected to need another drink.
local bar = CreateFrame("StatusBar", nil, frame)
bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 7, -40)
bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -7, -40)
bar:SetHeight(11)
bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
bar:SetMinMaxValues(0, 1)
bar:SetValue(0)
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints(bar)
barBg:SetTexture(0, 0, 0, 0.5)
local barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
barText:SetPoint("CENTER", bar, "CENTER", 0, 0)

local function StartDrag()
  if not db.locked then frame:StartMoving() end
end
local function StopDrag()
  frame:StopMovingOrSizing()
  local point, _, relPoint, x, y = frame:GetPoint()
  db.point = { point, relPoint, x, y }
end
frame:SetScript("OnDragStart", StartDrag)
frame:SetScript("OnDragStop", StopDrag)

local dragging = false
drinkButton:SetScript("OnMouseDown", function() dragging = false end)
drinkButton:SetScript("OnDragStart", function() dragging = true; StartDrag() end)
drinkButton:SetScript("OnDragStop", StopDrag)

frame:SetScript("OnEnter", function()
  GameTooltip:SetOwner(this, "ANCHOR_BOTTOM")
  GameTooltip:AddLine("Brewmaster's Buddy")
  GameTooltip:AddLine("You only earn XP while Completely Smashed.", 1, 1, 1, 1)
  if smashedAt and level == SMASHED then
    GameTooltip:AddLine(string.format("Smashed for %d min", math.floor((GetTime() - smashedAt) / 60)), 0.2, 1, 0.2)
  end
  GameTooltip:AddLine("Drag to move. /bb for options.", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end)
frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

drinkButton:SetScript("OnEnter", function()
  GameTooltip:SetOwner(this, "ANCHOR_BOTTOM")
  local total, best = ScanBags()
  if best then
    GameTooltip:AddLine("Click to drink " .. best.name)
    local est = Estimate(best.name, level == SMASHED)
    if est then
      GameTooltip:AddLine("Usually keeps you smashed for about " .. FormatTime(est), 0.2, 1, 0.2)
    else
      GameTooltip:AddLine("Not timed yet. It will be learned as you drink.", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine(total .. " booze in your bags", 1, 1, 1)
  else
    GameTooltip:AddLine("No booze in your bags", 1, 0.3, 0.3)
  end
  GameTooltip:Show()
end)
drinkButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function UpdateDisplay()
  local c = LEVEL_COLOR[level]
  local text = LEVEL_NAME[level]
  if level == UNKNOWN and db and db.level and db.level ~= UNKNOWN then
    text = "Unknown (last: " .. LEVEL_NAME[db.level] .. ")"
  elseif level ~= SMASHED and level ~= UNKNOWN then
    text = text .. " - NO XP"
  end
  status:SetText(text)
  status:SetTextColor(c[1], c[2], c[3])
  frame:SetBackdropBorderColor(c[1], c[2], c[3], 1)
end

----------------------------------------------------------------------
-- UI: big centre-screen warning
----------------------------------------------------------------------

local warn = CreateFrame("Frame", "BrewmastersBuddyWarning", UIParent)
warn:SetWidth(900)
warn:SetHeight(80)
warn:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
warn:SetFrameStrata("HIGH")
warn:Hide()

local warnText = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
warnText:SetFont("Fonts\\FRIZQT__.TTF", 30, "THICKOUTLINE")
warnText:SetPoint("CENTER", warn, "CENTER", 0, 10)
warnText:SetTextColor(1, 0.15, 0.15)
local warnSub = warn:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
warnSub:SetPoint("TOP", warnText, "BOTTOM", 0, -6)

local warnShown = 0
warn:SetScript("OnUpdate", function()
  local t = GetTime() - warnShown
  if t > 6 then this:Hide() return end
  -- pulse for the first 3s, then fade out
  if t < 3 then
    this:SetAlpha(0.6 + 0.4 * math.abs(math.sin(t * 4)))
  else
    this:SetAlpha(1 - (t - 3) / 3)
  end
end)

local SOUND_DIR = "Interface\\AddOns\\Brewmasters-Buddy\\Sounds\\"
local SOUND_SOBER   = SOUND_DIR .. "Sober.mp3"   -- dropped out of Completely Smashed
local SOUND_DRUNK   = SOUND_DIR .. "Drunk.mp3"   -- climbed to Drunk, one rung below XP
local SOUND_SMASHED = SOUND_DIR .. "Smashed.mp3" -- reached Completely Smashed
local SOUND_NOXP    = SOUND_DIR .. "No XP.mp3"   -- turned in a quest while not smashed

local function PlayAlert(file)
  if not db.sound then return end
  PlaySoundFile(file or SOUND_SOBER)
end

local function ShowWarning(main, sub, sound, size)
  warnText:SetFont("Fonts\\FRIZQT__.TTF", size or 30, "THICKOUTLINE")
  warnText:SetText(main)
  warnSub:SetText(sub or "")
  warnShown = GetTime()
  warn:SetAlpha(1)
  warn:Show()
  UIErrorsFrame:AddMessage(main, 1, 0.1, 0.1, 1, 5)
  PlayAlert(sound)
end

----------------------------------------------------------------------
-- Booze counter and low-booze warning
----------------------------------------------------------------------

local lastTotal

local function UpdateBooze()
  if not db then return end
  local total = ScanBags()
  boozeText:SetText("Booze: " .. total)
  if db.lowBooze > 0 and total <= db.lowBooze then
    boozeText:SetTextColor(1, 0.3, 0.3)
  else
    boozeText:SetTextColor(1, 0.82, 0)
  end
  if active and lastTotal and total < lastTotal and db.lowBooze > 0
     and total <= db.lowBooze and lastTotal > total then
    local where = NearestInnkeeper()
    local msg = (total == 0) and "You're out of booze!" or ("Only " .. total .. " booze left!")
    UIErrorsFrame:AddMessage("Brewmaster's Buddy: " .. msg, 1, 0.5, 0.1, 1, 5)
    if where then
      Print(msg .. " Nearest innkeeper: " .. where)
    else
      Print(msg .. " No innkeeper known in this zone.")
    end
  end
  lastTotal = total
end

----------------------------------------------------------------------
-- Drink tracking and the countdown
----------------------------------------------------------------------

local pendingUse     -- { name, t, counted } the last item you used
local drink          -- { name, t, fromSmashed, known, warned } the last booze you drank

local function OnDrink(name, t)
  if not active then return end
  drink = { name = name, t = t or GetTime(), fromSmashed = (level == SMASHED), known = (level ~= UNKNOWN) }
  if db.debug then Print("debug: drank " .. name) end
end

local function NoteUse(name)
  if not name then return end
  pendingUse = { name = name, t = GetTime() }
  if IsBooze(name) then
    pendingUse.counted = true
    OnDrink(name, pendingUse.t)
  end
end

local function UpdateBar()
  if not (active and level == SMASHED and drink) then
    bar:Hide()
    return
  end
  bar:Show()
  local expected = Estimate(drink.name, drink.fromSmashed)
  if not expected then
    bar:SetValue(1)
    bar:SetStatusBarColor(0.5, 0.5, 0.5)
    barText:SetText("Learning " .. drink.name .. "...")
    return
  end
  local remaining = expected - (GetTime() - drink.t)
  local frac = remaining / expected
  if frac < 0 then frac = 0 end
  bar:SetValue(frac)
  if frac > 0.5 then
    bar:SetStatusBarColor(0.2, 0.9, 0.2)
  elseif frac > 0.2 then
    bar:SetStatusBarColor(0.95, 0.85, 0.1)
  else
    bar:SetStatusBarColor(0.95, 0.2, 0.2)
  end
  if remaining > 0 then
    barText:SetText("~" .. FormatTime(remaining) .. " left")
    if remaining <= 60 and not drink.warned then
      drink.warned = true
      UIErrorsFrame:AddMessage("Brewmaster's Buddy: about a minute of Smashed left. Drink soon!", 1, 0.8, 0.1, 1, 5)
    end
  else
    barText:SetText("Drink now!")
  end
end

-- Hook item use from bags and action bars so we know what you drank.
local scanTip = CreateFrame("GameTooltip", "BrewmastersBuddyScanTip", nil, "GameTooltipTemplate")
scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")

local origUseContainerItem = UseContainerItem
UseContainerItem = function(bag, slot, onSelf)
  if active then NoteUse(NameFromLink(GetContainerItemLink(bag, slot))) end
  return origUseContainerItem(bag, slot, onSelf)
end

local origUseAction = UseAction
UseAction = function(slot, checkCursor, onSelf)
  if active and slot and not GetActionText(slot) then
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:SetAction(slot)
    local line = getglobal("BrewmastersBuddyScanTipTextLeft1")
    local name = line and line:GetText()
    if name and IsBooze(name) then NoteUse(name) end
  end
  return origUseAction(slot, checkCursor, onSelf)
end

-- Drinks the best booze in your bags (icon click or key binding).
function BrewmastersBuddy_DrinkBest()
  local total, best = ScanBags()
  if not best then
    UIErrorsFrame:AddMessage("Brewmaster's Buddy: no booze in your bags!", 1, 0.3, 0.3, 1, 3)
    return
  end
  UseContainerItem(best.bag, best.slot)
end

drinkButton:SetScript("OnClick", function()
  if dragging then dragging = false return end
  BrewmastersBuddy_DrinkBest()
end)

BINDING_HEADER_BREWBUDDY = "Brewmaster's Buddy"
BINDING_NAME_BREWBUDDY_DRINK = "Drink best booze"

----------------------------------------------------------------------
-- No XP from quests while not smashed
----------------------------------------------------------------------

local origGetQuestReward = GetQuestReward
GetQuestReward = function(choice)
  local noXP = active and level ~= SMASHED and level ~= UNKNOWN
  origGetQuestReward(choice)
  if noXP then
    local msg = "You got no XP for that because you were not Completely Smashed."
    ShowWarning(msg, nil, SOUND_NOXP, 20)
    Print("|cffff3333" .. msg .. "|r")
  end
end

----------------------------------------------------------------------
-- Tooltip tag on innkeepers and booze vendors
----------------------------------------------------------------------

local origSetUnit = GameTooltip.SetUnit
GameTooltip.SetUnit = function(self, unit)
  origSetUnit(self, unit)
  if not active or not unit or UnitIsPlayer(unit) then return end
  local name = UnitName(unit)
  if not name then return end
  BuildVendorData()
  if vendorNames[name] then
    self:AddLine("Sells booze", 1, 0.82, 0)
    self:Show()
  elseif innkeeperNames[name] or string.find(name, "^Innkeeper ") then
    self:AddLine("Innkeeper: may sell booze", 1, 0.82, 0)
    self:Show()
  end
end

----------------------------------------------------------------------
-- Challenge detection
----------------------------------------------------------------------

-- OctoWoW gives each active challenge to the player as a spell in the
-- spellbook, so the addon only runs when this spell is known.
local CHALLENGE_SPELL = "Path of the Brewmaster"
local announced = false

local function HasChallenge()
  for tab = 1, GetNumSpellTabs() do
    local _, _, offset, numSpells = GetSpellTabInfo(tab)
    for i = 1, numSpells do
      if GetSpellName(offset + i, "spell") == CHALLENGE_SPELL then
        return true
      end
    end
  end
  return false
end

local function UpdateActive()
  if not db then return end
  local wasActive = active
  active = HasChallenge()
  if active then
    if not db.hidden then frame:Show() end
    UpdateBooze()
    if not wasActive and announced then
      Print("Path of the Brewmaster detected. Tracking is on.")
    end
  else
    frame:Hide()
    warn:Hide()
    if wasActive then
      Print("Path of the Brewmaster is no longer active. Tracking is off.")
    end
  end
  announced = true
end

----------------------------------------------------------------------
-- State changes
----------------------------------------------------------------------

local function SetLevel(new)
  local old = level
  level = new
  db.level = new
  if new == SMASHED then
    if old ~= SMASHED then
      smashedAt = GetTime()
      PlayAlert(SOUND_SMASHED)
      Print("|cff33ff33You are Completely Smashed. XP is flowing!|r")
    end
  else
    smashedAt = nil
    if old == SMASHED then
      -- Learn how long the last drink kept us smashed.
      if drink and drink.known then
        local secs = GetTime() - drink.t
        if secs >= 5 and secs <= 7200 then
          local t = Record(drink.name, drink.fromSmashed, secs)
          Print(string.format("%s kept you smashed for %s (average %s over %d).",
            drink.name, FormatTime(secs), FormatTime(t.avg), t.n))
        end
      end
      drink = nil
      ShowWarning("NO LONGER COMPLETELY SMASHED!", "You are " .. LEVEL_NAME[new] .. ". You will not earn XP. Drink up!")
      Print("|cffff3333You sobered up to " .. LEVEL_NAME[new] .. ". No XP until you are Completely Smashed again.|r")
      lastRemind = GetTime()
    elseif new == DRUNK and old ~= DRUNK then
      -- Tipsy, Drunk and Completely Smashed are separate rungs, so Drunk gets its own cue.
      PlayAlert(SOUND_DRUNK)
      Print("|cffffcc00You are Drunk. One rung to go before XP starts.|r")
    end
  end
  UpdateDisplay()
  UpdateBar()
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("VARIABLES_LOADED")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("LEARNED_SPELL_IN_TAB")
ev:RegisterEvent("BAG_UPDATE")

ev:SetScript("OnEvent", function()
  if event == "VARIABLES_LOADED" then
    if type(BrewmastersBuddyDB) ~= "table" then BrewmastersBuddyDB = {} end
    db = BrewmastersBuddyDB
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then db[k] = v end
    end
    if type(BrewmastersBuddyBoozeDB) ~= "table" then BrewmastersBuddyBoozeDB = {} end
    bdb = BrewmastersBuddyBoozeDB
    if type(bdb.items) ~= "table" then bdb.items = {} end
    BuildPatterns()
    if db.point then
      frame:ClearAllPoints()
      frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
    end
    -- The game sends no drunk message on login, so we start as Unknown
    -- and show the last known level until a new message arrives.
    level = UNKNOWN
    UpdateDisplay()
    UpdateBar()

  elseif event == "PLAYER_ENTERING_WORLD" or event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
    UpdateActive()

  elseif event == "BAG_UPDATE" then
    if active then UpdateBooze() end

  elseif event == "CHAT_MSG_SYSTEM" then
    if not db or not active then return end
    local new = ParseMessage(arg1)
    if db.debug and arg1 then
      local m = string.lower(arg1)
      if string.find(m, "drunk") or string.find(m, "tipsy") or string.find(m, "smashed") or string.find(m, "sober") then
        Print("debug: system msg \"" .. arg1 .. "\" -> " .. (new and LEVEL_NAME[new] or "ignored"))
      end
    end
    if new then
      -- An item used just before a drunk message is booze, even if we didn't know it.
      if pendingUse and not pendingUse.counted and GetTime() - pendingUse.t < 3 and new ~= SOBER then
        pendingUse.counted = true
        if not IsBooze(pendingUse.name) then
          Entry(pendingUse.name).booze = true
          Print("Learned a new booze: " .. pendingUse.name)
          UpdateBooze()
        end
        OnDrink(pendingUse.name, pendingUse.t)
      end
      -- A drunk change right after a drink means you weren't already smashed,
      -- so a drink taken while the level was still unknown can be timed.
      if drink and not drink.known and GetTime() - drink.t < 3 then
        drink.known = true
        drink.fromSmashed = false
      end
      SetLevel(new)
    end

  elseif event == "PLAYER_REGEN_DISABLED" then
    if db and active and db.combatWarn and level ~= SMASHED then
      ShowWarning("NOT SMASHED - NO XP!", "You entered combat while " .. LEVEL_NAME[level] .. ".")
    end
  end
end)

local nextBarUpdate = 0
ev:SetScript("OnUpdate", function()
  if not db or not active then return end
  local now = GetTime()
  if now >= nextBarUpdate then
    nextBarUpdate = now + 0.25
    UpdateBar()
  end
  -- Repeating reminder while not smashed (only once we actually know the level).
  if db.remind == 0 or level == SMASHED or level == UNKNOWN then return end
  if now - lastRemind >= db.remind then
    lastRemind = now
    UIErrorsFrame:AddMessage("Brewmaster's Buddy: you are " .. LEVEL_NAME[level] .. " - no XP!", 1, 0.3, 0.3, 1, 3)
    if db.sound then PlaySound("igQuestFailed") end
  end
end)

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------

local function OnOff(v) if v then return "|cff33ff33on|r" else return "|cffff3333off|r" end end

SLASH_BREWBUDDY1 = "/bb"
SLASH_BREWBUDDY2 = "/brewbuddy"
SlashCmdList["BREWBUDDY"] = function(msg)
  local _, _, cmd, rest = string.find(msg or "", "^%s*(%S*)%s*(.-)%s*$")
  cmd = string.lower(cmd or "")
  if cmd == "lock" then
    db.locked = not db.locked
    Print("Frame " .. (db.locked and "locked" or "unlocked") .. ".")
  elseif cmd == "show" then
    db.hidden = nil; if active then frame:Show() end
  elseif cmd == "hide" then
    db.hidden = true; frame:Hide()
  elseif cmd == "reset" then
    db.point = nil
    frame:ClearAllPoints()
    frame:SetPoint("TOP", UIParent, "TOP", 0, -120)
    Print("Frame position reset.")
  elseif cmd == "sound" then
    db.sound = not db.sound
    Print("Sound " .. OnOff(db.sound))
  elseif cmd == "combat" then
    db.combatWarn = not db.combatWarn
    Print("Combat warning " .. OnOff(db.combatWarn))
  elseif cmd == "remind" then
    local n = tonumber(rest)
    if n and n >= 0 then
      db.remind = n
      Print(n == 0 and "Reminders off." or ("Reminding every " .. n .. "s while not smashed."))
    else
      Print("Usage: /bb remind <seconds> (0 = off)")
    end
  elseif cmd == "low" then
    local n = tonumber(rest)
    if n and n >= 0 then
      db.lowBooze = n
      Print(n == 0 and "Low booze warning off." or ("Warning when you have " .. n .. " or fewer booze."))
      UpdateBooze()
    else
      Print("Usage: /bb low <count> (0 = off)")
    end
  elseif cmd == "inn" then
    local where = NearestInnkeeper()
    Print(where and ("Nearest innkeeper: " .. where) or "No innkeeper known in this zone.")
  elseif cmd == "booze" then
    local any = false
    for name, e in pairs(bdb.items) do
      if e.booze then
        any = true
        local parts = {}
        if e.l.n > 0 then table.insert(parts, "from below smashed " .. FormatTime(e.l.avg) .. " (" .. e.l.n .. "x)") end
        if e.s.n > 0 then table.insert(parts, "while smashed " .. FormatTime(e.s.avg) .. " (" .. e.s.n .. "x)") end
        Print(name .. ": " .. (table.getn(parts) > 0 and table.concat(parts, ", ") or "not timed yet"))
      end
    end
    if not any then Print("Nothing learned yet. Timings are learned as you drink.") end
  elseif cmd == "drink" then
    BrewmastersBuddy_DrinkBest()
  elseif cmd == "set" then
    local map = { sober = SOBER, tipsy = TIPSY, drunk = DRUNK, smashed = SMASHED }
    local n = map[string.lower(rest or "")]
    if n then SetLevel(n) else Print("Usage: /bb set sober|tipsy|drunk|smashed") end
  elseif cmd == "test" then
    ShowWarning("NO LONGER COMPLETELY SMASHED!", "This is a test of the Brewmaster's Buddy alert.")
  elseif cmd == "testsmashed" then
    PlayAlert(SOUND_SMASHED)
    Print("|cff33ff33(test) You are Completely Smashed. XP is flowing!|r")
  elseif cmd == "testdrunk" then
    PlayAlert(SOUND_DRUNK)
    Print("|cffffcc00(test) You are Drunk. One rung to go before XP starts.|r")
  elseif cmd == "testquest" then
    ShowWarning("You got no XP for that because you were not Completely Smashed.", nil, SOUND_NOXP, 20)
  elseif cmd == "debug" then
    db.debug = not db.debug
    Print("Debug " .. OnOff(db.debug) .. " (prints drunk-related system messages)")
  else
    if active then
      Print("Current: " .. LEVEL_NAME[level])
    else
      Print("Path of the Brewmaster is not active on this character, so tracking is off.")
    end
    Print("/bb lock - lock/unlock the indicator")
    Print("/bb show | hide | reset - indicator visibility/position")
    Print("/bb sound - toggle alert sounds (" .. OnOff(db.sound) .. ")")
    Print("/bb combat - toggle warning on entering combat unsmashed (" .. OnOff(db.combatWarn) .. ")")
    Print("/bb remind <sec> - repeat reminder while unsmashed (now " .. db.remind .. ", 0 = off)")
    Print("/bb low <count> - warn when booze drops to this many (now " .. db.lowBooze .. ", 0 = off)")
    Print("/bb drink - drink your best booze (same as clicking the icon)")
    Print("/bb booze - list learned booze timings")
    Print("/bb inn - show the nearest innkeeper")
    Print("/bb set <sober|tipsy|drunk|smashed> - set level by hand (e.g. after login)")
    Print("/bb test | testdrunk | testsmashed | testquest - preview alerts")
    Print("/bb debug - print drunk-related system messages")
  end
end
