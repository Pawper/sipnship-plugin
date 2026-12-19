section 'the queue leaves no issue In progress behind'
. "$root/templates/scripts/ci/queue/settle.sh"
. "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"
st=$(mktemp -d); mkdir -p "$st/bin" "$st/q"
cat > "$st/bin/gh" <<'GH'
#!/bin/sh
num() { printf '%s' "$*" | head -n 1 | sed 's|.*/issues/\([0-9]*\).*|\1|'; }
# A fake GitHub: pull requests 500 (names issue 226) and 501 (names issue 230); issues kept as files "STATE<TAB>LABELS".
case "$*" in
  *"-X PUT"*"/issues/"*"/labels"*) n=$(num "$@"); j=$(cat); printf 'PUT %s %s\n' "$n" "$j" >> "$ST_LOG"; printf 'open\t%s\n' "$(printf '%s' "$j" | sed 's/.*\[//;s/\].*//;s/"//g;s/,/|/g')" > "$ST_DIR/issue-$n" ;;
  *"-X POST"*"/issues/"*"/comments"*) n=$(num "$@"); printf 'POST %s %s\n' "$n" "$(printf '%s' "$*" | sed 's/.*-f body=//' | tr '\n' ' ')" >> "$ST_LOG" ;;
  *"labels=drive"*) [ -f "$ST_DIR/drive-comments" ] && printf '99\t1\n' ;;
  *"/issues/99/comments"*) cat "$ST_DIR/drive-comments" ;;
  *"/issues/"*"/comments"*) n=$(num "$@"); cat "$ST_DIR/comments-$n" 2>/dev/null ;;
  *"pulls/"*"html_url"*) n=$(printf '%s' "$*" | sed 's|.*pulls/\([0-9]*\).*|\1|'); printf 'Sortable shed list\thttps://github.com/maya/rooftop-garden/pull/%s\n' "$n" ;;
  *"pulls/500"*) printf 'issue-226\nMakes the shed list sortable.\n\nCloses #226\n' ;;
  *"pulls/501"*) printf 'issue-230\nMakes the shed list sortable.\n\nCloses #230\n' ;;
  *"pulls?state=open"*) cat "$ST_DIR/open-pulls" 2>/dev/null ;;
  *"pulls/503"*) printf 'bed-photos\nMakes the shed list sortable.\n\nPart of #240\nPart of #241\n' ;;
  *"pulls/504"*) printf 'bed-photos\nMakes the shed list sortable.\n\nNot built here: #226 stays open with its Left note.\nPart of #226\n' ;;
  *"pulls/502"*) printf 'bed-photos\nNo issue is named here.\n' ;;
  *"/issues/"*"/labels"*) n=$(num "$@"); cut -f2 "$ST_DIR/issue-$n" | tr '|' '\n' ;;
  *"/issues/"*) n=$(num "$@"); cat "$ST_DIR/issue-$n" ;;
