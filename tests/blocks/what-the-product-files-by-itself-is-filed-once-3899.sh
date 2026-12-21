section 'what the product files by itself is filed once (#3899)'
# Maya's rooftop-garden app. A stand-in for GitHub keeps one file of open issues and one of comment ages (in hours).
si=$(mktemp -d); mkdir -p "$si/bin"
cat > "$si/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*"/comments"*) echo "$SI_HOUR" >> "$SI_DIR/said"; echo comment >> "$SI_DIR/log" ;;
  *"-X POST"*"/issues "*)
    si_t=; si_b=
    for a in "$@"; do
      case "$a" in title=*) si_t=${a#title=} ;; body=@*) si_b=$(grep -o '<!-- sipnship-self:[^ ]* -->' "${a#body=@}") ;; esac
    done
    printf '7\t%s\t%s\n' "$si_b" "$si_t" >> "$SI_DIR/open"; echo filed >> "$SI_DIR/log"; echo 7 ;;
  *"/comments?"*) [ ! -f "$SI_DIR/said" ] || awk -v h="$SI_HOUR" '$1 == h' "$SI_DIR/said" ;;
  *"issues?state=open"*) [ -z "${SI_DOWN:-}" ] || exit 1; [ ! -f "$SI_DIR/open" ] || cat "$SI_DIR/open" ;;
esac
exit 0
GH
chmod +x "$si/bin/gh"
# si_file HOUR KEY TITLE: one caller's filing, in a shell of its own as a workflow step is.
si_file() {
  ( PATH="$si/bin:$PATH"; export PATH; SI_DIR=$si SI_HOUR=$1 TMPDIR=$si; export SI_DIR SI_HOUR TMPDIR
    SELF_ISSUE_AGAIN="Seen again on the watering page." sh -c '. "$1/templates/scripts/ci/self-issue-lib.sh"; self_issue_say "$2" "$3" "The frost alert stopped." ci-red state:ready' sh "$root" "$2" "$3" 2>/dev/null )
}
eq "the first caller files" "7 filed" "$(si_file 1 main-red 'main is red')"
eq "a second caller finds it by its mark, whatever it would have titled it" "7 open" "$(si_file 1 main-red 'The garden app is broken')"
si_file 1 main-red 'main is red' >/dev/null; si_file 2 main-red 'main is red' >/dev/null; si_file 3 main-red 'main is red' >/dev/null; si_file 3 main-red 'main is red' >/dev/null
eq "three hours and two callers file one issue" "1" "$(grep -c filed "$si/log")"
eq "and add one line at most once an hour" "3" "$(grep -c comment "$si/log")"
printf '9\t\tFlaky test: frost alert\n' > "$si/open"
eq "one filed before the mark is found by its title" "9 open" "$(si_file 4 flaky-1 'Flaky test: frost alert')"
eq "where titles may repeat, only the mark counts" "" "$( PATH="$si/bin:$PATH"; export PATH; SI_DIR=$si; export SI_DIR; . "$root/templates/scripts/ci/self-issue-lib.sh"; SELF_ISSUE_BY_MARK=1 self_issue_find rule-1 'Flaky test: frost alert' )"
rm -f "$si/log"
eq "with the open issues unreadable nothing is filed" "" "$(SI_DOWN=1; export SI_DOWN; si_file 5 main-red 'main is red')$([ ! -f "$si/log" ] || cat "$si/log")"

. "$root/templates/scripts/ci/self-issue-lib.sh"
si_tab=$(printf '\t')
eq "the audit names two open issues with one title, with their numbers" '- "Water the herb bed" is open 2 times: #12, #19' \
  "$(repeated_titles "12${si_tab}Water the herb bed
15${si_tab}Frost alert
19${si_tab}water the herb bed")"
eq "and says nothing when there are none" "" "$(repeated_titles "15${si_tab}Frost alert")"
rm -rf "$si"
