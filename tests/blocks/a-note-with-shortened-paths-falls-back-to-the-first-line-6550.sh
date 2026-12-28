section 'a left note that shortens its paths is placed from the first line, as the approval step reads it (drive)'
. "$root/tests/plan-ready-case.sh"
sp_areas='watering plugin/scripts/drive/watering.sh
tips plugin/scripts/drive/tips.sh'
sp_row=$(prc_row 61 'Watering page' 'Maya waters the rooftop garden.' 'plugin/scripts/drive/watering.sh')
sp_note='Left: the schedule part, in drive/watering.sh'
eq "a note naming only paths no area holds places the issue from its first line" "plugin/scripts/drive/watering.sh" "$(PRC_AREAS=$sp_areas plan_case "$sp_row" '' "$sp_note" | grep -v '^hold' | cut -f3 | head -n 1)"
