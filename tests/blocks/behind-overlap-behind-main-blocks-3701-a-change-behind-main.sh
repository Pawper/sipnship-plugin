section 'behind_overlap, behind_main_blocks (#3701: a change behind main in files it touches is brought up to date and checked again before it joins a batch)'
bm_rules=$(printf '!rerun-free specs\nspecs specs/*\n')
eq "a file both the change and main changed counts; a spec and a file only one changed do not" "scripts/a.sh" "$(. "$root/templates/scripts/ci/queue/behind.sh"; . "$root/templates/scripts/ci/lib.sh"; behind_overlap "$(printf 'scripts/a.sh\nscripts/b.sh\nspecs/x.md')" "$(printf 'scripts/a.sh\nscripts/c.sh\nspecs/x.md')" "$bm_rules" specs)"
bm_run() { ( set -e; base=main; rules=$bm_rules; flaky_dir=$(mktemp -d); gh_err=$flaky_dir/e; QUEUE_HALVING=$1; QUEUE_BEHIND_CHECK=${2-on}
    . "$root/templates/scripts/ci/lib.sh"; . "$root/templates/scripts/ci/queue/choose.sh"; . "$root/templates/scripts/ci/queue/behind.sh"
    gitb() { case "$*" in *merge-base*) echo old ;; *rev-parse*) echo new ;; *"old refs/queue"*) echo scripts/a.sh ;; *) echo scripts/a.sh ;; esac; }
    pr_field() { echo h; }; gh_write() { echo "update $*" >> "$flaky_dir/w"; }
    out=$(behind_main_blocks 5 .); printf '%s|%s' "${out%%:*}" "$(cat "$flaky_dir/w" 2>/dev/null | cut -c1-30)" ); }
eq "a stale change is brought up to date by one REST call and held back with the reason" "being checked against main|update api -X PUT repos/{owner" "$(bm_run "")"
eq "a halving's fixed halves are never refreshed, and the rule does nothing unless a project turns it on (#3821)" "| |" "$(bm_run yes) $(bm_run "" "")"

