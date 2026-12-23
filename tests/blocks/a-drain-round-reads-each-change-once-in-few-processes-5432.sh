section 'a drain round reads each change once, in few processes (#5432)'
# Eighteen open changes of Maya's rooftop-garden app, one of each kind a round meets. A stand-in gh holds them. The
# round's reading (queue/reads.sh) is run under bash's trace, which numbers the shell each command ran in: the
# processes counted are the shells the reading forked and the tools it started. The same rows are then worked out the
# old way, change by change, and must agree.
rd=$(mktemp -d)
rd_q="$root/templates/scripts/ci"
mkdir -p "$rd/bin" "$rd/gh"
cat > "$rd/bin/gh" <<'RDGH'
#!/bin/sh
g=$RD/gh
printf '%s\n' "$*" >> "$RD/calls"
case "$*" in
  *"actions/jobs/77 "*) echo "success failure" ;;
  *actions/jobs/*) echo "success cancelled" ;;
  *commits/*)
    sha=${2#*commits/}; sha=${sha%%/*}
    case "$*" in
      *check-runs*fromdateiso8601*) cat "$g/runs-$sha" 2>/dev/null ;;
      *check-runs*select*) awk -F'\t' '$1 == "checks" { print $6 "\t" $7 }' "$g/runs-$sha" 2>/dev/null ;;
      *check-runs*) awk -F'\t' '{ print $1 "\t" $2 "\t" $3 }' "$g/runs-$sha" 2>/dev/null ;;
      *statuses*length*) awk -F'\t' 'index($1, "CI part: ") == 1 { n++ } END { print n + 0 }' "$g/st-$sha" 2>/dev/null ;;
      *statuses*'"CI passed"'*) awk -F'\t' '$1 == "CI passed" { print $2 "\t" $3 }' "$g/st-$sha" 2>/dev/null ;;
      *statuses*) cat "$g/st-$sha" 2>/dev/null ;;
    esac ;;
  *pulls/*)
    n=${2##*/}
    if [ -f "$g/unknown-$n" ]; then rm -f "$g/unknown-$n"; sed 's/clean/unknown/' "$g/pr-$n"; else cat "$g/pr-$n"; fi ;;
esac
RDGH
chmod +x "$rd/bin/gh"

# rd_pr N MERGEABLE_STATE LABELS; rd_run N NAME OUTCOME [ID STATUS]; rd_st N CONTEXT STATE [DESCRIPTION].
rd_pr() { printf 'b%s\tsha%s\tWater schedule %s\tfalse\t%s\tmain\topen\t%s\n' "$1" "$1" "$1" "$2" "${3:-}" > "$rd/gh/pr-$1"; }
rd_run() { printf '%s\t%s\t%s\t%s\t%s\t1000\t1060\n' "$2" "$3" "${4:-1}" "${5:-completed}" "$3" >> "$rd/gh/runs-sha$1"; }
rd_st() { printf '%s\t%s\t%s\n' "$2" "$3" "${4:-}" >> "$rd/gh/st-sha$1"; }
rd_green() { rd_pr "$1" clean; for rd_c in classify checks "tests (a)" "tests (b)" "tests (c)" "tests (d)" "tests (e)" "tests (f)" "tests (g)" app screens lint types docs build "CI passed"; do rd_run "$1" "$rd_c" success; done; }
rd_left() { rd_pr "$1" clean; rd_run "$1" classify skipped; rd_run "$1" checks skipped; rd_run "$1" "CI passed" failure; }
rd_green 1
rd_green 2; rd_run 2 more failure
rd_pr 3 blocked; rd_run 3 checks queued 3 queued
rd_pr 4 clean; rd_run 4 lint cancelled 78; rd_run 4 "CI passed" failure
rd_pr 5 clean; rd_run 5 lint cancelled 77; rd_run 5 "CI passed" success
rd_left 6; rd_st 6 "CI passed" success
rd_left 7; rd_st 7 "CI passed" failure "Failed: water schedule"
rd_left 8; rd_st 8 "CI passed" pending "Waiting for SipNShip's line"
rd_left 9; rd_st 9 "CI passed" pending "Waiting for SipNShip's line"; rd_st 9 "CI part: app" pending
rd_left 10; rd_st 10 "CI passed" failure "Never ran"
rd_pr 11 clean; rd_run 11 classify skipped; rd_run 11 checks success; rd_run 11 "CI passed" success
rd_pr 12 clean
rd_pr 13 clean
rd_pr 14 clean "queue:hold"
rd_green 15; rd_pr 15 clean "queue:paused"
rd_green 16; rd_pr 16 dirty
rd_green 17; : > "$rd/gh/unknown-17"
rd_green 18; : > "$rd/gh/unknown-18"

