section 'a project with no areas list publishes its round (#7066)'
na_dir=$(mktemp -d)
mkdir -p "$na_dir/bin" "$na_dir/garden/.claude" "$na_dir/bodies"
# A newly set up project: no .claude/areas.txt. The fake gh finds the drive issue (#99), lists its comments and the
# issues In progress, gives each issue's text, and logs every call.
cat > "$na_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$NA_DIR/log"
case "$*" in
  *labels=drive*) echo 99 ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$NA_DIR/comment" ;; esac; done ;;
  *comments\?*) cat "$NA_DIR/comments" 2>/dev/null ;;
  *issues\?state=open*) cat "$NA_DIR/inprog" 2>/dev/null ;;
  *issues/*/labels\ --jq*) echo state:ready ;;
  *--jq\ .body*) n=${2##*/}; cat "$NA_DIR/bodies/$n" 2>/dev/null ;;
esac
exit 0
FAKE
chmod +x "$na_dir/bin/gh"
printf 'Touches: src/schedule.ts\n\nWater the beds at dawn.\n' > "$na_dir/bodies/214"
printf 'Touches: src/schedule.ts src/beds.ts\n\nSkip watering after rain.\n' > "$na_dir/bodies/223"
printf 'Touches: src/seeds.ts\n\nList the seeds.\n' > "$na_dir/bodies/230"
na_run() { : > "$na_dir/log"; rm -f "$na_dir/comment"; printf '%b' "$1" > "$na_dir/round.txt"; (cd "$na_dir/garden" && NA_DIR="$na_dir" PATH="$na_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" "$na_dir/round.txt" 2>&1); }
na_posts() { grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$na_dir/log"; }

na_out=$(na_run 'status: started\nunit: 214 | areas: src/schedule.ts | listed: yes\n')
eq "a round of one unit publishes as started with no list" "Published the round on #99: 1 agent, started." "$(printf '%s\n' "$na_out" | sed -n 1p)"
eq "its marker says started, with the file as its area" "1" "$(grep -c '^<!-- sipnship-proposal {"status":"started","units":\[{"issues":\[214\],"areas":\["src/schedule.ts"\],"listed":true}\]' "$na_dir/comment")"
eq "and the publish sets its issue In progress" "1" "$(grep -c 'issues/214/labels -f labels\[\]=state:in-progress' "$na_dir/log")"
na_run 'status: started\nunit: 214\n' > /dev/null
eq "a unit that names no area takes the files its issue lists" "1" "$(grep -c '"issues":\[214\],"areas":\["src/schedule.ts"\]' "$na_dir/comment")"
na_out=$(na_run 'status: started\nunit: 214 | areas: src/schedule.ts | listed: yes\nunit: 223 | areas: src/schedule.ts, src/beds.ts | listed: yes\n')
eq "two units that name the same file are refused, listed or not, and nothing is posted" "1 0" "$(printf '%s\n' "$na_out" | grep -c '#214 and #223 are two units in one area, src/schedule.ts') $(na_posts)"
na_out=$(na_run 'status: started\nunit: 214 | areas: watering\nunit: 223\n')
eq "and so are two whose issues list the same file, whatever word a line used" "1 0" "$(printf '%s\n' "$na_out" | grep -c 'two units in one area, src/schedule.ts') $(na_posts)"
na_run 'status: started\nunit: 214 223 | why: both change the watering schedule\n' > /dev/null
eq "bundled, they publish as one unit" "1" "$(grep -c '"issues":\[214,223\],"whyTogether":"both change the watering schedule","areas":\["src/schedule.ts","src/beds.ts"\]' "$na_dir/comment")"
printf 'src/schedule.ts\n' > "$na_dir/garden/.claude/add-only.txt"
na_run 'status: started\nunit: 214 | areas: src/schedule.ts\nunit: 223 | areas: src/schedule.ts, src/beds.ts\n' > /dev/null
eq "a file the project says is only added to keeps no two units apart" "1" "$(na_posts)"
rm -f "$na_dir/garden/.claude/add-only.txt"
printf '1 Round started <!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":["src/schedule.ts"]}],"held":[]} -->\n' | sed 's/ /\t/' > "$na_dir/comments"
echo 214 > "$na_dir/inprog"
na_out=$(na_run 'status: started\nunit: 223 | areas: src/schedule.ts | listed: yes\n')
eq "a new unit on a file a running unit holds is refused" "1 0" "$(printf '%s\n' "$na_out" | grep -c 'the running unit #214 owns') $(na_posts)"
na_run 'status: started\nunit: 230\n' > /dev/null
eq "one on other files is published beside it" "1" "$(na_posts)"
printf '# one area a line: its name, then its paths\n' > "$na_dir/garden/.claude/areas.txt"
: > "$na_dir/comments"; : > "$na_dir/inprog"
na_run 'status: started\nunit: 230\n' > /dev/null
eq "a list that names no area yet counts as none" "1" "$(na_posts)"
