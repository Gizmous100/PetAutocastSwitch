-- Pet Autocast Switch: the settings window (/petauto, the minimap button). It looks like Rep Reminder's and Track By
-- Target's: a dark field with a thin edge, section titles, each group of options in a card with a stripe; here in
-- the hunter's green. Four tabs choose whose choices are shown: dungeons, raids, scenarios, or battlegrounds and
-- arenas. The behavior card comes first; the skills card grows with the skills shown, and the options below it move
-- down.
local _, ns = ...

local UI = {}
ns.UI = UI

local W = 520
local ACCENT = { 0.67, 0.83, 0.45 }
local GRAY = "|cff8c8c8c"
local ORANGE = "|cffff9933"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local ROW = 28
local frame, statusFS, lower, skillsBg, skillsStripe, emptyFS
local behavior, behaviorName, behaviorNote -- the behavior card, its first line and its last (a note)
local sectionTitle -- the tab's title: "IN A DUNGEON"...
local profile = "dungeon" -- the tab shown: "dungeon", "raid", "scenario" or "pvp"
local tabs = {} -- { button, key }
local skillsTop -- where the skills card starts, from the window's top
local checks = {} -- every check box: { cb, fs, get, text } (text: a function when the label changes)
local notes = {} -- gray lines: { fs, text function }
local skillRows = {}
local stanceBoxes = {} -- the behavior card's boxes: { cb, fs, token, label, tip }
local BEHAVIOR_H = 3 * ROW + 4 -- the state, the boxes, the note
local PET_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"

-- The tabs. where: how the tooltips name the place.
local PROFILES = {
    { key = "dungeon", label = "Dungeons", width = 90, title = "IN A DUNGEON", where = "In a dungeon",
        tip = "What your pet does in dungeons." },
    { key = "raid", label = "Raids", width = 70, title = "IN A RAID", where = "In a raid",
        tip = "What your pet does in raids. These are their own choices: the dungeon ones don't count there." },
    { key = "scenario", label = "Scenarios", width = 90, title = "IN A SCENARIO", where = "In a scenario",
        tip = "What your pet does in scenarios. These are their own choices: the dungeon ones don't count there." },
    { key = "pvp", label = "Battlegrounds & arenas", width = 170, title = "IN BATTLEGROUNDS AND ARENAS",
        where = "In battlegrounds", tip = "What your pet does in battlegrounds and arenas. These are their own "
            .. "choices: the dungeon ones don't count there." },
}
local function Where()
    for _, p in ipairs(PROFILES) do
        if p.key == profile then return p.where end
    end
    return PROFILES[1].where
end

-- What each behavior does, for its box's tooltip (%s: the place).
local STANCE_TIPS = {
    PET_MODE_ASSIST = "%s the pet attacks your target.",
    PET_MODE_DEFENSIVE = "%s the pet attacks what attacks you or it.",
    PET_MODE_PASSIVE = "%s the pet attacks only when you send it.",
    PET_MODE_AGGRESSIVE = "%s the pet attacks any enemy near it.",
}

-- The three choices for a skill, as columns: the check boxes' x from the window's left.
local COLS = {
    { label = "Leave", value = nil, x = W - 196,
        tip = "The addon doesn't touch this skill." },
    { label = "On", value = true, x = W - 132,
        tip = "%s the pet casts it by itself." },
    { label = "Off", value = false, x = W - 68,
        tip = "%s the pet doesn't cast it by itself (you still can)." },
}

------------------------------------------------------------------------------------------------ fonts
-- The chat font, one size scale for the window: 13 small, 14 body, 16 section, 20 title.
local fonts = {}
local function FontFile()
    local file = ChatFontNormal and ChatFontNormal:GetFont()
    return file or "Fonts\\ARIALN.TTF"
end

local function Font(name, size, r, g, b)
    local fo = fonts[name]
    if fo then return fo end
    fo = CreateFont("PetAutocastSwitchFont" .. name)
    fo:SetFont(FontFile(), size, "")
    fo:SetTextColor(r, g, b)
    fo:SetShadowColor(0, 0, 0, 1)
    fo:SetShadowOffset(1, -1)
    fonts[name] = fo
    return fo
end

local FONT = {
    Title = function() return Font("Title", 20, ACCENT[1], ACCENT[2], ACCENT[3]) end,
    Section = function() return Font("Section", 16, ACCENT[1], ACCENT[2], ACCENT[3]) end,
    Body = function() return Font("Body", 14, 0.92, 0.92, 0.92) end,
    Small = function() return Font("Small", 13, 0.72, 0.72, 0.72) end,
}

