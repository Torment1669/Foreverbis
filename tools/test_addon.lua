-- Offline smoke test: loads the addon with a stubbed WoW API and exercises the main paths.
-- Run from the repo root:  lua5.1 tools/test_addon.lua [legacy]
-- "legacy" makes the modern dropdown and tooltip APIs unavailable to test the fallbacks.
local legacy = arg and arg[1] == "legacy"
local failures = 0
local function check(cond, msg)
    if not cond then
        failures = failures + 1
        io.stderr:write("FAIL: " .. msg .. "\n")
    end
end

-- ------------------------------------------------------------ mock widgets
local Mock = {}
local methods = {}
local allObjects = {}
Mock.__index = function(t, k)
    if methods[k] then return methods[k] end
    -- unknown WoW methods are no-ops; unknown fields are nil, like real frames
    if type(k) == "string" and k:match("^[A-Z]") and not k:match("^ForeverBIS") then
        return function() return nil end
    end
    return nil
end
local function newObj(kind, name)
    local o = setmetatable({ __kind = kind, scripts = {}, shown = true, w = 0, h = 0, text = "" }, Mock)
    allObjects[#allObjects + 1] = o
    if name then _G[name] = o end
    return o
end
function methods:SetSize(w, h) self.w, self.h = w, h end
function methods:SetWidth(w) self.w = w end
function methods:SetHeight(h) self.h = h end
function methods:GetWidth() return self.w end
function methods:GetHeight() return self.h end
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:GetScript(k) return self.scripts[k] end
function methods:HookScript(k, fn) self.scripts[k] = fn end
function methods:HasScript() return true end
function methods:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown = false end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:CreateFontString() return newObj("FontString") end
function methods:CreateTexture() return newObj("Texture") end
function methods:GetFontString() local fs = rawget(self, "fs") or newObj("FontString"); rawset(self, "fs", fs); return fs end
function methods:GetChecked() return self.checked end
function methods:SetChecked(v) self.checked = v end
function methods:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function methods:GetFacing() return 0 end
function methods:HasFocus() return false end
function methods:GetCenter() return 100, 100 end
function methods:GetEffectiveScale() return 1 end
function methods:SetTexture(t) self.texture = t end
function methods:SetupMenu(gen) self.gen = gen end
function methods:GenerateMenu()
    local root = { radios = {} }
    function root:CreateRadio(text, isSel, setSel, data) table.insert(self.radios, { text = text, isSel = isSel, setSel = setSel }) end
    self.gen(self, root)
    self.lastRoot = root
end
-- GameTooltip needs AddLine capture
function methods:AddLine(t) self.lines = self.lines or {}; table.insert(self.lines, t) end
function methods:AddDoubleLine(a, b) self.lines = self.lines or {}; table.insert(self.lines, a .. " || " .. b) end
function methods:SetOwner() self.lines = {} end
function methods:GetItem() return self.itemName, self.itemLink end

function CreateFrame(kind, name, parent, template)
    if legacy and kind == "DropdownButton" then error("unknown frame type") end
    if kind == "DropdownButton" then
        local o = newObj(kind, name)
        return o
    end
    local o = newObj(kind, name)
    if template == "UICheckButtonTemplate" then o.Text = newObj("FontString") end
    if template == "BasicFrameTemplateWithInset" then o.TitleText = newObj("FontString") end
    if legacy and kind == "DropdownButton" then o.SetupMenu = nil end
    return o
end

-- ------------------------------------------------------------ mock API
UIParent = newObj("Frame")
Minimap = newObj("Frame"); Minimap.w = 140
GameTooltip = newObj("GameTooltip")
ItemRefTooltip = newObj("GameTooltip")
UISpecialFrames = {}
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
C_Timer = { After = function(_, fn) fn() end }
NUM_BAG_SLOTS = 4
LOCALIZED_CLASS_NAMES_MALE = { DRUID = "Druid", MAGE = "Mage" }
ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.44, b = 0.87 }, [4] = { r = 0.64, g = 0.21, b = 0.93 } }
function UnitClass() return "Druid", "DRUID" end
function GetCursorPosition() return 0, 0 end
function IsModifiedClick() return false end
local printed = {}
print_orig = print
function print(...) table.insert(printed, table.concat({ ... }, " ")) end

-- Items the "client" knows: Feralheart Cowl (equipped, unenchanted) and Rune Band of Wizardry (in bags)
local items = {
    [16000] = { "Feralheart Cowl", 3, "Interface\\Icons\\cowl" },
    [16001] = { "Rune Band of Wizardry", 4, "Interface\\Icons\\ring" },
    [13444] = { "Major Mana Potion", 1, "Interface\\Icons\\potion" },
}
local INV = { HeadSlot = 1, NeckSlot = 2, ShoulderSlot = 3, BackSlot = 15, ChestSlot = 5, WristSlot = 9,
    HandsSlot = 10, WaistSlot = 6, LegsSlot = 7, FeetSlot = 8, Finger0Slot = 11, Finger1Slot = 12,
    Trinket0Slot = 13, Trinket1Slot = 14, MainHandSlot = 16, SecondaryHandSlot = 17 } -- no RangedSlot (modern client)
