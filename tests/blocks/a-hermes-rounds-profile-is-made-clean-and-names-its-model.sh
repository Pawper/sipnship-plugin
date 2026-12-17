# A Hermes round's own profile is made from nothing, never cloned from the builder's: it names the one model the saved choice
# gives (a local one read from the machine's own Ollama, or the round does not start, never a hosted one instead), has no fallback,
# memory, skill, tool server or plugin but SipNShip's, and holds no key; the chosen provider's key reaches the agent in its
# environment only; a profile of that name SipNShip did not make is left exactly as it is. Stand-ins only: no Hermes, no model.
section 'a Hermes round'"'"'s profile is made clean and names its model'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
pc_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
pc_dir=$(mktemp -d "${TMPDIR:-/tmp}/pc-XXXXXX")

eq "the profile is made from nothing and names its model; the builder's folder is untouched and nothing of it reaches the round; a profile not made this way is refused and left; the local model comes from the machine's own Ollama or the round does not start; the key is the chosen provider's, in the environment only; a round with no model or key starts nothing" \
  "made-from-nothing=ok own-root-outside-the-builders-folder=ok names-its-model=ok no-fallback-no-memory-no-tool-server=ok only-our-plugin-and-language-servers-off=ok holds-no-key-file-no-memory-no-skill=ok nothing-of-the-builders-reaches-it=ok builders-folder-unchanged=ok existing-profile-refused=ok existing-profile-untouched=ok made-by-us-is-set-right=ok a-hosted-rounds-sign-in-file-is-put-aside-for-the-next-round=ok local-the-loaded-one=ok local-says-whether-the-model-can-think=ok local-the-only-installed-one=ok local-the-named-one=ok local-owners-two-models-one-fits=ok local-none-fit-names-them-and-the-one-thing=ok local-two-fit-never-picked=ok local-loaded-that-fits-wins-beside-another-that-fits=ok local-loaded-that-does-not-fit-loses-to-one-that-does=ok local-two-loaded-both-fit-is-not-picked=ok local-embedding-model-never-counts=ok local-no-tools-never-counts=ok local-show-failing-for-one-uses-the-other=ok local-show-failing-for-the-only-one-says-so=ok local-nothing-installed=ok local-named-that-does-not-fit=ok local-named-not-installed=ok local-ollama-silent=ok local-needs-hermes-to-say-what-it-needs=ok minimum-is-read-from-hermes-code=ok hosted-is-the-saved-choice=ok hosted-name-with-no-entry-is-a-no-start=ok key-names-come-from-hermes=ok key-names-unknown-is-a-no-start=ok key-from-env-first=ok key-found-under-either-name=ok key-from-the-builders-settings=ok key-missing-is-a-no-start=ok local-gets-no-key=ok local-address-must-be-this-computer=ok local-refuses-an-address-that-is-not-loopback=ok key-never-written-to-the-profile=ok local-env-has-no-key=ok hosted-env-has-only-its-key=ok round-without-a-model-starts-nothing=ok round-without-a-key-starts-nothing=ok round-meets-a-profile-it-did-not-make=ok round-names-provider-and-model-for-local=ok" \
  "$(node "$(pc_m "$root/tests/hermes-profile-cases.js")" "$(pc_m "$pc_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

# The installed Hermes's own code, asked in a throwaway home with a planted fake root and fake keys: no model call, no network,
# the builder's own Hermes folder never opened. Only where Hermes is installed.
pc_py="${LOCALAPPDATA:-$HOME/.local/share}/hermes/hermes-agent/venv/Scripts/python.exe"
[ -x "$pc_py" ] || pc_py="${LOCALAPPDATA:-$HOME/.local/share}/hermes/hermes-agent/venv/bin/python"
if [ -x "$pc_py" ]; then
  pc_agent="${LOCALAPPDATA:-$HOME/.local/share}/hermes/hermes-agent"
  pc_want="control-the-root-fallback-finds-them=ok control-a-hosted-choice-gets-the-plants-not-its-own=ok builders-own-folder-never-opened=ok our-root-finds-no-saved-sign-in=ok local-finds-none-and-stays-on-this-computer=ok hosted-finds-only-the-chosen-key=ok hosted-without-its-key-finds-none=ok our-root-stays-empty=ok builders-own-folder-never-opened=ok"
  pc_got=$(for pc_l in builders ours; do "$pc_py" "$(pc_m "$root/tests/hermes-real-resolver-cases.py")" $pc_l "$(pc_m "$pc_agent")" "$(pc_m "$(dirname "$pc_agent")")" 2>&1 | tr -d '\r' | grep -v '^throwaway-is'; done | tr '\n' ' ' | sed 's/ $//')
  eq "Hermes's own resolver and sign-in code, run in a throwaway home: a profile under the builder's folder finds the planted saved sign-ins (the control), one in SipNShip's own root finds none, a local choice stays on this computer, a hosted choice finds only its own key" "$pc_want" "$pc_got"
else
  echo "NOT RUN: the cases against Hermes's own resolver and sign-in code, because Hermes is not installed on this computer. A pass here shows the round's own files and checks only, not that the installed Hermes ignores a saved sign-in; run this block on a computer with Hermes."
fi

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine: nothing in it was created,
# changed or removed while this block ran.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
