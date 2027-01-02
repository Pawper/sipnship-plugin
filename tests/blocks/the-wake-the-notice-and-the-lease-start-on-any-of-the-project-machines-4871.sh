section 'the wake, the notice and the lease start on any of the project machines, with one step for Windows and one for the rest (#4871)'
# The three small queue jobs only read GitHub and start a drain, so they take whichever of the project's build machines is free
# instead of waiting for a Windows one. Where each would run is worked out from its own runs-on line, the way GitHub reads it
# (tests/runs-on-eval.js); the steps come in pairs (tests/step-twins.js); the two scripts they call end quietly when GitHub
# refuses them. The first runs of a Linux machine on GitHub itself are the part no test shows (see the pull request).
am_w="$root/../.github/workflows"; am_t="$root/templates/.github/workflows"
am_ev() { node "$root/tests/runs-on-eval.js" "$@"; }
am_pairs() { node "$root/tests/step-twins.js" "$@" | tr '\t\n' ': ' | sed 's/ $//'; }
am_dir=$(mktemp -d "$root/../.scratch/am.XXXXXX")

# A self-hosted project asks for any of its machines; a hosted one keeps its own line.
am_hosted=$( . "$root/scripts/sync/sync-lib.sh"
  for am_f in queue-wake.yml line-lease.yml; do filled_text "$(cat "$am_t/$am_f")" '[ubuntu-latest]' "'bash {0}'" > "$am_dir/hosted-$am_f"; done )
for am_j in "queue-wake.yml wake" "queue-wake.yml notice" "queue-wake.yml unstick" "line-lease.yml lease"; do
  am_f=${am_j% *}; am_n=${am_j#* }
  eq "$am_n: a project of its own machines asks for any of them, whatever CI_KEEP_RUNNER and QUEUE_RUNS_ON say" '["self-hosted"] ["self-hosted"] ["self-hosted"]' "$(for am_v in CI_KEEP_RUNNER=on CI_KEEP_RUNNER=never QUEUE_RUNS_ON=windows; do am_ev "$am_w/$am_f" "$am_n" runs-on x "$am_v"; done | tr '\n' ' ' | sed 's/ $//')"
  eq "$am_n: a project on hosted machines keeps its own" '["ubuntu-latest"]' "$(am_ev "$am_dir/hosted-$am_f" "$am_n" runs-on x)"
  eq "$am_n: the template says the same in the project's own words, so the sync fills it" "yes" "$(grep -c "fromJSON('RUNS_ON_JSON')" "$am_t/$am_f" | awk '{ print ($1 >= 1) ? "yes" : "no" }')"
done

# The two runners kept for the drive and the sign-off carry no self-hosted label, so a job asking for it never lands on them.
am_runners=$(printf '%s\n' 'drive pr,drive' 'signoff signoff' 'windows self-hosted,Windows,X64,kept' 'windows-2 self-hosted,Windows,X64,pr' 'linux self-hosted,X64,pr,Linux,linux-build')
am_hit=$(printf '%s\n' "$am_runners" | awk '{ n = split($2, l, ","); for (i = 1; i <= n; i++) if (tolower(l[i]) == "self-hosted") { printf "%s ", $1; break } }')
eq "a job asking for self-hosted matches the project's Windows and Linux machines, never the drive's or the sign-off's" "windows windows-2 linux " "$am_hit"

# Every step is a pair: for Windows exactly as it was, for the rest plain bash that cannot turn the run red.
for am_j in "queue-wake.yml wake" "queue-wake.yml notice" "queue-wake.yml unstick" "line-lease.yml lease"; do
  am_f=${am_j% *}; am_n=${am_j#* }
  eq "$am_n: each of its steps comes as a pair, one for Windows with nothing added but the choice, one for the rest that ends green" "pair" "$(am_pairs "$am_w/$am_f" "$am_n" | sed 's/^[^:]*://')"
  eq "$am_n: the same in the template" "pair" "$(am_pairs "$am_t/$am_f" "$am_n" | sed 's/^[^:]*://')"
done
eq "the checkout of the notice, of the timer and of the lease cannot turn the run red on a machine that is not Windows, and is unchanged on Windows" "3 0" "$(grep -c "continue-on-error: \${{ runner.os != 'Windows' }}" "$am_w/queue-wake.yml" "$am_w/line-lease.yml" | awk -F: '{ s += $2 } END { print s }') $(grep -c "continue-on-error: false" "$am_w/queue-wake.yml" "$am_w/line-lease.yml" | awk -F: '{ s += $2 } END { print s }')"

# What each job does when a step finds GitHub unwilling: the wake and the lease end quietly (exit 0), so a missed look is the ten
# minutes' schedule's to cover and never a red run. A stand-in gh refuses every call.
mkdir -p "$am_dir/bin"; printf '#!/bin/sh\necho "HTTP 403: refused" >&2\nexit 1\n' > "$am_dir/bin/gh"; chmod +x "$am_dir/bin/gh"
eq "the wake ends quietly when GitHub refuses it, in each of its modes" "0 0 0" "$(for am_m in now notice unstick; do PATH="$am_dir/bin:$PATH" GH_REPO=o/r GH_TOKEN=x sh "$root/../scripts/ci/queue/wake.sh" $am_m >/dev/null 2>&1; printf '%s ' $?; done | sed 's/ $//')"
eq "the lease ends quietly when GitHub refuses it" "0" "$(PATH="$am_dir/bin:$PATH" GH_REPO=o/r GH_TOKEN=x CI_LINE_SNAPSHOT=on CI_LINE_UNTIL_SNAPSHOT=2000-01-01T00:00:00Z sh "$root/../scripts/ci/queue/line-lease.sh" >/dev/null 2>&1; echo $?)"

rm -rf "$am_dir"
unset am_w am_t am_hosted am_dir am_j am_f am_n am_v am_runners am_hit am_m
unset -f am_ev am_pairs