------------------------------------------------------------------------------------------------ parts
local function MakeButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetNormalFontObject(Font("Btn", 13, ACCENT[1], ACCENT[2], ACCENT[3]))
    b:SetHighlightFontObject(Font("BtnHi", 13, 1, 1, 1))
    b:SetDisabledFontObject(Font("BtnDis", 13, 0.5, 0.5, 0.5))
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Tip(owner, title, text)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:SetText(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
    GameTooltip:Show()
end

local function TipScripts(widget, title, text)
    widget:SetScript("OnEnter", function(self) Tip(self, title, text) end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A check box at x, y (from the parent's top left). `get` reads the setting, `set` gets the new state. `text` is the
-- label, or a function giving it (refreshed with the window). `tip`: { title, text }.
local function MakeCheck(parent, x, y, text, tip, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    local fs = cb.Text or cb.text
    if not fs then fs = cb:CreateFontString(nil, "OVERLAY") end
    fs:SetFontObject(FONT.Body())
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    if tip then TipScripts(cb, tip[1], tip[2]) end
    checks[#checks + 1] = { cb = cb, fs = fs, get = get, text = text }
    return cb
end

-- A small gray line. `text`: a function giving it (refreshed with the window).
local function MakeNote(parent, x, y, text)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(FONT.Small())
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    notes[#notes + 1] = { fs = fs, text = text }
    return fs
end

-- A section title with a gray line under it and a thin rule; returns the new y and the title.
local function Section(parent, y, text, subText)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(FONT.Section())
    fs:SetPoint("TOPLEFT", 18, -y)
    fs:SetText(text)
    y = y + 20
    local s = parent:CreateFontString(nil, "OVERLAY")
    s:SetFontObject(FONT.Small())
    s:SetPoint("TOPLEFT", 18, -y)
    s:SetWidth(W - 36)
    s:SetJustifyH("LEFT")
    s:SetText(subText)
    y = y + s:GetStringHeight() + 6
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    line:SetPoint("TOPLEFT", 18, -y)
    line:SetSize(W - 36, 1)
    return y + 10, fs
end

-- A card: a light field with the stripe on its left, from y down `height`. Returns both, to resize them later.
local function Card(parent, y, height)
    local bg = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetColorTexture(1, 1, 1, 0.045)
    bg:SetPoint("TOPLEFT", 16, -y)
    bg:SetSize(W - 32, height)
    local stripe = parent:CreateTexture(nil, "BORDER")
    stripe:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    stripe:SetPoint("TOPLEFT", 16, -y)
    stripe:SetSize(3, height)
    return bg, stripe
end

------------------------------------------------------------------------------------------------ the state now

-- Two lines: where you are, the pet, on or off; then what waits and the key.
local function StatusText()
    local kind, place = ns.PlaceHere()
    local here = kind and ("|cffffffff%s|r"):format(place or (kind == "raid" and "a raid"
        or kind == "scenario" and "a scenario" or kind == "pvp" and "a battleground" or kind == "arena" and "an arena"
        or "a dungeon"))
        or (GRAY .. "outside|r")
    local pet = ns.PetName()
    local line1 = ("Here: %s   ·   pet: %s   ·   addon: %s"):format(here,
        pet and ("|cffffffff" .. pet .. "|r") or (GRAY .. "none out|r"),
        ns.db.enabled and (ns.GREEN .. "on|r") or (ns.RED .. "off|r"))
    local l = ns.Plan() or ns.List()
    local saved = ns.SavedList()
    local what
    if #l > 0 then
        what = (l[1].back and "To put back now: " or "To switch now: ") .. "|cffffffff" .. ns.ListText(l) .. "|r"
    elseif #saved > 0 then
        what = "Back after the dungeon: |cffffffff" .. ns.ListText(saved) .. "|r"
    else
        what = GRAY .. "Nothing to switch now|r"
    end
    local key = ns.KeyText()
    return line1, what .. "   ·   " .. (key and ("key: |cffffffff" .. key .. "|r") or (GRAY .. "no key|r"))
end

------------------------------------------------------------------------------------------------ the behavior

local function StanceBox(i)
    if stanceBoxes[i] then return stanceBoxes[i] end
    local r = {}
    local cb = CreateFrame("CheckButton", nil, behavior, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local fs = cb.Text or cb.text
    if not fs then fs = cb:CreateFontString(nil, "OVERLAY") end
    fs:SetFontObject(FONT.Body())
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    -- one choice of these: a click always picks this one (the window then checks only it)
    cb:SetScript("OnClick", function() ns.SetStance(r.token, profile) end)
    cb:SetScript("OnEnter", function(self) Tip(self, "Behavior: " .. (r.label or ""), r.tip) end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.cb, r.fs = cb, fs
    stanceBoxes[i] = r
    return r
end

-- The first line says what the pet does now; under it a box for Leave and for each behavior, side by side; under
-- them a note: orange when a behavior isn't on the pet bar, where the addon can't see or set it.
local function LayoutBehavior()
    local b = ns.StanceRows(profile)
    local now, icon
    for _, o in ipairs(b.options) do
        if o.token == b.now then now, icon = o.label, o.icon end
    end
    local state
    if b.mounted then
        state = "on a mount: Passive for now"
    elseif now then
        state = "now " .. now
    elseif not b.pet then
        state = "no pet out"
    elseif not b.anyOnBar then
        state = ORANGE .. "none on your pet bar"
    else
        state = "now one that isn't on your pet bar"
    end
    behaviorName:SetText(("|T%s:18:18:0:0:64:64:5:59:5:59|t  |cffffffffBehavior|r   %s%s|r"):format(
        tostring(icon or PET_ICON), GRAY, state))
    local problem = ns.BarProblem(b)
    behaviorNote:SetText(problem and (ORANGE .. problem .. "|r")
        or "Only behaviors on your pet bar can be seen and set.")
    local opts = { { label = "Leave", tip = "The addon doesn't change how your pet acts." } }
    for _, o in ipairs(b.options) do
        opts[#opts + 1] = { token = o.token, label = o.label,
            tip = STANCE_TIPS[o.token] and STANCE_TIPS[o.token]:format(Where())
                or (Where() .. " the pet is set to " .. o.label .. ".") }
    end
    local x = 28
    for i, o in ipairs(opts) do
        local r = StanceBox(i)
        r.token, r.label, r.tip = o.token, o.label, o.tip
        r.cb:ClearAllPoints()
        r.cb:SetPoint("TOPLEFT", behavior, "TOPLEFT", x, -(ROW + 4))
        r.fs:SetText(o.label)
        r.cb:SetChecked(b.choice == o.token)
        local w = math.ceil(r.fs:GetStringWidth() or 0)
        r.cb:SetHitRectInsets(0, -(w + 4), 0, 0) -- the label is part of the box
        r.cb:Show()
        x = x + 26 + w + 16 -- room for five: Leave and four behaviors
    end
    for i = #opts + 1, #stanceBoxes do stanceBoxes[i].cb:Hide() end
end

------------------------------------------------------------------------------------------------ the skills

local function SkillRow(i)
    if skillRows[i] then return skillRows[i] end
    local r = { cbs = {} }
    local y = skillsTop + 32 + (i - 1) * ROW -- under the column titles
    r.name = frame:CreateFontString(nil, "OVERLAY")
    r.name:SetFontObject(FONT.Body())
    r.name:SetPoint("TOPLEFT", frame, "TOPLEFT", 28, -(y + 5))
    r.name:SetWidth(COLS[1].x - 40)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    for c, col in ipairs(COLS) do
        local cb = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", frame, "TOPLEFT", col.x, -y)
        local fs = cb.Text or cb.text
        if fs then fs:SetText("") end
        -- one choice of three: a click always picks this one (the window then checks only it)
        cb:SetScript("OnClick", function() if r.skill then ns.SetChoice(r.skill, col.value, profile) end end)
        cb:SetScript("OnEnter", function(self)
            Tip(self, (r.skill or "") .. ": " .. col.label, (col.tip:gsub("%%s", Where())))
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r.cbs[c] = cb
    end
    skillRows[i] = r
    return r
end

-- The rows for the pet's skills and the others with a choice; the card and everything under it follow.
local function LayoutSkills()
    local entries = ns.SkillRows(profile)
    for i, e in ipairs(entries) do
        local r = SkillRow(i)
        r.skill = e.name
        local now = e.now == nil and "not on this pet" or e.now and "now on" or "now off"
        r.name:SetText(("|T%s:18:18:0:0:64:64:5:59:5:59|t  |cffffffff%s|r   %s%s|r"):format(
            tostring(e.icon or QUESTION), e.name, GRAY, now))
        r.name:Show()
        for c, col in ipairs(COLS) do
            r.cbs[c]:SetChecked(e.choice == col.value)
            r.cbs[c]:Show()
        end
    end
    for i = #entries + 1, #skillRows do
        local r = skillRows[i]
        r.skill = nil
        r.name:Hide()
        for _, cb in ipairs(r.cbs) do cb:Hide() end
    end
    if #entries == 0 then emptyFS:Show() else emptyFS:Hide() end
    local height = 32 + math.max(#entries, 1) * ROW + 6
    skillsBg:SetHeight(height)
    skillsStripe:SetHeight(height)
    local bottom = skillsTop + height + 16
    lower:ClearAllPoints()
    lower:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -bottom)
    frame:SetHeight(bottom + lower.height)
end

------------------------------------------------------------------------------------------------ window

-- Everything under the skills card: the options and the foot. It moves down as the skills card grows.
local function BuildLower()
    lower = CreateFrame("Frame", nil, frame)
    lower:SetSize(W, 10)
    local y = Section(lower, 0, "OPTIONS", "The X on the window closes it until you come in again; outside it "
        .. "keeps your pet as it is. In a fight the window fades but still works.")
    local top = y
    y = y + 8
    MakeCheck(lower, 28, y, "Addon on", { "Addon on", "Off: no window, and the key does nothing." },
        function() return ns.db.enabled end, function(v) ns.SetEnabled(v) end)
    y = y + ROW
    MakeCheck(lower, 28, y, "Back as before when you leave",
        { "Back as before", "Before it switches the behavior or a skill, the addon notes how it was. When you leave "
            .. "(a dungeon, a raid, a scenario, a battleground or an arena) the window offers to put it back (one "
            .. "click again). The X there keeps your pet as it is." },
        function() return ns.db.restore end, function(v) ns.Set("restore", v) end)
    y = y + ROW
    MakeCheck(lower, 28, y, "Sound with the window", { "Sound", "The raid warning sound when the window comes up." },
        function() return ns.db.sound end, function(v) ns.Set("sound", v) end)
    y = y + ROW
    MakeCheck(lower, 28, y, "Minimap button",
        { "Minimap button", "Left-click: this window. Right-click: the addon off or back on. Drag: move it round the "
            .. "map." },
        function() return not ns.db.minimapHide end, function(v) ns.MinimapButton.SetShown(v) end)
    y = y + ROW + 2
    MakeNote(lower, 32, y, function()
        local key = ns.KeyText()
        return key and ("Key for the window's icon: |cffffffff" .. key .. "|r (works with the window closed too)")
            or "No key yet: Options, Key Bindings, AddOns, " .. ns.NAME .. "."
    end)
    y = y + 18 + 8
    Card(lower, top, y - top)
    y = y + 16

    -- the foot: the chat commands on the left, the buttons on the right
    local foot = lower:CreateFontString(nil, "OVERLAY")
    foot:SetFontObject(FONT.Small())
    foot:SetPoint("TOPLEFT", 18, -(y + 1))
    foot:SetText("|cffffffff/petauto help|r: all chat commands")
    local previewBtn = MakeButton(lower, "Preview", 90, function() ns.Preview(profile) end)
    previewBtn:SetPoint("TOPRIGHT", -16, -(y - 4))
    TipScripts(previewBtn, "Preview", "Shows the window now as in a dungeon (or a raid, a scenario, a battleground: "
        .. "the tab shown). Its icon really switches them; then the window offers to put them back. Click again to "
        .. "hide it.")
    local resetBtn = MakeButton(lower, "Window to the middle", 170, function() ns.ResetPosition() end)
    resetBtn:SetPoint("RIGHT", previewBtn, "LEFT", -8, 0)
    TipScripts(resetBtn, "Window to the middle", "Puts the window back in the middle of the screen. You can drag it "
        .. "anywhere.")
    lower.height = y + 20 + 14
end

local function Create()
    if frame then return frame end
    local f = CreateFrame("Frame", "PetAutocastSwitchSettings", UIParent, "BackdropTemplate")
    frame = f
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.047, 0.055, 0.075, 0.97)
    f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    tinsert(UISpecialFrames, "PetAutocastSwitchSettings")

    local title = f:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(FONT.Title())
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText(ns.NAME)
    local sub = f:CreateFontString(nil, "OVERLAY")
    sub:SetFontObject(FONT.Small())
    sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 10, 2)
    sub:SetText("your pet in instances and PvP")
    -- one line that ends before the close button (cut with "..." if a big font makes it longer)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    sub:SetWidth(math.max(40, W - 16 - title:GetStringWidth() - 10 - 36))
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- the state now: two lines of the whole width; each stays one line (cut at the end, never wrapped)
    local y = 50
    statusFS = {}
    for i = 1, 2 do
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(FONT.Body())
        fs:SetPoint("TOPLEFT", 18, -(y + (i - 1) * 20))
        fs:SetWidth(W - 36)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        statusFS[i] = fs
    end
    y = y + 46

    y, sectionTitle = Section(f, y, PROFILES[1].title, "How your pet should act there, and what each of its skills "
        .. "should do. Dungeons, raids, scenarios and battlegrounds (arenas too) each have their own. The game lets "
        .. "only you switch them, not an addon: a window comes up, and one click on its icon (or your key) switches "
        .. "them all.")
    local x = 16
    for _, p in ipairs(PROFILES) do
        local b = MakeButton(f, p.label, p.width, function()
            profile = p.key
            UI.Refresh()
        end)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
        b:SetDisabledFontObject(Font("TabOn", 13, 1, 1, 1)) -- the tab shown can't be clicked: white
        TipScripts(b, p.label, p.tip)
        tabs[#tabs + 1] = { button = b, key = p.key }
        x = x + p.width + 8
    end
    y = y + 24 + 10
    behavior = CreateFrame("Frame", nil, f)
    behavior:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    behavior:SetSize(W, BEHAVIOR_H)
    Card(behavior, 0, BEHAVIOR_H)
    behaviorName = behavior:CreateFontString(nil, "OVERLAY")
    behaviorName:SetFontObject(FONT.Body())
    behaviorName:SetPoint("TOPLEFT", behavior, "TOPLEFT", 28, -9)
    behaviorName:SetWidth(W - 56)
    behaviorName:SetJustifyH("LEFT")
    behaviorName:SetWordWrap(false)
    behaviorNote = behavior:CreateFontString(nil, "OVERLAY")
    behaviorNote:SetFontObject(FONT.Small())
    behaviorNote:SetPoint("TOPLEFT", behavior, "TOPLEFT", 28, -(2 * ROW + 6))
    behaviorNote:SetWidth(W - 56)
    behaviorNote:SetJustifyH("LEFT")
    behaviorNote:SetWordWrap(false)
    y = y + BEHAVIOR_H + 10
    skillsTop = y
    skillsBg, skillsStripe = Card(f, y, 40)
    for _, col in ipairs(COLS) do
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(FONT.Small())
        fs:SetPoint("TOP", f, "TOPLEFT", col.x + 12, -(y + 10))
        fs:SetText(col.label)
    end
    emptyFS = f:CreateFontString(nil, "OVERLAY")
    emptyFS:SetFontObject(FONT.Small())
    emptyFS:SetPoint("TOPLEFT", 28, -(y + 37))
    emptyFS:SetText("Call your pet to see its skills.")

    BuildLower()
    f:SetSize(W, y + 300)
    f:SetScript("OnShow", function() UI.Refresh() end)
    f:Hide()
    return f
end

------------------------------------------------------------------------------------------------ refresh
function UI.Refresh()
    if not frame or not frame:IsShown() then return end
    local line1, line2 = StatusText()
    statusFS[1]:SetText(line1)
    statusFS[2]:SetText(line2)
    for _, t in ipairs(tabs) do t.button:SetEnabled(t.key ~= profile) end
    for _, p in ipairs(PROFILES) do
        if p.key == profile then sectionTitle:SetText(p.title) end
    end
    LayoutBehavior()
    LayoutSkills()
    for _, c in ipairs(checks) do
        c.cb:SetChecked(c.get() and true or false)
        c.fs:SetText(type(c.text) == "function" and c.text() or c.text)
        -- the label is part of the box: a click on the text checks it too
        c.cb:SetHitRectInsets(0, -(math.ceil(c.fs:GetStringWidth() or 0) + 4), 0, 0)
    end
    for _, n in ipairs(notes) do n.fs:SetText(n.text()) end
end

function UI.Show()
    Create()
    profile = ns.ProfileHere() or profile -- in a battleground it opens on that tab
    frame:Show()
    UI.Refresh()
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide() else UI.Show() end
end
