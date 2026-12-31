section 'a project where the builder approves each landing (queue)'
# Spec 009, "The builder approves each landing": with the switch's word in the switches file, a change nobody pressed
# Land on is held, asking nobody; the builder's press is kept on the change as the label queue:approved.
al=$(mktemp -d); mkdir -p "$al/bin" "$al/q"
printf '# off\napprove-each-landing 2026-10-10\n' > "$al/on.txt"
printf '# off\n' > "$al/off.txt"
al_lib="$root/templates/scripts/ci/rules-lib.sh"
al_why() { ( . "$root/templates/scripts/ci/queue/rules-serial.sh"; RULES_OFF_FILE="$al/$1.txt" QUEUE_RULES_LIB="$al_lib"; held_reason "$2" "$3" ); }
eq "off, a finished change is free" "" "$(al_why off '' 'Fix the beds')"
eq "on, one nobody pressed waits" "it waits for you to press Land" "$(al_why on '' 'Fix the beds')"
eq "a pressed one is free" "" "$(al_why on 'queue:approved' 'Fix the beds')"
eq "a hold still holds a pressed one" "held by its label" "$(al_why on "$(printf 'queue:approved\nqueue:hold')" '')"
eq "the queue's own batch never waits" "" "$(al_why on '' 'One change | <!-- merge-queue:batch -->')"

# A landing nobody pressed, while another was: only the pressed one gets the yes.
cat > "$al/bin/gh" <<'FX'
#!/bin/sh
printf '%s\n' "$*" >> "$AL_LOG"
case "$*" in
  *"collaborators/maya/permission"*) echo admin ;;
  *"collaborators/"*) echo read ;;
esac
FX
chmod +x "$al/bin/gh"
al_run() {
  : > "$al/log"
  ( PATH="$al/bin:$PATH"; export PATH AL_LOG="$al/log"; . "$root/templates/scripts/ci/queue/rules-serial.sh"; . "$root/templates/scripts/ci/queue/approve.sh"
    RULES_OFF_FILE="$al/on.txt"; QUEUE_RULES_LIB="$al_lib"; flaky_dir="$al/q"; tab=$(printf '\t'); req_road=$1; gh_write() { gh "$@"; }; eval "$2" )
}
al_lines=$(printf 'r1\tland-now\t48\tmaya\t\nr2\thold\t50\tmaya\t\nr3\tland-next\t51\tsam\t')
al_run service "requests_approve \"\$al_lines\""
eq "each press to land puts the yes on its change, and a hold puts none" "48 51" "$(sed -n 's#.*issues/\([0-9]*\)/labels -f labels\[\]=queue:approved#\1#p' "$al/log" | tr '\n' ' ' | sed 's/ $//')"
al_run service "requests_approve \"\$al_lines\""
eq "and only once for each press" "0" "$(grep -c . "$al/log")"
: > "$al/q/approved.done"
al_run issue "requests_approve \"\$al_lines\""
eq "left as a comment, it counts only from someone who may write" "48" "$(sed -n 's#.*issues/\([0-9]*\)/labels -f .*#\1#p' "$al/log" | tr '\n' ' ' | sed 's/ $//')"
al_run service "requests_release_yes 48 \"\$(printf 'queue:hold\\001')\""
eq "letting a held change land is a yes" "1" "$(grep -c -- '-X POST repos/{owner}/{repo}/issues/48/labels' "$al/log")"
al_run service "requests_release_yes 48 \"\$(printf 'queue:approved\\001Fix the beds')\""
eq "cancelling a landing takes the yes back" "1" "$(grep -c -- '-X DELETE repos/{owner}/{repo}/issues/48/labels/queue:approved' "$al/log")"

# The published picture says a change waits for Land only when it is otherwise finished.
al_pub() { ( . "$root/templates/scripts/ci/queue/rules-serial.sh"; shown_hold "$1" "$2" "$APPROVAL_WHY" ); }
eq "a finished change waits for the press" "it waits for you to press Land" "$(al_pub MERGEABLE green)"
eq "a red, running or clashing one says so instead" "" "$(al_pub MERGEABLE red)$(al_pub MERGEABLE running)$(al_pub CONFLICTING green)"

eq "any other hold is said whatever the checks say" "held by its label" "$( . "$root/templates/scripts/ci/queue/rules-serial.sh"; shown_hold CONFLICTING red 'held by its label' )"

eq "the switch's own change is named plainly" "Your rules: finished changes wait for you to press Land" "$( . "$root/templates/scripts/ci/rules-lib.sh"; rules_sync_title '' approve-each-landing )"
rm -rf "$al"
