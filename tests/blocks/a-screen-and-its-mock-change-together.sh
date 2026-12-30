section 'a screen and its mock change together'
. "$root/templates/scripts/ci/mock-lib.sh"
mtxt=$(cat "$root/tests/fixtures/mocks/scripts/ci/mocks.txt")
eq "mapping lines, the keyword lines left out" "home	src/app/page.tsx	design/mocks/Home.dc.html design/mocks/HomeDark.dc.html
settings	src/app/settings/*.tsx	design/mocks/Settings*.dc.html" "$(mock_lines "$mtxt")"
eq "stale-after from the header, 20 without one" "2 20" "$(mock_stale_after "$mtxt") $(mock_stale_after 'home a b')"
eq "the dark file alone counts as the mock changing" "" "$(mock_missing "$(printf 'src/app/page.tsx\ndesign/mocks/HomeDark.dc.html')" "$mtxt")"
eq "a glob maps a folder of screens" "settings" "$(mock_missing 'src/app/settings/notify.tsx' "$mtxt")"
eq "a shared generator counts for every screen" "" "$(mock_missing "$(printf 'src/app/page.tsx\nsrc/app/settings/page.tsx\ndesign/mocks/gen_screens.py')" "$mtxt")"
eq "the escape gives its reason" "copy only" "$(mock_escape "$(printf 'Fix.\nMock: unchanged, copy only\n')")"
eq "a bare Mock: line is no escape" "" "$(mock_escape 'Mock: unchanged')"
eq "an unmapped file beside a mapped one is named" "src/app/about.tsx" "$(mock_unmapped "$(printf 'src/app/about.tsx\nsrc/app/notes.md\nsrc/lib/x.tsx')" "$mtxt")"
eq "stale screens, worst first" "b: 30 commits
a: 21 commits" "$(stale_mocks "$(printf 'a\t21\nb\t30\nc\t20')" 20)"
mk=$(mktemp -d)
(
  cd "$mk" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.sh" "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
  git add -A && git commit -qm base && git tag start
  # case_run NAME EDITS...: a branch off start with the edits, then the check's exit
  case_run() { git checkout -q -b "$1" start; shift; for f in "$@"; do printf 'x\n' >> "$f"; done; git add -A && git commit -qm c; sh scripts/ci/mock-check.sh start HEAD >/dev/null 2>&1; echo $?; }
  case_run with-mock src/app/page.tsx design/mocks/Home.dc.html
  case_run without-mock src/app/page.tsx
  git checkout -q without-mock && SPEC_TEXT="$(printf 'T\nMock: unchanged, a label fix')" sh scripts/ci/mock-check.sh start HEAD >/dev/null 2>&1; echo $?
  case_run unmapped src/app/about.tsx
  case_run unmocked src/app/settings/debug.tsx
  git checkout -q main
  for i in 1 2 3; do printf '%s\n' "$i" >> src/app/page.tsx; git commit -qam "ui $i"; done
  printf 'y\n' >> src/app/settings/page.tsx; git commit -qam "settings ui"
  sh scripts/ci/mock-check.sh --stale
) > "$mk.out" 2>&1
eq "a mapped UI change with its mock passes" "0" "$(sed -n 1p "$mk.out")"
eq "without its mock fails" "1" "$(sed -n 2p "$mk.out")"
eq "with Mock: unchanged it passes" "0" "$(sed -n 3p "$mk.out")"
eq "an unmapped file in a mapped folder fails" "1" "$(sed -n 4p "$mk.out")"
eq "a declared unmocked file passes" "0" "$(sed -n 5p "$mk.out")"
eq "the stale count names only the screen past stale-after" "home: 3 commits" "$(sed -n '6,$p' "$mk.out")"
# A branch that merged main in: HEAD is a merge whose second parent is main.
# Judged from where it left main (what the quick checks pass as BASE), what
# main brought is never the branch's; CI's merge into main still judges the
# branch's own lines, against its first parent or an older recorded base.
mm=$(mktemp -d)
(
  cd "$mm" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.sh" "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
  git add -A && git commit -qm base && git tag start
  git checkout -qb branch && printf 'notes\n' > notes.md && git add -A && git commit -qm "branch: no screen"
  git checkout -q main && printf 'x\n' >> src/app/page.tsx && git commit -qam "main: a screen, allowed there"
  git checkout -q branch && git merge -q --no-edit main
  sh scripts/ci/mock-check.sh "$(git merge-base main HEAD)" HEAD >/dev/null 2>&1; echo $?
  printf 'y\n' >> src/app/settings/page.tsx && git commit -qam "branch: its own screen"
  git checkout -q main && printf 'z\n' >> design/mocks/gen_screens.py && git commit -qam "main moves" && git checkout -q branch && git merge -q --no-edit main
  sh scripts/ci/mock-check.sh "$(git merge-base main HEAD)" HEAD >/dev/null 2>&1; echo $?
  git checkout -q -b ci main && git merge -q --no-ff --no-edit branch
  sh scripts/ci/mock-check.sh HEAD^1 HEAD >/dev/null 2>&1; echo $?
  sh scripts/ci/mock-check.sh start HEAD >/dev/null 2>&1; echo $?
) > "$mm.out" 2>&1
eq "a branch that only merged main in passes with no Mock: line" "0" "$(sed -n 1p "$mm.out")"
eq "its own screen change is still judged after a merge of main" "1" "$(sed -n 2p "$mm.out")"
eq "CI's merge into main judges the branch's own lines" "1" "$(sed -n 3p "$mm.out")"
eq "and against an older recorded base, main's own changes are not the branch's" "1" "$(sed -n 4p "$mm.out")"
# A branch that merged in a commit that is not main itself but holds main's newer screen change (#6383): here a
# change brought up ahead of another. Main's screen is not the branch's, its own screen still is, and both programs say so.
ma=$(mktemp -d)
(
  cd "$ma" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.sh" "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
  git add -A && git commit -qm base
  git checkout -qb branch && printf 'notes\n' > notes.md && git add -A && git commit -qm "branch: no screen"
  git checkout -q main && printf 'x\n' >> src/app/page.tsx && git commit -qam "main: a screen, allowed there"
  git checkout -qb landing && printf 'o\n' > other.md && git add -A && git commit -qm "landing: no screen"
  git checkout -qb ahead branch && git merge -q --no-edit landing
  for p in scripts/ci/mock-check.sh scripts/ci/mock-check-shell.sh; do sh "$p" "$(git merge-base main HEAD)" HEAD >/dev/null 2>&1; echo $?; done
  git checkout -qb own branch && printf 'y\n' >> src/app/settings/page.tsx && git add -A && git commit -qm "branch: its own screen" && git merge -q --no-edit landing
  for p in scripts/ci/mock-check.sh scripts/ci/mock-check-shell.sh; do sh "$p" "$(git merge-base main HEAD)" HEAD 2>&1 | sed -n 's/^These screens changed but their mocks did not: \([^.]*\)\..*/\1/p'; done
) > "$ma.out" 2>&1
eq "a merge of a commit ahead of the branch does not make main's screens the branch's (#6383)" "0 0" "$(sed -n 1,2p "$ma.out" | paste -sd' ' -)"
eq "the branch's own screen is still the only one named after such a merge" "settings settings" "$(sed -n 3,4p "$ma.out" | paste -sd' ' -)"
rm -rf "$ma"
# A mock draws the styled tip, never the browser's own tooltip, where the project keeps scripts/ci/mock-tooltip-allow.txt.
mt=$(mktemp -d)
(
  cd "$mt" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.sh" "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
  git add -A && git commit -qm base && git tag start
  git checkout -q -b without && printf '<button title="Water the beds">Water</button>\n' >> design/mocks/Home.dc.html && git commit -qam without
  sh scripts/ci/mock-check.sh start HEAD >/dev/null 2>&1; echo $?
  git checkout -q -b attr start && printf '# A page title stays.\n<title>\n' > scripts/ci/mock-tooltip-allow.txt && git add -A && git commit -qm allow && git tag allowed
  printf '<button title="Water the beds">Water</button>\n' >> design/mocks/Home.dc.html && git commit -qam attr
  sh scripts/ci/mock-check.sh allowed HEAD 2>&1 | grep -c 'design/mocks/Home.dc.html:[0-9]*: '
  git checkout -q -b fine allowed && printf '<title>Garden</title><span data-title="x">3</span><span class="tipwrap"><button>Water</button><span class="tip" role="tooltip">Water the beds</span></span>\n<!-- never a title="x" -->\n' >> design/mocks/Home.dc.html && git commit -qam fine
  sh scripts/ci/mock-check.sh allowed HEAD >/dev/null 2>&1; echo $?
) > "$mt.out" 2>&1
eq "without the allow file a mock title passes, the step is the project's choice" "0" "$(sed -n 1p "$mt.out")"
eq "a title attribute added to a mock fails, named by file and line" "1" "$(sed -n 2p "$mt.out")"
eq "a page title, a data attribute, the styled tip and a comment pass" "0" "$(sed -n 3p "$mt.out")"
# Stylesheets: one glob over the folder tied to one screen blamed that
# screen for every sheet; each sheet tied to its own screens asks only them.
st_glob=$(printf 'home-style src/styles/* design/mocks/Home*\nsettings src/app/settings/*.tsx design/mocks/Settings*\n')
st_each=$(printf 'home-style src/styles/home.css design/mocks/Home*\nsettings-style src/styles/settings.css design/mocks/Settings*\nshared-style src/styles/tokens.css design/mocks/*\n')
eq "a folder glob blames the one screen for another screen's sheet" "home-style" "$(mock_missing 'src/styles/settings.css' "$st_glob")"
eq "a sheet tied to its screens asks only their mock" "settings-style" "$(mock_missing 'src/styles/settings.css' "$st_each")"
eq "and passes with that mock" "" "$(mock_missing "$(printf 'src/styles/settings.css\ndesign/mocks/SettingsDark.html')" "$st_each")"
eq "a shared sheet counts against any mock" "" "$(mock_missing "$(printf 'src/styles/tokens.css\ndesign/mocks/HomeDark.html')" "$st_each")"
eq "a new sheet beside mapped ones is named until it is mapped" "src/styles/new.css" "$(mock_unmapped 'src/styles/new.css' "$st_each")"
# The body is read live, six times; when GitHub never answers, the step reads
# the body the run was started with, and only with no such copy says so in
# the check's place instead of judging a body it never saw.
pt=$(mktemp -d)
mkdir -p "$pt/bin"
printf '#!/bin/sh\nn=$(cat "%s/n" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "%s/n"\n[ "$n" -ge "${GH_OK_AT:-99}" ] || exit 1\nprintf "T\\nMock: unchanged, copy only\\n"\n' "$pt" "$pt" > "$pt/bin/gh"
chmod +x "$pt/bin/gh"
pt_out=$(PATH="$pt/bin:$PATH" GH_OK_AT=3 PR_TEXT_WAIT=0 RUNNER_TEMP="$pt" sh "$root/templates/scripts/ci/pr-text.sh" 7 "the mock check" 2>/dev/null)
eq "a body read on the third try is the body" "T
Mock: unchanged, copy only 3" "$pt_out $(cat "$pt/n")"
rm -f "$pt/n"
pt_err=$(PATH="$pt/bin:$PATH" PR_TEXT_WAIT=0 GITHUB_EVENT_PATH= RUNNER_TEMP="$pt" sh "$root/templates/scripts/ci/pr-text.sh" 7 "the mock check" 2>&1 >/dev/null; echo "rc=$?")
eq "never read, it says so in the check's place and fails on the read" "yes yes 6" "$(printf '%s' "$pt_err" | grep -q 'could not be read from GitHub (6 tries), so the mock check did not run' && echo yes || echo no) $(printf '%s' "$pt_err" | grep -q 'rc=1' && echo yes || echo no) $(cat "$pt/n")"
eq "and the failure report reads the same words" "1" "$(grep -c 'so the mock check did not run' "$pt/check.log")"
rm -f "$pt/n"; printf '{"pull_request":{"number":7,"title":"Water the beds","body":"Spec: specs/003-watering"}}' > "$pt/event.json"
pt_ev=$(PATH="$pt/bin:$PATH" PR_TEXT_WAIT=0 GITHUB_EVENT_PATH="$pt/event.json" RUNNER_TEMP="$pt" sh "$root/templates/scripts/ci/pr-text.sh" 7 "the spec check" 2>"$pt/ev.err"; echo "rc=$?")
eq "GitHub never answering, the body the run was started with is read, and the step passes saying so (#3634)" "Water the beds|Spec: specs/003-watering|rc=0|1" "$(printf '%s' "$pt_ev" | paste -sd '|' -)|$(grep -c 'read the body this run was started with' "$pt/ev.err")"
rm -f "$pt/n"
eq "the event of another pull request is never read as this one's" "rc=1" "$(PATH="$pt/bin:$PATH" PR_TEXT_WAIT=0 GITHUB_EVENT_PATH="$pt/event.json" RUNNER_TEMP="$pt" sh "$root/templates/scripts/ci/pr-text.sh" 8 "the spec check" 2>/dev/null; echo "rc=$?")"
eq "the waits grow, so six tries span minutes, not seconds" "1" "$(grep -c 'wait_s=$((wait_s \* 2))' "$root/templates/scripts/ci/pr-text.sh")"
eq "no body step falls back to the title alone or skips the retry" "0 6" "$(grep -c 'SPEC_TEXT=\$(gh api\|PR_TEXT=\$(gh api\|PR_BODY=\$(gh api' "$root/templates/.github/workflows/ci.yml") $(grep -c 'scripts/ci/pr-text.sh' "$root/templates/.github/workflows/ci.yml")"
eq "the CI template runs the mock check where mocks.txt exists" "1" "$(grep -c "hashFiles('scripts/ci/mocks.txt') != ''" "$root/templates/.github/workflows/ci.yml")"
eq "the template mocks.txt has no live lines" "" "$(mock_lines "$(cat "$root/templates/scripts/ci/mocks.txt")")"
eq "the brief has a stale-mock line" "1" "$(grep -c 'mock-check.sh" --stale' "$root/hooks/scripts/session-brief-slow.sh")"

