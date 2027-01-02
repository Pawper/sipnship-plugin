# specs/050: the drive's script runs a held change whose database file only adds, confirms it from the database and
# records it, with no ask; everything else is left held. The cases run in tests/migrate-cases.test.js (node).
section 'a database change that only adds runs with no ask'
. "$root/tests/node-cases-lib.sh"
node_cases "what only adds is allowed and everything else needs a yes; Maya's held change is applied once, confirmed, said on the change and marked in the manual; a hold, a red check, no way in or a failure leaves it held" "$root/tests/migrate-cases.test.js" '.'
eq "the drive's skill runs the script for a held change" "yes" "$(grep -q 'scripts/migrate/run.js' "$root/skills/project-drive/SKILL.md" && echo yes)"
