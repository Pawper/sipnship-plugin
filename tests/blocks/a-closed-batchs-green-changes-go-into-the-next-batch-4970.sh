section 'a closed batch still-green changes go into the next batch (queue, #4970)'
# A queue run closed batch #57 as replaced and was stopped before it opened its own. The next run, another process,
# finds #38 and #40 with their own checks stopped. What the closed batch wrote on itself puts them into its batch.
cc_q="$root/templates/scripts/ci/queue"
cc_dir=$(mktemp -d)
cc_load() { . "$cc_q/rules-drain.sh"; . "$cc_q/old-batch.sh"; say() { echo "$*"; }; queue_note_post() { :; }; gh_err=$cc_dir/err; : > "$gh_err"; }

# The first run: closes, and stops there. GitHub keeps the body it patched and the state.
( cc_load
  gh() { case "$*" in *"/pulls/57/commits"*) printf '38:aaa111\n40:bbb222\n' ;; *"/pulls/57 --jq .body"*) printf '<!-- merge-queue:batch -->\nOne integration run.\n\n- #38 Water the beds. Closes #38\n- #40 Shade the seedlings. Closes #40\n' ;; esac; }
  gh_write() { case "$*" in *"body="*) for a in "$@"; do case "$a" in body=*) printf '%s\n' "${a#body=}" > "$cc_dir/body" ;; esac; done ;; esac; }
  close_pr() { echo closed > "$cc_dir/state"; }
  batch_close_superseded 57 ) >/dev/null 2>&1
eq "the closed batch writes down what it carried and at which commit, before it closes" "1 closed" "$(grep -c '^<!-- merge-queue:superseded 38:aaa111 40:bbb222 -->$' "$cc_dir/body") $(cat "$cc_dir/state")"

cc_row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(tr '\n' ' ' < "$4")"; }
cc_now=$(date -u +%s)
cc_next() { ( cc_load
    gh() { case "$*" in *"pulls?state=all"*) cc_row 57 closed "$cc_now" "$cc_dir/body"; printf '%s\n' "${cc_later:-}" ;; esac; }
    pr_rollup_kept() { case "$2" in aaa111|bbb222|ccc333) echo cancelled ;; ddd444) echo red ;; *) echo green ;; esac; }
    carried_read
    cc_open=$(for cc_p in "38 aaa111" "40 ${cc_h40:-bbb222}" "42 ccc333" "44 eee555"; do set -- $cc_p; printf '%s\tfalse\tMERGEABLE\t%s\tmain\n' "$1" "$(carried_rollup "$1" "$2" "$(pr_rollup_kept "$1" "$2")")"; done)
    drain_candidates "$cc_open" main "" | tr '\n' ' ' | sed 's/ $//' ); }
eq "the next run takes the closed batch's members with no new run of their own, beside the others" "38 40 44" "$(cc_next)"
eq "a member pushed since is waited for as any change is" "38 44" "$(cc_h40=ccc333 cc_next)"
eq "a red one stays red" "38 44" "$(cc_h40=ddd444 cc_next)"
eq "once a later batch has taken them the record is spent" "44" "$(cc_later=$(printf '58\tmerged\t%s\t<!-- merge-queue:batch -->  - #38 Water. - #40 Shade.' "$cc_now") cc_next)"

cc_body="<!-- merge-queue:batch --> - #38 a. <!-- merge-queue:superseded 38:aaa111 -->"
cc_rows() { ( . "$cc_q/old-batch.sh"; carried_rows "$(printf '57\t%s\t%s\t%s' "$1" "$2" "$cc_body")" 10000 60 ); }
eq "a closed batch within the hours is read" "38 aaa111" "$(cc_rows closed 9000)"
eq "an open one, a merged one and an old one are not" "" "$(cc_rows open 9000)$(cc_rows merged 9000)$(cc_rows closed 100)"
eq "the drain reads the record before it reads each change's checks" "1" "$(awk '/carried_read/ { a = NR } /carried_rollup "\$o_num" "\$o_sha" / { b = NR } END { print (a > 0 && a < b) ? 1 : 0 }' "$root/templates/scripts/ci/merge-queue.sh")"
rm -rf "$cc_dir"
