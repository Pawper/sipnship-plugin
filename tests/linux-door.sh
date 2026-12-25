#!/bin/sh
# The door to the machine's own Linux, for the suite's blocks.
# Sourced by tests/run.sh; written so the quick checks before a push and the
# drive can source it too.
#
# Windows starts the thousands of small processes a block makes slowly; the
# Linux beside it (WSL) starts them 15 to 25 times faster. So on a Windows
# machine that has one, a block is tried there first: the same block files and
# the same scripts, run from a copy of the working tree as it stands (edited
# and new files included). The usual way is the judge: a block that passes in
# Linux is passed; a block that fails there, or cannot run there, is run again
# the usual way, and that run is the block's result. Where there is no Linux
# (every other machine, and the build machines) the door says so in one line
# and everything runs as it always did.
#
# Nobody installs or sets up anything. SIPNSHIP_TEST_PLACE=usual forces the
# usual way (anything else, or nothing, lets the door look). The look is
# bounded (SIPNSHIP_DOOR_PROBE_SECONDS, 15 by default: a Linux that has been idle starts again in a few seconds) and made once a run;
# the deciding is kept in SIPNSHIP_DOOR_DISTRO for the runs this one starts.

# A Node that a version manager installed is on the path of a person's own shell there, never of a command started
# from Windows, so the newest one it holds is put on the path. Sent as text, to the look and to the run alike.
DOOR_PATH_LINES='command -v node >/dev/null 2>&1 || {
  door_node=$(ls -d "$HOME"/.nvm/versions/node/v*/bin/node 2>/dev/null | sort -V | tail -n 1)
  [ -z "$door_node" ] || { PATH=${door_node%/node}:$PATH; export PATH; }
}'

# door_place: succeeds, with the distribution's name in SIPNSHIP_DOOR_DISTRO,
# when the machine has a Linux the door can use. Says one line when it is a
# Windows machine with none.
door_place() {
  [ "${SIPNSHIP_TEST_PLACE:-auto}" = usual ] && return 1
  if [ -n "${SIPNSHIP_DOOR_DISTRO+x}" ]; then [ -n "$SIPNSHIP_DOOR_DISTRO" ]; return; fi
  SIPNSHIP_DOOR_DISTRO=
  export SIPNSHIP_DOOR_DISTRO
  case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ;; *) return 1 ;; esac
  command -v wsl.exe >/dev/null 2>&1 || return 1
  command -v timeout >/dev/null 2>&1 || return 1
  dp_b=${SIPNSHIP_DOOR_PROBE_SECONDS:-15}
  # wsl.exe prints its names in UTF-16; with no distribution it prints a
  # sentence, which no name check lets through.
  dp_list=$(timeout -k 1 "$dp_b" wsl.exe -l -q </dev/null 2>/dev/null | tr -d '\0\r')
  dp_d=
  for dp_n in $(printf '%s\n' "$dp_list" | tr ' ' '?'); do
    case "$dp_n" in *'?'*|docker-desktop*) continue ;; esac
    printf '%s' "$dp_n" | grep -Eq '^[A-Za-z0-9._-]+$' || continue
    dp_d=$dp_n; break
  done
  if [ -z "$dp_d" ]; then
    printf 'tests: no Linux beside Windows here; every block runs the usual way\n'
    return 1
  fi
  # One start of that Linux, with the three tools the copy needs.
  # The look is read by that Linux from its input: wsl.exe would expand a dollar written on its command line.
  dp_got=$(printf '%s\nfor t in git tar mktemp node; do command -v "$t"; done\n' "$DOOR_PATH_LINES" | MSYS_NO_PATHCONV=1 timeout -k 1 "$dp_b" wsl.exe -d "$dp_d" -- sh -s 2>/dev/null | tr -d '\r')
  if [ "$(printf '%s\n' "$dp_got" | grep -c '/\(git\|tar\|mktemp\)$')" -ne 3 ]; then
    printf 'tests: the Linux here (%s) did not answer in %ss or lacks git; every block runs the usual way\n' "$dp_d" "$dp_b"
    return 1
  fi
  # Whether that Linux has node on the path its shell uses: decided here, once.
  SIPNSHIP_DOOR_NODE=no
  printf '%s
