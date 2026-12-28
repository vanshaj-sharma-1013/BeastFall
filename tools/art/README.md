# Art build scripts

These scripts made the island maps, plants, textures, warrior bodies and animation library in the
project. Godot ignores this folder (`tools/.gdignore`), so nothing here goes into the app.

They need Python 3.11 or newer with NumPy, SciPy, Pillow and scikit-image, Blender 4.5 or newer (for the
`*_blender.py` scripts; the warrior ones last ran in 5.3) and Node.js (for `clips_decode.cjs`, with `@gltf-transform/core`,
`@gltf-transform/extensions`, `@gltf-transform/functions` and `meshoptimizer` installed). Every
script takes its folders as arguments; the first argument of the Python scripts is the folder
holding the Python libraries (use `.` if they are installed normally).

## Island, from the map drawing

Run in order, with `work/` as a scratch folder:

1. `1_trace_map.py <libs> map.jpg work` reads the drawing: land, regions, lakes, lava, dunes.
2. `2_trace_details.py <libs> map.jpg work` fixes the mountain and lava border and stores the
   hand-traced jungle valleys (spline points in the script) and tree, pine and palm clusters.
3. `3_pick_camps.py <libs> work` chooses each region's camp and four base plots.
4. `4_build_heights.py <libs> work ../../world` writes `heightmap_30km.png` (16-bit height in red
   and green) and `biome_mask_30km.png`. Heights are designed for the 6 km island, 440 m at the top.
5. `5_paint_ground.py <libs> work ../../world` writes `ground_color_30km.png` (colour with baked
   shading, alpha = lava or shore foam), `ground_weights_30km.png` and `plants_30km.png`.
6. `6_arrival_views.py <libs> work ../../data/world_rules.json` sets what each camp looks at on arrival.

Camp positions and plots from step 3 go into `data/world_rules.json` (`center`) and
`data/kingdom_rules.json` (`offset`).

## Plants and textures

- `textures.py <libs> <nature glTF dir> <ambientCG dir> <out> all` makes the shared textures.
- `props_blender.py`, then `props_merge.py`, `billboards_blender.py`, `billboards_fill.py`, and
  finally `props_to_scene.gd` (run by Godot with `PROPS_JSON` and `BILL_JSON` set) make
  `world/art/props.scn`.
- `import_settings.py <project>` writes the phone-friendly `.import` settings for the maps.

## Warriors from Gaussian-splat files (.ply)

Use these for any warrior that has a splat `.ply` with colours (the raccoon, barn owl, lynx,
painted dog, scarred coyote, wolverine, gila monster, mountain ram, bengal tiger and peregrine falcon so far). `<out>` is a path prefix such as `work/raccoon`.

1. `character_from_splat.py <libs> <scikit-image libs> <folder of splat.py> <model.ply> <out>`
   stands the splat upright (1.85 m, facing +Z), saves reference pictures (`<out>_ref.png`) and
   builds a solid body (`<out>_body.npz`). Skin that is thin or missing under clothes is closed, and
   layers of cloth that nearly touch become one, so nothing hidden can poke through when the warrior
   moves. The first seven were made before that (28 December 2026); making one again may look different.
2. `blender -b --python character_game_mesh_blender.py -- prep <out> 20000 2048` reduces the body to
   20,000 triangles, unwraps it so that no two places share a spot in the texture, and records where
   each texel sits on the body.
3. `character_texture_from_splat.py <libs> <out>` colours every texel the way a splat viewer sees
   that spot (`<out>_albedo.png`). If shaggy fur ends up with black specks, run
   `character_texture_fix_dark.py <libs> <out>` next; it corrects only the spots that came out
   darker than the splat looks (done for the wolverine).
4. `blender -b --python character_game_mesh_blender.py -- rig <out> <out>.glb` fits the humanoid
   skeleton, skins the body (a tail follows the hips) and exports the GLB with its texture. Add
   `cut_tail` after the GLB path to remove a tail (done for the lynx).
