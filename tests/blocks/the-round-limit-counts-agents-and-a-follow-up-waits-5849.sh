section 'the round limit counts agents at work, a follow-up waits, a release gets no agent (drive, #5849 #5865 #5775 #5563)'
# Maya's rooftop-garden app.
. "$root/scripts/drive/drive-lib.sh"; . "$root/scripts/drive/round-bound-lib.sh"; . "$root/scripts/drive/round-sizing-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"; . "$root/scripts/drive/plan-holds-lib.sh"; . "$root/scripts/drive/taken-lib.sh"
al_t=$(printf '\t')
al_round() { for al_n in $1; do printf 'dispatch %s\tWater bed %s\n' "$al_n" "$al_n"; done; printf 'stop: proposal ready for approval\n'; }

# A bundle of four issues with one agent takes one place; a change whose agent has left takes none.
al_one=$(agents_at_work "$(printf '11,12,13,14\twatering\t\n21\tfrost\t55\n')")
eq "a bundle of four issues is one agent, and a change waiting to land is none" "1" "$al_one"
al_out=$(round_limit "$(al_round '1 2 3 4 5 6')" 5 "$al_one")
eq "one agent at work and a limit of five proposes four more units" "4" "$(printf '%s\n' "$al_out" | grep -c '^dispatch ')"
eq "the rest say the limit" "defer 2 unit(s): the limit of 5 agents a round is reached (#5, #6)" "$(printf '%s\n' "$al_out" | grep '^defer')"
eq "the ready count is the started and the ones the limit left out" "6" "$(round_ready "$al_out")"
eq "five agents at work propose none and say the limit line" "defer 2 unit(s): the limit of 5 agents a round is reached (#1 #2, #3)
stop: work is in flight; nothing to propose until it lands" "$(round_limit "$(printf 'dispatch 1 2\tBeds\ndispatch 3\tSeeds\nstop: proposal ready for approval\n')" 5 5)"
eq "a fix for a failure on main still starts at the limit" "1" "$(round_limit "$(printf 'dispatch 9\tMain\tFirst: A fix for a failure on main\nstop: proposal ready for approval\n')" 5 5 | grep -c '^dispatch ')"
# A unit held for another reason never takes a place: the limit is applied to what is left to start.
eq "units held before the limit do not use it up" "dispatch 1 dispatch 5" "$(round_limit "$(printf 'dispatch 1\tA\nhold 2\tB\tAfter: A\nhold 3\tC\tAfter: A\ndispatch 5\tE\nstop: proposal ready for approval\n')" 2 0 | awk -F'\t' '/^dispatch / { printf "%s%s", (n++ ? " " : ""), $1 }')"
eq "the sized words name the agents already at work" "6 ready units free of conflict, 4 started; the limit of 5 agents a round held 2, with 1 agent already at work" "$(sized_words 6 4 5 3 0 1)"
eq "plan.sh applies the limit after the area holds" "1" "$(grep -c 'dispatch_area_holds "$round".*agents_at_work.*round_limit' "$root/scripts/drive/plan.sh")"

# A follow-up waits for the change it depends on.
al_facts=$(printf 'issue\t70\tShow the frost alert history\tstate:ready\tx\tAfter the change for #60 is live, list past alerts.\nissue\t60\tSend frost alerts\tstate:in-progress\tx\tSend them.\nissue\t71\tTint the beds\tstate:ready\tx\tThe colours added after the change for the beds.\n')
eq "a follow-up that says it comes after the change for an open issue is live waits for it" "hold${al_t}70${al_t}Show the frost alert history${al_t}Waits for \"Send frost alerts\" to land (after: 60)" "$(hold_reasons "$al_facts")"
eq "a change's own leftover waits for that change" "hold${al_t}71${al_t}Tint the beds${al_t}Waits for the change it is left over from to land (pull request #80) (after: 60)" "$(leftover_holds "$al_facts" "$(printf '71\t80\t60\n')")"
eq "a leftover that is not Ready is left to its own lines" "" "$(leftover_holds "$al_facts" "$(printf '60\t80\t59\n')")"
eq "plan.sh reads the open changes' leftovers" "1" "$(grep -c 'leftover_ready_holds' "$root/scripts/drive/plan-reasons-lib.sh")"

# A release is the release script's: the approval starts no agent on it.
al_dir=$(mktemp -d); mkdir -p "$al_dir/bin"
cat > "$al_dir/bin/gh" <<'GHEOF'
#!/bin/sh
case "$*" in *"issues?state=open"*) printf 'release\t5800\n' ;; esac
GHEOF
chmod +x "$al_dir/bin/gh"
al_left=$(cd "$al_dir" && PATH="$al_dir/bin:$PATH" sh -c '. "$0/scripts/drive/open-change-lib.sh"; approval_left_out "$1"' "$root" "$(printf 'dispatch 5800\tRelease the plugin as 1.2.3\n')")
eq "a release issue is never started, and one line says so" "held: issue #5800 is not started: it is a release, which the release script prepares itself" "$al_left"

# One look asks for the recent comments once: claims and taken notes ask from the same time (#5563).
eq "two readers a few minutes apart ask from the same time" "$(recent_since 1798128000)" "$(recent_since 1798128600)"
eq "which covers the longer of the two windows" "2026-12-23T" "$(recent_since 1798128000 | cut -c1-11)"
eq "no script asks for claim or taken comments from a time of its own" "0" "$(grep -cE 'date -u -d "@\$(trh|tbs|crh)_at"|date -u -d "@\$since_epoch"' "$root/scripts/drive/taken-lib.sh" "$root/scripts/drive/claimed-lib.sh" "$root/scripts/drive/claim-stale.sh" | awk -F: '{ n += $2 } END { print n }')"
block_end
