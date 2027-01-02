section 'a hold quoted from an earlier look lets go once the change it named has landed or closed (#7309)'
# Maya's rooftop-garden app. An 8 AM start recorded that "Soil sensors" (41) waits behind change #81. The change landed in
# a batch, which leaves it closed and not merged. Four hours later the note still gave that reason as the newest look's.
. "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/round-said-lib.sh"; . "$root/scripts/drive/clash-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"
or_w=$(mktemp -d); mkdir -p "$or_w/bin"
# #81 went in with a batch (its head is in main), #82 was closed without landing, #83 is still open, #84 was merged.
cat > "$or_w/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *pulls/81*) printf 'closed\tfalse\taaa111\tmain\n' ;;
  *pulls/82*) printf 'closed\tfalse\tbbb222\tmain\n' ;;
  *pulls/83*) printf 'open\tfalse\tccc333\tmain\n' ;;
  *pulls/84*) printf 'closed\ttrue\tddd444\tmain\n' ;;
  *compare/main...aaa111*) echo behind ;;
  *compare/main...bbb222*) echo diverged ;;
esac
GH
chmod +x "$or_w/bin/gh"
or_why() { printf 'the newest look holds it (After: a change that has not landed yet [pull request #%s, area beds] (after: 40))' "$1"; }
or_old() { printf '<!-- sipnship-proposal {"status":"started","units":[],"held":[{"issues":[41],"waitsOn":[40],"areas":[],"why":"Not started: %s"}]} -->' "$(or_why "$1")"; }
or_note() { (cd "$or_w" && PATH="$or_w/bin:$PATH" unstarted_note '- #41' proposed 'unit: 41 | areas: beds' "$1" '{"looked":"T3"}' "$root/scripts/drive" | head -n 1); }
or_prev='<!-- sipnship-unstarted looked=T2 41=2 -->'
or_line() { printf -- '- Proposed 3 looks running and never started: #41. %s' "$1"; }

eq "a change a batch carried is said to have landed, and holds nothing" "$(or_line 'An earlier look held it behind change #81, which has since landed')" "$(or_note "$(or_old 81)
$or_prev")"
eq "and so is a merged one" "$(or_line 'An earlier look held it behind change #84, which has since landed')" "$(or_note "$(or_old 84)
$or_prev")"
eq "one closed without landing is said to be closed, not landed" "$(or_line 'An earlier look held it behind change #82, which was closed without landing')" "$(or_note "$(or_old 82)
$or_prev")"
eq "one still open is quoted as it was" "$(or_line "$(or_why 83)")" "$(or_note "$(or_old 83)
$or_prev")"
eq "a change whose state cannot be read is not given as a reason" "$(or_line 'No start has recorded why')" "$(or_note "$(or_old 99)
$or_prev")"
eq "the reason carried on an earlier note is read the same way" "$(or_line 'An earlier look held it behind change #81, which has since landed')" "$(or_note "- Proposed 2 looks running and never started: #41. $(or_why 81) <!-- sipnship-unstarted looked=T2 41=2 --> - #41")"
eq "the words for having no reason are never carried on as one" "$(or_line 'No start has recorded why')" "$(or_note "- Proposed 2 looks running and never started: #41. the start step did not send an agent and recorded no reason; the next look tries again <!-- sipnship-unstarted looked=T2 41=2 --> - #41")"

# The plan's own rule, the look after the batch merged: the open list no longer has #81, so nothing holds the issue.
or_unit=$(printf '41\t\tbeds/plan.ts\tyes')
eq "while the change is open the issue waits behind it" "41" "$(change_clash "" "" "$(printf '81\t40\tbeds\tbeds/plan.ts')" "$or_unit" | cut -f1)"
eq "the look after the batch lands, it is free" "" "$(change_clash "" "" "$(printf '90\t50\tpaths\tpaths/gate.ts')" "$or_unit")"
rm -rf "$or_w"
