section 'a failed board read says what failed, and says not signed in only when the sign-in check fails (drive, #5975)'
# Maya's rooftop-garden app: a tick said nobody was signed in while the builder was, and started nothing.
br_dir=$(mktemp -d); mkdir -p "$br_dir/bin"
# br_gh AUTH_RC ERRTEXT: a gh whose sign-in check ends with AUTH_RC and whose board query fails saying ERRTEXT.
br_gh() {
  printf '#!/bin/sh\n[ "$1" != auth ] || exit %s\n[ "$2" != graphql ] || { echo "%s" >&2; exit 1; }\nexit 0\n' "$1" "$2" > "$br_dir/bin/gh"; chmod +x "$br_dir/bin/gh"
}
br_env() { (cd "$br_dir" && BOARD_NOW_TTL=0 SIPNSHIP_BUDGET_LOG="$br_dir/budget.txt" PATH="$br_dir/bin:$PATH" sh "$root/scripts/$@"); }
br_gh 0 'Post https://api.github.com/graphql: net/http: TLS handshake timeout'
eq "a slow read is said as timed out" "GitHub did not answer in time (timed out); the board cannot be read." "$(br_env board/read.sh 2>&1)"
br_gh 0 'GraphQL: Something went wrong'
eq "a read GitHub refused says what it said" "the board read was refused or failed, saying: GraphQL: Something went wrong; the board cannot be read." "$(br_env board/read.sh 2>&1)"
br_gh 0 ''
eq "an empty read with gh signed in is not a sign-in fault" "the board read came back empty, as a read cut short does, though gh is signed in; the board cannot be read." "$(br_env board/read.sh 2>&1)"
br_gh 1 'HTTP 401: Bad credentials'
eq "a failed sign-in check is said as not signed in" "gh is not available or not signed in; the board cannot be read." "$(br_env board/read.sh 2>&1)"
br_gh 0 'error connecting to api.github.com'
br_env drive/plan.sh --fast > "$br_dir/said.txt" 2>&1
eq "the plan names the cause on its not-published line" "not published: the board could not be read (GitHub could not be reached), so the Work tab still shows the last round it was given." "$(grep '^not published:' "$br_dir/said.txt")"
printf '#!/bin/sh\ncat "%s"\n' "$br_dir/said.txt" > "$br_dir/plan.sh"
printf '#!/bin/sh\necho "nothing: the latest proposal has no reply yet"\n' > "$br_dir/approval.sh"
br_look=$(cd "$br_dir" && WAKE_SPEND=/dev/null WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_FIX_SIDE=/dev/null WAKE_CLAIM_STALE=/dev/null WAKE_FIX_OWED=/dev/null WAKE_FIX_MAIN_OWED=/dev/null WAKE_AHEAD=/dev/null WAKE_REQUESTS=/dev/null WAKE_PLAN="$br_dir/plan.sh" WAKE_APPROVAL="$br_dir/approval.sh" SIPNSHIP_BUDGET_LOG="$br_dir/budget.txt" PATH="$br_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null)
eq "and the look's last line carries it" "nothing: the board could not be read: GitHub could not be reached" "$(printf '%s\n' "$br_look" | grep '^nothing:' | tail -n 1)"
