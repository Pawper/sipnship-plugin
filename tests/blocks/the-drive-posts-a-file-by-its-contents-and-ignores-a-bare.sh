section 'the drive posts a file by its contents and ignores a bare file name (drive)'
. "$root/scripts/drive/comment-lib.sh"
cm_dir=$(mktemp -d)
mkdir -p "$cm_dir/bin"
cat > "$cm_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$CM_DIR/log"
case "$*" in
  *auth\ status*) exit 0 ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$CM_DIR/posted" ;; esac; done; echo "https://github.com/maya/rooftop/issues/7#issuecomment-1" ;;
esac
exit 0
FAKE
chmod +x "$cm_dir/bin/gh"
# Run in a repository of its own: the fallback a note remembers lives in the checkout's git folder (#3320), and a mark another test left there must not reach these.
git init -q "$cm_dir/repo"
cm_run() { (cd "$cm_dir/repo" && CM_DIR="$cm_dir" PATH="$cm_dir/bin:$PATH" sh "$root/scripts/drive/comment.sh" "$@" 2>&1); }
printf 'Watered the beds; two sensors need a new battery.\n' > "$cm_dir/answer.md"
: > "$cm_dir/log"
eq "a file is posted by its contents, through -F" "1 Watered the beds; two sensors need a new battery." "$(cm_run 7 "$cm_dir/answer.md" > /dev/null; printf '%s ' "$(grep -c -- '-F body=@' "$cm_dir/log")"; cat "$cm_dir/posted")"
eq "the comment's link is printed" "https://github.com/maya/rooftop/issues/7#issuecomment-1" "$(cm_run 7 "$cm_dir/answer.md")"
printf '@.scratch/drive-answer.md\n' > "$cm_dir/bare.md"
: > "$cm_dir/log"
eq "a body that is only a file name is refused, and nothing is posted" "1 0" "$(cm_run 7 "$cm_dir/bare.md" | grep -c 'only a file name') $(grep -c 'POST' "$cm_dir/log")"
: > "$cm_dir/empty.md"
eq "an empty file is refused" "1" "$(cm_run 7 "$cm_dir/empty.md" | grep -c 'is empty')"
eq "a missing file is refused" "1" "$(cm_run 7 "$cm_dir/nothing.md" | grep -c 'no file')"
eq "a path-like first word beside other words is a real comment" "" "$(printf '@maya the beds are done\n' > "$cm_dir/at.md"; comment_refusal "$cm_dir/at.md")"
eq "a comment line whose whole body is a bare path is dropped, others stay" "a	maya	Reply: all
c	maya	Reply: 2" "$(without_bare_path_comments "$(printf 'a\tmaya\tReply: all\nb\tmaya\t@.scratch/drive-answer.md\nc\tmaya\tReply: 2\n')")"
eq "a body that starts with @ and has words stays" "b	maya	@maya all of them" "$(without_bare_path_comments "$(printf 'b\tmaya\t@maya all of them\n')")"
eq "the readers of the drive issue drop a bare path" "4" "$(grep -c 'without_bare_path_comments' "$root/scripts/drive/approval.sh" "$root/scripts/drive/work-requests.sh" "$root/scripts/drive/answers.sh" "$root/scripts/drive/plan-read-lib.sh" | awk -F: '{ s += $2 } END { print s }')"
eq "the skill posts from a file through comment.sh, never a hand-written gh call" "1" "$(grep -c 'scripts/drive/comment.sh' "$root/skills/project-drive/SKILL.md" | awk '$1 > 0 { print 1 }')"
eq "nothing in the drive posts a body from a file with -f" "0" "$(grep -c -- '-f body=@' "$root"/scripts/drive/*.sh | awk -F: '{ s += $2 } END { print s + 0 }')"
# A standing log (drive, audit, queue) goes through log_post instead (#2319),
# so it is posted through the service as the app where this project is
# connected. A task issue (every other call) keeps the one plain gh call.
cat > "$cm_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$CM_DIR/log"
case "$*" in
  *auth\ status*) exit 0 ;;
  *issues/9\ --jq*) echo drive ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$CM_DIR/posted" ;; esac; done; echo "https://github.com/maya/rooftop/issues/9#issuecomment-1" ;;
esac
exit 0
FAKE
: > "$cm_dir/log"
eq "a standing log's issue is read once for its label, then posted through log_post, not a bare gh call" "1 1 Watered the beds; two sensors need a new battery." \
  "$(cm_run 9 "$cm_dir/answer.md" > /dev/null; printf '%s %s ' "$(grep -c 'issues/9 --jq' "$cm_dir/log")" "$(grep -c -- '-F body=@' "$cm_dir/log")"; cat "$cm_dir/posted")"
eq "comment.sh sources the same helper the service route's callers do" "1" "$(grep -c '\. "\$here/log-post-lib\.sh"' "$root/scripts/drive/comment.sh")"
# A test that no script writes to a standing log except through the helper
# (#2319): every place that posts to the drive's, the audit's or the merge
# queue's own issue, enumerated, uses log_post or queue_log_post (its own
# CI-context wrapper around it), never a bare gh or gh_write call.
sl_present() { [ "$(grep -c "$1" "$2" 2>/dev/null)" -ge 1 ] && echo 1 || echo 0; }
sl_bare=$(grep -E 'gh(_write)? api -X POST "repos/\{owner\}/\{repo\}/issues/\$(rd_issue|req_issue|tracking)/comments"' \
  "$root/../scripts/ci/queue/lock.sh" "$root/../scripts/ci/queue/requests.sh" "$root/../scripts/ci/queue/answer.sh" "$root/../.github/workflows/audit.yml" "$root/../scripts/ci/nightly-audit.sh" 2>/dev/null | wc -l | tr -d ' ')
eq "every writer of a standing log uses the helper, nowhere a bare gh/gh_write call left posting to one" "1 1 1 1 1 1 1 0" \
  "$(sl_present 'log_post drive' "$root/scripts/drive/handoff.sh") $(sl_present 'log_post drive' "$root/scripts/drive/publish-round.sh") $(sl_present '\. "\$here/log-post-lib\.sh"' "$root/scripts/drive/comment.sh") $(sl_present 'queue_log_post queue "\$rd_issue"' "$root/../scripts/ci/queue/lock.sh") $(sl_present 'queue_log_post queue "\$req_issue"' "$root/../scripts/ci/queue/answer.sh") $(sl_present 'log_post audit "\$tracking"' "$root/../scripts/ci/nightly-audit.sh") $(sl_present 'log_post audit "\$tracking"' "$root/templates/scripts/ci/nightly-audit.sh") $sl_bare"

