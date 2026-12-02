-- Brewmaster's Buddy: a drunk tracker for OctoWoW's "Path of the Brewmaster" challenge.
-- WoW 1.12 / Lua 5.0. Uses globals event/arg1 in handlers, table.getn, string.find.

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
  debug = false,
  point = nil,             -- saved frame position {point, relPoint, x, y}
  level = UNKNOWN,         -- last known level
}

local db
local level = UNKNOWN
local smashedAt = nil      -- GetTime() when we became smashed this session
local lastRemind = 0

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00Brewmaster's Buddy:|r " .. msg)
end

----------------------------------------------------------------------
-- Message parsing
----------------------------------------------------------------------

-- Turn a GlobalStrings format string ("You feel %s.") into a Lua pattern.
local function ToPattern(s)
  s = string.gsub(s, "([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  s = string.gsub(s, "%%s", ".+")
  s = string.gsub(s, "%%d", "%%d+")
  return s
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
  for i = 1, table.getn(patterns) do
    if string.find(msg, patterns[i].pat) then
      return patterns[i].level
    end
  end
  -- Fallback for English text, in case OctoWoW words things differently.
  -- Only messages about "you" so other players' "X seems drunk" are ignored.
  local m = string.lower(msg)
  if not string.find(m, "^you") then return nil end
  if string.find(m, "smashed") then return SMASHED end
  if string.find(m, "sober") then return SOBER end
  if string.find(m, "drunk") then return DRUNK end
  if string.find(m, "tipsy") then return TIPSY end
  return nil
end

----------------------------------------------------------------------
-- UI: movable status indicator
----------------------------------------------------------------------

local frame = CreateFrame("Frame", "BrewmastersBuddyFrame", UIParent)
frame:SetWidth(190)
frame:SetHeight(42)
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

local icon = frame:CreateTexture(nil, "ARTWORK")
icon:SetWidth(30)
icon:SetHeight(30)
icon:SetPoint("LEFT", frame, "LEFT", 6, 0)
icon:SetTexture("Interface\\Icons\\INV_Drink_08")

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
title:SetText("Path of the Brewmaster")

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
status:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 1)
status:SetJustifyH("LEFT")

frame:SetScript("OnDragStart", function()
  if not db.locked then this:StartMoving() end
end)
frame:SetScript("OnDragStop", function()
  this:StopMovingOrSizing()
  local point, _, relPoint, x, y = this:GetPoint()
  db.point = { point, relPoint, x, y }
end)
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
warn:SetWidth(800)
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
local SOUND_SOBER = SOUND_DIR .. "Sober.mp3"   -- dropped out of Completely Smashed
local SOUND_DRUNK = SOUND_DIR .. "Drunk.mp3"   -- reached Completely Smashed

local function PlayAlert(file)
  if not db.sound then return end
  PlaySoundFile(file or SOUND_SOBER)
end

local function ShowWarning(main, sub)
  warnText:SetText(main)
  warnSub:SetText(sub or "")
  warnShown = GetTime()
  warn:SetAlpha(1)
  warn:Show()
  UIErrorsFrame:AddMessage(main, 1, 0.1, 0.1, 1, 5)
  PlayAlert()
end

----------------------------------------------------------------------
-- State changes
----------------------------------------------------------------------

----------------------------------------------------------------------
-- Challenge detection
----------------------------------------------------------------------

-- OctoWoW gives each active challenge to the player as a spell in the
-- spellbook, so the addon only runs when this spell is known.
local CHALLENGE_SPELL = "Path of the Brewmaster"
local active = false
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

local function SetLevel(new)
  local old = level
  level = new
  db.level = new
  if new == SMASHED then
    if old ~= SMASHED then
      smashedAt = GetTime()
      PlayAlert(SOUND_DRUNK)
      Print("|cff33ff33You are Completely Smashed. XP is flowing!|r")
    end
  else
    smashedAt = nil
    if old == SMASHED then
      ShowWarning("NO LONGER COMPLETELY SMASHED!", "You are " .. LEVEL_NAME[new] .. ". You will not earn XP. Drink up!")
      Print("|cffff3333You sobered up to " .. LEVEL_NAME[new] .. ". No XP until you are Completely Smashed again.|r")
      lastRemind = GetTime()
    end
  end
  UpdateDisplay()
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

ev:SetScript("OnEvent", function()
  if event == "VARIABLES_LOADED" then
    if type(BrewmastersBuddyDB) ~= "table" then BrewmastersBuddyDB = {} end
    db = BrewmastersBuddyDB
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then db[k] = v end
    end
    BuildPatterns()
    if db.point then
      frame:ClearAllPoints()
      frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
    end
    -- The game sends no drunk message on login, so we start as Unknown
    -- and show the last known level until a new message arrives.
    level = UNKNOWN
    UpdateDisplay()

  elseif event == "PLAYER_ENTERING_WORLD" or event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
    UpdateActive()

  elseif event == "CHAT_MSG_SYSTEM" then
    if not db or not active then return end
    local new = ParseMessage(arg1)
    if db.debug and arg1 then
      local m = string.lower(arg1)
      if string.find(m, "drunk") or string.find(m, "tipsy") or string.find(m, "smashed") or string.find(m, "sober") then
        Print("debug: system msg \"" .. arg1 .. "\" -> " .. (new and LEVEL_NAME[new] or "ignored"))
      end
    end
    if new then SetLevel(new) end

  elseif event == "PLAYER_REGEN_DISABLED" then
    if db and active and db.combatWarn and level ~= SMASHED then
      ShowWarning("NOT SMASHED - NO XP!", "You entered combat while " .. LEVEL_NAME[level] .. ".")
    end
  end
end)

-- Repeating reminder while not smashed (only once we actually know the level).
ev:SetScript("OnUpdate", function()
  if not db or not active or db.remind == 0 then return end
  if level == SMASHED or level == UNKNOWN then return end
  if GetTime() - lastRemind >= db.remind then
    lastRemind = GetTime()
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
  elseif cmd == "set" then
    local map = { sober = SOBER, tipsy = TIPSY, drunk = DRUNK, smashed = SMASHED }
    local n = map[string.lower(rest or "")]
    if n then SetLevel(n) else Print("Usage: /bb set sober|tipsy|drunk|smashed") end
  elseif cmd == "test" then
    ShowWarning("NO LONGER COMPLETELY SMASHED!", "This is a test of the Brewmaster's Buddy alert.")
  elseif cmd == "testsmashed" then
    PlayAlert(SOUND_DRUNK)
    Print("|cff33ff33(test) You are Completely Smashed. XP is flowing!|r")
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
    Print("/bb set <sober|tipsy|drunk|smashed> - set level by hand (e.g. after login)")
    Print("/bb test - preview the sobered-up alert")
    Print("/bb testsmashed - preview the smashed sound")
    Print("/bb debug - print drunk-related system messages")
  end
end
