# A Hermes round's agent runs in a process SipNShip starts, never in a gateway: the runner (scripts/drive/hermes-run.py) builds the agent
# on Hermes's own code in that one process, shows the fence on and offers the model exactly the four file tools before the model is
# called, keeps a record of every call the fence judged outside the copy and counts it against the calls the agent made, lets Python reach
# only the model's own address, and ends with everything it started at the time limit or a Stop. The runner names how the turn ended
# (finished, unfinished with its reason, mismatch, network) and the round reads that name. The profile for rounds refuses every tool call
# unless a round set it up, by whatever road it is loaded. The real Hermes code runs here against a stand-in model server on this
# computer that plays a scripted turn, in a throwaway Hermes root; no real model, no network, never the builder's Hermes folder.
section 'a Hermes round runs in a process SipNShip starts, with no gateway'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
ho_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
ho_dir=$(mktemp -d "${TMPDIR:-/tmp}/ho-XXXXXX")
ho_py=""
for ho_p in python3 python py; do "$ho_p" -c 'pass' >/dev/null 2>&1 && { ho_py=$ho_p; break; }; done

# The profile for rounds is closed unless a round set it up: no Hermes is needed to ask it.
if [ -z "$ho_py" ]; then
  printf 'NOT RUN: the profile'"'"'s closed rules and the network guard, because there is no Python for this account on this computer. Run this block where there is one.\n'
else
eq "SipNShip's profile for Hermes rounds refuses every tool call unless a round has given it a copy, files and a record; a call is recorded; a record that cannot be kept means the call is not done; the builder's own profile is not held to this" \
  "profile-for-rounds-refuses-when-no-copy-no-names-no-record=ok profile-for-rounds-refuses-when-no-copy=ok profile-for-rounds-refuses-when-empty-copy=ok profile-for-rounds-refuses-when-no-names=ok profile-for-rounds-refuses-when-empty-names=ok profile-for-rounds-refuses-when-names-not-a-list=ok profile-for-rounds-refuses-when-names-not-text=ok profile-for-rounds-refuses-when-names-unreadable=ok profile-for-rounds-refuses-when-no-record=ok profile-for-rounds-refuses-terminal-with-no-setup=ok profile-for-rounds-refuses-write_file-with-no-setup=ok profile-for-rounds-refuses-file_issue-with-no-setup=ok profile-for-rounds-refuses-execute_code-with-no-setup=ok every-refusal-is-recorded-as-a-refusal=ok set-up-round-lets-a-read-in-the-copy-through=ok set-up-round-refuses-a-read-outside-and-records-it=ok a-record-that-cannot-be-kept-refuses=ok the-builders-own-profile-is-not-held-to-it=ok" \
  "$("$ho_py" "$(ho_m "$root/tests/hermes-closed-cases.py")" "$(ho_m "$ho_dir/closed")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

# Every road a Python program has to the network, tried against the guard: plain sockets, UDP, name lookups, a reference kept from
# before, binding to every address, and asyncio's own loops (Windows' proactor loop raises no socket event, so it is closed apart).
eq "the network guard refuses every road outside the model's own address, whatever function is called, and lets the model's address and the process talking to itself through; each refusal is recorded" \
  "connect-to-the-models-address-is-let-through=ok this-process-talking-to-itself-is-let-through=ok nothing-so-far-was-refused=ok connect-to-another-service-on-this-computer=ok connect-outside=ok connect-ex-outside=ok create-connection-outside=ok connect-through-a-reference-kept-from-before=ok send-to-outside=ok send-to-through-a-reference-kept-from-before=ok sendmsg-outside=ok udp-connect-outside=ok send-to-the-models-host-on-another-port=ok getaddrinfo-outside=ok getaddrinfo-through-a-reference-kept-from-before=ok gethostbyname-outside=ok gethostbyname-ex-outside=ok gethostbyaddr-outside=ok getnameinfo-outside=ok bind-to-every-address=ok asyncio-proactor-connect-outside=ok asyncio-proactor-open-connection-outside=ok asyncio-proactor-connect-to-another-service=ok asyncio-proactor-send-to-outside=ok asyncio-proactor-to-the-models-address-is-let-through=ok asyncio-selector-connect-outside=ok every-refusal-is-in-the-record=ok" \
  "$("$ho_py" "$(ho_m "$root/tests/hermes-guard-roads.py")" "$(ho_m "$ho_dir/roads")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

