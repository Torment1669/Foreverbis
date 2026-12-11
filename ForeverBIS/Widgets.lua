-- Small UI helpers shared by the tabs.
local _, ns = ...

-- Dropdown that uses the modern Blizzard menu when it exists, otherwise a button that cycles values.
-- items(): list of { text = "...", value = any }
function ns.CreateSelector(parent, width, items, getValue, onSelect)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    if ok and dd and dd.SetupMenu then
        dd:SetWidth(width)
        dd:SetupMenu(function(_, root)
            for _, it in ipairs(items()) do
                root:CreateRadio(it.text, function() return getValue() == it.value end, function()
                    onSelect(it.value)
                end, it.value)
            end
        end)
        function dd:Refresh()
            if self.GenerateMenu then self:GenerateMenu() end
        end
        return dd
    end

    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    function b:Refresh()
        local cur = getValue()
        for _, it in ipairs(items()) do
            if it.value == cur then
                self:SetText(it.text)
                return
            end
        end
        self:SetText("-")
    end
    b:SetScript("OnClick", function(self)
        local list, cur, idx = items(), getValue(), 0
        for i, it in ipairs(list) do
            if it.value == cur then idx = i end
        end
        local nxt = list[idx % math.max(#list, 1) + 1]
        if nxt then onSelect(nxt.value) end
    end)
    return b
end

function ns.CreateCheck(parent, label, getValue, onChange)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local text = cb.Text or cb.text
    if not text then
        text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    end
    text:SetFontObject("GameFontHighlightSmall")
    text:SetText(label)
    cb.label = text
    cb:SetScript("OnClick", function(self) onChange(self:GetChecked() and true or false) end)
    function cb:Refresh() self:SetChecked(getValue()) end
    return cb
end

-- Button that looks pressed while selected.
function ns.CreateToggleButton(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    function b:SetSelected(on)
        if on then
            self:LockHighlight()
            self:GetFontString():SetTextColor(1, 0.82, 0)
        else
            self:UnlockHighlight()
            self:GetFontString():SetTextColor(1, 1, 1)
        end
    end
    return b
end

-- Square item button with icon, quality border, owned tick, warning and disagreement marks.
function ns.CreateItemButton(parent, size)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(size, size)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    b:SetBackdropColor(0, 0, 0, 0.6)
    b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.owned = b:CreateTexture(nil, "OVERLAY")
    b.owned:SetSize(16, 16)
    b.owned:SetPoint("BOTTOMRIGHT", 4, -4)
    b.owned:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    b.owned:Hide()

    b.warn = b:CreateTexture(nil, "OVERLAY")
    b.warn:SetSize(16, 16)
    b.warn:SetPoint("TOPRIGHT", 4, 4)
    b.warn:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    b.warn:Hide()

    b.dot = b:CreateTexture(nil, "OVERLAY")
    b.dot:SetSize(8, 8)
    b.dot:SetPoint("TOPLEFT", -3, 3)
    b.dot:SetColorTexture(1, 0.6, 0.1, 1)
    b.dot:Hide()

    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    return b
end
