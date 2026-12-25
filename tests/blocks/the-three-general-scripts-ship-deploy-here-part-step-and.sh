section 'the three general scripts ship: deploy-here, part-step and loop-tail-check (#2566)'
ship_dir="$root/templates/scripts/ci"
eq "each of the three is shipped, byte for byte the copy this project runs" "same same same" "$(for s in deploy-here part-step loop-tail-check; do if [ ! -f "$root/../scripts/ci/$s.sh" ] || cmp -s "$ship_dir/$s.sh" "$root/../scripts/ci/$s.sh"; then printf 'same '; else printf 'differs '; fi; done | sed 's/ $//')"
eq "each is owned by a feature, so a project gets it and the sync refreshes it" "3" "$(grep -cx 'scripts/ci/\(deploy-here\|part-step\|loop-tail-check\)\.sh' "$root/templates/OWNED.txt")"
eq "each is in the list of known versions" "3" "$(grep -c '^scripts/ci/\(deploy-here\|part-step\|loop-tail-check\)\.sh ' "$root/templates/KNOWN.txt")"
eq "none is held back in the exceptions file any more" "0" "$(grep -c '^scripts/ci/\(deploy-here\|part-step\|loop-tail-check\)\.sh' "$root/../scripts/ci/template-exceptions.txt" 2>/dev/null || true)"
eq "each is valid shell" "0 0 0" "$(for s in deploy-here part-step loop-tail-check; do sh -n "$ship_dir/$s.sh"; printf '%s ' $?; done | sed 's/ $//')"
# part-step names the step above its output and, on a red, in an annotation, and keeps the exit code.
ps_out=$(sh "$ship_dir/part-step.sh" frost-alerts sh -c 'echo hello; exit 3'; echo "rc=$?")
eq "part-step names the step, runs it, and names it again on a red with its exit code kept" "1 1 1 1" "$(printf '%s\n' "$ps_out" | grep -c '^=== frost-alerts: sh -c') $(printf '%s\n' "$ps_out" | grep -c '^=== frost-alerts failed (exit 3)') $(printf '%s\n' "$ps_out" | grep -c '::error title=frost-alerts failed::') $(printf '%s\n' "$ps_out" | grep -c '^rc=3')"
eq "part-step on a green says no failure and exits 0" "0 0" "$(sh "$ship_dir/part-step.sh" watering true | grep -c 'failed') $(sh "$ship_dir/part-step.sh" watering true >/dev/null; echo $?)"
# loop-tail-check finds a loop that ends on a bare test, in a project of its own.
lt_dir=$(mktemp -d)
(cd "$lt_dir" && git init -q . && mkdir -p scripts && printf '#!/bin/sh\nfor b in beds; do\n  [ -n "$b" ] && echo water\ndone\n' > scripts/bad.sh && printf '#!/bin/sh\nfor b in beds; do\n  if [ -n "$b" ]; then echo water; fi\ndone\n' > scripts/good.sh && git add -A && git -c user.email=a@b -c user.name=n commit -qm one)
lt_out=$(cd "$lt_dir" && sh "$ship_dir/loop-tail-check.sh"; echo "rc=$?")
eq "loop-tail-check names the script and line whose loop ends on a bare test, and exits 1" "1 1 0" "$(printf '%s\n' "$lt_out" | grep -c 'scripts/bad.sh:3') $(printf '%s\n' "$lt_out" | grep -c '^rc=1') $(printf '%s\n' "$lt_out" | grep -c 'good.sh')"
(cd "$lt_dir" && git rm -q -f scripts/bad.sh && git -c user.email=a@b -c user.name=n commit -qm two)
eq "and passes a project whose loops end on an if" "0" "$(cd "$lt_dir" && sh "$ship_dir/loop-tail-check.sh" >/dev/null; echo $?)"
# deploy-here refuses a project that names no Cloudflare target, before it touches anything.
dh_dir=$(mktemp -d)
(cd "$dh_dir" && git init -q . && mkdir -p scripts/ci && cp "$ship_dir/deploy-here.sh" "$ship_dir/deploy-lib.sh" scripts/ci/ && git add -A && git -c user.email=a@b -c user.name=n commit -qm one)
dh_out=$(cd "$dh_dir" && sh scripts/ci/deploy-here.sh 2>&1; echo "rc=$?")
eq "deploy-here says plainly when the project names no Cloudflare target, and exits 1" "1 1" "$(printf '%s\n' "$dh_out" | grep -c 'does not name a Cloudflare target') $(printf '%s\n' "$dh_out" | grep -c '^rc=1')"
eq "the plugin's listener runs the shipped deploy-here" "1" "$(grep -c "scripts/ci/deploy-here.sh" "$root/console/listen-kinds.js")"
# #6100: the tests that read a changed file as data run on the change itself, in a synced project too.
eq "the step's script ships as this project runs it, with an empty list the project then owns" "same 1 1 0" "$(if [ ! -f "$root/../scripts/ci/cross-cutting.sh" ] || cmp -s "$ship_dir/cross-cutting.sh" "$root/../scripts/ci/cross-cutting.sh"; then printf same; fi) $(grep -cx 'scripts/ci/cross-cutting.sh' "$root/templates/OWNED.txt") $(grep -cx 'default scripts/ci/cross-cutting.txt' "$root/templates/OWNED.txt") $(grep -vc '^#\|^$' "$ship_dir/cross-cutting.txt")"
eq "the template's checks job runs it" "1" "$(grep -c 'cross-cutting.sh "$BASE"' "$root/templates/.github/workflows/ci.yml")"
cc_dir=$(mktemp -d)
cc_run() { (cd "$cc_dir" && GITHUB_ACTIONS= sh "$ship_dir/cross-cutting.sh" 2>&1; echo "rc=$?"); }
cc_save() { (cd "$cc_dir" && git -c core.autocrlf=false add -A && git -c user.email=a@b -c user.name=n commit -qm "$1"); }
mkdir -p "$cc_dir/scripts/ci" "$cc_dir/app/beds/deep" "$cc_dir/test" && (cd "$cc_dir" && git init -q .)
printf 'app/*\ttest/names.test.js\nflows.yml\tscripts/ci/flows-check.sh\n' > "$cc_dir/scripts/ci/cross-cutting.txt"
printf "const { test } = require('node:test');\nconst fs = require('node:fs');\ntest('every bed has water', () => { if (fs.readFileSync('app/beds/deep/list.txt', 'utf8').includes('dry')) throw new Error('a dry bed'); });\n" > "$cc_dir/test/names.test.js"
printf '#!/bin/sh\n! grep -q unnamed flows.yml\n' > "$cc_dir/scripts/ci/flows-check.sh"
echo water > "$cc_dir/app/beds/deep/list.txt"; echo named > "$cc_dir/flows.yml"; cc_save one
echo dry > "$cc_dir/app/beds/deep/list.txt"; cc_save two
cc_out=$(cc_run)
eq "a change deep under a listed folder runs its node test, which fails on the change and is named" "1 1 rc=1" "$(printf '%s\n' "$cc_out" | grep -c '^cross-cutting: node --test test/names.test.js') $(printf '%s\n' "$cc_out" | grep -c '^Failed: .*test/names.test.js') $(printf '%s\n' "$cc_out" | tail -n 1)"
echo unnamed > "$cc_dir/flows.yml"; cc_save three
cc_out=$(cc_run)
eq "a listed shell check runs for the file it reads, and only that one" "1 0 rc=1" "$(printf '%s\n' "$cc_out" | grep -c '^cross-cutting: sh scripts/ci/flows-check.sh') $(printf '%s\n' "$cc_out" | grep -c 'node --test') $(printf '%s\n' "$cc_out" | tail -n 1)"
echo note > "$cc_dir/readme.txt"; cc_save four
eq "a change no line names runs nothing" "rc=0" "$(cc_run | tail -n 1)"
mv "$cc_dir" "$cc_dir.done" 2>/dev/null || true
block_end
