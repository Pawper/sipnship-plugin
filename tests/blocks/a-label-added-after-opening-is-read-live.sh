section 'a label added after opening is read live'
# live_labels in scripts/ci/labels-lib.sh (#4491): classify reads a pull request's
# labels from GitHub when it runs, so a "ci:full" put on seconds after opening,
# or before a re-run, is seen; the event's labels stand only when the read fails.
# Maya's rooftop-garden app.
ll_dir=$(mktemp -d "$root/../.scratch/ll.XXXXXX")
mkdir -p "$ll_dir/bin"
# gh: LL_LIVE is what the pull request has now, one a line; LL_FAIL=1 refuses.
cat > "$ll_dir/bin/gh" <<'LLGHEOF'
#!/bin/sh
[ "${LL_FAIL:-}" != 1 ] || { echo "gh: HTTP 502" >&2; exit 1; }
printf '%s' "${LL_LIVE:-}"
LLGHEOF
chmod +x "$ll_dir/bin/gh"
ll_live() { PATH="$ll_dir/bin:$PATH" GITHUB_REPOSITORY=maya/rooftop-garden LL_LIVE="$1" LL_FAIL="$2" live_labels "$3" "$4"; }
. "$root/templates/scripts/ci/gate-lib.sh"; . "$root/templates/scripts/ci/labels-lib.sh"

eq "a label added after the run started is seen" "ci:full,state:ready" "$(ll_live 'ci:full
state:ready' 0 12 'state:ready')"
eq "and it makes the run a full one" "yes" "$(full_run_decide pr-water-beds "$(ll_live 'ci:full' 0 12 '')" 'docs' '')"
eq "a Windows gh that ends each line with a carriage return still gives labels that match" "yes" "$(full_run_decide pr-water-beds "$(ll_live "$(printf 'queue:paused\r\nci:full\r\n')" 0 12 '')" 'docs' '')"
eq "a label taken off since the event is gone" "" "$(ll_live '' 0 12 'ci:full')"
eq "a refused read falls back to the event's labels" "queue:hold,ci:full" "$(ll_live '' 1 12 'queue:hold,ci:full')"
eq "no pull request number keeps the event's labels" "state:ready" "$(ll_live 'ci:full' 0 '' 'state:ready')"
eq "the repository copy and the shipped copy are the same" "" "$(diff "$root/../scripts/ci/labels-lib.sh" "$root/templates/scripts/ci/labels-lib.sh")"
eq "the classify job and the type-check both read live" "1 1 1" "$(grep -c 'live_labels' "$root/../.github/workflows/ci.yml") $(grep -c 'live_labels' "$root/templates/.github/workflows/ci.yml") $(grep -c 'live_labels' "$root/../scripts/ci/pkg-typecheck.sh")"
rm -rf "$ll_dir"
