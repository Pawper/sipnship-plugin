# A Hermes round on a hosted model that runs out of steps or money says what it finished and what is left: the files it changed, the agent's own
# last words marked as its word, the copy that stays for whoever takes the job next, and what it cost, worked out from the tokens Hermes reports
# and the provider's price. A hosted model with no known price says its cost is not known and keeps its limits on steps and time. The whole round
# runs on the installed Hermes against a stand-in server on this computer with a made-up key; nothing real is called and nothing is spent.
section 'a Hermes round that runs out says what it finished'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
os_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
os_dir=$(mktemp -d "${TMPDIR:-/tmp}/os-XXXXXX")

os_hermes=$(node -e "const p = require('$(os_m "$root/scripts/drive/hermes-round.js")').hermesPython().python; process.stdout.write(require('fs').existsSync(p) ? 'yes' : 'no')")
if [ "$os_hermes" = yes ]; then
  eq "the brief says how many steps there are and to write the change and its test early; a hosted round's cost is the tokens times the table's price and is said when it ends; a round out of steps names the files it changed and the agent's own last words and keeps its copy; a round at its money limit stops; a model with no price says so and keeps its other limits; a second round may start from the first's copy" \
    "the-brief-says-how-many-steps-and-to-write-early=ok the-brief-says-forty-by-default=ok the-price-table-holds-the-one-model-read-on-its-date=ok the-money-limit-is-a-dollar-for-a-hosted-round-only=ok a-cost-is-said-in-words-or-said-to-be-unknown=ok the-note-for-a-round-that-changed-files-says-why-which-files-and-where-the-work-is=ok the-note-never-holds-the-agents-own-words-or-a-full-path=ok the-note-for-a-round-that-changed-none-is-the-plain-one=ok a-file-name-with-a-backtick-or-a-line-end-is-left-out-of-the-note=ok a-round-out-of-steps-says-which-file-it-changed=ok and-the-agents-own-last-words-marked-as-its-word=ok and-the-work-so-far-stays-for-whoever-takes-it-next=ok the-cost-is-said-from-the-tokens-and-the-price=ok the-cost-is-the-tokens-times-the-table=ok a-round-that-changed-nothing-says-so=ok a-round-at-its-money-limit-stops-and-says-so=ok and-a-round-under-its-limit-is-not-stopped=ok a-model-with-no-price-says-its-cost-is-not-known=ok and-its-limit-on-steps-still-holds=ok a-second-round-starts-from-the-first-ones-copy=ok" \
    "$(node "$(os_m "$root/tests/hermes-out-of-steps-cases.js")" "$(os_m "$os_dir/real")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "NOT RUN: the hosted rounds against a stand-in, because Hermes is not installed on this computer; run this block on a computer with Hermes."
fi

eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
