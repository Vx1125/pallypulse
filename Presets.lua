local ADDON, ns = ...
local S, W = ns.STYLE, ns.W

-- Presets are stored by paladin *slot* (you first, then the others alphabetically),
-- not by name, so a layout saved in one group can be loaded in another.

local function Copy(t)
    local c = {}
    for k, v in pairs(t or {}) do c[k] = v end
    return c
end

-- Class layouts travel by slot. Raid profiles are keyed by character name.
local function ProfileRow(pal)
    local function Members(src)
        local out = {}
        for _, e in ipairs(ns.roster) do
            if src and src[e.name] then out[e.name] = src[e.name] end
        end
        return out
    end
    return { classes = Copy(ns.assign[pal]), hand = Members(ns.db.override[pal]),
        auto = Members(ns.db.autoOverride[pal]), locks = Copy(ns.db.classHand and ns.db.classHand[pal]),
        aura = ns.AuraFor(pal), oath = ns.oath[pal] }
end

local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function ns.SavePreset(name, raid)
    name = strtrim(name or "")
    if name == "" then return end
    local rows = {}
    for i, pal in ipairs(ns.paladins) do rows[i] = Copy(ns.assign[pal]) end
    ns.db.raidProfiles = ns.db.raidProfiles or {}
    local profile
    if raid then
        profile = {}
        for _, pal in ipairs(ns.paladins) do profile[pal] = ProfileRow(pal) end
    end
    ns.db.raidProfiles[name] = profile
    ns.db.presets[name] = rows
    ns.db.activePreset = name
    if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The preset loaded or saved last, and whether the assignments still match it.
function ns.ActivePreset()
    local name = ns.db.activePreset
    local rows = name and ns.db.presets[name]
    if not rows then return nil end
    local profile = ns.db.raidProfiles and ns.db.raidProfiles[name]
    if #rows ~= #ns.paladins then return name, false end
    if profile then
        for _, pal in ipairs(ns.paladins) do
            if not Same(profile[pal], ProfileRow(pal)) then return name, false end
        end
        return name, true
    end
    for i, pal in ipairs(ns.paladins) do
        local want, have = rows[i] or {}, ns.assign[pal] or {}
        for class, key in pairs(want) do if have[class] ~= key then return name, false end end
        for class, key in pairs(have) do if want[class] ~= key then return name, false end end
    end
    return name, true
end

function ns.LoadPreset(name)
    local rows = ns.db.presets[name]
    if not rows then return end
    local profile = ns.db.raidProfiles and ns.db.raidProfiles[name]
    ns.db.classHand = ns.db.classHand or {}
    local applied = 0
    for i, pal in ipairs(ns.paladins) do
        local saved = profile and profile[pal]
        local row = rows[i]
        if profile then row = saved and saved.classes end
        if row and ns.CanEditRow(pal) then
            local caps = ns.caps[pal]
            ns.assign[pal] = {}
            for class, key in pairs(row) do
                -- never hand a paladin a blessing they are known not to have
                if ns.BY_KEY[key] and (not caps or caps[key]) then
                    ns.assign[pal][class] = key
                end
            end
            ns.db.autoOverride[pal] = {}
            ns.db.classHand[pal] = Copy(saved and saved.locks)
            if saved then
                local hand = ns.db.override[pal] or {}
                for _, e in ipairs(ns.roster) do
                    local k, a = saved.hand[e.name], saved.auto[e.name]
                    hand[e.name] = (k == "NONE" or (ns.BY_KEY[k] and (not caps or caps[k]))) and k or nil
                    if ns.BY_KEY[a] and (not caps or caps[a]) then ns.db.autoOverride[pal][e.name] = a end
                end
                ns.db.override[pal] = hand
                ns.SetAura(pal, ns.AURA_BY_KEY[saved.aura] and saved.aura or nil, true)
                ns.oath[pal] = saved.oath and ns.UnitForName(saved.oath) and saved.oath or nil
                if pal == ns.Me() then ns.db.oathAutoPick = nil end
            else
                -- Pin the layout against later automatic spec replans. Keep explicit exceptions.
                for class in pairs(ns.assign[pal]) do ns.db.classHand[pal][class] = true end
            end
            ns.BroadcastRow(pal)
            ns.BroadcastOverrides(pal)
            applied = applied + 1
        end
    end
    if applied == 0 then ns.Print("No matching editable paladins.") return end
    ns.db.activePreset = name
    ns.dirty = true
    if ns.OnAssignmentsChanged then ns.OnAssignmentsChanged() end
end

function ns.DeletePreset(name)
    ns.db.presets[name] = nil
    if ns.db.raidProfiles then ns.db.raidProfiles[name] = nil end
    if ns.db.activePreset == name then ns.db.activePreset = nil end
    if ns.RefreshWindow then ns.RefreshWindow() end
