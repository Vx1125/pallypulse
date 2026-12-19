-- Run at the end of regression.lua. Exercise the actual discovery, layout and
-- input paths with representative unit buttons, without loading third-party code.
return function(ns, check)
    local noop = function() end
    local methods = { SetAllPoints=noop, SetFrameLevel=noop, SetFont=noop,
        SetText=noop, SetAlpha=noop, SetBackdropBorderColor=noop, SetTexture=noop,
        SetDesaturated=noop, SetColorTexture=noop, SetLooping=noop, SetDuration=noop,
        SetFromAlpha=noop, SetToAlpha=noop, Play=noop, Stop=noop,
        RegisterForClicks=noop, ClearAllPoints=noop }
    function methods:GetName() return self.name end
    function methods:GetObjectType() return self.kind end
    function methods:GetParent() return self.parent end
    function methods:GetFrameLevel() return 5 end
    function methods:SetSize(w,h) self.w,self.h=w,h end
    function methods:GetWidth() return self.w or self.parent.w end
    function methods:GetHeight() return self.h or self.parent.h end
    function methods:SetPoint(p) self.anchor=p end
    function methods:GetAttribute(k) return self.attrs[k] end
    function methods:SetAttribute(k,v) self.attrs[k]=v end
    function methods:EnableMouse(v) self.mouse=v end
    function methods:IsVisible() return not self.hidden end
    function methods:SetShown(on) self.hidden=not on end
    function methods:Show() self.hidden=false end
    function methods:Hide() self.hidden=true end
    function methods:IsPlaying() return false end
    function methods:CreateAnimationGroup() return self end
    function methods:CreateAnimation() return self end
    function CreateFrame(kind,name,parent)
        local f=setmetatable({kind=kind,name=name,parent=parent,attrs={},children={}}, {__index=methods})
        if parent then table.insert(parent.children,f) end
        return f
    end
    ns.W.Text=function() return CreateFrame("FontString") end
    ns.W.IconSlot=function(f,size)
        f:SetSize(size,size)
        for _,k in ipairs({"check","count","strip","timer","icon"}) do f[k]=CreateFrame("Texture") end
    end
    ns.db.frameIcons=true
    ns.db.frameIconClick=true
    ns.db.frameIconSize=22
    ns.assign.Alice={DRUID="KINGS",PALADIN="KINGS"}
    local function button(name,unit)
        local b=CreateFrame("Button",name)
        b:SetSize(100,24)
        b:SetAttribute("unit",unit or "party1")
        b:SetAttribute("type1","heal")
        return b
    end
    ERFPartyHeader=CreateFrame("Frame")
    ERFFlatHeader=CreateFrame("Frame")
    ERFGroupHeader1=CreateFrame("Frame")
    local party,raid,flat=button(nil),button(nil),button(nil)
    ERFPartyHeader:SetAttribute("child1",party)
    ERFFlatHeader:SetAttribute("child1",flat)
    ERFGroupHeader1:SetAttribute("child1",raid)
    ERFPartySelfButton=button("ERFPartySelfButton","player")
    CompactPartyFrameMember1=button("CompactPartyFrameMember1")
    local chain={button("ElvUF_PartyGroup1UnitButton1"),button("CellPartyButton1"),button("Grid2LayoutHeader1UnitButton1"),
        button("VuhDoUnit1"),button("HealBotButton1"),button("CellPreviewButton"),button("ElvUF_PartyTarget","party1target")}
    table.insert(chain,1,{GetObjectType=function() error("unavailable frame") end})
    function EnumerateFrames(f)
        if not f then return chain[1] end
        for i,c in ipairs(chain) do if c==f then return chain[i+1] end end
    end
    ns.RefreshFrameIcons()
    ns.FlushFrameWalk()          -- the frame walk is spread over several frames in game
    ns.RefreshFrameIcons()
    local function passive(f)
        local o=f.children[1]
        -- the frame keeps its own click binding; the only clickable addition is the icon button
        local b=f.children[2]
        return o and o.mouse==false and o.bless and not o.bless.hidden
            and f:GetAttribute("type1")=="heal" and #f.children<=2 and (not b or b.attrs.unit1)
    end
    check(passive(party) and passive(raid) and passive(flat) and passive(ERFPartySelfButton),"EllesmereUI frames keep their own clicks; only the icon casts")
    for i=2,6 do check(passive(chain[i]),chain[i].name.." keeps its click binding") end
    check(chain[2].children[2] and chain[2].children[2].mouse,"addon frames get a clickable blessing icon")
    check(#chain[7].children==0 and #chain[8].children==0,"skip previews and party targets")
    check(not ns.IsGroupUnit("raid1pet") and not ns.IsGroupUnit("raid2target"),"exclude non-player raid tokens")
    local stock=CompactPartyFrameMember1
    check(stock.children[2] and stock.children[2].mouse,"stock click enabled by explicit preference")
    ns.db.frameIconClick=false
    ns.db.iconsLeft=true
    party:SetSize(60,18)
    ns.RefreshFrameIcons()
    check(not stock.children[2].mouse and not stock.children[2].attrs.type1,"stock click releases button when disabled")
    check(party.children[1].size==14 and party.children[1].bless.anchor=="LEFT","fit small frames and move edge")
    party:SetSize(26,10)
    ns.RefreshFrameIcons()
    check(party.children[1].hidden,"suppress unusably small icons")
    ns.db.frameIcons=false
    ns.RefreshFrameIcons()
    check(chain[2].children[1].hidden,"overlay opt-out")
end
