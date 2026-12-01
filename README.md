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
- Warrior (12 prod), Archer (20 prod), Knight (35 prod, requires Engineering)

## Tests

Headless smoke test (drives 12 turns of AI-vs-AI + human idle):

    godot --headless --path . scenes/smoke_test.tscn

## Project layout

- `scripts/hex.gd` — axial hex math (distance, neighbors, pixel conversion)
- `scripts/noise.gd` — seeded value noise + fbm
- `scripts/game.gd` — game state singleton (autoload `Game`): map gen,
  economy, combat, fog, AI, turn flow
- `scripts/map_view.gd` — canvas-based hex rendering + camera (pan/zoom)
- `scripts/main.gd` — main scene: UI (sidebar, log, overlay) & input routing
- `scenes/main.tscn` — main game scene
- `tests/` — (unused helper) smoke test lives in `scenes/smoke_test.tscn`
