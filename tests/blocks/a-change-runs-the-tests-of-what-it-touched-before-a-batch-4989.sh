section 'a change runs the tests of what it touched before it may join a batch'
# With the "!touched-own-run" line, a change that is not a full run runs the tests of the packages and blocks it touched on its own
# pull request, so a failing one is found on the change and never by the batch's full run. The sample change is the rooftop-garden
# app's watering reminder in one package.
. "$root/templates/scripts/ci/required-parts-lib.sh"
. "$root/templates/scripts/ci/reach-lib.sh"
eval "$(sed -n '/^switch_on()/p;/^own_trim()/,/^}/p;/^own_parts()/,/^}/p' "$root/templates/scripts/ci/test-parts.sh")"

# The decision.
to_rules=$(printf '!own-run\n!prove-once\n!touched-own-run\n')
eq "the line on, not a full run: the change runs its own tests" "yes" "$(touched_own_decide no "$to_rules" '')"
eq "a full run has them all already" "no" "$(touched_own_decide yes "$to_rules" '')"
eq "the queue's list commit over a green head runs none" "no" "$(touched_own_decide no "$to_rules" carry)"
eq "without the line nothing changes" "no" "$(touched_own_decide no '!prove-once' '')"

# What each package's steps become.
to_dir="${TMPDIR:-/tmp}/own-trim.$$"; mkdir -p "$to_dir"
# The app's packages, so what uses what is the fixture's and not this checkout's: the service imports core's source by its
# name and a test of the web reads it by path; the service's tests read the web. Nothing uses the command line.
to_app=$(mktemp -d "${TMPDIR:-/tmp}/own-app.XXXXXX")
for to_p in core service web cli; do mkdir -p "$to_app/packages/$to_p/src" "$to_app/packages/$to_p/test"; printf '{\n  "name": "@rooftop/%s"\n}\n' "$to_p" > "$to_app/packages/$to_p/package.json"; done
printf 'export const days = 3;\n' > "$to_app/packages/core/src/watering.ts"
printf 'import { days } from "@rooftop/core";\n' > "$to_app/packages/service/src/reminder.ts"
printf 'import { days } from "../../core/src/watering";\n' > "$to_app/packages/web/test/watering.test.ts"
printf 'const page = "../../web/src/garden";\n' > "$to_app/packages/service/test/garden.test.ts"
git -C "$to_app" init -q
export PACKAGES_ROOT="$to_app"
to_cmd='sh scripts/ci/install-packages.sh && sh scripts/ci/part-step.sh service-types npx tsc --noEmit -p packages/service && sh scripts/ci/part-step.sh service-tests npx vitest run packages/service/test && sh scripts/ci/part-step.sh core-types npx tsc --noEmit -p packages/core && sh scripts/ci/part-step.sh core-tests npx vitest run packages/core/test'
printf 'packages/core/test/watering-reminder.test.ts\n' > "$to_dir/core.files"
printf 'packages/core/src/a.ts\npackages/service/src/b.ts\n' > "$to_dir/both.files"
printf 'packages/core/src/watering.ts\n' > "$to_dir/core-source.files"
printf 'plugin/scripts/a.sh\ndocs/a.md\n' > "$to_dir/plugin.files"
printf 'pnpm-lock.yaml\n' > "$to_dir/lock.files"
eq "off: the command is whole" "$to_cmd" "$(unset TOUCHED_OWN; TEST_TOUCHED_FILES="$to_dir/core.files" own_trim "$to_cmd")"
to_core=$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/core.files" own_trim "$to_cmd")
eq "a change in core keeps core's steps and the install, and none of service's" "yes no" "$(case "$to_core" in *core-tests*install-packages*|*install-packages*core-tests*) echo yes ;; *) echo no ;; esac) $(case "$to_core" in *service-*) echo yes ;; *) echo no ;; esac)"
to_dep=$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/core-source.files" own_trim "$to_cmd")
eq "a change to core's source runs the tests of the service, which imports it (#7153)" "yes yes" "$(case "$to_dep" in *service-tests*) echo yes ;; *) echo no ;; esac) $(case "$to_dep" in *core-tests*) echo yes ;; *) echo no ;; esac)"
eq "it reaches every package that uses core, and no other" "core web service" "$(packages_reached packages/core/src/watering.ts)"
eq "a changed test file is imported by nobody: only core and, by rule, the web" "core web" "$(packages_reached packages/core/test/watering.test.ts)"
eq "a package only another's test reads runs that test" "web service" "$(packages_reached packages/web/src/garden.ts)"
eq "a package nothing uses reaches itself alone" "cli" "$(packages_reached packages/cli/src/a.ts)"
eq "two packages keep both" "4" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/both.files" own_trim "$to_cmd" | grep -o 'part-step.sh' | wc -l | tr -d ' ')"
eq "a change in no package leaves nothing to run" "" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/plugin.files" own_trim "$to_cmd")"
eq "a root file such as a lockfile may reach every package" "4" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/lock.files" own_trim "$to_cmd" | grep -o 'part-step.sh' | wc -l | tr -d ' ')"
eq "a command with no package step is unchanged" "cd plugin && sh tests/run.sh --part shell-2" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/core.files" own_trim 'cd plugin && sh tests/run.sh --part shell-2')"
to_lines=$(printf 'packages\t%s\nshell-2\tcd plugin && sh tests/run.sh --part shell-2\n' "$to_cmd")
eq "a part with nothing left is dropped from the matrix" "shell-2" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_dir/plugin.files" own_parts "$to_lines" | cut -f1)"
eq "the touched-blocks reading is on for an own run, off otherwise" "yes no" "$(TOUCHED_OWN=yes switch_on touched-blocks) $(unset TOUCHED_OWN; rules=''; switch_on touched-blocks)"
rm -rf "$to_dir"