# A mock page says which screens it holds (spec 020): an added page has two or more parts or says data-mock="screen";
# a changed page's parts are each named once, a dark file holds its light file's parts, a data-step paragraph stands
# between two parts, and a page nobody touched is never failed. One sample project: Maya's rooftop garden.
mp=$(mktemp -d)
(
  cd "$mp" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.sh" "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
  printf '<body><h1>Beds</h1><figure><figcaption>1. Pick a bed</figcaption><p>Maya picks.</p></figure><p data-step>She taps water.</p><figure><figcaption>2. Water it</figcaption></figure></body>\n' > design/mocks/Beds.dc.html
  printf '<body><figure><figcaption>Pick a bed</figcaption></figure><figure><figcaption>Water it</figcaption></figure></body>\n' > design/mocks/BedsDark.dc.html
  printf '<body><h1>Old</h1><figure><figcaption>Same</figcaption></figure><figure><figcaption>Same</figcaption></figure></body>\n' > design/mocks/Untouched.dc.html
  git add -A && git commit -qm base && git tag start
  # page_case NAME FILE CONTENT: a branch off start that writes the file, then the check's words
  page_case() { git checkout -q -b "$1" start; printf '%s\n' "$3" > "$2"; git add -A && git commit -qm c; sh scripts/ci/mock-check.sh start HEAD 2>&1 | tr '\n' ' '; echo; }
  page_case a-one-bare design/mocks/Sun.dc.html '<body><h1>Sun</h1></body>'
  page_case a-one-marked design/mocks/Sun.dc.html '<body data-mock="screen"><figure><figcaption>A</figcaption></figure><figure><figcaption>B</figcaption></figure></body>'
  page_case a-two design/mocks/Sun.dc.html '<body><figure><figcaption>A</figcaption></figure><figure><figcaption>B</figcaption></figure></body>'
  page_case a-parts design/mocks/Sun.dc.html '<body><section data-part="Morning"></section><section data-part="Noon"></section></body>'
  page_case a-shared design/mocks/Beds.dc.html '<body><figure><figcaption>1. Same</figcaption></figure><figure><figcaption>2. Same</figcaption></figure></body>'
  page_case a-nameless design/mocks/Beds.dc.html '<body><figure><figcaption>A</figcaption></figure><figure><figcaption> </figcaption></figure></body>'
  page_case a-dark-short design/mocks/BedsDark.dc.html '<body><figure><figcaption>Pick a bed</figcaption></figure><figure><figcaption>Drain it</figcaption></figure></body>'
  page_case a-step-first design/mocks/Beds.dc.html '<body><p data-step>First</p><figure><figcaption>A</figcaption></figure><figure><figcaption>B</figcaption></figure></body>'
  page_case a-step-between design/mocks/Beds.dc.html '<body><figure><figcaption>Pick a bed</figcaption></figure><p data-step>Then</p><figure><figcaption>Water it</figcaption></figure></body>'
) > "$mp.out" 2>&1
eq "an added page with one screen and no mark fails and says both fixes" "1 1 1" "$(sed -n 1p "$mp.out" | grep -c 'data-mock="screen"') $(sed -n 1p "$mp.out" | grep -c 'figcaption') $(sed -n 1p "$mp.out" | grep -c 'Sun.dc.html')"
eq "an added page marked as one screen passes" "Mock check passed. " "$(sed -n 2p "$mp.out")"
eq "an added page of two figures passes" "Mock check passed. " "$(sed -n 3p "$mp.out")"
eq "an added page of data-part sections passes" "Mock check passed. " "$(sed -n 4p "$mp.out")"
eq "a name two parts share fails, the number dropped" "1" "$(sed -n 5p "$mp.out" | grep -c 'Beds.dc.html has parts that share a name: Same')"
eq "a part with no name fails" "1" "$(sed -n 6p "$mp.out" | grep -c 'Beds.dc.html has 1 part with no name')"
eq "a dark file missing a part its light file holds fails, naming it" "1" "$(sed -n 7p "$mp.out" | grep -c 'BedsDark.dc.html lacks parts.*Water it')"
eq "a data-step paragraph before the first part fails" "1" "$(sed -n 8p "$mp.out" | grep -c 'data-step paragraph that does not stand between two parts')"
eq "a data-step paragraph between two parts passes" "Mock check passed. " "$(sed -n 9p "$mp.out")"
eq "a page nobody touched is never failed, though it breaks the rule" "0" "$(grep -c 'Untouched' "$mp.out")"
rm -rf "$mp" "$mp.out"
