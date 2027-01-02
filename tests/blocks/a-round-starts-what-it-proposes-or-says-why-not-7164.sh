section 'a refused unit carries its reason, and a short look does not keep a round it would refuse (#7164)'
# Maya's rooftop-garden app. An earlier round named "Soil sensors" (41); a change then opened on its files. Every later
# look ran short of time and left that round up, so each one's approval refused it, nothing started, and no note said why.
. "$root/scripts/drive/left-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/open-change-lib.sh"
. "$root/scripts/drive/round-said-lib.sh"; . "$root/scripts/drive/publish-round-lib.sh"
rs_w=$(mktemp -d); mkdir -p "$rs_w/bin" "$rs_w/.scratch/drive"
printf '#!/bin/sh\nexit 0\n' > "$rs_w/bin/gh"; chmod +x "$rs_w/bin/gh"
rs_why='After: a change that has not landed yet [pull request #81, area beds] (after: 40)'
(cd "$rs_w" && plan_holds_keep "$(printf 'hold 41\tSoil sensors\t%s\n' "$rs_why")")
rs_out=$(cd "$rs_w" && PATH="$rs_w/bin:$PATH" approval_left_out 'dispatch 41' 2>/dev/null)
eq "the refusal is still said" "1" "$(printf '%s\n' "$rs_out" | grep -c '^held: issue #41 is not started')"
eq "and kept for the note, though nothing is left to start" "the newest look holds it ($rs_why)" "$(cd "$rs_w" && start_why 41 "$root/scripts/drive")"

# The next look is a fresh checkout: the reason is read from the note before.
rm -f "$rs_w/.scratch/drive/approval-held.txt"
rs_prev="- Proposed 3 looks running and never started: #41. the newest look holds it (After: the seed list) <!-- sipnship-unstarted looked=T1 41=3 --> - #41"
rs_note=$(cd "$rs_w" && PATH="$rs_w/bin:$PATH" unstarted_note '- #41' proposed 'unit: 41 | areas: beds' "$rs_prev" '{"looked":"T2"}' "$root/scripts/drive")
eq "a later note carries the reason on" "- Proposed 4 looks running and never started: #41. the newest look holds it (After: the seed list)" "$(printf '%s\n' "$rs_note" | head -n 1)"

# The short look's own round.
rs_nl='
'
rs_at=$(date +%s)
rs_rows="902	Proposed <!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[41],\"areas\":[\"beds\"]}],\"looked\":\"$(date -u -d "@$((rs_at - 60))" +%Y-%m-%dT%H:%M:%SZ)\",\"held\":[]} -->"
# The round file words a hold its own way ("Waits for ..."), so each case goes through the writer the plan uses.
. "$root/scripts/drive/propose-lib.sh"
rs_file() { round_file "$(printf 'hold %s\tSoil sensors\t%s\n' "$1" "$2")" "" "" "$1" "1 ready" "" > "$rs_w/round.txt"; }
rs_waits() { rs_file "${2:-41}" "$1"; standing_unit_waits "$rs_rows" "$rs_w/round.txt" && echo yes || echo no; }
eq "the writer rewords a wait" "1" "$(rs_file 41 "$rs_why"; grep -c '^hold: 41 | why: Waits for ' "$rs_w/round.txt")"
eq "a round whose unit now waits behind a change does not stand" "yes" "$(rs_waits "$rs_why")"
eq "nor one whose unit another session has taken" "yes" "$(rs_waits 'Marked as taken: "Taken by another session"')"
eq "one the look only could not read about stands as before" "no" "$(rs_waits 'Its notes could not be read')"
eq "and so does one whose units this look does not hold" "no" "$(rs_waits "$rs_why" 44)"
rm -rf "$rs_w"

# A look past its late mark reads no more, but a change whose files it did not read is compared by area only, and the
# approval, which reads them, refuses what the plan proposed. The files are read however late the plan is.
cf_w=$(mktemp -d)
cat > "$cf_w/gh" <<'EOF_CF'
#!/bin/sh
case "$*" in *pulls/81/files*) printf 'beds/soil.md\n' ;; esac
EOF_CF
chmod +x "$cf_w/gh"
cf_late() ( # 140 seconds into a plan of 150
  PATH="$cf_w:$PATH"; export SIPNSHIP_HOME="$cf_w/home"
  . "$root/scripts/drive/plan-bound-lib.sh"; . "$root/scripts/drive/issue-reads-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/running-files-lib.sh"; . "$root/scripts/drive/clash-lib.sh"
  PLAN_SECONDS=150; SECONDS=140; ir_dir=$cf_w; ir_late_at=$(plan_late_at)
  change_clash "" "" "$(change_files "$(printf '81\t40\tbeds')")" "$(printf '41\tsensors\tbeds/soil.md\tyes')"
)
eq "a late plan still compares the files of an open change" "$(printf '41\t81\t40\tshares beds/soil.md')" "$(cf_late)"
rm -rf "$cf_w"
