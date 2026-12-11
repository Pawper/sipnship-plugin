#!/bin/sh
# A change to the rules themselves is proven by a full run of its own (#4001, spec 009, "A change is proven once").
#
# "!prove-once" in scripts/ci/classes.txt turns on proving each change once, in its batch. A change that turns it on
# or off edits that very file, and the two readers of it disagree: the change's own run reads its own copy of the
# file, the queue reads main's. Turned on, its own run would run only the quick checks (its copy says so) while the
# queue, reading main's copy, calls it a change to CI and wants its test parts, which never ran, so it could not
# land. So a change that edits the rules gets a full run of its own, whichever copy is read, and lands on it with
# no label to remember, turning the switch on or off alike.

# rules_edited FILES: "yes" when FILES (one path per line) name scripts/ci/classes.txt. Pure.
rules_edited() {
  if printf '%s\n' "${1:-}" | tr -d '\r' | grep -qx 'scripts/ci/classes\.txt'; then echo yes; else echo no; fi
}

# full_run_with_rules FULL LABELS FILES: FULL (full_run_decide's answer), or "yes" when the change edits the rules
# and is not held for the builder ("queue:hold" runs only its rule checks, as it does for any change). Pure.
full_run_with_rules() {
  [ "$1" != yes ] || { echo yes; return; }
  case ",${2:-}," in *,queue:hold,*) echo no; return ;; esac
  rules_edited "${3:-}"
}
