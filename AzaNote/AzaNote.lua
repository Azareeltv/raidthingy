local ADDON, ns = ...
local PREFIX = "AZANOTE1"
local CHUNK = 200

AzaNoteDB = AzaNoteDB or {}
local db

local function Print(msg) print("|cff66ccffAzaNote:|r " .. tostring(msg)) end

local function Encode(s) return (s:gsub("\\", "\\\\"):gsub("\n", "\\n")) end
local function Decode(s)
  return (s:gsub("\\(.)", function(c) return c == "n" and "\n" or c end))
end

-- Raid icon tokens: {rt1}-{rt8} or {star} {circle} {diamond} {triangle} {moon} {square} {cross} {skull}
local ICON_NAMES = { star = 1, circle = 2, diamond = 3, triangle = 4, moon = 5, square = 6, cross = 7, x = 7, skull = 8 }
local function IconTex(n, size)
  return "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_" .. n .. ":" .. size .. "|t"
end
local function SpellData(id)
  id = tonumber(id)
  if C_Spell and C_Spell.GetSpellInfo then
    local i = C_Spell.GetSpellInfo(id)
    if i then return i.name, i.iconID end
  elseif GetSpellInfo then
    local n, _, ic = GetSpellInfo(id)
    return n, ic
  end
end
local function FormatNote(s, size)
    s = s:gsub("{spell:(%d+)}", function(id)
    local name, icon = SpellData(id)
    if not name then return "|cffff5555[Spell " .. id .. "?]|r" end
    return "|T" .. icon .. ":" .. size .. "|t |cff71d5ff|Hspell:" .. id .. "|h[" .. name .. "]|h|r"
  end)
  s = s:gsub("{[rR][tT](%d)}", function(n)
    n = tonumber(n)
    if n >= 1 and n <= 8 then return IconTex(n, size) end
  end)
  s = s:gsub("{(%a+)}", function(w)
    local n = ICON_NAMES[w:lower()]
    if n then return IconTex(n, size) end
  end)
  return s
end

---------------------------------------------------------------- Display window
local display = CreateFrame("Frame", "AzaNoteDisplay", UIParent, "BackdropTemplate")
display:SetSize(300, 200)
display:SetPoint("CENTER")
display:SetClampedToScreen(true)
display:SetMovable(true)
display:EnableMouse(false)
display:RegisterForDrag("LeftButton")
display:SetBackdrop({
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
display:SetScript("OnDragStart", function(self) self:StartMoving() end)
display:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local p, _, rp, x, y = self:GetPoint()
  db.pos = { p, rp, x, y }
end)

local linkFrame = CreateFrame("Frame", nil, display)
linkFrame:SetAllPoints()
linkFrame:EnableMouse(true)
local text = linkFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
text:SetPoint("TOPLEFT", 8, -8)
text:SetPoint("BOTTOMRIGHT", -8, 8)
text:SetJustifyH("LEFT")
text:SetJustifyV("TOP")
text:SetTextColor(1, 1, 1)

local lockCheck, showCheck

local TAGS = { all = "all", tank = "tank", tanks = "tank", healer = "healer", healers = "healer", heal = "healer", dps = "dps", dd = "dps", damage = "dps" }
local ROLE_FROM_API = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }
local HEADER = { all = "All", tank = "Tanks", healer = "Healers", dps = "DPS" }

local function CurrentRole()
  local v = db.roleView or "auto"
  if v == "auto" then
    local r = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    return ROLE_FROM_API[r]
  elseif v == "all" then
    return nil
  end
  return v
end

