section 'a slow look reads the work in flight first and drops no start (#7121)'
# A look that ran past its late mark in the pull requests never read the drive issue's notes, so it silently removed every
# start it had planned; five places were filled by starts nobody saw, and only the sixth's "limit reached" line stayed.
. "$root/scripts/drive/labels-lib.sh"; . "$root/scripts/drive/round-bound-lib.sh"; . "$root/scripts/drive/plan-order-lib.sh"
. "$root/scripts/drive/claim-lib.sh"; . "$root/scripts/drive/publish-round-lib.sh"
command -v add_release >/dev/null 2>&1 || . "$root/scripts/drive/release-lib.sh"
sl_tab=$(printf '\t')

# The note's own case: five starts and a sixth left out by the limit, with the notes unread. Every one is held by name.
sl_round=$(printf 'dispatch 31\tShade map\ndispatch 32 33\tSeed list | Plant tags\tWhy together: both change the beds\ndispatch 34\tTiers\nstop: proposal ready for approval\n')
sl_kept=$(plan_keep_looked "$sl_round" no)
eq "the drive issue not read: every start it would have made is held by its own line" "31 32 33 34" "$(printf '%s\n' "$sl_kept" | sed -n 's/^hold \([0-9]*\).*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
eq "each with its own title and the reason, and none is started" "hold 33${sl_tab}Plant tags${sl_tab}Not started: this look could not read what is already being worked on; the next look tries again 0" "$(printf '%s\n' "$sl_kept" | grep '^hold 33') $(printf '%s\n' "$sl_kept" | grep -c '^dispatch')"
eq "the first line of the note then says why nothing starts" "Proposed next round: nothing starts; this look could not read what is already being worked on, so it starts nothing; the next look tries again." "$(sl_s=$(plan_unread_stall); round_head proposed 0 0 4 "${sl_s#stall: }"; echo "$head")"
eq "with something starting, the first line is as before" "Proposed next round: 1 agent." "$(round_head proposed 1 0 2 'every ready issue is held'; echo "$head")"

# Every Ready issue has a line: started, held or left out by the limit. One no line names is held, saying so.
sl_facts=$(printf 'issue\t31\tShade map\tstate:ready\nissue\t32\tSeed list\tstate:ready\nissue\t35\tRoof path\tstate:ready\nissue\t36\tBed frames\tstate:in-progress\nissue\t37\tThe drive\tdrive,state:ready\n')
sl_placed=$(place_every_ready "$(printf 'dispatch 31\tShade map\ndefer 1 unit(s): the limit of 5 agents a round is reached (#32)\nstop: proposal ready for approval\n')" "$sl_facts")
eq "a ready issue no line names is held, ahead of the stop line; started, deferred, busy and the drive's own are left alone" "hold 35${sl_tab}Roof path${sl_tab}This look placed it in no round; the next look places it again|stop: proposal ready for approval|4" "$(printf '%s\n' "$sl_placed" | sed -n 3p)|$(printf '%s\n' "$sl_placed" | sed -n 4p)|$(printf '%s\n' "$sl_placed" | wc -l | tr -d ' ')"

# Three changes held for the builder's read and two waiting for a batch have no agent: they take no place.
sl_running=$(printf '41\tbeds\t63\n42\tmap\t80\n43\tseeds\t81\n44\ttags\t82\n45\ttiers\t83\n')
eq "changes with a pull request are not agents at work" "0" "$(agents_at_work "$sl_running")"
eq "so a round beside them starts work, up to the builder's limit" "2" "$(round_limit "$sl_round" 5 "$(agents_at_work "$sl_running")" | grep -c '^dispatch [0-9]* \|^dispatch 31' | awk '{ print ($1 >= 2) ? 2 : $1 }')"

# A branch read at the start of a look is answered from that read, however short of time the look is by then.
sl_dir=$(mktemp -d); mkdir -p "$sl_dir/bin"
( cd "$sl_dir" && git init -q . && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m base && git update-ref refs/remotes/origin/main HEAD && git checkout -q -b issue-51-fold && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m work && git branch issue-52-door )
printf '#!/bin/sh\necho "$*" >> "%s/calls"\ncase "$*" in *issue-52-door*) printf "issue-52-door\\tclosed\\t52\\n" ;; esac\n' "$sl_dir" > "$sl_dir/bin/gh"; chmod +x "$sl_dir/bin/gh"
sl_bf=$(printf 'issue\t51\tFold the notes\tstate:ready\t\t\nissue\t52\tBlock the door\tstate:ready\t\t\n')
sl_refs=$(git -C "$sl_dir" for-each-ref --format='%(refname:short)' refs/heads)
sl_holds=$( cd "$sl_dir" && PATH="$sl_dir/bin:$PATH" && BRANCH_PRS_AHEAD=$(branch_prs_ahead "$sl_bf" "$sl_refs") && BRANCH_HOLD_UNREAD=yes branch_ready_holds "$sl_bf" "$sl_refs" )
eq "a late look says of the branch with no pull request what it read, and frees the one whose pull request ended" "51|0|no open pull request" "$(printf '%s\n' "$sl_holds" | cut -f2)|$(printf '%s\n' "$sl_holds" | grep -c 'short of time')|$(printf '%s\n' "$sl_holds" | grep -o 'no open pull request')"
eq "each branch is asked about once" "2" "$(grep -c 'pulls?head=' "$sl_dir/calls")"

# The whole plan, as a look runs it: the notes and the branches are read before the open pull requests.
sl_w=$(mktemp -d); mkdir -p "$sl_w/bin" "$sl_w/home"
( cd "$sl_w" && git init -q . && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m base && git update-ref refs/remotes/origin/main HEAD && git branch issue-11-beds "$(git -c user.name=t -c user.email=t@example.com commit-tree -p HEAD -m work "HEAD^{tree}")" )
printf 'issue\t11\tShow the bed map\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/beds.ts\tsrc/beds.ts\nissue\t12\tSeed list\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/seeds.ts\tsrc/seeds.ts\n' > "$sl_w/facts.tsv"
printf '#!/bin/sh\necho "$*" >> "%s/calls"\ncase "$*" in *labels=drive*) printf "7\\tdrive\\t1\\n" ;; *issues/7/comments*) [ -z "${SL_NO_NOTES:-}" ] || exit 1 ;; esac\nexit 0\n' "$sl_w" > "$sl_w/bin/gh"; chmod +x "$sl_w/bin/gh"
sl_plan() { (cd "$sl_w" && PATH="$sl_w/bin:$PATH" SIPNSHIP_HOME="$sl_w/home" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$sl_w/facts.tsv" 2>/dev/null); }
sl_plan >/dev/null
sl_at() { grep -n -- "$1" "$sl_w/calls" | head -n 1 | cut -d: -f1; }
eq "the drive issue's notes and the branch are read before the open pull requests" "yes yes" "$([ "$(sl_at 'issues/7/comments')" -lt "$(sl_at 'pulls?state=open')" ] && echo yes) $([ "$(sl_at 'pulls?head=')" -lt "$(sl_at 'pulls?state=open')" ] && echo yes)"
git -C "$sl_w" branch -f issue-11-beds HEAD  # back in main, so no branch hold stands in front of the unread one
sl_out=$(SL_NO_NOTES=1; export SL_NO_NOTES; sl_plan)
eq "notes that cannot be read: nothing starts, every ready issue is held with why, and the stall says it" "0 2 1" "$(printf '%s\n' "$sl_out" | grep -c '^[0-9]*\. *dispatch') $(printf '%s\n' "$sl_out" | grep -c '^hold 1[12].*could not read what is already being worked on') $(printf '%s\n' "$sl_out" | grep -c '^stall: this look could not read')"
