-- Consumables tab: the selected list's consumables, which sources include each, and how many you carry.
local _, ns = ...

local ROW_H, MAX_ROWS = 30, 12
local DEFAULT_TARGET = 5

local function target(entry)
    local t = ns.char.targets[ns.lower(entry.n)]
    return t or entry.q or DEFAULT_TARGET
end

local function sourcesWith(spec, mode, name)
    local out = {}
    for _, src in ipairs(ns.Data.sources) do
        local list = ns.GetConsumables(src, spec, mode)
        if list then
            for _, it in ipairs(list) do
                if ns.lower(it.n) == ns.lower(name) then
                    out[src] = true
                    break
                end
            end
        end
    end
    return out
end

local function CreateRow(panel, i)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(panel:GetWidth() - 12, ROW_H)
    row:SetPoint("TOPLEFT", 6, -24 - (i - 1) * (ROW_H + 2))

    row.btn = ns.CreateItemButton(row, ROW_H - 2)
    row.btn:SetPoint("LEFT", 0, 0)
    row.btn:SetScript("OnEnter", function(self)
        if not self.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local id = ns.ItemID(self.entry)
        if id then GameTooltip:SetItemByID(id) else GameTooltip:SetText(self.entry.n, 1, 1, 1) end
        GameTooltip:Show()
    end)
    row.btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.btn, "TOPRIGHT", 8, -2)
    row.name:SetWidth(240)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.cat = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.cat:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)

    row.pips = {}
    for j, src in ipairs(ns.Data.sources) do
        local p = CreateFrame("Frame", nil, row, "BackdropTemplate")
        p:SetSize(22, 16)
        p:SetPoint("LEFT", row, "LEFT", 300 + (j - 1) * 25, 0)
        p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
        p.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        p.text:SetPoint("CENTER")
        p.text:SetText(ns.SOURCE_SHORT[src] or "?")
        p:EnableMouse(true)
        p:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(src .. (self.on and " recommends this" or " does not list this"))
            GameTooltip:Show()
        end)
        p:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.pips[j] = p
    end

    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.count:SetPoint("RIGHT", row, "RIGHT", -52, 0)
    row.count:SetJustifyH("RIGHT")

    row.edit = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.edit:SetSize(36, 20)
    row.edit:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.edit:SetAutoFocus(false)
    row.edit:SetNumeric(true)
    row.edit:SetMaxLetters(3)
    row.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEditFocusLost", function(self)
        if row.entry then
            ns.char.targets[ns.lower(row.entry.n)] = tonumber(self:GetText()) or DEFAULT_TARGET
            ns.RequestRefresh()
        end
    end)
    return row
end

function ns.CreateConsumablesPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints()
    panel.rows = {}

    local h1 = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h1:SetPoint("TOPLEFT", 6, -6)
    h1:SetText("Consumable")
    local h2 = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h2:SetPoint("TOPLEFT", 306, -6)
    h2:SetText("Lists")
    local h3 = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h3:SetPoint("TOPRIGHT", -10, -6)
    h3:SetText("In bags / target")

    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.empty:SetPoint("CENTER")
    panel.empty:SetWidth(parent:GetWidth() - 80)

    for i = 1, MAX_ROWS do panel.rows[i] = CreateRow(panel, i) end

    function panel:Refresh()
        local st = ns.char
        local list = ns.GetConsumables(st.source, st.spec, st.mode) or {}
        self.ready, self.count = 0, #list
        for i, row in ipairs(self.rows) do
            local e = list[i]
            row.entry, row.btn.entry = e, e
            if e then
                row:Show()
                local icon, q = ns.ItemVisual(e)
                row.btn.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                local r, g, b = ns.QualityColor(q)
                row.btn:SetBackdropBorderColor(r, g, b, 1)
                row.name:SetText(e.n)
                row.name:SetTextColor(r, g, b)
                row.cat:SetText(e.c or "")
                local has = sourcesWith(st.spec, st.mode, e.n)
                for j, src in ipairs(ns.Data.sources) do
                    local p = row.pips[j]
                    p.on = has[src]
                    if p.on then p:SetBackdropColor(0.1, 0.45, 0.35, 1) else p:SetBackdropColor(0.2, 0.2, 0.2, 0.8) end
                    p.text:SetTextColor(p.on and 1 or 0.5, p.on and 1 or 0.5, p.on and 1 or 0.5)
                end
                local have, want = ns.ItemCount(e), target(e)
                row.count:SetText(have .. " /")
                if have >= want then
                    row.count:SetTextColor(0.2, 1, 0.2)
                    self.ready = self.ready + 1
                else
                    row.count:SetTextColor(1, 0.35, 0.35)
                end
                if not row.edit:HasFocus() then row.edit:SetText(tostring(want)) end
            else
                row:Hide()
            end
        end
        if #list == 0 then
            self.empty:SetText(("%s has no %s consumables list for this spec yet.\n\nThe daily data update fills this in as the sites publish them."):format(
                st.source, st.mode == "full" and "Full BiS" or "Realistic"))
            self.empty:Show()
        else
            self.empty:Hide()
        end
    end

    function panel:FooterText()
        if (self.count or 0) == 0 then return "" end
        return ("%d / %d stocked   |cff888888set a target in the box on each row|r"):format(self.ready, self.count)
    end

    return panel
end
