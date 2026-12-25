section 'the quick checks before a push try the Linux beside Windows first'
# checks-local.sh in a small repository of Maya's rooftop-garden app that holds the door, with a stand-in wsl.exe and
# uname on the path (the stand-in's "Linux" is this machine's own sh, on a copy of the tree).
cl_d=$(mktemp -d); cl_bin=$cl_d/bin; cl_r=$cl_d/repo
mkdir -p "$cl_bin" "$cl_r/plugin/tests" "$cl_r/scripts/ci" "$cl_r/.github/workflows"
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$cl_bin/uname"
cat > "$cl_bin/wsl.exe" <<'CLEOF'
#!/bin/sh
if [ "$1" = -l ]; then printf 'U\000b\000u\000n\000t\000u\000\n\000'; exit 0; fi
shift 2; [ "$1" = -- ] && shift
[ "$1 $2" = "sh -s" ] && { cat >/dev/null; printf '/usr/bin/git\n/usr/bin/tar\n/usr/bin/mktemp\n/usr/bin/node\n'; exit 0; }
exec "$@"
CLEOF
# The door's inner script turns the repository's Windows path into a Linux one there; this machine's sh reads it as it is.
printf '#!/bin/sh\nprintf "%%s\\n" "$2"\n' > "$cl_bin/wslpath"
chmod +x "$cl_bin/uname" "$cl_bin/wsl.exe" "$cl_bin/wslpath"
cp "$root/tests/linux-door.sh" "$root/tests/linux-door-inner.sh" "$root/tests/linux-door-checks.sh" "$cl_r/plugin/tests/"
cp "$root/templates/scripts/ci/checks-local.sh" "$root/templates/scripts/ci/checks-local-lib.sh" "$cl_r/scripts/ci/"
{
  printf 'jobs:\n  checks:\n    steps:\n'
  for cl_s in history differs tool installed; do
    printf '      - name: Fail when %s\n        run: sh scripts/ci/%s.sh\n' "$cl_s" "$cl_s"
  done
} > "$cl_r/.github/workflows/ci.yml"
# Each script writes where it ran, outside the tree, so the runs can be read back.
cl_ran="printf '%s %s\\\\n' \"\${0##*/}\" \"\$(git log --format=%s -1 \"\$BASE\")\" >> \"$cl_d/ran\""
printf '%b\n' "$cl_ran" > "$cl_r/scripts/ci/history.sh"
printf '%b\n[ -f HERE ]\n' "$cl_ran" > "$cl_r/scripts/ci/differs.sh"
printf '%b\ngh api x >/dev/null 2>&1 || :\n' "$cl_ran" > "$cl_r/scripts/ci/tool.sh"
printf '%b\n[ -d node_modules ] || :\n' "$cl_ran" > "$cl_r/scripts/ci/installed.sh"
printf 'HERE\n.scratch/\n' > "$cl_r/.gitignore"
( cd "$cl_r" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false \
  && git add -A && git commit -q -m 'the garden beds' && git checkout -q -b water && git commit -q --allow-empty -m water && : > HERE ) >/dev/null 2>&1
printf '#!/bin/sh\nexit 0\n' > "$cl_bin/gh"; chmod +x "$cl_bin/gh"
cl_out=$( unset SIPNSHIP_DOOR_DISTRO CLAUDE_PLUGIN_ROOT GITHUB_ACTIONS CHECKS_LOCAL_SECONDS CHECKS_LOCAL_RUNNING
  cd "$cl_r" && PATH=$cl_bin:$PATH SIPNSHIP_TEST_PLACE=auto SIPNSHIP_DOOR_PROBE_SECONDS=600 CHECKS_LOCAL_LINUX_SECONDS=600 \
  CHECKS_LOCAL_OFFLINE=1 CHECKS_LOCAL_NOCACHE=1 sh scripts/ci/checks-local.sh main 2>&1 )
