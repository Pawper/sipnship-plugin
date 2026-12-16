# The drive picks one job a Hermes agent could take (console/hermes-fit.js): an issue that is open, ready and approved,
# names at most three ordinary source or test files in its Touches line, and says nothing of signing in, money, deleting
# or what agents may do. A folder or an area is not opened up into files. An issue left for Claude gets a plain note
# once per reason. Nothing reads GitHub and no model runs.
section 'the drive picks one fit job and says when it leaves one for Claude'
eq "a fit issue is picked by software alone; a folder, no files, four files, a setup file, or words about signing in, money, deleting or agents are left for Claude with a plain note, said once per reason; an issue's own words never change the rule" \
  "fit=ok not-approved=ok not-ready=ok closed=ok change=ok no-files=ok folder=ok area-name=ok four-files=ok three-files=ok not-ordinary=ok outside=ok hooks-path=ok sign-in=ok money=ok deleting=ok agents=ok sensitive-path=ok plain-words=ok says-data=ok pick=ok left=ok left-words=ok once=ok same-reason-only=ok pick-none=ok unapproved-quiet=ok priority=ok steers-vitest-config-ts=ok steers-packages-garden-eslint-config-js=ok steers--eslintrc-js=ok steers-packages-garden-vite-config-mts=ok label-spellings=ok" \
  "$(node "$(command -v cygpath >/dev/null 2>&1 && cygpath -m "$root/tests/hermes-fit-cases.js" || printf '%s' "$root/tests/hermes-fit-cases.js")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
