"""HTML parsers for each BiS site. Pure functions on page HTML, so they can be tested offline
against the pages the scraper saves (tools/test_parsers.py)."""
import re

from bs4 import BeautifulSoup

ITEM_RE = re.compile(r"item[=/](\d+)")
QUALITY = {"poor": 0, "common": 1, "uncommon": 2, "rare": 3, "epic": 4, "legendary": 5, "artifact": 6}


def _text(el):
    return " ".join(el.get_text(" ", strip=True).split()) if el else ""


def _norm_slot(raw, norm_slot):
    return norm_slot(raw.replace("_", " ").replace("-", " "))


# ----------------------------------------------------------------------------- wowtbc.gg

def wowtbc_toggle_active(html):
    soup = BeautifulSoup(html, "lxml")
    t = soup.select_one("button.bis__toggle")
    return None if t is None else ("active" in (t.get("class") or []))


def parse_wowtbc(html, norm_slot):
    """wowtbc.gg BiS page -> {slot: [item, ...]}. Cards: div.bis__card#<slot> > .item"""
    soup = BeautifulSoup(html, "lxml")
    out = {}
    for card in soup.select("div.bis__card"):
        slot = _norm_slot(card.get("id") or "", norm_slot)
        if not slot:
            continue
        for it in card.select(".item"):
            name_el = it.select_one(".item__name")
            name = _text(name_el)
            if not name or name.lower() in ("none", "no off hand", "-"):
                continue
            entry = {"name": name}
            for cls in name_el.get("class") or []:
                if cls in QUALITY:
                    entry["q"] = QUALITY[cls]
            icon = it.select_one("img.item__icon")
            if icon and icon.get("src"):
                m = re.search(r"/([A-Za-z0-9_\-]+)\.(?:webp|png|jpg|jpeg)$", icon["src"])
                if m:
                    entry["icon"] = m.group(1)
            ench = _text(it.select_one(".item__enchant"))
            if ench:
                entry["enchant"] = ench
            src = " - ".join(x for x in (_text(it.select_one(".item__instance")), _text(it.select_one(".item__boss"))) if x)
            if src:
                entry["src"] = src
            link = it.select_one("a[href*='item=']")
            if link:
                m = ITEM_RE.search(link["href"])
                if m:
                    entry["id"] = int(m.group(1))
            out.setdefault(slot, []).append(entry)
    return out


# ----------------------------------------------------------------------------- Wowhead

def _wowhead_slot(heading):
    h = heading.lower()
    if not h.startswith("best in slot") and not h.startswith("best weapons"):
        return None
    checks = [
        (("ranged", "wand", "bow", "gun", "crossbow", "idol", "totem", "libram", "relic"), "ranged"),
        (("off-hand", "offhand", "off hand", "shield", "held in"), "offhand"),
        (("two-hand", "one-hand", "main hand", "main-hand", "weapon"), "mainhand"),
        (("head",), "head"), (("shoulder",), "shoulder"), (("back", "cloak"), "back"),
        (("chest",), "chest"), (("wrist", "bracer"), "wrist"), (("hand", "glove"), "hands"),
        (("waist", "belt"), "waist"), (("leg",), "legs"), (("feet", "boot"), "feet"),
        (("neck",), "neck"), (("ring",), "ring"), (("trinket",), "trinket"),
    ]
    for words, slot in checks:
        if any(w in h for w in words):
            return slot
    return None


def _first_panel(table):
    """False when the table sits in a tab panel that is not the first of its group."""
    panel = table.find_parent(attrs={"role": "tabpanel"})
    if panel is None:
        return True
    prev = panel.find_previous_sibling(attrs={"role": "tabpanel"})
    return prev is None


