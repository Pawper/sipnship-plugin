# What applies to a project. A shipped file that belongs to something the
# project does not have is not added: a Deploy workflow once went to a
# project with no deploy, where it would have run hourly and failed for
# want of a hosting key, and the sync offered it again on every run.
#
# The rule is the one .claude/rules.txt already uses for a rule, read here
# for shipped files too, so there is one idea of applying and not two:
# "applies-when" names a file that must exist, and without it the thing is
# left out. A rule's check script applies exactly when its rule does, so
# the rules list answers for those; a shipped file that is no rule's check
# is declared below.
#
# Sourced by sync-templates.sh after sync-lib.sh and known-lib.sh, whose
# deploy_path_of and known_match the two blocks at the end use.

# applies_needs
# What a project has when a marker file is there, in a builder's words:
# "MARKER<TAB>WORDS". The report says the words, never the path alone. Each
# reads after "this project has no", so they are bare: no article.
applies_needs() {
  cat <<'AN_EOF'
design/tokens.json	design system
scripts/ci/mocks.txt	screen mocks
.claude/deploy.json	deploy
.claude/runners.json	runners of its own
AN_EOF
}

# applies_declared
# Shipped files that need something and are no rule's check, so the rules
# list cannot answer for them: "PATH<TAB>MARKER". Only a file that would
# run and fail belongs here. The file that sets a feature up is never here
# (scripts/deploy-setup.sh is what writes .claude/deploy.json), or a
# project could never adopt the feature at all.
applies_declared() {
  cat <<'AD_EOF'
.github/workflows/deploy.yml	.claude/deploy.json
.github/workflows/mock-pictures.yml	scripts/ci/mocks.txt
AD_EOF
}

# applies_rules RULES_TEXT
# "CHECK<TAB>MARKER" for every block of .claude/rules.txt that names both
# an applies-when file and the check script that holds the rule.
applies_rules() {
  printf '%s\n' "$1" | awk '
    function flush() { if (when != "" && check != "") printf "%s\t%s\n", check, when; when = ""; check = "" }
    { sub(/\r$/, "") }
    /^#/ { next }
    /^[ \t]*$/ { flush(); next }
    {
      key = $0; sub(/:.*/, "", key); val = $0; sub(/^[^:]*:[ \t]*/, "", val)
      if (key == "applies-when") when = val
      else if (key == "check") check = val
    }
    END { flush() }'
}

# applies_table TEMPLATES_DIR
# Every "PATH<TAB>MARKER" the sync knows: the declared ones, then the ones
# the shipped rules list gives. A plugin with no rules list still has the
# declared ones.
applies_table() {
  applies_declared
  [ -f "$1/.claude/rules.txt" ] && applies_rules "$(cat "$1/.claude/rules.txt")"
  return 0
}

# applies_marker TABLE PATH
# PATH's applies-when file, or nothing. A lookup in the shell, not a
# process: the sync asks it once per missing file, and a process per path
# made the sync take minutes on Windows, where starting one is slow.
applies_marker() {
  # The padded text is what both the test and the strip read, or a key on
  # the table's first line would never be found: there is no newline
  # before it inside the text itself.
  am_t="
$1
"
  case "$am_t" in
    *"
$2	"*)
      am_r=${am_t#*"
$2	"}
      printf '%s\n' "${am_r%%"
"*}" ;;
  esac
  return 0
}

# applies_words NEEDS MARKER
# The builder's words for MARKER, or the path itself when none are given.
applies_words() {
  aw_w=$(applies_marker "$1" "$2")
  printf '%s\n' "${aw_w:-$2}"
}

# applies_left_out TABLE NEEDS PATHS
# For each of PATHS (space separated) whose applies-when file is not in
# this project: "PATH<TAB>MARKER<TAB>WORDS", one per line. Asked from the
# project's root, where the sync runs.
applies_left_out() {
  al_t=$1; al_n=$2
  for al_p in $3; do
    al_m=$(applies_marker "$al_t" "$al_p")
    [ -n "$al_m" ] || continue
    [ -e "$al_m" ] && continue
    printf '%s\t%s\t%s\n' "$al_p" "$al_m" "$(applies_words "$al_n" "$al_m")"
  done
}

# applies_drop LIST LEFT_OUT
# LIST (space separated paths) without the paths LEFT_OUT names.
applies_drop() {
  AD_OUT="$2" awk -v list="$1" 'BEGIN {
    n = split(ENVIRON["AD_OUT"], o, "\n")
    for (i = 1; i <= n; i++) { p = o[i]; sub(/\t.*/, "", p); if (p != "") drop[p] = 1 }
    m = split(list, a, " "); s = ""
    for (i = 1; i <= m; i++) if (a[i] != "" && !(a[i] in drop)) s = s (s == "" ? "" : " ") a[i]
    print s
  }'
}