cat > "$rd/round.sh" <<'RDRUN'
q=$RD_Q
. "$q/batch-lib.sh"; . "$q/queue/state.sh"; . "$q/queue/line-batch.sh"; . "$q/queue/line-read.sh"; . "$q/queue/timing.sh"
. "$q/queue/old-batch.sh"; . "$q/queue/gather-time.sh"; . "$q/queue/reads.sh"
flaky_dir=$RD/q; gh_err=$RD/q/gh.err; log_file=$RD/q/log; base=main; tab=$(printf '\t')
carried_list="13 sha13"
rate_stop() { :; }
sleep() { echo "$1" >> "$RD/slept"; }
printf 'sha14\n' > "$flaky_dir/held-green.txt"
listed=$(i=1; while [ "$i" -le 18 ]; do printf '%s\tfalse\tsha%s\tmain\n' "$i" "$i"; i=$((i + 1)); done)
echo "$$" > "$RD/main-pid"
exec 9> "$RD/trace"; BASH_XTRACEFD=9; PS4='+$BASHPID '
set -x
drain_read_open "$listed"
timing_ready "$open"
set +x
printf '%s\n' "$open" > "$RD/rows"
# The steps after the reading ask again and are answered from the files.
: > "$RD/calls"
check_lines sha6 > /dev/null; pr_rollup sha6 > "$RD/again"; timing_quick sha1 >> "$RD/again"
cp "$RD/calls" "$RD/calls-again"
reads_end; rm -rf "$flaky_dir"/pr-*.tsv
printf 'sha14\n' > "$flaky_dir/held-green.txt"
printf '%s\n' "$listed" | while IFS="$tab" read -r n d sha b; do
  mw=$(mergeable_word "$(pr_field "$n" 5)")
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$d" "$mw" "$(carried_rollup "$n" "$sha" "$(pr_rollup_kept "$n" "$sha")")" "$b"
done > "$RD/rows-old"
RDRUN
mkdir -p "$rd/q"
( export RD="$rd" RD_Q="$rd_q" PATH="$rd/bin:$PATH" GH_REPO=maya/rooftop-garden; bash "$rd/round.sh" ) > "$rd/out" 2>&1

