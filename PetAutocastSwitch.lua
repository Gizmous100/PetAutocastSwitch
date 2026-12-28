-- Pet Autocast Switch: in a dungeon, sets the pet skills you choose to cast by themselves or not (Growl off, for one),
-- and the pet's behavior (Passive, Defensive, Assist). Raids, scenarios, and battlegrounds with arenas, have their
-- own choices.
-- After you leave, it puts them back as they were. The game lets
-- only the player switch them, with a click or a key; an addon can't do it on its own (Midnight's rules, which WoW
-- Forever has). So a window comes up in the middle of the screen, and one click on its icon switches them all. A key
-- can be bound to that icon too.
-- UI.lua is the settings window, Minimap.lua the button on the minimap, Bindings.xml the key.
local ADDON, ns = ...

local NAME = "Pet Autocast Switch"
local BUTTON = "PetAutocastSwitchButton" -- the window's icon; the key clicks it
local BINDING = "CLICK " .. BUTTON .. ":LeftButton"
BINDING_HEADER_PETAUTOCASTSWITCH = NAME
_G["BINDING_NAME_" .. BINDING] = "Switch the pet's skills and behavior now"
ns.NAME, ns.BINDING = NAME, BINDING

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local GREEN, RED = "|cff5ad75a", "|cffff5c5c"
ns.GREEN, ns.RED = GREEN, RED

-- The pet's behaviors are tokens on its bar (PET_MODE_PASSIVE). The game's names and icons for them are its global
-- strings; these when it has none. command: the game's own secure command for it.
local STANCES = {
    PET_MODE_ASSIST = { label = "Assist", icon = "Interface\\Icons\\Ability_Hunter_Pet_Assist",
        command = "/petassist" },
    PET_MODE_DEFENSIVE = { label = "Defensive", icon = "Interface\\Icons\\Ability_Defend", command = "/petdefensive" },
    PET_MODE_PASSIVE = { label = "Passive", icon = "Interface\\Icons\\Ability_Seal", command = "/petpassive" },
    PET_MODE_AGGRESSIVE = { label = "Aggressive", icon = "Interface\\Icons\\Ability_Racial_BloodRage",
        command = "/petaggressive" },
    PET_MODE_DEFENSIVEASSIST = { label = "Defensive Assist", icon = "Interface\\Icons\\Ability_Defend" },
}
local DEFAULT_STANCES = { "PET_MODE_ASSIST", "PET_MODE_DEFENSIVE", "PET_MODE_PASSIVE" } -- in the settings with no pet
-- The pictures' names the pet bar gives for them.
local STANCE_BY_TEXTURE = { PET_ASSIST_TEXTURE = "PET_MODE_ASSIST", PET_DEFENSIVE_TEXTURE = "PET_MODE_DEFENSIVE",
    PET_PASSIVE_TEXTURE = "PET_MODE_PASSIVE", PET_AGGRESSIVE_TEXTURE = "PET_MODE_AGGRESSIVE" }

