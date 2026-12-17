# 3D models

Every unit has a built-in model made in code. Drop a real model in this folder and the
3D map and the battle close-up use it instead, with no code changes.

## How the game picks a model

For each unit it uses the first file that exists:

1. `<unit name>.glb`, for one specific unit. Example: `Leopard 2A7V.glb`.
   Use the same names as in `../Portraits/README.md` (without `.png`).
2. `<role>_<nation>.glb`, for every unit of that role in one nation. Example: `armor_germany.glb`.
3. `<role>.glb`, for every unit of that role in every nation. Example: `rotary.glb`.

`.gltf` and `.fbx` files work too. `.glb` is the easiest (one file, textures inside).

Roles: `infantry`, `apc`, `ifv`, `armor`, `artillery`, `mlrs`, `air_defense`, `rotary`,
`fixed_wing`, `bomber`, `naval`.

Nation names in file names: USA = `friendly`, Russia = `hostile`, Germany = `germany`, UK = `uk`, China = `china`, Japan = `japan`, France = `france`, Poland = `poland`, Ukraine = `ukraine`, Israel = `israel`, Iran = `iran`, Belarus = `belarus`, North Korea = `northkorea`.

The game scales each model to fit a hex, stands it on the ground and turns its long side
along the direction of travel. If a model comes out facing backwards, add
`"model_turn": 180` to that unit in `Data/units.json`.

Keep models light: under about 20,000 triangles each, or the map gets slow with many units.

## Where to find free models

* **Sketchfab**: search, then set *Downloadable* and the license filter to *CC0* or *CC Attribution*.
  Download as *glTF Binary (.glb)*.
  - Tanks, CC0 only: https://sketchfab.com/search?features=downloadable&licenses=7c23a1ba438d4306920229c12afcb5f9&q=tank&type=models
  - Change `q=tank` to `helicopter`, `fighter jet`, `warship`, `apc`, `soldier` and so on.
* **Poly Pizza** (https://poly.pizza): free low-poly models, most CC0 or CC BY, `.glb` download.
* **Quaternius** (https://quaternius.com): CC0 low-poly packs.
* **OpenGameArt** "3D vehicles under CC0": https://opengameart.org/content/3d-vehicles-under-cc0
* **itch.io** low-poly military packs (check each pack's license page).

Licenses:

* **CC0**: use freely, nothing to do.
* **CC BY**: free to use, but you must credit the author. Add a line to `CREDITS.md`.
* **"Royalty free" store licenses** (cgtrader, TurboSquid and others): fine inside the game,
  but usually not allowed in a public GitHub repository as raw files. Keep those out of a public repo.
* **NC (non-commercial)**: only if you never sell the game.

Never use models ripped from other games.