' "$dp_got" | grep -q '/node$' && SIPNSHIP_DOOR_NODE=yes
  export SIPNSHIP_DOOR_NODE
  SIPNSHIP_DOOR_DISTRO=$dp_d
  return 0
}

# door_try ROOT DIR COUNT: (DIR/names holds one "N NAME" line a block to try, COUNT of them) copy the working tree, run the blocks in the
# Linux, and leave in DIR, for block number N, N.log (its output) and N.rc (its
# exit code). A block with no N.rc did not run there. Fails when nothing could
# be tried at all.
door_try() {
  dt_root=$1; dt_dir=$2; dt_count=$3
  dt_top=$(git -C "$dt_root" rev-parse --show-toplevel 2>/dev/null) || return 1
  dt_top=$(cd "$dt_top" && pwd); dt_root=$(cd "$dt_root" && pwd)
  if [ "$dt_root" = "$dt_top" ]; then dt_rel=.; else dt_rel=${dt_root#"$dt_top"/}; fi
  printf '%s' "$dt_rel" | grep -Eq '^[A-Za-z0-9._/-]+$' || return 1
  # The tree as it stands: tracked files that still exist, and new files git
  # does not ignore; never a folder entry (a nested repository is one).
  git -C "$dt_top" ls-files -z --cached --others --exclude-standard | grep -zv '/$' | sort -z > "$dt_dir/all.z"
  git -C "$dt_top" ls-files -z --deleted | sort -z > "$dt_dir/gone.z"
  comm -z -23 "$dt_dir/all.z" "$dt_dir/gone.z" > "$dt_dir/list.z"
  ( cd "$dt_top" && tar --force-local --null -c -T "$dt_dir/list.z" -f "$dt_dir/copy.tar" ) 2>/dev/null || return 1
  # DOOR_INNER: the inner script of an installed plugin, when the tree is a project's and holds none of its own.
  cp "${DOOR_INNER:-$dt_root/tests/linux-door-inner.sh}" "$dt_dir/inner.sh" || return 1
  printf '%s\n' "$DOOR_PATH_LINES" > "$dt_dir/path.sh" || return 1
  dt_secs=$(( 120 + 120 * dt_count )); [ "$dt_secs" -gt 1800 ] && dt_secs=1800
  [ -z "${DOOR_SECONDS:-}" ] || dt_secs=$DOOR_SECONDS
  # DOOR_HISTORY=yes: the copy gets the repository's own history, refs and index, not one made-up commit.
  [ "${DOOR_HISTORY:-}" != yes ] || door_history "$dt_top" "$dt_dir" || return 1
  ( cd "$dt_dir" && MSYS_NO_PATHCONV=1 timeout -k 5 "$dt_secs" wsl.exe -d "$SIPNSHIP_DOOR_DISTRO" -- \
      sh ./inner.sh ./copy.tar ./names "$dt_rel" ) </dev/null > "$dt_dir/out" 2>/dev/null
  tr -d '\r' < "$dt_dir/out" | awk -v dir="$dt_dir" '
    /^@@door-begin [0-9]+$/ { n = $2; out = dir "/" n ".log"; printf "" > out; have = 0; next }
    /^@@door-end [0-9]+ [0-9]+( [0-9]+)?$/ {
      if (have && prev != "") print prev > out
      if (NF > 3) { print $4 > (dir "/" $2 ".secs"); close(dir "/" $2 ".secs") }
      print $3 > (dir "/" $2 ".rc"); close(dir "/" $2 ".rc"); close(out); out = ""; have = 0; next }
    out != "" { if (have) print prev > out; prev = $0; have = 1 }'
  ls "$dt_dir"/*.rc >/dev/null 2>&1
}

# door_run_script ROOT COMMAND: run one script of the working tree in the machine's Linux, from a copy of the tree as it
# stands (the way a block is); COMMAND is the text a shell runs from the tree's root, such as "sh scripts/ci/x.sh".
# Prints its output; the exit code is the script's own. Returns 98, having run nothing, when there is no Linux to use or
# it could not run there, so the caller runs the script the usual way, as before.
door_run_script() {
  ds_root=$1; ds_cmd=$2
  door_place || return 98
  ds_dir=$(mktemp -d) || return 98
  printf '1 !%s\n' "$ds_cmd" > "$ds_dir/names"
  if ! door_try "$ds_root" "$ds_dir" 1 || [ ! -f "$ds_dir/1.rc" ]; then rm -rf "$ds_dir"; return 98; fi
  cat "$ds_dir/1.log"; ds_rc=$(cat "$ds_dir/1.rc"); rm -rf "$ds_dir"
  return "$ds_rc"
}

# door_names_node ROOT NAME: succeeds when the block's own text, or a file it
# sources from ROOT/tests, names node (a plain word search: a block that only
# mentions node in a comment loses nothing but time).
door_names_node() {
  dn_text=$(suite_text "$1/tests/run.sh" 2>/dev/null | block_script "$2")
  # The prelude every block carries is not the block's own: look from its section line on.
  dn_own=$(printf '%s\n' "$dn_text" | awk '/^section /{ on = 1 } on')
  printf '%s\n' "$dn_own" | grep -Eqw 'node|npx' && return 0
  printf '%s\n' "$dn_own" | grep -Eq '\.(mjs|cjs)\b' && return 0
  for dn_f in $(printf '%s\n' "$dn_own" | sed -n 's|^[[:space:]]*\. "\$root/tests/\([^"]*\)".*|\1|p'); do
    grep -Eqw 'node|npx' "$1/tests/$dn_f" 2>/dev/null && return 0
  done
  return 1
}

# door_why LOG: why a block's run in Linux does not count, in a few words.
door_why() {
  if ! grep -Eq '^[0-9]+ passed, [0-9]+ failed' "$1"; then
    if grep -q 'node: .*not found' "$1"; then echo 'that Linux has no Node'; else echo 'it could not finish there'; fi
  elif grep -q 'node: .*not found' "$1"; then echo 'that Linux has no Node'
  else echo "$(grep -c '^FAIL ' "$1") checks differ there"; fi
}

# door_run_blocks ROOT KIND NAME...: run the blocks, in Linux first. KIND is
# "block" (one block; its output and exit code are the block's own) or "part"
# (one summary for all). The caller defines door_usual_block NAME, which runs
# a block the usual way, and sets fail_fast. Returns 98, having run nothing,
# when the Linux could not be used at all, so the caller runs it all the usual
# way as before.
door_run_blocks() {
  dr_root=$1; dr_kind=$2; shift 2
  dr_dir=$(mktemp -d) || return 98
  # A block that names node is not tried in a Linux without it: a pass there
  # would step its own checks aside, and a pass is never a weaker pass.
  : > "$dr_dir/names"; dr_i=0; dr_tried=0
  for dr_name in "$@"; do
    dr_i=$((dr_i + 1))
    if [ "${SIPNSHIP_DOOR_NODE:-no}" != yes ] && door_names_node "$dr_root" "$dr_name"; then
      : > "$dr_dir/$dr_i.nonode"
    else
      dr_tried=$((dr_tried + 1)); printf '%s %s\n' "$dr_i" "$dr_name" >> "$dr_dir/names"
    fi
  done
  if [ "$dr_tried" -gt 0 ] && ! door_try "$dr_root" "$dr_dir" "$dr_tried"; then
    printf 'tests: the Linux here could not run these blocks; the usual way runs them\n'
    return 98
  fi
  dr_i=0; dr_usual=0; dr_pass=0; dr_fail=0; dr_rc=0; dr_whys=; dr_t=$(date +%s)
  for dr_name in "$@"; do
    dr_i=$((dr_i + 1))
    dr_out=$dr_dir/$dr_i.out
    dr_ok=no
    if [ -f "$dr_dir/$dr_i.rc" ] && [ "$(cat "$dr_dir/$dr_i.rc")" = 0 ] \
       && grep -Eq '^[0-9]+ passed, [0-9]+ failed' "$dr_dir/$dr_i.log"; then dr_ok=yes; fi
    if [ "$dr_ok" = yes ]; then
      printf 'tests: "%s" ran in Linux (%s)\n' "$dr_name" "$SIPNSHIP_DOOR_DISTRO" > "$dr_out"
      cat "$dr_dir/$dr_i.log" >> "$dr_out"
    else
      dr_usual=$((dr_usual + 1))
      if [ -f "$dr_dir/$dr_i.nonode" ]; then dr_w='that Linux has no Node'
      elif [ -f "$dr_dir/$dr_i.log" ]; then dr_w=$(door_why "$dr_dir/$dr_i.log"); else dr_w='it did not run there'; fi
      dr_whys="${dr_whys:+$dr_whys
}$dr_w"
      printf 'tests: "%s" runs the usual way (%s)\n' "$dr_name" "$dr_w" > "$dr_out"
      # A difference is shown, never hidden: the first checks that failed there, set apart from the block's own result.
      if [ -f "$dr_dir/$dr_i.log" ]; then
        grep '^FAIL ' "$dr_dir/$dr_i.log" | head -n 5 | sed 's/^FAIL  /tests:   differs in Linux: /' >> "$dr_out"
      fi
      door_usual_block "$dr_name" >> "$dr_out"
      echo "$?" > "$dr_dir/$dr_i.urc"
    fi
    if [ "$dr_kind" = block ]; then
      cat "$dr_out"
      if [ "$dr_ok" = yes ]; then dr_rc=0; else dr_rc=$(cat "$dr_dir/$dr_i.urc"); fi
      return "$dr_rc"
    fi
    # A part: each block's own summary becomes part of one.
    dr_sum=$(grep -E '^[0-9]+ passed, [0-9]+ failed' "$dr_out" | tail -n 1)
    dr_p=$(printf '%s' "$dr_sum" | awk '{ print $1 }'); dr_f=$(printf '%s' "$dr_sum" | awk '{ print $3 }')
    dr_pass=$((dr_pass + ${dr_p:-0})); dr_fail=$((dr_fail + ${dr_f:-0}))
    grep -Ev '^(total  [0-9]+s over |[0-9]+ passed, [0-9]+ failed)' "$dr_out"
    if [ "$dr_ok" != yes ] && [ "$(cat "$dr_dir/$dr_i.urc")" != 0 ]; then
      dr_rc=1
      if [ "$fail_fast" = yes ]; then break; fi
    fi
  done
  dr_sumwhy=$(printf '%s\n' "$dr_whys" | awk 'NF { if (!($0 in c)) o[++k] = $0; c[$0]++ } END { for (i = 1; i <= k; i++) printf "%s%s%s", (i > 1 ? "; " : ""), o[i], (c[o[i]] > 1 ? " (x" c[o[i]] ")" : "") }')
  printf '\ntests: %s of %s blocks ran the usual way%s\n' "$dr_usual" "$#" "${dr_sumwhy:+ ($dr_sumwhy)}"
  printf '\ntotal  %ss over %s blocks\n' "$(( $(date +%s) - dr_t ))" "$dr_i"
  printf '\n%s passed, %s failed%s\n' "$dr_pass" "$dr_fail" "$([ "$dr_rc" != 0 ] && [ "$fail_fast" = yes ] && echo ' (stopped early)')"
  return "$dr_rc"
}
