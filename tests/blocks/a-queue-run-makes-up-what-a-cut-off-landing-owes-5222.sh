section 'a queue run makes up what a cut-off landing owes (5222)'
# Maya's rooftop-garden app. A queue run was cut off after it landed: a version with no release tag, checks paused for
# a batch that is gone, and a run that was turned away. Every step is called as a queue run calls it, as a step inside
# a subshell with set -e on, and "survived" says the run went on. GitHub is a stub; the only remote is the folder itself.
ow_q="$root/templates/scripts/ci/queue"
ow=$(mktemp -d); mkdir -p "$ow/p" "$ow/q"
ow_git() { git -C "$ow/p" -c user.email=maya@example.com -c user.name=Maya -c core.hooksPath=/dev/null "$@" >/dev/null 2>&1; }
ow_commit() { printf '{\n  "version": "%s",\n  "note": "%s"\n}\n' "$1" "$2" > "$ow/p/plugin/package.json"; ow_git add -A; ow_git commit -q -m "$2"; }
ow_git init -q -b main; mkdir -p "$ow/p/plugin" "$ow/p/.github/workflows"
printf 'on:\n  push:\n    tags: ["plugin-v*"]\n' > "$ow/p/.github/workflows/release.yml"
ow_commit 1.0.0 "plant the beds"; ow_git tag plugin-v1.0.0
ow_commit 1.0.1 "water in the morning"
ow_commit 1.0.2 "warn before frost"; ow_set=$(git -C "$ow/p" rev-parse HEAD)
ow_commit 1.0.2 "reword a note"
ow_git remote add origin .
# ow_tag [PUSH]: tag_owed as a run calls it; PUSH "refused" makes GitHub refuse the tag.
ow_tag() {
  (cd "$ow/p" && set -e; . "$ow_q/rules-deploy.sh"; . "$ow_q/deploy.sh"; . "$ow_q/owed.sh"; base=main; flaky_dir=$ow/q; OW_PUSH=${1:-}
    gitb() { git "$@"; }; say() { printf '%s\n' "$*"; }
    gh_write() { [ "$OW_PUSH" != refused ] || { echo "HTTP 403: Resource not accessible" >&2; return 1; }; printf 'push %s\n' "$*" >> "$ow/q/pushed"; }
    tag_owed; echo survived) 2>/dev/null
}
: > "$ow/q/pushed"; ow_out=$(ow_tag)
eq "a version on main with no tag is tagged as a run starts, on the commit that set it, and only that one" "1 1 1 1" "$(grep -c . "$ow/q/pushed") $(grep -c "ref=refs/tags/plugin-v1.0.2 -f sha=$ow_set" "$ow/q/pushed") $(printf '%s\n' "$ow_out" | grep -c 'release: tagged plugin-v1.0.2') $(printf '%s\n' "$ow_out" | grep -c '^survived$')"
: > "$ow/q/pushed"; ow_out=$(ow_tag refused)
eq "a refused tag is said, with the command, and the run goes on" "1 1" "$(printf '%s\n' "$ow_out" | grep -c 'could not push the tag plugin-v1.0.2') $(printf '%s\n' "$ow_out" | grep -c '^survived$')"
ow_git tag plugin-v1.0.2
eq "a tagged version: nothing is said or pushed" "survived 0" "$(ow_tag) $(grep -c . "$ow/q/pushed")"
ow_git tag -d plugin-v1.0.2; ow_git tag plugin-v1.1.0
eq "a higher release is out: an older version is never published again" "survived" "$(ow_tag)"
ow_git tag -d plugin-v1.1.0; ow_git tag -d plugin-v1.0.0
eq "no release tag yet: a later run never makes the first one" "survived" "$(ow_tag)"
ow_git tag plugin-v1.0.0; ow_git remote set-url origin "$ow/gone"
eq "a remote that cannot be read makes no tag and the run goes on" "survived" "$(ow_tag)"
ow_git remote set-url origin .

