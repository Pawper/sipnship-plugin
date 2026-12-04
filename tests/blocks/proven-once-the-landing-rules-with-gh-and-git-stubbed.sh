section 'proven once: the landing rules, with gh and git stubbed'
# Proven once (#3863): every path that can land a change, each a small scenario with stubbed gh and git, run in the
# queue's own call form under set -e (tests/prove-once.sh). Its own block (#3981), out of "batch helpers".
. "$root/templates/scripts/ci/lib.sh"; . "$root/templates/scripts/ci/gate-lib.sh"
. "$root/tests/prove-once.sh"