cl_times() { grep -c "^$1.sh the garden beds\$" "$cl_d/ran"; }
eq "every check passes" "yes" "$(printf '%s\n' "$cl_out" | grep -q '^Quick checks passed: 4 steps' && echo yes)"
eq "one that passes in Linux, reading the repository's own history there, is not run again" "1" "$(cl_times history)"
eq "one that differs there is run again here, and that run judges" "2" "$(cl_times differs)"
eq "one that calls a tool the Linux may lack is run again here" "2" "$(cl_times tool)"
eq "one that reads installed packages is only run here" "1" "$(cl_times installed)"
eq "the run says how many passed there" "1" "$(printf '%s\n' "$cl_out" | grep -c '^1 steps passed in the Linux on this machine')"

# The same in a project that installed the plugin: its tree holds no door, so the installed plugin's own copy (its inner
# script too) is used, and a check that could pass there only by having checked nothing is still run here.
ip_d=$(mktemp -d); ip_bin=$ip_d/bin; ip_r=$ip_d/repo; ip_p=$ip_d/installed
mkdir -p "$ip_bin" "$ip_r/scripts/ci" "$ip_r/.github/workflows" "$ip_p/tests" "$ip_p/hooks"
cp "$cl_bin/uname" "$cl_bin/wsl.exe" "$cl_bin/wslpath" "$cl_bin/gh" "$ip_bin/"
cp "$root/tests/linux-door.sh" "$root/tests/linux-door-inner.sh" "$root/tests/linux-door-checks.sh" "$ip_p/tests/"
printf '{"hooks":{"PreToolUse":[{"id":"pre-bash","timeout": 700}]}}\n' > "$ip_p/hooks/hooks.json"
cp "$root/templates/scripts/ci/checks-local.sh" "$root/templates/scripts/ci/checks-local-lib.sh" "$ip_r/scripts/ci/"
{
  printf 'jobs:\n  checks:\n    steps:\n'
  for ip_s in history differs tool installed; do
    printf '      - name: Fail when %s\n        run: sh scripts/ci/%s.sh\n' "$ip_s" "$ip_s"
  done
} > "$ip_r/.github/workflows/ci.yml"
ip_ran="printf '%s %s\\\\n' \"\${0##*/}\" \"\$(git log --format=%s -1 \"\$BASE\")\" >> \"$ip_d/ran\""
printf '%b\n' "$ip_ran" > "$ip_r/scripts/ci/history.sh"
printf '%b\n[ -f HERE ]\n' "$ip_ran" > "$ip_r/scripts/ci/differs.sh"
printf '%b\ngh api x >/dev/null 2>&1 || :\n' "$ip_ran" > "$ip_r/scripts/ci/tool.sh"
printf '%b\n[ -d node_modules ] || :\n' "$ip_ran" > "$ip_r/scripts/ci/installed.sh"
printf 'HERE\n.scratch/\n' > "$ip_r/.gitignore"
( cd "$ip_r" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false \
  && git add -A && git commit -q -m 'the garden beds' && git checkout -q -b water && git commit -q --allow-empty -m water && : > HERE ) >/dev/null 2>&1
ip_out=$( unset SIPNSHIP_DOOR_DISTRO GITHUB_ACTIONS CHECKS_LOCAL_SECONDS CHECKS_LOCAL_RUNNING
  cd "$ip_r" && CLAUDE_PLUGIN_ROOT=$ip_p PATH=$ip_bin:$PATH SIPNSHIP_TEST_PLACE=auto SIPNSHIP_DOOR_PROBE_SECONDS=600 CHECKS_LOCAL_LINUX_SECONDS=600 \
  CHECKS_LOCAL_OFFLINE=1 CHECKS_LOCAL_NOCACHE=1 sh scripts/ci/checks-local.sh main 2>&1 )
ip_times() { grep -c "^$1.sh the garden beds\$" "$ip_d/ran"; }
eq "every check passes" "yes" "$(printf '%s\n' "$ip_out" | grep -q '^Quick checks passed: 4 steps' && echo yes)"
eq "one that passes in Linux through the installed door is not run again" "1" "$(ip_times history)"
eq "one that differs there is run again here" "2" "$(ip_times differs)"
eq "one that calls a tool the Linux may lack is run again here, never passed unchecked" "2" "$(ip_times tool)"
eq "one that reads installed packages is only run here" "1" "$(ip_times installed)"
rm -rf "$ip_d" "$cl_d"
