local ADDON, ns = ...
local S, W = ns.STYLE, ns.W

-- Big, readable blessing icons on party and raid frames: Blizzard's, HealKit's, and other group
-- frame addons' (ElvUI, Cell, VuhDo, Grid2, HealBot...).
--
-- On each frame, right side, inside the health bar:
--   [blessing]  the blessing you owe this player, with time left.
--               Missing it: red border, pulsing, "!".
--   [hand]      your Freedom / Protection / Sacrifice while it's on them (blue border).
--   [oath]      your Oath of Light, on your Oath target (pink border).
--
-- The icons are plain textures parented to Blizzard's frames and never take mouse input.
-- The one exception: a click spot over the blessing icon casts that player's blessing, in
-- combat too ("Click icon to bless"). It's a secure button set up out of combat, with a fixed
-- place (the blessing icon is always the rightmost), so nothing about it changes in combat.

local stock = {}
local overlays = setmetatable({}, { __mode = "k" })

local frameList = {}
local lastListBuild = -100

local function Enabled() return ns.db and ns.db.frameIcons end
local function Size(f)
    local sz = tonumber(ns.db and ns.db.frameIconSize) or 18
    if f then
        sz = math.min(sz, f:GetHeight()-4, f:GetWidth() * 0.32)
    end
    return math.floor(math.min(sz, 40))
end
local function Anchor()
    return ns.db.iconsLeft and "LEFT" or "RIGHT", ns.db.iconsLeft and 3 or -3
end

-- Group frames from other addons (ElvUI, Cell, VuhDo, Grid2, HealBot, Plexus...). They're found
-- by what they are, not by name lists per addon: a button with a party or raid "unit"
-- attribute that sits in a secure group header, or whose name says it's a group frame.
-- Walking every frame isn't free, so this runs after roster changes or every two minutes, outside combat.
local GROUP_NAMES = { "^ERFPartyHeader", "^ERFPartySelfButton$", "^ERFFlatHeader", "^ERFGroupHeader", "^ElvUF_Party", "^ElvUF_Raid", "^Vd%d", "^VuhDo", "^HealBot", "^Grid2", "^Grid",
                      "^Cell", "^Plexus", "^SUFHeader", "^oUF_.*[Pp]arty", "^oUF_.*[Rr]aid", "^Lime", "^ShadowedUF" }
local thirdParty, lastThirdScan, needThird, lastRoster = {}, 0, true, 0
local function InGroupHeader(f)
    local p = f.GetParent and f:GetParent()
    if not p or not p.GetAttribute then return false end
    local ok, v = pcall(function()
        return p:GetAttribute("showRaid") ~= nil or p:GetAttribute("showParty") ~= nil
            or p:GetAttribute("groupFilter") ~= nil or p:GetAttribute("nameList") ~= nil
    end)
    return ok and v
end
local function GroupButton(f)
    if not f.GetObjectType or f:GetObjectType() ~= "Button" or not f.GetAttribute then return false end
    local u = f:GetAttribute("unit")
    if not ns.Readable(u) or not ns.IsGroupUnit(u) then return false end
    local name = f:GetName() or ""
    if name:find("^PallyPulse") or name:lower():find("preview") then return false end
    if InGroupHeader(f) then return true end
    for _, pat in ipairs(GROUP_NAMES) do if name:find(pat) then return true end end
    return false
