section 'old temporary files are cleared without the builder'
# Maya's machine ran an older plugin, which left temporary files behind. The plugin clears its own, a little at a
# time: only names its tools make, only ones untouched for two days, never through a link. Everything here happens
# in a made-up Temp folder.
ct_d=$(mktemp -d)
ct_win() { cygpath -m "$1" 2>/dev/null || echo "$1"; }
cat > "$ct_d/make.js" <<'CTMAKE'
const fs = require('fs'); const path = require('path');
const t = process.argv[2];
const old = new Date(Date.now() - 3 * 86400000);
const age = (p) => fs.utimesSync(p, old, old);
const file = (n, body = '', fresh) => { const p = path.join(t, n); fs.writeFileSync(p, body); if (!fresh) age(p); return p; };
const dir = (n, inside = {}, fresh) => {
  const p = path.join(t, n); fs.mkdirSync(p, { recursive: true });
  for (const [k, v] of Object.entries(inside)) file(path.join(n, k), v);
  if (!fresh) age(p); return p;
};
fs.mkdirSync(t, { recursive: true });
// Ours, and old.
dir('bn-aB3dE9', { count: '1' }); dir('wc-Q1w2E3'); dir('pc-zz9Zz9'); dir('job-run-Ab12Cd'); dir('sns-hook-run-zeAv7L', { a: 'x' });
dir('sipnship-round-zMTDn8'); dir('join-all-zDRBgF'); dir('rules.Ab12Cd');
file('report-green.Xy12Za', 'x'); file('tmp.ZypL2fkaTg'); file('tmp.Hook0input', '{"session_id":"g","hook_event_name":"PreToolUse"}');
dir('tmp.EmptyOne00'); file('tmp.PlanRows00', 'pr\t12\tAdd the watering schedule\tpending\tmergeable\tapp\n');
// Named by our own scripts.
dir('sipnship.Ab12Cd', { rows: 'x' }); file('sipnship.Xy34Za', 'x'); file('sipnship.Xy34Za.err', 'x');
// Read-only, as git leaves some of its files.
const ro = dir('sns-repo-XAJtEG', { packed: 'x' }); fs.chmodSync(path.join(ro, 'packed'), 0o444); age(ro);
// Not ours, or not clearly ours.
dir('sipnship-rounds', { 'a.json': '{}' }); dir('sipnship-plugin', { readme: 'x' }); dir('AdobeARM'); file('notes.txt', 'mine');
file('tmp.MineKeepIt', 'a shopping list'); dir('tmp.MineFolder', { plan: 'x' }); dir('wc-toolongA1'); file('bn-aB3dF0', 'a file, not our folder');
// Ours, but still in use.
dir('bn-Fr3sh0', {}, true); file('tmp.Fresh00000', '', true);
const deep = dir('sns-home-ZQjqqK', { new: 'x' }); fs.utimesSync(path.join(deep, 'new'), new Date(), new Date()); age(deep);
// A link inside is never followed, and nothing holding one is taken.
const keep = path.join(t, '..', 'kept'); fs.mkdirSync(keep, { recursive: true }); fs.writeFileSync(path.join(keep, 'work'), 'x'); age(path.join(keep, 'work'));
const linked = dir('sns-maya-VOKdRk'); fs.symlinkSync(keep, path.join(linked, 'link'), 'junction'); age(linked);
CTMAKE
node "$(ct_win "$ct_d/make.js")" "$(ct_win "$ct_d/temp")"
ct_js=$(ct_win "$root/scripts/machine/clear-temp.js")
ct_left() { ls "$ct_d/temp" | LC_ALL=C sort | tr '\n' ' '; }
ct_said=$(SIPNSHIP_HOME="$ct_d/home" node "$ct_js" --folder "$(ct_win "$ct_d/temp")" --all --dry-run | sed 's/ in .*//')
eq "a dry run counts and removes nothing" "Would clear 17 old temporary files and folders 29" "$ct_said $(ls "$ct_d/temp" | wc -l | tr -d ' ')"
eq "a pass stops at its limit" "4" "$(node -e 'console.log(require(process.argv[1]).clearPass(process.argv[2], { max: 4 }))' "$ct_js" "$(ct_win "$ct_d/temp")")"
SIPNSHIP_HOME="$ct_d/home" node "$ct_js" --folder "$(ct_win "$ct_d/temp")" --all >/dev/null
eq "only old entries with our tools' names go; foreign, fresh and linked ones stay" "AdobeARM bn-Fr3sh0 bn-aB3dF0 notes.txt sipnship-plugin sipnship-rounds sns-home-ZQjqqK sns-maya-VOKdRk tmp.Fresh00000 tmp.MineFolder tmp.MineKeepIt wc-toolongA1 " "$(ct_left | sed 's/  */ /g')"
eq "what a link pointed at is untouched" "x" "$(cat "$ct_d/kept/work")"
ct_note="Cleared 13 old temporary files and folders that SipNShip's tools had left, in the last day."
eq "the count is kept where the machine's health is read" "$ct_note" "$(cut -f2 "$ct_d/home/runner-watch/temp-said.txt")"
eq "the Runners card says it" "$ct_note" "$(SIPNSHIP_HOME="$ct_d/home" node -e 'console.log(require(process.argv[1]).readRunnersCard(process.argv[2], null, Date.now() / 1000).note)' "$(ct_win "$root/console/runners.js")" "$(ct_win "$ct_d")")"

