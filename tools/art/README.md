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

7. `git show 27ab2f5:world/<name>` the five pictures into `old/`, then
   `7_fit_30km.py <libs> old ../.. work` fits them to the real 30 km island: relief between 60 and 600 m, camps
   and trails out of the pictures, water as shallow as before, how bumpy the ground is (blue channel of the
   height map), the places of the gates (`data/gates.json`, from the numbers in `data/gate_rules.json`) and
   the way of the trails (`data/trails.json`). Takes about a minute. The pictures in the game are its output,
   so run it again after changing a camp, a base plot or the number of gates.
8. `8_map_picture.py ../..` paints the map screen from those pictures: `ui/art/island.png` (the island with its
   relief, rivers and lava) and `ui/art/island_regions.png` (the number of the region and where land is). Run it
   again after anything about the shape or colour of the island has changed.

Anything smaller than a pixel of these pictures (15 to 30 m) is added by the game: see `ground_detail` and
`clearings` in `data/world_rules.json`, `world/chunk_streamer.gd` and `world/clearings.gd`.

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

## The ten warriors, made anew (`warriors/`)

On 30 December 2026 all ten warriors were rebuilt from their splats, because the first models had torn fingers,
claws and toes, holes, black soles and blurred eyes. These scripts made what is in `characters/models` now. The
`character_*` scripts above are still the way to give a **new** warrior its first model and its skeleton.

To make one again, about five minutes each, in a work folder outside of the project:

`bash tools/art/warriors/remake.sh <python> <blender> <libs> <work folder> <id> <model.ply> <triangles> <current .glb>`

- `<libs>` needs NumPy, Numba, SciPy, scikit-image, OpenCV and Pillow.
- Triangles: 25000 for the bengal tiger and the peregrine falcon, 24000 for the scarred coyote and the wolverine,
  23000 for the others.
- The new body takes the skeleton and the weights of the current model, so all moves keep working. The last steps
  compare both files and take pictures (`look_<id>_0.png` to `_5.png`).
- To repeat only some steps, name them at the end, for example `"paint look"`. The steps are explained in the script.

What to change where:

- `warriors.py`: eyes, beaks, noses and mouths, in millimetres from the middle of the face, and their colours.
- `soles.py` and `arms.py`: paw pads, soles, palms and the undersides of the arms.
- `fingers.py`, `toes.py` and `pieces.py`: fingers, claws and the owl's feathers. Each is a small closed part of its
  own that sits in the hand, foot or hood.
- `mend.py` and `cuts.py`: faults of single splats.
- `lynx/`: her approved face, put on the new body unchanged. How it was made is described below.

Then copy the GLB to `characters/models/<id>.glb`, open the project in Godot so that it takes the texture out again,
check that the texture's import still says VRAM compressed, and remake `ui/avatars/<id>.png`.

## The lynx's polished face

Her splat has a smeared nose and two different eyes, so on 30 December 2026 her face was painted anew and
its shape refined. The new face uses the spot in the texture that her removed tail left free. Start from her model
**before** the polish (commit 27ab2f5: `lynx.glb` and `lynx_lynx_albedo.png`), with `<w>` as a path prefix:

1. `blender -b --python lynx_face_measure_blender.py -- <old lynx.glb> <measured.npz>`
2. `lynx_face_paint.py <libs> <folder of splat.py> <lynx .ply> <measured.npz> <old albedo.png> <w>`: colours and
   sizes of the eyes, nose, mouth and fur are in here, in millimetres from the middle of the face.
3. `blender -b --python lynx_face_build_blender.py -- <old lynx.glb> <w> <new lynx.glb>`

The mesh must stay one surface, because `characters/ears.gd` moves the ears of the first surface only.
Remake `ui/avatars/lynx.png` afterwards.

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

A recording that leans back gets `upright` (degrees), one that turns away gets `ahead`, and one whose part should
repeat, like the whirlwind, gets `again`. A model whose body itself leans back gets `upright_deg` in
`data/roster_manifest.json` (`characters/posture.gd`): compare it with a vertical line from the side.

How a warrior stands in the lobby, its habits and where its ears are is in `data/lobby_poses.json`. A new warrior
needs an entry there.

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
