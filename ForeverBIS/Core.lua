-- Forever BIS: core state, item lookups, ownership scanning, tooltips and slash commands.
local ADDON, ns = ...
ns.name = ADDON

ns.SLOTS = {
    head     = { label = "Head",      inv = "HeadSlot" },
    neck     = { label = "Neck",      inv = "NeckSlot" },
    shoulder = { label = "Shoulder",  inv = "ShoulderSlot" },
    back     = { label = "Back",      inv = "BackSlot" },
    chest    = { label = "Chest",     inv = "ChestSlot" },
    wrist    = { label = "Wrist",     inv = "WristSlot" },
    hands    = { label = "Hands",     inv = "HandsSlot" },
    waist    = { label = "Waist",     inv = "WaistSlot" },
    legs     = { label = "Legs",      inv = "LegsSlot" },
    feet     = { label = "Feet",      inv = "FeetSlot" },
    finger1  = { label = "Ring 1",    inv = "Finger0Slot" },
    finger2  = { label = "Ring 2",    inv = "Finger1Slot" },
    trinket1 = { label = "Trinket 1", inv = "Trinket0Slot" },
    trinket2 = { label = "Trinket 2", inv = "Trinket1Slot" },
    mainhand = { label = "Main hand", inv = "MainHandSlot" },
    offhand  = { label = "Off hand",  inv = "SecondaryHandSlot" },
    ranged   = { label = "Ranged / relic", inv = "RangedSlot" },
}
ns.SLOT_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs",
    "feet", "finger1", "finger2", "trinket1", "trinket2", "mainhand", "offhand", "ranged" }

ns.SOURCE_SHORT = { ["wowtbc.gg"] = "wt", ["Wowhead"] = "Wh", ["Mobalytics"] = "Mo", ["Icy Veins"] = "IV" }

local CHAR_DEFAULTS = {
    tab = "gear", source = "wowtbc.gg", phase = "preraid", mode = "realistic",
    showEnchants = true, showDisagree = true, targets = {},
}
local ACCOUNT_DEFAULTS = {
    minimap = { angle = 200, hide = false }, tooltip = "class", itemIDs = {}, point = nil,
}

local function applyDefaults(t, d)
    for k, v in pairs(d) do
        if t[k] == nil then
            if type(v) == "table" then
                t[k] = {}
                applyDefaults(t[k], v)
            else
                t[k] = v
            end
        elseif type(v) == "table" and type(t[k]) == "table" then
            applyDefaults(t[k], v)
        end
    end
end

-- ---------------------------------------------------------------- helpers

local function lower(s) return s and s:lower() or s end
ns.lower = lower

function ns.Print(msg)
    print("|cff33ccffForever BIS|r: " .. tostring(msg))
end

local function ItemAPI(name)
    if C_Item and C_Item[name] then return C_Item[name] end
    return _G[name]
end

function ns.LinkInfo(link)
    if not link then return nil end
    local id, enchant = link:match("item:(%d+):?(%-?%d*)")
    local name = link:match("%[(.-)%]")
    return tonumber(id), tonumber(enchant) or 0, name
end

function ns.LearnID(name, id)
    if not name or not id or not ns.db then return end
    local key = lower(name)
    if ns.db.itemIDs[key] ~= id then ns.db.itemIDs[key] = id end
end

-- Returns itemID for a data entry, using the entry's id or IDs learned in game.
function ns.ItemID(entry)
    if not entry then return nil end
    if entry.id then return entry.id end
    local id = ns.db and ns.db.itemIDs[lower(entry.n)]
    if id then return id end
    local GetItemInfoInstant = ItemAPI("GetItemInfoInstant")
    if GetItemInfoInstant then
        local ok, found = pcall(GetItemInfoInstant, entry.n)
        if ok and found then
            ns.LearnID(entry.n, found)
            return found
        end
    end
    return nil
end

-- icon, quality (may be nil until the client has the item cached)
function ns.ItemVisual(entry)
    local id = ns.ItemID(entry)
    if not id then
        -- data from the site: icon file name and quality, before the client knows the item
        return entry.i and ("Interface\\Icons\\" .. entry.i) or nil, entry.q
    end
    local GetItemInfo = ItemAPI("GetItemInfo")
    local quality, icon
    if GetItemInfo then
        local ok, _, _, q, _, _, _, _, _, _, tex = pcall(GetItemInfo, id)
        if ok then quality, icon = q, tex end
    end
    if not icon then
        local GetIcon = ItemAPI("GetItemIconByID")
        if GetIcon then
            local ok, tex = pcall(GetIcon, id)
            if ok then icon = tex end
        end
    end
    if not quality and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    if not icon and entry.i then icon = "Interface\\Icons\\" .. entry.i end
    return icon, quality or entry.q
end

function ns.QualityColor(q)
    if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
        local c = ITEM_QUALITY_COLORS[q]
        return c.r, c.g, c.b
    end
    return 0.85, 0.85, 0.85
