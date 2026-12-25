section 'hotspots: size limits, overlaps and job time'
. "$root/templates/scripts/ci/hotspots-lib.sh"
hot='# Maya rooftop-garden app
exempt */test/* *.test.* *.generated.*
limit 100 src/bigscreens/*.ts
limit 40 *.ts
limit 30 *.css
shrink src/garden-beds.ts
warn-at 80
job default 3
job checks 5'
eq "a source file takes the default limit" "40" "$(hotspot_limit src/watering.ts "$hot")"
eq "a per-path line above the defaults wins" "100" "$(hotspot_limit src/bigscreens/beds.ts "$hot")"
eq "a stylesheet has its own limit" "30" "$(hotspot_limit src/beds.css "$hot")"
eq "a test file is not measured" "" "$(hotspot_limit src/test/watering.ts "$hot")"
eq "a markdown file is not measured" "" "$(hotspot_limit docs/beds.md "$hot")"
eq "a file under its limit says nothing" "" "$(hotspot_verdict src/watering.ts "$hot" 10 20)"
eq "a file over its limit that grows fails" "fail" "$(hotspot_verdict src/watering.ts "$hot" 45 50 | cut -f1)"
eq "the failure says split before you add" "1" "$(hotspot_verdict src/watering.ts "$hot" 45 50 | grep -c 'Split before you add')"
eq "a new file over the limit fails" "fail" "$(hotspot_verdict src/new-beds.ts "$hot" 0 60 | cut -f1)"
eq "a file over its limit that shrinks passes (and is told to be listed)" "warn" "$(hotspot_verdict src/watering.ts "$hot" 60 50 | cut -f1)"
eq "a listed file may shrink without a word" "" "$(hotspot_verdict src/garden-beds.ts "$hot" 90 80)"
eq "a listed file may stay as it is" "" "$(hotspot_verdict src/garden-beds.ts "$hot" 90 90)"
eq "a listed file may not grow" "fail" "$(hotspot_verdict src/garden-beds.ts "$hot" 90 91 | cut -f1)"
eq "a listed file back under its limit is told to leave the list" "1" "$(hotspot_verdict src/garden-beds.ts "$hot" 90 30 | grep -c 'Take it off the shrink-only list')"
eq "80 percent of the limit warns" "warn" "$(hotspot_verdict src/watering.ts "$hot" 30 32 | cut -f1)"
eq "79 percent of the limit does not" "" "$(hotspot_verdict src/watering.ts "$hot" 30 31)"
eq "the limit itself is not over" "warn" "$(hotspot_verdict src/watering.ts "$hot" 40 40 | cut -f1)"
eq "an overlap is named in the row's words" "Overlaps #348 and #362 in garden-beds.ts" "$(hotspot_overlap_say src/garden-beds.ts '348 362')"
eq "three overlaps are joined with commas" "#1, #2 and #3" "$(hotspot_join '1 2 3')"
others="$(printf '348\tsrc/garden-beds.ts\n362\tsrc/garden-beds.ts\n362\tsrc/watering.ts\n370\tsrc/beds.css\n348\tsrc/garden-beds.ts')"
mine="$(printf 'src/garden-beds.ts\nsrc/watering.ts\nsrc/compost.ts')"
eq "a file two other pull requests edit is named with both" "src/garden-beds.ts	348 362" "$(hotspot_overlap_rows "$mine" "$others" 2)"
eq "the queue's threshold of one names every shared file" "src/garden-beds.ts	348 362
src/watering.ts	362" "$(hotspot_overlap_rows "$mine" "$others" 1)"
eq "no other pull request means no overlap" "" "$(hotspot_overlap_rows "$mine" '' 1)"
eq "the scan names a file over its limit and one near it" "over	src/watering.ts
near	src/compost.ts" "$(hotspot_scan "$hot" "$(printf '50\tsrc/watering.ts\n33\tsrc/compost.ts\n20\tsrc/small.ts\n500\tsrc/test/big.ts\n900\tdocs/x.md')")"
eq "a job takes its own limit, else the default, else three" "5 3 3" "$(hotspot_job_limit checks "$hot") $(hotspot_job_limit app "$hot") $(hotspot_job_limit app '')"
tm="$(printf 'checks\t100\t420\t0\t1\nchecks\t200\t480\t0\t1\napp\t100\t170\t0\t1\ntests\t100\t400\t0\t0\n')"
eq "a job's usual time is its average" "checks	450
app	170
tests	400" "$(hotspot_job_averages "$tm")"
eq "a job over its limit is named: long, split it" "checks takes about 8 minutes (limit 5): long, split it
tests takes about 7 minutes (limit 3): long, split it" "$(hotspot_jobs_over "$(hotspot_job_averages "$tm")" "$hot")"
eq "the brief line names over, near, busy and long" "Hotspots: Over the size limit (may shrink, not grow): src/watering.ts. Near it, split before the next change: src/compost.ts. Edited by several open pull requests: src/garden-beds.ts (3 open pull requests). CI jobs over their time limit: tests takes about 7 minutes (limit 3): long, split it." "$(hotspot_brief_line 'src/watering.ts' 'src/compost.ts' "$(printf 'src/garden-beds.ts\t3')" 'tests takes about 7 minutes (limit 3): long, split it')"
eq "the brief line is silent when nothing is flagged" "" "$(hotspot_brief_line '' '' '' '')"
eq "many files over the limit are counted, the biggest named" "Hotspots: Over the size limit (may shrink, not grow): 4 files, the biggest a.ts, b.ts, c.ts." "$(hotspot_brief_line 'a.ts
b.ts
c.ts
d.ts' '' '' '')"

# The check on a real change, in a small repository of Maya's rooftop-garden app.
hk=$(mktemp -d)
(
  cd "$hk" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p scripts/ci src
  cp "$root/templates/scripts/ci/hotspots-lib.sh" "$root/templates/scripts/ci/hotspots-check.sh" "$root/templates/scripts/ci/hotspots-check.mjs" "$root/templates/scripts/ci/hotspots-check-shell.sh" scripts/ci/
  printf 'limit 40 *.ts\nshrink src/garden-beds.ts\nwarn-at 80\n' > scripts/ci/hotspots.txt
  seq 1 60 | sed 's/^/const bed = /' > src/garden-beds.ts
  seq 1 10 | sed 's/^/const water = /' > src/watering.ts
  git add -A && git commit -q -m base
  git branch base
  seq 1 70 | sed 's/^/const bed = /' > src/garden-beds.ts
  git add -A && git commit -q -m grow
  git branch grow
  git checkout -q base && git checkout -q -b shrink
  seq 1 50 | sed 's/^/const bed = /' > src/garden-beds.ts
  seq 1 45 | sed 's/^/const water = /' > src/watering.ts
  git add -A && git commit -q -m shrink-one-grow-other
  git checkout -q base && git checkout -q -b fine
  seq 1 33 | sed 's/^/const water = /' > src/watering.ts
  printf 'a\tb\n' > /dev/null
  git add -A && git commit -q -m near
) >/dev/null 2>&1
hc() { (cd "$hk" && HOTSPOTS_OTHERS="$3" sh scripts/ci/hotspots-check.sh "$1" "$2" 2>&1; echo "rc=$?"); }
eq "a listed file that grows fails the check" "1" "$(hc base grow | grep -c 'rc=1')"
eq "and says split before you add" "1" "$(hc base grow | grep -c 'src/garden-beds.ts has 70 lines, over the limit of 40.*Split before you add')"
eq "a change that adds a new file over the limit fails" "1" "$(hc base shrink | grep -c 'src/watering.ts has 45 lines')"
eq "a listed file that shrinks passes by itself" "rc=0" "$(cd "$hk" && git checkout -q base && git checkout -q -b onlyshrink && seq 1 50 | sed 's/^/const bed = /' > src/garden-beds.ts && git add -A && git commit -q -m s && sh scripts/ci/hotspots-check.sh base onlyshrink >/dev/null 2>&1; echo "rc=$?")"
eq "a file at 80 percent passes with a warning" "1 1" "$(hc base fine | grep -c 'rc=0') $(hc base fine | grep -c '::warning::src/watering.ts has 33 of its 40 lines')"
printf '348\tsrc/watering.ts\n362\tsrc/watering.ts\n' > "$hk/others.tsv"
eq "an overlap with two other pull requests warns and names them" "1" "$(hc base fine "$hk/others.tsv" | grep -c '::warning::Overlaps #348 and #362 in watering.ts')"
eq "no hotspots file means the check passes" "1" "$(cd "$hk" && mv scripts/ci/hotspots.txt scripts/ci/hotspots.off && sh scripts/ci/hotspots-check.sh base grow 2>&1 | grep -c 'passed (no hotspots.txt)'; mv scripts/ci/hotspots.off scripts/ci/hotspots.txt)"

# The same check in Node: each case above, run through the shell it replaced and through the
# Node program on the same repository, gives the same words and the same exit.
if command -v node >/dev/null 2>&1; then
  hn_n=0; hn_same=0
  for hn_case in "base grow" "base shrink" "base fine" "base fine $hk/others.tsv" "base onlyshrink" "base nosuchhead"; do
    set -- $hn_case
    hn_a=$(cd "$hk" && HOTSPOTS_OTHERS="${3:-}" node scripts/ci/hotspots-check.mjs "$1" "$2" 2>&1); hn_a="$hn_a rc=$?"
    hn_b=$(cd "$hk" && HOTSPOTS_OTHERS="${3:-}" sh scripts/ci/hotspots-check-shell.sh "$1" "$2" 2>&1); hn_b="$hn_b rc=$?"
    hn_a=$(printf '%s\n' "$hn_a" | grep -v "^fatal:\|^Use '--'\|^'git <command>"); hn_b=$(printf '%s\n' "$hn_b" | grep -v "^fatal:\|^Use '--'\|^'git <command>")
    hn_n=$((hn_n + 1))
    if [ "$hn_a" = "$hn_b" ]; then hn_same=$((hn_same + 1)); else printf 'differs on %s:\n  node:  %s\n  shell: %s\n' "$hn_case" "$hn_a" "$hn_b"; fi
  done
  eq "each of the hotspots check's cases gives the same words and exit as the shell" "$hn_n" "$hn_same"
  eq "the pure parts answer alike: limits, verdicts, join, overlaps" "same" "$(node "$root/tests/hotspots-node-compare.mjs" "$root" 2>&1 | head -n 3)"
  hn_missing=$(cd "$hk" && HOTSPOTS_OTHERS="$hk/nosuch.tsv" node scripts/ci/hotspots-check.mjs base fine 2>&1; echo "rc=$?")
  eq "a list of other changes that cannot be read is no overlaps, never a crash" "1 0" "$(printf '%s\n' "$hn_missing" | grep -c 'rc=0') $(printf '%s\n' "$hn_missing" | grep -c Overlaps)"
  cp "$hk/scripts/ci/hotspots.txt" "$hk/hotspots.keep"
  printf 'limit 40 *.ts\nlimit 10 src/[z-a]*.md\nshrink src/garden-beds.ts\nwarn-at 80\n' > "$hk/scripts/ci/hotspots.txt"
  hn_bad=$(cd "$hk" && node scripts/ci/hotspots-check.mjs base fine 2>&1; echo "rc=$?")
  eq "a malformed pattern is named by its line and the rest of the file still applies" "1 1 1" "$(printf '%s\n' "$hn_bad" | grep -c '::warning::Line 2 of scripts/ci/hotspots.txt has a pattern that is not well formed') $(printf '%s\n' "$hn_bad" | grep -c '::warning::src/watering.ts has 33 of its 40 lines') $(printf '%s\n' "$hn_bad" | grep -c 'rc=0')"
  cp "$hk/hotspots.keep" "$hk/scripts/ci/hotspots.txt"
  (cd "$hk" && git checkout -q base && git checkout -q -b uni && printf 'const a = 1\n' > "src/bëd.ts" && git add -A && git commit -q -m uni) >/dev/null 2>&1
  eq "a file name outside plain ASCII is measured and the notes say so" "1" "$(cd "$hk" && node scripts/ci/hotspots-check.mjs base uni 2>&1 | grep -c 'outside plain ASCII')"
else
  printf 'skip  node is not installed, so the node hotspots check did not run\n'
fi

# The queue says an overlap in the row's words.
here_before=$here; here="$root/templates/scripts/ci"
. "$root/templates/scripts/ci/queue/overlaps.sh"
queue_open_files() { printf '14\tsrc/watering.ts\n15\tsrc/watering.ts\n12\tsrc/watering.ts\n12\tsrc/beds.css\n'; }
eq "the queue names the pull requests a picked one overlaps" "  #12 Overlaps #14 and #15 in watering.ts" "$(queue_overlap_lines 12)"
eq "a picked pull request alone on its files says nothing" "" "$(queue_overlap_lines 99)"
eq "a file four open pull requests edit is named, three is not" "  4 open pull requests edit garden-beds.ts" "$(queue_busy_lines "$(printf '1\tsrc/garden-beds.ts\n2\tsrc/garden-beds.ts\n3\tsrc/garden-beds.ts\n4\tsrc/garden-beds.ts\n1\tsrc/watering.ts\n2\tsrc/watering.ts\n3\tsrc/watering.ts\n')")"
eq "the most edited file comes first" "  5 open pull requests edit a.ts
  4 open pull requests edit b.ts" "$(queue_busy_lines "$(for n in 1 2 3 4; do printf '%s\tsrc/b.ts\n' $n; done; for n in 1 2 3 4 5; do printf '%s\tsrc/a.ts\n' $n; done)")"
say() { printf '%s\n' "$1"; }
eq "the drain's round line keeps its words and adds the overlaps" "round 3: 1 green pull request(s): 12
  #12 Overlaps #14 and #15 in watering.ts" "$(say_round_pick 3 1 12 | grep -v 'reading the other open')"
eq "the round line adds what reading the board cost, with processes only where they can be counted" "1" "$(say_round_pick 3 1 12 | grep -cE '^  reading the other open pull requests took ([0-9]+ processes in )?[0-9]+ seconds$')"
# A drain's reading of the board stays cheap. On a machine where a process
# start is slow every start is paid by every check beside it, so a fixture
# board of ten open pull requests, read with every outside tool counted,
# may start only so many for each pull request: a count, never a time.
rb_dir=$SUITE_TMP_ROOT/reading-board; mkdir -p "$rb_dir/bin"
for rb_t in awk tr cat find date sed grep cut head mktemp rm mv stat sort basename wc; do
  rb_real=$(command -v "$rb_t") || continue
  printf '#!/bin/sh\necho %s >> "%s/count"\nexec "%s" "$@"\n' "$rb_t" "$rb_dir" "$rb_real" > "$rb_dir/bin/$rb_t"; chmod +x "$rb_dir/bin/$rb_t"
done
rb_read() { # PASS: the outside starts and the gh calls of one reading of ten pull requests
  ( flaky_dir=$rb_dir; gh_err=/dev/null; base=main; tab=$(printf '\t'); here="$root/templates/scripts/ci"
    . "$root/templates/scripts/ci/queue/overlaps.sh"
    gh() { echo x >> "$rb_dir/calls"
      case "$2" in
        *"pulls?state=open"*) rb_n=1; while [ "$rb_n" -le 10 ]; do printf '%s\tsha%s\n' "$rb_n" "$rb_n"; rb_n=$((rb_n + 1)); done ;;
        *"/files"*) rb_n=${2#*pulls/}; rb_n=${rb_n%%/*}; printf '%s\tsha%s\tsrc/a%s.ts\n%s\tsha%s\tsrc/shared.ts\n' "$rb_n" "$rb_n" "$rb_n" "$rb_n" "$rb_n" ;;
      esac; }
    : > "$rb_dir/count"; : > "$rb_dir/calls"
    PATH="$rb_dir/bin:$PATH"
    rb_out=$(queue_overlap_lines "1 2 3 4 5 6 7 8 9 10")
    printf '%s starts, %s calls, %s overlap lines\n' "$(wc -l < "$rb_dir/count" | tr -d ' ')" "$(wc -l < "$rb_dir/calls" | tr -d ' ')" "$(printf '%s\n' "$rb_out" | grep -c Overlaps)" )
}
rm -f "$rb_dir/pr-files.tsv"
rb_cold=$(rb_read); rb_warm=$(rb_read)
eq "a cold reading of ten pull requests asks once for the list and once for each one's files" "10 overlap lines, 11 calls" "$(printf '%s' "$rb_cold" | sed 's/.* \([0-9]*\) calls, \([0-9]*\) overlap lines/\2 overlap lines, \1 calls/')"
eq "a second reading asks only for the list, since no head moved" "1" "$(printf '%s' "$rb_warm" | sed 's/.*starts, \([0-9]*\) calls.*/\1/')"
eq "a cold reading starts at most four outside tools for each pull request" "yes" "$(printf '%s' "$rb_cold" | awk '{ print ($1 <= 40) ? "yes" : "no: " $1 }')"
eq "a warm reading starts at most three outside tools for each pull request" "yes" "$(printf '%s' "$rb_warm" | awk '{ print ($1 <= 30) ? "yes" : "no: " $1 }')"
rb_pr() { # the starts of a held check and of a field read on one cached pull request
  ( flaky_dir=$rb_dir; gh_err=/dev/null; base=main; tab=$(printf '\t'); here="$root/templates/scripts/ci"
    . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/rules-serial.sh"; . "$root/templates/scripts/ci/queue/choose.sh"
    settle_held() { :; }
    gh() { echo x >> "$rb_dir/calls"; printf 'queue:hold\nstate:ready\036Closes #9\n'; }
    printf 'garden\tsha9\tWatering\tfalse\tclean\tmain\topen\n' > "$rb_dir/pr-9.tsv"
    : > "$rb_dir/count"; : > "$rb_dir/calls"
    PATH="$rb_dir/bin:$PATH"
    rb_why=$(pr_held 9); rb_sha=$(pr_field 9 2)
    printf '%s|%s|%s starts|%s calls\n' "$rb_why" "$rb_sha" "$(wc -l < "$rb_dir/count" | tr -d ' ')" "$(wc -l < "$rb_dir/calls" | tr -d ' ')" )
}
eq "a held check is one call, reads the label, and a cached field costs a few starts" "held by its label|sha9|yes|1 calls" "$(rb_pr | awk -F'|' '{ n = $3 + 0; print $1 "|" $2 "|" ((n <= 10) ? "yes" : "no: " n) "|" $4 }')"
eq "the CI template runs the check on pull requests" "1" "$(grep -c 'hotspots-check.sh' "$root/templates/.github/workflows/ci.yml")"
eq "the plugin's default list ships and holds no shrink line" "0" "$(grep -c '^shrink ' "$root/templates/scripts/ci/hotspots.txt")"
here=$here_before

