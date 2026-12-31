#!/bin/sh
# A drain round reads each open change's check runs and statuses once (#5432). Sourced by
# scripts/ci/merge-queue.sh; functions only.
#
# A process start is the queue's cost on a busy machine, so the round asks GitHub once for each head, keeps the
# answers in files, and works out every change's row in one awk. Every later step of the same round that asks
# (check_lines, the line's word, the timing, the rush list) reads the files, with builtins only. The files are
# read from drain_read_open until reads_end, never while the queue waits for a result, and a head that could not
# be read has no file, so its readers ask GitHub as before.
#
#   SHA.runs     name, outcome, job id, status, conclusion, started, completed (epochs; "-" for none)
#   SHA.status   context, state, description (last, as it may be empty), newest first

reads_dir=""
reads_end() { reads_dir=""; }

# reads_have runs|status SHA: the round read it.
reads_have() { [ -n "${reads_dir:-}" ] && [ -n "${2:-}" ] && [ -f "$reads_dir/$2.$1" ]; }

# reads_each runs|status SHA CMD: CMD once for each row, the row's columns as its arguments. No process.
reads_each() {
  while IFS="$reads_tab" read -r re_1 re_2 re_3 re_4 re_5 re_6 re_7; do
    "$3" "$re_1" "$re_2" "$re_3" "$re_4" "$re_5" "$re_6" "$re_7"
  done < "$reads_dir/$2.$1"
}

# The projections the steps ask for, each the same text as the gh call it stands in for.
reads_as_lines() { printf '%s\t%s\n' "$1" "$2"; }
reads_as_queued() { [ "$4" != queued ] || { re_s=$6; [ "$re_s" != - ] || re_s=""; printf 'queued\t%s\n' "$re_s"; }; }
reads_as_status() { printf '%s\n' "$4"; }
reads_as_said() { [ "$1" != "CI passed" ] || printf '%s\t%s\n' "$2" "$3"; }
reads_as_context() { printf '%s\t%s\n' "$1" "$2"; }
reads_lines() { reads_each runs "$1" reads_as_lines; }
reads_queued() { reads_each runs "$1" reads_as_queued; }
reads_statuses_of_runs() { reads_each runs "$1" reads_as_status; }
reads_said() { reads_each status "$1" reads_as_said; }
reads_contexts() { reads_each status "$1" reads_as_context; }
# reads_count_queued SHA: how many check runs wait for a machine, in re_n.
reads_count_queued() { re_n=0; reads_each runs "$1" reads_one_queued; }
reads_one_queued() { [ "$4" != queued ] || re_n=$((re_n + 1)); }
# reads_times SHA NAME: "started<TAB>completed" of the first run called NAME, empty for none.
reads_times() { re_want=$2; re_got=""; reads_each runs "$1" reads_one_times; [ -z "$re_got" ] || printf '%s\n' "$re_got"; }
reads_one_times() {
  [ -z "$re_got" ] && [ "$1" = "$re_want" ] || return 0
  re_a=$6; [ "$re_a" != - ] || re_a=""; re_b=$7; [ "$re_b" != - ] || re_b=""
  re_got="$re_a$reads_tab$re_b"
}

# reads_col LINE N: the Nth tab column of LINE, in reads_v. An empty column stays empty. No process.
reads_col() {
  reads_v=$1; rc_i=1
  while [ "$rc_i" -lt "$2" ]; do
    case "$reads_v" in *"$reads_tab"*) reads_v=${reads_v#*"$reads_tab"} ;; *) reads_v="" ;; esac
    rc_i=$((rc_i + 1))
  done
  reads_v=${reads_v%%"$reads_tab"*}; reads_v=${reads_v%"$reads_cr"}
}

# reads_pr N: one pull request's record from GitHub into the file pr_tsv keeps, with no subshell.
reads_pr() {
  gh api "repos/{owner}/{repo}/pulls/$1" --jq '[.head.ref, .head.sha, .title, (.draft | tostring), (.mergeable_state // ""), .base.ref, .state, ([.labels[].name] | join(","))] | @tsv' > "$flaky_dir/pr-$1.tsv" 2>"$gh_err" \
    || { : > "$flaky_dir/pr-$1.tsv"; rate_stop; }
}

