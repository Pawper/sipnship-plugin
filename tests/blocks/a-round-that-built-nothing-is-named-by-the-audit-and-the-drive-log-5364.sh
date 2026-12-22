section 'an issue two rounds built nothing on is named by the nightly audit, and the drive log says a round that built nothing (drive, #5364)'
. "$root/scripts/drive/empty-round-lib.sh"
er_d=$(mktemp -d); mkdir -p "$er_d/bin"
# Maya's rooftop-garden app: the soil probe page was started twice and nothing was built.
cat > "$er_d/bin/gh" <<'ERGH'
#!/bin/sh
case "$*" in
  *"labels=state:ready"*) printf '71\t3\tSoil probe page\n72\t2\tPlanter list\n' ;;
  *"issues/71/comments"*) printf 'Nothing was built here: the probe readings are not stored yet\\n\\n<sub>x</sub>\nClaim released: 1\nNothing was built here: the probe readings are not stored yet\n' ;;
  *"issues/72/comments"*) printf 'Nothing was built here: too large\nPlease try again with the list only\n' ;;
esac
ERGH
chmod +x "$er_d/bin/gh"
er_said=$(PATH="$er_d/bin:$PATH" GH_REPO=maya/garden sh "$root/templates/scripts/ci/empty-rounds-audit.sh")
eq "two empty rounds in a row give one line naming the issue and the reason" "- #71: Soil probe page: two rounds in a row built nothing on it; the last said: the probe readings are not stored yet" "$(printf '%s\n' "$er_said" | sed 1d)"
eq "a person's word after one ends the run" "0" "$(printf '%s\n' "$er_said" | grep -c '#72')"
eq "the log line names the issue and the reason" 'A round built nothing on "Soil probe page", which stays ready. The agent said: the probe readings are not stored yet' "$(empty_round_log_line "Soil probe page" "the probe readings are not stored yet")"
(
  cd "$er_d" || exit 1
  gh() { case "$*" in *labels=drive*) echo 9 ;; *) echo "Soil probe page" ;; esac; }
  app_post_log_text() { printf '%s %s\n' "$1" "$2" >> posted; }
  empty_round_log 71 "the probe readings are not stored yet"; empty_round_log 72 "the probe readings are not stored yet"
)
eq "a round with no change gives one log line, however many issues it held" "1" "$(grep -c '^9 A round built nothing' "$er_d/posted")"
