# Kinetica: Rails

Assemble and drive custom Create-style voxel trains on **AdvTrains** tracks in Luanti. Designed as a companion addon for [Kinetica](https://github.com/itsslikko/kinetica), with built-in standalone fallback **Train Seat** and **Rail Glue** when Kinetica is not installed.

## Features
* **Custom Block-Built Trains:** Assemble carriages directly from glued blocks (including flush wallmounted buttons, trapdoors, plates, slabs, glass, and animated blocks) and run them natively on AdvTrains tracks, curves, slopes, turnouts, signals, and ATC automation.
* **5 Bogie Variants & Multi-Bogie Articulation:** Craft the Standard Bogie and cycle through all 5 styles (*Standard, Single Large, Steam Triple with animated side rods, Heavy Freight, Mini Tram*) using a Wrench. Supports single and multi-bogie carriages (default max 2 bogies per carriage; configurable up to 8 in Settings) with independent curve tracking and tight `0.5`-block wagon spans up to `13.5` (up to 25-block carriages + 2-block gap).
* **Train Chimney & Massive Speed-Reactive Smoke:** Glue one or more 3D cast-iron & brass **Train Chimney** blocks onto your locomotive roof for heavy 8-frame pixel-art billowing coal smoke that idles gently, chugs thickly on acceleration, and trails back over the train at speed. Right-click placed chimneys to cycle **Heavy Black Coal Smoke / White Steam / Off**.
* **Locomotives & Unpowered Cargo Wagons:** Add a **Train Controls** block to promote a carriage into a drivable locomotive. Unpowered cargo and passenger wagons can assemble without Train Controls (configurable in Settings) and be coupled later.
* **Click-Anywhere Coupler Hook, 2-Block Gap & Hanging Cables:** Click anywhere on two stopped carriages to couple them cleanly with a configurable 2-block bumper gap, linked by a live pivoting 3D drawbar and toggleable hanging brake hoses/jumper cables slung beneath the floor (purely visual—never blocks building). Sneak + Click any coupled carriage to decouple.
* **Doors, Seating, Cabin Walk & Camera Views:** Up to 24 clickable seats per carriage, working Kinetica Sliding Doors (manual or AdvTrains `A`/`D` station doors), Cabin Walk Mode (`Space` on a passenger seat or `Sneak + Right-Click`), stopped-only thin walkable floor collision, platform-aware exits, and switchable **Cab View / Outside Overview Cam** (`Aux1` or `/kr_cam`).
* **Save Safety & Persistence:** Deep metadata sanitization protects AdvTrains save files, preserves block inventories, signs, and Mineclonia double chests safely without item dupes, and restores Kinetica Super Glue boxes cleanly on disassembly.
* **In-Game Engineering Guide:** Craft the **Kinetica: Rails Guide** or run `/kinetica_rails` for recipes, controls, and live settings telemetry.

## Quick Start
1. Lay a flat, straight cardinal (N/S/E/W) AdvTrains track long enough for your train.
2. Place a **Train Station** beside the track and use **Flip Direction** in its menu if needed.
3. Place one or more **Train Bogies** on the track and build your carriage above them.
4. Add **Train Controls** (for a locomotive), **Train Chimneys** on the roof, and seats, then glue the carriage together with Kinetica **Super Glue** (or standalone **Rail Glue**).
5. Right-Click the **Train Station** and click **Assemble Train**.

## Configuration
All major options are configurable under **Settings -> All Settings -> Mods -> kinetica_rails**, including:
* `kinetica_rails_require_controls` (default `false`), `kinetica_rails_max_bogies_per_carriage` (default `2`, range `1`–`8`), `kinetica_rails_max_carriage_wheelbase` (default `12`, range `2`–`24`), `kinetica_rails_coupling_gap` (default `2.0`, range `0.0`–`4.0`)
* `kinetica_rails_enable_floor_collision`, `kinetica_rails_walk_while_moving`, `kinetica_rails_walk_speed`, `kinetica_rails_enable_camera_modes`
* `kinetica_rails_enable_train_lights`, `kinetica_rails_enable_drawbar`, `kinetica_rails_enable_coupler_cables`, `kinetica_rails_coupler_max_dist`, `kinetica_rails_enable_chimney_smoke`, `kinetica_rails_smoke_intensity`, `kinetica_rails_enable_steam_rods`, `kinetica_rails_enable_brake_sparks`

## Dependencies
* **Required:** `advtrains`
* **Optional:** `kinetica`, `mcl_core`, `mcl_sounds`, `mcl_redstone`, `mcl_chests`, `mcl_player`, `default`, `player_api`

## Installation
1. Download from ContentDB or clone this repository into your Luanti `mods/` directory as `kinetica_rails`.
2. Ensure `advtrains` is installed and enabled.
3. Enable `kinetica_rails` in your world configuration.

## License
* **Code:** MIT
* **Media:** CC-BY-SA-4.0

See `LICENSE.md` for full details.