# reads_line N: that record's one line, in reads_row.
reads_line() { reads_row=""; [ ! -f "$flaky_dir/pr-$1.tsv" ] || IFS= read -r reads_row < "$flaky_dir/pr-$1.tsv" || true; }

# A head's checks are asked for again each round, so each read carries the ETag of the last answer: GitHub answers
# 304 when nothing moved, which costs nothing against the hour, and the kept answer is used (#4021). The tags and
# answers live in $flaky_dir/etags, one pair a read of a head, and go when the head leaves the listing.
# reads_get KEY PATH JQ OUT: PATH's answer through JQ into OUT; fails as the gh call would. No process but gh.
reads_get() {
  rg_f="$flaky_dir/etags/$1"; rg_tag=""
  if [ -f "$rg_f.etag" ] && [ -f "$rg_f.body" ]; then IFS= read -r rg_tag < "$rg_f.etag" || true; fi
  rg_rc=0
  if [ -n "$rg_tag" ]; then gh api "$2" --include -H "If-None-Match: $rg_tag" --jq "$3" > "$rg_f.raw" 2>"$gh_err" || rg_rc=$?
  else gh api "$2" --include --jq "$3" > "$rg_f.raw" 2>"$gh_err" || rg_rc=$?; fi
  rg_line=""; IFS= read -r rg_line < "$rg_f.raw" || true
  case "$rg_line" in
    HTTP/*" 304"*) reads_copy "$rg_f.body" > "$4" ;;
    HTTP/*)
      [ "$rg_rc" -eq 0 ] || return 1
      { rg_new=""
        while IFS= read -r rg_line; do
          rg_line=${rg_line%"$reads_cr"}
          case "$rg_line" in '') break ;; [Ee][Tt][Aa][Gg]:*) rg_new=${rg_line#*: } ;; esac
        done
        reads_copy - > "$rg_f.body"; } < "$rg_f.raw"
      printf '%s\n' "$rg_new" > "$rg_f.etag"
      reads_copy "$rg_f.body" > "$4" ;;
    *) [ "$rg_rc" -eq 0 ] || return 1; reads_copy "$rg_f.raw" > "$4" ;;
  esac
}
# reads_copy FILE|-: its lines as they are, with builtins only.
reads_copy() {
  if [ "$1" = - ]; then while IFS= read -r rc_l || [ -n "$rc_l" ]; do printf '%s\n' "$rc_l"; done
  else while IFS= read -r rc_l || [ -n "$rc_l" ]; do printf '%s\n' "$rc_l"; done < "$1"; fi
}
# reads_forget LISTED: the kept answers of heads no open change has any more.
reads_forget() {
  rf_listed=$1; set --
  for rf_f in "$flaky_dir"/etags/*; do
    [ -e "$rf_f" ] || continue
    rf_s=${rf_f##*-}; rf_s=${rf_s%%.*}
    case "$rf_listed" in *"$reads_tab$rf_s$reads_tab"*) ;; *) set -- "$@" "$rf_f" ;; esac
  done
  [ "$#" -eq 0 ] || rm -f "$@"
}

# reads_head SHA: the check runs of one commit, and its statuses when its own run left its checks to the line.
# A job read as cancelled is asked once whether its own step failed (job_real_outcome).
reads_head() {
  [ ! -f "$reads_dir/$1.runs" ] || return 0
  reads_get "runs-$1" "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" '.check_runs[] | [.name, (.conclusion // .status), .id, .status, (.conclusion // "-"), (.started_at // "" | if . == "" then "-" else fromdateiso8601 end), (.completed_at // "" | if . == "" then "-" else fromdateiso8601 end)] | @tsv' "$reads_dir/$1.raw" \
    || { rate_stop; return 0; }
  rh_bad=""; rh_skip=""
  while IFS="$reads_tab" read -r rh_name rh_out rh_id rh_st rh_co rh_a rh_b; do
    rh_out=${rh_out%"$reads_cr"}
    case "$rh_out" in cancelled|canceled) rh_out=$(job_real_outcome "${rh_id%"$reads_cr"}" "$rh_out") ;; esac
    [ "$rh_name" != "${QUEUE_SUMMARY_CHECK:-CI passed}" ] || case "$rh_out" in failure|success) rh_bad=yes ;; esac
    case "$rh_name" in classify|checks) [ "$rh_out" != skipped ] || rh_skip=yes ;; esac
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$rh_name" "$rh_out" "${rh_id:--}" "${rh_st:--}" "${rh_co:--}" "${rh_a:--}" "${rh_b:--}"
  done < "$reads_dir/$1.raw" > "$reads_dir/$1.runs"
  [ "$rh_bad$rh_skip" = yesyes ] || return 0
  reads_get "status-$1" "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" '.[] | [.context, .state, (.description // "")] | @tsv' "$reads_dir/$1.status" \
    || : > "$reads_dir/$1.status"
}

# reads_rows_awk: the round's rows, "number<TAB>draft<TAB>mergeable<TAB>rollup<TAB>base", from the listing on
# stdin. The same words as mergeable_word, pr_rollup_kept (rest_rollup_named, line_roll) and carried_rollup.
reads_rows_awk() {
  CARRIED=${carried_list:-} JOINED=${reads_joined:-} awk -F'\t' -v OFS='\t' -v dir="$reads_dir" -v flaky="$flaky_dir" -v sum="${QUEUE_SUMMARY_CHECK:-CI passed}" -v waits="Waiting for SipNShip's line" '
    function pr(n,   f, l) { f = flaky "/pr-" n ".tsv"; l = ""; if ((getline l < f) < 0) l = ""; close(f); sub(/\r$/, "", l); return l }
    function mergeable(s, n) { s = tolower(s); if (s == "dirty" && index(" " ENVIRON["JOINED"] " ", " " n " ")) s = "behind"; return s == "dirty" ? "CONFLICTING" : (s == "" || s == "unknown") ? "UNKNOWN" : "MERGEABLE" }
    function rollup(sha,   f, l, c, n, i, name, out, o, ok, canc, red, pend, can, m, word, bad, skip, ran, said, first, st, desc, parts, p) {
      f = dir "/" sha ".runs"; n = 0
      while ((getline l < f) > 0) { split(l, c, "\t"); n++; name[n] = c[1]; out[n] = tolower(c[2])
        if (c[1] == sum && out[n] == "success") ok = 1
        if (out[n] ~ /cancelled/ && c[1] != sum) canc = 1
        if (c[1] == sum && (out[n] == "failure" || out[n] == "success")) bad = 1
        if (c[1] == "classify" || c[1] == "checks") { if (out[n] == "skipped") skip = 1; if (out[n] ~ /^(success|failure|timed_out|cancelled|neutral)$/) ran = 1 } }
      close(f)
      for (i = 1; i <= n; i++) { o = out[i]; if (canc && name[i] == sum && o ~ /failure/) continue; if (ok && o ~ /cancelled/) continue; if (o == "") continue
        m++; if (o ~ /failure|timed_out|action_required|startup_failure/) red = 1; if (o ~ /cancelled/) can = 1; if (o ~ /queued|in_progress|waiting|pending|requested/) pend = 1 }
      word = !m ? "none" : red ? "red" : pend ? "pending" : can ? "cancelled" : "green"
      if (!(bad && skip)) return word
      f = dir "/" sha ".status"; said = 0; parts = 0
      while ((getline l < f) > 0) { sub(/\r$/, "", l); split(l, p, "\t")
        if (index(p[1], "CI part: ") == 1) parts++
        if (p[1] == "CI passed" && !said) { said = 1; st = p[2]; desc = p[3] } }
      close(f)
      if (ran && !said) return word
      if (st == "success") return "green"
      if (st == "failure" && index(desc, "Failed:") == 1) return "red"
      f = flaky "/unstarted-" sha
      if (st == "pending" && index(desc, waits) && !parts) { printf "" > f; close(f) }
      return "pending"
    }
    BEGIN { nc = split(ENVIRON["CARRIED"], cl, "\n"); for (i = 1; i <= nc; i++) { sub(/\r$/, "", cl[i]); carried[cl[i]] = 1 }
      k = flaky "/held-green.txt"; while ((getline l < k) > 0) { sub(/\r$/, "", l); kept[l] = 1 }; close(k) }
    { sub(/\r$/, "") }
    $1 != "" {
      split(pr($1), r, "\t"); sha = $3; held = "," r[8] ","
      held = held ~ /,([Qq]ueue:[Pp]aused|[Qq]ueue:[Hh]old|[Hh]old),/
      if (held && (sha in kept)) word = "green"
      else { word = rollup(sha); if (held && word == "green") { print sha >> k; close(k); kept[sha] = 1 } }
      if ((word == "cancelled" || word == "pending" || word == "none") && (($1 " " sha) in carried)) word = "green"
      print $1, $2, mergeable(r[5], $1), word, $4
    }'
}

# drain_read_open LISTED: LISTED is the round's listing (number, draft, head, base). Sets open to the round's rows.
# After main moves GitHub says "unknown" for a few seconds while it recomputes: every such change is read again
# together, after one wait, three times at most.
drain_read_open() {
  reads_tab=$(printf '\t'); reads_cr=$(printf '\r')
  reads_dir="$flaky_dir/reads"; mkdir -p "$reads_dir" "$flaky_dir/etags" 2>/dev/null || true
  rm -f "$reads_dir"/* 2>/dev/null || true
  reads_forget "$1"
  dro_all=""
  while IFS="$reads_tab" read -r dro_n dro_d dro_sha dro_b; do
    [ -n "$dro_n" ] || continue
    reads_pr "$dro_n"; dro_all="$dro_all $dro_n:$dro_sha"
  done <<DRO_LISTED
$1
DRO_LISTED
  dro_try=0
  while [ "$dro_try" -lt 3 ]; do
    dro_unknown=""
    for dro_i in $dro_all; do
      reads_line "${dro_i%%:*}"; reads_col "$reads_row" 5
      case "$reads_v" in ''|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]) dro_unknown="$dro_unknown ${dro_i%%:*}" ;; esac
    done
    [ -n "$dro_unknown" ] || break
    sleep 4
    for dro_n in $dro_unknown; do reads_pr "$dro_n"; done
    dro_try=$((dro_try + 1))
  done
  # A paused or held change whose head once read green is not read again (queue/gather-time.sh).
  dro_kept=" "
  [ ! -f "$flaky_dir/held-green.txt" ] || while IFS= read -r dro_k; do dro_kept="$dro_kept${dro_k%"$reads_cr"} "; done < "$flaky_dir/held-green.txt"
  dro_marks=""
  for dro_i in $dro_all; do
    dro_sha=${dro_i#*:}
    [ ! -e "$flaky_dir/unstarted-$dro_sha" ] || dro_marks="$dro_marks $flaky_dir/unstarted-$dro_sha"
    case "$dro_kept" in *" $dro_sha "*)
      reads_line "${dro_i%%:*}"; reads_col "$reads_row" 8
      case ",$reads_v," in *,[Qq]ueue:[Pp]aused,*|*,[Qq]ueue:[Hh]old,*|*,[Hh]old,*) continue ;; esac ;;
    esac
    reads_head "$dro_sha"
  done
  [ -z "$dro_marks" ] || rm -f $dro_marks
  # GitHub calls a change dirty when it clashes in a list that joins line by line (merge=union), which it does not honour;
  # the queue tries that join itself, and only a clash that stays is dirty (queue/join.sh, #7141).
  reads_joined=""
  for dro_i in $dro_all; do
    reads_line "${dro_i%%:*}"; reads_col "$reads_row" 5
    [ "$reads_v" != dirty ] || [ "$(pr_field "${dro_i%%:*}" 5)" != behind ] || reads_joined="$reads_joined ${dro_i%%:*}"
  done
  open=$(reads_rows_awk <<DRO_ROWS
$1
DRO_ROWS
  )
  reads_clash_notes
}

# reads_clash_notes: a green change that clashes with main for real is told so, once for its head, naming the files, in the
# round that read it, so it never waits in silence for a drain's end. A clash only in the generated lists has its own road.
reads_clash_notes() {
  printf '%s\n' "$open" | awk -F'\t' '$2 == "false" && $3 == "CONFLICTING" && $4 == "green" { print $1 }' > "$flaky_dir/clash.list"
  [ -s "$flaky_dir/clash.list" ] || return 0
  gitb fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" 2>/dev/null || return 0
  while IFS= read -r rcn_n; do
    rcn_h=$(fetch_pr_head "$rcn_n") || continue
    rcn_f=$(merge_tree_plain --write-tree --name-only "origin/$base" "$rcn_h" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d' | tr -d '\r') || true
    [ -n "$rcn_f" ] || continue
    [ "$(generated_lists_only "$rcn_f")" != yes ] || continue
    notify_conflict "$rcn_n" "$rcn_f" main || true
  done < "$flaky_dir/clash.list"
}
