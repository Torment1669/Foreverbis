-- Gear tab: character-screen layout with the selected BiS list.
local _, ns = ...

local SIZE, STEP, LABEL_W = 40, 42, 135
local LEFT = { "head", "neck", "shoulder", "back", "chest", "wrist" }
local RIGHT = { "hands", "waist", "legs", "feet", "finger1", "finger2", "trinket1", "trinket2" }
local BOTTOM = { "mainhand", "offhand", "ranged" }

local FALLBACK_SLOT_TEX = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged"

local function slotTexture(key)
    local info = ns.SLOTS[key]
    local ok, _, tex = pcall(GetInventorySlotInfo, info.inv)
    return (ok and tex) or FALLBACK_SLOT_TEX
end

local function modeName(mode) return mode == "full" and "Full BiS" or "Realistic" end

local function topOf(source, slot)
    local st = ns.char
    local list = ns.GetList(source, st.spec, st.phase, st.mode)
    local items = list and list[slot]
    return items and items[1], items
end

local function disagrees(slot)
    local st = ns.char
    local mine = topOf(st.source, slot)
    for _, src in ipairs(ns.SourcesWithList(st.spec, st.phase, st.mode)) do
        if src ~= st.source then
            local other = topOf(src, slot)
            if other and mine then
                if ns.lower(other.n) ~= ns.lower(mine.n) then return true end
                if st.showEnchants and (other.e or "") ~= (mine.e or "") then return true end
            elseif other or mine then
                return true
            end
        end
    end
    return false
end

local function ShowSlotTooltip(btn)
    local st, slot = ns.char, btn.slotKey
    local top, items = topOf(st.source, slot)
    GameTooltip:SetOwner(btn, btn.side == "right" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    GameTooltip.ForeverBISOwner = true
    local id = top and ns.ItemID(top)
    if id then
        GameTooltip:SetItemByID(id)
    else
        GameTooltip:SetText(top and top.n or ns.SLOTS[slot].label, 1, 1, 1)
        if top and top.s then GameTooltip:AddLine(top.s, 0.7, 0.7, 0.7) end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("%s - %s - %s"):format(st.source, modeName(st.mode), ns.PhaseName(st.phase)), 1, 0.82, 0)
    if items then
        for i, it in ipairs(items) do
            local _, q = ns.ItemVisual(it)
            local r, g, b = ns.QualityColor(q)
            local right, rr, rg, rb = it.s or "", 0.6, 0.6, 0.6
            if ns.IsOwned(it) then right, rr, rg, rb = "Owned", 0.2, 1, 0.2 end
            GameTooltip:AddDoubleLine(i .. ". " .. it.n, right, r, g, b, rr, rg, rb)
            if st.showEnchants and it.e then
                GameTooltip:AddLine("     " .. it.e, 0.1, 1, 0.1)
            end
        end
        if ns.MissingEnchant(slot, top) then
            GameTooltip:AddLine("Your equipped " .. top.n .. " has no enchant.", 1, 0.3, 0.3)
        end
    else
        GameTooltip:AddLine("No " .. modeName(st.mode) .. " list for this slot yet.", 0.6, 0.6, 0.6)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Each list's pick", 1, 0.82, 0)
    for _, src in ipairs(ns.Data.sources) do
        local t = topOf(src, slot)
        if t then
            local _, q = ns.ItemVisual(t)
            local r, g, b = ns.QualityColor(q)
            GameTooltip:AddDoubleLine(src, t.n, 0.8, 0.8, 0.8, r, g, b)
            if st.showEnchants and t.e then GameTooltip:AddDoubleLine(" ", t.e, 1, 1, 1, 0.1, 1, 0.1) end
        else
            GameTooltip:AddDoubleLine(src, "no list yet", 0.5, 0.5, 0.5, 0.5, 0.5, 0.5)
        end
    end
    if id then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Shift-click to link, Ctrl-click to preview", 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
end

local function OnSlotClick(btn)
    local top = topOf(ns.char.source, btn.slotKey)
    local id = top and ns.ItemID(top)
    if not id then return end
    local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, link = GetItemInfo(id)
    link = link or ("item:" .. id)
    if IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    elseif IsModifiedClick("DRESSUP") and DressUpItemLink then
        DressUpItemLink(link)
    end
end

local function CreateSlot(panel, key, side, x, y)
    local btn = ns.CreateItemButton(panel, SIZE)
    btn.slotKey, btn.side = key, side
    btn:SetPoint("TOPLEFT", x, y)
    btn.emptyTex = slotTexture(key)
    btn:SetScript("OnEnter", ShowSlotTooltip)
    btn:SetScript("OnLeave", function()
        GameTooltip.ForeverBISOwner = nil
        GameTooltip:Hide()
    end)
    btn:SetScript("OnClick", OnSlotClick)

    local just = side == "right" and "RIGHT" or "LEFT"
    local function fs(font)
        local s = panel:CreateFontString(nil, "OVERLAY", font)
        s:SetWidth(LABEL_W)
        s:SetJustifyH(just)
        s:SetWordWrap(false)
        return s
    end
    btn.nameText = fs("GameFontHighlightSmall")
    btn.enchText = fs("GameFontGreenSmall")
    btn.slotText = fs("GameFontDisableSmall")
    if side == "right" then
        btn.nameText:SetPoint("TOPRIGHT", btn, "TOPLEFT", -6, -1)
    else
        btn.nameText:SetPoint("TOPLEFT", btn, "TOPRIGHT", 6, -1)
    end
    btn.enchText:SetPoint("TOP" .. just, btn.nameText, "BOTTOM" .. just, 0, -1)
    btn.slotText:SetPoint("TOP" .. just, btn.enchText, "BOTTOM" .. just, 0, -1)
    panel.slots[key] = btn
    return btn
