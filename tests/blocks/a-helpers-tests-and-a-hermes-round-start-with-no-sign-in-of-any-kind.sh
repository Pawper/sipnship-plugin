# The tests SipNShip runs on what a helper wrote, and the Hermes agent a round starts, get this process's environment with
# every sign-in taken out (hooks/node/no-sign-in.js scrub): the drive's and the queue's tokens, Claude's sign-in, an SSH
# agent, any secret or password; only the blocked settings are put back, and a hosted model's own key stays for the
# Hermes agent alone. The programs here are stand-ins that write down their environment; no model runs.
section 'a helper'"'"'s tests and a Hermes round start with no sign-in of any kind'
hs_dir=$(mktemp -d "${TMPDIR:-/tmp}/hs-XXXXXX")
hs_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
eq "the tests of a helper's change, and the Hermes agent of a round, see none of the drive's, the queue's, Claude's or any other sign-in, only the blocked settings; the hosted model's own key reaches the agent and never the tests" \
  "scrub-removes-every-sign-in=ok scrub-keeps-the-rest=ok scrub-keeps-the-hosted-models-own-key=ok scrub-is-a-copy=ok tests-see-no-sign-in=ok tests-see-the-blocked-settings=ok tests-keep-the-rest=ok round-keeps-only-the-key-its-choice-names=ok address-with-a-password-is-taken-out-whatever-its-name=ok round-with-no-named-provider-keeps-no-key=ok round-sees-no-sign-in=ok round-keeps-its-model-key=ok round-says-no-sign-in=ok" \
  "$(node "$(hs_m "$root/tests/hermes-scrub-cases.js")" "$(hs_m "$hs_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
