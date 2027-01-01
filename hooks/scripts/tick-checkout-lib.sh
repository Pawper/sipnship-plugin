# Sourced, never run. In a drive tick (SIPNSHIP_RUNNER_WAKE=1) every agent works in its own worktree (#7237):
# nothing is edited, committed or switched in the main checkout, which they would share, and nothing is committed on
# the default branch in any folder. node/tick-checkout.js holds the Bash rules in the same words.
# Needs lib.sh and main-push-lib.sh (main_push_calls).

tick_on() { [ "${SIPNSHIP_RUNNER_WAKE:-}" = 1 ]; }

tick_common() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; }

# tick_main DIR ROOT: success when DIR is in the main checkout of the session's own repository (ROOT's).
tick_main() {
  tm_common=$(tick_common "$1"); [ -n "$tm_common" ] || return 1
  [ "$tm_common" = "$(tick_common "$2")" ] || return 1
  [ "$(git -C "$1" rev-parse --path-format=absolute --git-dir 2>/dev/null)" = "$tm_common" ]
}

# tick_bash_reason CWD ROOT COMMAND: the first git call to refuse, as "git SUB ...", else nothing. A folder that
# cannot be read from the words (a variable, one the same command makes) is let through.
tick_bash_reason() (
  set -f
  tick_on || return 0
  case "$3" in *git*) ;; *) return 0 ;; esac
  us=$(printf '\037')
  calls=$(main_push_calls "$3" 'commit|checkout|switch|merge|rebase|reset|cherry-pick|revert|am|apply|pull|restore|rm|mv|add|stash')
  while IFS=$us read -r sub d pd rest; do
    [ -n "$sub" ] || continue
    at=$1
    case "$d" in '') ;; /*|[A-Za-z]:*) [ -d "$d" ] || continue; at=$d ;; *) [ -d "$1/$d" ] || continue; at=$1/$d ;; esac
    case " $rest " in *" --abort "*|*" --quit "*) continue ;; esac
    case "$sub" in
      stash) case "$rest" in list|list\ *|show|show\ *) continue ;; esac ;;
      apply) case " $rest " in *" --check "*|*" --stat "*|*" --numstat "*|*" --summary "*) continue ;; esac ;;
      add|rm|mv) case " $rest " in *" -n "*|*" --dry-run "*) continue ;; esac ;;
    esac
    if tick_main "$at" "$2"; then printf 'git %s%s\n' "$sub" "${rest:+ $rest}"; return 0; fi
    if [ "$sub" = commit ] && [ "$(tick_common "$at")" = "$(tick_common "$2")" ]; then
      def=$(git -C "$at" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null); def=${def#origin/}
      [ "$(git -C "$at" symbolic-ref -q --short HEAD 2>/dev/null)" != "${def:-main}" ] || { printf 'git %s%s\n' "$sub" "${rest:+ $rest}"; return 0; }
    fi
  done <<EOF
$calls
EOF
  return 0
)

# tick_edit_reason ROOT FILE: FILE's path in the main checkout when an edit of it is refused, else nothing. Ignored
# files and .scratch/ are notes and probes, not the project, and go through.
tick_edit_reason() (
  tick_on || return 0
  file=$(printf '%s' "$2" | tr '\\' '/' | sed 's#//*#/#g')
  at=${file%/*}
  while [ -n "$at" ] && [ ! -d "$at" ]; do case "$at" in */*) at=${at%/*} ;; *) return 0 ;; esac; done
  [ -n "$at" ] || return 0
  tick_main "$at" "$1" || return 0
  top=$(git -C "$at" rev-parse --show-toplevel 2>/dev/null); [ -n "$top" ] || return 0
  rel=$(git -C "$at" rev-parse --show-prefix 2>/dev/null)
  rest=${file#"$at"/}
  rel=$rel$rest
  case "$rel" in .scratch/*) return 0 ;; esac
  ! git -C "$top" check-ignore -q -- "$rel" 2>/dev/null || return 0
  printf '%s\n' "$rel"
)

tick_bash_words() {
  printf '%s\n' "Blocked \`$1\` because every agent of a tick works in its own worktree, and this would change the main checkout or commit on main; run it in your worktree (the one your brief names, made by \`sh \"\$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh\" ISSUE words\`), with \`git -C PATH ...\` or \`cd PATH && git ...\`."
}

tick_edit_words() {
  printf '%s\n' "Blocked an edit of \`$1\` in the main checkout because every agent of a tick works in its own worktree; edit the file in your worktree (the one your brief names). Notes and probes go in .scratch/."
}
