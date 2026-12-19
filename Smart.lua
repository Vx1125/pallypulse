local ADDON, ns = ...

-- Smart Buff: one key casts the next buff you owe.
--
-- Out of combat (live): aura, Righteous Fury, missing Oath, missing blessings, Oath under a
-- minute, then blessings inside the refresh window. Out-of-range players are skipped. With
-- nothing to do the key refreshes Oath.
--
-- In combat addons can't read buffs or pick targets, so the list is frozen at the pull and a
-- secure snippet steps through it. After the list: re-bless a friendly target, else Oath.
-- Right-click casts Oath.

local recent = {}          -- "name|KEY" -> GetTime() of a successful cast
local RECENT_WINDOW = 3    -- seconds a fresh cast counts as applied before its aura shows up
local MAX_QUEUE = 40
local pending              -- what the last out-of-combat click was going to cast

function ns.RecentlyCast(name, key)
    local t = recent[name .. "|" .. key]
    return t and (GetTime() - t) < RECENT_WINDOW
end

local function MarkCast(name, key)
    recent[name .. "|" .. key] = GetTime()
end

-- true / false, or nil when the client can't tell (treated as "maybe in range").
-- Asked for every player several times per refresh; each answer is kept for half a second.
local rangeCache, rangeAt = {}, 0
local NIL = {}
local function RangeLive(spell, unit)
    if C_Spell and C_Spell.IsSpellInRange then return C_Spell.IsSpellInRange(spell, unit) end
    if IsSpellInRange then
        local v = IsSpellInRange(spell, unit)
        if v == 1 then return true elseif v == 0 then return false end
    end
end
function ns.InRange(spell, unit)
    if not spell or not unit then return nil end
    local now = GetTime()
    if now - rangeAt > 0.5 then wipe(rangeCache); rangeAt = now end
    local bySpell = rangeCache[spell]
    if not bySpell then bySpell = {}; rangeCache[spell] = bySpell end
    local c = bySpell[unit]
    if c ~= nil then if c == NIL then return nil end return c end
    local ok, r = pcall(RangeLive, spell, unit)
    if not ok or not ns.Readable(r) then r = nil end
    bySpell[unit] = (r == nil) and NIL or r
    return r
end

local function FirstName(name) return (name and name:match("^(%S+)")) or name end
ns.FirstName = FirstName