eq "the round's rows are the ones the change-by-change reading gives" "$(cat "$rd/rows-old")" "$(cat "$rd/rows")"
eq "each kind of change reads as it should" "1 green,2 red,3 pending,4 cancelled,5 red,6 green,7 red,8 pending,9 pending,10 pending,11 green,12 none,13 green,14 green,15 green,16 green,17 green,18 green," "$(awk -F'\t' '{ printf "%s %s,", $1, $4 }' "$rd/rows")"
eq "a conflict is seen" "CONFLICTING" "$(awk -F'\t' '$1 == 16 { print $3 }' "$rd/rows")"
eq "two changes with an unknown state are read again together, after one wait" "4 MERGEABLE MERGEABLE" "$(tr '\n' ' ' < "$rd/slept")$(awk -F'\t' '$1 == 17 || $1 == 18 { print $3 }' "$rd/rows" | tr '\n' ' ' | sed 's/ $//')"
eq "a head waiting for the line with no part started is marked, one with a part is not" "yes no" "$([ -e "$rd/q/unstarted-sha8" ] && echo yes || echo no) $([ -e "$rd/q/unstarted-sha9" ] && echo yes || echo no)"
eq "each green change is recorded ready once, with its quick checks' seconds" "9 60" "$(wc -l < "$rd/q/ready.tsv" | tr -d ' ') $(awk -F'\t' '$1 == 1 { print $4 }' "$rd/q/ready.tsv")"
eq "a later step of the round asks GitHub nothing for a head already read" "0 green 60" "$(wc -l < "$rd/calls-again" | tr -d ' ') $(tr '\n' ' ' < "$rd/again" | sed 's/ $//')"
rd_n=$(awk -v main="$(cat "$rd/main-pid")" '
  /^\++[0-9]+ / { l = $0; sub(/^\++/, "", l); split(l, w, " "); if (w[1] != main && !(w[1] in seen)) { seen[w[1]] = 1; n++ }
    if (w[2] ~ /^(gh|awk|rm|mkdir|sleep|date|grep|tr|sed|cut|cat|find|mv|head|sort|wc)$/) n++ }
  END { print n + 0 }' "$rd/trace")
eq "reading 18 changes starts under 300 processes (counted $rd_n)" "yes" "$([ "$rd_n" -gt 0 ] && [ "$rd_n" -lt 300 ] && echo yes || echo no)"
eq "merge-queue.sh reads the round this way, and stops using the files before it merges" "1 3" "$(grep -c 'drain_read_open "\$listed"' "$rd_q/merge-queue.sh") $(grep -c 'reads_end' "$rd_q/merge-queue.sh")"
eq "the repository's copies are the queue's own" "yes" "$(for f in merge-queue queue/reads queue/state queue/line-read queue/timing queue/wait queue/rush queue/rush-levels queue/gather-time queue/gh-count; do [ ! -f "$root/../scripts/ci/$f.sh" ] || cmp -s "$rd_q/$f.sh" "$root/../scripts/ci/$f.sh" || { echo "no $f"; exit; }; done; echo yes)"
# A later round asks with the last answer's ETag, and a head GitHub says did not move is read from what was kept (#4021).
rd_c=$(mktemp -d); mkdir -p "$rd_c/bin" "$rd_c/q"
cat > "$rd_c/bin/gh" <<'RDCG'
#!/bin/sh
printf '%s\n' "$*" >> "$RD/calls"
case "$*" in
  *'If-None-Match: W/"a1"'*) printf 'HTTP/2.0 304 Not Modified\r\n\r\n'; echo "unexpected end of JSON input" >&2; exit 1 ;;
  *) printf 'HTTP/2.0 200 OK\r\nEtag: W/"a1"\r\n\r\nchecks\tsuccess\t1\n' ;;
esac
RDCG
chmod +x "$rd_c/bin/gh"
cat > "$rd_c/round.sh" <<'RDCR'
. "$RD_Q/queue/gh-count.sh"; . "$RD_Q/queue/reads.sh"
queue_count_gh_begin "$RD/q"
flaky_dir=$RD/q; gh_err=$RD/q/gh.err; reads_tab=$(printf '\t'); reads_cr=$(printf '\r'); mkdir -p "$RD/q/etags"
reads_get runs-sha1 repos/x/y/commits/sha1/check-runs . "$RD/first"
reads_get runs-sha1 repos/x/y/commits/sha1/check-runs . "$RD/second"
reads_forget "$(printf '1\tfalse\tsha2\tmain')"
RDCR
( export RD="$rd_c" RD_Q="$rd_q" PATH="$rd_c/bin:$PATH" SIPNSHIP_BUDGET_LOG="$rd_c/log"; unset SIPNSHIP_QUEUE_COUNTING; sh "$rd_c/round.sh" ) > "$rd_c/out" 2>&1
eq "an unchanged head is read from the kept answer" "$(printf 'checks\tsuccess\t1')|$(printf 'checks\tsuccess\t1')" "$(cat "$rd_c/first")|$(cat "$rd_c/second")"
eq "the second read asks with the ETag and is not counted against the hour" "1 2 1" "$(grep -c 'If-None-Match' "$rd_c/calls") $(wc -l < "$rd_c/calls" | tr -d ' ') $(grep -c 'queue$' "$rd_c/log")"
eq "a head no open change has any more is forgotten" "0" "$(ls "$rd_c/q/etags" | wc -l | tr -d ' ')"
rm -rf "$rd_c"
