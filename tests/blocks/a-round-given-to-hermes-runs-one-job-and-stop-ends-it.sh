# A saved choice of Hermes for a kind of work starts one Hermes agent for one issue (scripts/drive/hermes-round.js):
# file tools only, a step limit and a time limit, in a work copy, with the sign-in out of reach; the change is opened by
# SipNShip from the issue; a job that touched the project's own folder is set aside; Stop ends the work. The "Hermes"
# here is a stand-in program: no model runs and no real Hermes agent is started.
section 'a round given to a Hermes agent runs one job and Stop ends it'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
hr_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hr_dir=$(mktemp -d "${TMPDIR:-/tmp}/hr-XXXXXX")

eq "a job given to Hermes runs in a work copy with file tools only, limits and no sign-in, and the change is opened from the issue; a job that is not Hermes', or a closed issue, starts nothing; one that touched the project's folder is set aside; Stop ends Hermes and what it started" \
  "ran=ok args=ok folder=ok signin=ok title=ok words=ok time-by-where-the-model-runs=ok thinking-is-asked-for-on-the-job-only-when-the-round-asks=ok args-local=ok args-hosted=ok refused=ok escape=ok a-moved-commit-with-no-write-outside-the-copy-is-a-note=ok a-write-outside-the-copy-in-the-record-sets-the-job-aside=ok a-record-with-no-paths-keeps-the-strict-check=ok a-refused-write-is-not-a-write-outside-the-copy=ok failed=ok mismatch-sets-aside=ok network-sets-aside=ok no-name-is-ended-mid-turn-not-a-set-aside=ok a-provider-at-its-limit-is-named-with-the-time-it-gave=ok finished-is-opened-whatever-the-exit-code=ok unfinished-round-with-changed-git-settings-runs-no-git=ok an-ended-round-with-changed-git-settings-runs-no-git=ok an-unfinished-round-names-the-files-it-changed-once-git-is-trusted=ok the-agents-last-words-are-kept-beside-the-copy-never-in-it-or-in-what-is-kept=ok only-files-the-round-was-allowed-to-write-with-plain-names-are-shown=ok names-with-a-space-or-an-accent-come-out-right=ok stop=ok stop-none=ok" \
  "$(node "$(hr_m "$root/tests/hermes-round-cases.js")" "$(hr_m "$hr_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine: nothing in it was created,
# changed or removed while this block ran.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
