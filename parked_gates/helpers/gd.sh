#!/bin/bash
# gd.sh <log> <most seconds> <godot arguments...>  Runs Godot on the scratch copy and stops this one run
# as soon as it is done, or at its first script error, instead of waiting for the time limit.
S="C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad"
G="d:/New folder/New folder (4)/New folder (4)/New folder/New folder/New folder/New folder/New folder/New folder/New folder (3)/New folder/New folder/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
G2="${G/_console/}"
log="$1"; most="$2"; shift 2
cd "$S/copy" || exit 1
"$G2" --path . "$@" > "$log" 2>&1 &
pid=$!
for ((i = 0; i < most * 4; i++)); do
	kill -0 $pid 2>/dev/null || break
	if [ -z "$KEEP_GOING" ] && grep -q "SCRIPT ERROR\|Parse Error" "$log"; then sleep 0.3; kill $pid 2>/dev/null; echo "stopped at a script error"; break; fi
	sleep 0.25
done
kill -0 $pid 2>/dev/null && { kill $pid; echo "stopped after $most s"; }
wait $pid 2>/dev/null
grep -A3 "SCRIPT ERROR\|Parse Error" "$log" | head -12
exit 0
