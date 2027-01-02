section 'the small faults of a connected project'"'"'s rounds stay mended (#7294)'
. "$root/scripts/drive/commands-access-lib.sh"
# Maya's rooftop-garden app. The audit fault, the moved log and "not an area" have their own fixtures
# (audit-helpers, the log line and the spec-folder blocks).
sf_dir=$(mktemp -d); mkdir -p "$sf_dir/bin"
sf_was=${COMMANDS_REFUSED_FILE:-}; sf_kind_was=${SIPNSHIP_SESSION_KIND:-}
COMMANDS_REFUSED_FILE="$sf_dir/refused.tsv"; SIPNSHIP_SESSION_KIND=desktop-scheduled; export COMMANDS_REFUSED_FILE SIPNSHIP_SESSION_KIND
sf_now=$(date +%s)
printf '%s\tdesktop-scheduled\tbuild\t\n' "$((sf_now - 18000))" > "$COMMANDS_REFUSED_FILE"
eq "a refusal five hours old still holds, so no round pays for a probe again" "build" "$(commands_agents_state)"
printf '%s\tdesktop-scheduled\tbuild\t\n' "$((sf_now - 90000))" > "$COMMANDS_REFUSED_FILE"
eq "one more than a day old no longer does" "unknown" "$(commands_agents_state)"
COMMANDS_REFUSED_FILE=$sf_was; SIPNSHIP_SESSION_KIND=$sf_kind_was

# A claim's read that fails once is read again; one that keeps failing is never read as "nobody".
cat > "$sf_dir/bin/gh" <<'SFGH'
#!/bin/sh
case "$*" in
  *"/comments?"*)
    n=$(cat "$SF_DIR/reads" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$SF_DIR/reads"
    [ "$n" -gt "${SF_FAILS:-0}" ] || exit 1 ;;
  *"issues/42 --jq .state") echo open ;;
  *"issues/42 --jq"*) printf 'open\tstate:ready\n' ;;
esac
exit 0
SFGH
chmod +x "$sf_dir/bin/gh"
sf_check() { rm -f "$sf_dir/reads"; (cd "$sf_dir" && SF_DIR="$sf_dir" SF_FAILS=$1 PATH="$sf_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" 42 check 2>/dev/null); }
eq "a claim's read that fails once is tried again, and the issue reads as free" "free" "$(sf_check 1)"
eq "one that fails twice says who holds it is unknown, never that it is free" "0" "$(sf_check 99 | grep -c '^free')"

eq "the brief asks for a Built line only when the issue has lines it can match" "1" "$(grep -c 'for an issue with none it asks for no `Built` line at all' "$root/skills/project-drive/SKILL.md")"

# No message and no skill names SipNShip's command as though it were on npm (comment lines aside).
sf_said=$(for f in "$root"/console/*.js; do case "$f" in *generated*) ;; *) grep -Hn 'npx sipnship' "$f" | grep -v ':[0-9]*:[[:space:]]*[/*]' ;; esac; done; grep -rn 'npx sipnship' "$root/skills")
eq "no message or skill names a command a builder cannot run" "" "$sf_said"
unset -f sf_check
