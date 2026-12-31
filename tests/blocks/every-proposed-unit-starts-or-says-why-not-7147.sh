section 'every proposed unit starts or says why not, and a change in review takes no place (#7147)'
# Maya's rooftop-garden app. Three units were proposed and one started: the other two were refused at the start step,
# which said so only to its own log. And a change held for Maya's read, saying only "Part of" its issue, was counted as
# an agent at work and its files held another unit back every look.
. "$root/scripts/drive/round-bound-lib.sh"; . "$root/scripts/drive/round-said-lib.sh"
ev_w=$(mktemp -d); mkdir -p "$ev_w/bin" "$ev_w/.scratch/drive"
ev_started='<!-- sipnship-proposal {"status":"started","units":[{"issues":[44],"areas":["beds"]},{"issues":[62],"areas":["cost"]}],"held":[]} -->'
ev_proposed='<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[51],"areas":["beds"]},{"issues":[52],"areas":["map"]},{"issues":[53],"areas":["seeds"]}],"looked":"2026-12-31T19:33:00Z","held":[]} -->'
printf '901\t%s\n902\t%s\n' "$ev_started" "$ev_proposed" > "$ev_w/rows"
printf '81\tissue-62-watering-limit\n' > "$ev_w/heads"
printf 'beds src/beds/\ncost src/cost/\n' > "$ev_w/areas.txt"
cat > "$ev_w/bin/gh" <<EV_GH
#!/bin/sh
case "\$*" in
  *head.ref*) cat "$ev_w/heads" ;;
  *issues/7/comments*) cat "$ev_w/rows" ;;
  *issues/7*) echo 2 ;;
  *labels=state:in-progress*) echo 62 ;;
esac
exit 0
EV_GH
chmod +x "$ev_w/bin/gh"
ev_in() { (cd "$ev_w" && PATH="$ev_w/bin:$PATH" && eval "$1"); }

# A change in review.
ev_seen=$(ev_in 'units_in_review "$ev_started" "$root/scripts/drive"')
eq "a unit whose open pull request is on its issue's branch is given it, though it says only Part of" "62	81" "$(marker_units "$ev_seen" started | grep '^62	')"
eq "a unit with no open pull request is left as it is" "44	" "$(marker_units "$ev_seen" started | grep '^44	')"
eq "so it is no agent at work and takes no place" "1" "$(agents_at_work "$(marker_units "$ev_seen" started | awk -F'\t' '{ print $1 "\tx\t" $2 }')")"
mkdir -p "$ev_w/held"; printf '#!/bin/sh\necho "token-1\tanother agent"\n' > "$ev_w/held/claim.sh"
eq "while an agent holds a claim on the issue it is still that agent's work" "62	" "$(marker_units "$(ev_in 'units_in_review "$ev_started" "$ev_w/held"')" started | grep '^62	')"

# The start step's refusals reach the note.
ev_in 'held_kept "$(printf "dispatch 51\nheld: dispatch #52 waits for a change that has not landed yet (open pull request #81, shares map.ts)\nheld: issue #53 is not started: the newest look holds it (After: the seed list)\n")"'
printf 'status: started\nunit: 51 | areas: beds\n' > "$ev_w/round.txt"
ev_note=$(ev_in 'sh "$root/scripts/drive/publish-round.sh" --issue 7 --areas areas.txt --no-labels --dry-run round.txt 2>&1')
eq "the started note says of each proposed unit it did not start why not" "- Waiting: #52: Not started: waits for a change that has not landed yet (open pull request #81, shares map.ts)|- Waiting: #53: Not started: the newest look holds it (After: the seed list)|" "$(printf '%s\n' "$ev_note" | grep '^- Waiting: #5' | tr '\n' '|')"
eq "and the change in review is counted as waiting to land, not as an agent" "Round started: 1 agent at work, 1 change waiting to land." "$(printf '%s\n' "$ev_note" | head -n 1)"
eq "a unit with no reason recorded still has a line" "hold: 52 | why: Not started: the start step did not send an agent and recorded no reason; the next look tries again" "$(cd "$ev_w" && rm -f .scratch/drive/approval-held.txt 2>/dev/null; PATH="$ev_w/bin:$PATH" unstarted_holds 'unit: 51 | areas: beds
unit: 53 | areas: seeds' "$ev_proposed" "$root/scripts/drive" | grep '^hold: 52 ')"
eq "a proposal already answered by a started note is not said again" "1" "$(unstarted_holds 'unit: 51' "$ev_proposed
$ev_started" "$root/scripts/drive" | wc -l | tr -d ' ')"

# Three looks running.
ev_look() { ev_bodies=$1; ev_in "unstarted_note '- #52' proposed 'unit: 52 | areas: map' \"\$ev_bodies\" '{\"looked\":\"$2\"}' \"\$root/scripts/drive\""; }
ev_one=$(ev_look "$ev_proposed" T1)
ev_two=$(ev_look "$ev_one" T2)
eq "two looks running say nothing yet" "<!-- sipnship-unstarted looked=T2 52=2 -->|- #52|" "$(printf '%s\n' "$ev_two" | tr '\n' '|')"
eq "the same look published again counts once" "<!-- sipnship-unstarted looked=T2 52=2 -->" "$(ev_look "$ev_two" T2 | grep unstarted)"
ev_why='<!-- sipnship-proposal {"status":"started","units":[{"issues":[51],"areas":["beds"]}],"held":[{"issues":[52],"waitsOn":[],"areas":[],"why":"Not started: another starter holds its claim"}]} -->'
eq "the third says so in the note's first lines, with the reason the last start gave" "- Proposed 3 looks running and never started: #52. another starter holds its claim" "$(ev_look "$ev_why
$ev_two" T3 | head -n 1)"
eq "a start of it clears the count" "<!-- sipnship-unstarted looked=T3 52=1 -->" "$(ev_look "$ev_two
<!-- sipnship-proposal {\"status\":\"started\",\"units\":[{\"issues\":[52],\"areas\":[\"map\"]}],\"held\":[]} -->" T3 | grep unstarted)"
eq "the look, the approval and the publisher all read the round this way" "3" "$(cd "$root/scripts/drive" && grep -l 'units_in_review' plan.sh approval.sh publish-round.sh | wc -l | tr -d ' ')"
rm -rf "$ev_w"
