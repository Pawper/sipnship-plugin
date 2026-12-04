section 'state_label_reason'
eq "no label" "gh issue create" "$(state_label_reason 'gh issue create --title x --body y')"
eq "a label without a state" "gh issue create" "$(state_label_reason 'gh issue create -t x -l bug')"
eq "--label state:" "" "$(state_label_reason 'gh issue create -t x --label state:ready')"
eq "-l with a list" "" "$(state_label_reason 'gh issue create -t x -l bug,state:parked')"
eq "--label= form" "" "$(state_label_reason 'gh issue create --label=state:dated -t x')"
eq "quoted label" "" "$(state_label_reason "gh issue create -l 'state:waiting-on-owner' -t x")"
eq "--web opens the form, which requires it" "" "$(state_label_reason 'gh issue create --web')"
eq "a quoted list with spaces" "" "$(state_label_reason 'gh issue create --title x --label "ci-red, state: ready" --body y')"
eq "a quoted list with spaces on a continued line" "" "$(state_label_reason 'gh issue create \
  --title "main is red" \
  --label "ci-red, state: ready" \
  --body y')"
eq "a quoted label with a space but no state" "gh issue create" "$(state_label_reason 'gh issue create -l "needs triage" -t x')"
eq "gh issue list is fine" "" "$(state_label_reason 'gh issue list')"
eq "create in a later command" "gh issue create" "$(state_label_reason 'git push && gh issue create -t x')"

printf '
# project_flag_reason
'
eq "no --project" "gh issue create" "$(project_flag_reason 'gh issue create -t x -b y')"
eq "--project" "" "$(project_flag_reason 'gh issue create -t x --project "Retro Jam"')"
eq "-p" "" "$(project_flag_reason 'gh issue create -t x -p Board')"
eq "a state label alone is not enough here" "gh issue create" "$(project_flag_reason 'gh issue create -t x -l state:ready')"
eq "--web" "" "$(project_flag_reason 'gh issue create --web')"

