section 'the rules apply only in a project that was set up'
# Every hook hooks.json registers, run in a folder that is not set up, passes
# silently with input a project would refuse; the same input in a set-up folder
# is still refused, and so is a worktree of a set-up folder (issue 4473).
su_base=$(mktemp -d)
su_in() { # the one event: a delete, a forced push, no description, an agent with no model, a generated page
  printf '{"session_id":"s1","cwd":"%s","tool_name":"%s","tool_input":{"command":"rm -rf beds && git push --force","prompt":"water the beds","file_path":"STATUS.md"}}' "$1" "$2"
}
# su_run DIR TOOLNAME: every registered command once; prints "COMMAND rc output-size" lines.
su_run() {
  grep '"command": ' "$root/hooks/hooks.json" | sed 's/.*"command": "//; s/",\{0,1\}$//; s/\\"/"/g' | while IFS= read -r su_c; do
    su_c=$(printf '%s' "$su_c" | sed "s|\${CLAUDE_PLUGIN_ROOT}|$root|g")
    su_o=$(su_in "$1" "$2" | (cd "$1" && CLAUDE_PROJECT_DIR="$1" sh -c "$su_c" 2>&1); echo "rc=$?")
    printf '%s\n' "$su_o" | tr '\n' ' '; printf '\n'
  done
}
su_quiet() { su_run "$1" "$2" | grep -vc '^rc=0 $'; }

su_empty="$su_base/empty"; mkdir -p "$su_empty"
su_plain="$su_base/plain"; mkdir -p "$su_plain"; git -C "$su_plain" init -q 2>/dev/null; : > "$su_plain/untracked.txt"
su_hooks=$(grep -c '"command": ' "$root/hooks/hooks.json")
eq "the test sees every registered hook" "yes" "$([ "$su_hooks" -ge 15 ] && echo yes || echo "$su_hooks")"
su_tool=Agent
eq "an empty folder: every hook passes silently" "0" "$(su_quiet "$su_empty" "$su_tool")"
eq "a plain git repository with no setup: every hook passes silently" "0" "$(su_quiet "$su_plain" "$su_tool")"
eq "nothing is written into a folder that is not set up" "untracked.txt" "$(ls -A "$su_plain" | grep -v '^\.git$')"

su_set="$su_base/set"; mkdir -p "$su_set"; git -C "$su_set" init -q 2>/dev/null
mkdir -p "$su_set/.claude"; printf 'STATUS.md\n' > "$su_set/.claude/generated-pages.txt"
su_refused() { su_run "$1" "$2" | grep -c 'rc=2'; }
eq "a set-up project: the same input is still refused" "yes" "$([ "$(su_refused "$su_set" Agent)" -ge 2 ] && echo yes || echo no)"

# Each older file the setup left counts, one at a time.
for su_f in numbering.txt session-brief.json project-drive.json rules.txt; do
  su_old="$su_base/old-$su_f"; mkdir -p "$su_old/.claude"; git -C "$su_old" init -q 2>/dev/null; : > "$su_old/.claude/$su_f"
  eq "a project set up with only $su_f is still refused" "yes" "$([ "$(su_refused "$su_old" Agent)" -ge 1 ] && echo yes || echo no)"
done

# A worktree of a set-up project, and a folder inside it, count as set up.
su_main="$su_base/main"; mkdir -p "$su_main/.claude" "$su_main/beds"
git -C "$su_main" init -q 2>/dev/null; : > "$su_main/.claude/session-brief.json"; : > "$su_main/beds/a.txt"
git -C "$su_main" -c user.email=a@b -c user.name=n add beds 2>/dev/null
git -C "$su_main" -c user.email=a@b -c user.name=n commit -q -m start 2>/dev/null
git -C "$su_main" worktree add -q "$su_base/tree" -b side 2>/dev/null
eq "the worktree itself does not hold the marker" "no" "$([ -f "$su_base/tree/.claude/session-brief.json" ] && echo yes || echo no)"
eq "a worktree of a set-up project is still refused" "yes" "$([ "$(su_refused "$su_base/tree" Agent)" -ge 1 ] && echo yes || echo no)"
eq "a folder inside a set-up project is still refused" "yes" "$([ "$(su_refused "$su_main/beds" Agent)" -ge 1 ] && echo yes || echo no)"
