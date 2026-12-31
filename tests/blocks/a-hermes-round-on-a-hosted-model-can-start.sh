# A Hermes round on a hosted model (the saved choice glm-5.3 on nebius) can start and finish: the saved name stays and the provider's own
# name goes out; the sign-in file Hermes writes itself for the key it was given (rows for the chosen provider, no secret) is accepted and
# nothing else is; Hermes does not reach for its model catalogue; the provider is told neither the home folder nor the working folder. The
# whole round runs on the installed Hermes against a stand-in server on this computer with a made-up key; nothing real is called.
section 'a Hermes round on a hosted model can start'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
hh_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hh_dir=$(mktemp -d "${TMPDIR:-/tmp}/hh-XXXXXX")
hh_py=""
for hh_p in python3 python py; do "$hh_p" -c 'pass' >/dev/null 2>&1 && { hh_py=$hh_p; break; }; done

if [ -z "$hh_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own)"
else
  eq "the sign-in file Hermes writes for the key it was given is accepted and only that: a key, a token, a saved sign-in, another provider's row or anything unreadable is refused; a hosted provider is told no home or working folder; what a file tool adds to its reply is hidden and the project's own text never is; a reply in a shape not known, or a hiding that fails, is kept back with a plain message" \
    "the-file-hermes-writes-for-the-chosen-key-is-accepted=ok an-empty-pool-is-accepted=ok a-file-holding-the-key-is-refused=ok a-key-in-a-field-named-for-it-is-refused=ok an-access-token-is-refused=ok a-refresh-token-is-refused=ok an-empty-token-field-is-no-secret=ok a-saved-sign-in-of-any-provider-is-refused=ok a-row-for-another-provider-is-refused=ok something-else-in-the-file-is-refused=ok rows-that-are-not-rows-are-refused=ok a-file-that-cannot-be-read-is-refused=ok a-provider-name-with-token-in-it-is-no-secret=ok a-hosted-provider-is-told-no-home-or-working-folder=ok a-path-inside-the-copy-is-relative-to-it=ok the-copy-itself-is-a-dot=ok every-spelling-of-the-copy-goes=ok another-folder-with-the-same-start-is-left=ok a-linters-own-paths-are-hidden=ok the-account-name-is-never-searched-for-on-its-own=ok a-reply-with-no-path-is-unchanged=ok a-read-gives-the-files-text-exactly=ok a-search-hides-its-paths-and-keeps-the-matched-lines=ok the-path-grouped-search-text-keeps-its-rows=ok a-count-and-a-file-list-hide-their-paths=ok a-diff-keeps-its-own-lines-and-hides-its-headers=ok a-patch-reply-hides-its-paths-and-linter-output=ok an-errors-words-are-hidden=ok a-reply-of-a-shape-not-known-is-kept-back-a-field-not-known=ok a-reply-of-a-shape-not-known-is-kept-back-a-match-of-another-shape=ok a-reply-of-a-shape-not-known-is-kept-back-a-list-that-is-not-an-object=ok a-reply-of-a-shape-not-known-is-kept-back-text-that-is-not-json=ok a-round-on-a-local-model-is-left-alone=ok a-hosted-round-is-given-the-reply-with-the-text-exactly=ok a-failing-hide-gives-a-plain-message-and-no-folder=ok a-hosted-provider-is-told-no-folder-by-the-profile-line=ok a-hosted-rounds-workspace-root-is-a-dot-and-the-rest-stays=ok the-sentence-about-pushing-goes-from-every-round=ok a-folder-left-in-a-built-prompt-is-found-in-any-spelling=ok a-hosted-providers-limit-is-named-with-its-time=ok a-local-model-or-an-unsure-billing-refusal-is-an-ordinary-error=ok" \
    "$("$hh_py" "$(hh_m "$root/tests/hermes-hosted-pure.py")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

# The whole hosted round on the installed Hermes, against a stand-in server on 127.0.0.1. Only where Hermes is installed.
hh_hermes=$(node -e "const p = require('$(hh_m "$root/scripts/drive/hermes-round.js")').hermesPython().python; process.stdout.write(require('fs').existsSync(p) ? 'yes' : 'no')")
if [ "$hh_hermes" = yes ]; then
  eq "a hosted round, a local one and a hosted one again in the same rounds folder reach finished against stand-ins (a made-up key; every file tool called and one refused): the provider's own model name goes out, exactly the four file tools are offered, no account name or folder is sent in any request, tool replies included, while the project's own text (a file that holds the account's name and a path under its home) is told to the model exactly and the files afterwards are right byte for byte, no address but the provider's is asked, the key goes out only as the provider's sign-in, and the sign-in file holds no key" \
    "hosted-round-finishes=ok a-local-round-after-a-hosted-one-finishes=ok a-hosted-round-after-both-finishes-in-the-same-folder=ok the-local-round-is-sent-no-key-of-the-hosted-ones=ok the-provider-is-sent-its-own-model-name=ok exactly-the-four-file-tools-are-offered=ok all-four-tools-and-a-refused-call-were-made-and-answered=ok no-account-name-or-folder-is-sent-in-any-request=ok the-model-is-told-the-projects-own-text-exactly=ok what-the-tools-added-names-no-folder-but-says-where=ok the-files-afterwards-are-right-byte-for-byte-apart-from-the-asked-change=ok the-prompt-has-the-workspace-block-with-a-dot-for-a-root=ok no-prompt-of-any-round-tells-the-agent-to-push-or-open-a-pull-request=ok no-home-folder-or-working-folder-lines-in-the-prompt=ok only-the-providers-own-address-is-asked=ok the-key-is-sent-as-the-providers-sign-in-and-nowhere-else=ok the-sign-in-file-hermes-wrote-holds-no-key=ok the-round-wrote-no-catalogue-beside-its-profile=ok" \
    "$(node "$(hh_m "$root/tests/hermes-hosted-cases.js")" "$(hh_m "$hh_dir/real")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "NOT RUN: the hosted round against a stand-in, because Hermes is not installed on this computer. A pass here shows the sign-in file's rules only; run this block on a computer with Hermes."
fi

eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
