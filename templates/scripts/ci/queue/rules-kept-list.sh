#!/bin/sh
# The Machines list's rows for the kept machines (scripts/ci/RUNNERS.md): the free ones the queue holds for landing
# (#2906) and the ones it has lent to waiting checks (#5509). Loaded by scripts/ci/batch-lib.sh; the free ones come
# from kept_idle_update in queue/rules-keep.sh.

# kept_machines_tsv IDLE: the rows for the Machines list, one
# "name<TAB>since (UTC)<TAB>Kept for landing" a line, from kept_idle_update's.
kept_machines_tsv() {
  printf '%s\n' "$1" | awk -F'\t' 'NF >= 3 && $1 != "" { printf "%s\t%s\tKept for landing\n", $2, $3 }'
}

# kept_lent_update PREV RUNNERS PLAN COUNT NOW: the kept machines lent to waiting checks now, one
# "id<TAB>name<TAB>since" a line. RUNNERS is kept_idle_marked's lines (a sixth field "release" on a machine free
# long enough to lend) and PLAN runner_label_plan's. COUNT is how many are lent: PREV (this output as the last
# tick left it) stays while its machine is online and still takes checks, then those PLAN lends now.
kept_lent_update() {
  [ "${4:-0}" -gt 0 ] 2>/dev/null || return 0
  printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v prev="$1" -v plan="$3" -v lab="$KEEP_LABEL" -v max="$4" -v now="$5" '
    BEGIN { n = split(plan, pl, "\n"); for (i = 1; i <= n; i++) { split(pl[i], f, "\t"); if (f[2] != "") act[f[2]] = f[1] } }
    NF >= 3 && $1 != "" && $3 == "online" { takes = index("," $4 ",", "," lab ",") > 0
      if (takes && act[$1] != "remove") name[$1] = $2
      if (!takes && act[$1] == "add" && $6 == "release") { fresh[++m] = $1; freshname[$1] = $2 } }
    END { n = split(prev, rows, "\n"); for (i = 1; i <= n && c < max; i++) { split(rows[i], f, "\t"); if (f[1] in name) { printf "%s\t%s\t%s\n", f[1], name[f[1]], f[3]; c++ } }
      for (i = 1; i <= m && c < max; i++) { printf "%s\t%s\t%s\n", fresh[i], freshname[fresh[i]], now; c++ } }'
}

# keep_lent_apply: once the labels are set, adds the lent machines to the Machines list's rows, so each shows on
# its own row as lent. Reads runner_labels_keep's variables (rk_ok, rk_list, rk_plan, rk_lent, flaky_dir); which
# machines are lent is kept beside the free ones, in the user's own folder. Labels not set means none is lent.
keep_lent_apply() {
  kl_dir=${SIPNSHIP_QUEUE_STATE:-${HOME:-.}/.sipnship/queue}; mkdir -p "$kl_dir" 2>/dev/null || true
  kl_n=${rk_lent:-0}; [ "$rk_ok" = yes ] || kl_n=0
  kl_now=$(kept_lent_update "$(cat "$kl_dir/kept-lent" 2>/dev/null)" "$rk_list" "$rk_plan" "$kl_n" "$(date +%s)")
  printf '%s\n' "$kl_now" | sed '/^$/d' > "$kl_dir/kept-lent" 2>/dev/null || true
  printf '%s\n' "$kl_now" | awk -F'\t' 'NF >= 3 && $1 != "" { printf "%s\t%s\tLent to waiting checks while nothing lands.\tlent\n", $2, $3 }' >> "$flaky_dir/kept.machines" 2>/dev/null || true
}

# kept_json_add JSON ROWS: JSON with "keptMachines" added, one object for each row of
# "name<TAB>since epoch<TAB>words[<TAB>state]" (kept_machines_tsv's, and keep_lent_apply's with state "lent"): the
# Machines list says why a free machine is free, or that a kept one is lent. No state means "kept".
kept_json_add() {
  kj_rows=$(printf '%s\n' "$2" | awk -F'\t' 'NF >= 3 && $1 != "" && $2 ~ /^[0-9]+$/' | while IFS="$(printf '\t')" read -r kn ks kw kst; do
    printf '{"name":%s,"state":"%s","since":"%s","say":%s},' "$(json_str "$kn")" "${kst:-kept}" "$(date -u -d "@$ks" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$ks" +%Y-%m-%dT%H:%M:%SZ)" "$(json_str "$kw")"; done | sed 's/,$//')
  printf '%s' "$1" | sed "s/^{/{\"keptMachines\":[$(printf '%s' "$kj_rows" | sed 's/[&|\\]/\\&/g')],/"
}
