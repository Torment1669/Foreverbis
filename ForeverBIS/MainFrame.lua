-- Main window: tabs, list controls, content and footer.
local _, ns = ...

local W, H = 600, 580

local function classItems()
    local seen, out = {}, {}
    for _, s in ipairs(ns.Data.specs) do
        if not seen[s.class] then
            seen[s.class] = true
            local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[s.class] or s.class
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[s.class]
            if c and c.WrapTextInColorCode then name = c:WrapTextInColorCode(name) end
            out[#out + 1] = { text = name, value = s.class }
        end
    end
    return out
end

local function specItems()
    local out = {}
    for _, s in ipairs(ns.SpecsForClass(ns.char.class)) do out[#out + 1] = { text = s.name, value = s.key } end
    return out
end

local function phaseItems()
    local out = {}
    for _, p in ipairs(ns.Data.phases) do out[#out + 1] = { text = p.name, value = p.key } end
    return out
end

local function sourceItems()
    local out = {}
    for _, src in ipairs(ns.Data.sources) do
        local st = ns.char
        local has = ns.GetList(src, st.spec, st.phase, st.mode) ~= nil
        out[#out + 1] = { text = has and src or ("|cff888888" .. src .. "|r"), value = src }
    end
    return out
end

local function Build()
    local f = CreateFrame("Frame", "ForeverBISFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.point = { p, rp, x, y }
    end)
    if ns.db.point then
        local p = ns.db.point
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("CENTER")
    end
    tinsert(UISpecialFrames, "ForeverBISFrame")

    local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not f.TitleText then title:SetPoint("TOP", 0, -5) end
    title:SetText("Forever BIS")

    -- tabs
    f.tabGear = ns.CreateToggleButton(f, 110, "Gear", function() ns.char.tab = "gear"; ns.RefreshUI() end)
    f.tabGear:SetPoint("TOPLEFT", 14, -30)
    f.tabCons = ns.CreateToggleButton(f, 110, "Consumables", function() ns.char.tab = "cons"; ns.RefreshUI() end)
    f.tabCons:SetPoint("LEFT", f.tabGear, "RIGHT", 4, 0)

    -- row 1: class, spec, phase
    f.classDD = ns.CreateSelector(f, 130, classItems, function() return ns.char.class end, function(v)
        ns.char.class = v
        local specs = ns.SpecsForClass(v)
        ns.char.spec = specs[1] and specs[1].key
        ns.RefreshUI(true)
    end)
    f.classDD:SetPoint("TOPLEFT", 14, -60)
    f.specDD = ns.CreateSelector(f, 140, specItems, function() return ns.char.spec end, function(v)
        ns.char.spec = v
        ns.RefreshUI(true)
    end)
    f.specDD:SetPoint("LEFT", f.classDD, "RIGHT", 8, 0)
    f.phaseDD = ns.CreateSelector(f, 110, phaseItems, function() return ns.char.phase end, function(v)
        ns.char.phase = v
        ns.RefreshUI(true)
    end)
    f.phaseDD:SetPoint("LEFT", f.specDD, "RIGHT", 8, 0)
    f.sourceDD = ns.CreateSelector(f, 130, sourceItems, function() return ns.char.source end, function(v)
        ns.char.source = v
        ns.RefreshUI(true)
    end)
    f.sourceDD:SetPoint("LEFT", f.phaseDD, "RIGHT", 8, 0)

    -- row 2: realistic / full, checkboxes
    f.btnReal = ns.CreateToggleButton(f, 90, "Realistic", function() ns.char.mode = "realistic"; ns.RefreshUI(true) end)
    f.btnReal:SetPoint("TOPLEFT", 14, -90)
    f.btnFull = ns.CreateToggleButton(f, 90, "Full BiS", function() ns.char.mode = "full"; ns.RefreshUI(true) end)
    f.btnFull:SetPoint("LEFT", f.btnReal, "RIGHT", 2, 0)
    f.chkEnch = ns.CreateCheck(f, "Show enchants", function() return ns.char.showEnchants end, function(v)
        ns.char.showEnchants = v
        ns.RefreshUI()
    end)
    f.chkEnch:SetPoint("LEFT", f.btnFull, "RIGHT", 14, 0)
    f.chkDis = ns.CreateCheck(f, "Show disagreements", function() return ns.char.showDisagree end, function(v)
        ns.char.showDisagree = v
        ns.RefreshUI()
    end)
    f.chkDis:SetPoint("LEFT", f.chkEnch.label, "RIGHT", 12, 0)

    -- content area
    local content = CreateFrame("Frame", nil, f, "BackdropTemplate")
    content:SetPoint("TOPLEFT", 12, -120)
    content:SetSize(W - 24, H - 120 - 34)
    content:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    content:SetBackdropColor(0, 0, 0, 0.25)
    f.content = content
    f.gear = ns.CreateGearPanel(content)
    f.cons = ns.CreateConsumablesPanel(content)

    -- footer
    f.footer = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.footer:SetPoint("BOTTOMLEFT", 16, 12)
    f.footer:SetPoint("BOTTOMRIGHT", -16, 12)
    f.footer:SetJustifyH("LEFT")
    f.footer:SetWordWrap(false)

    f:SetScript("OnShow", function()
        ns.ScanOwned()
        ns.RefreshUI(true)
    end)
    return f
end

function ns.RefreshUI(menusChanged)
    local f = ns.frame
    if not f then return end
    local st = ns.char
    if menusChanged then
        for _, dd in ipairs({ f.classDD, f.specDD, f.phaseDD, f.sourceDD }) do dd:Refresh() end
    end
    f.tabGear:SetSelected(st.tab == "gear")
    f.tabCons:SetSelected(st.tab == "cons")
    f.btnReal:SetSelected(st.mode == "realistic")
    f.btnFull:SetSelected(st.mode == "full")
    f.chkEnch:Refresh()
    f.chkDis:Refresh()
    f.chkEnch:SetShown(st.tab == "gear")
    f.chkEnch.label:SetShown(st.tab == "gear")
    f.chkDis:SetShown(st.tab == "gear")
    f.chkDis.label:SetShown(st.tab == "gear")

    local panel = st.tab == "cons" and f.cons or f.gear
    f.gear:SetShown(panel == f.gear)
    f.cons:SetShown(panel == f.cons)
    panel:Refresh()
    f.footer:SetText(panel:FooterText())
end

function ns.Toggle()
    if not ns.db then return end
    if not ns.frame then ns.frame = Build() ; ns.frame:Hide() end
    ns.frame:SetShown(not ns.frame:IsShown())
end
