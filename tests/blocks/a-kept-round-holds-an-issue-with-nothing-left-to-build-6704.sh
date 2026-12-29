section 'a kept round holds an issue whose newest release note says nothing is left to build (drive, #6704)'
# Maya's rooftop-garden app: "Soil sensors" was released with every buildable part done and only closing left.
. "$root/scripts/drive/left-lib.sh"
nb_done='Nothing was built here: every buildable part of the soil page has landed and only closing the issue is left\nClaim released: 1-2'
eq "a release saying only closing is left is read" "yes" "$(left_release_nothing "$nb_done")"
eq "a release saying nothing is left to build is read" "yes" "$(left_release_nothing 'Nothing was built here: nothing left to build')"
eq "a release naming a remainder is not" "no" "$(left_release_nothing 'Nothing was built here: too large, remainder is the soil probe page\nLeft: the soil probe page')"
eq "a later Left note naming a piece lifts it" "no" "$(left_release_nothing "$(printf '%s\n%s\n' "$nb_done" 'Left: the probe list | areas: web')")"
eq "a word written after it lifts it" "no" "$(left_release_nothing "$(printf '%s\n%s\n' "$nb_done" 'Please also add the frost page.')")"
eq "a note of the drive after it does not" "yes" "$(left_release_nothing "$(printf '%s\n%s\n' "$nb_done" 'Claim released: 1-3')")"
eq "an issue with no release note is not held" "no" "$(left_release_nothing 'Looks good to me.')"
# approval.sh's step: a dispatch for such an issue is held with the reason.
. "$root/hooks/scripts/board-checks-lib.sh"; . "$root/scripts/drive/plan-green-lib.sh"
. "$root/scripts/drive/drive-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/open-change-lib.sh"
nb_dir=$SUITE_TMP_ROOT/nothing-left; mkdir -p "$nb_dir/bin"
cat > "$nb_dir/bin/gh" <<'NBGH'
#!/bin/sh
case "$*" in
  *issues/41/comments*) printf '%s\n' 'Nothing was built here: every buildable part has landed and only closing the issue is left' ;;
  *issues/42/comments*) printf '%s\n' 'Nothing was built here: too large, remainder is the probe page' 'Left: the probe page' ;;
esac
exit 0
NBGH
chmod +x "$nb_dir/bin/gh"
nb_goals='dispatch 41
dispatch 42'
eq "a unit with nothing left is held, one with a remainder is kept" "held: issue #41 is not started: its newest release note says nothing is left to build; close it, or write a note saying what is left
dispatch 42" "$(PATH="$nb_dir/bin:$PATH" approval_left_out "$nb_goals" 2>/dev/null)"
