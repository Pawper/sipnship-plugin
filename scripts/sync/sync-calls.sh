# Sourced by sync-templates.sh after sync-deps.sh and sync-applies.sh: what
# the sync writes comes with what it loads and calls, and a script that only
# something else runs is not added where nothing runs it.

# called_only
# Scripts no person and no hook runs by hand: a workflow or another script
# calls them. A project with its own ci.yml once got dozens of them, the
# gate, the test parts, the Linux machine and the dispatched runs, with
# nothing that called one. Each is added once something here calls it.
called_only() {
  cat <<'CO_EOF'
scripts/ci/gate.sh
scripts/ci/gate-lib.sh
scripts/ci/test-parts.sh
scripts/ci/block-files.mjs
scripts/ci/part-step.sh
scripts/ci/linux-machine.sh
scripts/ci/box.sh
scripts/ci/dispatched-run.sh
scripts/ci/dispatched-part.sh
scripts/ci/job-run.mjs
scripts/ci/job-run-read.mjs
CO_EOF
}

# called_among NAMES FILE...
# Of NAMES (paths, space separated), those whose file name a line of one of
# the FILEs says, comments aside. One awk for every file and name.
called_among() {
  ca_names=$1; shift
  [ $# -gt 0 ] || return 0
  CA_NAMES="$ca_names" awk '
    BEGIN {
      n = split(ENVIRON["CA_NAMES"], p, " ")
      for (i = 1; i <= n; i++) { b = p[i]; sub(/.*\//, "", b); gsub(/\./, "[.]", b); re[i] = "(^|[^A-Za-z0-9_.-])" b "($|[^A-Za-z0-9_.-])" }
    }
    /^[ \t]*(#|\/\/)/ { next }
    { for (i = 1; i <= n; i++) if (!(i in hit) && $0 ~ re[i]) hit[i] = 1 }
    END { s = ""; for (i = 1; i <= n; i++) if (i in hit) s = s (s == "" ? "" : " ") p[i]; print s }' "$@"
}

# bring_one FILE WHY
# Add FILE to the sync's missing, and to dep_next to be read in turn, unless
# it is here, not the plugin's, left to the project, of a family kept at the
# builder's generation (the newer helper beside their older script is what
# breaks it), or needs something this project does not have.
# A config file with a default that a brought script reads comes with it,
# unless it is one that switches something on by being there.
bring_one() {
  [ -f "$1" ] && return 0
  case "$config_list" in *" $1 "*) bring_config "$1" "$2"; return 0 ;; esac
  case "$owned_list" in *" $1 "*) ;; *) return 0 ;; esac
  case " $missing " in *" $1 "*) return 0 ;; esac
  case " $kept_all " in *" $1 "*) return 0 ;; esac
  case "
$project_owned
" in *"
$1
"*) return 0 ;; esac
  bo_m=$(applies_marker "$bring_table" "$1")
  [ -z "$bo_m" ] || [ -e "$bo_m" ] || return 0
  missing="$missing $1"; dep_next="$dep_next $1"
  echo "  brings:   $1, which $2 runs"
}

# bring_config FILE WHY: FILE into the sync's defaults.
bring_config() {
  case " $defaults " in *" $1 "*) return 0 ;; esac
  applies_needs | cut -f1 | grep -qxF "$1" && return 0
  case "
$project_owned
" in *"
$1
"*) return 0 ;; esac
  defaults="$defaults $1"
  echo "  brings:   $1 with its defaults, which $2 reads"
}

# bring_walk
# Everything dep_todo loads or calls, and what those do, into missing.
bring_walk() {
  while [ -n "$(printf '%s' "$dep_todo" | tr -d ' ')" ]; do
    dep_next=""
    for bw_p in $dep_todo; do
      [ -f "$tpl/$bw_p" ] || continue
      case "
$project_owned
" in *"
$bw_p
"*) continue ;; esac
      case "$dep_map" in
        *"
$bw_p	"*) deps=${dep_map#*"
$bw_p	"}; deps=${deps%%"
"*} ;;
        *) continue ;;
      esac
      for bw_d in $deps; do bring_one "$bw_d" "$bw_p"; done
    done
    dep_todo=$dep_next
  done
}

# bring_needed
# A workflow or script the sync writes brings the plugin-owned scripts it
# runs, and theirs, whatever feature they belong to: runner-watch.yml runs
# scripts/ci/runner-doctor.sh, which loads doctor-lib.sh, and a project
# that had the workflow but not the doctor was told "0 missing" and then
# had the workflow refused on --apply. A called-only script waits until
# something here, or something written now, calls it. Reads and sets the
# sync's missing and defaults; reads owned, tpl, present, changed, only,
# kept_all and project_owned.
bring_needed() {
  owned_list=" $(owned_paths "$owned" | tr '\n' ' ') "
  bring_table=$(applies_table "$tpl")
  config_list=" $(default_paths "$owned" | tr '\n' ' ') "
  held=""
  if [ -z "$only" ]; then
    bn_keep=""
    bn_called=" $(called_only | tr '\n' ' ') "
    for bn_p in $missing; do
      case "$bn_called" in *" $bn_p "*) held="$held $bn_p" ;; *) bn_keep="$bn_keep $bn_p" ;; esac
    done
    missing=$bn_keep
  fi
  # Every template's scripts, read once.
  dep_map="
$(template_deps "$tpl" $owned_list)
"
  dep_todo="$(printf '%s' "$present" | tr '\n' ' ') $missing"
  bring_walk
  [ -n "$held" ] || return 0
  # The project's own workflows and scripts, then what is to be written.
  bn_files=""
  for bn_p in $(git ls-files '.github/workflows/*.yml' 'scripts/*.sh' 'scripts/*.mjs' 'status/*.sh' 2>/dev/null); do
    [ ! -f "$bn_p" ] || bn_files="$bn_files $bn_p"
  done
  while :; do
    bn_new=""
    for bn_p in $changed $missing; do [ ! -f "$tpl/$bn_p" ] || bn_new="$bn_new $tpl/$bn_p"; done
    bn_hit=" $(called_among "$held" $bn_files $bn_new) "
    dep_next=""; bn_keep=""
    for bn_p in $held; do
      case " $missing " in *" $bn_p "*) continue ;; esac
      case "$bn_hit" in *" $bn_p "*) bring_one "$bn_p" "a script or workflow here" ;; *) bn_keep="$bn_keep $bn_p" ;; esac
    done
    held=$bn_keep
    [ -n "$dep_next" ] || break
    dep_todo=$dep_next
    bring_walk
  done
  [ -z "$held" ] || echo "  uncalled:$held: nothing here calls these, so they are not added; each is added once something does."
}
