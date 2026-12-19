-- Run from the repository root with lua5.1 tests/regression.lua.
-- Does not emulate lockdown enforcement or draw frames.
unpack = unpack or table.unpack
local compile = loadstring or load
local time, combat, reads, count = 100, false, 0, 0
local function check(v, name)
    assert(v, name)
    count = count + 1
    print("ok", name)
end
local watchers, timers = {}, {}
function CreateFrame()
    local f = {attr={}}
    function f:RegisterEvent(ev) watchers[ev]=self end
    function f:SetScript(k,fn) self[k]=fn end
    function f:SetAttribute(k,v) self.attr[k]=v end
    function f:GetAttribute(k) return self.attr[k] end
    function f:Execute() end
    function f:Show() self.shown=true end
    function f:SetSize() end
    function f:SetFrameRef(k,v) self.refs=self.refs or {}; self.refs[k]=v end
    function f:Hide() self.shown=false end
    return f
end
function GetTime() return time end
function debugprofilestop() return 0 end
function InCombatLockdown() return combat end
function CopyTable(t)
    local out={}
    for k,v in pairs(t) do out[k]=type(v)=="table" and CopyTable(v) or v end
    return out
end
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
function strtrim(s) return s end
function UnitBuff() reads=reads+1 end
function IsInGroup() return true end
function IsInRaid() return false end
function GetNumSubgroupMembers() return 3 end
local units={player="Alice",party1="Bob",party2="Cara",party3="Dan"}
function UnitName(u) return units[u] end
function UnitGUID(u) return units[u] end
function UnitIsUnit(a,b) return units[a]==units[b] end
function UnitClass(u)
    if u=="player" or u=="party3" then return "Paladin","PALADIN" end
    return "Druid","DRUID"
end
function UnitExists(u) return units[u]~=nil end
function UnitIsGroupLeader(u) return u=="player" end
function UnitIsGroupAssistant() return false end
function UnitIsDeadOrGhost() return false end
function UnitIsConnected() return true end
function UnitIsVisible() return true end
function UnitCanAssist() return true end
function IsSpellKnown() return true end
function GetSpellInfo(id) return ({[1]="Oath of Light",[2]="Greater Blessing of Kings"})[id] or id end
function SecureCmdOptionParse(cond)
    if cond=="[combat] 1" then return combat and "1" end
    return units.target and "1"
end
local click
local wrapped={}
function SecureHandlerWrapScript(f,_,_,code) local fn=assert(compile(code)); wrapped[f]=fn; if not click then click=fn end end
C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
StaticPopupDialogs,SlashCmdList,UISpecialFrames={},{},{}
local ns={}
for f in io.lines("PallyPulse.toc") do
    if f:match("%.lua$") then assert(loadfile(f))("PallyPulse",ns) end