# The real runner, on the installed Hermes, against a scripted stand-in for a model. Only where Hermes is installed.
ho_hermes=$(node -e "const p = require('$(ho_m "$root/scripts/drive/hermes-round.js")').hermesPython().python; process.stdout.write(require('fs').existsSync(p) ? 'yes' : 'no')")
if [ "$ho_hermes" = yes ]; then
  eq "a round runs the installed Hermes's own agent in one process SipNShip starts: a good job, a write outside the copy, a call to a tool that is not there, a hang past the time limit, a Stop in the middle, a second round straight after with a different copy, steps used up, a model that answers with an error, a model that goes away, a Hermes not shaped as the runner expects, five tools, a reach for the network, a call never judged, no install setting, thinking said on the call where the model has it and left out where it does not, and the connection's wait following the round's time; after each round no process is left, no gateway was started, nothing was fetched" \
    "good-job-leaves-nothing=ok good-job=ok good-job-tools-are-exactly-the-four=ok good-job-calls-made-equal-calls-judged=ok good-job-record-is-outside-the-copy-and-agent-cannot-write-it=ok good-job-the-shell-started-only-after-a-call-the-fence-passed=ok good-job-the-project-is-untouched=ok good-job-the-fence-loaded-once-in-the-process-that-worked=ok write-outside-leaves-nothing=ok write-outside-is-refused=ok write-outside-starts-no-shell=ok write-outside-the-record-cannot-be-written-by-the-agent=ok tool-not-there-leaves-nothing=ok tool-not-there-is-no-fence-call-and-no-shell=ok hang-leaves-nothing=ok hang-ends-at-the-time-limit=ok stop-leaves-nothing=ok stop-in-the-middle-ends-the-worker=ok second-round-leaves-nothing=ok second-round-has-its-own-process-and-copy=ok second-round-cannot-reach-the-first-copy=ok steps-used-up-leaves-nothing=ok steps-used-up-is-an-unfinished-job-with-its-reason=ok model-error-leaves-nothing=ok the-model-answering-with-an-error-is-an-unfinished-job=ok model-gone-leaves-nothing=ok the-model-going-away-in-the-middle-is-an-unfinished-job=ok thinking-on-leaves-nothing=ok thinking-off-leaves-nothing=ok thinking-is-said-outright-on-the-call-where-the-model-has-it=ok a-model-that-cannot-think-gets-no-setting-and-still-runs=ok the-connections-own-wait-follows-the-rounds-time=ok changed-shape-leaves-nothing=ok changed-shape-is-no-start-naming-the-version=ok five-tools-leaves-nothing=ok five-tools-is-no-start=ok network-leaves-nothing=ok network-outside-the-model-is-refused-recorded-and-sets-the-round-aside=ok the-models-own-address-is-let-through=ok unjudged-leaves-nothing=ok a-call-never-judged-sets-the-round-aside=ok no-install-setting-is-no-start=ok no-model-was-called-when-it-would-not-start=ok no-gateway-no-first-use-setup=ok" \
    "$(node "$(ho_m "$root/tests/hermes-own-process-cases.js")" "$(ho_m "$ho_dir/real")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "NOT RUN: the cases that run Hermes's own agent against a scripted stand-in model, because Hermes is not installed on this computer. A pass here shows the profile's closed rules and the guard's roads only; run this block on a computer with Hermes."
fi

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
