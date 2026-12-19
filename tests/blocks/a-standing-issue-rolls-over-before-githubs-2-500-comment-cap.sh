section 'a standing issue rolls over before GitHub'"'"'s 2,500-comment cap (#3107, #3103)'
. "$root/scripts/drive/rollover-lib.sh"
eq "under the threshold, not due" "no" "$(rollover_due 2199)"
eq "at the threshold, due" "yes" "$(rollover_due 2200)"
eq "well past it, still due" "yes" "$(rollover_due 2600)"
eq "no reading, never due by guess" "no no" "$(rollover_due '') $(rollover_due abc)"
eq "the threshold sits inside #3107's own words (a few hundred short of 2,500) and before #3103's 2,400" "2200" "$ROLLOVER_THRESHOLD"
eq "the old issue's body gains one line at the top pointing to the new, and keeps the rest" "**Moved to #42.** This issue reached GitHub's limit of 2,500 comments and can take no more; nothing here is lost, and the project continues on the issue above.

---

Water the roof beds daily." "$(rollover_old_body 'Water the roof beds daily.' 42)"
eq "the new issue's body points back, plainly" "yes yes" "$(printf '%s' "$(rollover_new_body 17)" | grep -qF '#17' && echo yes) $(printf '%s' "$(rollover_new_body 17)" | grep -qF 'carried over' && echo yes)"
ro_rows=$(printf '1\tsipnship-proposal {"status":"proposed"} old round\n2\tQueue request: start-next #214 by maya\n3\tQueue answer: start-next #214: started-next\n4\tQueue request: hold-agent #223 by maya\n5\tsipnship-proposal {"status":"started"} newer round\n6\tQueue request: park #214 by maya\n')
eq "only the latest round marker carries, whichever kind it is" "sipnship-proposal {\"status\":\"started\"} newer round" "$(carry_comments "$ro_rows" | sed -n 1p)"
eq "an answered request is left behind; an unanswered one, and one with no textual answer of its own, carry across, oldest first" "Queue request: hold-agent #223 by maya
Queue request: park #214 by maya" "$(carry_comments "$ro_rows" | sed '1d')"
eq "with no round marker and nothing unanswered, nothing carries" "" "$(carry_comments "$(printf '1\tQueue request: start-next #214 by maya\n2\tQueue answer: start-next #214: started-next\n')")"
eq "rollover.sh takes --label or --title, needs one of them, and sources the same library" "1 1 1" "$(grep -c 'rollover_due "\$count"' "$root/scripts/drive/rollover.sh") $(grep -c '. "\$here/rollover-lib.sh"' "$root/scripts/drive/rollover.sh") $(grep -c 'rollover_new_body "\$old"' "$root/scripts/drive/rollover.sh")"
eq "nothing is deleted: the old issue is closed, never removed, and its body is patched before its labels come off" "1 1" "$(grep -c 'state=closed' "$root/scripts/drive/rollover.sh") $(grep -c 'rollover_old_body' "$root/scripts/drive/rollover.sh")"
# The whole script, end to end, against a fake GitHub: the drive issue at
# the cap moves to a fresh one carrying its running round, the old issue is
# patched with a pointer and closed, never deleted.
ro_dir=$(mktemp -d)
mkdir -p "$ro_dir/bin"
cat > "$ro_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$RO_DIR/log"
case "$*" in
  *labels=drive\&state=open*) printf '77\tdrive,drive:auto\t2300\tDrive\n' ;;
  *"/issues --input"*) echo 501 ;;
  *"/issues/77/comments?per_page"*) printf '1\tsipnship-proposal {"status":"started"} the running round\n2\tQueue request: hold-agent #223 by maya\n' ;;
  *"-X POST"*"/issues/501/labels"*) cat >> "$RO_DIR/labels" ;;
  *"-X POST"*"/issues/501/comments"*) for a in "$@"; do case "$a" in body=*) printf '%s\n' "${a#body=}" >> "$RO_DIR/carried" ;; esac; done ;;
  *"/issues/77 --jq .body"*) echo "The project's own watering notes." ;;
  *"-F body=@"*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$RO_DIR/patched-body" ;; esac; done ;;
  *"-X PUT"*"/issues/77/labels"*) : ;;
  *"-f state=closed"*) echo closed >> "$RO_DIR/closed" ;;
esac
exit 0
FAKE
chmod +x "$ro_dir/bin/gh"
ro_out=$(RO_DIR="$ro_dir" PATH="$ro_dir/bin:$PATH" sh "$root/scripts/drive/rollover.sh" --label drive 2>&1)
eq "it names the issue it moved from and to" "rolled over: #77 -> #501" "$ro_out"
eq "the running round is carried as a fresh comment on the new issue, the plain request too, in order" "sipnship-proposal {\"status\":\"started\"} the running round
Queue request: hold-agent #223 by maya" "$(cat "$ro_dir/carried")"
eq "the old issue's body gains the pointer and keeps its own words" "yes yes" "$(grep -qF 'Moved to #501' "$ro_dir/patched-body" && echo yes) $(grep -qF "watering notes" "$ro_dir/patched-body" && echo yes)"
eq "every label of the old issue, drive:auto included, is put on the new one" '{"labels":["drive","drive:auto"]}' "$(cat "$ro_dir/labels")"
eq "the old issue is closed, last of all" "closed" "$(cat "$ro_dir/closed")"
cat > "$ro_dir/bin/gh" <<'FAKE2'
#!/bin/sh
case "$*" in *labels=drive\&state=open*) printf '501\tdrive\t1200\tDrive\n' ;; esac
exit 0
FAKE2
chmod +x "$ro_dir/bin/gh"
ro_out2=$(RO_DIR="$ro_dir" PATH="$ro_dir/bin:$PATH" sh "$root/scripts/drive/rollover.sh" --label drive 2>&1)
eq "a second run, now under the threshold, changes nothing" "not due: 1200 comments on #501" "$ro_out2"
# The drive rolls over by itself before it publishes, since a post that
# finds the issue full is already too late; an issue named with --issue
# (a caller, or a test, asking for one by number on purpose) is left to it.
eq "publish-round.sh checks the drive issue it found for itself before posting (rollover_if_due reads issue_given), and leaves one named with --issue alone" "1 1" "$(grep -c 'rollover_if_due "\$issue_given"' "$root/scripts/drive/publish-round.sh") $(grep -c 'issue_given=yes' "$root/scripts/drive/publish-round.sh")"
eq "once rolled over, the rest of the run posts to the new issue, not the one it started with" "1" "$(grep -c 'issue=\$(printf .%s. "\$ri" | cut -f1)' "$root/scripts/drive/publish-round.sh")"
block_end