# applies_said LEFT_OUT
# The report's line for each file left out: what it needs, in the
# builder's words, and when it is offered again.
applies_said() {
  printf '%s\n' "$1" | while IFS="	" read -r as_p as_m as_w; do
    [ -n "$as_p" ] || continue
    printf '  left out: %s is not added: this project has no %s (%s is not here), and the file cannot work without it. It is offered again once %s is here.\n' "$as_p" "$as_w" "$as_m" "$as_m"
  done
}

# sync_counts CURRENT CHANGED EDITED MISSING LEFT_OUT KEPT
# The counts the report's first line ends with, and the ones the setup item
# shows: older and edited apart, then missing, then what was left out for
# want of what it needs, and what was kept whole as a family.
sync_counts() {
  # Edited counts every file the builder has changed, whether it is still
  # offered or was kept whole with its family; older is what is left of
  # the differing files.
  sc_e=$(printf '%s' "$3" | wc -w | tr -d ' ')
  sc_o=0
  for sc_p in $2; do case " $3 " in *" $sc_p "*) ;; *) sc_o=$((sc_o + 1)) ;; esac; done
  sc_m=$(printf '%s' "$4" | wc -w | tr -d ' ')
  sc_l=$(printf '%s\n' "$5" | grep -c . || true)
  sc_k=$(printf '%s' "$6" | wc -w | tr -d ' ')
  printf '%s current, %s older, %s edited here, %s missing, %s left out, %s kept as a family.\n' "$1" "$sc_o" "$sc_e" "$sc_m" "$sc_l" "$sc_k"
}

# applies_deploy_guard
# A project on the guard path (vercel.json guards Git deploys from main)
# needs no Deploy workflow: under the guard it has nothing to do, but its
# scheduled plan job still starts, on a hosted machine, and in a private
# repository with no hosted minutes that was a failed run on every
# schedule. One project was offered deploy.yml on every sync. It is not
# offered, and a plugin version of it here is removed with --apply (an
# edited one is kept unless --force, like any edited file). Reads and sets
# the sync's changed, missing, present, edited, force and remove.
applies_deploy_guard() {
  deploy_wf=.github/workflows/deploy.yml
  [ "$(deploy_path_of "$(cat .claude/deploy.json 2>/dev/null)")" = guard ] || return 0
  case " $changed $missing " in *" $deploy_wf "*)
    changed=$(printf '%s' "$changed" | sed "s# $deploy_wf##"); missing=$(printf '%s' "$missing" | sed "s# $deploy_wf##")
    [ -f "$deploy_wf" ] || echo "  deploy:   $deploy_wf is not offered: .claude/deploy.json says the guard path, where Deploy has nothing to do and its scheduled plan would still start, on a hosted machine" ;;
  esac
  [ -f "$deploy_wf" ] || return 0
  case "$(printf '%s\n' "$present")" in *"$deploy_wf"*)
    present=$(printf '%s\n' "$present" | grep -vxF "$deploy_wf" || true)
    case " $edited " in
      *" $deploy_wf "*) [ "$force" = yes ] && remove=$deploy_wf || echo "  deploy:   $deploy_wf is edited here and has nothing to do on the guard path; its scheduled plan still starts on a hosted machine. Remove it, or pass --force" ;;
      *) remove=$deploy_wf ;;
    esac ;;
  esac
  [ -z "$remove" ] || echo "  deploy:   $deploy_wf goes: .claude/deploy.json says the guard path, where Deploy has nothing to do and its scheduled plan still starts, on a hosted machine. Removed with --apply"
}