function GetInventorySlotInfo(name)
    if not INV[name] then error("Invalid inventory slot") end
    return INV[name], "Interface\\PaperDoll\\" .. name
end
function GetInventoryItemLink(_, slot)
    if slot == 1 then return "|cff0070dd|Hitem:16000:0:0|h[Feralheart Cowl]|h|r" end
end
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
    GetContainerItemLink = function(bag, slot)
        if bag == 0 and slot == 1 then return "|cffa335ee|Hitem:16001::|h[Rune Band of Wizardry]|h|r" end
        if bag == 0 and slot == 2 then return "|cffffffff|Hitem:13444::|h[Major Mana Potion]|h|r" end
    end,
    GetContainerItemInfo = function(bag, slot) return { stackCount = slot == 2 and 7 or 1 } end,
}
local function getItemInfo(x)
    local id = type(x) == "number" and x or nil
    if not id then for k, v in pairs(items) do if v[1] == x then id = k end end end
    local v = id and items[id]
    if not v then return nil end
    return v[1], "|Hitem:" .. id .. "|h[" .. v[1] .. "]|h", v[2], 60, 60, "Armor", "Cloth", 1, "INVTYPE_HEAD", v[3]
end
C_Item = {
    GetItemInfo = getItemInfo,
    GetItemInfoInstant = function(x) if type(x) == "number" then return x end end, -- names not cached
    GetItemIconByID = function(id) return items[id] and items[id][3] end,
    GetItemCount = function(x)
        local name = type(x) == "number" and items[x] and items[x][1] or x
        if name == "Major Mana Potion" then return 7 end
        return 0
    end,
    RequestLoadItemDataByID = function() end,
}
local tooltipHook
if not legacy then
    Enum = { TooltipDataType = { Item = 0 } }
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) tooltipHook = fn end }
end
SlashCmdList = {}

-- ------------------------------------------------------------ load addon in TOC order
local ns = {}
local toc = io.open("ForeverBIS/ForeverBIS.toc"):read("*a")
for file in toc:gmatch("\n([%w\\_]+%.lua)") do
    local path = "ForeverBIS/" .. file:gsub("\\", "/")
    local chunk = assert(loadfile(path))
    chunk("ForeverBIS", ns)
end

-- fixed gear fixture so the checks don't depend on the scraped data
ns.Data.gear["wowtbc.gg"]["balance-druid"] = { preraid = { realistic = {
    head = { { n = "Feralheart Cowl", e = "Arcanum of Focus", s = "Quest" }, { n = "Whitemend Hood", s = "Crafted" } },
    neck = { { n = "Nacreous Shell Necklace", e = "Enchant Necklace - Spell Power" } },
    finger1 = { { n = "Rune Band of Wizardry" } },
    trinket1 = { { n = "Weakness Analyzer", i = "inv_misc_enggizmos_19", q = 3 } },
    ranged = { { n = "Swarming Idol" } } } } }
ns.Data.gear["wowtbc.gg"]["feral-tank-druid"] = { preraid = { realistic = {
    head = { { n = "Mask of the Unforgiven" } } } } }
ns.Data.gear["Wowhead"]["balance-druid"] = nil
ns.Data.gear["wowtbc.gg"]["arcane-mage"] = { preraid = { realistic = { finger1 = { { n = "Channeler's Ring" } } } } }
ns.Data.gear["wowtbc.gg"]["balance-druid"].preraid.realistic.finger2 = { { n = "Channeler's Ring" } }

-- add consumables test data for one source so the tab has rows
ns.Data.consumables["Wowhead"]["balance-druid"] = { realistic = {
    { n = "Major Mana Potion", c = "Potion" }, { n = "Greater Arcane Elixir", c = "Elixir", q = 3 } } }
-- second gear source that disagrees on head, to exercise the markers
ns.Data.gear["Mobalytics"]["balance-druid"] = { preraid = { realistic = {
    head = { { n = "Whitemend Hood", s = "Crafted", e = "Arcanum of Focus" } },
    neck = { { n = "Nacreous Shell Necklace", e = "Enchant Necklace - Spell Power" } } } } }

-- fire login
local loginFrame
for _, o in ipairs(allObjects) do if o.scripts.OnEvent then loginFrame = o end end
loginFrame.scripts.OnEvent(loginFrame, "PLAYER_LOGIN")
check(ns.db and ns.char, "saved variables initialised")
check(ns.char.spec == "balance-druid", "default spec is first druid spec, got " .. tostring(ns.char.spec))
check(ns.owned["feralheart cowl"], "equipped item detected")
check(ns.owned["rune band of wizardry"], "bag item detected")
check(ns.db.itemIDs["feralheart cowl"] == 16000, "item id learned from link")