# A full run is never trimmed (#5033): a batch whose members touch no package builds its matrix with neither flag, so every
# part stays, the packages' and the web's included, whatever files the change lists.
to_plugin_only=$(mktemp "${TMPDIR:-/tmp}/own-plugin.XXXXXX"); printf 'plugin/README.md\n' > "$to_plugin_only"
to_full=$(cd "$root/../scripts/ci" && unset TOUCHED_OWN; TEST_TOUCHED_FILES="$to_plugin_only" sh test-parts.sh matrix other)
eq "a batch that touches no package keeps the packages and web parts" "yes yes" "$(case "$to_full" in *'"packages"'*) echo yes ;; *) echo no ;; esac) $(case "$to_full" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "the same change's own run drops them" "no no" "$(to_own=$(cd "$root/../scripts/ci" && TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_plugin_only" sh test-parts.sh matrix other); case "$to_own" in *'"packages"'*) echo yes ;; *) echo no ;; esac) $(case "$to_own" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "the classify job's full branch builds its matrix without the flags" "1" "$(grep -c 'if \[ "\$full" = yes \] || \[ ! -s "\$RUNNER_TEMP/touched-files.txt" \]; then parts=\$(sh scripts/ci/test-parts.sh matrix' "$root/../.github/workflows/ci.yml")"

# No block inherits the job's own run settings (#5033, #5044): the runner takes the chosen blocks for its own use and clears
# the four before the first block starts.
eq "the runner clears the job's own run settings before any block" "yes" "$(awk '/^unset SUITE_BLOCKS SUITE_DEALT_PART TOUCHED_OWN TEST_TOUCHED_FILES$/ { u = NR } /^suite_pick_set=/ { p = NR } /^pass=0$/ { s = NR } END { print (u > p && p > 0 && (s == 0 || u < s)) ? "yes" : "no" }' "$root/tests/run.sh")"

# The wiring: the classify job asks the rule and the part jobs carry the flag; this project has the line on.
eq "the classify job, the tests job and the Linux tests job read the rule and its flag" "1 2" "$(grep -c 'touched_own_decide "\$full"' "$root/../.github/workflows/ci.yml") $(grep -c 'TOUCHED_OWN: \${{ needs.classify.outputs.touched_own }}' "$root/../.github/workflows/ci.yml")"
eq "the shipped copies are this project's" "yes yes" "$(cmp -s "$root/templates/scripts/ci/test-parts.sh" "$root/../scripts/ci/test-parts.sh" && echo yes) $(cmp -s "$root/templates/scripts/ci/required-parts-lib.sh" "$root/../scripts/ci/required-parts-lib.sh" && echo yes)"
eq "this project's rules have the line" "yes" "$(grep -qx '!touched-own-run' "$root/../scripts/ci/classes.txt" && echo yes)"