def _cell_link_name(cell):
    a = cell.find("a", href=ITEM_RE) or cell.find("a", href=re.compile(r"spell[=/]"))
    if a and _text(a):
        return _text(a), (int(ITEM_RE.search(a["href"]).group(1)) if ITEM_RE.search(a["href"]) else None)
    t = _text(cell)
    half = t[: len(t) // 2].strip()
    if half and t == f"{half} {half}":  # "Name Name" (icon alt text + link text)
        t = half
    return t, None


def parse_wowhead(html, norm_slot=None):
    """Wowhead Forever BiS guide (one page per spec) -> {phase_key: {slot: [item, ...]}}

    The page has:
      * ranked per-slot tables (Rank | Item | Source) under "Best in Slot <slot> for ..." headings:
        these are the guide's pre-raid picks -> "preraid"
      * an overall table (Slot | Name | Source) under "Best In Slot Gear for ... in Phase N" or
        "... Set Overview": the phase's full BiS -> "pN" (p1 when no number is given)
      * an enchant table (Slot | Enchant | Source), merged into the top item of each slot
    """
    soup = BeautifulSoup(html, "lxml")
    page_phase = "p1"
    for h in soup.find_all(["h1", "h2"]):
        m = re.search(r"phase\s*(\d+)", _text(h), re.I)
        if m and "best in slot" in _text(h).lower():
            page_phase = f"p{m.group(1)}"
            break

    preraid, overall, enchants, seen = {}, {}, {}, set()
    for table in soup.find_all("table"):
        rows = table.find_all("tr")
        if len(rows) < 2 or not _first_panel(table):
            continue
        head = [_text(c).lower() for c in rows[0].find_all(["th", "td"])]

        if "slot" in head and norm_slot is not None:
            slot_i = head.index("slot")
            name_i = next((i for i, h in enumerate(head) if h in ("name", "item", "gear")), None)
            ench_i = next((i for i, h in enumerate(head) if h == "enchant"), None)
            src_i = next((i for i, h in enumerate(head) if "source" in h), None)
            target = None
            if name_i is not None and not overall:
                target = overall
            elif ench_i is not None and not enchants:
                target = enchants
            if target is None:
                continue
            for row in rows[1:]:
                cells = row.find_all(["td", "th"])
                if slot_i >= len(cells):
                    continue
                slot = _norm_slot(_text(cells[slot_i]), norm_slot)
                if not slot:
                    continue
                if target is enchants:
                    if ench_i < len(cells):
                        name, _ = _cell_link_name(cells[ench_i])
                        if name:
                            enchants[slot] = name
                    continue
                if name_i >= len(cells):
                    continue
                name, iid = _cell_link_name(cells[name_i])
                if not name:
                    continue
                entry = {"name": name}
                if iid:
                    entry["id"] = iid
                if src_i is not None and src_i < len(cells) and _text(cells[src_i]) not in ("", "Unknown"):
                    entry["src"] = _text(cells[src_i])
                overall.setdefault(slot, []).append(entry)
            continue

        if "item" not in head:
            continue
        heading = _text(table.find_previous(["h2", "h3", "h4"]))
        slot = _wowhead_slot(heading)
        if not slot or heading in seen:
            continue
        seen.add(heading)
        item_i = head.index("item")
        src_i = next((i for i, h in enumerate(head) if "source" in h), None)
        items = []
        for row in rows[1:]:
            cells = row.find_all(["td", "th"])
            if item_i >= len(cells):
                continue
            a = cells[item_i].find("a", href=ITEM_RE)
            if not a or not _text(a):
                continue
            entry = {"name": _text(a), "id": int(ITEM_RE.search(a["href"]).group(1))}
            q = re.search(r"\bq(\d)\b", " ".join(a.get("class") or []))
            if q:
                entry["q"] = int(q.group(1))
            if src_i is not None and src_i < len(cells) and _text(cells[src_i]):
                entry["src"] = _text(cells[src_i])
            items.append(entry)
        if not items:
            continue
        if slot in ("ring", "trinket"):
            base = "finger" if slot == "ring" else "trinket"
            preraid.setdefault(base + "1", items)
            preraid.setdefault(base + "2", items[1:] + items[:1] if len(items) > 1 else items)
        else:
            preraid.setdefault(slot, items)

    out = {}
    for phase, slots in (("preraid", preraid), (page_phase, overall)):
        if not slots:
            continue
        for slot, items in slots.items():
            if slot in enchants and items and "enchant" not in items[0]:
                items[0] = dict(items[0], enchant=enchants[slot])
        out[phase] = slots
    return out


# ----------------------------------------------------------------------------- generic tables (Icy Veins, Mobalytics)

def parse_tables(html, norm_slot):
    """Any page with a table that has a Slot column -> {slot: [item, ...]}"""
    soup = BeautifulSoup(html, "lxml")
    out = {}
    for table in soup.find_all("table"):
        rows = table.find_all("tr")
        if len(rows) < 2:
            continue
        head = [_text(c).lower() for c in rows[0].find_all(["th", "td"])]
        slot_i = next((i for i, h in enumerate(head) if h in ("slot", "item slot")), None)
        if slot_i is None:
            continue
        item_i = next((i for i, h in enumerate(head) if h in ("item", "gear", "name", "best in slot")), None)
        if item_i is None:
            item_i = 1 if slot_i == 0 else 0
        src_i = next((i for i, h in enumerate(head) if "source" in h or "location" in h), None)
        for row in rows[1:]:
            cells = row.find_all(["td", "th"])
            if max(slot_i, item_i) >= len(cells):
                continue
            slot = _norm_slot(_text(cells[slot_i]), norm_slot)
            if not slot:
                continue
            a = cells[item_i].find("a", href=ITEM_RE)
            name = _text(a) if a else _text(cells[item_i])
            if not name:
                continue
            entry = {"name": name}
            if a:
                entry["id"] = int(ITEM_RE.search(a["href"]).group(1))
            if src_i is not None and src_i < len(cells):
                entry["src"] = _text(cells[src_i])
            if slot in ("finger1", "trinket1") and slot in out and not re.search(r"\d", _text(cells[slot_i])):
                slot = slot[:-1] + "2" if (slot[:-1] + "2") not in out else slot
            out.setdefault(slot, []).append(entry)
    return out