end
ns.core:OnEvent("ADDON_LOADED","PallyPulse")
ns.ScanRoster()
ns.caps.Alice={KINGS=true,WISDOM=true}
ns.assign.Alice={DRUID="KINGS"}
ns.oathCap.Alice=true
ns.oath.Alice="Bob"
local function member(i) return ns.roster[i] end
local events=watchers.UNIT_SPELLCAST_SENT
function ns.BroadcastCaps() end
local sent={}
ns.Send=function(m) sent[#sent+1]=m end
ns.db.compat=false
ns.SavePreset("Layout")
local name,same=ns.ActivePreset()
check(name=="Layout" and same,"saved layout matches")
ns.db.autoOverride.Alice={Cara="WISDOM"}
ns.LoadPreset("Layout")
check(ns.KeyFor("Alice",member(3))=="KINGS","layout removes stale auto overrides")
ns.db.override.Alice={Cara="NONE"}
ns.SavePreset("Friday",true)
ns.db.override.Alice={}
ns.oath.Alice="Cara"
ns.LoadPreset("Friday")
check(ns.KeyFor("Alice",member(3))==nil and ns.oath.Alice=="Bob","raid profile restores exclusions and Oath")
check(ns.CastNames("KINGS","DRUID")=="Blessing of Kings","no greater with excluded member")
ns.FindTanks=function() return {"Bob","Cara"} end
ns.oathCap.Dan=true
ns.AutoOath()
check(ns.oath.Dan=="Cara","existing tank coverage respected")
local function dispatch(m)
    local fields={}
    for v in m:gmatch("[^|]+") do fields[#fields+1]=v end
    local cmd=table.remove(fields,1)
    ns.comm[cmd]("Alice",unpack(fields))
end
sent={}
ns.db.override.Alice={}
ns.db.autoOverride.Alice={Bob="WISDOM"}
ns.BroadcastOverrides("Alice")
local remote={override={},autoOverride={}}
local db=ns.db
ns.db=remote
for _,msg in ipairs(sent) do dispatch(msg) end
check(remote.autoOverride.Alice.Bob=="WISDOM","receiver applies complete snapshot")
dispatch("XB|Alice|23|1")
dispatch("XE|Alice|23")
check(remote.autoOverride.Alice.Bob=="WISDOM" and ns.syncIncomplete,"discard incomplete snapshot")
ns.db=db
sent={}
ns.db.autoOverride.Alice={}
ns.BroadcastOverrides("Alice")
ns.db=remote
for _,msg in ipairs(sent) do dispatch(msg) end
check(remote.autoOverride.Alice.Bob==nil,"receiver clears removed overrides")
ns.db=db
ns.db.override.Alice={Cara="NONE"}
self=CreateFrame()
button="LeftButton"
ns.WireSmart(self)
ns.QueueSmart()
check(self.attr["cq-on"] and self.attr["cq-n"]==1,"queue armed before combat")
combat=true
units.target="Cara"
click()
check(self.attr.unit1~="target","excluded friendly is never the cast target; press goes to the queue")
units.target="Other"
click()
check(self.attr.unit1~="target","unassigned stranger is never the cast target")
units.target="Bob"
click()
check(self.attr.spell1=="Blessing of Kings" and self.attr.unit1=="target","assigned friendly re-blessed")
units.target=nil
click()
check(self.attr.unit1=="party1","queue targets eligible player")
reads=0
ns.ScanBlessings("player")
ns.HandActive("player")
ns.FindAura("player","test","HELPFUL|PLAYER")
ns.OathStatus()
ns.RefreshReadyCheck()
check(ns.Readiness(member(2)).state=="unknown" and reads==0,"zero combat buff reads, unknown coverage")
events:OnEvent("UNIT_SPELLCAST_SENT","player","Cara","cast",1)
check(ns.oath.Alice=="Bob","press alone does not change Oath")
events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","cast",1)
check(ns.oath.Alice=="Bob" and ns.auraMemory["Cara|OATH"]==3700 and not ns.auraMemory["Bob|OATH"],"Oath timer follows the recipient; assignment unchanged")
events:OnEvent("UNIT_SPELLCAST_SENT","player","Bob","failed",1)
events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","different",1)
check(not ns.auraMemory["Bob|OATH"] and ns.oath.Alice=="Bob","cast GUID mismatch cannot redirect Oath")
events:OnEvent("UNIT_SPELLCAST_SENT","player","Bob","greater",2)
events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","greater",2)
check(ns.auraMemory["Bob|KINGS"] and not ns.auraMemory["Cara|KINGS"],"greater does not invent group coverage")
local left,confidence=ns.MemberRemaining(member(2),"KINGS")
check(left==3600 and confidence=="estimated","combat timer is estimated")
time=3800
check(not ns.MemberRemaining(member(2),"KINGS"),"estimate expires")
combat=false
ns.BeginScan()
ns.MemberRemaining(member(2),"KINGS")
check(reads>0,"aura reads resume after combat")
ns.assign.Tomas={DRUID="WISDOM"}
ns.ShowReadyCheck,ns.RefreshBar,ns.RefreshOptions,ns.ApplyBarVisibility=nil,nil,nil,nil
ns.AutoOverrides=function() end
ns.RequestSync=function() end
ns.SetPreview(true)
ns.assign.Tomas.DRUID="KINGS"
ns.SetPreview(false)
check(ns.db==db and ns.assign.Tomas.DRUID=="WISDOM","preview preserves real player with a demo name")
ns.Print=function() end
ns.db.override.Alice={}
ns.db.classHand={Alice={DRUID=true},Dan={DRUID=true}}
ns.assign.Dan={DRUID="KINGS"}
ns.assign.Alice={DRUID="KINGS"}
ns.caps.Dan={KINGS=true,WISDOM=true}
ns.RepairConflicts()
check(ns.assign.Alice.DRUID=="KINGS" and ns.assign.Dan.DRUID=="KINGS","manual locks protected")
ns.db.classHand.Dan={}
ns.RepairConflicts()
check(ns.assign.Dan.DRUID=="WISDOM","unlocked duplicate repaired")
ns.db.override.Alice={Cara="NONE"}
ns.db.idleOath=false
ns.ArmCombatQueue({})
combat=true
click()
check(self.attr.type1==nil,"optional idle Oath disabled")
combat=false
ns.ArmCombatQueue({{class="DRUID",near=true,unit="party1",name="Bob",spell="Blessing of Kings"}})
units.party1="Replacement"
combat=true
click()
check(self.attr.type1==nil,"reused party token skipped")
combat=false
units.party1="Bob"
ns.db.requests.Gone={"KINGS"}
ns.db.requests.Back={"WISDOM"}
ns.db.seen={Gone=os.time()-8*86400,Back=os.time()-3600}
ns.db.override.Alice.Gone="KINGS"
ns.PruneGroup()
check(not ns.db.requests.Gone and ns.db.requests.Back and ns.db.override.Alice.Gone=="KINGS","requests expire after a week away, manual preference retained")
sent={}
ns.BroadcastOverrides("Alice")
check(not table.concat(sent):find("Gone"),"offline exceptions not broadcast")
ns.db.override.Alice={Bob="WISDOM"}
ns.db.autoOverride.Alice={Cara="KINGS"}
ns.ClearAll()
check(not ns.db.override.Alice and not ns.db.autoOverride.Alice and not ns.oath.Alice,"Clear All removes local overrides and Oath")
ns.db.skin="Modern"
ns.W.ApplySkin()
check(ns.W.SkinName()=="Modern","Modern style applied")
combat=true
ns.db.skin="Minimal"
ns.W.ApplySkin()
check(ns.W.SkinName()=="Modern","style changes deferred in combat")
combat=false
ns.W.ApplySkin()
check(ns.W.SkinName()=="Minimal","pending style applied after combat")
ns.db.skin="unknown"
ns.W.ApplySkin()
check(ns.W.SkinName()=="Blizzard" and ns.db.skin=="Blizzard","unknown style resets to Blizzard")
assert(loadfile("tests/frames.lua"))()(ns,check)
do
    local state = {}
    local stats = { recipients="Bob|KINGS", missing=1, expiring=0, far=0 }
    local function update(live) return ns.UpdateCompletion(state, stats, live, 100) end
    check(not update(true) and not state.idle,"missing blessings stay visible")
    stats.missing, stats.uncertain = 0, true
    check(not update(true) and not state.idle,"pending cast cannot complete coverage")
    stats.uncertain = nil
    check(update(true) and state.fadeAt==102,"verified completion starts two-second hold")
    check(not update(true) and state.idle,"no repeated completion flash")
    check(not update(false) and not state.fadeAt,"combat and preview cancel fading")
    check(not update(true) and state.idle,"rescan doesn't announce existing coverage")
    stats.far = 1
    check(not update(true) and not state.idle,"distant job stays visible")
    stats.far, stats.recipients = 0, "Cara|KINGS"
    check(not update(true),"roster change cannot trigger completion")
    stats.recipients = ""
    check(not update(true) and not state.idle,"empty assignments cannot fade")
    local scan=ns.ScanBlessings
    ns.ScanBlessings=function() return {_hidden=true} end
    ns.auraMemory["Bob|KINGS"]=time+60
    local remaining, status=ns.MemberRemaining(member(2),"KINGS")
    check(remaining==60 and status=="estimated","hidden post-combat aura remains estimated")
    ns.ScanBlessings=scan
end
-- Fixes after review (see CHATGPT_HANDOFF.md)
do
    ns.oath.Alice="Bob"
    ns.auraMemory["Bob|OATH"]=nil
    combat=true
    events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","hidden",1)
    check(ns.auraMemory["Bob|OATH"]==time+3600 and ns.oath.Alice=="Bob","hidden-name Oath credits the assigned target")
    combat=false
    local inRange=ns.InRange
    ns.InRange=function() return true end
    ns.auraMemory["Cara|KINGS"]=nil
    events:OnEvent("UNIT_SPELLCAST_SENT","player","Bob","g2",2)
    events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","g2",2)
    check(ns.auraMemory["Cara|KINGS"],"greater counts class members confirmed in range")
    ns.InRange=inRange
    local inGroup=IsInGroup
    IsInGroup=function() return false end
    ns.db.requests.Back={"WISDOM"}
    ns.db.seen.Back=os.time()-30*86400
    ns.PruneGroup()
    check(ns.db.requests.Back,"leaving the group prunes nothing")
    IsInGroup=inGroup
    ns.db.override.Alice={Bob="WISDOM"}
    sent={}
    ns.BroadcastOverrides("Alice")
    local first=#sent
    sent={}
    ns.BroadcastOverrides("Alice")
    check(first>0 and #sent==0,"unchanged snapshot is not resent")
    ns.BroadcastOverrides("Alice",true)
    check(#sent==first,"sync reply resends the full snapshot")
    sent={}
    ns.SetOverride("Alice","Cara","KINGS",true)
    check(#sent==1 and sent[1]=="P|Alice|Cara|KINGS","one cell sends one message")
end
-- Oath swap key (main tank <-> off-tank in combat)
do
    local sw=ns.swapBtn
    check(sw and wrapped[sw],"swap button wired")
    ns.FindTanks=function() return {"Bob","Cara"} end
    ns.oath.Alice="Bob"; ns.oathCap.Alice=true
    ns.ArmOathSwap()
    check(sw.attr["sw-n"]==2 and sw.attr["sw-name1"]=="Bob" and sw.attr["sw-name2"]=="Cara","swap slots: holder first, then the other tank")
    local smart=self
    combat=true; time=5000
    self=sw; down=nil
    wrapped[sw]()
    check(sw.attr.unit=="party2" and sw.attr["sw-cur"]==2,"first press goes to the other tank")
    sw.PostClick(sw)
    ns.auraMemory["Cara|OATH"]=nil
    events:OnEvent("UNIT_SPELLCAST_SUCCEEDED","player","swapcast",1)
    check(ns.oath.Alice=="Cara" and ns.auraMemory["Cara|OATH"]==time+3600,"hidden-name swap credits and reassigns the new tank")
    time=time+1
    wrapped[sw]()
    check(sw.attr.unit=="party2","press within the GCD window retries the same tank")
    time=time+2
    wrapped[sw]()
    check(sw.attr.unit=="party1" and sw.attr["sw-cur"]==1,"next press swaps back")
    self=smart
    owner={GetFrameRef=function() return sw end}
    smart.attr["cq-n"]=0; smart.attr["idle-oath"]=true; smart.attr["oath-u"]="party1"; smart.attr["oath-s"]="Oath of Light"
    sw.attr["sw-cur"]=2
    units.target=nil
    click()
    check(smart.attr.unit1=="party2","Smart Buff idle Oath follows the swap")
    owner=nil
    combat=false
end
-- Blizzard's restricted environment rejects any snippet containing the word "function",
-- even inside a comment.
do
    local src=io.open("Smart.lua"):read("*a")
    local bad
    for body in src:gmatch("%[(=*)%[(.-)%]%1%]") do end
    for eq, body in src:gmatch("%[(=*)%[(.-)%]%1%]") do
        if #eq>0 and body:find("function") then bad=true end
    end
    check(not bad,"secure snippets never contain the word function")
end
-- Raid performance: aura scans survive refreshes until UNIT_AURA or a forced rescan
do
    combat=false
    ns.BeginScan(true)
    local a=ns.ScanBlessings("party1")
    ns.BeginScan()
    check(ns.ScanBlessings("party1")==a,"bar refresh reuses cached scans")
    ns.InvalidateScan("party1")
    check(ns.ScanBlessings("party1")~=a,"UNIT_AURA invalidates one unit")
    local b=ns.ScanBlessings("party1")
    ns.BeginScan(true)
    check(ns.ScanBlessings("party1")~=b,"forced rescan clears the cache")
end
print(count.." checks passed")
