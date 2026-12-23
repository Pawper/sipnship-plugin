section 'a red batch costs what is said, and with proving once off every landing rule is as before (#4320)'
# Maya's rooftop-garden app: a batch of eight changes goes red; finding the one change that broke the watering timer.
. "$root/templates/scripts/ci/lib.sh"; . "$root/templates/scripts/ci/gate-lib.sh"; . "$root/templates/scripts/ci/queue/rules-batch.sh"
# Walk the halving with the real functions: the batch's own run is run one; each half run after it is one more.
rb_runs() { # N CULPRIT: how many halving runs find member CULPRIT of members 1..N
  rb_culprit=$2; rb_m=$(seq -s ' ' 1 "$1"); rb_n=0
  while :; do
    set -- $rb_m; [ $# -gt 1 ] || { echo "$rb_n"; return; }
    rb_h=$(batch_halves "$@"); rb_a=$(printf '%s\n' "$rb_h" | sed -n 1p); rb_b=$(printf '%s\n' "$rb_h" | sed -n 2p)
    rb_n=$((rb_n + 1)); case " $rb_a " in *" $rb_culprit "*) rb_r=red ;; *) rb_r=green ;; esac
    rb_next=$(halving_next "$rb_r" "$rb_a" "$rb_b")
    case "$rb_next" in culprit*) echo "$rb_n"; return ;; esac
    rb_m=${rb_next#* }
  done
}
rb_max=0; rb_ok=yes
for rb_k in 1 2 3 4 5 6 7 8; do
  rb_c=$(rb_runs 8 "$rb_k"); [ "$rb_c" -le 3 ] || rb_ok=no; [ "$rb_c" -le "$rb_max" ] || rb_max=$rb_c
done
eq "finding one culprit among eight takes three halving runs at most, wherever it is" "3 yes" "$rb_max $rb_ok"
rb_one=$((1 + rb_max + 1)); rb_two=$((rb_one + 3))
eq "the figures add up: five runs for one culprit, eight with a second in the rest, at ten minutes a run" "50 80" "$((rb_one * 10)) $((rb_two * 10))"
eq "the manual says those figures" "1" "$(grep -c 'five runs, 50 minutes, for one culprit, and eight runs, 80 minutes' "$root/templates/scripts/ci/QUEUE.md")"
# With the switch off (no "!prove-once" line) every rule reads as it did before it was built.
rb_off='!own-run docs'; rb_on=$(printf '!own-run\n!prove-once\n')
eq "the switch reads off without its line and on with it" "no yes" "$(prove_once_on "$rb_off") $(prove_once_on "$rb_on")"
eq "off: a change to CI itself gets a full run of its own, as before; on, it does not" "yes no" "$(full_run_decide issue-1 '' 'ci' "$rb_off" 'Water the beds') $(full_run_decide issue-1 '' 'ci' "$rb_on" 'Water the beds')"
eq "off: a batch head is a full run, a held change only its rule checks, as before" "yes no" "$(full_run_decide batch-2026-12-10-150000 '' 'web' "$rb_off" '<!-- merge-queue:batch -->') $(full_run_decide issue-1 'queue:hold' 'web' "$rb_off" 'Water the beds')"
eq "off: the class named on the own-run line runs its tests on its own pull request, as before" "yes no" "$(own_run_decide 'docs' "$rb_off") $(own_run_decide 'web' "$rb_off")"
unset -f rb_runs