# The list's path reaches awk whole whatever the machine writes it with (#5083). A Windows runner's temporary folder is
# C:\...\_work\_temp, and awk reads backslashes of a -v value as escapes: the path came out mangled, no file was read, every
# package step was dropped and a change of the plugin and the packages together ran no packages part and joined a batch.
to_bs_dir="${TMPDIR:-/tmp}/own-bs.$$"; mkdir -p "$to_bs_dir"
to_bs_name() { # a path written with backslashes: the Windows form here, a file named with them elsewhere
  if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else cp "$1" "$to_bs_dir/_w\\_s\\touched.txt"; printf '%s' "$to_bs_dir/_w\\_s\\touched.txt"; fi
}
to_bs_matrix() { # CLASSES FILE-LINES...: the matrix of an own run whose list path is written with backslashes
  to_bs_cls=$1; shift; printf '%s\n' "$@" > "$to_bs_dir/list.txt"
  to_bs_p=$(to_bs_name "$to_bs_dir/list.txt")
  (cd "$root/../scripts/ci" && TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_bs_p" sh test-parts.sh matrix "$to_bs_cls" 2>/dev/null)
}
printf 'packages/core/test/a.test.ts\n' > "$to_bs_dir/one.txt"
printf 'packages/web/scripts/pictures.test.ts\n' > "$to_bs_dir/web.txt"
: > "$to_bs_dir/empty.txt"
eq "own_trim reads a list named with backslashes: only core's steps stay" "yes no" "$(to_bs_t=$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$(to_bs_name "$to_bs_dir/one.txt")" own_trim "$to_cmd"); case "$to_bs_t" in *core-tests*) printf 'yes ' ;; *) printf 'no ' ;; esac; case "$to_bs_t" in *service-tests*) echo yes ;; *) echo no ;; esac)"
eq "a change of the plugin and every package together keeps the packages part" "yes" "$(case "$(to_bs_matrix 'app core plugin-code service' plugin/console/test/hermes-sessions.test.js packages/core/test/agents-on-project.test.ts packages/service/src/a.ts packages/web/src/b.ts)" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a change of the plugin and core keeps the packages part" "yes" "$(case "$(to_bs_matrix 'core plugin-code' plugin/console/a.js packages/core/src/a.ts)" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a change of service alone keeps the packages part" "yes" "$(case "$(to_bs_matrix service packages/service/src/a.ts)" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a change of the web alone keeps the web part" "yes" "$(case "$(to_bs_matrix main-web packages/web/src/a.ts)" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
# The web package's own part (#5359): a change's own run is not a full run, so nothing else type-checks the web for it.
eq "a change in the web's source carries the web part" "yes" "$(case "$(to_bs_matrix app packages/web/src/queue-tab.ts)" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "a change in core carries it too, as the web reads core's types" "yes" "$(case "$(to_bs_matrix core packages/core/src/queue-line-length.ts)" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "a change in service alone does not" "no" "$(case "$(to_bs_matrix service packages/service/src/picture.ts)" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "a change of the plugin alone does not" "no" "$(case "$(to_bs_matrix plugin-code plugin/console/a.js)" in *'"web"'*) echo yes ;; *) echo no ;; esac)"
eq "a change in the web's source that a service test reads carries the packages part (#7153)" "yes" "$(case "$(to_bs_matrix app packages/web/src/garden.ts)" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a web change's part keeps the web steps and none of core's" "yes no" "$(to_w=$(cd "$root/../scripts/ci" && TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_bs_dir/web.txt" sh test-parts.sh matrix app 2>/dev/null); case "$to_w" in *'"web"'*) echo yes ;; *) echo no ;; esac) $(case "$to_w" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a full run of the same change has no web part: its app job type-checks the web" "0" "$(cd "$root/../scripts/ci" && unset TOUCHED_OWN; sh test-parts.sh matrix app | grep -o '"web"' | wc -l | tr -d ' ')"
eq "the shipped copy of the part list reader is this project's" "yes" "$(cmp -s "$root/templates/scripts/ci/test-parts.sh" "$root/../scripts/ci/test-parts.sh" && echo yes)"
eq "a change of the plugin alone still has no packages part" "no" "$(case "$(to_bs_matrix plugin-code plugin/console/a.js)" in *'"packages"'*) echo yes ;; *) echo no ;; esac)"
eq "a list that holds nothing keeps every step" "4" "$(TOUCHED_OWN=yes TEST_TOUCHED_FILES="$to_bs_dir/empty.txt" own_trim "$to_cmd" | grep -o 'part-step.sh' | wc -l | tr -d ' ')"
rm -rf "$to_bs_dir" "$to_app"
unset PACKAGES_ROOT
