section 'setup finishes with one Windows prompt (6904)'
# Maya's rooftop-garden app has its setup merged on GitHub and the project folder one merge behind. One run brings the
# folder up to date, adds the build machines behind the one Windows prompt, starts the runner watch and makes GitHub
# require the check; a second run asks Windows nothing. The remote is a folder on disk, and gh and powershell are
# stand-ins, so no GitHub, no prompt and no machine is touched.
sf_d=$(mktemp -d)
mkdir -p "$sf_d/bin" "$sf_d/seed/scripts/ci" "$sf_d/seed/.github/workflows" "$sf_d/state"
cp "$root/templates/.github/workflows/queue-drain.yml" "$sf_d/seed/.github/workflows/queue-drain.yml"
cp "$root/templates/scripts/protect-main.sh" "$sf_d/seed/scripts/protect-main.sh"
cp "$root/templates/scripts/ci/add-runner.ps1" "$root/templates/scripts/ci/runner-watch-install.ps1" "$sf_d/seed/scripts/ci/"
cat > "$sf_d/bin/gh" <<'SFGH'
#!/bin/sh
case "$*" in
  *actions/variables/QUEUE_LAND_WITH_WORKFLOW_TOKEN*)
    [ -f "$SF_STATE/unread" ] && { echo 'gh: Server Error (HTTP 502)'; exit 1; }
    cat "$SF_STATE/land" 2>/dev/null || { echo 'gh: Not Found (HTTP 404)'; exit 1; } ;;
  "variable set QUEUE_LAND_WITH_WORKFLOW_TOKEN --body "*) echo landing >> "$SF_STATE/did"
    for c do last=$c; done; echo "$last" > "$SF_STATE/land" ;;
  *actions/runners*) cat "$SF_STATE/machines" 2>/dev/null || echo 0 ;;
  *protection*) cat >/dev/null; echo protect >> "$SF_STATE/did"
    if [ -f "$SF_STATE/free-plan" ]; then echo 'Upgrade to GitHub Pro or make this repository public (HTTP 403)'; exit 1; fi
    echo '{}' ;;
esac
SFGH
cat > "$sf_d/bin/powershell" <<'SFPS'
#!/bin/sh
case "$*" in
  *RunAs*)
    echo prompt >> "$SF_STATE/did"
    printf '%s\n' "$*" > "$SF_STATE/asked"
    [ -f "$SF_STATE/says-no" ] && exit 1
    n=$(printf '%s' "$*" | sed -n 's/.* -Count \([0-9]*\) .*/\1/p')
    echo $(( $(cat "$SF_STATE/machines" 2>/dev/null || echo 0) + n )) > "$SF_STATE/machines" ;;
  *runner-watch-install*) echo watch >> "$SF_STATE/did" ;;
esac
SFPS
chmod +x "$sf_d/bin/gh" "$sf_d/bin/powershell"
(
  cd "$sf_d/seed" && git init -q . && git add -A && git -c user.name=maya -c user.email=maya@example.test commit -qm setup
  git clone -q --bare . "$sf_d/remote.git"
  git clone -q "$sf_d/remote.git" "$sf_d/garden"
  git clone -q "$sf_d/remote.git" "$sf_d/other"
  cd "$sf_d/other" && echo merged > merged.txt && git add -A && git -c user.name=maya -c user.email=maya@example.test commit -qm merge && git push -q origin HEAD
) >/dev/null 2>&1
sf_run() { (cd "$sf_d/garden" && SF_STATE="$sf_d/state" PATH="$sf_d/bin:$PATH" sh "$root/scripts/setup/finish.sh" "$@" 2>&1); }

: > "$sf_d/state/says-no"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "a No at the prompt is said, and nothing after it runs" "1 Build machines: 0 of 3 are added. Run this again and press Yes when Windows asks. prompt" "$sf_rc $(printf '%s\n' "$sf_out" | tail -n 1) $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//')"
eq "the folder was brought up to date first" "yes" "$([ -f "$sf_d/garden/merged.txt" ] && echo yes || echo no)"

mv "$sf_d/state/says-no" "$sf_d/state/said-no"; : > "$sf_d/state/did"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "one prompt, then the watch, then the required check" "0 prompt watch protect landing yes" "$sf_rc $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//') $(cat "$sf_d/state/land")"
eq "each step says what it did" "Project folder: up to date.|Build machines: Windows asks once now. Press Yes.|Build machines: 3 added.|Runner watch: started.|Required check: GitHub now requires it on main.|Self-landing: turned on, so green changes land without a command." "$(printf '%s\n' "$sf_out" | tr '\n' '|' | sed 's/|$//')"
eq "the one prompt is for every machine, and keeps its window on a failure" "1" "$(grep -c -e 'add-runner.ps1" -Count 3 -KeepOpen' "$sf_d/state/asked")"

: > "$sf_d/state/did"; : > "$sf_d/state/free-plan"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "run again it asks Windows nothing; a free private plan is not a failure" "0 watch protect 1 1" "$sf_rc $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//') $(printf '%s\n' "$sf_out" | grep -c 'Windows is not asked again') $(printf '%s\n' "$sf_out" | grep -c 'free plan')"