5. `character_compare.py <out>` puts the splat and the game model side by side for checking.

Copy the GLB to `characters/models/<id>.glb`. After Godot extracts its texture, set the texture's
import to VRAM compressed, as the existing ones are. Give the GLB's import the same humanoid bone map
as `characters/models/raccoon.glb.import` (keep the new file's own uid, path and file names).

## Wild animals

`animals.json` holds a recipe per species: which CC0 Mesh2Motion body to start from, its length,
its proportions, its colours and patterns, and any horns or tusks.
`blender -b --python animals_blender.py -- animals.json <species> <decoded Mesh2Motion files> <libs> <out>`
builds `<species>.glb` (with idle, walk, run, attack, death clips) and a preview picture. The
Mesh2Motion files must first be decompressed with `clips_decode.cjs`. Copy the GLB to
`characters/animals/` and set its extracted texture's import to VRAM compressed.

Then run `animal_gaits.gd`, also after changing an animal's speed in `data/world_rules.json`. It fits
every walk and run to the speed the animal moves at, so the paws do not slide, and writes
`characters/animals/gaits.res`. Godot ignores this folder, so copy the script to the project's root for
the run: `godot --headless --path <project> -s res://animal_gaits.gd`.

## Warrior moves

The moves come from Mixamo. To add or replace one:

1. Download it as **FBX Binary, Without Skin, 30 fps, no keyframe reduction**, with **In Place** ticked
   where that box appears.
2. Put it in `mixamo/` under the name of the move, such as `strike.fbx`. All names are in `MOVES` in
   `clips_library.gd`. A file with another name works too: name it in the move's `file`, as the charge
   does with `Headbutt.fbx`.
3. Run `bash tools/art/build_clips.sh "<path to the Godot console exe>"` in Git Bash. It works in a
   temporary copy and writes `characters/animations/humanoid_clips.res`. Moves without a file keep the
   clip they have.
4. The script finds out by itself when a new attack starts, hits and ends, and prints what it found.
   Look at the move in the test phase (TEST > Moves, with slow motion under View). If the timing is off,
   give the move its own `map` and `hit` in `MOVES`.

Walking, running and sprinting are played exactly as recorded, only up to `quickest_steps` times
quicker (in `data/combat_rules.json`, under `movement`). The jump is one clip whose time in the air
matches `jump_height_m` and `gravity`: change its `map` when changing those.

Run `warrior_scene.gd` (from the project's root, like `animal_gaits.gd`) only after changing the move
lists in `data/roster_manifest.json`; it rebuilds `characters/base_warrior.tscn`.

## The gray and gold screens

`python tools/art/ui_art.py` (needs Pillow and NumPy) draws every button, panel and icon in `ui/art/` as
SVG and cuts the gold frame out of `ui/login_with_frame.png`. Colours are at the top of the script. How
the pieces are used, with sizes and text colours, is in `ui/theme.tres`.

To change a background, replace `ui/art/lobby.png` or `ui/art/loading.png`, or the login painting here in
`ui/` and run the script again. The fires that flicker are listed by their place in the picture: `fires`
on the Backdrop node of each scene, and `FIRES` in `ui/loading_screen.gd`. The warrior's spot in the lobby
is `FEET` in `ui/hero_stage.gd`.

## Warriors from point-only files (no colour)

- `character_solid.py <libs> <scikit-image libs> <id> <model.glb> <out.npz>` turns a point-cloud
  export into a solid, upright body.
- `character_rig_blender.py -- <in.npz> <out.glb> <preview prefix> 12000 r,g,b` reduces it to 12,000
  triangles, fits a humanoid skeleton and skins it. Only the first wolverine stand-in used this; no current model does.

The stand-in moves came from Mesh2Motion: decompress its files with `clips_decode.cjs` and give their
folder to `build_clips.sh` as the second argument.