-- restore: back as before after you leave. (raids, from before raids had their own choices: dungeons' choices in raids
-- too. Read once per character, to start the raids' choices; not changed any more.)
local DEFAULTS = { enabled = true, restore = true, sound = true, minimapHide = false, minimapAngle = 220 }
-- skills: [skill name] = true (on in a dungeon) or false (off); a skill not there is left alone.
-- saved: [skill name] = how it was before the addon switched it in a dungeon (true: on), until it is back so.
-- icons: [skill name] = its icon, for the settings when the pet with it isn't out.
-- stance: the behavior in a dungeon (a token: PET_MODE_PASSIVE), nil to leave it. savedStance: the one before.
-- raidSkills, raidStance: the same for raids; scenarioSkills, scenarioStance: for scenarios; pvpSkills, pvpStance: for
-- battlegrounds and arenas. saved and savedStance are for all of them: how it was outside.
local db, cdb = DEFAULTS, { skills = {}, raidSkills = {}, scenarioSkills = {}, pvpSkills = {}, saved = {}, icons = {} }

local frame, button, header, hint
local lines = {}         -- the window's rows: one font string per skill
local list = {}          -- what the window offers now; its icon's macro does just this
local lastSkills = {}    -- the pet's skills as last read (in a fight the game may hide them)
local lastStances = {}   -- the behaviors on the pet's bar as last read: { token, label, icon, slot }
local stanceNow          -- the behavior the pet has, as last read (nil: none, or no pet)
local pending = false    -- a change waits for the end of the fight
local preview = false    -- the settings' Preview: the window as in one of the PLACES ("dungeon", "pvp"...)
local closedKey          -- the list closed with the X in a dungeon: not shown again until it changes or you come in
local shownKey           -- the list the window showed last (a new one comes with the sound)
local hinted = false     -- the "choose the skills" chat line: once a session
local settleUntil = 0    -- GetTime until which the pet bar may still be wrong after a loading screen
local holding = false    -- just after a click that right-clicked skills on the pet bar: not again until a look
local fighting = false   -- in a fight: no right-clicks on the pet bar (a second click couldn't be held back)
local refresh, queueRefresh, setMacro

------------------------------------------------------------------------------------------------ helpers

local function say(msg)
    print("|cffabd473" .. NAME .. ":|r " .. msg)
end
ns.Say = say

-- A value the game hides from addons (a "secret") can't be compared or tested.
local function plain(v)
    return not (issecretvalue and issecretvalue(v))
end

local function passed(ok, ...)
    if ok then return ... end
    return nil
end

-- The function's results, or nothing when it is missing or fails.
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return passed(pcall(fn, ...))
end

-- A short log of the icon's clicks and of what the game changed on the pet bar, kept with the character's settings
-- (the last LOG_MAX lines): /petauto log shows it, and it is in the saved file after a /reload, for a report.
local LOG_MAX = 40
local function note(text)
    if type(cdb.log) ~= "table" then cdb.log = {} end
    local clock = call(date, "%H:%M:%S") or ""
    cdb.log[#cdb.log + 1] = ("%s (%.1f) %s"):format(clock, call(GetTime) or 0, text)
    while #cdb.log > LOG_MAX do table.remove(cdb.log, 1) end
end

-- The places with their own choices, in the settings' order. skills, stance: their keys in the saved table. where:
-- for the chat. kinds: what the game calls the places (IsInInstance) that count as this one.
local PLACES = {
    { key = "dungeon", skills = "skills", stance = "stance", where = "in a dungeon", kinds = { "party" } },
    { key = "raid", skills = "raidSkills", stance = "raidStance", where = "in a raid", kinds = { "raid" } },
    { key = "scenario", skills = "scenarioSkills", stance = "scenarioStance", where = "in a scenario",
        kinds = { "scenario" } },
    { key = "pvp", skills = "pvpSkills", stance = "pvpStance", where = "in a battleground", all = "in battlegrounds "
        .. "and arenas", kinds = { "pvp", "arena" } },
}
local PLACE, PROFILE_OF = {}, {}
for _, p in ipairs(PLACES) do
    PLACE[p.key] = p
    for _, kind in ipairs(p.kinds) do PROFILE_OF[kind] = p.key end
end
ns.PLACES = PLACES

-- "party", "raid", "scenario", "pvp" (a battleground) or "arena" while you are in one, and its name. nil elsewhere.
local function placeHere()
    local inside, kind = call(IsInInstance)
    if not (plain(inside) and plain(kind)) or not inside or not PROFILE_OF[kind] then return nil end
    local name = call(GetInstanceInfo)
    return kind, (plain(name) and type(name) == "string") and name or nil
end
ns.PlaceHere = placeHere

-- Where the game's own commands may do nothing (in a dungeon on WoW Forever they did): "party", "raid", "scenario",
-- "pvp", "arena", or "outside". The addon then right-clicks the skills on the pet bar there (db.barClick).
local function wayHere()
    return placeHere() or "outside"
end
local WHERE = { party = "in dungeons", raid = "in raids", scenario = "in scenarios", pvp = "in battlegrounds",
    arena = "in arenas", outside = "outside" }

-- "dungeon", "raid", "scenario" or "pvp": whose choices count here. nil outside.
local function profileHere()
    local kind = placeHere()
    return kind and PROFILE_OF[kind] or nil
end
ns.ProfileHere = profileHere

-- The choices for one of the PLACES (the dungeon's when nil): the skills' table and the behavior.
local function choices(profile)
    local p = PLACE[profile] or PLACE.dungeon
    return cdb[p.skills], cdb[p.stance]
end

local function hasPet()
    local yes = call(UnitExists, "pet")
    if not plain(yes) or not yes then return false end
    local dead = call(UnitIsDead, "pet")
    return not (plain(dead) and dead)
end

function ns.PetName()
    if not hasPet() then return nil end
    local name = call(UnitName, "pet")
    return (plain(name) and type(name) == "string") and name or "your pet"
end

-- On a mount the game sets the pet to Passive for a while: its behavior then says nothing about the one you chose.
local function mounted()
    local yes = call(IsMounted)
    return plain(yes) and yes and true or false
end

local function isStance(token)
    return type(token) == "string" and token:find("^PET_MODE_") ~= nil
end

-- "Passive": the game's name for it, as on the pet bar.
local function stanceLabel(token)
    local name = rawget(_G, token)
    if type(name) == "string" and name ~= "" then return name end
    if STANCES[token] then return STANCES[token].label end
    return (token:gsub("^PET_MODE_", ""):lower():gsub("^%l", string.upper))
end

-- Its icon. The bar gives a name for it (PET_PASSIVE_TEXTURE), the game's global holds the picture.
local function stanceIcon(token, texture)
    local icon = type(texture) == "string" and rawget(_G, texture) or nil
    if type(icon) == "string" or type(icon) == "number" then return icon end
    if type(texture) == "number" or (type(texture) == "string" and texture:find("[\\/]")) then return texture end
    return STANCES[token] and STANCES[token].icon or QUESTION
end

-- The behavior a slot of the pet bar is, or nil: by its name (PET_MODE_PASSIVE), by its picture's name
-- (PET_PASSIVE_TEXTURE), or by the game's name for it ("Passive"), whichever this game gives.
local function stanceOf(name, texture)
    if isStance(name) then return name end
    if type(texture) == "string" and STANCE_BY_TEXTURE[texture] then return STANCE_BY_TEXTURE[texture] end
    if type(name) == "string" and name ~= "" then
        for token in pairs(STANCES) do
            if rawget(_G, token) == name then return token end
        end
    end
    return nil
end

-- The behavior on the pet's bar now, as last read: { token, label, icon, slot }, or nil.
local function stanceOnBar(token)
    for _, st in ipairs(lastStances) do
        if st.token == token then return st end
    end
    return nil
end

-- The skills on the pet's bar that can cast by themselves, in the bar's order: { name, icon, on, slot }. Empty with
-- no pet out; nil while the game hides the bar's state (it can in a fight). Reads the behaviors too (lastStances,
-- stanceNow).
local function petSkills()
    if type(GetPetActionInfo) ~= "function" or not hasPet() then
        lastSkills, lastStances, stanceNow = {}, {}, nil
        return lastSkills
    end
    local out, seen, stances, now = {}, {}, {}, nil
    for slot = 1, tonumber(NUM_PET_ACTION_SLOTS) or 10 do
        -- name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled
        local ok, name, texture, isToken, active, allowed, enabled = pcall(GetPetActionInfo, slot)
        if ok then
            if not (plain(name) and plain(isToken) and plain(allowed) and plain(enabled)) then return nil end
            -- Attack, Follow, Stay and the behaviors are tokens. A skill that can't cast by itself has no switch.
            local stance = not allowed and stanceOf(name, plain(texture) and texture or nil) or nil
            if type(name) == "string" and name ~= "" and not seen[name] then
                if stance then
                    if not plain(active) then return nil end
                    seen[name] = true
                    stances[#stances + 1] = { token = stance, label = stanceLabel(stance), slot = slot,
                        icon = stanceIcon(stance, plain(texture) and texture or nil) }
                    if active then now = stance end
                elseif not isToken and allowed then
                    seen[name] = true
                    local icon = (plain(texture) and (type(texture) == "number" or type(texture) == "string"))
                        and texture or nil
                    if icon then cdb.icons[name] = icon end
                    out[#out + 1] = { name = name, icon = icon, on = enabled and true or false, slot = slot }
                end
            end
        end
    end
    -- what changed since the last read, for the log (not a new pet: then nothing was read before)
    local before, changes = {}, {}
    for _, sk in ipairs(lastSkills) do before[sk.name] = sk.on end
    for _, sk in ipairs(out) do
        if before[sk.name] ~= nil and before[sk.name] ~= sk.on then
            changes[#changes + 1] = sk.name .. (sk.on and " on" or " off")
        end
    end
    if now and stanceNow and now ~= stanceNow then changes[#changes + 1] = "behavior " .. stanceLabel(now) end
    if #changes > 0 then note("pet bar now: " .. table.concat(changes, ", ")) end
    lastSkills, lastStances, stanceNow = out, stances, now
    return out
end
ns.PetSkills = petSkills

-- Just after a loading screen the pet bar may still be wrong: nothing is forgotten then.
local function settled()
    return (call(GetTime) or 0) >= settleUntil
end

-- What to switch now: the skills in the bar's order, { name, icon, to (true: on), slot }, then the behavior, { stance =
-- true, name (its label), icon, to (its token), slot (on the bar), from (the one now) }. back: to how it was before
-- the dungeon. nil while the game hides the pet bar's state.
local function plan()
    if not db.enabled then return {} end
    local skills = petSkills()
    if not skills then return nil end
    local out = {}
    local profile = preview or profileHere()
    local inside = profile ~= nil
    local wantSkills, wantStance = choices(profile)
    for _, s in ipairs(skills) do
        if inside then
            local want = wantSkills[s.name]
            if want ~= nil and want ~= s.on then
                out[#out + 1] = { name = s.name, icon = s.icon, to = want, slot = s.slot }
            end
        elseif db.restore and cdb.saved[s.name] ~= nil then
            if cdb.saved[s.name] == s.on then
                -- as it was before: nothing more to do
                if settled() then cdb.saved[s.name] = nil end
            else
                out[#out + 1] = { name = s.name, icon = s.icon, to = cdb.saved[s.name], back = true, slot = s.slot }
            end
        end
    end
    if mounted() then return out end -- the behavior waits until you are off the mount
    local want = inside and wantStance or (not inside and db.restore and cdb.savedStance) or nil
    if want and not inside and want == stanceNow then
        if settled() then cdb.savedStance = nil end
    elseif want and want ~= stanceNow then
        local st = stanceOnBar(want) -- a behavior this pet doesn't have can't be set
        if st then
            out[#out + 1] = { stance = true, name = st.label, icon = st.icon, to = want, slot = st.slot,
                from = stanceNow, back = not inside or nil }
        end
    end
    return out
end
ns.Plan = plan

local function keyOf(l)
    local parts = {}
    for _, it in ipairs(l) do
        parts[#parts + 1] = it.stance and ("@" .. it.to) or (it.name .. (it.to and "+" or "-"))
    end
    return table.concat(parts, ",")
end

-- "Growl off, Claw on, Passive"
local function listText(l)
    local parts = {}
    for _, it in ipairs(l) do
        parts[#parts + 1] = it.stance and it.name or (it.name .. (it.to and " on" or " off"))
    end
    return table.concat(parts, ", ")
end
ns.ListText = listText

-- With the game's "pick up" key held (Shift), a click on the pet bar's button takes the skill off the bar: a
-- condition that skips the click then ("[nomod:shift] ").
local function noPickup()
    local key = call(GetModifiedClick, "PICKUPACTION")
    if not plain(key) or type(key) ~= "string" then return "" end
    key = key:upper()
    if key == "" or key == "NONE" then return "" end
    if key == "SHIFT" or key == "ALT" or key == "CTRL" then return "[nomod:" .. key:lower() .. "] " end
    return "[nomod] "
end

-- The game's own secure commands: run from the icon's click (or its key), they work even in a fight. Each line sets
-- one state, not a toggle, so running them twice does no harm.
-- A skill with it.bar (its slot) is right-clicked on the pet bar instead, as you would: where the command did nothing
-- (in a dungeon on WoW Forever). That right-click switches it each time: one click, once (the bar's button acts on
-- each click, down or up).
-- The behavior: its command, and a click on the pet bar's own button for it. On WoW Forever /petdefensive does
-- nothing (Controller Forever found it) while the click works. The click comes twice, down and up: the bar's button
-- acts on one of them, as the game's "act on key down" setting says.
local function macroOf(l)
    local out = {}
    for _, it in ipairs(l) do
        if it.stance then
            local command = STANCES[it.to] and STANCES[it.to].command
            if command then out[#out + 1] = command end
            if it.slot then
                out[#out + 1] = "/click PetActionButton" .. it.slot .. " LeftButton 1"
                out[#out + 1] = "/click PetActionButton" .. it.slot
            end
        elseif it.bar then
            out[#out + 1] = "/click " .. noPickup() .. "PetActionButton" .. it.bar .. " RightButton"
        else
            out[#out + 1] = (it.to and "/petautocaston " or "/petautocastoff ") .. it.name
        end
    end
    return #out > 0 and table.concat(out, "\n") or nil
end
ns.MacroOf = macroOf

-- The list has a skill right-clicked on the pet bar.
local function barUsed(l)
    for _, it in ipairs(l or {}) do
        if it.bar then return true end
    end
    return false
end

-- The key bound to the icon, as the game shows it ("F8"), or nil.
local function keyText()
    local key = call(GetBindingKey, BINDING)
    if not plain(key) or type(key) ~= "string" or key == "" then return nil end
    local text = call(GetBindingText, key)
    return type(text) == "string" and text ~= "" and text or key
end
ns.KeyText = keyText

------------------------------------------------------------------------------------------------ the click

local clickToken = 0

-- A moment after a click: what the game switched, and what it didn't. The game can take longer (a lag, in a dungeon
-- too): the first look says only what is done and gives back the rest; the last look says what still isn't.
local function confirm(asked, last)
    local skills = petSkills()
    -- hidden in a fight, or the pet is gone: nothing to tell
    if not skills or (#skills == 0 and #lastStances == 0) then
        note((last and "second" or "first") .. " look: " .. (skills and "no pet" or "the bar is hidden"))
        return nil
    end
    local now = {}
    for _, s in ipairs(skills) do now[s.name] = s.on end
    local done, left = {}, {}
    for _, it in ipairs(asked) do
        if it.stance then
            if stanceNow == it.to then
                done[#done + 1] = it
            elseif stanceOnBar(it.to) and not mounted() then
                left[#left + 1] = it
            end
        elseif now[it.name] == it.to then
            done[#done + 1] = it
        elseif now[it.name] ~= nil then
            left[#left + 1] = it
        end
    end
    if #done > 0 then say(listText(done) .. ".") end
    note(("%s look: done %s; not done %s"):format(last and "second" or "first", #done > 0 and listText(done) or "-",
        #left > 0 and listText(left) or "-"))
    if #left == 0 then return nil end
    if not last then return left end
    -- A skill the game's command didn't switch: from now on, here, the icon right-clicks it on the pet bar (as you
    -- would; the next click). One the right-click didn't switch either: you have to.
    local kind = wayHere()
    local byBar, failed, failedStance = {}, {}, nil
    for _, it in ipairs(left) do
        if it.stance then
            failedStance = it.name
        elseif not it.bar and it.slot and type(db.barClick) == "table" and not db.barClick[kind] then
            byBar[#byBar + 1] = it
        else
            failed[#failed + 1] = it
        end
    end
    if #byBar > 0 then
        db.barClick[kind] = true
        note("the game's command did nothing " .. WHERE[kind] .. ": right-clicks on the pet bar there from now on")
        say(("the game did not switch %s by its command %s. Click the icon again: from now on it right-clicks the "
            .. "skills on the pet bar there."):format(listText(byBar), WHERE[kind]))
    end
    if #failed > 0 then
        say(("the game did not switch %s. Right-click %s on the pet bar."):format(listText(failed),
            #failed > 1 and "them" or "it"))
    end
    if failedStance then
        say(("the game did not set your pet to %s. Click %s on the pet bar."):format(failedStance, failedStance))
    end
    return nil
end

-- Before the icon's macro runs: how each skill is now, so it can be put back after the dungeon. Kept only once: a
-- second click, or a second dungeon before you put them back, doesn't overwrite how they were outside.
local function preClick(self, mouse, down)
    note(("click (%s %s%s) %s: asked %s; macro: %s"):format(tostring(mouse), down and "down" or "up",
        InCombatLockdown() and ", in a fight" or "", placeHere() or "outside",
        (self.list and #self.list > 0) and listText(self.list) or "-",
        (type(self.macro) == "string" and self.macro or "none"):gsub("\n", " | ")))
    if not db.restore then return end
    for _, it in ipairs(self.list or {}) do
        if it.back then
            -- already a way back: nothing to note
        elseif it.stance then
            if cdb.savedStance == nil and it.from then cdb.savedStance = it.from end
        elseif cdb.saved[it.name] == nil then
            cdb.saved[it.name] = not it.to
        end
    end
end

local function postClick(self, _, down)
    if not self.list or #self.list == 0 then return end
    -- what was asked, and how (it.bar: right-clicked on the pet bar), as the macro had it when it ran
    local asked = {}
    for i, it in ipairs(self.list) do
        local copy = {}
        for k, v in pairs(it) do copy[k] = v end
        asked[i] = copy
    end
    -- the mouse button (or key) going down and coming up both get here: one check for both
    clickToken = clickToken + 1
    local token = clickToken
    -- A right-click on the bar switches the skill each time. After the up edge (the last one: the macro has run by
    -- then, on whichever edge) the macro leaves it out until the looks below, so a second click can't switch it back.
    if not down and barUsed(asked) and not holding then
        holding = true
        if not InCombatLockdown() then setMacro(list) end
    end
    C_Timer.After(0.3, queueRefresh)
    C_Timer.After(1, function()
        if token ~= clickToken then return end
        local left = confirm(asked, false)
        if not left then holding = false end
        refresh()
        if not left then return end
        C_Timer.After(2, function()
            if token ~= clickToken then return end
            holding = false
            confirm(left, true)
            refresh()
        end)
    end)
end

------------------------------------------------------------------------------------------------ the window

local WIDTH, TOP, LINE, ICON, BOTTOM = 330, 38, 20, 40, 30

local function savePosition()
    local point, _, relPoint, x, y = frame:GetPoint()
    db.point = { point, relPoint, x, y }
end

local function placeFrame()
    frame:ClearAllPoints()
    local p = db.point
    if type(p) == "table" and p[1] then
        frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

-- The X. In a dungeon: closed until the list changes or you come in again (the key still switches them). Out of it:
-- the pet stays as it is now, nothing to put back.
local function closeShown()
    if preview then
        preview = false
    elseif list[1] and list[1].back then
        for _, it in ipairs(list) do
            if it.stance then cdb.savedStance = nil else cdb.saved[it.name] = nil end
        end
        say("your pet stays as it is now.")
    else
        closedKey = keyOf(list)
    end
    if InCombatLockdown() then frame:SetAlpha(0) end -- hidden for real after the fight
    refresh()
end

local function iconEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(NAME, 1, 1, 1)
    local macro = macroOf(self.list or {})
    if macro then
        GameTooltip:AddLine("Click to switch: " .. listText(self.list) .. ".", 0.85, 0.85, 0.85, true)
    end
    local key = keyText()
    GameTooltip:AddLine(key and ("Key: " .. key) or "No key bound: Key Bindings, AddOns.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function buildFrame()
    local f = CreateFrame("Frame", "PetAutocastSwitchFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame = f
    f:SetSize(WIDTH, TOP + ICON + BOTTOM)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition()
    end)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropColor(0.04, 0.04, 0.07, 0.92)
        f:SetBackdropBorderColor(0.67, 0.83, 0.45, 1)
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -12)
    title:SetText(NAME)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", closeShown)

    -- The icon: a secure button that runs the game's /petautocaston and /petautocastoff. It is there from the start
    -- (hidden with the window), so the key works even after the X.
    local b = CreateFrame("Button", BUTTON, f, "SecureActionButtonTemplate")
    button = b
    b:SetSize(ICON, ICON)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -TOP)
    -- The secure template picks the down or up edge itself, following the ActionButtonUseKeyDown setting.
    b:RegisterForClicks("AnyUp", "AnyDown")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local glow = b:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(0.67, 0.83, 0.45)
    glow:SetPoint("CENTER")
    glow:SetSize(ICON * 1.9, ICON * 1.9)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.2)
    fade:SetDuration(0.6)
    pulse:Play()
    b:SetScript("PreClick", preClick)
    b:SetScript("PostClick", postClick)
    b:SetScript("OnEnter", iconEnter)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    header:SetPoint("TOPLEFT", b, "TOPRIGHT", 12, 0)
    header:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    header:SetJustifyH("LEFT")
    header:SetTextColor(0.75, 0.75, 0.75)
    hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
    placeFrame()
    f:Hide()
end

local function hintText()
    local key = keyText()
    return (key and ("Click the icon or press %s. Drag to move."):format(key)
        or "Click the icon. Drag to move. A key can do it too: Key Bindings.")
end

local HEADERS = { party = "In a dungeon, switch", raid = "In a raid, switch", scenario = "In a scenario, switch",
    pvp = "In a battleground, switch", arena = "In an arena, switch" }

-- Out of combat only: the rows for the list.
local function layout(l)
    local kind = placeHere()
    if preview then
        header:SetText("Preview: " .. (PLACE[preview] or PLACE.dungeon).where .. ", switch")
    elseif l[1].back then
        header:SetText("Outside again: back as before")
    else
        header:SetText(HEADERS[kind] or HEADERS.party)
    end
    for i, it in ipairs(l) do
        local fs = lines[i]
        if not fs then
            fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
            fs:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4 - (i - 1) * LINE)
            fs:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
            fs:SetJustifyH("LEFT")
            lines[i] = fs
        end
        if it.stance then
            fs:SetText(("|T%s:18:18:0:0:64:64:5:59:5:59|t Behavior:  |cffffffff%s|r"):format(
                tostring(it.icon or QUESTION), it.name))
        else
            fs:SetText(("|T%s:18:18:0:0:64:64:5:59:5:59|t %s:  %s"):format(tostring(it.icon or QUESTION), it.name,
                it.to and (GREEN .. "on|r") or (RED .. "off|r")))
        end
        fs:Show()
    end
    for i = #l + 1, #lines do lines[i]:Hide() end
    button.icon:SetTexture(l[1].icon or QUESTION)
    hint:SetText(hintText())
    frame:SetHeight(TOP + math.max(ICON, 18 + #l * LINE) + BOTTOM)
end

-- Out of combat only: the icon's macro does what the list says (or nothing). Where the game's command did nothing,
-- the skills are right-clicked on the pet bar (it.bar), but not just after such a click, nor in a fight.
function setMacro(l)
    local bar = not holding and not fighting and type(db.barClick) == "table" and db.barClick[wayHere()]
    for _, it in ipairs(l) do
        if not it.stance then it.bar = (bar and it.slot) or nil end
    end
    local macro = macroOf(l)
    button.list = l
    if button.macro == macro then return end
    button:SetAttribute("type", macro and "macro" or nil)
    button:SetAttribute("macrotext", macro)
    button.macro = macro
end

local function playSound()
    if db.sound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
end

function refresh()
    if not frame then return end
    local l = plan()
    if l and preview and #l == 0 then
        preview = false -- done (or nothing to show): back to what counts here
        l = plan()
    end
    if not l then -- the game hides the pet bar now: everything stays as it is (a look again after the fight)
        if InCombatLockdown() then pending = true end
        if ns.Changed then ns.Changed() end
        return
    end
    -- In a fight the game lets no addon change the window or its icon's macro: that waits for the end of it. A list
    -- done meanwhile fades the window (still there, a click does the same again: no harm).
    if InCombatLockdown() then
        pending = true
        if #l == 0 and frame:IsShown() then frame:SetAlpha(0) end
        if ns.Changed then ns.Changed() end
        return
    end
    pending = false
    list = l
    setMacro(l)
    local key = keyOf(l)
    if #l == 0 or (key == closedKey and not preview) then
        if #l == 0 then shownKey = nil end
        frame:Hide()
    else
        -- the sound when the window comes up with a new list, not when a shown one changes
        if key ~= shownKey and not frame:IsShown() then playSound() end
        shownKey = key
        layout(l)
        frame:SetAlpha(1)
        frame:Show()
    end
    if ns.Changed then ns.Changed() end
end
ns.refresh = function() refresh() end

-- Many events come at once (the pet bar): one check for them all.
local queued = false
function queueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        refresh()
    end)
end

------------------------------------------------------------------------------------------------ settings

-- The settings window and the minimap button show the new state.
function ns.Changed()
    if ns.UI then ns.UI.Refresh() end
    if ns.MinimapButton then ns.MinimapButton.Update() end
end

-- What the list shows now (as last set out of a fight).
function ns.List()
    return list
end

function ns.IsPreview()
    return preview
end

-- For the settings: the pet's skills now, then the others with a choice. { name, icon, now (nil: not on the pet
-- that is out), choice (true on, false off, nil leave it) }. profile: one of the PLACES (nil: the dungeon's).
function ns.SkillRows(profile)
    local chosen = choices(profile)
    local out, seen = {}, {}
    for _, s in ipairs(petSkills() or lastSkills) do
        seen[s.name] = true
        out[#out + 1] = { name = s.name, icon = s.icon, now = s.on, choice = chosen[s.name] }
    end
    local rest = {}
    for name in pairs(chosen) do
        if not seen[name] then rest[#rest + 1] = name end
    end
    table.sort(rest)
    for _, name in ipairs(rest) do
        out[#out + 1] = { name = name, icon = cdb.icons[name], choice = chosen[name] }
    end
    return out
end

-- A skill's choice for dungeons (or another of the PLACES): true on, false off, nil leave it alone.
function ns.SetChoice(name, value, profile)
    if type(name) ~= "string" then return end
    if value ~= nil then value = value and true or false end
    choices(profile)[name] = value
    refresh()
end

-- The behavior for dungeons (or another of the PLACES): a token (PET_MODE_PASSIVE), or nil to leave it alone.
function ns.SetStance(token, profile)
    if token ~= nil and not isStance(token) then return end
    cdb[(PLACE[profile] or PLACE.dungeon).stance] = token
    refresh()
end

-- The game says which behavior is on only for the ones on the pet bar, and the addon sets one by clicking it there.
local SPELLBOOK = " Drag %s there from the pet's spellbook."

-- What to tell when a behavior can't be seen or set: none is on the pet bar, or the chosen one isn't. nil when all
-- is well or no pet is out. b: as ns.StanceRows gives it.
local function barProblem(b)
    if not b.pet then return nil end
    if not b.anyOnBar then return "None is on your pet bar." .. SPELLBOOK:format("them") end
    if b.choice and not b.onBar[b.choice] then
        return stanceLabel(b.choice) .. " isn't on your pet bar." .. SPELLBOOK:format("it")
    end
    return nil
end
ns.BarProblem = barProblem

-- For the settings: the behaviors to choose from (the pet's own; the usual three with no pet out; and a chosen one
-- this pet doesn't have), the one it has now, and the choice. pet: one is out. onBar: [token] = true for the ones on
-- its bar; anyOnBar: some are.
-- { options = { { token, label, icon } }, now, mounted, choice, pet, onBar, anyOnBar }
function ns.StanceRows(profile)
    local _, chosen = choices(profile)
    petSkills()
    local options, seen = {}, {}
    local function add(token, label, icon)
        if seen[token] then return end
        seen[token] = true
        options[#options + 1] = { token = token, label = label or stanceLabel(token), icon = icon or stanceIcon(token) }
    end
    if #lastStances > 0 then
        for _, st in ipairs(lastStances) do add(st.token, st.label, st.icon) end
    else
        for _, token in ipairs(DEFAULT_STANCES) do add(token) end
    end
    if chosen then add(chosen) end
    local onBar = {}
    for _, st in ipairs(lastStances) do onBar[st.token] = true end
    return { options = options, now = (not mounted()) and stanceNow or nil, mounted = mounted(), choice = chosen,
        pet = hasPet(), onBar = onBar, anyOnBar = #lastStances > 0 }
end

-- A list as the window's (for ListText): the skills by name, then the behavior.
local function sortedList(skills, stance)
    local l = {}
    for name, v in pairs(skills) do l[#l + 1] = { name = name, to = v } end
    table.sort(l, function(a, b) return a.name < b.name end)
    if stance then l[#l + 1] = { stance = true, name = stanceLabel(stance), to = stance } end
    return l
end

-- What you chose for dungeons (or another of the PLACES).
function ns.ChosenList(profile)
    return sortedList(choices(profile))
end

-- What goes back after the dungeon: how it was before.
function ns.SavedList()
    return sortedList(cdb.saved, cdb.savedStance)
end

function ns.Set(key, value)
    db[key] = value
    if key == "restore" and not value then -- nothing to put back any more
        wipe(cdb.saved)
        cdb.savedStance = nil
    end
    refresh()
end

-- The minimap button's right-click and /petauto on | off.
function ns.SetEnabled(on)
    db.enabled = on and true or false
    refresh()
    say(db.enabled and "on." or "off. Right-click the minimap button (or /petauto on) to turn it on.")
end

-- The window as in a dungeon (or another of the PLACES) now, wherever you are. Its icon really switches them; after
-- that, outside, the window offers to put them back. Again to hide it.
function ns.Preview(profile)
    profile = PLACE[profile] and profile or "dungeon"
    if preview then
        local was = preview
        preview = false
        refresh()
        if was == profile then return end
    end
    if not db.enabled then
        say("the addon is off. Turn it on first.")
        return
    end
    if not hasPet() then
        say("call your pet first.")
        return
    end
    local skills, stance = choices(profile)
    local where = PLACE[profile].where
    if not next(skills) and not stance then
        say(("choose what your pet does %s first (/petauto)."):format(where))
        return
    end
    if InCombatLockdown() then
        say("not in a fight.")
        return
    end
    preview = profile
    refresh()
    if not preview then say(("nothing to switch: your pet is already as chosen %s."):format(where)) end
end

function ns.ResetPosition()
    db.point = nil
    if frame and not InCombatLockdown() then placeFrame() end
    say("the window is back in the middle of the screen.")
end

------------------------------------------------------------------------------------------------ events

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PET_BAR_UPDATE")
events:RegisterEvent("PET_UI_UPDATE")
events:RegisterEvent("UPDATE_BINDINGS")
pcall(events.RegisterEvent, events, "PLAYER_MOUNT_DISPLAY_CHANGED") -- on or off a mount: the behavior counts again
if events.RegisterUnitEvent then
    events:RegisterUnitEvent("UNIT_PET", "player")
else
    events:RegisterEvent("UNIT_PET")
end

local function loadSettings()
    PetAutocastSwitchDB = type(PetAutocastSwitchDB) == "table" and PetAutocastSwitchDB or {}
    PetAutocastSwitchCharDB = type(PetAutocastSwitchCharDB) == "table" and PetAutocastSwitchCharDB or {}
    db, cdb = PetAutocastSwitchDB, PetAutocastSwitchCharDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    -- The raids' own choices start as the dungeons' were, if raids counted (db.raids, from before): nothing changes.
    if type(cdb.raidSkills) ~= "table" then
        cdb.raidSkills = {}
        if db.raids ~= false and type(cdb.skills) == "table" then
            for name, v in pairs(cdb.skills) do cdb.raidSkills[name] = v end
            cdb.raidStance = cdb.stance
        end
    end
    local tables, stances = { "saved", "icons" }, { "savedStance" }
    for _, p in ipairs(PLACES) do
        tables[#tables + 1] = p.skills
        stances[#stances + 1] = p.stance
    end
    for _, k in ipairs(tables) do
        if type(cdb[k]) ~= "table" then cdb[k] = {} end
    end
    for _, k in ipairs(tables) do
        if k ~= "icons" then
            for name, v in pairs(cdb[k]) do
                if type(name) ~= "string" or type(v) ~= "boolean" then cdb[k][name] = nil end
            end
        end
    end
    for _, k in ipairs(stances) do
        if not isStance(cdb[k]) then cdb[k] = nil end
    end
    if type(cdb.log) ~= "table" then cdb.log = nil end
    -- barClick: [where] = true where the game's command did nothing (wayHere: "party"...), for all characters
    if type(db.barClick) ~= "table" then db.barClick = {} end
    for k, v in pairs(db.barClick) do
        if not WHERE[k] or v ~= true then db.barClick[k] = nil end
    end
    ns.db, ns.cdb = db, cdb
end

-- In a dungeon with a pet whose skills can cast by themselves, and none chosen yet: where to choose them.
local function hintOnce()
    if hinted or next(cdb.skills) or cdb.stance or not db.enabled or profileHere() ~= "dungeon" then return end
    local skills = petSkills()
    if skills and #skills > 0 then
        hinted = true
        say("choose what your pet does in a dungeon: |cffffffff/petauto|r.")
    end
end

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        loadSettings()
        buildFrame()
        if ns.MinimapButton then ns.MinimapButton.Init() end
        events:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Each way in or out is new: a list closed with the X comes back. Checked now and again a moment later, when
        -- the game has settled after the loading screen (the pet's bar comes late).
        preview, closedKey = false, nil
        settleUntil = (call(GetTime) or 0) + 2
        refresh()
        C_Timer.After(2, function()
            refresh()
            hintOnce()
        end)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if frame and frame:IsShown() then frame:SetAlpha(0.5) end -- out of the way in a fight, still clickable
        -- No right-clicks on the pet bar in a fight: the macro can't be changed there, so a second click would
        -- switch the skill back. The game still lets addons change it now, as the fight begins.
        fighting = true
        if button and barUsed(list) and not InCombatLockdown() then
            setMacro(list)
            pending = true
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        fighting = false
        if frame and frame:IsShown() then frame:SetAlpha(1) end
        if pending then refresh() end
    elseif event == "UPDATE_BINDINGS" then
        if hint and frame:IsShown() then hint:SetText(hintText()) end
        if ns.UI then ns.UI.Refresh() end
    elseif event == "UNIT_PET" then
        if plain(arg1) and arg1 == "player" then queueRefresh() end
    else
        queueRefresh()
    end
end)

------------------------------------------------------------------------------------------------ /petauto

local function status()
    local kind, place = placeHere()
    say(("%s. Here: %s. Pet: %s."):format(db.enabled and "On" or "Off",
        kind and (place or kind) or "outside", ns.PetName() or "none"))
    local any = false
    for _, p in ipairs(PLACES) do
        local chosen = ns.ChosenList(p.key)
        if #chosen > 0 then
            any = true
            say((p.all or p.where) .. ": " .. listText(chosen) .. ".")
        end
    end
    if not any then say("nothing chosen yet: |cffffffff/petauto|r.") end
    local l = plan()
    if hasPet() and petSkills() then
        if mounted() then
            say("behavior now: Passive (on a mount).")
        elseif stanceNow then
            say("behavior now: " .. stanceLabel(stanceNow) .. ".")
        elseif #lastStances == 0 then
            say("behavior now: not known. None is on your pet bar, so the addon can't see or set it."
                .. SPELLBOOK:format("the ones you use"))
        else
            say("behavior now: one that isn't on your pet bar.")
        end
        if #lastStances > 0 then
            for _, p in ipairs(PLACES) do
                local token = cdb[p.stance]
                if token and not stanceOnBar(token) then
                    say(("%s (%s) isn't on your pet bar, so it can't be set."):format(stanceLabel(token),
                        p.all or p.where) .. SPELLBOOK:format("it"))
                end
            end
        end
    end
    if not l then
        say("the game hides the pet bar now (a fight).")
    elseif #l > 0 then
        say("to switch now: " .. listText(l) .. ".")
    end
    local back = ns.SavedList()
    if #back > 0 then say("back after the dungeon: " .. listText(back) .. ".") end
    local barWhere = {}
    for _, k in ipairs({ "party", "raid", "scenario", "pvp", "arena", "outside" }) do
        if db.barClick[k] then barWhere[#barWhere + 1] = WHERE[k] end
    end
    if #barWhere > 0 then
        say(("the icon right-clicks the skills on the pet bar %s: the game's command did nothing there. Not in a "
            .. "fight."):format(table.concat(barWhere, ", ")))
    end
    local key = keyText()
    say(key and ("key: " .. key .. ".") or "no key bound (Key Bindings, AddOns, " .. NAME .. ").")
end

-- The pet's bar as the addon reads it, slot by slot: for a report when something isn't read right.
local function showBar()
    if type(GetPetActionInfo) ~= "function" or not hasPet() then
        say("no pet out.")
        return
    end
    local function show(v)
        if not plain(v) then return "hidden" end
        return tostring(v)
    end
    say("the pet bar (name, picture, command, on, can cast by itself, casts by itself):")
    for slot = 1, tonumber(NUM_PET_ACTION_SLOTS) or 10 do
        local ok, name, texture, isToken, active, allowed, enabled = pcall(GetPetActionInfo, slot)
        if not ok then
            print(("  %d: error: %s"):format(slot, tostring(name)))
        elseif name ~= nil then
            print(("  %d: %s, %s, %s, %s, %s, %s"):format(slot, show(name), show(texture), show(isToken), show(active),
                show(allowed), show(enabled)))
        end
    end
    local skills = petSkills()
    if not skills then
        say("the game hides some of it now: nothing is read.")
    else
        local names = {}
        for _, st in ipairs(lastStances) do names[#names + 1] = st.label .. " (slot " .. st.slot .. ")" end
        say("behaviors read: " .. (#names > 0 and table.concat(names, ", ") or "none") .. ". On now: "
            .. (stanceNow and stanceLabel(stanceNow) or "none") .. "."
            .. (#names == 0 and " None is on your pet bar." .. SPELLBOOK:format("them") or ""))
    end
end

-- The log: the last clicks and what the game changed.
local function showLog()
    local log = type(cdb.log) == "table" and cdb.log or {}
    if #log == 0 then
        say("the log is empty. It fills as you click the window's icon.")
        return
    end
    say("the last clicks and what the game changed on the pet bar:")
    for _, line in ipairs(log) do print("  " .. line) end
end

local HELP = {
    "/petauto - the settings",
    "/petauto preview - the window as in a dungeon now (again to hide it)",
    "/petauto preview raid | scenario | bg - the same as in a raid, a scenario or a battleground",
    "/petauto on | off - the addon on or off",
    "/petauto back - put the pet back as it was after a dungeon, or not",
    "/petauto sound - sound on or off",
    "/petauto status - what the addon knows now",
    "/petauto bar - the pet bar as the addon reads it (for a report)",
    "/petauto log - the last clicks and what the game changed (for a report)",
    "/petauto minimap - hide or show the minimap button",
    "/petauto reset - window back in the middle of the screen",
}

SLASH_PETAUTOCASTSWITCH1 = "/petauto"
SLASH_PETAUTOCASTSWITCH2 = "/petautocastswitch"
SlashCmdList.PETAUTOCASTSWITCH = function(msg)
    msg = strlower(strtrim(msg or ""))
    if msg == "" then
        ns.UI.Toggle()
    elseif msg == "preview" or msg == "test" then
        ns.Preview()
    elseif msg == "preview bg" or msg == "test bg" then
        ns.Preview("pvp")
    elseif msg == "preview raid" or msg == "test raid" then
        ns.Preview("raid")
    elseif msg == "preview scenario" or msg == "test scenario" then
        ns.Preview("scenario")
    elseif msg == "on" or msg == "off" then
        ns.SetEnabled(msg == "on")
    elseif msg == "back" then
        ns.Set("restore", not db.restore)
        say(db.restore and "your pet goes back as it was after a dungeon." or "your pet stays as set after a dungeon.")
    elseif msg == "sound" then
        ns.Set("sound", not db.sound)
        say("sound " .. (db.sound and "on." or "off."))
    elseif msg == "minimap" then
        ns.MinimapButton.Toggle()
    elseif msg == "reset" then
        ns.ResetPosition()
    elseif msg == "status" then
        status()
    elseif msg == "bar" then
        showBar()
    elseif msg == "log" then
        showLog()
    else
        say("commands:")
        for _, line in ipairs(HELP) do print("  " .. line) end
    end
end