end

StaticPopupDialogs["PALLYPULSE_SAVE_PRESET"] = {
    text = "Preset name:",
    button1 = ACCEPT,
    button2 = CANCEL,
    hasEditBox = 1,
    maxLetters = 24,
    OnAccept = function(self)
        local eb = self.editBox or self.EditBox
        ns.SavePreset(eb:GetText(), self.data == "raid")
    end,
    EditBoxOnEnterPressed = function(self)
        local parent = self:GetParent()
        ns.SavePreset(self:GetText(), parent.data == "raid")
        parent:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- ---------------------------------------------------------------------------
-- Popup menu
-- ---------------------------------------------------------------------------
local menu
local ITEM_H, MENU_W = 24, 220

local function SortedNames()
    local names = {}
    for name in pairs(ns.db.presets) do names[#names + 1] = name end
    table.sort(names)
    return names
end

local function GetItem(i)
    local it = menu.items[i]
    if it then return it end
    it = CreateFrame("Frame", nil, menu)
    it:SetSize(MENU_W - 12, ITEM_H)
    it.load = W.Button(it, "", MENU_W - 12 - ITEM_H - 4, ITEM_H, function()
        ns.LoadPreset(it.name); menu:Hide()
    end)
    it.load:SetPoint("LEFT")
    it.load.label:SetJustifyH("LEFT")
    it.load.label:ClearAllPoints(); it.load.label:SetPoint("LEFT", 8, 0); it.load.label:SetPoint("RIGHT", -8, 0)
    it.load.label:SetWordWrap(false)
    it.del = W.Button(it, "x", ITEM_H, ITEM_H, function()
        ns.DeletePreset(it.name); ns.RefreshPresetMenu()
    end)
    it.del:SetPoint("RIGHT")
    W.Tip(it.del, function(t) t:AddLine("Delete", 1, 0.5, 0.5) end)
    menu.items[i] = it
    return it
end

function ns.RefreshPresetMenu()
    if not menu then return end
    local names = SortedNames()
    for _, it in ipairs(menu.items) do it:Hide() end
    local y = -8
    for i, name in ipairs(names) do
        local it = GetItem(i)
        it.name = name
        local active, same = ns.ActivePreset()
        local profile = ns.db.raidProfiles and ns.db.raidProfiles[name]
        local match = profile and #ns.paladins > 0 and #ns.db.presets[name] == #ns.paladins
        if match then
            for _, pal in ipairs(ns.paladins) do if not profile[pal] then match = false break end end
        end
        it.load.label:SetText((match and "|T" .. W.READY .. ":12|t " or (profile and "Raid • " or "")) .. name)
        it.load.keepColor = name == active
        it.load.label:SetTextColor(unpack(name == active and (same and S.gold or S.warn) or S.text))
        it:ClearAllPoints(); it:SetPoint("TOPLEFT", 6, y)
        it:Show()
        y = y - (ITEM_H + 2)
    end
    menu.empty:SetShown(#names == 0)
    if #names == 0 then y = y - 18 end
    menu.save:ClearAllPoints()
    menu.save:SetPoint("TOPLEFT", 6, y - 2)
    menu:SetHeight(-y + ITEM_H * 2 + 16)
end

local function Build()
    menu = W.Panel(UIParent, MENU_W, 80)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:Hide()
    menu.items = {}
    menu.empty = W.Text(menu, 11, S.dim, "CENTER")
    menu.empty:SetPoint("TOP", 0, -10); menu.empty:SetWidth(MENU_W - 16)
    menu.empty:SetText("No presets")
    menu.save = W.Button(menu, "Save class layout...", MENU_W - 12, ITEM_H, function()
        menu:Hide()
        StaticPopup_Show("PALLYPULSE_SAVE_PRESET")
    end, true)
    local raid = W.Button(menu, "Save raid profile...", MENU_W - 12, ITEM_H, function()
        menu:Hide()
        StaticPopup_Show("PALLYPULSE_SAVE_PRESET", nil, nil, "raid")
    end)
    raid:SetPoint("TOPLEFT", menu.save, "BOTTOMLEFT", 0, -3)
    W.Tip(menu.save, function(t) t:AddLine("By slot. Keeps manual exceptions and clears automatic ones.", 1, 1, 1, true) end)
    W.Tip(raid, function(t) t:AddLine("By name. Includes exceptions, auras and Oath targets.", 1, 1, 1, true) end)
    W.AutoClose(menu)
end

function ns.TogglePresetMenu(anchor)
    if not menu then Build() end
    if menu:IsShown() then menu:Hide() return end
    if ns.HideMenus then ns.HideMenus() end
    menu.anchor = anchor
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
    ns.RefreshPresetMenu()
    menu:Show()
end

function ns.HidePresetMenu() if menu then menu:Hide() end end

