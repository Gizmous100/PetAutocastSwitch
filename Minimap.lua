-- Pet Autocast Switch: the button on the edge of the minimap, made like Rep Reminder's. Left-click opens the
-- settings, right-click turns the addon off or back on (a gray icon: it is off), drag moves it around the map.
-- /petauto minimap hides or shows it. Minimap addons that gather buttons into a drawer pick it up like any other: it
-- is a named Button on the Minimap.
local _, ns = ...

local MB = {}
ns.MinimapButton = MB

local ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local RADIUS_PAD = 5 -- how far outside the map's edge the button's center sits
local button

-- for each quarter of the map (right-top, left-top, right-bottom, left-bottom): round there, or a square corner
local SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function Place(angle)
    if not button or button:GetParent() ~= Minimap then return end -- a drawer addon owns it now
    local a = math.rad(angle)
    local x, y = math.cos(a), math.sin(a)
    local q = 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = "ROUND"
    if GetMinimapShape then
        local ok, s = pcall(GetMinimapShape)
        if ok and type(s) == "string" then shape = s end
    end
    local quads = SHAPES[shape] or SHAPES.ROUND
    local w = Minimap:GetWidth() / 2 + RADIUS_PAD
    local h = Minimap:GetHeight() / 2 + RADIUS_PAD
    if quads[q] then
        x, y = x * w, y * h
    else -- a square corner: follow the edge
        local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
        x = math.max(-w, math.min(x * dw, w))
        y = math.max(-h, math.min(y * dh, h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    if not mx then return end
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    local angle = math.deg(math.atan2(py - my, px - mx)) % 360
    ns.db.minimapAngle = angle
    Place(angle)
end

-- `drag`: the button itself (the compartment menu can't be dragged)
local function ShowTooltip(owner, drag)
    if not GameTooltip then return end
    local db = ns.db
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:SetText(ns.NAME, 0.67, 0.83, 0.45, 1)
    GameTooltip:AddLine("Your pet's skills and behavior in dungeons, raids and battlegrounds", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(" ")
    if db.enabled then
        GameTooltip:AddDoubleLine("Addon", "on", 0.85, 0.85, 0.85, 0.35, 0.84, 0.35)
    else
        GameTooltip:AddDoubleLine("Addon", "off", 0.85, 0.85, 0.85, 1, 0.36, 0.36)
    end
    local any = false
    for _, place in ipairs({ { "dungeon", "in a dungeon" }, { "raid", "in a raid" }, { "pvp", "in battlegrounds" } }) do
        for _, it in ipairs(ns.ChosenList(place[1])) do
            any = true
            if it.stance then
                GameTooltip:AddDoubleLine("Behavior", it.name .. " " .. place[2], 0.85, 0.85, 0.85, 1, 1, 1)
            else
                GameTooltip:AddDoubleLine(it.name, (it.to and "on " or "off ") .. place[2], 0.85, 0.85, 0.85,
                    it.to and 0.35 or 1, it.to and 0.84 or 0.36, it.to and 0.35 or 0.36)
            end
        end
    end
    if not any then GameTooltip:AddLine("Nothing chosen yet", 0.55, 0.55, 0.55) end
    local l = ns.Plan() or ns.List()
    if #l > 0 then
        GameTooltip:AddLine((l[1].back and "To put back now: " or "To switch now: ") .. ns.ListText(l), 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: settings", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Right-click: addon off/on", 0.6, 0.6, 0.6)
    if drag then GameTooltip:AddLine("Drag: move the button   ·   /petauto minimap: hide it", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function OnClick(mouse)
    if mouse == "RightButton" then ns.SetEnabled(not ns.db.enabled) else ns.UI.Toggle() end
end

local function Create()
    local b = CreateFrame("Button", "PetAutocastSwitchMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    if b.SetFixedFrameStrata then b:SetFixedFrameStrata(true) end
    if b.SetFixedFrameLevel then b:SetFixedFrameLevel(true) end
    b:RegisterForClicks("AnyUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("CENTER")

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetPoint("CENTER")
    b.icon = icon

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(self, mouse)
        OnClick(mouse)
        if GameTooltip and GameTooltip:IsOwned(self) then ShowTooltip(self, true) end
    end)
    b:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("CENTER") end)
    b:SetScript("OnEnter", function(self) ShowTooltip(self, true) end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnDragStart", function(self)
        if self:GetParent() ~= Minimap then return end -- inside a drawer: the drawer decides where it goes
        if GameTooltip then GameTooltip:Hide() end
        self:SetScript("OnUpdate", FollowCursor)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        icon:SetPoint("CENTER")
    end)
    return b
end

function MB.Init()
    if button or not Minimap then return end
    button = Create()
    Place(ns.db.minimapAngle)
    if ns.db.minimapHide then button:Hide() end
    MB.Update()
end

-- the icon turns gray while the addon is off; an open tooltip shows the new state
function MB.Update()
    if not button then return end
    button.icon:SetDesaturated(not ns.db.enabled)
    if GameTooltip and GameTooltip:IsOwned(button) then ShowTooltip(button, true) end
end

-- the check box in the window
function MB.SetShown(show)
    ns.db.minimapHide = not show
    if not button then MB.Init() end
    if button then
        if show then button:Show() else button:Hide() end
    end
    ns.Changed()
end

-- /petauto minimap
function MB.Toggle()
    MB.SetShown(ns.db.minimapHide)
    ns.Say(ns.db.minimapHide and "minimap button hidden. |cffffffff/petauto minimap|r shows it again."
        or "minimap button shown.")
end

-- the game's addon menu (the compartment), where the game has it
function PetAutocastSwitch_OnCompartmentClick(_, mouse)
    OnClick(mouse)
end

function PetAutocastSwitch_OnCompartmentEnter(_, menuButton)
    if menuButton then ShowTooltip(menuButton, false) end
end

function PetAutocastSwitch_OnCompartmentLeave()
    if GameTooltip then GameTooltip:Hide() end
end
