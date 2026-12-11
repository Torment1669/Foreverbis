#!/usr/bin/env python3
"""Build ForeverBIS/Data/Generated.lua from everything in data/sources/.

Inputs (all optional, merged in this order, later wins per source/spec/phase/mode):
  data/sources/wowtbc_preraid_seed.txt   hand-collected seed (wowtbc.gg, Pre Raid, Realistic)
  data/sources/*.json                    written by tools/scrape.py

JSON shape (one file per source):
{
  "source": "wowtbc.gg",
  "updated": "2026-12-11",
  "gear": {
    "<spec-key>": {
      "<phase-key>": {
        "realistic": {"head": [{"name": "...", "id": 123, "enchant": "...", "src": "..."}, ...], ...},
        "full": {...}
      }
    }
  },
  "consumables": {
    "<spec-key>": {
      "realistic": [{"name": "...", "id": 123, "cat": "Flask"}],
      "full": [...]
    }
  }
}
"""
import datetime
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "data" / "sources"
OUT = ROOT / "ForeverBIS" / "Data" / "Generated.lua"

SOURCES = ["wowtbc.gg", "Wowhead", "Mobalytics", "Icy Veins"]

PHASES = [
    ("preraid", "Pre-raid"),
    ("p1", "Phase 1"),
    ("p2", "Phase 2"),
    ("p3", "Phase 3"),
]


def phase_sort(k):
    if k == "preraid":
        return (0, 0, k)
    m = re.match(r"p(\d+)$", k)
    return (1, int(m.group(1)), k) if m else (2, 0, k)

# spec key -> (CLASS token, display name). Keys match wowtbc.gg URL slugs.
SPECS = [
    ("balance-druid", "DRUID", "Balance"),
    ("feral-tank-druid", "DRUID", "Feral tank"),
    ("feral-dps-druid", "DRUID", "Feral DPS"),
    ("restoration-druid", "DRUID", "Restoration"),
    ("beast-mastery-hunter", "HUNTER", "Beast Mastery"),
    ("marksmanship-hunter", "HUNTER", "Marksmanship"),
    ("survival-hunter", "HUNTER", "Survival"),
    ("survival-melee-hunter", "HUNTER", "Survival melee"),
    ("arcane-mage", "MAGE", "Arcane"),
    ("fire-mage", "MAGE", "Fire"),
    ("frost-mage", "MAGE", "Frost"),
    ("holy-paladin", "PALADIN", "Holy"),
    ("protection-paladin", "PALADIN", "Protection"),
    ("retribution-paladin", "PALADIN", "Retribution"),
    ("shockadin-paladin", "PALADIN", "Shockadin"),
    ("discipline-priest", "PRIEST", "Discipline"),
    ("holy-priest", "PRIEST", "Holy"),
    ("shadow-priest", "PRIEST", "Shadow"),
    ("assassination-rogue", "ROGUE", "Assassination"),
    ("combat-rogue", "ROGUE", "Combat"),
    ("subtlety-rogue", "ROGUE", "Subtlety"),
    ("elemental-shaman", "SHAMAN", "Elemental"),
    ("enhancement-shaman", "SHAMAN", "Enhancement"),
    ("restoration-shaman", "SHAMAN", "Restoration"),
    ("affliction-warlock", "WARLOCK", "Affliction"),
    ("demonology-warlock", "WARLOCK", "Demonology"),
    ("destruction-warlock", "WARLOCK", "Destruction"),
    ("arms-warrior", "WARRIOR", "Arms"),
    ("fury-warrior", "WARRIOR", "Fury"),
    ("protection-warrior", "WARRIOR", "Protection"),
]
SPEC_KEYS = {s[0] for s in SPECS}

SLOTS = ["head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist",
         "legs", "feet", "finger1", "finger2", "trinket1", "trinket2",
         "mainhand", "offhand", "ranged"]

SLOT_ALIASES = {
    "shoulders": "shoulder", "cloak": "back", "wrists": "wrist", "bracers": "wrist",
    "gloves": "hands", "hand": "hands", "belt": "waist", "boots": "feet",
    "finger": "finger1", "trinket": "trinket1", "finger 1": "finger1", "finger 2": "finger2", "ring": "finger1", "ring 1": "finger1",
    "ring 2": "finger2", "trinket 1": "trinket1", "trinket 2": "trinket2",
    "weapon": "mainhand", "main hand": "mainhand", "two hand": "mainhand", "2h": "mainhand",
    "off hand": "offhand", "shield": "offhand", "relic": "ranged", "idol": "ranged",
    "libram": "ranged", "totem": "ranged", "wand": "ranged",
}


def norm_slot(s):
    s = s.strip().lower()
    s = SLOT_ALIASES.get(s, s)
    return s if s in SLOTS else None