local function FilterNote(s)
  local role = CurrentRole()
  local cur = "all"
  local out = {}
  for line in (s .. "\n"):gmatch("(.-)\n") do
    local tag, rest = line:match("^%s*%[(%a+)%]%s*(.-)%s*$")
    local mapped = tag and TAGS[tag:lower()]
    if mapped then
      cur = mapped
      if not role then
        out[#out + 1] = "|cffffd100" .. HEADER[mapped] .. ":|r " .. rest
      elseif rest ~= "" and (cur == "all" or cur == role) then
        out[#out + 1] = rest
      end
    elseif not role or cur == "all" or cur == role then
      out[#out + 1] = line
    end
  end
  return table.concat(out, "\n")
end

local function RenderNote()
  text:SetText(FormatNote(FilterNote(db.note or ""), db.fontSize or 14))
end

local FONTS = {
  { "Default", STANDARD_TEXT_FONT },
  { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
  { "Arial Narrow", "Fonts\\ARIALN.TTF" },
  { "Morpheus", "Fonts\\MORPHEUS.TTF" },
}

local function ApplyStyle()
  local fontEntry = FONTS[db.font or 1] or FONTS[1]
  text:SetFont(fontEntry[2], db.fontSize or 14, (db.outline == false) and "" or "OUTLINE")
  local tc = db.textColor or { 1, 1, 1 }
  text:SetTextColor(tc[1], tc[2], tc[3])
  text:SetJustifyH(db.center and "CENTER" or "LEFT")
  display:SetSize(db.width or 300, db.height or 200)
  local bg = db.bgColor or { 0, 0, 0 }
  display:SetBackdropColor(bg[1], bg[2], bg[3], db.alpha or 0.4)
  display:SetBackdropBorderColor(1, 1, 1, db.locked and 0 or 0.8)
  display:EnableMouse(not db.locked)
  if db.pos then
    display:ClearAllPoints()
    display:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
  end
  display:SetShown(db.shown ~= false)
  RenderNote()
  if lockCheck then lockCheck:SetChecked(db.locked) end
  if showCheck then showCheck:SetChecked(db.shown ~= false) end
  if ns.Extras then ns.Extras() end
end

---------------------------------------------------------------- Editor window
local editor = CreateFrame("Frame", "AzaNoteEditor", UIParent, "BackdropTemplate")
editor:SetSize(470, 400)
editor:SetPoint("CENTER", 0, 60)
editor:SetFrameStrata("DIALOG")
editor:SetClampedToScreen(true)
editor:SetMovable(true)
editor:EnableMouse(true)
editor:SetBackdrop({
  bgFile = "Interface\\Buttons\\WHITE8X8",
  edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
})
editor:SetBackdropColor(0.07, 0.07, 0.09, 0.96)
editor:SetBackdropBorderColor(0, 0, 0, 1)
editor:Hide()
tinsert(UISpecialFrames, "AzaNoteEditor")

local titleBar = CreateFrame("Frame", nil, editor)
titleBar:SetPoint("TOPLEFT")
titleBar:SetPoint("TOPRIGHT")
titleBar:SetHeight(28)
titleBar:EnableMouse(true)
titleBar:RegisterForDrag("LeftButton")
titleBar:SetScript("OnDragStart", function() editor:StartMoving() end)
titleBar:SetScript("OnDragStop", function() editor:StopMovingOrSizing() end)

local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("LEFT", 10, 0)
title:SetText("AzaNote")

local close = CreateFrame("Button", nil, editor, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", 2, 2)

-- Raid icon row
local iconLabel = editor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
iconLabel:SetPoint("TOPLEFT", 10, -34)
iconLabel:SetText("Insert icon:")

local edit -- forward declaration

for i = 1, 8 do
  local b = CreateFrame("Button", nil, editor)
  b:SetSize(22, 22)
  b:SetPoint("TOPLEFT", 78 + (i - 1) * 26, -30)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetAllPoints()
  t:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnClick", function() edit:Insert("{rt" .. i .. "}") edit:SetFocus() end)
end

-- Color row
local colorLabel = editor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
colorLabel:SetPoint("TOPLEFT", 10, -60)
colorLabel:SetText("Color:")

local COLORS = {
  { "ff3333", "Red" }, { "33ff33", "Green" }, { "3399ff", "Blue" },
  { "ffff33", "Yellow" }, { "ff9900", "Orange" }, { "cc66ff", "Purple" },
}
for i, c in ipairs(COLORS) do
  local b = CreateFrame("Button", nil, editor, "BackdropTemplate")
  b:SetSize(22, 18)
  b:SetPoint("TOPLEFT", 78 + (i - 1) * 26, -58)
  b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  local r = tonumber(c[1]:sub(1, 2), 16) / 255
  local g = tonumber(c[1]:sub(3, 4), 16) / 255
  local bl = tonumber(c[1]:sub(5, 6), 16) / 255
  b:SetBackdropColor(r, g, bl, 1)
  b:SetBackdropBorderColor(0, 0, 0, 1)
  b:SetScript("OnClick", function() edit:Insert("|cff" .. c[1]) edit:SetFocus() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(c[2] .. ": insert before the text you want colored")
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local endColor = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
endColor:SetSize(60, 20)
endColor:SetPoint("TOPLEFT", 78 + 6 * 26 + 4, -57)
endColor:SetText("End color")
endColor:SetScript("OnClick", function() edit:Insert("|r") edit:SetFocus() end)

-- Text area
local box = CreateFrame("Frame", nil, editor, "BackdropTemplate")
box:SetPoint("TOPLEFT", 10, -116)
box:SetPoint("BOTTOMRIGHT", -10, 82)
box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
box:SetBackdropColor(0, 0, 0, 0.6)
box:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

local scroll = CreateFrame("ScrollFrame", "AzaNoteScroll", box, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 6, -6)
scroll:SetPoint("BOTTOMRIGHT", -28, 6)

edit = CreateFrame("EditBox", nil, scroll)
edit:SetMultiLine(true)
edit:SetAutoFocus(false)
edit:SetFontObject(ChatFontNormal)
edit:SetWidth(410)
edit:SetMaxLetters(4000)
edit:SetScript("OnEscapePressed", edit.ClearFocus)
edit:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
scroll:SetScrollChild(edit)
scroll:SetScript("OnMouseDown", function() edit:SetFocus() end)

-- Checkboxes
local function MakeCheck(label, x, onclick)
  local cb = CreateFrame("CheckButton", nil, editor, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("BOTTOMLEFT", x, 50)
  local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", cb, "RIGHT", 0, 1)
  fs:SetText(label)
  cb:SetScript("OnClick", function(self) onclick(self:GetChecked()) end)
  return cb
end

lockCheck = MakeCheck("Lock note window", 10, function(v) db.locked = v and true or false ApplyStyle() end)
showCheck = MakeCheck("Show note window", 160, function(v) db.shown = v and true or false ApplyStyle() end)

---------------------------------------------------------------- Sending
local queue = {}
local pending = {}
local ticker

local function Flush()
  while #queue > 0 do
    local item = queue[1]
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, item.msg, item.chan)
    if res == 11 or res == false or not ok then return end
    table.remove(queue, 1)
  end
  if ticker then ticker:Cancel() ticker = nil end
end

local function Send(str, chan)
  local enc = Encode(str)
  local id = math.floor(GetTime() * 1000) % 100000
  local total = math.max(1, math.ceil(#enc / CHUNK))
  for i = 1, total do
    local piece = enc:sub((i - 1) * CHUNK + 1, i * CHUNK)
    queue[#queue + 1] = { chan = chan, msg = string.format("%d:%d:%d:%s", id, i, total, piece) }
  end
  Flush()
  if #queue > 0 and not ticker then
    ticker = C_Timer.NewTicker(2, Flush)
    Print("Chat restricted right now, will send when allowed.")
  end
  return id
end

local function SetNote(str)
  db.prev = db.note
  db.note = str or ""
  RenderNote()
end

local function WatchAcks(id)
  local key = tostring(id)
  pending[key] = { got = {} }
  C_Timer.After(8, function()
    local p = pending[key]
    pending[key] = nil
    if not p then return end
    local n = GetNumGroupMembers()
    local have, missing = 0, {}
    for i = 1, n do
      local unit = IsInRaid() and ("raid" .. i) or (i == n and "player" or ("party" .. i))
      if not UnitIsUnit(unit, "player") then
        local name = UnitName(unit)
        if name then
          if p.got[name] then have = have + 1 else missing[#missing + 1] = name end
        end
      end
    end
    local msg = "Received by " .. have .. "/" .. (n - 1) .. "."
    if #missing > 0 then
      msg = msg .. " Missing: " .. table.concat(missing, ", ", 1, math.min(#missing, 10))
      if #missing > 10 then msg = msg .. " +" .. (#missing - 10) .. " more" end
    end
    Print(msg)
  end)
end

local function DoSend(chan)
  local str = edit:GetText()
  if chan == "RAID" and not IsInRaid() then Print("You are not in a raid.") return end
  if chan == "PARTY" and not IsInGroup() then Print("You are not in a party.") return end
  if not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
    Print("You must be group leader or assist to send.")
    return
  end
  SetNote(str)
    local id = Send(str, chan)
  WatchAcks(id)
  Print("Sent to " .. (chan == "RAID" and "raid" or "party") .. ".")
end

---------------------------------------------------------------- Receiving
local incoming = {}

local function IsAllowedSender(sender)
  local name = Ambiguate(sender, "none")
  if name == UnitName("player") then return true end
  local ok, lead = pcall(UnitIsGroupLeader, name)
  if ok and lead then return true end
  local ok2, assist = pcall(UnitIsGroupAssistant, name)
  return ok2 and assist or false
end

local function OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= PREFIX then return end
  local ackId = msg:match("^ACK:(%d+)")
  if ackId then
    local p = pending[ackId]
    if p then p.got[Ambiguate(sender, "short")] = true end
    return
  end
  if not IsAllowedSender(sender) then return end
  local id, idx, total, piece = msg:match("^(%d+):(%d+):(%d+):(.*)$")
  if not id then return end
  idx, total = tonumber(idx), tonumber(total)
  local key = sender .. id
  local buf = incoming[key] or { parts = {}, got = 0 }
  incoming[key] = buf
  if not buf.parts[idx] then
    buf.parts[idx] = piece
    buf.got = buf.got + 1
  end
  if buf.got == total then
    incoming[key] = nil
    SetNote(Decode(table.concat(buf.parts, "", 1, total)))
    if Ambiguate(sender, "none") ~= UnitName("player") then
      Print("Note updated by " .. Ambiguate(sender, "short") .. ".")
      pcall(C_ChatInfo.SendAddonMessage, PREFIX, "ACK:" .. id, "WHISPER", sender)
    end
  end
end

---------------------------------------------------------------- Bottom buttons
local function MakeButton(label, w, anchor, x, y, onclick)
  local b = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
  b:SetSize(w, 26)
  b:SetText(label)
  b:SetPoint(anchor, x, y)
  b:SetScript("OnClick", onclick)
  return b
end

MakeButton("Undo", 70, "BOTTOMLEFT", 10, 12, function()
  if db.prev then
    edit:SetText(db.prev)
    SetNote(db.prev)
  end
end)
MakeButton("Show locally", 100, "BOTTOMLEFT", 86, 12, function() SetNote(edit:GetText()) end)
MakeButton("Clear", 60, "BOTTOMLEFT", 192, 12, function() edit:SetText("") edit:ClearFocus() end)
MakeButton("Send to Raid", 100, "BOTTOMRIGHT", -10, 12, function() DoSend("RAID") end)
MakeButton("Send to Party", 100, "BOTTOMRIGHT", -116, 12, function() DoSend("PARTY") end)

---------------------------------------------------------------- Settings panel
local DEFAULTS = {
  fontSize = 14, alpha = 0.4, width = 300, height = 200,
  textColor = { 1, 1, 1 }, bgColor = { 0, 0, 0 }, outline = true, center = false, font = 1,
}

local settings = CreateFrame("Frame", "AzaNoteSettings", editor, "BackdropTemplate")
settings:SetSize(230, 490)
settings:SetPoint("TOPLEFT", editor, "TOPRIGHT", 4, 0)
settings:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
settings:SetBackdropColor(0.07, 0.07, 0.09, 0.96)
settings:SetBackdropBorderColor(0, 0, 0, 1)
settings:Hide()

local sTitle = settings:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
sTitle:SetPoint("TOPLEFT", 12, -10)
sTitle:SetText("Note window")

local sliders = {}
local refreshing = false

local function MakeSlider(label, key, min, max, step, y, fmt)
  local lbl = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  lbl:SetPoint("TOPLEFT", 12, y)
  local s = CreateFrame("Slider", nil, settings)
  s:SetPoint("TOPLEFT", 12, y - 18)
  s:SetSize(204, 16)
  s:SetOrientation("HORIZONTAL")
  s:SetMinMaxValues(min, max)
  s:SetValueStep(step)
  s:SetObeyStepOnDrag(true)
  local bar = s:CreateTexture(nil, "BACKGROUND")
  bar:SetPoint("LEFT")
  bar:SetPoint("RIGHT")
  bar:SetHeight(6)
  bar:SetColorTexture(0.25, 0.25, 0.25, 1)
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  s:GetThumbTexture():SetSize(18, 18)
  s:SetScript("OnValueChanged", function(self, v)
    v = math.floor(v / step + 0.5) * step
    lbl:SetText(label .. ": " .. string.format(fmt, v))
    if refreshing then return end
    db[key] = v
    ApplyStyle()
  end)
  s.key = key
  sliders[#sliders + 1] = s
end

MakeSlider("Font size", "fontSize", 8, 40, 1, -40, "%d")
MakeSlider("Background opacity", "alpha", 0, 1, 0.05, -80, "%.2f")
MakeSlider("Width", "width", 100, 800, 10, -120, "%d")
MakeSlider("Height", "height", 60, 800, 10, -160, "%d")

local function MakeSwatches(labelText, key, colors, y)
  local lbl = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  lbl:SetPoint("TOPLEFT", 12, y)
  lbl:SetText(labelText)
  for i, c in ipairs(colors) do
    local b = CreateFrame("Button", nil, settings, "BackdropTemplate")
    b:SetSize(20, 20)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 25, y - 16)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    b:SetBackdropColor(c[1], c[2], c[3], 1)
    b:SetBackdropBorderColor(0, 0, 0, 1)
    b:SetScript("OnClick", function() db[key] = { c[1], c[2], c[3] } ApplyStyle() end)
  end
end

MakeSwatches("Text color", "textColor", {
  { 1, 1, 1 }, { 1, 0.9, 0.2 }, { 1, 0.6, 0 }, { 1, 0.25, 0.25 },
  { 0.3, 1, 0.3 }, { 0.3, 0.9, 1 }, { 0.5, 0.6, 1 }, { 0.7, 0.7, 0.7 },
}, -205)

MakeSwatches("Background color", "bgColor", {
  { 0, 0, 0 }, { 0, 0, 0.18 }, { 0.2, 0, 0 }, { 0, 0.15, 0 }, { 0.2, 0.2, 0.2 }, { 0.4, 0.4, 0.4 },
}, -250)

local fontBtn = CreateFrame("Button", nil, settings, "UIPanelButtonTemplate")
fontBtn:SetSize(204, 24)
fontBtn:SetPoint("TOPLEFT", 12, -295)
local function FontLabel() fontBtn:SetText("Font: " .. (FONTS[db.font or 1] or FONTS[1])[1]) end
fontBtn:SetScript("OnClick", function()
  db.font = ((db.font or 1) % #FONTS) + 1
  FontLabel()
  ApplyStyle()
end)

local function MakeCheck2(label, y, key, default)
  local cb = CreateFrame("CheckButton", nil, settings, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", 8, y)
  local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", cb, "RIGHT", 0, 1)
  fs:SetText(label)
  cb:SetScript("OnClick", function(self) db[key] = self:GetChecked() and true or false ApplyStyle() end)
  cb.key, cb.default = key, default
  return cb
end

local outlineCB = MakeCheck2("Text outline", -330, "outline", true)
local centerCB = MakeCheck2("Center text", -356, "center", false)

local function RefreshSettings()
  refreshing = true
  for _, s in ipairs(sliders) do
    local v = db[s.key]
    if v == nil then v = DEFAULTS[s.key] end
    s:SetValue(v)
  end
  refreshing = false
  local o = db.outline
  if o == nil then o = true end
  outlineCB:SetChecked(o)
  centerCB:SetChecked(db.center and true or false)
  FontLabel()
end

local resetBtn = CreateFrame("Button", nil, settings, "UIPanelButtonTemplate")
resetBtn:SetSize(204, 24)
resetBtn:SetPoint("BOTTOM", 0, 12)
resetBtn:SetText("Reset to defaults")
resetBtn:SetScript("OnClick", function()
  for k, v in pairs(DEFAULTS) do
    if type(v) == "table" then db[k] = { v[1], v[2], v[3] } else db[k] = v end
  end
  ApplyStyle()
  RefreshSettings()
end)

local settingsBtn = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
settingsBtn:SetSize(100, 22)
settingsBtn:SetPoint("BOTTOMRIGHT", -10, 46)
settingsBtn:SetText("Settings")
settingsBtn:SetFrameLevel(editor:GetFrameLevel() + 20)
settings:SetFrameLevel(editor:GetFrameLevel() + 10)
settings:SetClampedToScreen(true)

settingsBtn:SetScript("OnClick", function()
  if settings:IsShown() then
    settings:Hide()
    return
  end
  local right = editor:GetRight() or 0
  settings:ClearAllPoints()
  if right + 234 > UIParent:GetWidth() then
    settings:SetPoint("TOPRIGHT", editor, "TOPLEFT", -4, 0)
  else
    settings:SetPoint("TOPLEFT", editor, "TOPRIGHT", 4, 0)
  end
  RefreshSettings()
  settings:Show()
  Print("Settings panel opened.")
end)

---------------------------------------------------------------- Resize grip
display:SetResizable(true)
local function SetBounds()
  if display.SetResizeBounds then
    display:SetResizeBounds(100, 60, 800, 800)
  elseif display.SetMinResize then
    display:SetMinResize(100, 60)
    if display.SetMaxResize then display:SetMaxResize(800, 800) end
  end
end
SetBounds()

local grip = CreateFrame("Button", nil, display)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -2, 2)
grip:SetFrameLevel(display:GetFrameLevel() + 5)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function() display:StartSizing("BOTTOMRIGHT") end)
grip:SetScript("OnMouseUp", function()
  display:StopMovingOrSizing()
  db.width = math.floor(display:GetWidth() + 0.5)
  db.height = math.floor(display:GetHeight() + 0.5)
  if settings:IsShown() then RefreshSettings() end
end)

---------------------------------------------------------------- Minimap button
local mb = CreateFrame("Button", "AzaNoteMinimapButton", Minimap)
mb:SetSize(31, 31)
mb:SetFrameStrata("MEDIUM")
mb:SetFrameLevel(8)
mb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mb:RegisterForDrag("LeftButton")
mb:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local mbIcon = mb:CreateTexture(nil, "BACKGROUND")
mbIcon:SetSize(20, 20)
mbIcon:SetPoint("TOPLEFT", 7, -5)
mbIcon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
mbIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

local mbBorder = mb:CreateTexture(nil, "OVERLAY")
mbBorder:SetSize(53, 53)
mbBorder:SetPoint("TOPLEFT")
mbBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

local function PlaceMinimap()
  local a = math.rad(db.minimapAngle or 215)
  mb:ClearAllPoints()
  mb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
end

mb:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    db.minimapAngle = math.deg(math.atan2(py / s - my, px / s - mx))
    PlaceMinimap()
  end)
end)
mb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

mb:SetScript("OnClick", function(_, button)
  if button == "RightButton" then
    db.shown = not (db.shown ~= false)
    ApplyStyle()
  else
    editor:SetShown(not editor:IsShown())
  end
end)
mb:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("AzaNote")
  GameTooltip:AddLine("Left-click: open editor", 1, 1, 1)
  GameTooltip:AddLine("Right-click: show/hide note", 1, 1, 1)
  GameTooltip:AddLine("Drag: move icon", 1, 1, 1)
  GameTooltip:Show()
end)
mb:SetScript("OnLeave", function() GameTooltip:Hide() end)

function ns.Extras()
  grip:SetShown(not db.locked)
  PlaceMinimap()
end

---------------------------------------------------------------- Role tags
local roleTags = { { "All", "all" }, { "Tank", "tank" }, { "Heal", "healer" }, { "DPS", "dps" } }
for i, t in ipairs(roleTags) do
  local b = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
  b:SetSize(40, 20)
  b:SetPoint("TOPLEFT", 290 + (i - 1) * 42, -31)
  b:SetText(t[1])
  b:SetScript("OnClick", function() edit:Insert("[" .. t[2] .. "]\n") edit:SetFocus() end)
end

---------------------------------------------------------------- Saved notes
local nameBox = CreateFrame("EditBox", nil, editor, "InputBoxTemplate")
nameBox:SetSize(100, 20)
nameBox:SetPoint("TOPLEFT", 16, -88)
nameBox:SetAutoFocus(false)
nameBox:SetMaxLetters(30)

local function SmallBtn(label, w, x, onclick)
  local b = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetPoint("TOPLEFT", x, -87)
  b:SetText(label)
  b:SetScript("OnClick", onclick)
  return b
end

local list = CreateFrame("Frame", nil, editor, "BackdropTemplate")
list:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
list:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
list:SetBackdropBorderColor(0, 0, 0, 1)
list:SetFrameLevel(editor:GetFrameLevel() + 30)
list:Hide()
editor:HookScript("OnHide", function() list:Hide() end)

local rows = {}
local loadBtn

local function ShowList()
  local names = {}
  for n in pairs(db.notes or {}) do names[#names + 1] = n end
  table.sort(names)
  if #names == 0 then Print("No saved notes yet.") list:Hide() return end
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", loadBtn, "BOTTOMLEFT", 0, -2)
  list:SetSize(150, #names * 22 + 8)
  for i, n in ipairs(names) do
    local r = rows[i]
    if not r then
      r = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
      r:SetSize(142, 20)
      r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
      rows[i] = r
    end
    r:SetText(n)
    r:Show()
    r:SetScript("OnClick", function()
      edit:SetText(db.notes[n])
      SetNote(db.notes[n])
      nameBox:SetText(n)
      loadBtn:SetText(n)
      list:Hide()
    end)
  end
  for i = #names + 1, #rows do rows[i]:Hide() end
    ns.Theme(list)
  list:SetBackdropBorderColor(0.55, 0.47, 0.25, 1)
  list:Show()
end

SmallBtn("Save", 44, 122, function()
  local name = strtrim(nameBox:GetText())
  if name == "" then Print("Type a name for the note first.") return end
  db.notes = db.notes or {}
  db.notes[name] = edit:GetText()
  loadBtn:SetText(name)
  nameBox:ClearFocus()
  Print("Saved note: " .. name)
end)

loadBtn = SmallBtn("Saved notes...", 120, 170, function()
  if list:IsShown() then list:Hide() else ShowList() end
end)

SmallBtn("Delete", 50, 294, function()
  local name = strtrim(nameBox:GetText())
  if db.notes and db.notes[name] then
    db.notes[name] = nil
    loadBtn:SetText("Saved notes...")
    Print("Deleted note: " .. name)
  else
    Print("No saved note with that name.")
  end
end)

---------------------------------------------------------------- Role view
local VIEWS = { "auto", "tank", "healer", "dps", "all" }
local VIEW_LABEL = { auto = "Auto", tank = "Tank", healer = "Healer", dps = "DPS", all = "All" }

local viewBtn
viewBtn = SmallBtn("", 112, 348, function()
  local cur = db.roleView or "auto"
  for i, v in ipairs(VIEWS) do
    if v == cur then cur = VIEWS[(i % #VIEWS) + 1] break end
  end
  db.roleView = cur
  viewBtn:SetText("View: " .. VIEW_LABEL[cur])
  RenderNote()
end)
editor:HookScript("OnShow", function() viewBtn:SetText("View: " .. VIEW_LABEL[db.roleView or "auto"]) end)

local rf = CreateFrame("Frame")
rf:RegisterEvent("GROUP_ROSTER_UPDATE")
pcall(rf.RegisterEvent, rf, "PLAYER_ROLES_ASSIGNED")
rf:SetScript("OnEvent", function() if db then RenderNote() end end)


---------------------------------------------------------------- Flat theme
local ACCENT = { 0.55, 0.47, 0.25 }
local ACCENT_HI = { 0.85, 0.72, 0.38 }
local TEXT_COL = { 0.78, 0.68, 0.45 }

local function Flat(b)
  if b.azaFlat then return end
  b.azaFlat = true
  for _, k in ipairs({ "Left", "Middle", "Right" }) do
    if b[k] then b[k]:SetAlpha(0) end
  end
  b:SetNormalTexture("")
  b:SetPushedTexture("")
  b:SetDisabledTexture("")
  b:SetHighlightTexture("")

  local border = b:CreateTexture(nil, "BACKGROUND", nil, -3)
  border:SetAllPoints()
  border:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  local fill = b:CreateTexture(nil, "BACKGROUND", nil, -2)
  fill:SetPoint("TOPLEFT", 1, -1)
  fill:SetPoint("BOTTOMRIGHT", -1, 1)
  fill:SetColorTexture(0.04, 0.04, 0.04, 1)
  local inner = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  inner:SetPoint("TOPLEFT", 2, -2)
  inner:SetPoint("BOTTOMRIGHT", -2, 2)
  inner:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
  local core = b:CreateTexture(nil, "BACKGROUND", nil, 0)
  core:SetPoint("TOPLEFT", 3, -3)
  core:SetPoint("BOTTOMRIGHT", -3, 3)
  core:SetColorTexture(0.06, 0.06, 0.06, 1)

  local fs = b:GetFontString()
  fs:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
  fs:SetTextColor(TEXT_COL[1], TEXT_COL[2], TEXT_COL[3])

  b:HookScript("OnEnter", function()
    border:SetColorTexture(ACCENT_HI[1], ACCENT_HI[2], ACCENT_HI[3], 1)
    fs:SetTextColor(1, 0.9, 0.6)
  end)
  b:HookScript("OnLeave", function()
    border:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    fs:SetTextColor(TEXT_COL[1], TEXT_COL[2], TEXT_COL[3])
  end)
  b:HookScript("OnMouseDown", function() core:SetColorTexture(0.12, 0.10, 0.05, 1) end)
  b:HookScript("OnMouseUp", function() core:SetColorTexture(0.06, 0.06, 0.06, 1) end)
end

function ns.Theme(parent)
  for _, c in ipairs({ parent:GetChildren() }) do
    if c:GetObjectType() == "Button" and c:GetFontString() then Flat(c) end
  end
end

ns.Theme(editor)
ns.Theme(settings)
editor:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
settings:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)

---------------------------------------------------------------- Hover lock icon
local lockBtn = CreateFrame("Button", nil, display)
lockBtn:SetSize(28, 28)
lockBtn:SetPoint("BOTTOMRIGHT", -22, 4)
lockBtn:SetFrameLevel(display:GetFrameLevel() + 10)
lockBtn:SetAlpha(0)
lockBtn:EnableMouse(false)

local lockTex = lockBtn:CreateTexture(nil, "ARTWORK")
lockTex:SetPoint("TOPLEFT", 3, -3)
lockTex:SetPoint("BOTTOMRIGHT", -3, 3)
lockTex:SetVertexColor(0.85, 0.85, 0.85)

local ICON_PATH = "Interface\\AddOns\\" .. ADDON .. "\\"

local function UpdateLockIcon()
  lockTex:SetTexture(ICON_PATH .. (db.locked and "lock.png" or "unlock.png"))
end

lockBtn:SetScript("OnClick", function()
  db.locked = not db.locked
  ApplyStyle()
end)
lockBtn:SetScript("OnEnter", function(self)
  lockTex:SetVertexColor(1, 1, 1)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
  GameTooltip:SetText(db.locked and "Locked (click to unlock)" or "Unlocked (click to lock)")
  GameTooltip:Show()
end)
lockBtn:SetScript("OnLeave", function()
  lockTex:SetVertexColor(0.85, 0.85, 0.85)
  GameTooltip:Hide()
end)

local fadeAlpha, target, acc = 0, 0, 0
display:SetScript("OnUpdate", function(_, elapsed)
  acc = acc + elapsed
  if acc >= 0.1 then
    acc = 0
    target = (display:IsMouseOver() or lockBtn:IsMouseOver()) and 1 or 0
  end
  if fadeAlpha ~= target then
    local step = elapsed * 5
    if fadeAlpha < target then
      fadeAlpha = math.min(target, fadeAlpha + step)
    else
      fadeAlpha = math.max(target, fadeAlpha - step)
    end
    lockBtn:SetAlpha(fadeAlpha)
    lockBtn:EnableMouse(fadeAlpha > 0.3)
  end
end)

local prevExtras = ns.Extras
function ns.Extras()
  if prevExtras then prevExtras() end
  UpdateLockIcon()
end

---------------------------------------------------------------- Spell links
if linkFrame.SetHyperlinksEnabled then linkFrame:SetHyperlinksEnabled(true) end

local function ShowSpell(link)
  GameTooltip:SetOwner(linkFrame, "ANCHOR_CURSOR")
  GameTooltip:SetHyperlink(link)
  GameTooltip:Show()
end
linkFrame:SetScript("OnHyperlinkEnter", function(_, link) ShowSpell(link) end)
linkFrame:SetScript("OnHyperlinkClick", function(_, link) ShowSpell(link) end)
linkFrame:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)

linkFrame:RegisterForDrag("LeftButton")
linkFrame:SetScript("OnDragStart", function()
  if not db.locked then display:StartMoving() end
end)
linkFrame:SetScript("OnDragStop", function()
  local f = display:GetScript("OnDragStop")
  if f then f(display) end
end)

local function OnInsertLink(link)
  if type(link) ~= "string" or not edit:HasFocus() then return end
  local id = link:match("|Hspell:(%d+)")
  if id then edit:Insert("{spell:" .. id .. "}") end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
  hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink)
elseif ChatEdit_InsertLink then
  hooksecurefunc("ChatEdit_InsertLink", OnInsertLink)
end

---------------------------------------------------------------- Auto-load by boss
local lastAuto

local function TryAutoLoad(bossName)
  if not db or db.autoLoad == false or not db.notes or type(bossName) ~= "string" then return end
  if issecretvalue and issecretvalue(bossName) then return end
  local b = bossName:lower()
  if b == lastAuto then return end
  local bestName, bestLen
  for name in pairs(db.notes) do
    local n = name:lower()
    if (b == n or b:find(n, 1, true)) and (not bestLen or #n > bestLen) then
      bestName, bestLen = name, #n
    end
  end
  if not bestName then return end
  lastAuto = b
  local noteText = db.notes[bestName]
  edit:SetText(noteText)
  nameBox:SetText(bestName)
  loadBtn:SetText(bestName)
  SetNote(noteText)
  Print("Auto-loaded note: " .. bestName)
end

local af = CreateFrame("Frame")
af:RegisterEvent("PLAYER_TARGET_CHANGED")
af:RegisterEvent("ENCOUNTER_START")
af:RegisterEvent("ENCOUNTER_END")
af:RegisterEvent("PLAYER_ENTERING_WORLD")
af:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_TARGET_CHANGED" then
    if not InCombatLockdown() and UnitExists("target") then
      TryAutoLoad(UnitName("target"))
    end
  elseif event == "ENCOUNTER_START" then
    local _, encounterName = ...
    TryAutoLoad(encounterName)
  else
    lastAuto = nil
  end
end)

local autoCB = MakeCheck2("Auto-load note by boss", -382, "autoLoad", true)
settings:HookScript("OnShow", function() autoCB:SetChecked(db.autoLoad ~= false) end)

---------------------------------------------------------------- Events and slash
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("CHAT_MSG_ADDON")
f:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    db = AzaNoteDB
    if db.locked == nil then db.locked = true end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
      pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    ApplyStyle()
    edit:SetText(db.note or "")
  elseif event == "CHAT_MSG_ADDON" then
    OnAddonMessage(...)
  end
end)

-- Import / Export
local ioFrame
local function BuildIO()
  if ioFrame then return ioFrame end
  local f = CreateFrame("Frame", "AzaNoteIO", UIParent, "BackdropTemplate")
  f:SetSize(460, 320)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetClampedToScreen(true)
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  f:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
  f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOP", 0, -8)

  local sf = CreateFrame("ScrollFrame", "AzaNoteIOScroll", f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 10, -30)
  sf:SetPoint("BOTTOMRIGHT", -30, 40)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetFontObject(ChatFontNormal)
  eb:SetWidth(410)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function() f:Hide() end)
  sf:SetScrollChild(eb)
  f.edit = eb

  f.action = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.action:SetSize(100, 24)
  f.action:SetPoint("BOTTOMRIGHT", -10, 10)

  local closeB = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  closeB:SetSize(80, 24)
  closeB:SetPoint("RIGHT", f.action, "LEFT", -6, 0)
  closeB:SetText("Close")
  closeB:SetScript("OnClick", function() f:Hide() end)

  ns.Theme(f)
  ioFrame = f
  return f
end

local function ExportNotes(only)
  local t = { "##AZN1" }
  for name, txt in pairs(db.notes or {}) do
    if not only or name == only then
      t[#t + 1] = "##NAME:" .. name
      t[#t + 1] = txt
    end
  end
  return table.concat(t, "\n")
end

local function ParseText(s)
  local out, name, buf = {}, nil, nil
  local function flush()
    if name then out[name] = table.concat(buf, "\n") end
  end
  for line in (s .. "\n"):gmatch("(.-)\r?\n") do
    local n = line:match("^##NAME:(.+)$")
    if n then
      flush()
      name = strtrim(n)
      buf = {}
    elseif name and line ~= "##AZN1" then
      buf[#buf + 1] = line
    end
  end
  flush()
  return out
end

local function ApplyImport(parsed)
  db.notes = db.notes or {}
  local c = 0
  for n, txt in pairs(parsed) do db.notes[n] = txt; c = c + 1 end
  Print("Imported " .. c .. " note(s).")
end

StaticPopupDialogs["AZANOTE_OVERWRITE"] = {
  text = "Import will overwrite %d existing note(s). Continue?",
  button1 = YES, button2 = NO,
  OnAccept = function(self, data) ApplyImport(data or self.data) end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}

local function OpenExport(only)
  local f = BuildIO()
  f.title:SetText(only and ("Export: " .. only) or "Export all - Ctrl+C to copy")
  f.edit:SetText(ExportNotes(only))
  f.action:SetText("Select all")
  f.action:SetScript("OnClick", function() f.edit:SetFocus(); f.edit:HighlightText() end)
  f:Show()
  f.edit:SetFocus(); f.edit:HighlightText()
end

local function OpenImport()
  local f = BuildIO()
  f.title:SetText("Import - paste text, then click Import")
  f.edit:SetText("")
  f.action:SetText("Import")
  f.action:SetScript("OnClick", function()
    local parsed = ParseText(f.edit:GetText())
    local total, clash = 0, 0
    for n in pairs(parsed) do
      total = total + 1
      if db.notes and db.notes[n] then clash = clash + 1 end
    end
    if total == 0 then Print("Nothing to import. Paste the full export text.") return end
    f:Hide()
    if clash > 0 then
      StaticPopup_Show("AZANOTE_OVERWRITE", clash, nil, parsed)
    else
      ApplyImport(parsed)
    end
  end)
  f:Show()
  f.edit:SetFocus()
end

local function ExportCurrent()
  local n = strtrim(nameBox:GetText())
  if n ~= "" and db.notes and db.notes[n] then
    OpenExport(n)
  else
    Print("Pick a saved note first (name box must match a save).")
  end
end

-- Settings panel buttons
local function IOButton(label, x, fn)
  local b = CreateFrame("Button", nil, settings, "UIPanelButtonTemplate")
  b:SetSize(66, 22)
  b:SetPoint("TOPLEFT", x, -414)
  b:SetText(label)
  b:SetScript("OnClick", fn)
  return b
end
IOButton("Export all", 12, function() OpenExport() end)
IOButton("Export one", 81, ExportCurrent)
IOButton("Import", 150, OpenImport)
ns.Theme(settings)

SLASH_AZANOTEIO1 = "/noteio"
SlashCmdList["AZANOTEIO"] = function(msg)
  msg = strlower(strtrim(msg or ""))
  if msg == "export" then OpenExport()
  elseif msg == "import" then OpenImport()
  else Print("/noteio export or /noteio import") end
end

SLASH_AZANOTE1 = "/note"
SLASH_AZANOTE2 = "/azanote"
SlashCmdList.AZANOTE = function(arg)
  arg = (arg or ""):lower()
  local cmd, val = arg:match("^(%S*)%s*(.*)$")
  if cmd == "" or cmd == "edit" then
    editor:SetShown(not editor:IsShown())
  elseif cmd == "show" then
    db.shown = true ApplyStyle()
  elseif cmd == "hide" then
    db.shown = false ApplyStyle()
  elseif cmd == "lock" then
    db.locked = not db.locked ApplyStyle()
    Print(db.locked and "Locked." or "Unlocked: drag the window to move it.")
  elseif cmd == "size" and tonumber(val) then
    db.fontSize = math.max(8, math.min(40, tonumber(val))) ApplyStyle()
  elseif cmd == "alpha" and tonumber(val) then
    db.alpha = math.max(0, math.min(1, tonumber(val))) ApplyStyle()
  elseif cmd == "test" then
    local long = {}
    for i = 1, 40 do long[#long + 1] = "Line " .. i .. ": {skull} test text with a \\ backslash" end
    local enc = Encode(table.concat(long, "\n"))
    local total = math.ceil(#enc / CHUNK)
    for i = 1, total do
      local piece = enc:sub((i - 1) * CHUNK + 1, i * CHUNK)
      OnAddonMessage(PREFIX, string.format("999:%d:%d:%s", i, total, piece), "RAID", UnitName("player"))
    end
    Print("Test note loaded from " .. total .. " chunks.")
  else
    Print("/note (editor) | show | hide | lock | size <8-40> | alpha <0-1> | test")
  end
end