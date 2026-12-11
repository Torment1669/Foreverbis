# Changelog

## v0.1.2

- Wowhead: each spec's guide is one page. Its ranked per-slot tables are now filed as Pre-raid (they were wrongly shown under Phase 1), its overall table as Phase 1, and its enchant table is merged into the top pick of each slot.
- The next data update reads Wowhead's guide for every spec.

## v0.1.1

- Scraper rewritten for the real page layouts: wowtbc.gg cards (Realistic and Full, every phase in the dropdown) and Wowhead's ranked per-slot tables (with item IDs).
- Slots show the item's real icon and quality colour straight from the site data, before the game has seen the item.
- Fresh wowtbc.gg Pre-raid Realistic lists for all 30 specs (several specs changed since v0.1.0), plus Wowhead Phase 1 lists for Feral tank and Survival melee. The next data update fills in the rest.

## v0.1.0

First build.

- Character-screen gear view with ranked alternatives and each source's pick on hover
- Realistic / Full BiS toggle, source picker, disagreement markers
- Show enchants option, with a missing-enchant warning on equipped BiS items
- Consumables tab with bag counts and per-character targets
- Character model wearing the selected list
- BiS info on item tooltips (`/fbis tooltip off|class|all`)
- Minimap button, addon compartment entry, `/fbis`
- Data: wowtbc.gg Pre-raid Realistic lists for all 30 specs. The daily data update adds the other sources, Full BiS and later phases.
