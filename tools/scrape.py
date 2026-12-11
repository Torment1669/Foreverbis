#!/usr/bin/env python3
"""Scrape BiS lists for WoW Forever into data/sources/<source>.json.

Runs in GitHub Actions (see .github/workflows/update-data.yml). Each source is scraped
independently; if one fails or finds nothing, its previous JSON is kept, so a site redesign
never wipes data. Raw HTML and screenshots of failed pages go to debug/ for the workflow log.

    pip install playwright && playwright install chromium
    python tools/scrape.py [--only wowtbc,icyveins,mobalytics,wowhead] [--specs balance-druid,...]
"""
import argparse
import datetime
import json
import pathlib
import re
import sys
import traceback

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from build_data import SPECS, norm_slot  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "data" / "sources"
DEBUG = ROOT / "debug"
TODAY = datetime.date.today().isoformat()

ITEM_RE = re.compile(r"item[=/](\d+)")

# Pulls every table-like structure out of the page: rows of cell texts plus links per cell.
EXTRACT_JS = r"""
() => {
  const out = [];
  const linkInfo = (el) => Array.from(el.querySelectorAll('a[href]')).map(a => ({
      href: a.getAttribute('href') || '', text: (a.innerText || '').trim(),
      wh: a.getAttribute('data-wowhead') || ''}));
  for (const table of document.querySelectorAll('table')) {
    const rows = [];
    for (const tr of table.querySelectorAll('tr')) {
      const cells = Array.from(tr.querySelectorAll('th,td'));
      if (!cells.length) continue;
      rows.push(cells.map(c => ({text: (c.innerText || '').trim(), links: linkInfo(c)})));
    }
    if (rows.length) out.push(rows);
  }
  // div-based grids with role="row"
  const roleRows = Array.from(document.querySelectorAll('[role="row"]'));
  if (roleRows.length) {
    out.push(roleRows.map(r => Array.from(r.querySelectorAll('[role="cell"],[role="gridcell"],[role="columnheader"]'))
      .map(c => ({text: (c.innerText || '').trim(), links: linkInfo(c)}))));
  }
  return out;
}
"""


def item_id(link):
    for k in ("href", "wh"):
        m = ITEM_RE.search(link.get(k) or "")
        if m:
            return int(m.group(1))
    return None


def phase_key(label):
    t = label.lower()
    if "pre" in t:
        return "preraid"
    m = re.search(r"(\d+)", t)
    return f"p{m.group(1)}" if m else re.sub(r"[^a-z0-9]+", "", t) or "preraid"


def tables_to_slots(tables):
    """Find tables with a slot column and turn them into {slot: [items]}."""
    result = {}
    for rows in tables:
        header = [c["text"].lower() for c in rows[0]]
        slot_i = next((i for i, h in enumerate(header) if h in ("slot", "item slot")), None)
        if slot_i is None:
            continue
        gear_i = next((i for i, h in enumerate(header) if h in ("gear", "item", "name", "best in slot")), None)
        src_i = next((i for i, h in enumerate(header) if "source" in h or "location" in h), None)
        ench_i = next((i for i, h in enumerate(header) if "enchant" in h), None)
        for row in rows[1:]:
            if len(row) <= slot_i:
                continue
            slot = norm_slot(row[slot_i]["text"].split("\n")[0])
            if not slot:
                continue
            gi = gear_i if gear_i is not None else (1 if slot_i == 0 else 0)
            if gi >= len(row):
                continue
            cell = row[gi]
            item_links = [l for l in cell["links"] if item_id(l) or "spell" not in l["href"]]
            lines = [s.strip() for s in cell["text"].split("\n") if s.strip()]
            name = item_links[0]["text"] if item_links and item_links[0]["text"] else (lines[0] if lines else "")
            if not name or name.lower() in ("none", "-", "no off hand"):
                continue
            it = {"name": name}
            iid = item_id(item_links[0]) if item_links else None
            if iid:
                it["id"] = iid
            enchant = None
            if ench_i is not None and ench_i < len(row):
                enchant = row[ench_i]["text"].split("\n")[0].strip() or None
            elif len(cell["links"]) > 1:
                enchant = cell["links"][1]["text"] or None
            elif len(lines) > 1:
                enchant = lines[1]
            if enchant and enchant not in ("-", "None"):
                it["enchant"] = enchant
            if src_i is not None and src_i < len(row):
                it["src"] = " ".join(row[src_i]["text"].split())
            # second "finger"/"trinket" row without a number -> slot 2
            if slot in ("finger1", "trinket1") and slot in result and result[slot] and \
                    not re.search(r"\d", row[slot_i]["text"]):
                alt = slot[:-1] + "2"
                if alt not in result:
                    slot = alt
            result.setdefault(slot, []).append(it)
    return result


