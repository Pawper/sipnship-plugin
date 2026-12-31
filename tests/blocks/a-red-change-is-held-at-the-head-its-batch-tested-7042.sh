section 'a red change is held at the head its batch tested, not one pushed since (queue)'
bt_q="$root/templates/scripts/ci/queue"
bt_dir=$(mktemp -d); bt_t=$(printf '\t')
bt_g() { git -C "$bt_dir/repo" -c core.autocrlf=false -c user.name=maya -c user.email=maya@example.com "$@"; }
mkdir -p "$bt_dir/repo"; bt_g init -q -b main; echo beds > "$bt_dir/repo/beds.txt"; bt_g add -A; bt_g commit -q -m "the beds"
bt_g checkout -q -b frost; echo frost > "$bt_dir/repo/frost.txt"; bt_g add -A; bt_g commit -q -m "frost alerts"; bt_tested=$(bt_g rev-parse HEAD)
bt_g checkout -q -b batch-1 main; bt_g merge -q --no-ff -m "Merge PR #41 into batch-1: Warn before a frost" frost; bt_batch=$(bt_g rev-parse HEAD)
bt_g checkout -q frost; echo fixed >> "$bt_dir/repo/frost.txt"; bt_g commit -q -am "the fix"; bt_fixed=$(bt_g rev-parse HEAD); bt_g checkout -q main
# bt_run SHA CMD...: CMD with batch_sha SHA; PR 41's current head is in $bt_dir/head, refs and notes in $bt_dir.
bt_run() (
  . "$root/templates/scripts/ci/batch-lib.sh"; . "$bt_q/rules-serial.sh"; . "$bt_q/rules-red.sh"; . "$bt_q/halve.sh"; . "$bt_q/red.sh"; . "$bt_q/red-with.sh"
  batch_sha=$1; shift; flaky_dir="$bt_dir/q"; mkdir -p "$flaky_dir"; base=main
  git() { command git -C "$bt_dir/repo" "$@"; }; gitb() { git "$@"; }
  gh_write() { gh "$@"; }
  gh() {
    case "$*" in
      *matching-refs/queue/*) k=$(printf '%s' "$*" | sed 's|.*matching-refs/\(queue/[a-z]*/\).*|refs/\1|'); awk -F'\t' -v p="$k" 'index($1, p) == 1' "$bt_dir/refs" ;;
      *"-X POST"*git/refs*) r=$(printf '%s' "$*" | sed 's|.*-f ref=\([^ ]*\) .*|\1|'); s=$(printf '%s' "$*" | sed 's|.*-f sha=\([^ ]*\).*|\1|'); printf '%s\t%s\n' "$r" "$s" >> "$bt_dir/refs" ;;
      *"/comments"*) cat "$bt_dir/notes" 2>/dev/null || true ;;
      *"/pulls/41 --jq .head.sha"*) cat "$bt_dir/head" ;;
    esac
  }
  queue_note_post() { printf '%s\n' "$2" >> "$bt_dir/notes"; }
  "$@"
)
: > "$bt_dir/refs"; echo "$bt_fixed" > "$bt_dir/head"
bt_run "$bt_batch" batch_suspect 41 'test/frost.test.ts > warns at dusk'
eq "a fix pushed while the red batch was worked out is not the commit held" "refs/queue/redhold/41${bt_t}$bt_tested" "$(cat "$bt_dir/refs")"
eq "so the fixed change is free for the next batch" "41" "$(printf '%s\n' 41 | grep -vxF "$(bt_run "$bt_batch" red_suspects | awk -F'\t' -v h="$bt_fixed" '$2 == h { print $1 }')")"
bt_run "$bt_batch" red_hold 41 'test/frost.test.ts > warns at dusk'
eq "its note says it goes into the next batch, not that it waits for a push" "1 0" "$(grep -c 'goes into the next batch' "$bt_dir/notes") $(grep -c 'merge-queue:red ' "$bt_dir/notes")"
printf 'refs/queue/redat/41/%s\t%s\n' "$bt_tested" "$bt_batch" > "$bt_dir/refs"
eq "a batch that does not carry the change (a half's sibling) reads the head its red batch marked" "$bt_tested" "$(bt_run "$(bt_g rev-parse main)" red_tested_head 41)"
: > "$bt_dir/refs"
eq "with neither, the head it has now" "$bt_fixed" "$(bt_run "" red_tested_head 41)"
rm -rf "$bt_dir"