end

function ns.ItemCount(entry)
    local GetItemCount = ItemAPI("GetItemCount")
    if not GetItemCount then return 0 end
    local key = ns.ItemID(entry) or entry.n
    local ok, n = pcall(GetItemCount, key)
    local bags = ns.bagCounts and ns.bagCounts[lower(entry.n)] or 0
    if ok and type(n) == "number" and n > bags then return n end
    return bags
end

-- ---------------------------------------------------------------- data access

function ns.SpecsForClass(class)
    local out = {}
    for _, s in ipairs(ns.Data.specs) do
        if s.class == class then out[#out + 1] = s end
    end
    return out
end

function ns.SpecByKey(key)
    for _, s in ipairs(ns.Data.specs) do
        if s.key == key then return s end
    end
end

function ns.PhaseName(key)
    for _, p in ipairs(ns.Data.phases) do
        if p.key == key then return p.name end
    end
    return key
end

function ns.GetList(source, spec, phase, mode)
    local g = ns.Data.gear[source]
    g = g and g[spec]
    g = g and g[phase]
    return g and g[mode]
end

function ns.GetConsumables(source, spec, mode)
    local c = ns.Data.consumables[source]
    c = c and c[spec]
    return c and c[mode]
end

-- Sources that have a list for this spec/phase/mode.
function ns.SourcesWithList(spec, phase, mode)
    local out = {}
    for _, src in ipairs(ns.Data.sources) do
        if ns.GetList(src, spec, phase, mode) then out[#out + 1] = src end
    end
    return out
end

-- ---------------------------------------------------------------- ownership

ns.owned = {}       -- lower(name) -> true (equipped or in bags)
ns.equipped = {}    -- slotKey -> { id, enchant, name }
ns.bagCounts = {}

local function bagList()
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    local t = {}
    for b = 0, last do t[#t + 1] = b end
    return t
end

function ns.ScanOwned()
    wipe(ns.owned)
    wipe(ns.equipped)
    wipe(ns.bagCounts)
    for key, info in pairs(ns.SLOTS) do
        local ok, slotId = pcall(GetInventorySlotInfo, info.inv)
        if ok and slotId then
            info.id = slotId
            local link = GetInventoryItemLink("player", slotId)
            if link then
                local id, enchant, name = ns.LinkInfo(link)
                if name then
                    ns.owned[lower(name)] = true
                    ns.LearnID(name, id)
                    ns.equipped[key] = { id = id, enchant = enchant, name = name }
                end
            end
        end
    end
    if C_Container and C_Container.GetContainerNumSlots then
        for _, bag in ipairs(bagList()) do
            local n = C_Container.GetContainerNumSlots(bag) or 0
            for slot = 1, n do
                local link = C_Container.GetContainerItemLink(bag, slot)
                if link then
                    local id, _, name = ns.LinkInfo(link)
                    if name then
                        local k = lower(name)
                        ns.owned[k] = true
                        ns.LearnID(name, id)
                        local info = C_Container.GetContainerItemInfo(bag, slot)
                        ns.bagCounts[k] = (ns.bagCounts[k] or 0) + ((info and info.stackCount) or 1)
                    end
                end
            end
        end
    end
end

function ns.IsOwned(entry)
    return entry and ns.owned[lower(entry.n)] or false
end

-- true when the slot's equipped item is this entry, the list wants an enchant and the item has none
function ns.MissingEnchant(slotKey, entry)
    if not entry or not entry.e then return false end
    local eq = ns.equipped[slotKey]
    if not eq or lower(eq.name) ~= lower(entry.n) then return false end
    return (eq.enchant or 0) == 0
end

-- ---------------------------------------------------------------- tooltip index

local index -- lower(name) -> list of hits
function ns.BuildIndex()
    index = {}
    for src, specs in pairs(ns.Data.gear) do
        for specKey, phases in pairs(specs) do
            for phase, modes in pairs(phases) do
                for mode, slots in pairs(modes) do
                    for slot, items in pairs(slots) do
                        for rank, it in ipairs(items) do
                            local k = lower(it.n)
                            index[k] = index[k] or {}
                            table.insert(index[k], { src = src, spec = specKey, phase = phase,
                                mode = mode, slot = slot, rank = rank })
                            if it.id then ns.LearnID(it.n, it.id) end
                        end
                    end
                end
            end
        end
    end
end

local function AddTooltipLines(tooltip, name)
    if not name or not index or ns.db.tooltip == "off" then return end
    local hits = index[lower(name)]
    if not hits then return end
    local _, class = UnitClass("player")
    local bySpec, order = {}, {}
    for _, h in ipairs(hits) do
        local spec = ns.SpecByKey(h.spec)
        if spec and (ns.db.tooltip == "all" or spec.class == class) then
            local key = h.spec .. "|" .. h.phase
            if not bySpec[key] then
                bySpec[key] = { spec = spec, phase = h.phase, parts = {}, seen = {} }
                order[#order + 1] = key
            end
            local tag = (ns.SOURCE_SHORT[h.src] or h.src) .. " " .. (h.mode == "full" and "F" or "R")
                .. (h.rank > 1 and ("#" .. h.rank) or "")
            if not bySpec[key].seen[tag] then
                bySpec[key].seen[tag] = true
                table.insert(bySpec[key].parts, tag)
            end
        end
    end
    if #order == 0 then return end
    tooltip:AddLine(" ")
    tooltip:AddLine("Forever BIS", 0.2, 0.8, 1)
    for i, key in ipairs(order) do
        if i > 8 then
            tooltip:AddLine(("  +%d more"):format(#order - 8), 0.6, 0.6, 0.6)
            break
        end
        local e = bySpec[key]
        local label = e.spec.name
        if ns.db.tooltip == "all" then
            label = label .. " " .. (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.spec.class] or e.spec.class)
        end
        tooltip:AddDoubleLine("  " .. label .. " (" .. ns.PhaseName(e.phase) .. ")", table.concat(e.parts, ", "),
            1, 1, 1, 0.6, 0.9, 0.6)
    end
end

local function HookTooltips()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
            if tooltip.ForeverBISOwner then return end
            local name
            if tooltip.GetItem then
                local n, link = tooltip:GetItem()
                name = n
                if link then
                    local id, _, ln = ns.LinkInfo(link)
                    name = name or ln
                    ns.LearnID(ln or n, id)
                end
            end
            if not name and data and data.id then
                local GetItemInfo = ItemAPI("GetItemInfo")
                name = GetItemInfo and GetItemInfo(data.id)
            end
            AddTooltipLines(tooltip, name)
        end)
    elseif GameTooltip:HasScript("OnTooltipSetItem") then
        GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
            if tooltip.ForeverBISOwner then return end
            local name = tooltip:GetItem()
            AddTooltipLines(tooltip, name)
        end)
    end
end

-- ---------------------------------------------------------------- events

local refreshPending = false
function ns.RequestRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.2, function()
        refreshPending = false
        if ns.frame and ns.frame:IsShown() then ns.RefreshUI() end
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        ForeverBISDB = ForeverBISDB or {}
        ForeverBISCharDB = ForeverBISCharDB or {}
        applyDefaults(ForeverBISDB, ACCOUNT_DEFAULTS)
        applyDefaults(ForeverBISCharDB, CHAR_DEFAULTS)
        ns.db, ns.char = ForeverBISDB, ForeverBISCharDB

        local _, class = UnitClass("player")
        if not ns.char.class then ns.char.class = class end
        if not ns.char.spec or not ns.SpecByKey(ns.char.spec) then
            local specs = ns.SpecsForClass(ns.char.class)
            ns.char.spec = specs[1] and specs[1].key or ns.Data.specs[1].key
        end

        ns.BuildIndex()
        ns.ScanOwned()
        HookTooltips()
        if ns.InitMinimap then ns.InitMinimap() end

        self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        self:RegisterEvent("BAG_UPDATE_DELAYED")
        self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" then
        ns.ScanOwned()
        ns.RequestRefresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        ns.RequestRefresh()
    end
end)

-- ---------------------------------------------------------------- slash

SLASH_FOREVERBIS1 = "/fbis"
SLASH_FOREVERBIS2 = "/foreverbis"
SlashCmdList.FOREVERBIS = function(msg)
    msg = lower((msg or ""):match("^%s*(.-)%s*$"))
    if msg == "" then
        ns.Toggle()
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        if ns.UpdateMinimap then ns.UpdateMinimap() end
        ns.Print("minimap button " .. (ns.db.minimap.hide and "hidden" or "shown"))
    elseif msg == "tooltip" or msg:match("^tooltip ") then
        local want = msg:match("^tooltip (%a+)")
        local cycle = { off = "class", class = "all", all = "off" }
        ns.db.tooltip = (want == "off" or want == "class" or want == "all") and want or cycle[ns.db.tooltip] or "class"
        ns.Print("item tooltips: " .. ns.db.tooltip)
    elseif msg == "reset" then
        ns.db.point = nil
        if ns.frame then
            ns.frame:ClearAllPoints()
            ns.frame:SetPoint("CENTER")
        end
        ns.Print("window position reset")
    else
        ns.Print("/fbis - open or close the window")
        ns.Print("/fbis minimap - show or hide the minimap button")
        ns.Print("/fbis tooltip [off|class|all] - BiS lines on item tooltips")
        ns.Print("/fbis reset - move the window back to the centre")
    end
end

function ForeverBIS_OnAddonCompartmentClick() ns.Toggle() end
function ForeverBIS_OnAddonCompartmentEnter(_, button)
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:SetText("Forever BIS")
    GameTooltip:AddLine("Click to open your BiS lists.", 1, 1, 1)
    GameTooltip:Show()
end
function ForeverBIS_OnAddonCompartmentLeave() GameTooltip:Hide() end
