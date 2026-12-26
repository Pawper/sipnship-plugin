section 'one drain can be tried on another machine before the setting changes'
# queue-drain.yml: a start by hand can name the machine for that one drain, the setting stays, and the batch's private
# package installs on a machine new to the queue (Maya's rooftop-garden app).
od_f=$root/templates/.github/workflows/queue-drain.yml
od_has() { grep -cF -- "$1" "$od_f"; }
eq "a start by hand takes the machine's label" "1" "$(od_has '      runs_on:')"
eq "naming one runs that drain there and never the Windows job too" "1 1 1" \
  "$(od_has "(inputs.runs_on != '' || (vars.QUEUE_RUNS_ON != '' && !contains(vars.QUEUE_RUNS_ON, 'windows')))") $(od_has "runs-on: \${{ inputs.runs_on || startsWith(vars.QUEUE_RUNS_ON") $(od_has "if: \${{ !inputs.runs_on && (vars.QUEUE_RUNS_ON")"
eq "the packages token is given to the drain's own step and no other place" "1 1" \
  "$(od_has 'QUEUE_PACKAGES_TOKEN: ${{ secrets.GH_PACKAGES_TOKEN }}') $(od_has 'secrets.GH_PACKAGES_TOKEN')"
od_run=$(grep -F 'export GH_PACKAGES_TOKEN="$QUEUE_PACKAGES_TOKEN"' "$od_f" | sed 's/^ *//')
eq "with no such secret the machine's own setting stays" "mine theirs" \
  "$( (GH_PACKAGES_TOKEN=mine QUEUE_PACKAGES_TOKEN=; eval "$od_run"; echo "$GH_PACKAGES_TOKEN") ) $( (GH_PACKAGES_TOKEN=mine QUEUE_PACKAGES_TOKEN=theirs; eval "$od_run"; echo "$GH_PACKAGES_TOKEN") )"
eq "the repository's workflow and the template are the same" "same" "$(cmp -s "$root/../.github/workflows/queue-drain.yml" "$od_f" && echo same)"
