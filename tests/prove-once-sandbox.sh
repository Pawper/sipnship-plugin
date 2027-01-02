# A sandbox where the real queue (scripts/ci/merge-queue.sh, the plugin's own copy) lands a change through the real
# batch.sh (#3863): a bare "origin" with main and pull requests' heads, the main checkout the queue runs from, and a
# stand-in gh on the PATH that answers GitHub's REST calls from files and writes each call down. Sourced by
# tests/prove-once.sh; functions only. The sample project is Maya's rooftop-garden app.
#
# GitHub's side is files in DIR/gh: pr-N (the pull request's one record), checks-SHA ("name<TAB>conclusion" a line,
# the check runs of that commit; checks-batch is the batch's own once its run ended), open-list (the open changes a
# batch may gather, "N:SHA" a line), open-batches (batch pull requests already open, a number a line, each opened a
# minute ago; runs-N says its run's status), fail.txt (a call containing any of its lines fails, as a 502 would),
# red-main (an open red-main issue's number), batch-conclusion, merged-N; calls is written there.

# pos_setup DIR: origin.git with main (a classes.txt with !prove-once and the app's test part, and src/beds.ts), the
# main checkout DIR/work, and DIR/bin/gh.
pos_setup() {
  pos_d=$1; mkdir -p "$pos_d/gh" "$pos_d/bin"
  git init -q --bare "$pos_d/origin.git"
  git -c init.defaultBranch=main init -q "$pos_d/seed"
  mkdir -p "$pos_d/seed/scripts" "$pos_d/seed/src" "$pos_d/seed/docs"
  cp -R "$root/templates/scripts/ci" "$pos_d/seed/scripts/ci"
  printf '%s\n' '!rerun-free docs' '!prove-once' '!parts app web=npx vitest run packages/web' 'ci     .github/* scripts/ci/*' 'app    src/*' 'docs   docs/* *.md' > "$pos_d/seed/scripts/ci/classes.txt"
  printf 'export const beds = 3;\n' > "$pos_d/seed/src/beds.ts"; printf 'The beds.\n' > "$pos_d/seed/docs/beds.md"; printf 'The rota.\n' > "$pos_d/seed/docs/rota.md"
  ( cd "$pos_d/seed" && git add -A && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "Rooftop garden" && git push -q "$pos_d/origin.git" HEAD:refs/heads/main )
  git clone -q "$pos_d/origin.git" "$pos_d/work"
  git -C "$pos_d/work" config user.name Queue; git -C "$pos_d/work" config user.email queue@example.com
  printf '%s\n' "$POS_GH" > "$pos_d/bin/gh"; chmod +x "$pos_d/bin/gh"
}

# pos_pr DIR N FILE TEXT TITLE: pull request N, one commit from main writing TEXT to FILE, its own run the quick checks
# only (its test jobs skipped).
pos_pr() {
  ( cd "$1/seed" && git checkout -q main && git checkout -q -b "maya/pr-$2" && printf '%s\n' "$4" > "$3" \
    && git -c user.name=Maya -c user.email=maya@example.com commit -q -am "$5" && git push -q "$1/origin.git" "HEAD:refs/heads/maya/pr-$2" "HEAD:refs/pull/$2/head" )
  pos_s=$(git -C "$1/seed" rev-parse HEAD)
  printf 'maya/pr-%s\t%s\t%s\tfalse\tclean\tmain\topen\t\n' "$2" "$pos_s" "$5" > "$1/gh/pr-$2"
  printf 'checks\tsuccess\nclassify\tsuccess\napp\tskipped\ntests\tskipped\nscreens\tskipped\nCI passed\tsuccess\n' > "$1/gh/checks-$pos_s"
  echo "$pos_s"
}

