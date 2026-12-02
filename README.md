# Hex Empire

A Civ6-like 4X turn-based strategic game built with Godot 4 (GDScript).

## Features

- Procedurally generated hex map (noise-based terrain: grass, forest, hills,
  mountains, desert, water)
- **4X loop**: **Explore** (fog of war), **Expand** (found cities),
  **Exploit** (food, production, science, culture), **Extend/Conquer** (war)
- Turn-based play with full turn lock for AI opponents
- 4 players: you (human) + 3 AI (Crimson Legion, Verdant Hand, Obsidian Pact)
- Cities with population growth (food), unit training (production),
  culture/science accumulation
- Research tree (8 techs) with prerequisites, effects, and science victory
- Units (Warrior/Archer/Knight) with HP, terrain defense, retaliation,
  moves, and combat targeting
- City capture / elimination / all-techs victory conditions
- Founding cities (30 production) with a founder unit
- AI opponents that grow, research, build, expand, and conquer

## Controls

- **Left-drag** — pan the camera
- **Scroll wheel** — zoom
- **Click tile** — select / view tile, city or unit details
- **Click own unit** — select it; highlighted tiles show reachable moves;
  red-outlined targets show attackable enemies
- **Click enemy unit or city** (while a unit is selected) — attack it
- **End Turn** — finish your turn (AI runs automatically); bound to the **Enter** key
- **Hover a tile** — shows a tooltip with terrain, owner, defense/move cost, and any unit or city on it
- **Exit** — quit the game (top-left corner, left of "HEX EMPIRE")
- **Status bar** — bottom of the right sidebar; shows the app version (YYYYMMDDHHMM)
- **Found City** — toggle founding mode, then click a valid tile
- **Restart** — new game (new seed)

## Balance / pacing

- Cities start at population 1; food growth every ~14 turn-food (grows over time)
- Units are built from the player production bank (per-city production adds to it)
- Warrior (15 prod), Archer (25 prod), Knight (45 prod, requires Engineering)

## Tests

Headless smoke test (drives 12 turns of AI-vs-AI + human idle):

    godot --headless --path . scenes/smoke_test.tscn

Headless data validation test (YAML files load + save/load round-trip):

    godot --headless --path . scenes/data_test.tscn --quit-after 1500

## Project layout

The code is split into three layers:

- **Data** — YAML files under `data/` (edit these to rebalance the game):
  - `data/terrains.yaml` — landscape tiles (name, color, defense, move cost,
    base food/production/culture)
  - `data/units.yaml` — unit types (name, cost, power, hp, move, range,
    required tech, description)
  - `data/techs.yaml` — the technology tree (cost, prerequisites, effects,
    descriptions)
  - `data/config.yaml` — game-wide config: map size/hex size, vision and
    claim radii, founding cost, population cap, city limit, player roster
    (name, color, human/AI), city name pool, terrain generation tuning, AI
    behavior tuning
  - `scripts/data.gd` — loads those files; exposes them as a global `Data`
    autoload singleton (terrains/units/techs by key, config values)
- **Game logic** — `scripts/game.gd` (autoload `Game`) plus `scripts/hex.gd`
  (axial hex math) and `scripts/noise.gd` (seeded value noise). Pure game
  rules: map generation, economy, combat, fog, AI, turn flow, save/load.
  No rendering code, no hardcoded game data.
- **UI** — `scripts/map_view.gd` (canvas-based hex rendering + camera pan/zoom)
  and `scripts/main.gd` (main scene: sidebar, log, overlay, input routing).
  Reads static data from `Data` and live state from `Game`.

Both layers share `scripts/yaml.gd` — a minimal block-style YAML reader/writer
used for the data files and for `.hea` save files (`.heb` remains binary).

- `scenes/main.tscn` — main game scene
- `scenes/smoke_test.tscn` — smoke test scene (headless)
- `scenes/data_test.tscn` — data validation scene (headless)
