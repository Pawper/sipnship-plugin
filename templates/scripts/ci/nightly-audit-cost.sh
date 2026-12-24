# What the nightly audit says about cost, sourced by scripts/ci/nightly-audit.sh once its comment is begun:
# each look adds what it has to say to $body.

# Cost's two build sections read one set of minute rows; a day on which the service finds them
# reporting different minutes or money for the builder's machines or GitHub is named (#2458).
if [ -f scripts/ci/cost-agree-audit.sh ]; then
  costagree=$(sh scripts/ci/cost-agree-audit.sh)
  if [ -n "$costagree" ]; then body=$(printf '%s\n\n%s' "$body" "$costagree" | sed '/./,$!d'); fi
fi

# Minutes spent yesterday on work nobody needed, when over the service's limit.
if [ -f scripts/ci/unneeded-audit.sh ]; then
  unneeded=$(sh scripts/ci/unneeded-audit.sh)
  if [ -n "$unneeded" ]; then body=$(printf '%s\n\n%s' "$body" "$unneeded" | sed '/./,$!d'); fi
fi
