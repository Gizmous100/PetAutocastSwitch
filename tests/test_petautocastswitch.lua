-- Runs the addon (every .lua file of the .toc, in its order) against a fake WoW API. The game does not load this
-- file: it is not in the .toc.
-- Usage: luajit tests/test_petautocastswitch.lua [path to the addon's folder]
---@diagnostic disable: undefined-field, param-type-mismatch
local testDir = (arg[0] or ""):match("^(.*)[/\\]") or "."
local addonDir = arg[1] or (testDir .. "/..")
local realPrint = print
---@diagnostic disable-next-line: undefined-global
local loadfile, exit, openFile = loadfile, os.exit, io.open

local printed = {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, " ")
end
local function logHas(text)
    for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
    return false
end

strlower = string.lower
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
SlashCmdList = {}
NUM_PET_ACTION_SLOTS = 10

------------------------------------------------------------------------------------------------ the game state
local S = {}
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
issecretvalue = function(v) return v == SECRET end

-- A hunter's pet bar: the commands are tokens; Growl, Bite and Dash can cast by themselves; Eyes of the Beast
-- stands for a skill that can't.
local function freshBar()
    return {
        { name = "PET_ACTION_ATTACK", tex = "PET_ATTACK_TEXTURE", token = true },
        { name = "PET_ACTION_FOLLOW", tex = "PET_FOLLOW_TEXTURE", token = true, active = true },
        { name = "PET_ACTION_WAIT", tex = "PET_WAIT_TEXTURE", token = true },
        { name = "Growl", tex = 132270, allowed = true, on = true },
        { name = "Bite", tex = 132278, allowed = true, on = true },
        { name = "Dash", tex = 132120, allowed = true, on = false },
        { name = "Eyes of the Beast", tex = 132150 },
        { name = "PET_MODE_ASSIST", tex = "PET_ASSIST_TEXTURE", token = true },
        { name = "PET_MODE_DEFENSIVE", tex = "PET_DEFENSIVE_TEXTURE", token = true, active = true },
        { name = "PET_MODE_PASSIVE", tex = "PET_PASSIVE_TEXTURE", token = true },
    }
end

local function resetState()
    S.time = 1000
    S.inside, S.kind, S.instance = false, "none", nil
    S.pet, S.petDead, S.petName = true, false, "Fang"
    S.bar = freshBar()
    S.barSecret = false      -- the game hides the pet bar's state (a fight can)
    S.combat = false
    S.sounds = 0
    S.key = nil              -- the key bound to the icon
    S.macroBlocked = false   -- the game ignores the macro's commands
    S.commandIgnored = false -- the game ignores /petautocaston and /petautocastoff only (in a dungeon on WoW Forever)
    S.shift = false          -- Shift held: the game's "pick up" key
    S.macrosRun = 0
    S.mounted = false        -- on a mount the game sets the pet to Passive for a while
    S.activeSecret = false   -- the game hides which behavior is on (a fight can)
end
resetState()

local function skill(name)
    for _, e in ipairs(S.bar) do if e.name == name then return e end end
end
-- The behavior a slot is (e.stance when the bar names it some other way), the one the pet has now, and setting it as
-- the game does: one of them on, the others off.
local function stanceOfEntry(e)
    return e.stance or (e.name:find("^PET_MODE_") and e.name) or nil
end
local function stanceIs()
    for _, e in ipairs(S.bar) do if stanceOfEntry(e) and e.active then return stanceOfEntry(e) end end
end
local function setStance(token)
    for _, e in ipairs(S.bar) do
        if stanceOfEntry(e) then e.active = (stanceOfEntry(e) == token) end
    end
end

GetTime = function() return S.time end
IsInInstance = function() return S.inside, S.kind end
GetInstanceInfo = function() return S.instance or "Somewhere", S.kind, 1, "Normal", 5, 0, false, 1 end
InCombatLockdown = function() return S.combat end
IsMounted = function() return S.mounted end
PET_PASSIVE_TEXTURE = "Interface\\Icons\\Ability_Seal" -- the game's global for Passive's picture
PlaySound = function() S.sounds = S.sounds + 1 end
SOUNDKIT = { RAID_WARNING = 8959 }
UnitExists = function(unit) return unit == "pet" and S.pet end
UnitIsDead = function(unit) return unit == "pet" and S.petDead end
UnitName = function(unit) if unit == "pet" and S.pet then return S.petName end end
GetPetActionInfo = function(slot)
    local e = S.bar[slot]
    if not e then return nil end
    if S.barSecret then return SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET end
    local active = e.active or false
    if S.activeSecret and stanceOfEntry(e) then active = SECRET end
    return e.name, e.tex, e.token or false, active, e.allowed or false, e.on or false, 1000 + slot
end
GetBindingKey = function(action)
    if action == "CLICK PetAutocastSwitchButton:LeftButton" then return S.key end
end
GetBindingText = function(key) return key end
GetModifiedClick = function(action) if action == "PICKUPACTION" then return "SHIFT" end end

-- The game's secure commands, as the icon's macro runs them: /petautocaston and /petautocastoff; the behaviors'
-- commands, where /petdefensive does nothing (as on WoW Forever); /click on the pet bar's own buttons (a right-click
-- on a skill switches it each time, a click with Shift held would take it off the bar).
local STANCE_COMMANDS = { petassist = "PET_MODE_ASSIST", petdefensive = false, petpassive = "PET_MODE_PASSIVE" }
local function runMacro(text)
    S.macrosRun = S.macrosRun + 1
    S.clicks = {}
    if S.macroBlocked or type(text) ~= "string" then return end
    for line in text:gmatch("[^\n]+") do
        local cmd, rest = line:match("^/(%S+)%s*(.*)$")
        if cmd == "petautocaston" or cmd == "petautocastoff" then
            local e = skill(rest)
            if e and e.allowed and not S.commandIgnored then e.on = (cmd == "petautocaston") end
        elseif STANCE_COMMANDS[cmd] then
            setStance(STANCE_COMMANDS[cmd])
        elseif cmd == "click" then
            local cond, target = rest:match("^%[([^%]]*)%]%s*(.*)$")
            if cond then rest = not (cond == "nomod:shift" and S.shift) and target or nil end
            if rest then
                S.clicks[#S.clicks + 1] = rest
                local slot = tonumber(rest:match("^PetActionButton(%d+)"))
                local e = slot and S.bar[slot]
                if e and S.shift then
                    S.pickedUp = e.name
                elseif e and stanceOfEntry(e) then
                    setStance(stanceOfEntry(e))
                elseif e and e.allowed and rest:find(" RightButton", 1, true) then
                    e.on = not e.on
                end
            end
        end
    end
end

local timers = {}
C_Timer = { After = function(sec, fn) timers[#timers + 1] = { at = S.time + sec, fn = fn } end }
-- Moves the clock on and runs the timers that came due, in order.
local function advance(sec)
    local target = S.time + sec
    while true do
        local best, bi
        for i, t in ipairs(timers) do
            if t.at <= target and (not best or t.at < best.at) then best, bi = t, i end
        end
        if not best then break end
        table.remove(timers, bi)
        if best.at > S.time then S.time = best.at end
        best.fn()
    end
    S.time = target
end

------------------------------------------------------------------------------------------------ fake widgets
local frames = {}
local Obj = {}
Obj.__index = function(_, key)
    local m = rawget(Obj, key)
    if m ~= nil then return m end
    return function() end
end
local blocked = {}
local objects = {} -- every widget, font strings and textures too
local function newObj(parent, protected)
    local o = setmetatable({ parent = parent or false, scripts = {}, events = {}, shown = true, alpha = 1,
        attrs = {}, protected = protected or false, template = false }, Obj)
    objects[#objects + 1] = o
    -- A frame with a secure child is protected too.
    if protected then
        local p = parent
        while p do p.protected = true; p = p.parent end
    end
    return o
end
local function guard(self, what)
    if self.protected and S.combat then blocked[#blocked + 1] = what end
end
function Obj:RegisterEvent(e) self.events[e] = true end
function Obj:RegisterUnitEvent(e) self.events[e] = true end
function Obj:UnregisterEvent(e) self.events[e] = nil end
function Obj:SetScript(name, fn) self.scripts[name] = fn end
function Obj:GetScript(name) return self.scripts[name] end
function Obj:Show() guard(self, "Show"); self.shown = true end
function Obj:Hide() guard(self, "Hide"); self.shown = false end
function Obj:IsShown() return self.shown end
function Obj:SetAttribute(k, v) guard(self, "SetAttribute"); self.attrs[k] = v end
function Obj:GetAttribute(k) return self.attrs[k] end
function Obj:SetAlpha(a) self.alpha = a end
function Obj:SetText(t) self.text = t end
function Obj:GetText() return self.text end
function Obj:SetTexture(t) self.texture = t end
function Obj:GetPoint() return "CENTER", UIParent, "CENTER", 0, 160 end
function Obj:CreateFontString() return newObj(self) end
function Obj:CreateTexture() return newObj(self) end
function Obj:CreateAnimationGroup() return newObj(self) end
function Obj:CreateAnimation() return newObj(self) end
function Obj:GetParent() return self.parent end
function Obj:GetWidth() return 140 end
function Obj:GetHeight() return 140 end
function Obj:GetCenter() return 500, 400 end
function Obj:GetEffectiveScale() return 1 end
function Obj:GetStringHeight() return 14 end
function Obj:GetStringWidth() return 120 end
function Obj:SetChecked(v) self.checked = v and true or false end
function Obj:GetChecked() return self.checked end
function Obj:SetDesaturated(v) self.desaturated = v and true or false end
function Obj:IsOwned() return false end
-- A click as the game makes it: PreClick, the secure action on one edge (the up one: ActionButtonUseKeyDown off),
-- PostClick. OnClick for plain buttons.
function Obj:Click(mouse, down)
    mouse = mouse or "LeftButton"
    if self.scripts.PreClick then self.scripts.PreClick(self, mouse, down) end
    if self.template == "SecureActionButtonTemplate" then
        if not down and self.attrs.type == "macro" then runMacro(self.attrs.macrotext) end
    elseif self.scripts.OnClick then
        self.scripts.OnClick(self, mouse, down)
    end
    if self.scripts.PostClick then self.scripts.PostClick(self, mouse, down) end
end

UIParent = newObj(nil)
GameTooltip = newObj(UIParent)
Minimap = newObj(UIParent)
UISpecialFrames = {}
GetCursorPosition = function() return 600, 400 end
CreateFont = function() return newObj(nil) end
CreateFrame = function(_, name, parent, template)
    local f = newObj(parent, template == "SecureActionButtonTemplate")
    f.name, f.template = name, template
    if template == "UICheckButtonTemplate" then f.Text = newObj(f) end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

------------------------------------------------------------------------------------------------ load the addon
local ns = {}
do
    local toc = assert(openFile(addonDir .. "/PetAutocastSwitch.toc", "r"))
    for line in toc:lines() do
        line = line:gsub("\r", "")
        if line:match("%.lua$") then
            local chunk = assert(loadfile(addonDir .. "/" .. line))
            chunk("PetAutocastSwitch", ns)
        end
    end
    toc:close()
end
fire("ADDON_LOADED", "PetAutocastSwitch")

------------------------------------------------------------------------------------------------ the checks
local failures, checks = 0, 0
local function check(cond, what)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        realPrint("FAIL: " .. what)
    end
end

local function window() return _G["PetAutocastSwitchFrame"] end
local function shown() return window() ~= nil and window():IsShown() end
local function icon() return _G["PetAutocastSwitchButton"] end
local function macro() return icon().attrs.macrotext end
-- A shown text of the window that has `text` in it.
local function windowSays(text)
    for _, o in ipairs(objects) do
        if o.parent == window() and o.shown and type(o.text) == "string" and o.text:find(text, 1, true) then
            return true
        end
    end
    return false
end
local function closeButton()
    for _, f in ipairs(frames) do
        if f.parent == window() and f.template == "UIPanelCloseButton" then return f end
    end
end
-- A click on the window's icon (or its key): down, then up.
local function clickIcon()
    icon():Click("LeftButton", true)
    icon():Click("LeftButton", false)
    fire("PET_BAR_UPDATE")
    advance(1.5)
end

local function enter(kind, name)
    S.inside, S.kind, S.instance = true, kind or "party", name or "Stratholme"
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(3)
end
local function leave()
    S.inside, S.kind, S.instance = false, "none", nil
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(3)
end

-- 0. Loaded: the icon is there from the start (for the key), the window hidden; the minimap button.
check(icon() ~= nil and icon().template == "SecureActionButtonTemplate", "the icon is a secure button")
check(_G["PetAutocastSwitchMinimapButton"] ~= nil, "minimap button made")
check(BINDING_HEADER_PETAUTOCASTSWITCH == "Pet Autocast Switch", "the key's header")
check(_G["BINDING_NAME_CLICK PetAutocastSwitchButton:LeftButton"] ~= nil, "the key's name")
check(PetAutocastSwitchDB.enabled == true and PetAutocastSwitchDB.restore == true and PetAutocastSwitchDB.raids == nil,
    "defaults: on, back as before (raids have their own choices: no setting for them)")

-- 1. Outside, nothing chosen: nothing.
fire("PLAYER_ENTERING_WORLD", true, false)
advance(3)
check(not shown(), "no window outside")
check(macro() == nil, "the icon does nothing")

-- 2. In a dungeon with nothing chosen: no window, one line saying where to choose.
printed = {}
enter()
check(not shown(), "no window with nothing chosen")
check(logHas("/petauto"), "a line says where to choose the skills")
printed = {}
leave()
enter()
check(not logHas("/petauto"), "that line once a session")

-- 3. Growl off, Dash on, Bite left alone: the window, its rows, the macro, the sound.
S.sounds = 0
ns.SetChoice("Growl", false)
ns.SetChoice("Dash", true)
check(shown(), "window once skills are chosen in a dungeon")
check(macro() == "/petautocastoff Growl\n/petautocaston Dash", "the macro switches Growl off and Dash on")
check(icon().attrs.type == "macro", "the icon runs a macro")
check(S.sounds == 1, "one sound")
check(windowSays("In a dungeon, switch"), "header: in a dungeon")
check(windowSays("Growl") and windowSays("Dash") and not windowSays("Bite"), "rows: Growl and Dash, not Bite")
check(icon().icon.texture == 132270, "the icon shows Growl's picture")
fire("PET_BAR_UPDATE")
advance(1)
check(S.sounds == 1, "no second sound for the same list")

-- 4. Clicked: switched, how they were kept, the window gone, a line says what was switched.
printed = {}
clickIcon()
check(skill("Growl").on == false and skill("Dash").on == true, "Growl off, Dash on")
check(skill("Bite").on == true, "Bite untouched")
check(S.macrosRun == 1, "the macro ran once for the down and up")
check(not shown(), "window gone once switched")
check(macro() == nil, "the icon does nothing now")
check(PetAutocastSwitchCharDB.saved.Growl == true and PetAutocastSwitchCharDB.saved.Dash == false,
    "how they were before is kept")
check(logHas("Growl off, Dash on."), "a line says what was switched")

-- 5. Out of the dungeon: back as before, one click.
S.sounds = 0
leave()
check(shown(), "window out of the dungeon")
check(windowSays("Outside again: back as before"), "header: back as before")
check(macro() == "/petautocaston Growl\n/petautocastoff Dash", "the macro puts them back")
check(S.sounds == 1, "sound with it")
clickIcon()
check(skill("Growl").on == true and skill("Dash").on == false, "back as before")
check(next(PetAutocastSwitchCharDB.saved) == nil, "nothing left to put back")
check(not shown(), "window gone")

-- 6. The X in a dungeon: closed until you come in again; the key still switches them.
enter()
check(shown(), "window again on the next entry")
closeButton():Click()
check(not shown(), "the X closes it")
fire("PET_BAR_UPDATE")
advance(1)
check(not shown(), "it stays closed")
check(macro() == "/petautocastoff Growl\n/petautocaston Dash", "the key still has the macro")
leave()
check(not shown(), "nothing to put back: nothing was switched")
enter()
check(shown(), "back on the next entry")
clickIcon()
check(not shown() and skill("Growl").on == false, "switched")

-- 7. The X out of the dungeon: the skills stay as they are.
leave()
check(shown(), "back as before offered")
printed = {}
closeButton():Click()
check(not shown(), "the X closes it")
check(next(PetAutocastSwitchCharDB.saved) == nil, "nothing to put back any more")
check(logHas("stays as it is"), "a line says it stays")
check(skill("Growl").on == false and skill("Dash").on == true, "the skills unchanged")
fire("PLAYER_ENTERING_WORLD", false, false)
advance(3)
check(not shown(), "not offered again")
-- put them back by hand, as before
skill("Growl").on, skill("Dash").on = true, false

-- 8. Raids and battlegrounds have their own choices (none yet): the dungeon ones don't count there.
enter("raid", "Molten Core")
check(not shown(), "no window in a raid: nothing chosen for it")
ns.SetChoice("Bite", false, "raid")
check(shown() and windowSays("In a raid, switch"), "a raid's own choice: the window")
check(macro() == "/petautocastoff Bite", "only the raid's choice")
ns.SetChoice("Bite", nil, "raid")
check(not shown(), "none again: no window")
S.inside, S.kind = true, "pvp"
fire("PLAYER_ENTERING_WORLD", false, false)
advance(3)
check(not shown(), "no window in a battleground: nothing chosen for it")
leave()

-- 9. A fight: the window and its macro are not touched; the click still works; after the fight it all catches up.
enter()
check(shown(), "window before the fight")
blocked = {}
S.combat = true
fire("PLAYER_REGEN_DISABLED")
check(window().alpha == 0.5, "faded in a fight")
S.barSecret = true
fire("PET_BAR_UPDATE")
advance(1)
check(#blocked == 0, "nothing protected touched in a fight")
check(shown(), "still there in the fight")
printed = {}
icon():Click("LeftButton", true)
icon():Click("LeftButton", false)
fire("PET_BAR_UPDATE")
advance(2)
check(skill("Growl").on == false and skill("Dash").on == true, "the click works in a fight")
check(#blocked == 0, "still nothing protected touched")
check(not logHas("did not switch"), "no wrong line while the bar is hidden")
S.barSecret = false
fire("PET_BAR_UPDATE")
advance(1)
check(window().alpha == 0, "done in the fight: faded out")
check(#blocked == 0, "and not hidden yet")
S.combat = false
fire("PLAYER_REGEN_ENABLED")
check(not shown(), "hidden after the fight")
check(macro() == nil, "the macro cleared after the fight")
leave()
clickIcon()
check(skill("Growl").on == true and skill("Dash").on == false, "back as before")

-- 10. A pet called in a fight: the window waits for the end of it.
S.pet = false
fire("UNIT_PET", "player")
advance(1)
enter()
check(not shown(), "no pet: no window")
blocked = {}
S.combat = true
S.pet = true
fire("UNIT_PET", "player")
advance(1)
check(not shown() and #blocked == 0, "the pet came in a fight: nothing yet")
S.combat = false
fire("PLAYER_REGEN_ENABLED")
check(shown(), "the window after the fight")
-- the pet dies: nothing to switch on a dead pet
S.petDead = true
fire("UNIT_PET", "player")
advance(1)
check(not shown(), "no window for a dead pet")
S.petDead = false
fire("UNIT_PET", "player")
advance(1)
check(shown(), "back once it lives")

-- 11. The game ignores the click: after a second look a line says so (with which way), the window stays.
S.macroBlocked = true
printed = {}
clickIcon()
check(not logHas("did not switch"), "not at the first look: the game may be slow")
advance(2)
check(logHas("did not switch Growl off, Dash on by its command in dungeons. Click the icon again: from now on it "
    .. "right-clicks the skills on the pet bar there."), "a line names what wasn't switched, and what comes next")
check(PetAutocastSwitchDB.barClick.party == true, "in dungeons: right-clicks on the pet bar from now on")
check(shown(), "the window stays")
check(macro() == "/click [nomod:shift] PetActionButton4 RightButton\n/click [nomod:shift] PetActionButton6 RightButton",
    "the macro right-clicks Growl and Dash on the pet bar")
printed = {}
clickIcon()
advance(2)
check(logHas("did not switch Growl off, Dash on. Right-click them on the pet bar."),
    "the right-clicks did nothing either: a line says to right-click them")
check(PetAutocastSwitchDB.barClick.party == true, "still right-clicks in dungeons")
wipe(PetAutocastSwitchDB.barClick) -- (by command again, for what comes next)
fire("PET_BAR_UPDATE")
advance(1)
-- 11b. The game is slow (a lag in a dungeon): it switches them only after the first look. No wrong line then.
printed = {}
clickIcon()
skill("Growl").on, skill("Dash").on = false, true
fire("PET_BAR_UPDATE")
advance(2)
check(logHas("Growl off, Dash on.") and not logHas("did not switch"), "a slow game: no wrong line")
skill("Growl").on, skill("Dash").on = true, false -- as before, for what comes next
fire("PET_BAR_UPDATE")
advance(1)
S.macroBlocked = false
-- 11c. The log: each click (its edge, where, what it asked, the macro), each look after it, and what the game changed
-- on the pet bar. /petauto log shows it; it stays short.
local log = table.concat(PetAutocastSwitchCharDB.log, "\n")
check(log:find("click (LeftButton down) party: asked Growl off, Dash on; macro: /petautocastoff Growl | "
    .. "/petautocaston Dash", 1, true) and log:find("click (LeftButton up) party", 1, true), "the log: the click")
check(log:find("first look: done -; not done Growl off, Dash on", 1, true)
    and log:find("pet bar now: Growl off, Dash on", 1, true)
    and log:find("second look: done Growl off, Dash on; not done -", 1, true),
    "the log: the looks and the game's change")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("log")
check(logHas("the last clicks") and logHas("pet bar now: Growl on, Dash off"), "/petauto log")
S.macroBlocked = true -- (nothing switched: the window stays as it is for what comes next)
for _ = 1, 30 do clickIcon() end
advance(3)
S.macroBlocked = false
wipe(PetAutocastSwitchDB.barClick) -- (by command again, for what comes next)
fire("PET_BAR_UPDATE")
advance(1)
check(#PetAutocastSwitchCharDB.log == 40, "the log keeps the last 40 lines")

-- 11d. In a dungeon the game ignores its commands for the skills (as on WoW Forever), while a right-click on the pet
-- bar works. After the looks a line says so; the next click right-clicks them there. A second click right after
-- doesn't switch them back. In a fight the command only; with Shift held no click (it would take the skill off the
-- bar). Outside and in battlegrounds still by command.
S.commandIgnored = true
check(shown() and macro() == "/petautocastoff Growl\n/petautocaston Dash", "by command at first")
printed = {}
clickIcon()
advance(2)
check(skill("Growl").on == true and logHas("did not switch Growl off, Dash on by its command in dungeons. Click the "
    .. "icon again"), "the command did nothing: a line says so")
check(macro() == "/click [nomod:shift] PetActionButton4 RightButton\n/click [nomod:shift] PetActionButton6 RightButton",
    "now the macro right-clicks them on the pet bar")
printed = {}
icon():Click("LeftButton", true)
icon():Click("LeftButton", false)
check(skill("Growl").on == false and skill("Dash").on == true, "the right-clicks switched them")
check(macro() == "/petautocastoff Growl\n/petautocaston Dash", "right after: no right-clicks in the macro")
icon():Click("LeftButton", true)
icon():Click("LeftButton", false)
check(skill("Growl").on == false and skill("Dash").on == true, "a second click right after doesn't switch them back")
fire("PET_BAR_UPDATE")
advance(4)
check(not shown() and logHas("Growl off, Dash on.") and not logHas("did not switch"), "done: the window gone")
local log2 = table.concat(PetAutocastSwitchCharDB.log, "\n")
check(log2:find("the game's command did nothing in dungeons", 1, true)
    and log2:find("macro: /click [nomod:shift] PetActionButton4 RightButton | ", 1, true), "the log says so")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("the icon right-clicks the skills on the pet bar in dungeons"), "status says so")
S.commandIgnored = false -- outside the commands work
leave()
check(shown() and macro() == "/petautocaston Growl\n/petautocastoff Dash", "outside: back as before by command")
clickIcon()
check(skill("Growl").on == true and skill("Dash").on == false and not shown(), "back as before")
-- a fight: the command only (a second click couldn't be held back there); the right-clicks again after it
S.commandIgnored = true
enter()
check(macro() == "/click [nomod:shift] PetActionButton4 RightButton\n/click [nomod:shift] PetActionButton6 RightButton",
    "in again: right-clicks")
blocked = {}
fire("PLAYER_REGEN_DISABLED") -- (the game still lets addons change it then)
S.combat = true
check(macro() == "/petautocastoff Growl\n/petautocaston Dash", "in a fight: the command only")
fire("PET_BAR_UPDATE")
advance(1)
check(#blocked == 0, "nothing protected touched in the fight")
S.combat = false
fire("PLAYER_REGEN_ENABLED")
check(macro() == "/click [nomod:shift] PetActionButton4 RightButton\n/click [nomod:shift] PetActionButton6 RightButton",
    "after the fight: right-clicks again")
-- Shift held: the click is skipped, nothing is taken off the bar
S.shift = true
printed = {}
clickIcon()
advance(2)
check(S.pickedUp == nil and skill("Growl").on == true, "Shift held: nothing clicked")
check(logHas("did not switch Growl off, Dash on. Right-click them on the pet bar."), "a line says to right-click them")
S.shift = false
clickIcon()
check(skill("Growl").on == false and skill("Dash").on == true and not shown(), "without Shift: done")
-- battlegrounds: still by command
S.commandIgnored = false
ns.SetChoice("Bite", false, "pvp")
enter("pvp", "Warsong Gulch")
check(macro() == "/petautocastoff Bite", "a battleground: by command")
ns.SetChoice("Bite", nil, "pvp")
enter()
leave()
clickIcon()
check(skill("Growl").on == true and skill("Dash").on == false, "back as before again")
wipe(PetAutocastSwitchDB.barClick) -- (by command again, for what comes next)
enter()

-- 12. Off: no window and the key does nothing; on again: back.
printed = {}
ns.SetEnabled(false)
check(not shown() and macro() == nil, "off: no window, no macro")
check(logHas("off."), "a line says it is off")
ns.SetEnabled(true)
check(shown(), "on again: the window")
clickIcon()
leave()
clickIcon()

-- 13. Not back as before: nothing kept, nothing offered after.
ns.Set("restore", false)
enter()
clickIcon()
check(next(PetAutocastSwitchCharDB.saved) == nil, "nothing kept with back-as-before off")
leave()
check(not shown(), "nothing offered after")
skill("Growl").on, skill("Dash").on = true, false
ns.Set("restore", true)

-- 14. Two dungeons before putting them back: how they were outside is kept.
enter()
clickIcon()
leave() -- the window offers to put them back; ignored
enter("party", "Scholomance")
check(not shown(), "already as chosen: no window")
skill("Growl").on = true -- turned on by hand inside
fire("PET_BAR_UPDATE")
advance(1)
check(shown(), "switched by hand: offered again")
clickIcon()
check(PetAutocastSwitchCharDB.saved.Growl == true, "still how it was outside")
leave()
clickIcon()
check(skill("Growl").on == true and skill("Dash").on == false, "back as outside")

-- 15. Preview: the window outside as in a dungeon; the click switches; then back as before is offered.
printed = {}
ns.Preview()
check(shown(), "preview shows the window outside")
check(windowSays("Preview"), "header: preview")
clickIcon()
check(skill("Growl").on == false, "preview's click switched")
check(shown() and windowSays("back as before"), "then back as before is offered")
clickIcon()
check(not shown() and skill("Growl").on == true, "and put back")
ns.Preview()
check(shown(), "preview again")
ns.Preview()
check(not shown(), "again: hidden")

-- 16. The key shows in the window.
S.key = "F8"
enter()
check(windowSays("press F8"), "the window names the key")
leave()

-- 17. The settings window: the pet's three skills, a chosen one not on this pet; a click picks a choice.
ns.SetChoice("Claw", true)
ns.UI.Show()
check(_G["PetAutocastSwitchSettings"]:IsShown(), "settings window shown")
local rowsFound = {}
for _, o in ipairs(objects) do
    if o.parent == _G["PetAutocastSwitchSettings"] and o.shown and type(o.text) == "string" then
        for _, n in ipairs({ "Growl", "Bite", "Dash", "Claw", "Eyes of the Beast" }) do
            if o.text:find("|cffffffff" .. n .. "|r", 1, true) then rowsFound[n] = o.text end
        end
    end
end
check(rowsFound.Growl and rowsFound.Bite and rowsFound.Dash, "rows for the pet's skills")
check(rowsFound.Claw and rowsFound.Claw:find("not on this pet", 1, true), "a chosen skill of another pet")
check(not rowsFound["Eyes of the Beast"], "no row for a skill that can't cast by itself")
-- Bite's row: its "Off" box
local boxes = {}
for _, f in ipairs(frames) do
    if f.parent == _G["PetAutocastSwitchSettings"] and f.template == "UICheckButtonTemplate" and f.shown then
        boxes[#boxes + 1] = f
    end
end
check(#boxes >= 12, "three boxes a row")
-- rows in the bar's order: Growl, Bite, Dash, then Claw; boxes: Leave, On, Off
boxes[6]:Click()
check(PetAutocastSwitchCharDB.skills.Bite == false, "Bite's Off box picks off")
boxes[4]:Click()
check(PetAutocastSwitchCharDB.skills.Bite == nil, "Bite's Leave box leaves it alone")
ns.SetChoice("Claw", nil)
ns.UI.Toggle()

-- 18. Commands.
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("Dash on, Growl off"), "status names the choices")
check(logHas("key: F8"), "status names the key")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("help")
check(logHas("/petauto preview"), "help lists the commands")
SlashCmdList.PETAUTOCASTSWITCH("off")
check(PetAutocastSwitchDB.enabled == false, "/petauto off")
SlashCmdList.PETAUTOCASTSWITCH("on")
check(PetAutocastSwitchDB.enabled == true, "/petauto on")
SlashCmdList.PETAUTOCASTSWITCH("minimap")
check(PetAutocastSwitchDB.minimapHide == true, "/petauto minimap hides it")
SlashCmdList.PETAUTOCASTSWITCH("minimap")
SlashCmdList.PETAUTOCASTSWITCH("")
check(_G["PetAutocastSwitchSettings"]:IsShown(), "/petauto opens the settings")

-- 18b. Just after a loading screen the pet bar may be wrong: what waits to be put back is not forgotten then.
SlashCmdList.PETAUTOCASTSWITCH("")
enter()
clickIcon()
check(PetAutocastSwitchCharDB.saved.Growl == true, "Growl's outside state kept")
skill("Growl").on = true -- the bar reads wrong for a moment after the loading screen
S.inside, S.kind, S.instance = false, "none", nil
fire("PLAYER_ENTERING_WORLD", false, false)
advance(0.5)
check(PetAutocastSwitchCharDB.saved.Growl == true, "not forgotten just after the loading screen")
skill("Growl").on = false -- the real state comes
fire("PET_BAR_UPDATE")
advance(3)
check(shown() and macro() == "/petautocaston Growl\n/petautocastoff Dash", "back as before still offered")
clickIcon()
check(next(PetAutocastSwitchCharDB.saved) == nil and not shown(), "put back")

-- 19. The behavior: Passive in a dungeon, Defensive again after. The game's command and a click on the pet bar's own
-- button for it (here, as on WoW Forever, /petdefensive does nothing and the click does it).
local function anySays(text)
    for _, o in ipairs(objects) do
        if o.shown and type(o.text) == "string" and o.text:find(text, 1, true) then return true end
    end
    return false
end
ns.SetChoice("Growl", nil)
ns.SetChoice("Dash", nil)
ns.SetStance("PET_MODE_PASSIVE")
check(PetAutocastSwitchCharDB.stance == "PET_MODE_PASSIVE", "Passive chosen")
check(not shown(), "outside: no window for the behavior")
S.sounds = 0
enter()
check(shown(), "window for the behavior in a dungeon")
check(macro() == "/petpassive\n/click PetActionButton10 LeftButton 1\n/click PetActionButton10",
    "the macro: /petpassive and a click on the bar's Passive, down and up")
check(windowSays("Behavior:  |cffffffffPassive|r"), "row: Behavior: Passive")
check(icon().icon.texture == "Interface\\Icons\\Ability_Seal", "the icon shows Passive's picture")
check(S.sounds == 1, "sound with it")
printed = {}
clickIcon()
check(stanceIs() == "PET_MODE_PASSIVE", "Passive now")
check(PetAutocastSwitchCharDB.savedStance == "PET_MODE_DEFENSIVE", "Defensive kept, to put back")
check(logHas("Passive."), "a line says so")
check(not shown(), "window gone")
leave()
check(shown() and windowSays("back as before"), "back as before offered")
check(macro() == "/petdefensive\n/click PetActionButton9 LeftButton 1\n/click PetActionButton9",
    "the macro puts Defensive back")
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE", "Defensive again: the click did it")
check(PetAutocastSwitchCharDB.savedStance == nil and not shown(), "nothing left to put back")

-- 19b. Skills and the behavior in one click. The game ignores it: lines say what to click.
ns.SetChoice("Growl", false)
enter()
check(macro() == "/petautocastoff Growl\n/petpassive\n/click PetActionButton10 LeftButton 1\n/click PetActionButton10",
    "skills first, then the behavior")
S.macroBlocked = true
printed = {}
clickIcon()
advance(2)
check(logHas("did not switch Growl off by its command in dungeons. Click the icon again"), "a line names the skill")
check(logHas("did not set your pet to Passive. Click Passive on the pet bar."), "a line says to click Passive")
check(shown(), "the window stays")
wipe(PetAutocastSwitchDB.barClick) -- (by command again, for what comes next)
fire("PET_BAR_UPDATE")
advance(1)
S.macroBlocked = false
printed = {}
clickIcon()
check(skill("Growl").on == false and stanceIs() == "PET_MODE_PASSIVE", "both done")
check(logHas("Growl off, Passive."), "one line for both")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("in a dungeon: Growl off, Passive"), "status names the behavior")
check(logHas("back after the dungeon: Growl on, Defensive"), "status names what goes back")
-- the X out of the dungeon forgets the behavior too
leave()
check(macro() == "/petautocaston Growl\n/petdefensive\n/click PetActionButton9 LeftButton 1\n/click PetActionButton9",
    "both go back in one click")
closeButton():Click()
check(PetAutocastSwitchCharDB.savedStance == nil and next(PetAutocastSwitchCharDB.saved) == nil,
    "the X: nothing to put back")
check(stanceIs() == "PET_MODE_PASSIVE", "the pet stays Passive")
setStance("PET_MODE_DEFENSIVE") -- back by hand
skill("Growl").on = true
ns.SetChoice("Growl", nil)

-- 19c. A fight that hides which behavior is on: nothing touched, the click still works, no wrong line.
enter()
check(shown(), "window before the fight")
blocked = {}
S.combat = true
S.activeSecret = true
fire("PLAYER_REGEN_DISABLED")
fire("PET_BAR_UPDATE")
advance(1)
printed = {}
icon():Click("LeftButton", true)
icon():Click("LeftButton", false)
fire("PET_BAR_UPDATE")
advance(2)
check(stanceIs() == "PET_MODE_PASSIVE", "the click works in the fight")
check(#blocked == 0 and not logHas("did not"), "nothing protected touched, no wrong line")
S.activeSecret = false
S.combat = false
fire("PLAYER_REGEN_ENABLED")
check(not shown() and macro() == nil, "done: gone after the fight")

-- 19d. On a mount the game sets the pet to Passive: no window for that, nothing forgotten or noted wrong.
leave()
check(shown(), "Defensive to put back")
S.mounted = true
setStance("PET_MODE_PASSIVE")
fire("PET_BAR_UPDATE")
advance(1)
check(not shown(), "on a mount: no window for the behavior")
check(PetAutocastSwitchCharDB.savedStance == "PET_MODE_DEFENSIVE", "still Defensive to put back")
S.mounted = false
fire("PET_BAR_UPDATE")
advance(1)
check(shown() and windowSays("Defensive"), "off the mount: offered again")
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE" and PetAutocastSwitchCharDB.savedStance == nil, "Defensive again")
-- inside on a mount: the mount's Passive isn't noted as how it was
ns.SetStance("PET_MODE_ASSIST")
S.mounted = true
setStance("PET_MODE_PASSIVE")
enter()
check(not shown(), "inside on a mount: no window")
S.mounted = false
setStance("PET_MODE_DEFENSIVE")
fire("PET_BAR_UPDATE")
advance(1)
check(shown() and windowSays("Assist"), "off the mount: Assist offered")
clickIcon()
check(stanceIs() == "PET_MODE_ASSIST" and PetAutocastSwitchCharDB.savedStance == "PET_MODE_DEFENSIVE",
    "Assist now, Defensive noted")
leave()
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE", "Defensive again")

-- 19e. A behavior this pet's bar doesn't have: nothing to do. The click follows where the bar has it.
S.bar = freshBar()
table.remove(S.bar, 8) -- no Assist: Defensive is in slot 8, Passive in 9
fire("PET_BAR_UPDATE")
advance(1)
enter()
check(not shown(), "Assist not on this pet's bar: no window")
ns.SetStance("PET_MODE_PASSIVE")
check(macro() == "/petpassive\n/click PetActionButton9 LeftButton 1\n/click PetActionButton9",
    "the click follows the bar's slot")
clickIcon()
leave()
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE", "Defensive again")
S.bar = freshBar()
fire("PET_BAR_UPDATE")
advance(1)

-- 19f. The settings: the behavior card with a box for Leave and each behavior; back as before off forgets it.
local function settingsBox(label)
    for _, f in ipairs(frames) do
        if f.template == "UICheckButtonTemplate" and f.shown and rawget(f, "Text") and f.Text.text == label then
            return f
        end
    end
end
ns.UI.Show()
check(settingsBox("Leave") and settingsBox("Assist") and settingsBox("Defensive") and settingsBox("Passive"),
    "a box for Leave and each behavior")
check(settingsBox("Passive").checked and not settingsBox("Leave").checked, "Passive checked")
check(anySays("now Defensive"), "the card says what the pet does now")
settingsBox("Assist"):Click()
check(PetAutocastSwitchCharDB.stance == "PET_MODE_ASSIST", "Assist's box picks Assist")
check(settingsBox("Assist").checked and not settingsBox("Passive").checked, "only Assist checked")
settingsBox("Leave"):Click()
check(PetAutocastSwitchCharDB.stance == nil, "Leave: the behavior left alone")
S.pet = false
fire("UNIT_PET", "player")
advance(1)
check(settingsBox("Assist") and settingsBox("Passive") and anySays("no pet out"), "no pet: the usual three")
S.pet = true
fire("UNIT_PET", "player")
advance(1)
ns.UI.Toggle()
ns.SetStance("PET_MODE_PASSIVE")
enter()
clickIcon()
ns.Set("restore", false)
check(PetAutocastSwitchCharDB.savedStance == nil, "back as before off: Defensive forgotten")
ns.Set("restore", true)
leave()
check(not shown(), "nothing offered after")
setStance("PET_MODE_DEFENSIVE")
ns.SetStance(nil)

-- A behavior's lines in the icon's macro; the per-character saved table.
local function stanceMacro(cmd, slot)
    return cmd .. "\n/click PetActionButton" .. slot .. " LeftButton 1\n/click PetActionButton" .. slot
end
local c = PetAutocastSwitchCharDB

-- 19g. This game may give the behaviors some other way: not marked as commands, by the game's name ("Defensive")
-- with only the picture's name, or by the game's name alone. They are read all the same. /petauto bar shows the bar.
local function stanceBar(kind)
    local bar = freshBar()
    for _, e in ipairs(bar) do
        local token = e.name:find("^PET_MODE_") and e.name
        if token then
            e.stance = token
            if kind == "nottoken" then
                e.token = false
            elseif kind == "texture" then
                e.token, e.name = nil, token:gsub("^PET_MODE_", ""):lower():gsub("^%l", string.upper)
            elseif kind == "label" then
                e.token, e.tex = nil, 136000
                e.name = token:gsub("^PET_MODE_", ""):lower():gsub("^%l", string.upper)
            end
        end
    end
    return bar
end
PET_MODE_ASSIST, PET_MODE_DEFENSIVE, PET_MODE_PASSIVE = "Assist", "Defensive", "Passive" -- the game's names
for _, kind in ipairs({ "nottoken", "texture", "label" }) do
    S.bar = stanceBar(kind)
    fire("PET_BAR_UPDATE")
    advance(1)
    check(ns.StanceRows().now == "PET_MODE_DEFENSIVE", kind .. ": Defensive read")
    ns.SetStance("PET_MODE_PASSIVE")
    enter()
    check(shown() and macro() == stanceMacro("/petpassive", 10), kind .. ": Passive offered in a dungeon")
    clickIcon()
    check(stanceIs() == "PET_MODE_PASSIVE" and c.savedStance == "PET_MODE_DEFENSIVE", kind .. ": Passive set")
    leave()
    clickIcon()
    check(stanceIs() == "PET_MODE_DEFENSIVE" and c.savedStance == nil, kind .. ": Defensive again")
    ns.SetStance(nil)
end
PET_MODE_ASSIST, PET_MODE_DEFENSIVE, PET_MODE_PASSIVE = nil, nil, nil
S.bar = freshBar()
fire("PET_BAR_UPDATE")
advance(1)
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("bar")
check(logHas("10: PET_MODE_PASSIVE, PET_PASSIVE_TEXTURE, true, false, false, false"), "/petauto bar: each slot")
check(logHas("behaviors read: Assist (slot 8), Defensive (slot 9), Passive (slot 10). On now: Defensive."),
    "/petauto bar: what is read")
S.activeSecret = true
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("bar")
check(logHas("9: PET_MODE_DEFENSIVE, PET_DEFENSIVE_TEXTURE, true, hidden") and logHas("the game hides some"),
    "/petauto bar: a hidden value says so")
S.activeSecret = false
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("behavior now: Defensive."), "status says the behavior now")

-- 19h. No behavior on the pet bar (as one player had: five skills there, slots 9 and 10 empty). The addon can't see
-- or set one then: the settings, status and /petauto bar say so, and how to put them there. A chosen one that isn't on
-- the bar is named.
ns.SetStance("PET_MODE_PASSIVE")
S.bar = freshBar()
for i = 10, 8, -1 do table.remove(S.bar, i) end
fire("PET_BAR_UPDATE")
advance(1)
ns.UI.Show()
ns.UI.Refresh()
check(anySays("none on your pet bar")
    and anySays("None is on your pet bar. Drag them there from the pet's spellbook."), "none on the bar: settings")
check(settingsBox("Passive").checked, "none on the bar: the choice is kept")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("behavior now: not known. None is on your pet bar, so the addon can't see or set it."),
    "none on the bar: status")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("bar")
check(logHas("behaviors read: none. On now: none. None is on your pet bar. Drag them there"),
    "none on the bar: /petauto bar")
S.bar = freshBar()
table.remove(S.bar, 8) -- Defensive and Passive on the bar, not Assist
fire("PET_BAR_UPDATE")
advance(1)
ns.SetStance("PET_MODE_ASSIST")
ns.UI.Refresh()
check(anySays("now Defensive") and anySays("Assist isn't on your pet bar. Drag it there from the pet's spellbook."),
    "a chosen one not on the bar: settings")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("Assist (in a dungeon) isn't on your pet bar, so it can't be set."), "a chosen one not on the bar: status")
ns.SetStance("PET_MODE_PASSIVE")
ns.UI.Refresh()
check(anySays("Only behaviors on your pet bar can be seen and set.") and not anySays("isn't on your pet bar"),
    "all well: the plain note")
setStance("PET_MODE_ASSIST") -- the pet on one that isn't on the bar
fire("PET_BAR_UPDATE")
advance(1)
ns.UI.Refresh()
check(anySays("now one that isn't on your pet bar"), "the pet on one not on the bar")
ns.UI.Toggle()
ns.SetStance(nil)
S.bar = freshBar()
fire("PET_BAR_UPDATE")
advance(1)

-- 20. Battlegrounds and arenas: their own choices. The dungeon ones don't count there, nor these in a dungeon.
ns.SetChoice("Growl", false)
ns.SetStance("PET_MODE_PASSIVE")
ns.SetStance("PET_MODE_ASSIST", "pvp")
ns.SetChoice("Dash", true, "pvp")
check(c.pvpStance == "PET_MODE_ASSIST" and c.pvpSkills.Dash == true and c.skills.Dash == nil
    and c.stance == "PET_MODE_PASSIVE", "the two kept apart")
S.sounds = 0
enter("pvp", "Warsong Gulch")
check(shown() and windowSays("In a battleground, switch"), "window in a battleground")
check(S.sounds == 1, "sound with it")
check(macro() == "/petautocaston Dash\n" .. stanceMacro("/petassist", 8), "the battleground's choices only")
clickIcon()
check(skill("Dash").on and skill("Growl").on and stanceIs() == "PET_MODE_ASSIST", "Dash on, Assist; Growl untouched")
leave()
check(shown() and windowSays("Outside again"), "back as before offered after it")
check(macro() == "/petautocastoff Dash\n" .. stanceMacro("/petdefensive", 9), "the macro puts them back")
clickIcon()
check(not skill("Dash").on and stanceIs() == "PET_MODE_DEFENSIVE", "back")
-- an arena counts as a battleground
enter("arena", "Nagrand Arena")
check(shown() and windowSays("In an arena, switch"), "window in an arena")
check(macro() == "/petautocaston Dash\n" .. stanceMacro("/petassist", 8), "the battleground's choices there too")
clickIcon()
leave()
clickIcon()
-- a dungeon: the dungeon's choices only
enter()
check(macro() == "/petautocastoff Growl\n" .. stanceMacro("/petpassive", 10), "the dungeon's choices only")
-- from the dungeon straight into a battleground: how it was outside is still what goes back
clickIcon()
enter("pvp", "Warsong Gulch")
check(macro() == "/petautocaston Dash\n" .. stanceMacro("/petassist", 8), "then the battleground's choices")
clickIcon()
check(c.savedStance == "PET_MODE_DEFENSIVE" and c.saved.Growl == true and c.saved.Dash == false,
    "how it was outside, kept")
leave()
check(macro() == "/petautocaston Growl\n/petautocastoff Dash\n" .. stanceMacro("/petdefensive", 9),
    "all back as outside")
clickIcon()
check(skill("Growl").on and not skill("Dash").on and stanceIs() == "PET_MODE_DEFENSIVE", "back as outside")

-- 20b. The settings: a tab for each, the title follows it. Preview from the battlegrounds tab. Status names both.
local function button(text)
    for _, f in ipairs(frames) do
        if f.template == "UIPanelButtonTemplate" and rawget(f, "text") == text then return f end
    end
end
ns.UI.Show()
check(anySays("IN A DUNGEON") and settingsBox("Passive").checked, "outside it opens on the dungeons tab")
button("Battlegrounds & arenas"):Click()
check(anySays("IN BATTLEGROUNDS AND ARENAS"), "the title follows the tab")
check(settingsBox("Assist").checked and not settingsBox("Passive").checked, "the battlegrounds' behavior")
settingsBox("Passive"):Click()
check(c.pvpStance == "PET_MODE_PASSIVE" and c.stance == "PET_MODE_PASSIVE", "a box sets the battlegrounds' choice")
settingsBox("Assist"):Click()
check(c.pvpStance == "PET_MODE_ASSIST", "and back to Assist")
local rowFound = false
for _, o in ipairs(objects) do
    if o.parent == _G["PetAutocastSwitchSettings"] and o.shown and type(o.text) == "string"
        and o.text:find("|cffffffffDash|r", 1, true) then rowFound = true end
end
check(rowFound, "the skills shown there too")
button("Preview"):Click()
check(shown() and windowSays("Preview: in a battleground, switch"), "preview of the battlegrounds' choices")
check(macro() == "/petautocaston Dash\n" .. stanceMacro("/petassist", 8), "its macro")
button("Dungeons"):Click()
button("Preview"):Click()
check(shown() and windowSays("Preview: in a dungeon, switch"), "the other tab's Preview shows the dungeon's")
button("Preview"):Click()
check(not shown(), "again: hidden")
ns.UI.Toggle()
enter("pvp", "Warsong Gulch")
ns.UI.Show()
check(anySays("IN BATTLEGROUNDS AND ARENAS"), "in a battleground it opens on that tab")
ns.UI.Toggle()
clickIcon()
leave()
clickIcon()
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("in a dungeon: Growl off, Passive"), "status: the dungeon's choices")
check(logHas("in battlegrounds and arenas: Dash on, Assist"), "status: the battlegrounds' choices")
SlashCmdList.PETAUTOCASTSWITCH("preview bg")
check(shown() and windowSays("Preview: in a battleground"), "/petauto preview bg")
SlashCmdList.PETAUTOCASTSWITCH("preview bg")
check(not shown(), "again: hidden")
ns.SetChoice("Growl", nil)
ns.SetStance(nil)
ns.SetChoice("Dash", nil, "pvp")
ns.SetStance(nil, "pvp")

-- 20c. Raids: their own choices too, on their own tab.
ns.SetChoice("Growl", false)
ns.SetStance("PET_MODE_PASSIVE", "raid")
check(c.raidStance == "PET_MODE_PASSIVE" and c.stance == nil and next(c.raidSkills) == nil, "the raid's kept apart")
enter("raid", "Molten Core")
check(shown() and windowSays("In a raid, switch"), "window in a raid")
check(macro() == stanceMacro("/petpassive", 10), "the raid's choices only")
clickIcon()
check(stanceIs() == "PET_MODE_PASSIVE" and skill("Growl").on, "Passive; Growl untouched")
leave()
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE" and c.savedStance == nil, "back as before after the raid")
ns.UI.Show()
button("Raids"):Click()
check(anySays("IN A RAID") and settingsBox("Passive").checked, "the Raids tab shows the raid's choices")
settingsBox("Leave"):Click()
check(c.raidStance == nil, "Leave there: the raid's behavior left alone")
button("Dungeons"):Click()
check(anySays("IN A DUNGEON") and settingsBox("Leave").checked, "the Dungeons tab: still Leave")
ns.UI.Toggle()
enter("raid", "Molten Core")
ns.UI.Show()
check(anySays("IN A RAID"), "in a raid it opens on that tab")
ns.UI.Toggle()
leave()
ns.SetChoice("Bite", false, "raid")
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("in a dungeon: Growl off.") and logHas("in a raid: Bite off."), "status: each place's choices")
SlashCmdList.PETAUTOCASTSWITCH("preview raid")
check(shown() and windowSays("Preview: in a raid, switch") and macro() == "/petautocastoff Bite",
    "/petauto preview raid")
SlashCmdList.PETAUTOCASTSWITCH("preview raid")
check(not shown(), "again: hidden")
ns.SetChoice("Bite", nil, "raid")
ns.SetChoice("Growl", nil)

-- 20d. Scenarios: their own choices too, on their own tab. They start empty: the dungeon's don't count there.
check(type(c.scenarioSkills) == "table" and next(c.scenarioSkills) == nil and c.scenarioStance == nil,
    "the scenario's start empty")
ns.SetChoice("Growl", false)
enter("scenario", "Brewfest")
check(not shown(), "nothing chosen for scenarios: no window")
ns.SetStance("PET_MODE_ASSIST", "scenario")
check(shown() and windowSays("In a scenario, switch"), "window in a scenario")
check(macro() == stanceMacro("/petassist", 8), "the scenario's choices only")
clickIcon()
check(stanceIs() == "PET_MODE_ASSIST" and skill("Growl").on, "Assist; Growl untouched")
leave()
check(shown() and windowSays("Outside again"), "back as before offered after it")
clickIcon()
check(stanceIs() == "PET_MODE_DEFENSIVE", "Defensive again")
ns.UI.Show()
button("Scenarios"):Click()
check(anySays("IN A SCENARIO") and settingsBox("Assist").checked, "the Scenarios tab shows its choices")
button("Preview"):Click()
check(shown() and windowSays("Preview: in a scenario, switch"), "its Preview")
button("Preview"):Click()
check(not shown(), "again: hidden")
ns.UI.Toggle()
printed = {}
SlashCmdList.PETAUTOCASTSWITCH("status")
check(logHas("in a scenario: Assist."), "status: the scenario's choices")
SlashCmdList.PETAUTOCASTSWITCH("preview scenario")
check(shown() and windowSays("Preview: in a scenario"), "/petauto preview scenario")
SlashCmdList.PETAUTOCASTSWITCH("preview scenario")
check(not shown(), "again: hidden")
ns.SetStance(nil, "scenario")
ns.SetChoice("Growl", nil)

-- The addon loaded again, as after a restart, with these saved settings.
local function reload(charDB, accountDB)
    rawset(_G, "PetAutocastSwitchCharDB", charDB)
    rawset(_G, "PetAutocastSwitchDB", accountDB)
    local ns2 = {}
    local toc = assert(openFile(addonDir .. "/PetAutocastSwitch.toc", "r"))
    for line in toc:lines() do
        line = line:gsub("\r", "")
        if line:match("%.lua$") then assert(loadfile(addonDir .. "/" .. line))("PetAutocastSwitch", ns2) end
    end
    toc:close()
    fire("ADDON_LOADED", "PetAutocastSwitch")
    return PetAutocastSwitchCharDB
end

-- 21. Saved settings with junk in them are cleaned when the addon loads.
do
    local c = reload({ skills = { Growl = "off", Dash = true, [5] = false }, saved = "x", stance = "PET_MODE_PASSIVE",
        savedStance = "Growl", pvpSkills = { Bite = 1, Claw = false }, pvpStance = 3,
        scenarioSkills = { Bite = "x", Dash = true }, scenarioStance = "PET_MODE_ASSIST" }, { raids = false })
    check(c.skills.Growl == nil and c.skills.Dash == true and c.skills[5] == nil, "only true/false choices kept")
    check(type(c.saved) == "table" and next(c.saved) == nil, "a broken saved table made new")
    check(type(c.icons) == "table", "the icons table made")
    check(c.stance == "PET_MODE_PASSIVE" and c.savedStance == nil, "a behavior kept, junk in its place dropped")
    check(c.pvpSkills.Bite == nil and c.pvpSkills.Claw == false and c.pvpStance == nil, "the battlegrounds' too")
    check(c.scenarioSkills.Bite == nil and c.scenarioSkills.Dash == true and c.scenarioStance == "PET_MODE_ASSIST",
        "the scenarios' too")
    check(PetAutocastSwitchDB.enabled == true, "defaults added")
    check(type(PetAutocastSwitchDB.barClick) == "table", "the right-click places' table made")
    reload({}, { barClick = { party = true, raid = "x", moon = true, [3] = true } })
    check(PetAutocastSwitchDB.barClick.party == true and next(PetAutocastSwitchDB.barClick, "party") == nil
        and next(PetAutocastSwitchDB.barClick) == "party", "the right-click places kept, junk dropped")
    check(type(c.raidSkills) == "table" and next(c.raidSkills) == nil and c.raidStance == nil,
        "raids were off before: the raid's choices start empty")
end

-- 21b. From before raids had their own choices: they start as the dungeon's were (raids counted then), once.
do
    local c = reload({ skills = { Growl = false }, stance = "PET_MODE_PASSIVE" }, {})
    check(c.raidSkills.Growl == false and c.raidStance == "PET_MODE_PASSIVE", "the raid's start as the dungeon's")
    check(c.skills.Growl == false and c.stance == "PET_MODE_PASSIVE", "the dungeon's kept")
    c = reload({ skills = { Growl = false }, stance = "PET_MODE_PASSIVE", raidSkills = {} }, {})
    check(next(c.raidSkills) == nil and c.raidStance == nil, "not again once the raid's are there")
end

realPrint(("%d checks, %d failed"):format(checks, failures))
exit(failures == 0 and 0 or 1)
