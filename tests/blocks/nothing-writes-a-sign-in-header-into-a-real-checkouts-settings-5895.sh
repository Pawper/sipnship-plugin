section 'nothing writes a sign-in header into a real checkout'"'"'s git settings (#5895)'
# A sign-in header kept in a checkout's own settings overrides every sign-in git would use, for every worktree of it, so
# a script or test that sets one must pass it for one call (git -c, or the environment), or write it only inside a folder
# it made for itself. Maya's rooftop-garden repository is the sample used below.
# A write is a line with git's config command naming a header key (extraheader), or a credential key with no --global or
# --system, that is not a read, an unset or a listing. It is allowed only in a test, aimed with -C at a folder the test made
# (a variable other than the suite's own root).
hw_scan() {  # FILE...: prints "file:line: text" for each write that is not allowed
  [ "$#" -gt 0 ] || return 0
  awk '
    /git[^|]*[ ]config[ ]/ && /(extraheader|credential[.][^ ]*)"? +["a-zA-Z!]/ {
      if ($0 ~ /--get|--unset|--list|--global|--system|grep/) next
      if (FILENAME ~ /\/tests\// && $0 ~ /-C "\$[a-z_0-9]+/ && $0 !~ /-C "\$(\{)?(root|here|top|repo_root|PWD|HOME)/) next
      print FILENAME ":" FNR ": " $0
    }' "$@" 2>/dev/null
}
hw_dir=$(mktemp -d); mkdir -p "$hw_dir/tests"
printf 'git config --local http.https://github.com/.extraheader "AUTHORIZATION: basic x"\n' > "$hw_dir/plain.sh"
printf 'git -C "$root" config http.https://github.com/.extraheader "AUTHORIZATION: basic x"\n' > "$hw_dir/tests/real.sh"
printf 'git -C "$garden_dir" config http.https://github.com/.extraheader "AUTHORIZATION: basic x"\n' > "$hw_dir/tests/own.sh"
printf 'git config --local --unset-all http.https://github.com/.extraheader\ngit config --get-regexp extraheader\ngit config --global --add credential.https://github.com.helper x\n' > "$hw_dir/reads.sh"
eq "a plain write in a script is found" "1" "$(hw_scan "$hw_dir/plain.sh" | wc -l | tr -d ' ')"
eq "a test aimed at the suite's own checkout is found" "1" "$(hw_scan "$hw_dir/tests/real.sh" | wc -l | tr -d ' ')"
eq "a test aimed at a folder it made is not" "0" "$(hw_scan "$hw_dir/tests/own.sh" | wc -l | tr -d ' ')"
eq "reads, unsets and a machine-wide helper are not writes" "0" "$(hw_scan "$hw_dir/reads.sh" | wc -l | tr -d ' ')"
rm -rf "$hw_dir"
# The project's scripts, the plugin's scripts, hooks and tests, and the templates it ships.
hw_files=$(find "$root/scripts" "$root/hooks" "$root/tests" "$root/templates/scripts" -type f \( -name '*.sh' -o -name '*.mjs' -o -name '*.js' -o -name '*.ps1' \) 2>/dev/null | grep -Ev "node_modules|-5895.sh")
hw_project=$(find "$root/../scripts" -type f \( -name '*.sh' -o -name '*.mjs' -o -name '*.js' -o -name '*.ps1' \) 2>/dev/null | grep -Ev "node_modules|-5895.sh")
# shellcheck disable=SC2086
eq "no script or test writes a sign-in header or credential setting into a real checkout" "" "$(hw_scan $hw_files $hw_project)"
# The brief's own read of a checkout's settings names the header, and says nothing for a clean one.
hw_repo="$(mktemp -d)/garden"; mkdir -p "$hw_repo"; git -C "$hw_repo" init -q
hw_read() { git config --file "$hw_repo/.git/config" --name-only --get-regexp '^http\..*extraheader$' 2>/dev/null | head -n 1 | tr -d '\r'; }
eq "a clean checkout holds no header" "" "$(hw_read)"
git -C "$hw_repo" config --local http.https://github.com/.extraheader "AUTHORIZATION: basic not-a-real-value"
eq "a checkout holding one is named" "http.https://github.com/.extraheader" "$(hw_read)"
eq "the session brief reads the same key" "1" "$(grep -c "get-regexp '^http\\\\..\*extraheader\$'" "$root/hooks/scripts/session-brief-local.sh")"
rm -rf "$(dirname "$hw_repo")"
