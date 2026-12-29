section 'an agent stays with its change until its checks end, and says plainly why when it cannot (#2445)'
. "$root/scripts/drive/claim-lib.sh"
eq "checks still running on the change keeps the release, naming the change" "1" "$(claim_release_hold 560 yes | grep -c '^kept: the checks on pull request #560 have not finished')"
eq "ended checks, no change, or a plain reason let it go" "" "$(claim_release_hold 560 no)$(claim_release_hold '' yes)$(claim_release_hold 560 yes 'my run is out of time')"

# claim_or_push_live (#3084): a fix agent is not sent to a change somebody
# is on, whether a claim comment says so or only its push does.
col_now=1700000000
eq "a live claim is enough, whatever the push" "yes" "$(claim_or_push_live "$(printf '1\t%s\tClaim: a\t' $((col_now - 60)))" "$col_now" 14400 $((col_now - 7200)))"
eq "a released claim and an old push: not owed" "no" "$(claim_or_push_live "$(printf '1\t%s\tClaim: a\t\n2\t%s\tClaim released: a\t' $((col_now - 60)) $((col_now - 30)))" "$col_now" 14400 $((col_now - 7200)))"
eq "no claim at all, but the push is under twenty minutes: live" "yes" "$(claim_or_push_live "" "$col_now" 14400 $((col_now - 300)))"
eq "no claim, and the push is just past twenty minutes: not live" "no" "$(claim_or_push_live "" "$col_now" 14400 $((col_now - 1260)))"
eq "no claim and no push known at all: not live" "no" "$(claim_or_push_live "" "$col_now" 14400 "")"
eq "the minutes a push counts as fresh are configurable" "yes" "$(claim_or_push_live "" "$col_now" 14400 $((col_now - 1800)) "" 40)"

rh_dir=$(mktemp -d); mkdir -p "$rh_dir/bin"
cat > "$rh_dir/bin/gh" <<'RHGHEOF'
#!/bin/sh
# A stand-in for gh api: the open pull requests in $FAKE/pulls (number, head sha, closes), the head's check runs in $FAKE/checks.
[ "$1" = auth ] && exit 0
shift; method=GET; url=; body=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "GET repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/checks" ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") printf '%s => %s\n' "${url#*issues/}" "$(printf '%s' "$body" | head -n 1)" >> "$FAKE/posted" ;;
esac
RHGHEOF
chmod +x "$rh_dir/bin/gh"; : > "$rh_dir/posted"
printf '560\tabc123\t300\n' > "$rh_dir/pulls"; printf 'in_progress\t\ncompleted\tfailure\n' > "$rh_dir/checks"
rh_run() { (cd "$rh_dir" && FAKE="$rh_dir" PATH="$rh_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>&1; echo "exit $?"); }
eq "release is refused while its change's checks run: kept, with the exit that says so, and nothing posted" "1 1 0" "$(rh_run 300 release drive-1 | grep -c '^kept: the checks on pull request #560') $(rh_run 300 release drive-1 | grep -c '^exit 1') $(wc -l < "$rh_dir/posted" | tr -d ' ')"
eq "with the plain reason it goes, and the reason is left on the change" "released drive-1 1 1" "$(rh_run 300 release drive-1 'my run is out of time' | sed -n 1p) $(grep -c '^560/comments => The agent that opened this change is leaving before its checks ended, because: my run is out of time' "$rh_dir/posted") $(grep -c '^300/comments => Claim released: drive-1' "$rh_dir/posted")"
: > "$rh_dir/posted"; printf 'completed\tfailure\n' > "$rh_dir/checks"
eq "once the checks have ended, red or green, it goes" "released drive-1" "$(rh_run 300 release drive-1 | sed -n 1p)"
: > "$rh_dir/posted"; : > "$rh_dir/pulls"
eq "an issue with no open change releases as before" "released drive-2" "$(rh_run 300 release drive-2 | sed -n 1p)"
eq "the skill tells the agent it stays with its change, and to push its branch at its first commit" "1 1" "$(grep -c 'release is kept' "$root/skills/project-drive/SKILL.md") $(grep -c 'push your branch at your first commit' "$root/skills/project-drive/SKILL.md")"
eq "the brief has the description written before that first push, which the quick checks read (#6798)" "1" "$(grep -c 'Before that first push, write the pull request.s description to `.scratch/body.md`' "$root/skills/project-drive/SKILL.md")"
block_end