# The checks paused for a batch. ow_turn BATCHES: the open batch pull requests, or "unread".
ow_turn() {
  (set -e; here="$root/templates/scripts/ci"; . "$here/lib.sh"; for ow_f in "$ow_q"/rules-*.sh; do . "$ow_f"; done; . "$ow_q/rush.sh"; . "$ow_q/owed.sh"
    flaky_dir=$ow/t; rm -rf "$flaky_dir"; mkdir -p "$flaky_dir"; printf 'once\n' > "$flaky_dir/rush.refs-read"; base=main; tab=$(printf '\t'); QUEUE_DRAIN_DEADLINE=""; OW_B=$1
    say() { printf '%s\n' "$*"; }
    gh() { case "$*" in
      *matching-refs/queue/paused-*) printf 'refs/queue/paused-41-701-1000-for-90-batch\n' ;;
      *matching-refs/queue/*) printf 'refs/queue/paused-41-701-1000-for-90-batch\tsha41\n' ;;
      *'pulls?state=open'*) [ "$OW_B" != unread ] || return 1; printf '%s\n' "$OW_B" ;;
      *pulls/41*) printf 'open\tfrost-warnings\tsha41\t\n' ;;
      *'runs?branch=frost-warnings'*) printf '701\tsha41\tcompleted\tcancelled\n' ;;
    esac; }
    gh_write() { printf 'wrote %s\n' "$*" >> "$ow/q/turned"; }
    : > "$ow/q/turned"; turn_owed; echo survived) 2>/dev/null
}
ow_out=$(ow_turn "")
eq "a run that starts runs again the checks paused for a batch that is gone, and clears the pause" "1 1 1 1" "$(printf '%s\n' "$ow_out" | grep -c 'started again after batch #90: #41') $(grep -c 'actions/runs/701/rerun-failed-jobs' "$ow/q/turned") $(grep -c 'DELETE .*queue/paused-41-701' "$ow/q/turned") $(printf '%s\n' "$ow_out" | grep -c '^survived$')"
eq "a batch still open keeps its pause" "survived" "$(ow_turn 90)"
eq "open batches that cannot be read start nothing" "the open batches could not be read; no paused check is started again at this run.|survived|" "$(ow_turn unread | tr '\n' '|')"

# What a run does as it starts, by mode. ow_start HAVE_LOCK MODE.
ow_start() {
  (set -e; . "$ow_q/owed.sh"; have_lock=$1; mode=$2
    tag_owed() { printf 'tag '; }; turn_owed() { printf 'paused '; }; remote_lock_owed_taken() { printf 'ask '; }
    owed_at_start; echo survived)
}
eq "a drain tags and answers the ask; a serial run tags and restarts pauses; a landing inside a drain does nothing" "tag ask survived|tag paused survived|survived" "$(ow_start yes drain)|$(ow_start yes serial)|$(ow_start no serial)"
eq "the queue does it as soon as it holds the lock" "1 1" "$(grep -c '^take_lock; owed_at_start' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c '"$here/queue/owed.sh"' "$root/templates/scripts/ci/merge-queue.sh")"

# A run turned away by one that is alive but has no lock on GitHub yet still leaves its ask; a drain that starts takes it.
ow_lock() {
  (cd "$ow/p" && set -e; . "$ow_q/lock.sh"; base=main; OW_REF=$1
    gh() { case "$*" in *git/ref/queue/lock*) echo '{"message":"Not Found"}'; return 1 ;; *git/ref/queue/owed*) [ "$OW_REF" = owed ] || return 1 ;; esac; }
    gh_write() { printf 'wrote %s\n' "$*" >> "$ow/q/asks"; }
    "$2"; echo survived) 2>/dev/null
}
ow_git fetch -q origin main
: > "$ow/q/asks"; ow_out=$(ow_lock none remote_lock_owe)
eq "turned away with no lock ref on GitHub yet: the ask is kept on main's commit" "survived 1" "$ow_out $(grep -c "ref=refs/queue/owed -f sha=$(git -C "$ow/p" rev-parse HEAD)" "$ow/q/asks")"
: > "$ow/q/asks"; ow_out=$(ow_lock owed remote_lock_owed_taken)
eq "a drain that starts is the run that follows, so the ask is cleared" "survived 1" "$ow_out $(grep -c 'DELETE .*refs/queue/owed' "$ow/q/asks")"
: > "$ow/q/asks"
eq "no ask left: nothing is written" "survived 0" "$(ow_lock none remote_lock_owed_taken) $(grep -c . "$ow/q/asks")"

# The ten-minute look. ow_due OWED TAGS: due.sh itself, with a stub gh on PATH.
mkdir -p "$ow/bin"
cat > "$ow/bin/gh" <<'OWGH'
#!/bin/sh
case "$*" in
  *git/ref/queue/owed*) [ "$OW_OWED" = yes ] || exit 1 ;;
  *git/ref/queue/lock*) exit 1 ;;
  *matching-refs/tags/*) printf '%s\n' $OW_TAGS ;;
esac
exit 0
OWGH
chmod +x "$ow/bin/gh"
ow_due() { (cd "$ow/p" && PATH="$ow/bin:$PATH" OW_OWED=$1 OW_TAGS=$2 GH_REPO=maya/garden DUE_FREQUENT=yes GITHUB_OUTPUT=/dev/null sh "$ow_q/due.sh" 2>/dev/null); }
eq "a turned-away run that nothing followed owes a drain" "A drain is owed: a queue run was turned away and none has followed it." "$(ow_due yes refs/tags/plugin-v1.0.2)"
eq "a new version with no tag owes a drain" "A drain is owed: main's version has no release tag yet (plugin-v1.0.2)." "$(ow_due no refs/tags/plugin-v1.0.0)"
eq "tagged and nothing asked: none owed" "No drain is owed: no open change is ready and waiting; ending here." "$(ow_due no refs/tags/plugin-v1.0.2)"
eq "the scripts and their plugin copies are the same" "" "$(for f in queue/owed.sh queue/deploy.sh queue/lock.sh queue/due.sh queue/rules-deploy.sh merge-queue.sh; do [ ! -d "$root/../scripts/ci" ] || cmp -s "$root/templates/scripts/ci/$f" "$root/../scripts/ci/$f" || echo "$f differs"; done)"
eq "the plugin owns the new file" "1" "$(grep -cx 'scripts/ci/queue/owed.sh' "$root/templates/OWNED.txt")"
mv "$ow" "$ow.done" 2>/dev/null || true