-- Every buff you owe right now, most urgent first. Each job:
-- { spell, unit, name, key, class, greater, icon, label, remaining, score, near }
-- plus stats { missing, expiring, far }.
function ns.Candidates()
    local me = ns.Me()
    local row = ns.assign[me] or {}
    local thresh = ns.db.refresh
    local stats = { missing = 0, expiring = 0, far = 0, held = 0, casts = {} }
    local jobs = {}
    local recipients = {}

    local function add(score, job)
        job.score = score
        job.near = (ns.preview and ns.IsFake and ns.IsFake(job.unit))
            or (ns.SafeUnit(UnitIsVisible, job.unit, true) and ns.InRange(job.spell, job.unit) ~= false)
        if not job.near then stats.far = stats.far + 1 end
        jobs[#jobs + 1] = job
    end

    -- Oath of Light
    if ns.oathCap[me] then
        local ounit, oleft, confidence = ns.OathStatus()
        if confidence then stats.uncertain = true end
        local tname = ns.oath[me]
        if ounit and not oleft and ns.RecentlyCast(tname, "OATH") then stats.uncertain = true end
        if ounit and not ns.SafeUnit(UnitIsDeadOrGhost, ounit, false) and not ns.RecentlyCast(tname, "OATH") then
            local job = {
                spell = ns.OATH.name, unit = ounit, name = tname, key = "OATH",
                icon = ns.OathIcon(), label = "Oath of Light", remaining = oleft,
            }
            -- Oath put on yourself only because there's no tank: after everything else.
            local fallback = tname == me and (ns.db.oathAutoPick == me or #ns.FindTanks() == 0)
            if not oleft then
                stats.missing = stats.missing + 1
                add(fallback and 9e6 or 0, job)
            elseif oleft < ns.OATH.warn then
                stats.expiring = stats.expiring + 1
                add((fallback and 9e6 or 2e6) + oleft, job)
            end
        end
    end

    -- Your aura, then Righteous Fury (tanking), before any blessings
    local akey, aon, aknown = ns.AuraStatus()
    if akey and aknown and not aon then
        local a = ns.AURA_BY_KEY[akey]
        stats.missing = stats.missing + 1
        add(-20, { spell = a.name, unit = "player", name = me, key = "AURA", icon = a.icon,
                   label = a.name })
    end
    local needRF, rfOn = ns.RFStatus()
    if needRF and not rfOn then
        stats.missing = stats.missing + 1
        add(-10, { spell = ns.RF.name, unit = "player", name = me, key = "RF", icon = ns.RF.icon,
                   label = "Righteous Fury" })
    end

    -- Blessings, player by player. Usually the class blessing; a player with an exception gets
    -- theirs. A Greater Blessing would overwrite those exceptions, so a class that has any
    -- uses normal blessings.
    for ci, class in ipairs(ns.CLASSES) do
        local list = ns.byClass[class]
        local classKey = row[class]
        local classException = false
        for _, e in ipairs(list or {}) do
            if ns.IsException(me, e) then classException = true break end
        end
        for ri, e in ipairs(list or {}) do
            local key = ns.KeyFor(me, e)
            if key and ns.BY_KEY[key] then
                local id = class .. "|" .. key
                if not stats.casts[id] then stats.casts[id] = { ns.CastNames(key, class) } end
                local spell, single = unpack(stats.casts[id])
                if classException or key ~= classKey then spell = single or spell end
                local b = ns.BY_KEY[key]
                local label = b.single:gsub("^Blessing of ", "")
                local greater = spell and spell ~= single
                if spell and ns.Eligible(e) then
                    local left, confidence = ns.MemberRemaining(e, key)
                    recipients[#recipients + 1] = e.name .. "|" .. key
                    if confidence then stats.uncertain = true end
                    local hand = ns.HandActive(e.unit)
                    local job = {
                        spell = spell, unit = e.unit, name = e.name, key = key, class = class,
                        greater = greater, icon = ns.BlessIcon(key, spell), remaining = left, label = label,
                    }
                    -- only when the normal blessing is actually gone (if both can coexist, nothing to do)
                    if not left and (hand or ns.RecentlyFreed(e.name)) then
                        -- Their blessing was replaced by your Freedom/Protection/Sacrifice.
                        -- Put it back first; pressing the key overwrites a hand blessing that is
                        -- still running (that's intended: you choose when by pressing).
                        if hand then stats.held = stats.held + 1 end
                        job.rebless = true
                        stats.missing = stats.missing + 1
                        add(5e5 + ri, job)
                    elseif not left then
                        stats.missing = stats.missing + 1
                        -- yourself first among the missing, then class order
                        local selfFirst = (e.name == me) and -1000 or 0
                        add(1e6 + selfFirst + ci * 100 + ri, job)
                    elseif left < thresh then
                        stats.expiring = stats.expiring + 1
                        add(3e6 + left, job)
                    end
                end
            end
        end
    end

    table.sort(jobs, function(a, b) return a.score < b.score end)
    stats.recipients = table.concat(recipients, ";")
    return jobs, stats
end

-- The single best cast right now (in range only).
function ns.NextBuff()
    local jobs, stats = ns.Candidates()
    stats.jobs = jobs
    for _, job in ipairs(jobs) do
        if job.near then return job, stats end
    end
    return nil, stats
end

-- ---------------------------------------------------------------------------
-- Secure button wiring (the button itself is created by the bar)
-- ---------------------------------------------------------------------------
local function SetOathAttributes(btn)
    local me = ns.Me()
    local target = ns.oath[me]
    local unit = ns.oathCap[me] and target and ns.UnitForName(target)
    btn:SetAttribute("type2", unit and "spell" or nil)
    btn:SetAttribute("spell2", unit and ns.OATH.name or nil)
    btn:SetAttribute("unit2", unit or nil)
    btn:SetAttribute("oath-u", unit or nil)
    btn:SetAttribute("oath-s", unit and ns.OATH.name or nil)

    -- Alt + key: your own class's blessing on yourself (WoW's usual self-cast modifier).
    -- The secure template uses "alt-" attributes while Alt is held, so this works in combat too.
    local _, myClass = UnitClass("player")
    local meEntry = { name = me, class = myClass, unit = "player" }
    local key = ns.KeyFor(me, meEntry)
    local self_spell
    if key and ns.BY_KEY[key] then
        local _, single = ns.CastNames(key, myClass)
        self_spell = single
    end
    btn:SetAttribute("alt-type1", self_spell and "spell" or nil)
    btn:SetAttribute("alt-spell1", self_spell)
    btn:SetAttribute("alt-unit1", self_spell and "player" or nil)
    ns.selfSpell = self_spell
    return unit, target
end

function ns.QueueSmart()
    local btn = ns.smartBtn
    if not btn or InCombatLockdown() then return end
    if ns.preview then
        btn:SetAttribute("cq-on", nil)
        btn:SetAttribute("type1", nil)
        btn:SetAttribute("type2", nil)
        btn:SetAttribute("alt-type1", nil)
        btn.combatQueue, btn.job = nil, nil
        return
    end
    local job, stats = ns.NextBuff()
    btn.stats = stats
    local ounit = SetOathAttributes(btn)
    if job then
        btn:SetAttribute("type1", "spell")
        btn:SetAttribute("spell1", job.spell)
        btn:SetAttribute("unit1", job.unit)
    elseif ounit and ns.db.idleOath ~= false then
        -- nothing else to cast: the key refreshes Oath of Light (same as in combat)
        btn:SetAttribute("type1", "spell")
        btn:SetAttribute("spell1", ns.OATH.name)
        btn:SetAttribute("unit1", ounit)
    else
        btn:SetAttribute("type1", nil)
        btn:SetAttribute("spell1", nil)
        btn:SetAttribute("unit1", nil)
    end
    btn.job = job
    if ns.combatQueueAvailable then ns.ArmCombatQueue(stats.jobs, stats.casts) end
    ns.ArmOathSwap()
end

-- Arm on live refresh. PLAYER_REGEN_DISABLED may already be too late.
-- Freeze the queue into the button for the secure snippet to step through in combat.
function ns.ArmCombatQueue(prepared, casts)
    local btn = ns.smartBtn
    if not btn or InCombatLockdown() then return end
    -- No fresh scan here: auras may already be hidden as combat starts. The last out-of-combat
    -- reads (plus the remembered expiries) are the trustworthy picture of who is missing what.

    local function put(k, v)
        if btn:GetAttribute(k) ~= v then btn:SetAttribute(k, v) end
    end
    -- cq-n and rb-n bound the active entries. Reuse unchanged secure attributes.
    -- Only players with the blessing *missing* go in: refreshing a blessing that still has
    -- minutes left isn't worth a GCD mid-fight. Oath is handled separately (right-click /
    -- fallback). A greater blessing covers a whole class, so one entry per class is enough.
    local jobs = prepared or ns.Candidates()
    local queue, seenClass = {}, {}
    for _, job in ipairs(jobs) do
        -- job.near: visible and in spell range right now. There is no range check inside
        -- protected code, so anyone out of range at the pull is left for after combat.
        if job.class and job.remaining == nil and job.near and #queue < MAX_QUEUE then
            if not job.greater or not seenClass[job.class] then
                if job.greater then seenClass[job.class] = true end
                queue[#queue + 1] = job
            end
        end
    end
    for i, job in ipairs(queue) do
        put("cq-u" .. i, job.unit)
        put("cq-g" .. i, ns.SafeUnit(UnitGUID, job.unit, nil))
        put("cq-name" .. i, job.name)
        put("cq-s" .. i, job.spell)
    end
    put("cq-n", #queue)
    put("cq-i", 1)
    put("cq-cur", nil); put("cq-t", nil)

    -- Which click edge actually casts (key down by default on modern clients).
    local castDown = true
    pcall(function()
        if C_CVar and C_CVar.GetCVarBool then castDown = C_CVar.GetCVarBool("ActionButtonUseKeyDown")
        elseif GetCVarBool then castDown = GetCVarBool("ActionButtonUseKeyDown") end
    end)
    put("castdown", castDown and true or false)

    -- Omit unassigned players. Only an exact, positive match may re-bless.
    local rn, distinct, nDistinct, onlySpell, byClass = 0, {}, 0, nil, {}
    for _, e in ipairs(ns.roster) do
        local key = ns.KeyFor(ns.Me(), e)
        if key and ns.BY_KEY[key] then
            local pair = casts and casts[e.class .. "|" .. key]
            local single
            if pair then single = pair[2] else single = select(2, ns.CastNames(key, e.class)) end
            if single then
                rn = rn + 1
                put("rb-u" .. rn, e.unit)
                put("rb-s" .. rn, single)
                put("rb-g" .. rn, ns.SafeUnit(UnitGUID, e.unit, nil))
                put("rb-nm" .. rn, e.name)
                if not distinct[single] then distinct[single] = true; nDistinct = nDistinct + 1; onlySpell = single end
                if byClass[e.class] == nil then byClass[e.class] = single
                elseif byClass[e.class] ~= single then byClass[e.class] = false end
            end
        end
    end
    put("rb-n", rn)
    -- Fallbacks for clients whose protected code can't identify the target.
    for _, c in ipairs(ns.CLASSES) do put("rc-" .. c, byClass[c] or nil) end
    put("rb-one", nDistinct == 1 and onlySpell or nil)
    local ou = btn:GetAttribute("oath-u")
    put("oath-g", ou and ns.SafeUnit(UnitGUID, ou, nil))
    put("oath-name", ou and ns.oath[ns.Me()])
    put("idle-oath", ns.db.idleOath ~= false)
    btn.combatQueue = queue
    btn:SetAttribute("cq-on", true)
end

-- Kept for older callers.
ns.DisarmSmart = ns.ArmCombatQueue

-- Runs inside Blizzard's protected code on every click, in or out of combat.
-- Only the [combat] condition selects the frozen queue.
local SNIPPET = [=[
    if not self:GetAttribute("cq-on") or not SecureCmdOptionParse("[combat] 1") then return end
    if button ~= "LeftButton" then return end
    if IsAltKeyDown and IsAltKeyDown() then return end   -- Alt = self-cast, handled by alt- attributes
    if down ~= nil and down ~= self:GetAttribute("castdown") then return end

    -- 1. A friendly target: cast the blessing you're assigned to give *them*
    --    (target yourself to re-bless yourself, e.g. after Freedom).
    -- An exact match re-blesses the target. With no match the press falls through to the
    -- queue, which casts on a queued group member, never on the unmatched target.
    if SecureCmdOptionParse("[@target,help,nodead] 1") then
        local s
        local exact = UnitGUID or UnitName or UnitIsUnit
        for k = 1, self:GetAttribute("rb-n") or 0 do
            local u = self:GetAttribute("rb-u" .. k)
            local g = self:GetAttribute("rb-g" .. k)
            local match
            if UnitGUID and g then
                match = UnitGUID("target") == g
            elseif UnitName then
                match = UnitName("target") == self:GetAttribute("rb-nm" .. k)
            elseif UnitIsUnit and u then
                match = UnitIsUnit("target", u)
            end
            if match then s = self:GetAttribute("rb-s" .. k) break end
        end
        -- Protected code cannot identify the target: fall back to the class's single blessing,
        -- or the one blessing you give everyone (the 1.4.7 behaviour).
        if not s and not exact then
            if UnitClass then
                local _, c = UnitClass("target")
                if c then s = self:GetAttribute("rc-" .. c) end
            end
            if not s then s = self:GetAttribute("rb-one") end
        end
        if s then
            self:SetAttribute("type1", "spell")
            self:SetAttribute("spell1", s)
            self:SetAttribute("unit1", "target")
            return
        end
    end

    -- 2. No friendly target (e.g. you're targeting a mob): anyone missing a blessing at the pull.
    local n = self:GetAttribute("cq-n") or 0
    local i = self:GetAttribute("cq-i") or 1

    -- Protected code can't see whether a cast worked, so the queue moves on with each press.
    -- A press during the global cooldown fails, and would skip that player. Within 1.5 s of
    -- the last queue cast, press the same entry again instead of moving on.
    local now = GetTime and GetTime()
    local cur, last = self:GetAttribute("cq-cur"), self:GetAttribute("cq-t")
    if now and cur and last and now - last < 1.5 then
        local u = self:GetAttribute("cq-u" .. cur)
        local g = self:GetAttribute("cq-g" .. cur)
        if u and UnitExists(u) and (not UnitGUID or not g or UnitGUID(u) == g)
            and (UnitGUID or not UnitName or UnitName(u) == self:GetAttribute("cq-name" .. cur))
            and not (UnitIsDead and UnitIsDead(u)) then
            self:SetAttribute("type1", "spell")
            self:SetAttribute("spell1", self:GetAttribute("cq-s" .. cur))
            self:SetAttribute("unit1", u)
            return
        end
    end

    while i <= n do
        local u = self:GetAttribute("cq-u" .. i)
        local s = self:GetAttribute("cq-s" .. i)
        i = i + 1
        local g = self:GetAttribute("cq-g" .. (i - 1))
        if u and UnitExists(u) and (not UnitGUID or not g or UnitGUID(u) == g)
            and (UnitGUID or not UnitName or UnitName(u) == self:GetAttribute("cq-name" .. (i - 1)))
            and not (UnitIsDead and UnitIsDead(u)) and not (UnitIsGhost and UnitIsGhost(u)) then
            self:SetAttribute("cq-i", i)
            self:SetAttribute("cq-cur", i - 1)
            if now then self:SetAttribute("cq-t", now) end
            self:SetAttribute("type1", "spell")
            self:SetAttribute("spell1", s)
            self:SetAttribute("unit1", u)
            return
        end
    end
    self:SetAttribute("cq-i", n + 1)

    -- 3. Nothing else to do: Oath of Light on your Oath target.
    local ou = self:GetAttribute("oath-u")
    local og = self:GetAttribute("oath-g")
    local oname = self:GetAttribute("oath-name")
    -- After an Oath swap in combat, refresh the tank that holds it now.
    local sw = owner and owner:GetFrameRef("swap")
    local si = sw and sw:GetAttribute("sw-cur")
    if si and si ~= 1 and sw:GetAttribute("sw-u" .. si) then
        ou, og, oname = sw:GetAttribute("sw-u" .. si), sw:GetAttribute("sw-g" .. si), sw:GetAttribute("sw-name" .. si)
    end
    if ou and self:GetAttribute("idle-oath") and (not UnitGUID or not og or UnitGUID(ou) == og)
        and (UnitGUID or not UnitName or UnitName(ou) == oname) then
        self:SetAttribute("type1", "spell")
        self:SetAttribute("spell1", self:GetAttribute("oath-s"))
        self:SetAttribute("unit1", ou)
    else
        self:SetAttribute("type1", nil)
    end
]=]

-- Oath swap key: each press moves Oath of Light to the next tank (main tank <-> off-tank).
-- The tanks are frozen before combat; slot 1 is whoever holds your Oath at the pull.
-- Protected code can't see whether a cast worked, so a press within 1.5 s of the last one
-- retries the same tank (a press during the global cooldown fails).
local SWAP_SNIPPET = [=[
    if down ~= nil and down ~= self:GetAttribute("castdown") then return end
    local n = self:GetAttribute("sw-n") or 0
    if n == 0 then self:SetAttribute("type", nil) return end
    local cur = self:GetAttribute("sw-cur") or 1
    local now = GetTime and GetTime()
    local last = self:GetAttribute("sw-t")
    local i = cur % n + 1
    if now and last and now - last < 1.5 then i = cur end
    for _ = 1, n do
        local u = self:GetAttribute("sw-u" .. i)
        local g = self:GetAttribute("sw-g" .. i)
        if u and UnitExists(u) and (not UnitGUID or not g or UnitGUID(u) == g)
            and not (UnitIsDead and UnitIsDead(u)) then
            self:SetAttribute("type", "spell")
            self:SetAttribute("spell", self:GetAttribute("sw-s"))
            self:SetAttribute("unit", u)
            self:SetAttribute("sw-cur", i)
            if now then self:SetAttribute("sw-t", now) end
            return
        end
        i = i % n + 1
    end
    self:SetAttribute("type", nil)
]=]

local swapPress                -- { name, t }: the tank the last swap press went to
function ns.ArmOathSwap()
    local b = ns.swapBtn
    if not b or InCombatLockdown() then return end
    local me = ns.Me()
    local list, seen = {}, {}
    local function add(name)
        local unit = name and not seen[name] and ns.UnitForName(name)
        if unit then seen[name] = true; list[#list + 1] = { name = name, unit = unit } end
    end
    if ns.oathCap[me] then
        add(ns.oath[me])
        for _, t in ipairs(ns.FindTanks()) do add(t) end
    end
    -- Runs on every Smart Buff refresh: only write attributes that changed.
    local function put(k, v) if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end end
    for i, t in ipairs(list) do
        put("sw-u" .. i, t.unit)
        put("sw-g" .. i, ns.SafeUnit(UnitGUID, t.unit, nil))
        put("sw-name" .. i, t.name)
    end
    put("sw-n", #list)
    put("sw-cur", 1)
    put("sw-t", nil)
    put("sw-s", ns.OATH.name)
    put("castdown", not (GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") == false))
end

local function BuildOathSwap(header)
    local b = CreateFrame("Button", "PallyPulseOathSwap", UIParent, "SecureActionButtonTemplate")
    b:SetSize(1, 1)
    local down = true
    pcall(function() if GetCVarBool then down = GetCVarBool("ActionButtonUseKeyDown") end end)
    if b.RegisterForClicks then b:RegisterForClicks(down and "AnyDown" or "AnyUp") end
    ns.swapBtn = b
    if header then
        SecureHandlerWrapScript(b, "OnClick", header, SWAP_SNIPPET)
        if header.SetFrameRef then header:SetFrameRef("swap", b) end
    end
    -- After the snippet ran: remember which tank this press went to, for the cast event.
    b:SetScript("PostClick", function(self)
        local cur = self:GetAttribute("sw-cur")
        local name = cur and self:GetAttribute("sw-name" .. cur)
        if name and self:GetAttribute("type") then swapPress = { name = name, t = GetTime() } end
    end)
    ns.ArmOathSwap()
end

function ns.WireSmart(btn)
    ns.smartBtn = btn
    btn:SetScript("PreClick", function(self)
        if InCombatLockdown() then return end
        if ns.BeginScan then ns.BeginScan() end   -- fresh aura data for the click
        ns.QueueSmart()
        if self.job then pending = { job = self.job, t = GetTime() } end
    end)
    -- PostClick runs after the cast attempt; attributes can still be *read* in combat, so the
    -- trace shows exactly which spell and unit the press used.
    btn:SetScript("PostClick", function(self, button, down)
        ns.dirty = true
        -- only the edge that actually casts (key down on most setups)
        local castDown = self:GetAttribute("castdown")
        if castDown == nil then castDown = true end
        if ns.trace and (down == nil or down == castDown) then
            local mods = (IsAltKeyDown() and "alt-" or "") .. (IsControlKeyDown() and "ctrl-" or "") .. (IsShiftKeyDown() and "shift-" or "")
            local sfx = (button == "RightButton") and "2" or "1"
            local spell = self:GetAttribute(mods .. "spell" .. sfx) or self:GetAttribute("spell" .. sfx)
            local unit = self:GetAttribute(mods .. "unit" .. sfx) or self:GetAttribute("unit" .. sfx)
            local who = unit and (ns.SafeUnit(function(u) return ns.FullName(u) end, unit, nil)) or "?"
            ns.Print(("|cffffff00trace|r %s %s down=%s combat=%s: %s -> %s (%s)"):format(
                button or "?", mods ~= "" and mods or "", tostring(down), tostring(InCombatLockdown()),
                tostring(spell), tostring(unit), tostring(who)))
        end
    end)

    local header
    local ok = pcall(function()
        header = CreateFrame("Frame", "PallyPulseSecureHeader", UIParent, "SecureHandlerBaseTemplate")
        SecureHandlerWrapScript(btn, "OnClick", header, SNIPPET)
    end)
    pcall(BuildOathSwap, ok and header or nil)
    ns.combatQueueAvailable = ok
    -- Probe available identity functions for the combat preview.
    if ok and header then
        pcall(function()
            header:Execute([[
                self:SetAttribute("rb-how", (UnitIsUnit and "unit") or (UnitGUID and "guid")
                    or (UnitName and "name") or (UnitClass and "class") or "one")
            ]])
            ns.reblessHow = header:GetAttribute("rb-how") or "one"
            ns.reblessExact = ns.reblessHow == "unit" or ns.reblessHow == "guid" or ns.reblessHow == "name"
        end)
    end
    if not ok then
        -- A client without the secure wrapper must never inherit the live action.
        if RegisterStateDriver then
            pcall(RegisterStateDriver, btn, "visibility", "[combat] hide; show")
        end
        ns.Print("Combat queue unavailable.")
    end
end

-- What the combat queue will cast next (for the bar). Returns job or "oath" or nil, and how many left.
function ns.CombatNext()
    local btn = ns.smartBtn
    if not btn or not btn.combatQueue then return nil, 0 end
    local function Matches(unit, prefix)
        local guid = btn:GetAttribute(prefix)
        if not guid then return true end
        local now = ns.SafeUnit(UnitGUID, unit, nil)
        return not now or now == guid
    end
    local n = btn:GetAttribute("cq-n") or 0
    local i = btn:GetAttribute("cq-i") or 1
    local q = btn.combatQueue
    -- same order as the snippet: 1. friendly target, 2. queue, 3. Oath
    if ns.SafeUnit(UnitExists, "target", false) and ns.SafeUnit(function(u) return UnitCanAssist("player", u) end, "target", false)
        and not ns.SafeUnit(UnitIsDeadOrGhost, "target", false) then
        local spell
        local m = btn:GetAttribute("rb-n") or 0
        if ns.reblessExact ~= false then
            for k = 1, m do
                local u = btn:GetAttribute("rb-u" .. k)
                if u and Matches("target", "rb-g" .. k) and ns.SafeUnit(function(x) return UnitIsUnit("target", x) end, u, false) then
                    spell = btn:GetAttribute("rb-s" .. k) break
                end
            end
        end
        if not spell and ns.reblessExact == false then
            if ns.reblessHow ~= "one" then
                local c = ns.SafeUnit(function(u) return select(2, UnitClass(u)) end, "target", nil)
                if c then spell = btn:GetAttribute("rc-" .. c) end
            end
            if not spell then spell = btn:GetAttribute("rb-one") end
        end
        if spell then
            local key = ns.NAME2KEY[spell]
            return {
                spell = spell, unit = "target", name = ns.FullName("target") or "target",
                icon = key and ns.BlessIcon(key, spell), label = spell:gsub("^Blessing of ", ""),
                combatRebless = true,
            }, 0
        end
        -- no match: the press falls through to the queue, same as the snippet
    end
    local cur, last = btn:GetAttribute("cq-cur"), btn:GetAttribute("cq-t")
    if cur and last and GetTime() - last < 1.5 then i = cur end
    for k = i, n do
        local job = q[k]
        if job and Matches(job.unit, "cq-g" .. k) and ns.SafeUnit(UnitExists, job.unit, false) and not ns.SafeUnit(UnitIsDeadOrGhost, job.unit, false) then
            return job, n - k + 1
        end
    end
    if btn:GetAttribute("oath-u") and Matches(btn:GetAttribute("oath-u"), "oath-g") and btn:GetAttribute("idle-oath") then return "oath", 0 end
    return nil, 0
end

-- ---------------------------------------------------------------------------
-- Cast confirmation
-- ---------------------------------------------------------------------------
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
watcher:RegisterEvent("UNIT_SPELLCAST_SENT")
local sentTarget = {} -- one in-flight cast per spell, correlated by cast GUID
local function Recipient(name)
    if not name then return end
    local candidate, count = nil, 0
    for _, e in ipairs(ns.roster) do
        if e.name == name then return e end
        if FirstName(e.name) == name then candidate, count = e, count + 1 end
    end
    if count == 1 then return candidate end
end
local flyCast           -- { name, t }: last player-list click, if SENT gives no name

function ns.NoteFlyCast(name) flyCast = { name = name, t = GetTime() } end
watcher:SetScript("OnEvent", function(_, event, unit, a2, a3, a4)
    if unit ~= "player" or ns.preview then return end
    if event == "UNIT_SPELLCAST_SENT" then
        -- (unit, targetName, castGUID, spellID): remember who a hand blessing or blessing is going to
        local target, spellID = a2, a4
        if ns.Readable(spellID) and spellID then
            sentTarget[spellID] = nil
            if ns.Readable(target) and type(target) == "string" and target ~= "" then
                sentTarget[spellID] = { name = ns.StripRealm(target), t = GetTime(),
                    guid = ns.Readable(a3) and a3 or nil }
            end
        end
        return
    end
    local spellID = a3
    if not ns.Readable(spellID) or not spellID then return end
    local sent = sentTarget[spellID]
    sentTarget[spellID] = nil
    local recipient
    if sent and GetTime() - sent.t < 5 and (not sent.guid or (ns.Readable(a2) and sent.guid == a2)) then
        recipient = Recipient(sent.name)
    end
    local name
    pcall(function()
        if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(spellID)
        elseif GetSpellInfo then name = GetSpellInfo(spellID) end
    end)
    if not ns.Readable(name) or not name then return end

    -- Freedom / Protection / Sacrifice: that player's normal blessing from you is gone now.
    -- Remember them so Smart Buff puts it back first once the hand blessing ends.
    if ns.HAND[name] then
        local target = recipient and recipient.name
        if target then
            ns.handCast[target] = GetTime()
            ns.ForgetMember(target)
            ns.InvalidateScan(ns.UnitForName(target))
        end
        ns.dirty = true
    end


    -- A blessing you cast by any route (player list, class row, shift-click on target) counts
    -- as on them for an hour, so the bar doesn't say Missing in combat while their auras are
    -- hidden. A Greater Blessing covers their whole class.
    local bkey = ns.NAME2KEY[name]
    if bkey then
        -- you just cast it, so you know it
        local mine = ns.caps[ns.Me()]
        if mine and not mine[bkey] then mine[bkey] = true; ns.BroadcastCaps() end
        -- Who it went to: the SENT target, else a player-list click, else the Smart Buff job.
        local te = recipient
        if not te and not sent and flyCast and GetTime() - flyCast.t < 2 then te = Recipient(flyCast.name) end
        if not te and pending and pending.job.spell == name and GetTime() - pending.t < 2 then
            te = Recipient(pending.job.name)
        end
        flyCast = nil
        if te then
            -- A Greater Blessing covers class members confirmed in range. Counting them stops a
            -- recast loop where auras are hidden (battlegrounds).
            local list = { te }
            local b = ns.BY_KEY[bkey]
            if name == b.greater and ns.byClass[te.class] then
                list = {}
                for _, e in ipairs(ns.byClass[te.class]) do
                    if e == te or (ns.Eligible(e) and ns.InRange(b.single, e.unit) == true) then
                        list[#list + 1] = e
                    end
                end
            end
            local exp = GetTime() + 3600
            for _, e in ipairs(list) do
                ns.auraMemory[e.name .. "|" .. bkey] = exp
                ns.handCast[e.name] = nil
                MarkCast(e.name, bkey)
                ns.InvalidateScan(e.unit)
            end
        end
    end

    if name == ns.OATH.name then
        -- Readable recipient: only one Oath can be ours, so it moves there. Hidden name (combat):
        -- credit your assigned target, as 1.4.7 did. The assignment itself never changes here;
        -- Shift-click and the mouseover key pick a new target on purpose.
        local me = ns.Me()
        local swapped = swapPress and GetTime() - swapPress.t < 2 and swapPress.name
        swapPress = nil
        local target = recipient and recipient.name or swapped or (not sent and ns.oath[me]) or nil
        -- A swap press is a deliberate move: the assignment follows it, in combat too.
        if swapped and target == swapped and ns.oath[me] ~= target then
            if ns.db.oathAutoPick == ns.oath[me] then ns.db.oathAutoPick = target end
            ns.SetOath(me, target, true)
        end
        if target then
            if recipient then
                for k in pairs(ns.auraMemory) do
                    if k:sub(-5) == "|OATH" then ns.auraMemory[k] = nil end
                end
            end
            ns.auraMemory[target .. "|OATH"] = GetTime() + ns.OATH.duration
            MarkCast(target, "OATH")
            if ns.InvalidateOath then ns.InvalidateOath() end
        end
    end

    ns.dirty = true
    if not pending or (GetTime() - pending.t) > 2 then return end
    local job = pending.job
    if name ~= job.spell then return end
    pending = nil
    MarkCast(job.name, job.key)
    if C_Timer and C_Timer.After then
        C_Timer.After(0.3, function() ns.dirty = true; ns.QueueSmart() end)
    end
end)

-- Keybinding labels (Bindings.xml)
BINDING_HEADER_PALLYPULSE = "PallyPulse"
_G["BINDING_NAME_CLICK PallyPulseSmartButton:LeftButton"] = "Smart Buff"
_G["BINDING_NAME_CLICK PallyPulseOathTarget:LeftButton"] = "Oath of Light (Mouseover)"
_G["BINDING_NAME_CLICK PallyPulseOathSwap:LeftButton"] = "Oath of Light (Swap Tank)"
BINDING_NAME_PALLYPULSE_TOGGLE = "Toggle Window"
function PallyPulse_ToggleWindow() if ns.ToggleWindow then ns.ToggleWindow() end end

