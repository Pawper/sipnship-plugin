section 'a release by the builder counts as their read'
# Maya's rooftop-garden watering page: approved, then its design changed, then Maya releases it by command.
# Only a person's own command leaves the approval mark; the system's, a bot's and an agent's account never do.
. "$root/templates/scripts/ci/queue/requests.sh"; . "$root/templates/scripts/ci/queue/release-note.sh"
MARK='sipnship-hold-approved'
eq "Maya's own release leaves the approval mark" "1" "$(release_note maya | grep -c "$MARK")"
eq "and still says who let it go" "1" "$(release_note maya | grep -c 'Let go at the request of maya: the hold is off.')"
eq "the system's own release leaves no mark" "0" "$(release_note SipNShip | grep -c "$MARK")"
eq "a bot's release leaves no mark" "0" "$(release_note 'sipnship[bot]' | grep -c "$MARK")"
eq "an account named for a bot leaves no mark" "0" "$(release_note garden-bot | grep -c "$MARK")"
eq "no name leaves no mark" "0" "$(release_note '' | grep -c "$MARK")"

# The same case end to end: the approval at 2:15 PM, a design commit at 2:23 PM, then the release. The queue's pass
# reads the approval state of the change; with the release's mark it is kept, without it the design is changed.
rb=$(mktemp -d); mkdir -p "$rb/bin"
cat > "$rb/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"issues/70/comments"*) cat "$RB_COMMENTS" ;;
  *"pulls/70/commits"*)
    cut=$(printf '%s' "$*" | sed -n 's/.*committer.date > "\([^"]*\)".*/\1/p')
    [ "$(printf '%s\n%s\n' "$cut" 2026-12-10T22:23:00Z | sort | tail -n 1)" = 2026-12-10T22:23:00Z ] && [ "$cut" != 2026-12-10T22:23:00Z ] && echo aaa111 ;;
  *"commits/aaa111"*) echo specs/022-asks/spec.md ;;
esac
exit 0
GH
chmod +x "$rb/bin/gh"
tabc=$(printf '\t')
printf '2026-12-10T22:15:00Z\tapproved\n' > "$rb/before"
{ cat "$rb/before"; printf '2026-12-11T14:43:00Z\tapproved\n'; } > "$rb/after"
rb_state() { ( PATH="$rb/bin:$PATH"; RB_COMMENTS="$1"; export PATH RB_COMMENTS; . "$root/templates/scripts/ci/waiting-hold-lib.sh"; pr_approval_state 70 | cut -f1 ); }
eq "the design changed after the approval: held again without a read" "changed" "$(rb_state "$rb/before")"
eq "after the builder's release, with its mark: the change stays free" "kept" "$(rb_state "$rb/after")"
rm -rf "$rb"
