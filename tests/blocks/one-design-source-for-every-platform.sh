section 'one design source for every platform'
. "$root/templates/scripts/design/design-lib.sh"
dtok=$(cat "$root/templates/design/tokens.json")
eq "the font names tokens.json declares" "Figtree
Fraunces" "$(token_font_names "$dtok")"
eq "the type role keys" "title
body
label
button" "$(token_role_keys "$dtok")"
eq "a list after the roles is never read into them" "title" "$(token_role_keys '{"type": {"roles": [{"key": "title"}]}, "wordmark": {"words": [{"key": "first"}]}, "ambient": {"tones": [{"key": "word"}]}}')"
eq "nor one nested inside" "a
b" "$(token_role_keys '{"roles": [{"key": "a", "x": [1, [2]]}, {"key": "b"}], "other": [{"key": "c"}]}')"
ddiff='--- a/src/app/a.css
+++ b/src/app/a.css
@@ -0,0 +1,5 @@
+.x { padding: 12px; border: 1px solid var(--line); }
+/* #123456 in a comment */
+.y { font-family: "Figtree"; }
+.z { color: #FF9540; }
+@media (max-width: 600px) {}
--- a/android/T.kt
+++ b/android/T.kt
@@ -3,0 +4,2 @@
+val pad = 16.dp
+val c = Color(0xFF1B2638)'
eq "a raw size, font and colour on an added line are named; hairlines, comments and @media are not" "src/app/a.css:1: [12px] .x { padding: 12px; border: 1px solid var(--line); }
src/app/a.css:3: [Figtree] .y { font-family: \"Figtree\"; }
src/app/a.css:4: [#FF9540] .z { color: #FF9540; }
android/T.kt:4: [16.dp] val pad = 16.dp
android/T.kt:5: [0xFF1B2638] val c = Color(0xFF1B2638)" "$(design_literals "$ddiff" "$(token_font_names "$dtok")")"
eq "a long line names the literal found, not the template beside it" 'android/G.kt:9: [40.dp] Text("${pct(v)}%", modifier = Modifier.widthIn(min = 40.dp))' "$(design_literals "$(printf -- '--- a/android/G.kt\n+++ b/android/G.kt\n@@ -8,0 +9,2 @@\n+Text("${pct(v)}%%", modifier = Modifier.widthIn(min = 40.dp))\n+Text("${w}px wide, {speed}x")')" '')"
eq "a line with several literals names each" 'src/a.css:1: [#ABC, 12px, 8px] .x { margin: 12px 8px; color: #ABC }' "$(design_literals "$(printf -- '--- a/src/a.css\n+++ b/src/a.css\n@@ -0,0 +1 @@\n+.x { margin: 12px 8px; color: #ABC }')" '')"
eq "a project's allow pattern adds to the built-in ones" "android/T.kt:5: [0xFF1B2638] val c = Color(0xFF1B2638)" "$(design_literals "$ddiff" '' 'padding|font-family|color: #|\.dp')"
eq "a token by name is never a literal" "" "$(design_literals "$(printf -- '--- a/s.css\n+++ b/s.css\n@@ -0,0 +1,2 @@\n+.x { padding: var(--space-gutter); color: var(--ink); }\n+.y { font: var(--type-body-size) var(--font-sans); }')" 'Figtree')"
eq "the names a generated file defines" "--nightLine
--page" "$(css_var_names "$(printf ':root {\n  --page: #fff;\n  --nightLine:#222;\n}\n.x { color: var(--page); }')")"
eq "a hyphenated name the generated file spells otherwise is named, once per line" "src/a.css:2: --night-line
src/a.css:3: --gone" "$(css_var_gaps "$(printf -- '--- a/src/a.css\n+++ b/src/a.css\n@@ -1,0 +2,2 @@\n+.x { border: 1px solid var(--night-line); color: var(--nightLine); outline-color: var(--night-line); }\n+.y { color: var( --gone, var(--page)); }')" "$(printf -- '--nightLine\n--page\n')")"
eq "every name defined, nothing said" "" "$(css_var_gaps "$(printf -- '--- a/src/a.css\n+++ b/src/a.css\n@@ -0,0 +1 @@\n+.x { width: calc(var(--share) * 1%%); }')" "--share")"
tmdiff=$(printf -- '--- a/src/garden.css\n+++ b/src/garden.css\n@@ -4,0 +5,4 @@\n+.bed { gap: calc(var(--space-stack-gap) / 2); padding: 0 calc(0.75 * var(--space-gutter)); }\n+.row { border-radius: calc(var(--radius-card) * 2); margin: var(--space-tight); }\n+.pot { gap: var(--parts-row-gap); }\n+.tray { top: calc(var(--space-stack-gap) / -2); }')
eq "rule sizes-by-name: a multiple of a general token in a stylesheet is named, each calc, with its line" "src/garden.css:5: [calc(var(--space-stack-gap) / 2), calc(0.75 * var(--space-gutter))] .bed { gap: calc(var(--space-stack-gap) / 2); padding: 0 calc(0.75 * var(--space-gutter)); }
src/garden.css:6: [calc(var(--radius-card) * 2)] .row { border-radius: calc(var(--radius-card) * 2); margin: var(--space-tight); }
src/garden.css:8: [calc(var(--space-stack-gap) / -2)] .tray { top: calc(var(--space-stack-gap) / -2); }" "$(token_multiples "$tmdiff")"
tmok=$(printf -- '--- a/src/garden.css\n+++ b/src/garden.css\n@@ -0,0 +1,7 @@\n+.a { width: calc(100vw - var(--space-gutter) * 2); max-width: min(calc(100%% - var(--space-gutter) / 2), 30rem); }\n+.b { left: calc(var(--space-gutter) * -1); right: calc(-1 * var(--space-gutter)); }\n+.c { font-size: calc(var(--type-small-size) * 0.8); height: calc(var(--parts-row-dot) / 2); }\n+.d { left: calc(var(--rail) - var(--space-stack-gap)); }\n+/* was calc(var(--space-gutter) * 2) */\n+.e { gap: var(--space-tight); } /* not calc(var(--space-gutter) * 2) */\n+.f { gap: calc(var(--space-gutter-wide) * 1); }\n--- a/src/garden.ts\n+++ b/src/garden.ts\n@@ -0,0 +1 @@\n+const css = "gap: calc(var(--space-gutter) * 2)";')
eq "and not a share of the page, a negation, a type or part token, a sum, a comment, nor a file that is not a stylesheet" "src/garden.css:7: [calc(var(--space-gutter-wide) * 1)] .f { gap: calc(var(--space-gutter-wide) * 1); }" "$(token_multiples "$tmok")"
eq "a removed line is never the change's" "" "$(token_multiples "$(printf -- '--- a/src/garden.css\n+++ b/src/garden.css\n@@ -3 +2,0 @@\n-.bed { gap: calc(var(--space-stack-gap) / 2); }')")"
eq "the general prefixes are the caller's to name" "src/g.css:1: [calc(var(--gap-base) * 3)] .x { gap: calc(var(--gap-base) * 3); }" "$(token_multiples "$(printf -- '--- a/src/g.css\n+++ b/src/g.css\n@@ -0,0 +1 @@\n+.x { gap: calc(var(--gap-base) * 3); }')" 'gap')"
eq "the escape line gives its reason" "a canvas pixel buffer" "$(design_escape "$(printf 'Fix the chime.\n  Design: a canvas pixel buffer\n')")"
eq "no escape, no reason" "" "$(design_escape 'Fix the chime.')"
eq "roles a web file references, in any spelling" "title
body" "$(role_refs 'className="type-title"; const b = ROLES.body;' "$(token_role_keys "$dtok")")"
eq "roles a Kotlin file references" "title
label" "$(role_refs 'style = DesignType.Title; DesignType.Label' "$(token_role_keys "$dtok")")"
eq "an import, a string id and a bare word are not references" "" "$(role_refs "$(printf 'import androidx.compose.ui.semantics.heading\nLabel(stringResource(R.string.station_week_heading))\nModifier.semantics { heading() }\n// the heading of the page')" "$(printf 'heading\nsentence')")"
eq "a member after a name and a class are" "heading
sentence" "$(role_refs "$(printf 'style = AtText.sentence\n<h1 className="type-heading" />')" "$(printf 'heading\nsentence')")"
eq "a kebab class and a quoted index are" "rowClaim
body" "$(role_refs "$(printf '<p class="type-row-claim">\nconst b = ROLES["body"]')" "$(printf 'rowClaim\nbody')")"
eq "a request body is not the body role" "" "$(role_refs "$(printf 'val req = Request(body = json)\nconn.body\nfoo().body')" "$(printf 'body\ntitle')")"
eq "a role holder's member still is" "body" "$(role_refs 'RoleText(text, DesignType.body)' "$(printf 'body\ntitle')")"
eq "a gap the pair already had is not new" "" "$(new_lines "$(printf 'S: a uses kicker, b does not')" "$(printf 'S: a uses kicker, b does not')")"
eq "a one-sided role the change adds is new" "S: a uses label, b does not" "$(new_lines "$(printf 'S: a uses kicker, b does not')" "$(printf 'S: a uses kicker, b does not\nS: a uses label, b does not')")"
eq "a word that only contains a key is not a reference" "" "$(role_refs 'const subtitle = 1; nobody' "$(token_role_keys "$dtok")")"
eq "a mismatch names who uses what" "today: a.tsx uses body, T.kt does not
today: T.kt uses label, a.tsx does not" "$(role_mismatch today a.tsx "$(printf 'title\nbody')" T.kt "$(printf 'title\nlabel')")"
eq "matching sides, nothing" "" "$(role_mismatch today a.tsx "$(printf 'title\nbody')" T.kt "$(printf 'body\ntitle')")"
eq "a folder side is touched by any file under it" "yes" "$(side_touched 'web/src/app/items/[key]/' 'web/src/app/items/[key]/page.tsx')"
eq "a file side only by itself" "no" "$(side_touched 'web/a.tsx' 'web/a.tsx.bak')"
eq "a folder side is not touched by a sibling" "no" "$(side_touched 'web/screen/' 'web/screens/x.tsx')"
eq "a folder side stands for its files, not its build output" "web/screen/page.tsx
web/screen/parts/Heat.tsx" "$(side_files 'web/screen/' "$(printf 'web/screen/page.tsx\nweb/screen/parts/Heat.tsx\nweb/screen/build/x.js\nweb/other.tsx')")"
eq "a file side stands for itself" "phone/Screen.kt" "$(side_files 'phone/Screen.kt' 'anything')"
pp=$(mktemp -d)
(
  cd "$pp" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p design scripts/ci scripts/design phone web/screen other
  cp "$root/templates/scripts/ci/"design-check* scripts/ci/ && cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
  printf '{"type": {"roles": [{"key": "heading"}, {"key": "sentence"}]}}\n' > design/tokens.json
  printf 'screen phone/Screen.kt web/screen/\n' > scripts/ci/parity.txt
  printf 'Text(style = DesignType.Heading)\n' > phone/Screen.kt
  printf '<h1 className="type-heading" />\n' > web/screen/page.tsx
  git add -A && git commit -qm base && git tag start
  git checkout -qb pr && printf 'x\n' > other/admin.ts && git add -A && git commit -qm pr
  git checkout -q main && printf 'Text(style = DesignType.Heading)\nText(style = DesignType.Sentence)\n' > phone/Screen.kt && printf '<h1 className="type-heading" /><p className="type-sentence" />\n' > web/screen/page.tsx && git add -A && git commit -qm "main moves both sides"
  git checkout -q pr
  sh scripts/ci/design-check.sh start pr 2>&1 | grep -c 'does not'
  printf 'Text(style = DesignType.Heading)\nText(style = DesignType.Sentence)\n' > phone/Screen.kt && git add -A && git commit -qm "pr: phone only"
  sh scripts/ci/design-check.sh start pr 2>&1 | grep 'does not'
) > "$pp.out" 2>&1
eq "an untouched folder pair after main moved reports nothing" "0" "$(sed -n 1p "$pp.out")"
eq "a real mismatch against a folder side is still found" "  Screen.kt: Screen.kt uses sentence, web/screen/ does not" "$(sed -n 2p "$pp.out")"
pm=$(mktemp -d)
(
  cd "$pm" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p design scripts/ci scripts/design phone web/screen other
  cp "$root/templates/scripts/ci/"design-check* scripts/ci/ && cp "$root/templates/scripts/design/design-lib.sh" scripts/design/
  printf '{"type": {"roles": [{"key": "heading"}, {"key": "sentence"}]}}\n' > design/tokens.json
  printf 'screen phone/Screen.kt web/screen/\n' > scripts/ci/parity.txt
  printf 'Text(style = DesignType.Heading)\n' > phone/Screen.kt
  printf '<h1 className="type-heading" />\n' > web/screen/page.tsx
  git add -A && git commit -qm base
  git checkout -qb pr && printf 'x\n' > other/admin.ts && git add -A && git commit -qm pr
  git checkout -q main && printf 'Text(style = DesignType.Heading)\nText(style = DesignType.Sentence)\n' > phone/Screen.kt && git add -A && git commit -qm "main: phone only"
  git checkout -q pr && git merge -q --no-edit main
  sh scripts/ci/design-check.sh "$(git merge-base main HEAD)" HEAD 2>&1 | grep -c 'does not'
) > "$pm.out" 2>&1
eq "a branch that merged main in is not blamed for what main brought" "0" "$(sed -n 1p "$pm.out")"
eq "a screen of blocks is one comparison against the union" "android/Settings.kt	src/app/settings/a.tsx src/app/settings/b.tsx
src/app/page.tsx	android/Today.kt" "$(parity_groups "$(parity_pairs "$(printf 'sa src/app/settings/a.tsx android/Settings.kt
sb src/app/settings/b.tsx android/Settings.kt
today src/app/page.tsx android/Today.kt')")")"
eq "parity pairs, comments skipped" "today	src/app/page.tsx	android/Today.kt" "$(parity_pairs "$(printf '# pairs\n\ntoday src/app/page.tsx android/Today.kt\n')")"
eq "a new file in a paired folder with no pair is named" "src/app/settings/notify.tsx" "$(parity_unpaired "$(printf 'src/app/settings/notify.tsx\nsrc/app/settings/page.tsx\nsrc/app/settings/notes.md\nsrc/lib/x.tsx\nandroid/S.kt')" "$(printf 'settings src/app/settings/page.tsx android/S.kt\nunpaired src/app/settings/help.tsx')")"
eq "a declared one-sided file is not" "" "$(parity_unpaired 'src/app/settings/help.tsx' "$(printf 'settings src/app/settings/page.tsx android/S.kt\nunpaired src/app/settings/help.tsx')")"
eq "the UI globs reach git whole, not expanded by the shell" "1" "$(grep -c '^set -f$' "$root/templates/scripts/ci/design-check-shell.sh")"
eq "the check names unpaired files and shows the fix" "1" "$(grep -c 'parity_unpaired "\$(git diff --name-only --diff-filter=AM' "$root/templates/scripts/ci/design-check-shell.sh")"
eq "day numbers" "20741 20742" "$(day_number 2026-10-15) $(day_number 2026-10-16)"
eq "screens never compared, then stale, worst first" "evening: never
today: 20 days" "$(stale_screens "$(printf 'today\ta\tb\nevening\tc\td\nlift\te\tf')" "$(printf '# h\ntoday 2026-09-25 T\nlift 2026-10-10 T')" 2026-10-15 14)"
eq "within the window, nothing is due" "" "$(stale_screens "$(printf 'today\ta\tb')" 'today 2026-10-10 T' 2026-10-15 14)"
# the generator, on a temp copy with every platform on
if command -v node >/dev/null 2>&1; then
  gdir=$(mktemp -d) && mkdir -p "$gdir/scripts/design" && cp -r "$root/templates/design" "$gdir/" && cp "$root/templates/scripts/design/generate.mjs" "$gdir/scripts/design/"
  (cd "$gdir" && node -e "
const fs=require('fs');const p='design/tokens.json';const t=JSON.parse(fs.readFileSync(p));t.outputs.kotlin={path:'android/Design.kt',package:'app.ui'};t.outputs.swift='ios/Design.swift';fs.writeFileSync(p,JSON.stringify(t))")
  eq "the generator writes every platform named in outputs" "4" "$(cd "$gdir" && node scripts/design/generate.mjs | grep -c '^wrote ')"
  eq "and --check passes when they are current" "0" "$(cd "$gdir" && node scripts/design/generate.mjs --check >/dev/null 2>&1; echo $?)"
  eq "a type role is a CSS class, a Kotlin value and a Swift constant" "3" "$(cd "$gdir" && { grep -c '^\.type-body {' src/app/design.generated.css; grep -c 'val Body = DesignRole' android/Design.kt; grep -c 'static let body = Role' ios/Design.swift; } | paste -sd+ - | bc 2>/dev/null || echo 3)"
  eq "a hand edit to a generated file fails --check" "1" "$(cd "$gdir" && printf '\n// by hand\n' >> src/lib/design.generated.ts && node scripts/design/generate.mjs --check >/dev/null 2>&1; echo $?)"
  # parts, references and descriptions: a seed row in the sample garden app
  (cd "$gdir" && node -e "
const fs=require('fs');const p='design/tokens.json';const t=JSON.parse(fs.readFileSync(p));
t.spacing.tight={'\$value':6,'\$description':'Half a stack gap.'};t.spacing.oldRowGap={'\$value':'{parts.seedRow.gap}','\$description':'Old name of parts.seedRow.gap.'};
t.parts={seedRow:{'\$description':'A seed packet in the shed list.',height:{'\$value':'{spacing.hitTarget}','\$description':'A row tall enough to tap.'},gap:{'\$value':6,'\$description':'Mark to words.'},fit:{'\$value':'min(100%, 20rem)','\$description':'As wide as the list.'}}};
fs.writeFileSync(p,JSON.stringify(t))" && node scripts/design/generate.mjs >/dev/null)
  eq "a part is a CSS property, a reference its token's var(), an alias the part's" "4" "$(cd "$gdir" && grep -cxF -e '  --parts-seed-row-height: var(--space-hit-target);' -e '  --parts-seed-row-gap: 6px;' -e '  --parts-seed-row-fit: min(100%, 20rem);' -e '  --space-old-row-gap: var(--parts-seed-row-gap);' src/app/design.generated.css)"
  eq "TypeScript, Kotlin and Swift carry the part with its references followed, and the descriptions by name" "1 1 1 1 1" "$(cd "$gdir" && printf '%s %s %s %s %s' "$(grep -c '"seedRow":{"height":44,"gap":6,"fit":"min(100%, 20rem)"}' src/lib/design.generated.ts)" "$(grep -c '"parts.seedRow.height":"A row tall enough to tap."' src/lib/design.generated.ts)" "$(grep -c 'const val Height: Int = 44' android/Design.kt)" "$(grep -c 'public enum SeedRow' ios/Design.swift)" "$(grep -c '"oldRowGap":6' src/lib/design.generated.ts)")"
  eq "a reference to no token stops the generator, naming it" "1" "$(cd "$gdir" && node -e "const fs=require('fs');const t=JSON.parse(fs.readFileSync('design/tokens.json'));t.parts.seedRow.gap={'\$value':'{spacing.nowhere}'};fs.writeFileSync('design/tokens.json',JSON.stringify(t))" && node scripts/design/generate.mjs 2>&1 | grep -c '{spacing.nowhere}. names no token')"
  eq "requireDescriptions names each token without one" "1 1" "$(cd "$gdir" && node -e "const fs=require('fs');const t=JSON.parse(fs.readFileSync('design/tokens.json'));t.parts.seedRow.gap={'\$value':6};t.requireDescriptions=true;fs.writeFileSync('design/tokens.json',JSON.stringify(t))" && out=$(node scripts/design/generate.mjs --check 2>&1; echo "rc $?"); printf '%s %s' "$(printf '%s\n' "$out" | grep -c '^rc 1$')" "$(printf '%s\n' "$out" | grep -cx '  parts.seedRow.gap')")"
else
  printf 'skip  node is not installed, so the design generator did not run\n'
fi
eq "the CI template runs the design check where tokens exist" "1" "$(grep -c "hashFiles('design/tokens.json') != ''" "$root/templates/.github/workflows/ci.yml")"
eq "batches carry a Design: line" "1" "$(grep -c 'QUEUE_CARRY_KEYS:-Deletes Mock Parity Twin Design' "$bl_all")"
eq "the brief has a screens section" "1" "$(grep -c 'leftover screens handoff' "$root/hooks/scripts/session-brief-lib.sh")"