esac
exit 0
GH
chmod +x "$st/bin/gh"
st_run() { ( PATH="$st/bin:$PATH"; export PATH; ST_LOG="$st/log"; ST_DIR="$st"; export ST_LOG ST_DIR; flaky_dir="$st/q"; SETTLE_WAIT=0; export SETTLE_WAIT; say() { :; }; gh_write() { gh "$@"; }; queue_note_post() { gh_write api -X POST "repos/{owner}/{repo}/issues/$1/comments" -f body="$2"; }; project_label_form() { echo compact; }; "$@" ) >/dev/null 2>&1; }
st_in_progress() { for n in "$@"; do [ "$(PATH="$st/bin:$PATH" ST_DIR="$st" settle_in_progress "$n")" = yes ] && printf '%s ' "$n"; done; printf '.'; }
printf 'open\tstate:in-progress|task\n' > "$st/issue-226"; : > "$st/log"
st_run settle_merged 500
eq "a merged pull request that did not close its issue leaves no In progress issue behind" ". 1" "$(st_in_progress 226) $(grep -c '^PUT 226 {"labels":\["task","state:ready"\]}' "$st/log")"
eq "and says so on the issue" "1" "$(grep -c '^POST 226 Pull request #500 merged without closing this issue' "$st/log")"
printf 'open\tstate:in-progress|task\n' > "$st/issue-226"; : > "$st/log"
st_run settle_merged 504
eq "a pull request whose body says the issue stays open still returns it to Ready, with no second comment" "1 0" "$(grep -c '^PUT 226 .*state:ready' "$st/log") $(grep -c '^POST 226' "$st/log")"
printf 'closed\tstate:in-progress|task\n' > "$st/issue-226"; : > "$st/log"
st_run settle_merged 500
eq "an issue GitHub closed is left alone" "0" "$(grep -c '^PUT' "$st/log")"
printf 'open\tstate:ready\n' > "$st/issue-226"; : > "$st/log"
st_run settle_merged 500
eq "an issue already Ready is left alone" "0" "$(grep -c '^PUT' "$st/log")"
: > "$st/log"; st_run settle_merged 502
eq "a pull request naming no issue touches none" "0" "$(wc -l < "$st/log" | tr -d ' ')"
printf 'open\tstate:in-progress\n' > "$st/issue-240"; printf 'open\tstate:in-progress\n' > "$st/issue-241"; : > "$st/log"
st_run settle_merged 503
eq "every part a merged pull request names goes back to Ready, not only the first" ". 2" "$(st_in_progress 240 241) $(grep -c '^PUT 24[01] {"labels":\["state:ready"\]}' "$st/log")"
printf 'open\tstate:in-progress\n' > "$st/issue-240"; printf 'open\tstate:in-progress\n' > "$st/issue-241"; : > "$st/log"
printf 'bed-photos\nAnother part.\n\nPart of #241\n' > "$st/open-pulls"
st_run settle_merged 503
eq "a part another open pull request still names stays In progress" "241 . 1" "$(st_in_progress 240 241) $(grep -c '^PUT' "$st/log")"
rm -f "$st/open-pulls"
# A unit's issues the pull request did not name go back to Ready with it.
printf 'Round started.\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[240,241,242],"areas":[],"pr":503},{"issues":[250],"areas":[],"pr":504}],"held":[]} -->\n' > "$st/drive-comments"
printf 'open\tstate:in-progress\n' > "$st/issue-240"; printf 'open\tstate:in-progress\n' > "$st/issue-241"; printf 'open\tstate:in-progress\n' > "$st/issue-242"; printf 'open\tstate:in-progress\n' > "$st/issue-250"; : > "$st/log"
st_run settle_merged 503
eq "an issue of the merged unit that its pull request did not name goes back to Ready too, and another unit's stays" ". 3" "$(st_in_progress 240 241 242) $(grep -c '^PUT 24[012] {"labels":\["state:ready"\]}' "$st/log")"
eq "the other unit's issue is not touched" "250 ." "$(st_in_progress 250)"
# A unit whose pull request was never recorded is found by the issues the merged pull request names (#1789).
printf 'Round started.\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[240,241,242],"areas":[]},{"issues":[250],"areas":[]}],"held":[]} -->\n' > "$st/drive-comments"
printf 'open\tstate:in-progress\n' > "$st/issue-240"; printf 'open\tstate:in-progress\n' > "$st/issue-241"; printf 'open\tstate:in-progress\n' > "$st/issue-242"; printf 'open\tstate:in-progress\n' > "$st/issue-250"; : > "$st/log"
st_run settle_merged 503
eq "with no pull request recorded, the unit of the issues the change names still all goes back to Ready, and another unit stays" ". 3 250 ." "$(st_in_progress 240 241 242) $(grep -c '^PUT 24[012] {"labels":\["state:ready"\]}' "$st/log") $(st_in_progress 250)"
rm -f "$st/drive-comments"
printf 'open\tstate:in-progress\n' > "$st/issue-230"; : > "$st/log"; rm -f "$st/q/settled-held"
st_run settle_held 501
eq "a held pull request moves its issue to Waiting on you" ". 1" "$(st_in_progress 230) $(grep -c '^PUT 230 {"labels":\["state:waiting-on-owner"\]}' "$st/log")"
eq "with an ask that passes the same check an agent's ask does" "one" "$(grep '^POST 230 ' "$st/log" | sed 's/^POST 230 //;s/ 1\. /\n1. /;s/ 2\. /\n2. /;s/? /?\n/' | ask_check)"
eq "naming what is held by its title, as a link, with Approve it recommended" "1 1" "$(grep -c '^POST 230 .*\[Sortable shed list\](https://github.com/maya/rooftop-garden/pull/501)' "$st/log") $(grep -c '1\. Approve it: .* Recommended, so ' "$st/log")"
: > "$st/log"; printf 'open\tstate:in-progress\n' > "$st/issue-230"
st_run settle_held 501
eq "a held pull request is asked about once" "0" "$(wc -l < "$st/log" | tr -d ' ')"
rm -f "$st/q/settled-held"; held_ask 501 'Sortable shed list' u > "$st/comments-230"
st_run settle_held 501
eq "an issue that already carries the ask is never asked again, by another queue run either" "0" "$(wc -l < "$st/log" | tr -d ' ')"
printf 'open\tstate:in-progress\n' > "$st/issue-240"; : > "$st/log"; rm -f "$st/q/settled-held"
st_run settle_held 503
eq "a held pull request that only names an issue (Part of) asks nothing on it" "0" "$(wc -l < "$st/log" | tr -d ' ')"
# settle_ask names which of the three the hold is (#3115), from a comment that
# states a reason on the pull request itself (specs/022-asks' "Why it is held,
# when nothing asks"); the queue has no design detector, so it reads only that.
printf 'Held because this changes the subscription price.\n' > "$st/comments-777"
eq "a stated reason naming a price names the category as policy" "yes" "$(PATH="$st/bin:$PATH" ST_DIR="$st"; export PATH ST_DIR; settle_ask 777 | sed -n 2p | grep -q '^A change to prices, policy or what is asked of users is held' && echo yes)"
rm -f "$st/comments-777"
eq "with no stated reason, the plain fallback sentence is unchanged" "yes" "$(PATH="$st/bin:$PATH" ST_DIR="$st"; export PATH ST_DIR; settle_ask 778 | sed -n 2p | grep -q '^A change your agent finished is held' && echo yes)"
eq "the queue settles after a serial merge, a batch merge and a hold" "1 1 1" "$(grep -c 'settle_merged' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'settle_merged' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c 'settle_held' "$root/templates/scripts/ci/queue/choose.sh")"
eq "the copies under the templates are the queue's own" "yes" "$(for f in settle choose serial batch; do cmp -s "$root/../scripts/ci/queue/$f.sh" "$root/templates/scripts/ci/queue/$f.sh" || { echo "no $f"; exit; }; done; echo yes)"

# The note a landing leaves on an issue it closes names the change and the line that closed it (#4118).
: > "$st/log"; st_run settle_close_note 500
eq "the closed issue gets one note naming the change and the line of its description" "1" "$(grep -c '^POST 226 Closed by the change .*#500.*Closes #226' "$st/log")"