end
-- Walking every frame took 250 ms in one go with many addons loaded (a visible freeze), so
-- the walk is spread over several frames: about 2 ms of work per rendered frame.
local walk, walkFound, walkKnown
local function WalkStep()
    if not walk then return end
    local t0 = debugprofilestop and debugprofilestop()
    local f = walk.f
    local n = 0
    while f do
        if not walkKnown[f] then
            local ok, match = pcall(GroupButton, f)
            if ok and match then walkFound[#walkFound + 1] = f end
        end
        local ok, nxt = pcall(EnumerateFrames, f)
        f = ok and nxt or nil
        n = n + 1
        if n % 200 == 0 and (not t0 or debugprofilestop() - t0 > 2) then break end
    end
    walk.f = f
    if not f then
        wipe(thirdParty)
        for i, x in ipairs(walkFound) do thirdParty[i] = x end
        walk, walkFound, walkKnown = nil, nil, nil
        lastListBuild = -100                 -- pick up what the walk found
    end
end
-- Finish a running walk at once (tests, /pulse debug frames).
function ns.FlushFrameWalk() while walk do WalkStep() end end
local function ScanThirdParty(known)
    lastThirdScan = GetTime()
    if not EnumerateFrames or walk or InCombatLockdown() then return end
    local ok, first = pcall(EnumerateFrames)
    if not ok or not first then return end
    walk, walkFound, walkKnown = { f = first }, {}, {}
    for f in pairs(known) do walkKnown[f] = true end
end

-- No need to walk at all when the frames we already know show every group member.
local function Covered(known)
    local seen, n = {}, 0
    for f in pairs(known) do
        if f.IsVisible and f:IsVisible() then
            local u = f.displayedUnit or f.unit
            if not u and f.GetAttribute then
                local ok, v = pcall(f.GetAttribute, f, "unit"); if ok then u = v end
            end
            if ns.Readable(u) and type(u) == "string" and ns.IsGroupUnit(u) then
                local ok, name = pcall(ns.FullName, u)
                if ok and name and ns.Readable(name) and not seen[name] then seen[name] = true; n = n + 1 end
            end
        end
    end
    return n >= #ns.roster
end

-- Every Blizzard unit frame we know how to decorate, if it exists on this client, plus HealKit's
-- and other group frame addons' (above).
local function BuildFrameList()
    if InCombatLockdown() then return end
    wipe(frameList)
    wipe(stock)
    local known = {}
    local function add(f) if f and f.GetObjectType and not known[f] then known[f] = true; frameList[#frameList + 1] = f end end
    for i = 1, 5 do add(_G["CompactPartyFrameMember" .. i]) end
    for i = 1, 40 do add(_G["CompactRaidFrame" .. i]) end
    for g = 1, 8 do for m = 1, 5 do add(_G["CompactRaidGroup" .. g .. "Member" .. m]) end end
    for i = 1, 4 do add(_G["PartyMemberFrame" .. i]) end                         -- classic portrait frames
    if PartyFrame then for i = 1, 4 do add(PartyFrame["MemberFrame" .. i]) end end  -- modern portrait frames
    for _, f in ipairs(frameList) do stock[f] = true end
    -- EllesmereUI uses named secure headers and a separate player button.
    -- Read children only. Never set attributes on another addon's buttons.
    local function header(h, limit)
        if not h or not h.GetAttribute then return end
        for i = 1, limit do
            local ok, child = pcall(h.GetAttribute, h, "child" .. i)
            if ok and type(child) == "table" then add(child) end
        end
    end
    header(_G.ERFPartyHeader, 5)
    header(_G.ERFFlatHeader, 40)
    for i = 1, 8 do header(_G["ERFGroupHeader" .. i], 5) end
    add(_G.ERFPartySelfButton)
    -- HealKit (it hides Blizzard's group frames and keeps its own unit buttons in HealKit.cells;
    -- its preview cells are skipped)
    local hk = _G.HealKit
    if type(hk) == "table" and type(hk.cells) == "table" then
        for _, b in ipairs(hk.cells) do if type(b) == "table" and not b.fake then add(b) end end
    end
    -- Walking every frame is the costly part: only after the roster has been quiet for a few
    -- seconds (not during a raid zoning in), at most every 10 s, and every 2 min otherwise.
    local now = GetTime()
    local since = now - lastThirdScan
    if (needThird and since > 10 and now - lastRoster > 3) or since > 120 then
        needThird = false
        if Covered(known) then lastThirdScan = now else ScanThirdParty(known) end
    end
    for _, f in ipairs(thirdParty) do add(f) end
    for f, o in pairs(overlays) do
        if not known[f] then
            o:Hide()
            if o.click then o.click:EnableMouse(false); o.click.on = false end
        end
    end
    lastListBuild = GetTime()
end

local function FrameUnit(f)
    local u = f.displayedUnit
    if not ns.Readable(u) then return end
    if not u then u = f.unit end
    if not stock[f] and f.GetAttribute then
        local ok, token = pcall(f.GetAttribute, f, "unit")
        if not ok or not ns.Readable(token) then return end
        if token then u = token end
    end
    if not ns.Readable(u) then return end
    if not u and f.GetAttribute then
        local ok, v = pcall(f.GetAttribute, f, "unit")
        if ok then u = v end
    end
    if ns.Readable(u) and ns.IsGroupUnit(u) then return u end
end

-- ---------------------------------------------------------------------------
-- Overlay
-- ---------------------------------------------------------------------------
local function MakeSlot(parent, border)
    local s = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    W.IconSlot(s, Size())
    s:EnableMouse(false)
    s.check:Hide(); s.count:Hide()
    s.strip:SetColorTexture(0, 0, 0, 0)
    s.border = border
    s.bang = W.Text(s, 14, S.bad, "CENTER", S.num, "OUTLINE")
    s.bang:SetPoint("CENTER", 0, 0)
    s.bang:SetText("!")
    s.bang:Hide()
    local ag = s:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.35); a:SetDuration(0.6)
    s.pulse = ag
    s:Hide()
    return s
end

local function GetOverlay(f)
    local o = overlays[f]
    if o then return o end
    o = CreateFrame("Frame", nil, f)
    o:SetAllPoints(f)
    o:EnableMouse(false)
    o:SetFrameLevel((f:GetFrameLevel() or 1) + 8)
    o.bless = MakeSlot(o, S.border)
    o.hand = MakeSlot(o, { 0.30, 0.60, 1.00, 1 })
    o.oath = MakeSlot(o, S.paladin)
    overlays[f] = o
    return o
end

-- Out of combat only: point the click spot at this player and your blessing for them.
local function SetClick(o, f, unit, spell)
    if InCombatLockdown() then return end
    local b = o.click
    -- Any frame, Blizzard's or another addon's: only the icon takes the click, so click
    -- healing on the rest of the frame is untouched (the 1.4.7 behaviour).
    if ns.db.frameIconClick == false or ns.preview or not unit or not spell then
        if b and b.on then b:SetAttribute("type1", nil); b:EnableMouse(false); b.on = false end
        return
    end
    if not b then
        if not spell then return end
        -- parented to Blizzard's frame, not the overlay, so the overlay can still be shown
        -- and hidden in combat
        local ok
        ok, b = pcall(CreateFrame, "Button", nil, f, "SecureActionButtonTemplate")
        if not ok or not b then return end
        b:SetFrameLevel(o:GetFrameLevel() + 2)
        b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
        b:EnableMouse(false)
        o.click = b
    end
    local on = spell and unit and ns.db.frameIconClick ~= false and true or false
    local sz = o.size
    local side, offset = Anchor()
    if b.sz ~= sz or b.side ~= side then
        b:SetSize(sz, sz)
        b:ClearAllPoints()
        b:SetPoint(side, f, side, offset, 0)
        b.side = side
        b.sz = sz
    end
    if b.on ~= on or b.unit ~= unit or b.spell ~= spell then
        b:SetAttribute("type1", on and "spell" or nil)
        b:SetAttribute("spell1", on and spell or nil)
        b:SetAttribute("unit1", on and unit or nil)
        b:SetAttribute("unit", on and unit or nil)      -- keeps mouseover macros working here
        b:EnableMouse(on)
        b.on, b.unit, b.spell = on, unit, spell
    end
end

local function Resize(o, sz)
    for _, s in ipairs({ o.bless, o.hand, o.oath }) do
        s:SetSize(sz, sz)
        s.timer:SetFont(S.num, math.max(9, math.floor(sz * 0.42)), "OUTLINE")
        s.bang:SetFont(S.num, math.floor(sz * 0.7), "OUTLINE")
    end
    o.size = sz
end

-- Lay out the visible slots from the right edge inward, vertically centred.
local function Place(o, slots)
    local side, x = Anchor()
    if InCombatLockdown() and o.side then side, x = o.side, o.offset end
    o.side, o.offset = side, x
    local room = math.floor(o:GetWidth() * 0.50)
    for i, s in ipairs(slots) do
        if i > 1 and math.abs(x) + o.size > room then
            s:Hide()
        else
            s:ClearAllPoints()
            s:SetPoint(side, o, side, x, 0)
            x = x + (x < 0 and -1 or 1) * (o.size + 2)
        end
    end
end

-- far: out of range for your blessing. Shown dim and still, so it's clear a press won't reach.
local function SetSlot(s, icon, left, missing, far)
    local combat = InCombatLockdown()
    if combat then missing = false end
    s.icon:SetTexture(icon or W.QUESTION)
    s.icon:SetDesaturated((missing or far) and true or false)
    s.timer:SetText(combat and (left and ("~" .. W.FormatTime(left)) or "?") or (missing and "" or W.FormatTime(left)))
    -- Small icons have no room for a timer: no text, except "?" when the blessing is unknown.
    if s:GetWidth() < 18 then s.timer:SetText((combat and not left) and "?" or "") end
    s.bang:SetShown(missing and true or false)
    local c = (missing and not far) and S.bad or (far and S.dim) or s.border
    s:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    if missing and not far then
        if not s.pulse:IsPlaying() then s.pulse:Play() end
    else
        s.pulse:Stop()
    end
    s:SetAlpha(far and 0.4 or 1)
    s:Show()
end

local function SpellIcon(name)
    local icon
    pcall(function()
        if C_Spell and C_Spell.GetSpellTexture then icon = C_Spell.GetSpellTexture(name)
        elseif GetSpellTexture then icon = GetSpellTexture(name) end
    end)
    return icon
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------
-- unit token -> roster entry, rebuilt once per refresh pass (was a name search per frame)
local byUnit = {}
local function BuildUnitMap()
    wipe(byUnit)
    for _, e in ipairs(ns.roster) do if e.unit then byUnit[e.unit] = e end end
end
local function EntryForUnit(unit)
    local e = byUnit[unit]
    if e then return e end
    -- tokens like "raid3" vs "party1" for the same player: fall back to the name
    local name = ns.FullName(unit)
    if not name then return nil end
    for _, x in ipairs(ns.roster) do
        if x.name == name then return x end
    end
end

local function UpdateFrame(f)
    local o = overlays[f]
    local unit = f:IsVisible() and FrameUnit(f)
    local e = unit and ns.SafeUnit(UnitExists, unit, false) and EntryForUnit(unit)
    local sz = e and (InCombatLockdown() and o and o.size or Size(f)) or 0
    if not Enabled() or not e or sz < 10 then
        if o then
            o:Hide()
            SetClick(o, f, nil, nil)
        end
        return
    end
    if not o and InCombatLockdown() then return end
    o = GetOverlay(f)
    if o.size ~= sz then Resize(o, sz) end
    o:Show()

    local me = ns.Me()
    local slots = o.slots or {}
    o.slots = slots
    wipe(slots)
    local alive = ns.Eligible(e)

    -- your assigned blessing for this player's class
    local key = ns.KeyFor(me, e)
    if key and ns.BY_KEY[key] and alive then
        local left = ns.MemberRemaining(e, key)
        local far = e.name ~= me and ns.InRange and ns.InRange(ns.BY_KEY[key].single, e.unit) == false
        SetSlot(o.bless, ns.BY_KEY[key].icon, left, not left, far)
        slots[#slots + 1] = o.bless
        if not InCombatLockdown() then
            local single
            if ns.db.frameIconClick ~= false and not e.fake then
                single = select(2, ns.CastNames(key, e.class))
            end
            SetClick(o, f, unit, single)
        end
    else
        o.bless:Hide()
        SetClick(o, f, nil, nil)
    end

    -- your Freedom / Protection / Sacrifice
    local hand = alive and ns.HandActive(e.unit)
    if hand then
        SetSlot(o.hand, SpellIcon(hand), nil, false)
        slots[#slots + 1] = o.hand
    else
        o.hand:Hide()
    end

    -- your Oath of Light
    if ns.oathCap[me] and ns.oath[me] == e.name and alive then
        local _, oleft = ns.OathStatus()
        SetSlot(o.oath, ns.OathIcon(), oleft, not oleft)
        slots[#slots + 1] = o.oath
    else
        o.oath:Hide()
    end

    Place(o, slots)
end

local function UpdateIfWanted(f, units)
    if not units or (f:IsVisible() and units[FrameUnit(f) or ""]) then UpdateFrame(f) end
end

-- units: optional set of unit tokens; only their frames are updated
function ns.RefreshFrameIcons(units)
    if InCombatLockdown() then
        -- Do not create, hide or re-anchor protected click targets during a fight.
        if not Enabled() then return end
    end
    if not Enabled() then
        for f, o in pairs(overlays) do o:Hide(); SetClick(o, f, nil, nil) end
        return
    end
    if GetTime() - lastListBuild > 5 then BuildFrameList() end
    BuildUnitMap()
    for _, f in ipairs(frameList) do
        local ok = pcall(UpdateIfWanted, f, units)
        if not ok and overlays[f] then
            overlays[f]:Hide()
            SetClick(overlays[f], f, nil, nil)
        end
    end
end

local driver = CreateFrame("Frame")
-- Every frame once a second (timers); between those, only the frames of players whose
-- auras changed. Auras on targets, nameplates and pets are ignored.
local elapsed, sinceFull, full = 0, 0, true
local changed = {}
driver:RegisterEvent("GROUP_ROSTER_UPDATE")
driver:RegisterEvent("UNIT_AURA")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
driver:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" then
        if not InCombatLockdown() and ns.IsGroupUnit(unit) then changed[unit] = true end
    else
        lastListBuild = -100                -- frames may have been created or reassigned
        needThird, lastRoster = true, GetTime()
        full = true
    end
end)
driver:SetScript("OnUpdate", function(_, dt)
    if walk then
        if InCombatLockdown() then walk, walkFound, walkKnown = nil, nil, nil; needThird = true
        else WalkStep() end
    end
    elapsed, sinceFull = elapsed + dt, sinceFull + dt
    if elapsed < 0.25 or not ns.db then return end
    elapsed = 0
    if full or sinceFull >= 1 then
        full, sinceFull = false, 0
        wipe(changed)
        ns.RefreshFrameIcons()
    elseif next(changed) then
        ns.RefreshFrameIcons(changed)
        wipe(changed)
    end
end)

-- /pulse frames: list which Blizzard frames were found, for troubleshooting.
function ns.DebugFrames()
    if InCombatLockdown() then ns.Print("Run frame detection after combat.") return end
    needThird, lastThirdScan, lastRoster = true, -100, -100
    BuildFrameList()
    local n = 0
    for _, f in ipairs(frameList) do
        if f:IsVisible() then
            n = n + 1
            local o = overlays[f]
            local mode = o and o.click and o.click.on and "clickable" or "display only"
            ns.Print(("%s  %s  %s  %dpx"):format(f:GetName() or "Anonymous", tostring(FrameUnit(f)), mode, Size(f)))
        end
    end
    if n == 0 then ns.Print("No party/raid frames found.") end
end

