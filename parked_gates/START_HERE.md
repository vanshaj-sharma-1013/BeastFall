# The gates: start here

Half-built work for Beastfall: First Hunt (Godot 4.7.2, Android), paused on 30 December 2026. None of it is active in the game. Godot skips this folder because of `.gdignore`. When the gates are finished and installed, delete this folder.

"Continue the gates" means: read this file, then go on with "What comes next".

## What the owner wants
- Gates stand in every region and hold Elite Beasts. Common characters have 6 gates each, rare 4, epic 2, legendary 1, in their own regions.
- A gate is named after its character: "Snow Leopard's Gate".
- It must look intimidating, like a hell's gate, so that players think before going in.
- Gates have to be unlocked. Walking up to one shows options: Info, Unlock or Enter, and so on.
- Inside is a separate space, made for fights between players or characters. The villain is that character, with minions, and attacks as soon as the player is in.
- Reward: always 1 to 5 shards of that character.
- Health, stamina and everything else are the same inside and outside. Whoever is dead inside is dead outside.

## Rules for the whole project
- All tuning numbers live in `data/*.json`, never in scripts.
- Do not change how the warriors look. They stand straight, never leaning back.
- Only CC0 art and sounds, or things made for the game. Record sources in `ASSET_LICENSES.md`.
- Keep the rendering and Android settings in `project.godot`.
- Never deploy, or touch the real database or accounts, without the owner's yes. Secrets stay in `server/.env`. Tests must never call the live server.
- The weakest phone has 4 GB RAM and a mid-range CPU. Landscape only.
- Commit or push only when asked. Explain things in plain, non-technical English.

## What is in this folder
- `files/`: new and edited files, at the same paths as in the project.
- `changes.diff`: what was changed in 11 files the project already has. **Merge these changes; do not copy the edited files over newer ones.** All other files in `files/` are new and can be copied, except `zz_gate.gd`, which only takes pictures.
- `helpers/`: the scripts used for testing. They contain folder paths of the first PC, so adjust those. `TODO.md` is the whole queue; what follows the gates is sound.

## State of the work
Seen working in pictures:
- the gate model, its fire and the locked look with chains (`world/gate.gd` and shaders)
- the day going dark near a gate (`set_gloom` in `world/horizon.gd`)
- the arena, high above its gate (`world/arena.gd`)

Written, but never run:
- in `world/gate.gd`: breaking chains (`open_up`), solid outlines (`solids`) and the glow in the sky (`beacon`)
- `systems/gates.gd`: levels, unlocking, danger, rewards and resting time, with numbers in `data/gate_rules.json`

`tools/art/gate_facing.py` has been run once; its result is `yaw` in `data/gates.json`.
There are no tests for the gates, and nothing has been tried on a phone.

## What comes next
1. Merge the files into a test copy of the project, import, and fix whatever does not compile.
2. More light on the fighters in the arena; they are too dark.
3. `world/gates.gd` (new): show gates within about 450 m, add their solids to `Obstacles` for good, darken the day nearby, and show Info / Unlock / Enter low on the screen.
4. `world/exploration.gd`: ground height, `can_stand_at` and `slide` ask `Arena.holds()` first. Hide the island while inside. No menus or travel inside; "Flee" is the way out (`ui/versus.gd`).
5. A new encounter type "gate" in `systems/wildlife_spawner.gd` and `world/hunt.gd`. It never expires by time or distance.
6. `world/gate_fights.gd` (new): the villain uses all three attacks, minions are stronger animals of its own kind, and it calls more when it is weak. When the villain falls, the fight is won.
7. Visiting friends can join. The host's phone runs the fight, each helper rolls their own reward. Needs a new message in `online/wire.gd` and a higher `VERSION`.
8. Gates on the island map, "Show the way" on the compass, and a tab in the tester panel.
9. Possibly duels in the arena.
10. Tests, tuning with simulated fights, `tools/art/README.md` and `ASSET_LICENSES.md`.

## Making the art again
The finished model and pictures are in `files/world/art`. To change the sculpture, use `files/tools/art/gate` with Python (numpy, scipy, Pillow) and Blender 5.3.1: `shape.py`, `low_blender.py`, `bake.py`, `pack.py`, `export_blender.py`, then `cracks.py`.

## Running the tests
From the project folder: `godot --headless --path . -s tests/validate_systems.gd`, and the same with `validate_ui.gd` and `validate_online.gd`. On 30 December all of them passed without the gates.