echo no > "$sf_d/state/land"; : > "$sf_d/state/did"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "a landing setting the builder turned off is kept" "0 watch protect no 1" "$sf_rc $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//') $(cat "$sf_d/state/land") $(printf '%s\n' "$sf_out" | grep -c 'left as it was set')"

: > "$sf_d/state/unread"; : > "$sf_d/state/did"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "when GitHub cannot be read nothing is set, and it says so" "1 watch protect 1" "$sf_rc $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//') $(printf '%s\n' "$sf_out" | grep -c 'so it was not turned on. gh: Server Error')"
mv "$sf_d/state/unread" "$sf_d/state/was-unread"; echo yes > "$sf_d/state/land"

: > "$sf_d/state/did"
sf_rc=0; sf_run --runners 0 >/dev/null || sf_rc=$?
eq "a project with no machines of its own gets no prompt and no watch" "0 protect" "$sf_rc $(tr '\n' ' ' < "$sf_d/state/did" | sed 's/ $//')"

# Where this computer already has a Linux beside Windows, the same yes adds machines there too, the queue's place among them.
cp "$root/templates/scripts/ci/add-linux-runner.ps1" "$sf_d/garden/scripts/ci/"
cp "$sf_d/bin/powershell" "$sf_d/powershell.plain"
cat > "$sf_d/bin/powershell" <<'SFLX'
#!/bin/sh
case "$*" in
  *add-linux-runner*-Check*) [ ! -f "$SF_STATE/no-linux" ] ;;
  *add-linux-runner*) echo linux >> "$SF_STATE/did" ;;
  *) exec sh "$SF_STATE/../powershell.plain" "$@" ;;
esac
SFLX
sf_linux() { echo 0 > "$sf_d/state/machines"; : > "$sf_d/state/did"; sf_out=$(sf_run --runners 2); sf_seen="$(grep -c '^linux$' "$sf_d/state/did") $(printf '%s\n' "$sf_out" | grep -c '^Faster place: added')"; }
sf_linux
eq "after the Windows yes, a computer with Linux gets the machines there" "1 1" "$sf_seen"
: > "$sf_d/state/no-linux"; sf_linux
eq "a computer without it is told nothing" "0 0 0" "$sf_seen $(printf '%s\n' "$sf_out" | grep -c 'Faster place')"
mv "$sf_d/state/no-linux" "$sf_d/state/had-no-linux"; : > "$sf_d/state/did"
sf_run --runners 2 >/dev/null
eq "machines already added raise no prompt and add nothing in Linux" "0" "$(grep -c -e '^linux$' -e '^prompt$' "$sf_d/state/did")"
cp "$sf_d/powershell.plain" "$sf_d/bin/powershell"

(cd "$sf_d/garden" && git checkout -q -b side) >/dev/null 2>&1
: > "$sf_d/state/did"
sf_rc=0; sf_out=$(sf_run --runners 3) || sf_rc=$?
eq "away from main nothing is done" "1 0" "$sf_rc $(wc -l < "$sf_d/state/did" | tr -d ' ')"

# The command Windows PowerShell is handed reads as one: the real one parses it, with a stand-in for the elevation.
sf_ps=$(command -v powershell || command -v pwsh || true)
if [ -n "$sf_ps" ]; then
  (cd "$sf_d/garden" && git checkout -q -) >/dev/null 2>&1
  printf '#!/bin/sh\ncase "$*" in\n  *RunAs*) for c do last=$c; done; exec "%s" -NoProfile -Command "function Start-Process { \\$args -join [char]10 }; $last" > "$SF_STATE/parsed" ;;\nesac\n' "$sf_ps" > "$sf_d/bin/powershell"
  rm -f "$sf_d/state/machines"
  sf_run --runners 2 >/dev/null || :
  eq "the elevated window gets the project folder and the runner script" "1 1" "$(tr -d '\r' < "$sf_d/state/parsed" | grep -c -x -- '-ExecutionPolicy Bypass -File ".*[\\/]garden\\scripts\\ci\\add-runner.ps1" -Count 2 -KeepOpen') $(tr -d '\r' < "$sf_d/state/parsed" | grep -c -x -- 'RunAs')"
fi
# Setup's own words land the first change and run the finish themselves; the button is only for a runtime that refuses.
sf_skill="$root/skills/project-bootstrap/SKILL.md"
eq "setup lands its own first change, then runs the finish itself" "1 1 1 0" "$(grep -c -F 'scripts/setup/land-first.sh" PR --runners N' "$sf_skill") $(grep -c 'press Merge pull request' "$sf_skill") $(grep -c -F 'scripts/setup/finish.sh" --runners N' "$sf_skill") $(grep -c -F 'sh scripts/protect-main.sh' "$sf_skill")"
rm -rf "$sf_d"
unset sf_d sf_rc sf_out sf_ps sf_skill
unset -f sf_run
