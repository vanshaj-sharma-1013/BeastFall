#!/bin/bash
# Turns the Mixamo files into characters/animations/humanoid_clips.res. Run in Git Bash:
#   bash tools/art/build_clips.sh "<path to the Godot console exe>" [folder with extra stand-in GLB files]
# Files go in tools/art/mixamo/ and are named after the move (strike.fbx, slash_1.fbx ...; the full
# list is MOVES in clips_library.gd). Works in a temporary copy of the project, then copies the
# finished library back. A move without a file keeps the clip it already has.
set -e
godot="$1"; extra="$2"
project="$(cd "$(dirname "$0")/../.." && pwd)"
copy="$(mktemp -d)"
[ -x "$godot" ] || { echo "Give the path to the Godot console exe first."; exit 1; }
cd "$project"
ls tools/art/mixamo/*.fbx > /dev/null 2>&1 || { echo "There are no .fbx files in tools/art/mixamo."; exit 1; }
mkdir -p "$copy/data" "$copy/characters/models" "$copy/characters/animations/source"
cp project.godot icon.svg "$copy/"
cp data/combat_rules.json "$copy/data/"
cp characters/models/raccoon.glb characters/models/raccoon.glb.import "$copy/characters/models/"
cp characters/animations/humanoid_clips.res characters/animations/map_humanoid.tres "$copy/characters/animations/"
cp tools/art/clips_bone_maps.gd tools/art/clips_library.gd "$copy/"
sed -i '/^run\/main_scene/d' "$copy/project.godot"
run(){ "$godot" --headless --path "$(cygpath -m "$copy" 2>/dev/null || echo "$copy")" "$@"; }
run -s res://clips_bone_maps.gd
source="$copy/characters/animations/source"
add(){ # file, bone map, path of the skeleton inside the file
	cp "$1" "$source/"
	cat > "$source/$(basename "$1").import" <<END
[remap]

importer="scene"
importer_version=1
type="PackedScene"

[deps]

source_file="res://characters/animations/source/$(basename "$1")"

[params]

animation/import=true
animation/fps=30
animation/trimming=false
animation/remove_immutable_tracks=false
fbx/importer=0
_subresources={
"nodes": {
"PATH:$3": {
"retarget/bone_map": Resource("res://characters/animations/$2"),
"retarget/remove_tracks/unmapped_bones": true
}
}
}
END
}
for file in tools/art/mixamo/*.fbx; do add "$file" map_mixamo.tres Skeleton3D; done
if [ -n "$extra" ]; then for file in "$extra"/*.glb; do add "$file" map_m2m.tres Armature/Skeleton3D; done; fi
run --import > "$copy/import.log" 2>&1 || { grep -i error "$copy/import.log"; exit 1; }
run -s res://clips_library.gd
cp "$copy/characters/animations/humanoid_clips.res" characters/animations/humanoid_clips.res
echo "Done. Run the tests, then look at each new move in the game (TEST > Moves). Temporary copy: $copy"
