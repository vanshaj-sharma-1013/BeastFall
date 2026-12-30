#!/bin/bash
# Makes a warrior's game model anew from its splat file (.ply) and puts it on the skeleton of its current model.
#   bash remake.sh <python> <blender> <libs> <work folder> <id> <model.ply> <triangles> <current .glb> ["steps"]
# The new model is <work folder>/<id>.glb, pictures of it are <work folder>/look_<id>_0.png to _5.png. About five minutes.
set -e; PY=$1; BL=$2; LIBS=$3; W=$4; id=$5; ply=$6; tris=$7; old=$8; steps=${9:-body shape tips prep pack bake paint rig check look}
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && { pwd -W 2>/dev/null || pwd; })"; mkdir -p "$W"; W="$(cd "$W" && { pwd -W 2>/dev/null || pwd; })"; cd "$W"; export TEMP="$W" TMP="$W" TMPDIR="$W"
py() { local s=$1; shift; "$PY" "$HERE/$s" "$LIBS" "$@"; }
bl() { local s=$1; shift; "$BL" -b --python "$HERE/$s" -- "$@" 2>&1 | grep -E "^PREP|^RIG|Error|Traceback|line [0-9]" | grep -vi vulkan || true; }
for s in $steps; do echo "== $id: $s"; case $s in
	body) py body.py "$ply" "$W/$id" 600 ;;                              # the splats' faults mended, then a solid, dense body
	shape) py warriors.py shape . "$id" ;;                               # eyes, beak, nose and mouth get their shape
	tips) py tips.py "$W/${id}_shape.npz" "$W/${id}_tips.npy" ;;         # where claws, spikes and ears end in a point
	prep) bl prep_blender.py "$W/$id" "$tris" 1.9 ;;                     # the light mesh, cut open for its texture
	pack) py pack.py "$W/$id" ;;                                         # the pieces laid tightly into the texture
	bake) py bake.py "$W/$id" 2048 ;;                                    # every spot coloured the way the splats look there
	paint) py warriors.py paint . "$id" ;;                               # eyes, noses, soles, pads, undersides of the arms
	rig) bl rig_blender.py "$old" "$W/${id}_low.npz" "$W/${id}_albedo.png" "$W/$id.glb" "$id" ;;
	check) py check_glb.py "$old" "$W/$id.glb"; py pieces_check.py "$W/${id}_pieces.npz" ;;
	look) y=1.72; "$BL" -b --python "$HERE/look_blender.py" -- "$W/${id}_albedo.png" "$W/${id}_low.npz" "$W/look_$id" 900 "0,$y,0|0|0|0.32|flat" "0,$y,0|35|0|0.32|flat" "0,$y,0|-80|0|0.32|flat" "0,.93,0|0|0|1.95|flat" "0,.93,0|180|0|1.95|flat" "0,.93,0|20|0|1.95|grey" > /dev/null 2>&1 ;;
esac; done
