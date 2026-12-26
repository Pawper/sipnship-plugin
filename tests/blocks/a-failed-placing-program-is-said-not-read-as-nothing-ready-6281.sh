section 'a placing program that fails is said, never read as nothing ready (#6281)'
. "$root/scripts/drive/plan-read-lib.sh"; . "$root/scripts/drive/plan-ready-lib.sh"
pf_dir=$(mktemp -d)
: > "$pf_dir/placed"; printf 'awk: line 42: regular expression compile failed\r\n' > "$pf_dir/err"
pf_out=$(plan_ready_failed 2 "$pf_dir/err" "$pf_dir/placed" 2>"$pf_dir/said")
eq "a program that failed says the ready issues were not placed, and why" "yes" "$(printf '%s\n' "$pf_out" | grep -q '^stop: the ready issues could not be placed this look (awk failed: awk: line 42: regular expression compile failed )' && echo yes)"
eq "it names the program's code and awk on the plan's error stream" "yes" "$(grep -q '^plan: the program that places the ready issues failed (code 2, awk: ' "$pf_dir/said" && echo yes)"
eq "words on the error stream with nothing placed is a failure too" "yes" "$(plan_ready_failed 0 "$pf_dir/err" "$pf_dir/placed" 2>/dev/null | grep -q '^stop: ' && echo yes)"
printf 'G\t12\tWater the beds\tsrc/beds/water.ts\n' > "$pf_dir/placed"
eq "a program that placed issues and said a warning is not a failure" "" "$(plan_ready_failed 0 "$pf_dir/err" "$pf_dir/placed" 2>/dev/null)"
: > "$pf_dir/err"; : > "$pf_dir/placed"
eq "a clean program that placed nothing is a board with nothing ready, said by nothing" "" "$(plan_ready_failed 0 "$pf_dir/err" "$pf_dir/placed" 2>/dev/null)"
