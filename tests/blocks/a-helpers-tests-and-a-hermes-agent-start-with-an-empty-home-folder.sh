# The tests SipNShip runs on what a helper wrote, and the Hermes agent a round starts, get an empty home folder of their own
# (hooks/node/no-sign-in.js emptyHome): every place a saved sign-in is looked up from the home and profile settings points into
# it, so a saved login of GitHub, Claude, npm, git, ssh or a cloud tool is not found; the package caches stay where they were
# and a commit still works. The programs here are stand-ins that look in the usual places; no model runs, no real sign-in is read.
section 'a helper'"'"'s tests and a Hermes agent start with an empty home folder'
he_dir=$(mktemp -d "${TMPDIR:-/tmp}/he-XXXXXX")
he_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
eq "a stand-in that looks in every usual place finds every planted sign-in with nothing hidden and none under the empty home, for the tests and for the Hermes agent; the package caches and the agent's own home and key stay; a commit still works" \
  "control-finds-every-saved-sign-in=ok control-counts-the-places-of-this-system=ok empty-home-finds-no-saved-sign-in-anywhere=ok empty-home-names-every-setting=ok empty-home-holds-no-file-and-is-ours=ok empty-home-keeps-the-package-caches=ok empty-home-is-a-new-folder-each-time=ok tests-find-no-saved-sign-in=ok tests-still-run-and-keep-the-package-caches=ok a-commit-still-works-without-a-saved-git-setting=ok agent-finds-no-saved-sign-in=ok agent-keeps-its-home-its-key-and-the-caches=ok agent-home-is-not-the-real-one=ok" \
  "$(node "$(he_m "$root/tests/hermes-home-cases.js")" "$(he_m "$he_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
