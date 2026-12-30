#!/bin/bash
# all.sh: every test, side by side but at most 5 at a time, so that the computer stays usable.
S="C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad"
jobs_=("systems:validate_systems" "ui_wide:validate_ui:wide" "ui_tall:validate_ui:tall" "ui_first:validate_ui:first" "ui_trip:validate_ui:trip" "ui_tester:validate_ui:tester" "on_rules:validate_online:rules" "on_meeting:validate_online:meeting" "on_hunt:validate_online:hunt" "on_duel:validate_online:duel" "on_lost:validate_online:lost" "on_trip:validate_online:trip")
[ -n "$1" ] && jobs_=("$@")
rm -f "$S"/t_*.log
start=$(date +%s)
for job in "${jobs_[@]}"; do
	IFS=: read -r name file part <<< "$job"
	while [ "$(jobs -rp | wc -l)" -ge 5 ]; do sleep 0.2; done
	( t=$(date +%s); if [ -n "$part" ]; then bash "$S/gd.sh" "$S/t_$name.log" 110 --headless -s tests/$file.gd -- $part; else bash "$S/gd.sh" "$S/t_$name.log" 110 --headless -s tests/$file.gd; fi
	  echo "$name ($(( $(date +%s) - t )) s): $(grep -h 'checks,' "$S/t_$name.log" || echo 'NOT FINISHED')"; grep -h "FAIL" "$S/t_$name.log" | head -12 ) &
done
wait
echo "all in $(( $(date +%s) - start )) s"
