#!/usr/bin/env python3
"""Scrape BiS lists for WoW Forever into data/sources/<source>.json.

Runs in GitHub Actions (see .github/workflows/update-data.yml). Each source is scraped
independently; if one fails or finds nothing, its previous JSON is kept, so a site redesign
never wipes data. Raw HTML and screenshots of failed pages go to debug/ for the workflow log.

    pip install playwright beautifulsoup4 lxml && playwright install chromium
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
from parsers import parse_tables, parse_wowhead, parse_wowtbc  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "data" / "sources"
DEBUG = ROOT / "debug"
TODAY = datetime.date.today().isoformat()

def phase_key(label):
    t = label.lower()
    if "pre" in t:
        return "preraid"
    m = re.search(r"(\d+)", t)
    return f"p{m.group(1)}" if m else re.sub(r"[^a-z0-9]+", "", t) or "preraid"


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
# Page: div.bis__card#<slot> cards, a "Realistic" button.bis__toggle (class "active" when on),
# and a custom "Phase & Level" dropdown (div.dropdown__wrapper > button.dropdown).

PHASE_LABEL = re.compile(r"^\s*(pre\s*-?\s*raid|phase\s*\d+.*)\s*$", re.I)


def wowtbc_phase_options(page, key, log):
    """Open the Phase & Level dropdown and return the option labels it shows."""
    wrap = page.locator(".dropdown__wrapper").filter(has_text="Phase")
    if not wrap.count():
        return []
    try:
        wrap.first.locator("button.dropdown").click(timeout=3000)
        page.wait_for_timeout(500)
        if key == "balance-druid":
            save_debug(page, "wowtbc-phase-dropdown-open")
        labels = page.evaluate(r"""() => {
            const re = /^\s*(pre\s*-?\s*raid|phase\s*\d+.*)\s*$/i;
            const seen = new Set(), out = [];
            for (const el of document.querySelectorAll('body *')) {
              if (el.children.length) continue;
              const t = (el.innerText || '').trim();
              if (t && re.test(t) && el.offsetParent !== null && !seen.has(t)) { seen.add(t); out.push(t); }
            }
            return out;
        }""")
        page.keyboard.press("Escape")
        page.mouse.click(5, 5)
        return labels
    except Exception as e:
        log(f"wowtbc {key}: could not open phase dropdown ({e})")
        return []


def wowtbc_select_phase(page, label):
    wrap = page.locator(".dropdown__wrapper").filter(has_text="Phase").first
    current = wrap.locator("button.dropdown").inner_text().strip()
    if current.lower() == label.lower():
        return True
    wrap.locator("button.dropdown").click(timeout=3000)
    page.wait_for_timeout(300)
    page.get_by_text(label, exact=True).last.click(timeout=3000)
    page.wait_for_timeout(800)
    return wrap.locator("button.dropdown").inner_text().strip().lower() == label.lower()


def wowtbc_set_realistic(page, want):
    btn = page.locator("button.bis__toggle")
    if not btn.count():
        return None
    active = "active" in (btn.first.get_attribute("class") or "")
    if active != want:
        btn.first.click()
        page.wait_for_timeout(800)
        active = "active" in (btn.first.get_attribute("class") or "")
    return active == want


def wowtbc(page, specs, log):
    gear, phase_names = {}, {}
    for key, _cls, _name in specs:
        url = f"https://wowtbc.gg/warcraftforever/bis-list/{key}/"
        try:
            goto(page, url)
        except Exception as e:
            log(f"wowtbc {key}: load failed {e}")
            continue
        if key == "balance-druid":
            # one-off capture of what the expand arrow reveals, for future features
            try:
                page.locator("button.item__arrow").first.click(timeout=2000)
                page.wait_for_timeout(500)
                save_debug(page, "wowtbc-item-expanded")
                page.locator("button.item__arrow").first.click(timeout=2000)
            except Exception:
                pass

        labels = wowtbc_phase_options(page, key, log)
        if not labels:
            cur = page.locator(".dropdown__wrapper").filter(has_text="Phase").locator("button.dropdown")
            labels = [cur.first.inner_text().strip()] if cur.count() else ["Pre Raid"]
        for label in labels:
            try:
                if not wowtbc_select_phase(page, label):
                    log(f"wowtbc {key}: phase '{label}' did not select")
                    continue
            except Exception as e:
                log(f"wowtbc {key}: phase '{label}' failed ({e})")
                continue
            pk = phase_key(label)
            phase_names[pk] = "Pre-raid" if pk == "preraid" else label
            for mode in ("realistic", "full"):
                ok = wowtbc_set_realistic(page, mode == "realistic")
                if ok is False:
                    log(f"wowtbc {key}: could not switch to {mode}")
                    continue
                slots = parse_wowtbc(page.content(), norm_slot)
                if slots:
                    gear.setdefault(key, {}).setdefault(pk, {})[mode] = slots
                else:
                    save_debug(page, f"wowtbc-{key}-{pk}-{mode}")
        got = {pk: sorted(m) for pk, m in gear.get(key, {}).items()}
        log(f"wowtbc {key}: {got}")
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
                log(f"icy {key}: HTTP {resp.status} {url}")
                if key == "balance-druid":
                    save_debug(page, f"icy-{key}-http{resp.status}")
                continue
        except Exception as e:
            log(f"icy {key}: {e}")
            continue
        slots = parse_tables(page.content(), norm_slot)
        if slots:
            # Icy publishes one list per phase; show it under both Realistic and Full.
            gear[key] = {"preraid": {"realistic": slots, "full": slots}}
        else:
            save_debug(page, f"icy-{key}")
        log(f"icy {key}: {len(slots)} slots")
    return {"source": "Icy Veins", "updated": TODAY, "gear": gear}


# ----------------------------------------------------------------------------- Wowhead
# Guides live at /forever/guide/classes/<class>/<spec>/bis-gear (feral has -tank).
# Each slot has a "Best in Slot <slot> for ..." heading and a Rank | Item | Source table.

WOWHEAD_PATHS = {
    "balance-druid": ["druid/balance/bis-gear"],
    "feral-tank-druid": ["druid/feral/bis-gear-tank", "druid/feral/bis-gear"],
    "feral-dps-druid": ["druid/feral/bis-gear", "druid/feral/bis-gear-dps"],
    "restoration-druid": ["druid/restoration/bis-gear"],
    "beast-mastery-hunter": ["hunter/beast-mastery/bis-gear"],
    "marksmanship-hunter": ["hunter/marksmanship/bis-gear"],
    "survival-melee-hunter": ["hunter/survival/bis-gear"],
}
for _key, _cls, _n in SPECS:
    if _key not in WOWHEAD_PATHS and _key != "survival-hunter" and _key != "shockadin-paladin":
        _spec, _class = _key.rsplit("-", 1)
        WOWHEAD_PATHS[_key] = [f"{_class}/{_spec}/bis-gear"]


def wowhead(page, specs, log):
    gear = {}
    for key, _c, _n in specs:
        for path in WOWHEAD_PATHS.get(key, []):
            for suffix in ("", "-pre-raid"):
                url = f"https://www.wowhead.com/forever/guide/classes/{path}{suffix}"
                try:
                    resp = goto(page, url)
                except Exception as e:
                    log(f"wowhead {key}: {e}")
                    continue
                if resp and resp.status >= 400:
                    if not suffix:
                        log(f"wowhead {key}: HTTP {resp.status} {url}")
                    continue
                phase, slots = parse_wowhead(page.content())
                if slots:
                    # Wowhead publishes one ranked list per phase; show it under both toggles.
                    gear.setdefault(key, {})[phase] = {"realistic": slots, "full": slots}
                    log(f"wowhead {key}: {phase} {len(slots)} slots")
                elif not suffix:
                    save_debug(page, f"wowhead-{key}")
            if key in gear:
                break
    return {"source": "Wowhead", "updated": TODAY, "gear": gear}


# ----------------------------------------------------------------------------- Mobalytics

def mobalytics(page, specs, log):
    gear = {}
    try:
        goto(page, "https://mobalytics.gg/wow-forever/bis-lists")
        hrefs = page.eval_on_selector_all("a[href]", "els => els.map(e => e.href)")
    except Exception as e:
        log(f"mobalytics: index failed {e}")
        return {"source": "Mobalytics", "updated": TODAY, "gear": gear}
    links = sorted({h for h in hrefs if "mobalytics.gg/wow-forever/" in h and re.search(r"bis|gear", h, re.I)
                    and h.rstrip("/") != "https://mobalytics.gg/wow-forever/bis-lists"})
    log(f"mobalytics: {len(links)} candidate links")
    if not links:
        save_debug(page, "mobalytics-index")
    for url in links:
        key = None
        for k, _c, _n in specs:
            words = [w for w in k.split("-") if w not in ("dps",)]
            if all(w in url.lower() for w in words) and (key is None or len(k) > len(key)):
                key = k
        if not key or key in gear:
            continue
        try:
            goto(page, url)
        except Exception as e:
            log(f"mobalytics {key}: {e}")
            continue
        slots = parse_tables(page.content(), norm_slot)
        if slots:
            gear[key] = {"preraid": {"realistic": slots, "full": slots}}
        else:
            save_debug(page, f"mobalytics-{key}")
        log(f"mobalytics {key}: {len(slots)} slots from {url}")
    return {"source": "Mobalytics", "updated": TODAY, "gear": gear}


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