def save_debug(page, name):
    DEBUG.mkdir(exist_ok=True)
    try:
        (DEBUG / f"{name}.html").write_text(page.content(), encoding="utf-8")
        page.screenshot(path=str(DEBUG / f"{name}.png"), full_page=True)
    except Exception:
        pass


def goto(page, url):
    resp = page.goto(url, wait_until="domcontentloaded", timeout=45000)
    try:
        page.wait_for_load_state("networkidle", timeout=15000)
    except Exception:
        pass
    # cookie banners: decline / reject non-essential where offered
    for label in ("Reject All", "Reject all", "Decline", "Only necessary", "Necessary only"):
        try:
            b = page.get_by_role("button", name=label)
            if b.count():
                b.first.click(timeout=2000)
                break
        except Exception:
            pass
    return resp


# ----------------------------------------------------------------------------- wowtbc.gg

def wowtbc(page, specs, log):
    gear, phase_names = {}, {}
    for key, _cls, _name in specs:
        url = f"https://wowtbc.gg/warcraftforever/bis-list/{key}/"
        try:
            goto(page, url)
        except Exception as e:
            log(f"wowtbc {key}: load failed {e}")
            continue

        toggle = None
        for role in ("switch", "checkbox"):
            loc = page.get_by_role(role, name=re.compile("realistic", re.I))
            if loc.count():
                toggle = loc.first
                break
        if toggle is None:
            lab = page.get_by_text(re.compile(r"^\s*Realistic\s*$", re.I))
            toggle = lab.first if lab.count() else None

        phases = []
        sel = page.locator("select")
        for i in range(sel.count()):
            opts = [o.strip() for o in sel.nth(i).locator("option").all_inner_texts()]
            if any("pre" in o.lower() or "phase" in o.lower() for o in opts):
                phases = [("select", i, o) for o in opts if o]
                break
        if not phases:
            phases = [("current", None, "Pre Raid")]

        for kind, idx, label in phases:
            if kind == "select":
                try:
                    sel.nth(idx).select_option(label=label)
                    page.wait_for_timeout(600)
                except Exception as e:
                    log(f"wowtbc {key}: phase {label} failed {e}")
                    continue
            pk = phase_key(label)
            phase_names[pk] = label.replace("Pre Raid", "Pre-raid")
            for mode in ("realistic", "full"):
                if toggle is not None:
                    try:
                        want = mode == "realistic"
                        state = None
                        try:
                            state = toggle.is_checked()
                        except Exception:
                            state = (toggle.get_attribute("aria-checked") == "true")
                        if state is not None and state != want:
                            toggle.click()
                            page.wait_for_timeout(600)
                    except Exception as e:
                        log(f"wowtbc {key}: toggle failed {e}")
                elif mode == "full":
                    continue
                slots = tables_to_slots(page.evaluate(EXTRACT_JS))
                if slots:
                    gear.setdefault(key, {}).setdefault(pk, {})[mode] = slots
                else:
                    save_debug(page, f"wowtbc-{key}-{pk}-{mode}")
        log(f"wowtbc {key}: {sum(len(m) for m in gear.get(key, {}).values())} lists")
    return {"source": "wowtbc.gg", "updated": TODAY, "phase_names": phase_names, "gear": gear}


# ----------------------------------------------------------------------------- Icy Veins

ICY_ROLE = {
    "balance-druid": "ranged-dps", "feral-tank-druid": "tank", "feral-dps-druid": "melee-dps",
    "restoration-druid": "healer", "beast-mastery-hunter": "ranged-dps", "marksmanship-hunter": "ranged-dps",
    "survival-hunter": "ranged-dps", "arcane-mage": "ranged-dps", "fire-mage": "ranged-dps",
    "frost-mage": "ranged-dps", "holy-paladin": "healer", "protection-paladin": "tank",
    "retribution-paladin": "melee-dps", "discipline-priest": "healer", "holy-priest": "healer",
    "shadow-priest": "ranged-dps", "assassination-rogue": "melee-dps", "combat-rogue": "melee-dps",
    "subtlety-rogue": "melee-dps", "elemental-shaman": "ranged-dps", "enhancement-shaman": "melee-dps",
    "restoration-shaman": "healer", "affliction-warlock": "ranged-dps", "demonology-warlock": "ranged-dps",
    "destruction-warlock": "ranged-dps", "arms-warrior": "melee-dps", "fury-warrior": "melee-dps",
    "protection-warrior": "tank",
}


