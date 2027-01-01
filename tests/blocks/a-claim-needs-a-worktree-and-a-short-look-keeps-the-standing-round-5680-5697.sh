section 'a claim needs a worktree git can make, and a short look keeps the round that stands (drive, #5680, #5697)'
. "$root/scripts/drive/worktree-access-lib.sh"
. "$root/scripts/drive/publish-round-lib.sh"; . "$root/scripts/drive/round-said-lib.sh"  # marker_units (#7164)
wg_dir=$(mktemp -d)
git init -q "$wg_dir/garden"
git -C "$wg_dir/garden" -c user.name=maya -c user.email=maya@example.test commit -q --allow-empty -m start
eq "git makes the probe's worktree" "ok" "$(worktree_git_probe "$wg_dir/garden" "$wg_dir/trees")"
eq "and it is taken away again, folder and record" "0 1" "$(find "$wg_dir/trees" -mindepth 1 2>/dev/null | wc -l | tr -d ' ') $(git -C "$wg_dir/garden" worktree list | wc -l | tr -d ' ')"
# A repository whose git folder takes no worktree record: a file stands where the records go.
git init -q "$wg_dir/shed"
git -C "$wg_dir/shed" -c user.name=maya -c user.email=maya@example.test commit -q --allow-empty -m start
: > "$wg_dir/shed/.git/worktrees"
mkdir -p "$wg_dir/trees"
eq "a folder that takes files is still denied when git cannot make a worktree" "ok denied-git" "$(worktree_probe "$wg_dir/trees") $(worktree_git_probe "$wg_dir/shed" "$wg_dir/trees")"
mkdir -p "$wg_dir/plain"
eq "a folder with no repository has nothing to ask" "ok" "$(GIT_CEILING_DIRECTORIES="$wg_dir" worktree_git_probe "$wg_dir/plain" "$wg_dir/trees")"
eq "the detail says it was git" "1" "$(worktree_access_report denied-git C:/Maya/trees x | grep -c '^detail: git could not make a worktree in C:/Maya/trees as x')"
eq "a claim is refused with the plain reason" "no agent can be started from here yet, because this machine could not make a working folder just now" "$(cd "$wg_dir/shed" && WORKTREE_ACCESS_CHECK= WORKTREE_ACCESS_PAUSE=0 worktree_claim_hold "$root/scripts/drive" 2>/dev/null)"
eq "with the check off a claim goes on" "no" "$(worktree_claim_hold "$root/scripts/drive" >/dev/null && echo yes || echo no)"
eq "claim.sh checks before it claims" "1" "$(grep -c 'worktree_claim_hold "$here"' "$root/scripts/drive/claim.sh")"
# The standing round is written back as the round file, unit for unit.
mkdir -p "$wg_dir/w/.scratch/drive"
sr_file="$wg_dir/w/.scratch/drive/round.txt"
sr_json='{"status":"proposed","units":[{"issues":[12,14],"whyTogether":"both change the beds","areas":["beds"],"listed":true}],"looked":"2026-11-06T19:00:00Z","held":[{"issues":[16],"waitsOn":[12],"areas":[],"why":"Waits for the beds"}],"sized":"2 free"}'
sr_row="41	Proposed next round: 1 agent. <!-- sipnship-proposal $sr_json -->"
printf 'status: proposed\nunit: 99 | areas: beds\n' > "$sr_file"
standing_round_keep "$sr_row" "$sr_file" "$root/scripts/drive"
eq "the local round file holds the round that stands" "status: proposed
unit: 12 14 | why: both change the beds | areas: beds | listed: yes
hold: 16 | why: Waits for the beds | after: 12 | areas: none
sized: 2 free
looked: 2026-11-06T19:00:00Z" "$(cat "$sr_file")"
eq "the look's own plan is kept beside it" "1" "$(grep -c '^unit: 99' "$wg_dir/w/.scratch/drive/round.unpublished.txt")"
printf 'status: proposed\nunit: 99 | areas: beds\n' > "$sr_file"
: > "$wg_dir/body"
sr_new=$(printf '%s' "$sr_row" | sed "s/2026-11-06T19:00:00Z/$(date -u +%Y-%m-%dT%H:%M:%SZ)/")
( PLAN_PARTIAL=yes; skip_for_newer_look "$sr_new" proposed "$wg_dir/body" 7 "$root/scripts/drive" "$sr_file" >/dev/null )
eq "a short look that leaves the round standing rewrites its file" "1 0" "$(grep -c '^unit: 12 14 ' "$sr_file") $(grep -c '^unit: 99' "$sr_file")"