# The stand-in gh. Its answers are what the queue's own --jq filters would print. A batch pull request is #41; its
# head is the newest batch- branch the queue pushed to origin.
POS_GH='#!/bin/sh
S=$POS_DIR/gh; printf "%s\n" "$*" >> "$S/calls"
if [ -s "$S/fail.txt" ]; then while IFS= read -r p; do case "$*" in *"$p"*) if [ -s "$S/fail-msg" ]; then cat "$S/fail-msg" >&2; else echo "HTTP 502: Bad Gateway" >&2; fi; exit 1 ;; esac; done < "$S/fail.txt"; fi
batch_ref() { git --git-dir="$POS_DIR/origin.git" for-each-ref --format="%(refname:short)" "refs/heads/batch-*" | tail -n 1; }
batch_sha() { b=$(batch_ref); [ -z "$b" ] || git --git-dir="$POS_DIR/origin.git" rev-parse "$b"; }
n=$(printf "%s" "$*" | sed -n "s#.*/pulls/\([0-9][0-9]*\).*#\1#p")
n2=$(printf "%s" "$*" | sed -n "s#.*/issues/\([0-9][0-9]*\)/comments.*#\1#p")
case "$*" in
  *"-X PATCH"*"pulls/41 "*"state=closed"*) : > "$S/open-batches" ;;
  *"-X POST"*"issues/"*"/comments"*) for a in "$@"; do case "$a" in body=*) printf "%s\n" "${a#body=}" >> "$S/comments-$n2"; esac; done; echo "https://example.test/c" ;;
  *"issues/"*"/comments"*"wake-rerun"*"length"*) grep -c "merge-queue:wake-rerun" "$S/comments-$n2" 2>/dev/null || echo 0 ;;
  *"issues/"*"/comments"*"merge-queue:wake -->"*"[0].body"*) if grep -q "merge-queue:wake -->" "$S/comments-$n2" 2>/dev/null; then cat "$S/comments-$n2"; fi ;;
  *"issues/"*"/comments"*"[0].body"*) cat "$S/comments-$n2" 2>/dev/null || true ;;
  *"pulls/41 "*"head.ref"*"head.sha"*) printf "%s\t%s\tmarked\n" "$(batch_ref)" "$(batch_sha)" ;;
  *"pulls/41 "*".head.sha)\\n"*) batch_sha; cat "$S/body-41" 2>/dev/null || true ;; # head, then body, in one read
  *"/pulls/"*".body"*) cat "$S/body-$n" 2>/dev/null || true ;;
  *"pulls/41 --jq .head.sha"*) batch_sha ;;
  *"pulls/41 --jq [.head.ref"*) printf "%s\t%s\tBatch\tfalse\tclean\tmain\topen\t\n" "$(batch_ref)" "$(batch_sha)" ;;
  *"pulls/41"*"state"*) echo open ;;
  *"/pulls/"*"--jq [.head.ref"*) cat "$S/pr-$n" 2>/dev/null || true ;;
  *"/pulls/"*"(.state) "*"(.merged)"*|*"/pulls/"*".state + "*) if [ -f "$S/merged-$n" ]; then echo "closed true"; else echo "open false"; fi ;;
  *"/pulls/"*"--jq .merged"*) if [ -f "$S/merged-$n" ]; then echo true; else echo false; fi ;;
  *"(.number):"*"(.head.sha)"*) cat "$S/open-list" 2>/dev/null || true ;;
  *"pulls?state=open"*"merge-queue:batch"*) cat "$S/open-batches" 2>/dev/null || true ;;
  *"/pulls/"*"created_at"*"head.ref"*) printf "%s\tbatch-%s\n" "$(cat "$S/created-$n" 2>/dev/null || echo $(( $(date +%s) - 60 )))" "$n" ;;
  *"runs?branch=batch-"*"workflow_runs[].status"*) b=$(printf "%s" "$*" | sed -n "s#.*branch=batch-\([0-9]*\).*#\1#p"); cat "$S/runs-$b" 2>/dev/null || true ;;
  *"/pulls/"*"--jq .head.sha") cut -f2 "$S/pr-$n" 2>/dev/null || true ;;
  *"commits/"*"/check-runs"*)
    c=$(printf "%s" "$*" | sed -n "s#.*commits/\([0-9a-f]*\)/check-runs.*#\1#p")
    if [ -n "$c" ] && [ "$c" = "$(batch_sha)" ]; then f="$S/checks-batch"; [ -f "$S/runs-done" ] || f=/dev/null; else f="$S/checks-$c"; fi
    if [ -f "$f" ]; then case "$*" in *"(.status)"*) awk -F"\t" "{ print \$1 \"\t\" \"completed\" \"\t\" \$2 }" "$f" ;; *) awk -F"\t" "{ print \$1 \"\t\" \$2 \"\t\" NR }" "$f" ;; esac; fi ;;
  *"-X POST repos/{owner}/{repo}/pulls "*) touch "$S/runs-done"; for a in "$@"; do case "$a" in body=*) printf "%s\n" "${a#body=}" > "$S/body-41" ;; esac; done; echo 41 ;;
  *"run list --branch batch-"*) [ ! -f "$S/runs-done" ] || printf "900\tcompleted\t%s\n" "$(cat "$S/batch-conclusion" 2>/dev/null || echo success)" ;;
  *"-X PUT"*"pulls/41/merge"*) : > "$S/open-batches"; git --git-dir="$POS_DIR/origin.git" update-ref refs/heads/main "$(batch_sha)"
    git --git-dir="$POS_DIR/origin.git" log --format=%s main | sed -n "s/^Merge PR #\([0-9]*\) into batch-.*/\1/p" | while read -r m; do touch "$S/merged-$m"; done; batch_sha ;;
  *"-X PUT"*"/merge"*) touch "$S/merged-$n"; echo merged ;;
  *"issues?labels=ci-red"*) cat "$S/red-main" 2>/dev/null || true ;;