def icyveins(page, specs, log):
    gear = {}
    for key, _c, _n in specs:
        role = ICY_ROLE.get(key)
        if not role:
            continue
        slug = key.replace("feral-tank-", "feral-").replace("feral-dps-", "feral-")
        url = f"https://www.icy-veins.com/wow-forever/{slug}-{role}-pve-gear-best-in-slot"
        try:
            resp = goto(page, url)
            if resp and resp.status >= 400:
                log(f"icy {key}: HTTP {resp.status}")
                continue
        except Exception as e:
            log(f"icy {key}: {e}")
            continue
        slots = tables_to_slots(page.evaluate(EXTRACT_JS))
        if slots:
            # Icy publishes one list per phase; show it under both Realistic and Full.
            gear[key] = {"preraid": {"realistic": slots, "full": slots}}
        else:
            save_debug(page, f"icy-{key}")
        log(f"icy {key}: {len(slots)} slots")
    return {"source": "Icy Veins", "updated": TODAY, "gear": gear}


# ----------------------------------------------------------------------------- Mobalytics / Wowhead

def discover_links(page, index_url, pattern):
    goto(page, index_url)
    hrefs = page.eval_on_selector_all("a[href]", "els => els.map(e => e.href)")
    return sorted({h for h in hrefs if re.search(pattern, h, re.I)})


def match_spec(url, specs):
    u = url.lower()
    best = None
    for key, cls, name in specs:
        words = [w for w in key.split("-") if w not in ("dps",)]
        if all(w in u for w in words):
            if best is None or len(key) > len(best):
                best = key
    return best


def generic_guides(page, specs, log, source, index_url, pattern):
    gear = {}
    try:
        links = discover_links(page, index_url, pattern)
    except Exception as e:
        log(f"{source}: index failed {e}")
        return {"source": source, "updated": TODAY, "gear": gear}
    log(f"{source}: {len(links)} candidate guide links")
    for url in links:
        key = match_spec(url, specs)
        if not key or key in gear:
            continue
        try:
            goto(page, url)
        except Exception as e:
            log(f"{source} {key}: {e}")
            continue
        slots = tables_to_slots(page.evaluate(EXTRACT_JS))
        if slots:
            gear[key] = {"preraid": {"realistic": slots, "full": slots}}
        else:
            save_debug(page, f"{source.lower().replace(' ', '')}-{key}")
        log(f"{source} {key}: {len(slots)} slots from {url}")
    return {"source": source, "updated": TODAY, "gear": gear}


def mobalytics(page, specs, log):
    return generic_guides(page, specs, log, "Mobalytics", "https://mobalytics.gg/wow-forever/bis-lists",
                          r"mobalytics\.gg/wow-forever/.*(bis|gear)")


def wowhead(page, specs, log):
    return generic_guides(page, specs, log, "Wowhead", "https://www.wowhead.com/forever/guides",
                          r"wowhead\.com/forever/guide.*(bis|best-in-slot|gear)")


SCRAPERS = {"wowtbc": wowtbc, "icyveins": icyveins, "mobalytics": mobalytics, "wowhead": wowhead}
FILES = {"wowtbc": "wowtbc.json", "icyveins": "icyveins.json", "mobalytics": "mobalytics.json",
         "wowhead": "wowhead.json"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default=",".join(SCRAPERS))
    ap.add_argument("--specs", default="")
    args = ap.parse_args()
    specs = [s for s in SPECS if not args.specs or s[0] in args.specs.split(",")]

    from playwright.sync_api import sync_playwright

    summary = []
    with sync_playwright() as p:
        browser = p.chromium.launch()
        ctx = browser.new_context(user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) ForeverBIS-data/1.0",
                                  viewport={"width": 1400, "height": 1000})
        page = ctx.new_page()
        for name in args.only.split(","):
            fn = SCRAPERS.get(name)
            if not fn:
                continue
            try:
                data = fn(page, specs, print)
            except Exception:
                traceback.print_exc()
                summary.append(f"{name}: FAILED, kept previous data")
                continue
            n = len(data.get("gear") or {})
            if n == 0:
                summary.append(f"{name}: found nothing, kept previous data")
                continue
            out = OUT_DIR / FILES[name]
            old = json.loads(out.read_text()) if out.exists() else {}
            if args.specs and old.get("gear"):
                old["gear"].update(data["gear"])
                data["gear"] = old["gear"]
            out.write_text(json.dumps(data, indent=1, ensure_ascii=False), encoding="utf-8")
            summary.append(f"{name}: {n} specs")
        browser.close()
    print("\n".join(["", "Summary:"] + summary))


if __name__ == "__main__":
    main()
