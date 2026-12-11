# Forever BIS

A World of Warcraft: Forever addon that puts best-in-slot lists from **wowtbc.gg**, **Wowhead**, **Mobalytics** and **Icy Veins** into the game, so you can compare them side by side.

![layout](https://img.shields.io/badge/WoW-Forever%201.60-blue)

## Features

- **Character-screen layout.** Every gear slot shows the BiS item for your spec and phase. Items you own get a tick, and items with no known icon yet show the slot's own icon.
- **Hover for alternatives.** Each slot's tooltip lists the ranked alternatives, the recommended enchant and what every other source picks.
- **Realistic / Full BiS** toggle.
- **List picker.** Switch between sources. An orange dot marks slots where the sources disagree.
- **Show enchants.** Recommended enchants appear in green, with a warning when your equipped BiS item has none.
- **Consumables tab.** Shows how many of each item are in your bags against a target you set per character.
- **Character model** in the middle, wearing the selected list (drag to rotate).
- **Item tooltips everywhere.** These say which specs list the item as BiS. Change the scope with `/fbis tooltip off|class|all`.
- A minimap button, an addon compartment entry and `/fbis`.

## Install (WowUp)

1. In WowUp choose **Get Addons → Install from URL**.
2. Paste `https://github.com/Torment1669/foreverbis` and install.
3. WowUp offers updates whenever a new release is published.

Manual install: download `ForeverBIS-vX.Y.Z.zip` from [Releases](../../releases) and unzip it into `World of Warcraft/_forever_/Interface/AddOns/`. The client folder name may differ on your PC.

## Commands

| Command | What it does |
|---|---|
| `/fbis` | Open or close the window |
| `/fbis minimap` | Show or hide the minimap button |
| `/fbis tooltip off\|class\|all` | Item tooltip lines: off, your class only (default), or every class |
| `/fbis reset` | Move the window back to the centre |

## How the data works

Addons can't go online, so the lists are bundled in `ForeverBIS/Data/Generated.lua`.

- `tools/scrape.py` reads the four sites (Playwright, headless Chromium) and writes `data/sources/*.json`.
- `tools/build_data.py` merges those files, plus a hand-collected seed in `data/sources/wowtbc_preraid_seed.txt`, into the Lua data file.
- The **Update BiS data** GitHub Action runs this daily. When anything changed, it commits the new data and publishes a patch release, so WowUp picks it up.
- A source that fails or changes its layout keeps its previous data. Pages that couldn't be read are attached to the workflow run as `scrape-debug` for fixing the scraper.

Status of each source:

| Source | Status |
|---|---|
| wowtbc.gg | Working. Realistic and Full, every phase in the site's dropdown. |
| Wowhead | Working. Ranked alternatives per slot with item IDs. One list per phase, shown under both Realistic and Full. |
| Icy Veins | Experimental. Their Forever gear pages were still empty at launch. |
| Mobalytics | Experimental. |

Items are matched by name. Item IDs (for icons, links and the model) come from the scraped pages, and the addon also learns them in game from anything you equip, carry or hover over.

## Development

```sh
python3 tools/build_data.py          # rebuild the Lua data file
lua5.1 tools/test_addon.lua          # offline tests with a stubbed WoW API
lua5.1 tools/test_addon.lua legacy   # same, without the modern dropdown/tooltip APIs
bash tools/package.sh v0.1.0         # build the release zip
```

Release: bump `VERSION` and push to `main`. The **Release** workflow tests the addon, builds the zip and publishes the `v<VERSION>` release. Pushing a `v*` tag works too.

BiS lists are the work of the sites named above. This is a personal project for friends and isn't affiliated with any of them or with Blizzard.
