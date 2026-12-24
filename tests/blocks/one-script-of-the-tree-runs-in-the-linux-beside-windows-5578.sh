section 'one script of the working tree runs in the Linux beside Windows, from a copy of the tree as it stands'
# The door's door_run_script with a stand-in wsl.exe and uname on the path (the stand-in's "Linux" is this machine's own sh).
ls_d=$(mktemp -d); ls_bin=$ls_d/bin; mkdir -p "$ls_bin" "$ls_d/repo/plugin/tests" "$ls_d/repo/scripts"
cat > "$ls_bin/uname" <<'LSEOF'
#!/bin/sh
echo MINGW64_NT-10.0
LSEOF
cat > "$ls_bin/wsl.exe" <<'LSEOF'
#!/bin/sh
if [ "$1" = -l ]; then
  [ "$LS_WSL" = none ] && { echo "Windows Subsystem for Linux has no installed distributions."; exit 1; }
  printf 'U\000b\000u\000n\000t\000u\000\n\000'; exit 0
fi
shift 2; [ "$1" = -- ] && shift
[ "$1 $2" = "sh -s" ] && { cat >/dev/null; printf '/usr/bin/git\n/usr/bin/tar\n/usr/bin/mktemp\n/usr/bin/node\n'; exit 0; }
exec "$@"
LSEOF
chmod +x "$ls_bin/uname" "$ls_bin/wsl.exe"
cp "$root/tests/linux-door-inner.sh" "$ls_d/repo/plugin/tests/"
printf '#!/bin/sh\nprintf "%%s\n" "$(cat data.txt)"\n[ -f ONLY-HERE ] && echo here || echo copy\nexit 3\n' > "$ls_d/repo/scripts/x.sh"
printf 'ONLY-HERE\n' > "$ls_d/repo/.gitignore"; printf 'old\n' > "$ls_d/repo/data.txt"
( cd "$ls_d/repo" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false \
  && git add -A && git commit -q -m base && printf 'edited\n' > data.txt && : > ONLY-HERE )
ls_run() { ( unset SIPNSHIP_DOOR_DISTRO; SIPNSHIP_TEST_PLACE=${LS_PLACE:-auto}; PATH=$ls_bin:$PATH; LS_WSL=$1; SIPNSHIP_DOOR_PROBE_SECONDS=600; export SIPNSHIP_TEST_PLACE LS_WSL SIPNSHIP_DOOR_PROBE_SECONDS
  door_run_script "$ls_d/repo/plugin" "sh scripts/x.sh" 2>&1; echo "rc=$?" ); }
ls_o=$(ls_run ok)
eq "the script runs there from the tree as it stands, its output shown and its exit code kept" "edited copy 3" "$(printf '%s\n' "$ls_o" | grep -v '^$' | tr '\n' ' ' | sed 's/ *rc=/ /;s/ *$//' | sed 's/ 3$/ 3/' | awk '{print $1, $2, $3}' | sed 's/rc=//')"
ls_o=$(ls_run none)
eq "with no Linux it runs nothing and says so by 98, so the caller runs it the usual way" "yes" "$(printf '%s\n' "$ls_o" | grep -q '^rc=98$' && echo yes)"
ls_o=$(LS_PLACE=usual ls_run ok)
eq "the usual-way switch runs nothing there" "yes" "$(printf '%s\n' "$ls_o" | grep -q '^rc=98$' && echo yes)"
rm -rf "$ls_d"
