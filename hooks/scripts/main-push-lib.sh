# Sourced, never run. Nothing reaches the default branch except through the project's queue: a push that would move
# it is refused in every form (named, refspec, upstream, HEAD, from any folder), and so is a new worktree whose branch
# would follow it. node/main-push.js holds the same rules in the same words. Needs lib.sh (split_commands).

# main_push_calls COMMAND [SUBCOMMANDS]: one line for each "git push", "checkout", "switch" and "worktree" in the
# command (or for each of the subcommands named, an alternation), fields
# split by the unit separator: the subcommand, the folder it runs in (empty: the call's own), a "-c push.default"
# value, and the words after the subcommand.
main_push_calls() {
  split_commands "$1" | awk -v subs="^(${2:-push|checkout|switch|worktree})\$" '
    function abs(p) { return p ~ /^(\/|~|[A-Za-z]:)/ }
    {
      line = $0; gsub(/["'\'']/, "", line)
      n = split(line, t, /[ \t]+/)
      first = t[1]; sub(/.*[\/\\]/, "", first); sub(/\.exe$/, "", first)
      if (first == "cd" && n >= 2) { dir = (abs(t[2]) || dir == "") ? t[2] : dir "/" t[2]; next }
      if (first != "git") next
      d = dir; pd = ""; i = 2
      while (i <= n && t[i] ~ /^-/) {
        if (t[i] == "-C" && i < n) { d = (abs(t[i + 1]) || d == "") ? t[i + 1] : d "/" t[i + 1]; i += 2; continue }
        if (t[i] == "-c" && i < n) { if (t[i + 1] ~ /^push\.default=/) { pd = t[i + 1]; sub(/^[^=]*=/, "", pd) } i += 2; continue }
        i++
      }
      if (t[i] !~ subs) next
      rest = ""; for (j = i + 1; j <= n; j++) rest = rest (rest == "" ? "" : " ") t[j]
      printf "%s\037%s\037%s\037%s\n", t[i], d, pd, rest
    }'
}

# main_push_names DIR REMOTE: the default branch the remote already has (its HEAD, else main and master). A remote with
# no such branch yet has nothing to move: a new project's first push goes through.
main_push_names() {
  mpn=$(git -C "$1" symbolic-ref -q --short "refs/remotes/$2/HEAD" 2>/dev/null); mpn=${mpn#"$2"/}
  for mpn_n in ${mpn:-main master}; do
    ! git -C "$1" rev-parse -q --verify "refs/remotes/$2/$mpn_n" >/dev/null 2>&1 || printf '%s ' "$mpn_n"
  done
}

# main_push_moves BRANCH: success when BRANCH, as a refspec's destination, is one of the names in $mp_names.
main_push_moves() {
  mpm=${1#refs/heads/}; mpm=${mpm#heads/}
  case "$mpm" in '') return 1 ;; *'*'*) return 0 ;; esac
  case " $mp_names " in *" $mpm "*) return 0 ;; esac
  return 1
}

# main_push_reason CWD COMMAND: "push<TAB>CALL" or "worktree<TAB>CALL" for the first call to refuse, else nothing.
# Only a project with the queue script is held to it, read in the folder the call runs in.
main_push_reason() (
  set -f
  case "$2" in *push*|*worktree*) ;; *) return 0 ;; esac
  us=$(printf '\037'); ab_at=""; ab=""; au=""
  calls=$(main_push_calls "$2")
  while IFS=$us read -r sub d pd rest; do
    [ -n "$sub" ] || continue
    at=$1
    case "$d" in '') ;; /*|[A-Za-z]:*) [ ! -d "$d" ] || at=$d ;; *) [ ! -d "$1/$d" ] || at=$1/$d ;; esac
    top=$(git -C "$at" rev-parse --show-toplevel 2>/dev/null) || continue
    case "$sub" in
      checkout|switch)  # the branch a later push in this same command runs on
        new=""; up=""; make=""; track=yes; file=no
        for a in $rest; do
          if [ "$make" = next ]; then new=$a; make=done; continue; fi
          case "$a" in
            -b|-B|-c|-C|--create|--orphan) make=next ;;
            --no-track) track=no ;;
            --) file=yes ;;
            -*) ;;
            *) if [ "$make" = done ]; then case "$a" in origin/*) up=${a#origin/} ;; esac
               elif [ -z "$new" ] && [ "$file" = no ] && git -C "$at" rev-parse -q --verify "refs/heads/$a" >/dev/null 2>&1; then new=$a; fi ;;
          esac
        done
        [ -z "$new" ] || { ab_at=$top; ab=$new; au=""; [ "$track" = no ] || au=$up; }
        continue ;;
    esac
    [ -f "$top/scripts/ci/merge-queue.sh" ] || continue
    branch=$(git -C "$at" symbolic-ref -q --short HEAD 2>/dev/null); up=""
    if [ "$top" = "$ab_at" ]; then branch=$ab; up=$au; fi
    if [ "$sub" = worktree ]; then
      case "$rest" in "add "*) ;; *) continue ;; esac
      mp_names=$(main_push_names "$at" origin); make=""; track=yes; from=""
      for a in $rest; do
        case "$a" in
          -b|-B) make=yes ;;
          --no-track) track=no ;;
          origin/*|refs/remotes/origin/*) main_push_moves "${a##*origin/}" && from=yes ;;
        esac
      done
      [ "$make$track$from" != yesyesyes ] || { printf 'worktree\tgit worktree %s\n' "$rest"; return 0; }
      continue
    fi
    remote=""; specs=""; all=no; dry=no; tags=no; skip=no
    for a in $rest; do
      if [ "$skip" = yes ]; then skip=no; continue; fi
      case "$a" in
        -n|--dry-run) dry=yes ;;
        --all|--mirror|--branches) all=yes ;;
        --tags) tags=yes ;;
        -o|--push-option|--receive-pack|--exec|--repo) skip=yes ;;
        '>'*|[0-9]'>'*|'<'*) break ;;
        -*) ;;
        *) if [ -z "$remote" ]; then remote=$a; else specs="$specs $a"; fi ;;
      esac
    done
    [ "$dry" = no ] || continue
    [ -n "$remote" ] || remote=$(git -C "$at" config "branch.$branch.remote" 2>/dev/null)
    git -C "$at" remote get-url "${remote:-origin}" >/dev/null 2>&1 || remote=origin  # an address in place of a name
    remote=${remote:-origin}
    mp_names=$(main_push_names "$at" "$remote")
    [ -n "$mp_names" ] || continue
    hit=""
    [ "$all" = no ] || hit=yes
    if [ -z "$specs" ] && [ "$tags$all" = nono ]; then
      specs=$(git -C "$at" config --get-all "remote.$remote.push" 2>/dev/null | tr '\n' ' ')
      if [ -z "$specs" ]; then
        [ -n "$pd" ] || pd=$(git -C "$at" config push.default 2>/dev/null)
        case "$pd" in
          nothing) ;;
          matching) hit=yes ;;
          upstream|tracking) [ -n "$up" ] || up=$(git -C "$at" config "branch.$branch.merge" 2>/dev/null); ! main_push_moves "$up" || hit=yes ;;
          *) ! main_push_moves "$branch" || hit=yes ;;
        esac
      fi
    fi
    for r in $specs; do
      r=${r#+}
      case "$r" in
        :) hit=yes; continue ;;
        *:*) dst=${r#*:} ;;
        *) dst=$r ;;
      esac
      case "$dst" in HEAD|@) dst=$branch ;; esac
      ! main_push_moves "$dst" || hit=yes
    done
    [ -z "$hit" ] || { printf 'push\tgit push%s\n' "${rest:+ $rest}"; return 0; }
  done <<EOF
$calls
EOF
  return 0
)

# main_push_words KIND CALL: what the hook says.
main_push_words() {
  case "$1" in
    worktree) printf '%s\n' "Blocked \`$2\` because the new branch would follow main, so a later bare push could move main; add \`--no-track\`, as in \`git worktree add --no-track -b task-name path origin/main\`." ;;
    *) printf '%s\n' "Blocked \`$2\` because it would move main directly, and nothing reaches main except through the queue, which runs the checks first; commit on a branch of your own, push it with \`git push -u origin HEAD\` from that branch, and open a pull request." ;;
  esac
}