esac
exit 0'

# pos_queue DIR ARGS...: the queue run from DIR/work as it is run, under the set -e merge-queue.sh sets, with the
# stand-in gh first on the PATH. Prints what it said, then "rc N". The timeout only ends a hung queue; a check never fails
# on how long it took (#7332): a loaded Windows machine ran past the old 300 s and failed nine cases with rc 124. POS_TRACE=FILE traces the queue and every shell it starts (SHELLOPTS=xtrace, each line starts with its process number), stderr in FILE.
pos_queue() {
  pos_d=$1; shift
  ( cd "$pos_d/work" && { [ -z "${POS_TRACE:-}" ] || { exec 2>"$POS_TRACE"; PS4='+$$ '; export PS4; }; } && PATH="$pos_d/bin:$PATH" POS_DIR=$pos_d QUEUE_WORKTREE="$pos_d/wt" QUEUE_WAIT_MINUTES=1 QUEUE_PROOF_RETRY_SECONDS=0 \
      QUEUE_BATCH_WAKE=${QUEUE_BATCH_WAKE:-wait} QUEUE_GATHER_SLEEP=0 QUEUE_LOCK_BEAT=0 GH_TOKEN=test timeout "${POS_QUEUE_TIMEOUT:-1800}" ${POS_TRACE:+env SHELLOPTS=xtrace} sh scripts/ci/merge-queue.sh "$@" ) 2>&1; echo "rc $?"
}
# pos_landed DIR N: "yes" when origin's main holds pull request N's batch merge, else "no".
pos_landed() { if git --git-dir="$1/origin.git" log --format=%s main | grep -q "^Merge PR #$2 into batch-"; then echo yes; else echo no; fi; }
# pos_serial_merges DIR: how many changes were merged on their own (a squash merge of a pull request, not a batch).
pos_serial_merges() { grep -c -- '-X PUT repos/{owner}/{repo}/pulls/[0-9]*/merge -f merge_method=squash' "$1/gh/calls" || true; }
