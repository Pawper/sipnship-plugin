section 'a picture of every mock for the design map'
pm_js="$root/templates/scripts/design/pictures.mjs"
pm_yml="$root/templates/.github/workflows/mock-pictures.yml"
pmr=$(mktemp -d)
(
  cd "$pmr" && git init -q -b main && git config user.email t@t && git config user.name Test-Person && git config core.autocrlf false
  mkdir -p scripts/ci scripts/design design/mocks/garden
  cp "$pm_js" "$root/templates/scripts/design/screens-diff.mjs" scripts/design/
  printf '# home comment\nhome src/home.html design/mocks/home.html design/mocks/gen.py @/\nbeds src/beds.html design/mocks/garden/*\nunmocked src/x.html\ngenerator design/mocks/common.py\n' > scripts/ci/mocks.txt
  cp "$root/tests/fixtures/screens-diff/mocks/home.html" design/mocks/home.html
  printf '<!doctype html><html data-viewport="960x400"><body style="margin:0;background:#2a6"></body></html>\n' > design/mocks/garden/beds.html
  printf 'x\n' > design/mocks/garden/canvas.json; printf 'x\n' > design/mocks/gen.py; printf 'x\n' > design/mocks/stray.html
  git add -A && git commit -qm base
  node scripts/design/pictures.mjs --list | paste -sd'|' -
) > "$pmr.out" 2>&1
eq "every HTML mock a line names, globs opened; nothing unnamed, no generator or data file" "design/mocks/garden/beds.html|design/mocks/home.html" "$(cat "$pmr.out")"
eq "a mock is drawn at the size it asks for, else a window's, or a phone's by its name" "240x320 1360x850 390x844" "$(cd "$root/templates/scripts/design" && node --input-type=module -e "import {pictureViewport as v} from './pictures.mjs'; console.log([v('a.html','<html data-viewport=\"240x320\">'), v('a.html','<meta name=viewport content=width=device-width>'), v('BedPhone.html','<html>')].map(s=>s.join('x')).join(' '))")"
pm_browser=$(node "$root/templates/scripts/design/screens-diff.mjs" --browser 2>/dev/null)
if [ -z "$pm_browser" ]; then
  printf 'skipped: no browser found (the mock pictures)\n'
else
  pm_size() { node -e "const b=require('fs').readFileSync(process.argv[1]);console.log(b.readUInt32BE(16)+'x'+b.readUInt32BE(20))" "$1"; }
  (cd "$pmr" && node scripts/design/pictures.mjs one) > "$pmr.one" 2>&1
  eq "each mock is drawn" "Pictures of 2 mocks: 2 drawn, 0 unchanged, 0 could not be drawn." "$(cat "$pmr.one")"
  eq "a wide mock is drawn small in its own shape, a narrow one at its size" "480x200 240x320" "$(pm_size "$pmr/one/design/mocks/garden/beds.html.light.png") $(pm_size "$pmr/one/design/mocks/home.html.light.png")"
  eq "a dark picture only where dark looks different" "yes no" "$([ -f "$pmr/one/design/mocks/home.html.dark.png" ] && echo yes || echo no) $([ -f "$pmr/one/design/mocks/garden/beds.html.dark.png" ] && echo yes || echo no)"
  (cd "$pmr" && node scripts/design/pictures.mjs two --prev one) > "$pmr.two" 2>&1
  eq "unchanged mocks are taken from the last pictures" "Pictures of 2 mocks: 0 drawn, 2 unchanged, 0 could not be drawn." "$(cat "$pmr.two")"
  eq "and the manifest still names each picture" "design/mocks/garden/beds.html light|design/mocks/home.html light dark" "$(node -e "const m=require(process.argv[1]).mocks;console.log(Object.entries(m).map(([k,v])=>k+' '+Object.keys(v).filter(n=>n!=='hash').join(' ')).join('|'))" "$(cd "$pmr/two" && { pwd -W 2>/dev/null || pwd; })/manifest.json")"
  (cd "$pmr" && printf ' \n' >> design/mocks/home.html && git commit -qam one && node scripts/design/pictures.mjs three --prev two) > "$pmr.three" 2>&1
  eq "only the changed mock is drawn again" "Pictures of 2 mocks: 1 drawn, 1 unchanged, 0 could not be drawn." "$(cat "$pmr.three")"
  (cd "$pmr" && printf 'a{}\n' > design/mocks/garden/look.css && git add -A && git commit -qm two && node scripts/design/pictures.mjs four --prev three) > "$pmr.four" 2>&1
  eq "a changed stylesheet draws every mock again" "Pictures of 2 mocks: 2 drawn, 0 unchanged, 0 could not be drawn." "$(cat "$pmr.four")"
fi
eq "the workflow runs when mocks change on the default branch, weekly, and by hand" "1 1 1" "$(grep -c "paths: \['design/\*\*', 'scripts/ci/mocks.txt'\]" "$pm_yml") $(grep -c "cron: '41 9 \* \* 1'" "$pm_yml") $(grep -c 'workflow_dispatch:' "$pm_yml")"
eq "it keeps one artifact and takes only the default branch's own last one" "1 1" "$(grep -c '^          name: mock-pictures$' "$pm_yml") $(grep -c 'head_repository_id == .workflow_run.repository_id' "$pm_yml")"
eq "the sync carries the script, its renderer and the workflow" "3" "$(grep -cxE 'scripts/design/pictures\.mjs|scripts/design/screens-diff\.mjs|\.github/workflows/mock-pictures\.yml' "$root/templates/OWNED.txt")"
eq "the repository's own copy is the template's" "" "$(diff "$pm_js" "$root/../scripts/design/pictures.mjs" 2>&1)"