def parse_seed(path):
    """Seed text -> {spec: {preraid: {realistic: {slot: [item]}}}}"""
    gear = {}
    spec = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("# "):
            continue
        if line.startswith("## "):
            spec = line[3:].strip()
            if spec not in SPEC_KEYS:
                sys.exit(f"seed: unknown spec {spec}")
            gear.setdefault(spec, {"preraid": {"realistic": {}}})
            continue
        parts = [p.strip() for p in line.split("|")]
        if len(parts) != 4 or spec is None:
            sys.exit(f"seed: bad line: {raw}")
        slot = norm_slot(parts[0])
        if not slot:
            sys.exit(f"seed: bad slot in: {raw}")
        item = {"name": parts[1], "src": parts[3]}
        if parts[2] != "-":
            item["enchant"] = parts[2]
        gear[spec]["preraid"]["realistic"].setdefault(slot, []).append(item)
    return gear


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def lua_item(it):
    parts = [f"n={lua_str(it['name'])}"]
    if it.get("id"):
        parts.append(f"id={int(it['id'])}")
    if it.get("enchant"):
        parts.append(f"e={lua_str(it['enchant'])}")
    if it.get("src"):
        src = it["src"] if len(it["src"]) <= 90 else it["src"][:87].rstrip() + "..."
        parts.append(f"s={lua_str(src)}")
    if it.get("icon") and re.fullmatch(r"[A-Za-z0-9_\-]+", it["icon"]):
        parts.append(f"i={lua_str(it['icon'])}")
    if isinstance(it.get("q"), int):
        parts.append(f"q={it['q']}")
    if it.get("cat"):
        parts.append(f"c={lua_str(it['cat'])}")
    return "{" + ",".join(parts) + "}"


def merge(dst, src):
    for k, v in src.items():
        if isinstance(v, dict) and isinstance(dst.get(k), dict):
            merge(dst[k], v)
        else:
            dst[k] = v


def main():
    gear = {s: {} for s in SOURCES}
    cons = {s: {} for s in SOURCES}
    updated = {}
    phase_names = dict(PHASES)

    seed = SRC_DIR / "wowtbc_preraid_seed.txt"
    if seed.exists():
        merge(gear["wowtbc.gg"], parse_seed(seed))
        updated["wowtbc.gg"] = "2026-12-11"

    for jf in sorted(SRC_DIR.glob("*.json")):
        d = json.loads(jf.read_text(encoding="utf-8"))
        src = d.get("source")
        if src not in SOURCES:
            print(f"skip {jf.name}: unknown source {src}")
            continue
        g = {}
        for spec, phases in (d.get("gear") or {}).items():
            if spec not in SPEC_KEYS:
                print(f"{jf.name}: skip unknown spec {spec}")
                continue
            for phase, modes in phases.items():
                for mode, slots in modes.items():
                    clean = {}
                    for slot, items in slots.items():
                        ns = norm_slot(slot)
                        if ns and items:
                            clean.setdefault(ns, []).extend(i for i in items if i.get("name"))
                    if clean:
                        g.setdefault(spec, {}).setdefault(phase, {})[mode] = clean
        merge(gear[src], g)
        for spec, modes in (d.get("consumables") or {}).items():
            if spec in SPEC_KEYS:
                cons[src].setdefault(spec, {}).update(modes)
        if d.get("updated"):
            updated[src] = d["updated"]
        for k, n in (d.get("phase_names") or {}).items():
            phase_names.setdefault(k, n)

    out = []
    w = out.append
    w("-- Generated by tools/build_data.py. Do not edit by hand.")
    w("local _, ns = ...")
    w("ns.Data = {")
    w(f"  built = {lua_str(datetime.date.today().isoformat())},")
    w("  sources = {" + ",".join(lua_str(s) for s in SOURCES) + "},")
    w("  updated = {" + ",".join(f"[{lua_str(k)}]={lua_str(v)}" for k, v in updated.items()) + "},")
    used = {ph for src in SOURCES for spec in gear[src].values() for ph in spec} | {k for k, _ in PHASES}
    w("  phases = {" + ",".join(f"{{key={lua_str(k)},name={lua_str(phase_names.get(k, k))}}}"
                              for k in sorted(used, key=phase_sort)) + "},")
    w("  specs = {")
    for key, cls, name in SPECS:
        w(f"    {{key={lua_str(key)},class={lua_str(cls)},name={lua_str(name)}}},")
    w("  },")
    w("  gear = {")
    total = 0
    for src in SOURCES:
        w(f"    [{lua_str(src)}] = {{")
        for spec in sorted(gear[src]):
            w(f"      [{lua_str(spec)}] = {{")
            for phase in sorted(gear[src][spec]):
                w(f"        [{lua_str(phase)}] = {{")
                for mode in sorted(gear[src][spec][phase]):
                    w(f"          {mode} = {{")
                    for slot in SLOTS:
                        items = gear[src][spec][phase][mode].get(slot)
                        if items:
                            total += 1
                            w(f"            {slot} = {{" + ",".join(lua_item(i) for i in items) + "},")
                    w("          },")
                w("        },")
            w("      },")
        w("    },")
    w("  },")
    w("  consumables = {")
    for src in SOURCES:
        w(f"    [{lua_str(src)}] = {{")
        for spec in sorted(cons[src]):
            w(f"      [{lua_str(spec)}] = {{")
            for mode, items in sorted(cons[src][spec].items()):
                w(f"        {mode} = {{" + ",".join(lua_item(i) for i in items if i.get("name")) + "},")
            w("      },")
        w("    },")
    w("  },")
    w("}")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {total} slot entries")


if __name__ == "__main__":
    main()