# The session start: the pass runs detached, and the administrator step is said once, ever.
ct_repo="$ct_d/rooftop-garden"; mkdir -p "$ct_repo" "$ct_d/bin" "$ct_d/roots/actions-runner-rooftop/rooftop-1"
git init -q "$ct_repo"
printf '#!/bin/sh\nexit 1\n' > "$ct_d/bin/gh"; chmod +x "$ct_d/bin/gh"
: > "$ct_d/roots/actions-runner-rooftop/rooftop-1/.runner"; printf 'GCM_INTERACTIVE=never\n' > "$ct_d/roots/actions-runner-rooftop/rooftop-1/.env"
node "$(ct_win "$ct_d/make.js")" "$(ct_win "$ct_d/start/temp")"
ct_start() {
  printf '{"source":"startup","session_id":"garden-1","cwd":"%s"}' "$ct_repo" |
    PATH="$ct_d/bin:$PATH" SIPNSHIP_HOME="$ct_d/start/home" SIPNSHIP_BRIEF_REFRESH=no CLAUDE_PROJECT_DIR="$ct_repo" \
    SIPNSHIP_CLEAR_TEMP=yes SIPNSHIP_RUNNER_ROOTS="$ct_d/roots/actions-runner-*" \
    TMPDIR="$ct_d/start/temp" TEMP="$(ct_win "$ct_d/start/temp")" TMP="$(ct_win "$ct_d/start/temp")" \
    bounded 60 sh "$root/hooks/scripts/session-brief.sh" 2>&1
}
ct_first=$(ct_start)
ct_n=0; while [ ! -s "$ct_d/start/home/runner-watch/temp-said.txt" ] && [ "$ct_n" -lt 40 ]; do sleep 0.5; ct_n=$((ct_n + 1)); done
eq "a session start clears in the background" "gone" "$([ -e "$ct_d/start/temp/bn-aB3dE9" ] && echo there || echo gone)"
eq "the administrator step is recommended" "1" "$(printf '%s\n' "$ct_first" | grep -c '^Temporary files: .*-ClearLeftovers')"
ct_second=$(ct_start)
eq "and never again" "0" "$(printf '%s\n' "$ct_second" | grep -c '^Temporary files:')"
eq "the next start says what was cleared" "1" "$(printf '%s\n' "$ct_second" | grep -c '^This machine: Cleared ')"

# The administrator's one step, on Windows: each runner already added gets its own temporary folder.
ct_ps=$(command -v powershell || command -v pwsh || true)
if [ -n "$ct_ps" ] && command -v cygpath >/dev/null 2>&1; then
  cat > "$ct_d/probe.ps1" <<'CTPROBE'
param([string]$Script, [string]$Roots)
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and @("Set-RunnerTemp", "Get-Cleaner") -contains $n.Name }, $true)) { Invoke-Expression $f.Extent.Text }
$ErrorActionPreference = "Stop"
$envFile = Join-Path $Roots "actions-runner-rooftop\rooftop-1\.env"
Set-RunnerTemp @((Join-Path $Roots "actions-runner-*")) $true
Set-RunnerTemp @((Join-Path $Roots "actions-runner-*")) $false
Set-RunnerTemp @((Join-Path $Roots "actions-runner-*")) $false
((Get-Content -LiteralPath $envFile) -replace "=.*\\rooftop-1\\", "=") -join ", "
# A runner given the folder nothing clears is pointed at the one the runner empties.
$never = Join-Path (Split-Path -Parent $envFile) "_work_temp"
Set-Content -LiteralPath $envFile -Value @("GCM_INTERACTIVE=never", "TEMP=$never", "TMP=$never")
Set-RunnerTemp @((Join-Path $Roots "actions-runner-*")) $false
((Get-Content -LiteralPath $envFile) -replace "=.*\\rooftop-1\\", "=") -join ", "
[bool](Get-Cleaner (Split-Path -Parent $Script) "no-list.json")
CTPROBE
  # A last line with no line break, as a hand edit leaves it.
  printf 'GCM_INTERACTIVE=never' > "$ct_d/roots/actions-runner-rooftop/rooftop-1/.env"
  ct_got=$(MSYS_NO_PATHCONV=1 "$ct_ps" -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$ct_d/probe.ps1")" "$(cygpath -w "$root/templates/scripts/ci/add-runner.ps1")" "$(cygpath -w "$ct_d/roots")" 2>&1 | tr -d '\r' | tr '\n' '|')
  eq "a runner added before gets its own folder, once; the dry run only says so" "Dry run: would give rooftop-1 its own temporary folder.|rooftop-1 will keep its temporary files in its own folder from its next restart.|GCM_INTERACTIVE=never, TEMP=_work\\_temp, TMP=_work\\_temp|rooftop-1 will keep its temporary files in its own folder from its next restart.|GCM_INTERACTIVE=never, TEMP=_work\\_temp, TMP=_work\\_temp|True|" "$ct_got"
fi
rm -rf "$ct_d"
# Every temporary file our scripts make carries a name of our own, so what one leaves behind can be told apart.
eq "no script makes a temporary file under mktemp's default name" "" "$(grep -rnE '\$\(mktemp( -d)?( 2>/dev/null)?(\)| \|\|)' "$root/hooks" "$root/scripts" "$root/templates/scripts" | head -5)"
unset ct_d ct_js ct_said ct_note ct_repo ct_first ct_second ct_n ct_ps ct_got
unset -f ct_win ct_left ct_start