# applies_deploy_here
# deploy-here.sh deploys Cloudflare Workers from this machine and exits where
# .claude/deploy.json names none: a project that deploys by its host's build
# guard was given it all the same. Reads and sets the sync's missing.
applies_deploy_here() {
  dh_f=scripts/ci/deploy-here.sh
  case " $missing " in *" $dh_f "*) ;; *) return 0 ;; esac
  dh_cfg=$(cat .claude/deploy.json 2>/dev/null | tr -d '\r\n')
  dh_target=$(printf '%s' "$dh_cfg" | sed -n 's/.*"target"[ \t]*:[ \t]*"\([^"]*\)".*/\1/p')
  if [ "$(deploy_path_of "$dh_cfg")" != guard ] && [ "${dh_target:-cloudflare}" = cloudflare ] && printf '%s' "$dh_cfg" | grep -q '"workers"[[:space:]]*:[[:space:]]*\[[[:space:]]*"'; then return 0; fi
  missing=$(applies_drop "$missing" "$dh_f")
  echo "  left out: $dh_f is not added: it deploys Cloudflare Workers from this machine, and .claude/deploy.json names none."
}

# applies_runner_watch
# Runner watch is retired. It ran hosted so it could speak when every
# runner was off, and in a private repository whose hosted minutes are used
# up it failed at every schedule and emailed the owner. The nightly audit
# and the session brief say what it said. A plugin copy goes with --apply;
# an edited one is kept unless --force, like any edited file. Reads and
# sets the sync's tpl, known, runs_on, run_shell, force and remove.
applies_runner_watch() {
  rw_wf=.github/workflows/runner-watch.yml
  [ -f "$rw_wf" ] && [ ! -f "$tpl/$rw_wf" ] || return 0
  if [ "$force" = yes ] || [ "$(known_match "$known" "$rw_wf" "$(cat "$rw_wf")" "$runs_on" "$run_shell")" = yes ]; then
    remove="${remove:+$remove }$rw_wf"
    # The audit says it only once its copy here is the current one.
    rw_old=""
    for rw_f in .github/workflows/audit.yml scripts/ci/nightly-audit.sh scripts/ci/nightly-audit-runners.sh; do
      case " ${missing:-} " in *" $rw_f "*) continue ;; esac
      if [ ! -f "$rw_f" ]; then rw_old="$rw_old $rw_f"; continue; fi
      case " ${own:-} " in *" $rw_f "*) rw_old="$rw_old $rw_f"; continue ;; esac
      [ "$force" = yes ] || case " ${edited:-} " in *" $rw_f "*) rw_old="$rw_old $rw_f" ;; esac
    done
    if [ -z "$rw_old" ]; then
      echo "  watch:    $rw_wf goes: the nightly audit and the session brief now say when a runner is offline or a run sits queued, from this project's own runners. Removed with --apply"
    else
      echo "  watch:    $rw_wf goes. The session brief says when a runner is offline or a run sits queued; the nightly audit does not here yet, since these are not the current copies:$rw_old. Removed with --apply"
    fi
  else
    echo "  watch:    $rw_wf is edited here and no longer in the templates; on a hosted runner it fails at every schedule once hosted minutes are used up. Remove it, or pass --force"
  fi
}
