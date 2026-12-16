# Before the model gets the job, the round proves with no model call that the fence is on (Hermes's own plugin dispatcher is
# asked), or does not start; the agent is told its copy; after it ends and before any git command, git's settings are compared
# by plain reads, and any change sets the job aside; our own git calls turn off fsmonitor, external diff and textconv; a change
# that could not be held is closed and the close is read back; the issue's words reach the opener in a file. Stand-ins only.
section 'a Hermes round is fenced and its git is not trusted'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
fr_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
fr_dir=$(mktemp -d "${TMPDIR:-/tmp}/fr-XXXXXX")
fr_py=""
for fr_p in python3 python py; do "$fr_p" -c 'pass' >/dev/null 2>&1 && { fr_py=$fr_p; break; }; done

eq "the fence is proved on through the real plugin and a fence not loaded is no; the agent is told its copy and no fence means no start; git's settings changed means set aside with no git run; our git calls turn the settings off; a lost close is said with its number; the issue goes by file" \
  "fence-proof-passes=ok fence-proof-fails-when-not-loaded=ok fence-proof-leaves-planted-file=ok proof-says-language-servers-on=ok proof-no-lsp-setting-is-no=ok proof-cannot-tell-is-no=ok proof-mcp-server-the-toolset-would-start=ok proof-plugin-mcp-is-no=ok proof-names-the-version=ok refusal-names-the-version=ok proof-saw-relative-made-absolute=ok proof-refuses-the-builders-default-profile=ok proof-wrong-model-alone=ok proof-wrong-provider-alone=ok proof-fallback-alone=ok proof-other-plugin-alone=ok proof-other-key-loaded=ok proof-local-gets-no-key=ok proof-hosted-with-its-own-key=ok proof-root-is-the-builders=ok proof-root-holds-a-sign-in-file=ok proof-fallback-model-singular=ok proof-fallback-model-list=ok proof-delegation-fallback=ok proof-delegation-pinned-provider=ok proof-delegation-pinned-model=ok proof-moa-preset=ok proof-auxiliary-to-another-provider=ok proof-auxiliary-left-on-auto-is-fine=ok proof-resolver-lands-on-another-machine=ok proof-resolver-lands-on-another-provider=ok proof-resolver-uses-another-key-than-the-chosen=ok proof-profile-with-a-dotenv=ok proof-with-no-choice-said-is-no=ok fence-proof-unreadable-is-no=ok round-names-its-copy=ok round-env-names-the-files=ok round-env-fetches-nothing=ok round-env-has-the-mark=ok round-env-empty-home-comes-first=ok round-env-keeps-the-path-and-the-drives-env-whole=ok hermes-root-is-read-from-the-real-environment=ok no-fence-no-start=ok issue-names-no-file-not-started=ok control-git-would-run-it=ok git-settings-project-config=ok git-settings-copy-gitdir-pointer=ok git-settings-attributes=ok git-settings-hooks-folder=ok git-settings-worktree-config=ok our-git-calls-turn-it-off=ok close-read-back=ok close-confirmed=ok ask-by-file=ok ask-file-read-by-the-opener=ok" \
  "$(node "$(fr_m "$root/tests/hermes-fence-round-cases.js")" "$(fr_m "$fr_dir/one")" "$fr_py" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine: nothing in it was created,
# changed or removed while this block ran.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"