-- open window
SlashCmdList.FOREVERBIS("")
local f = ns.frame
check(f and f:IsShown(), "window opens with /fbis")
local head = f.gear.slots.head
check(head.nameText.text == "Feralheart Cowl", "head slot shows BiS item, got " .. tostring(head.nameText.text))
check(head.icon.texture == "Interface\\Icons\\cowl", "head icon from learned id")
check(head.owned.shown, "owned tick on head")
check(head.warn.shown, "missing enchant warning on unenchanted cowl")
check(head.enchText.text == "Arcanum of Focus", "enchant shown")
check(head.dot.shown, "disagreement dot on head (Mobalytics differs)")
check(not f.gear.slots.neck.dot.shown, "no disagreement on neck")
check(f.gear.slots.ranged.nameText.text == "Swarming Idol", "ranged/relic slot still shows when the client has no RangedSlot")
check(f.footer.text:find("2 / 6 owned"), "footer owned count: " .. tostring(f.footer.text))
local tr = f.gear.slots.trinket1
check(tr.icon.texture == "Interface\\Icons\\inv_misc_enggizmos_19", "icon from site data before the client knows the item")

-- slot tooltip
head.scripts.OnEnter(head)
local tip = table.concat(GameTooltip.lines, "\n")
check(tip:find("Each list's pick"), "slot tooltip lists every source")
check(tip:find("Mobalytics || Whitemend Hood"), "slot tooltip shows Mobalytics pick")
check(tip:find("no enchant"), "slot tooltip warns about missing enchant")
head.scripts.OnLeave(head)

-- toggles
f.chkEnch.checked = false; f.chkEnch.scripts.OnClick(f.chkEnch)
check(head.enchText.text == "" and not head.warn.shown, "enchants hidden when unticked")
f.btnFull.scripts.OnClick(f.btnFull)
check(head.nameText.text == "", "full mode has no wowtbc data yet -> empty")
check(f.footer.text:find("no Full BiS"), "footer explains missing list: " .. f.footer.text)
f.btnReal.scripts.OnClick(f.btnReal)

-- selectors
f.specDD:Refresh()
if not legacy then
    local radios = f.specDD.lastRoot.radios
    check(#radios == 4, "4 druid specs in spec menu, got " .. #radios)
    radios[2].setSel()
    check(ns.char.spec == "feral-tank-druid", "spec change via menu")
    check(f.gear.slots.head.nameText.text == "Mask of the Unforgiven", "feral tank head")
    f.classDD:Refresh()
    for _, r in ipairs(f.classDD.lastRoot.radios) do if r.text:find("Mage") then r.setSel() end end
    check(ns.char.spec == "arcane-mage", "class change picks first spec, got " .. ns.char.spec)
else
    f.specDD.scripts.OnClick(f.specDD)
    check(ns.char.spec == "feral-tank-druid", "legacy cycle button changes spec")
    check(f.specDD.text == "Feral tank", "legacy button label")
end

-- consumables tab
ns.char.class, ns.char.spec, ns.char.source = "DRUID", "balance-druid", "Wowhead"
f.tabCons.scripts.OnClick(f.tabCons)
check(f.cons:IsShown() and not f.gear:IsShown(), "consumables tab shown")
local r1 = f.cons.rows[1]
check(r1.name.text == "Major Mana Potion" and r1.count.text == "7 /", "potion row with bag count")
check(f.cons.rows[2].edit.text == "3", "target from data")
check(f.footer.text:find("1 / 2 stocked"), "consumables footer: " .. f.footer.text)
ns.char.source = "wowtbc.gg"; ns.RefreshUI(true)
check(f.cons.empty.shown, "empty message when source has no consumables")

-- item tooltip hook
if tooltipHook then
    GameTooltip.lines = {}
    GameTooltip.itemName, GameTooltip.itemLink = "Channeler's Ring", "|Hitem:22339::|h[Channeler's Ring]|h"
    tooltipHook(GameTooltip, { id = 22339 })
    local t = table.concat(GameTooltip.lines, "\n")
    check(t:find("Forever BIS") and t:find("Balance"), "item tooltip shows BiS lines for druid")
    check(not t:find("Arcane"), "class filter hides mage specs")
    SlashCmdList.FOREVERBIS("tooltip all")
    GameTooltip.lines = {}
    tooltipHook(GameTooltip, { id = 22339 })
    t = table.concat(GameTooltip.lines, "\n")
    check(t:find("Arcane Mage"), "tooltip all shows other classes")
end

-- slash commands
SlashCmdList.FOREVERBIS("minimap")
check(ns.db.minimap.hide == true, "minimap toggle")
SlashCmdList.FOREVERBIS("help")
SlashCmdList.FOREVERBIS("reset")
ForeverBIS_OnAddonCompartmentClick()
check(not f:IsShown(), "compartment click toggles window closed")

print_orig((legacy and "[legacy] " or "[modern] ") .. (failures == 0 and "all checks passed" or (failures .. " check(s) failed")))
os.exit(failures == 0 and 0 or 1)
