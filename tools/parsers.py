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


def parse_wowhead(html):
    """Wowhead Forever BiS guide -> (phase_key, {slot: [item, ...]})"""
    soup = BeautifulSoup(html, "lxml")
    phase = "preraid"
    for h in soup.find_all(["h1", "h2"]):
        t = _text(h)
        m = re.search(r"phase\s*(\d+)", t, re.I)
        if m and "best in slot" in t.lower():
            phase = f"p{m.group(1)}"
            break
        if re.search(r"pre-?\s?raid", t, re.I) and "best in slot" in t.lower():
            phase = "preraid"
            break
    out, seen = {}, set()
    for table in soup.find_all("table"):
        rows = table.find_all("tr")
        if len(rows) < 2:
            continue
        head = [_text(c).lower() for c in rows[0].find_all(["th", "td"])]
        if "item" not in head:
            continue
        heading_el = table.find_previous(["h2", "h3", "h4"])
        heading = _text(heading_el)
        slot = _wowhead_slot(heading)
        if not slot or heading in seen or not _first_panel(table):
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
            if not a:
                continue
            name = _text(a)
            if not name:
                continue
            entry = {"name": name, "id": int(ITEM_RE.search(a["href"]).group(1))}
            q = re.search(r"\bq(\d)\b", " ".join(a.get("class") or []))
            if q:
                entry["q"] = int(q.group(1))
            if src_i is not None and src_i < len(cells):
                src = _text(cells[src_i])
                if src:
                    entry["src"] = src
            items.append(entry)
        if not items:
            continue
        if slot in ("ring", "trinket"):
            base = "finger" if slot == "ring" else "trinket"
            out.setdefault(base + "1", items)
            out.setdefault(base + "2", items[1:] + items[:1] if len(items) > 1 else items)
        else:
            out.setdefault(slot, items)
    return phase, out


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
