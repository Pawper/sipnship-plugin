section 'a red main has its failed jobs run again once, by the queue, before anything is held for it (#6022)'
# The choice: main's newest full check on its head, newest first: id, status, conclusion, attempt, event.
t=$(printf '\t')
mrc() { main_rerun_choice "$1" | tr -d '\r'; }
. "$root/templates/scripts/ci/queue/main-rerun.sh"
eq "a check that failed on its first attempt is run again" "rerun 9" "$(mrc "9${t}completed${t}failure${t}1${t}schedule")"
eq "a try that is running is waited for" "wait 9" "$(mrc "9${t}in_progress${t}${t}2${t}schedule")"
eq "a second failure is a red main, with nothing more started" "red 9" "$(mrc "9${t}completed${t}failure${t}2${t}schedule")"
eq "a pass on the second attempt says it was the machine" "passed 9" "$(mrc "9${t}completed${t}success${t}2${t}schedule")"
eq "a pass the first time says nothing" "" "$(mrc "9${t}completed${t}success${t}1${t}schedule")"
eq "a change's run or a push run is not main's full check" "" "$(mrc "9${t}completed${t}failure${t}1${t}push")"
eq "a cancelled run passes to the one before it" "rerun 8" "$(mrc "9${t}completed${t}cancelled${t}1${t}schedule
8${t}completed${t}failure${t}1${t}workflow_dispatch")"
eq "the words say what failed and what came of it" "main's check failed in tests (web); the queue ran it again once and it failed again, so main is red." "$(main_rerun_say 'red 9' 'tests (web)')"

# A stand-in drain: gh answers from files, and every write is counted.
m_d=$(mktemp -d); mkdir -p "$m_d/bin" "$m_d/q"
cat > "$m_d/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*rerun-failed-jobs*) echo "$*" >> "$M_D/posts" ;;
  *commits/main*) echo aaa1111222233334444 ;;
  *workflows/*runs*) cat "$M_D/runs" ;;
  *actions/runs/*/jobs*) case "$*" in *runs/7/jobs*dispatched*) echo 1 ;; *dispatched*) echo 0 ;; *) echo "tests (web)" ;; esac ;;
esac
exit 0
GH
chmod +x "$m_d/bin/gh"
m_drain() ( PATH="$m_d/bin:$PATH"; M_D=$m_d; export M_D; flaky_dir=$m_d/q; base=main; round=3; say() { echo "$*" >> "$m_d/said"; }; gh_write() { gh "$@"; }
  . "$root/templates/scripts/ci/queue/main-rerun.sh"; drain_main_rerun; printf '%s' "${main_rerun_waiting:-no}" )
: > "$m_d/posts"; : > "$m_d/said"
printf '9\tcompleted\tfailure\t1\tschedule\n' > "$m_d/runs"
eq "a main failed and not yet run again starts one run again and holds nothing for it" "yes 1" "$(m_drain) $(grep -c . "$m_d/posts")"
eq "...and says so in the log" "1" "$(grep -c "failed in tests (web); the queue ran it again once" "$m_d/said")"
printf '9\tin_progress\t\t2\tschedule\n' > "$m_d/runs"
eq "while the second try runs, the queue waits and starts nothing more" "yes 1" "$(m_drain) $(grep -c . "$m_d/posts")"
printf '9\tcompleted\tfailure\t2\tschedule\n' > "$m_d/runs"
eq "the same check failed on its second attempt holds as before and starts nothing" "no 1" "$(m_drain) $(grep -c . "$m_d/posts")"
eq "...and the picture says how it ended" "main's check failed in tests (web); the queue ran it again once and it failed again, so main is red." "$(flaky_dir=$m_d/q; main_rerun_card aaa1111)"
eq "...but only for the head it was about" "" "$(flaky_dir=$m_d/q; main_rerun_card bbb2222)"
printf '9\tcompleted\tsuccess\t2\tschedule\n' > "$m_d/runs"
eq "a pass on the second try is said, and nothing is held" "no 1" "$(m_drain) $(grep -c . "$m_d/posts")"
eq "...in the picture too" "main's check failed in tests (web); the queue ran it again once and it passed." "$(flaky_dir=$m_d/q; main_rerun_card aaa1111)"
: > "$m_d/posts"; : > "$m_d/said"; rm -f "$m_d/q/main-rerun"
printf '7\tcompleted\tsuccess\t1\tworkflow_dispatch\n9\tcompleted\tfailure\t1\tschedule\n' > "$m_d/runs"
eq "a newer passing check of a change does not hide main's failed check, whose failed jobs are run again once" "yes 1" "$(m_drain) $(grep -c . "$m_d/posts")"
rm -rf "$m_d"