end

local function DressModel(panel)
    local m = panel.model
    if not m then return end
    local st = ns.char
    local key = table.concat({ st.source, st.spec, st.phase, st.mode }, "|")
    local ids = {}
    for _, slot in ipairs(ns.SLOT_ORDER) do
        local top = topOf(st.source, slot)
        local id = top and ns.ItemID(top)
        if id then ids[#ids + 1] = id end
    end
    key = key .. "|" .. table.concat(ids, ",")
    if panel.dressedKey == key then return end
    panel.dressedKey = key
    pcall(function()
        m:SetUnit("player")
        m:Undress()
        for _, id in ipairs(ids) do m:TryOn("item:" .. id) end
    end)
end

function ns.CreateGearPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints()
    panel.slots = {}

    for i, key in ipairs(LEFT) do CreateSlot(panel, key, "left", 6, -4 - (i - 1) * STEP) end
    local rightX = parent:GetWidth() - 6 - SIZE
    for i, key in ipairs(RIGHT) do CreateSlot(panel, key, "right", rightX, -4 - (i - 1) * STEP) end
    local rowW = #BOTTOM * (SIZE + 6 + 120) + (#BOTTOM - 1) * 8
    local startX = (parent:GetWidth() - rowW) / 2
    for i, key in ipairs(BOTTOM) do
        local btn = CreateSlot(panel, key, "left", startX + (i - 1) * (SIZE + 6 + 120 + 8), -4 - 8 * STEP - 22)
        btn.nameText:SetWidth(120); btn.enchText:SetWidth(120); btn.slotText:SetWidth(120)
    end

    -- character model in the middle, wearing the selected list
    local mx1, mx2 = 6 + SIZE + 6 + LABEL_W + 4, rightX - 6 - LABEL_W - 4
    local ok, model = pcall(CreateFrame, "DressUpModel", nil, panel)
    if ok and model then
        model:SetPoint("TOPLEFT", mx1, -24)
        model:SetPoint("BOTTOMRIGHT", panel, "TOPLEFT", mx2, -4 - 8 * STEP - 12)
        model:EnableMouse(true)
        model:SetScript("OnMouseDown", function(self, button)
            if button == "LeftButton" then self.dragX = GetCursorPosition() end
        end)
        model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
        model:SetScript("OnUpdate", function(self)
            if self.dragX then
                local x = GetCursorPosition()
                self:SetFacing((self:GetFacing() or 0) + (x - self.dragX) * 0.02)
                self.dragX = x
            end
        end)
        panel.model = model
    end
    panel.heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.heading:SetPoint("TOP", panel, "TOPLEFT", (mx1 + mx2) / 2, -4)
    panel.sub = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.sub:SetPoint("TOP", panel.heading, "BOTTOM", 0, -2)

    function panel:Refresh()
        local st = ns.char
        local spec = ns.SpecByKey(st.spec)
        self.heading:SetText(spec and spec.name or "")
        self.sub:SetText(st.source .. " - " .. modeName(st.mode) .. " - " .. ns.PhaseName(st.phase))
        local owned, total = 0, 0
        for key, btn in pairs(self.slots) do
            local top = topOf(st.source, key)
            if top then
                total = total + 1
                local icon, q = ns.ItemVisual(top)
                btn.icon:SetTexture(icon or btn.emptyTex)
                btn.icon:SetDesaturated(not icon)
                local r, g, b = ns.QualityColor(q)
                btn:SetBackdropBorderColor(r, g, b, 1)
                btn.nameText:SetText(top.n)
                btn.nameText:SetTextColor(r, g, b)
                btn.enchText:SetText(st.showEnchants and top.e or "")
                local isOwned = ns.IsOwned(top)
                if isOwned then owned = owned + 1 end
                btn.owned:SetShown(isOwned)
                btn.warn:SetShown(st.showEnchants and ns.MissingEnchant(key, top))
            else
                btn.icon:SetTexture(btn.emptyTex)
                btn.icon:SetDesaturated(true)
                btn:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
                btn.nameText:SetText("")
                btn.enchText:SetText("")
                btn.owned:Hide()
                btn.warn:Hide()
            end
            btn.slotText:SetText(ns.SLOTS[key].label)
            btn.dot:SetShown(st.showDisagree and disagrees(key))
        end
        DressModel(self)
        self.owned, self.total = owned, total
    end

    function panel:FooterText()
        local st = ns.char
        if (self.total or 0) == 0 then
            local others = ns.SourcesWithList(st.spec, st.phase, st.mode)
            local hint = #others > 0 and (" Try " .. table.concat(others, ", ") .. ".") or ""
            return ("%s has no %s %s list for this spec yet.%s"):format(st.source, modeName(st.mode),
                ns.PhaseName(st.phase), hint)
        end
        local upd = ns.Data.updated[st.source]
        return ("%d / %d owned   |cff888888%s data: %s|r"):format(self.owned, self.total, st.source, upd or "?")
    end

    return panel
end
