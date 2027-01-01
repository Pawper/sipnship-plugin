section 'numbering'
. "$root/templates/scripts/ci/numbering-lib.sh"
eq "the glob for a kind" "supabase/migrations/*.sql" "$(numbering_glob '# note
migration supabase/migrations/*.sql
seed seed/*.json' migration)"
eq "an unknown kind" "" "$(numbering_glob 'migration m/*.sql' setup)"
eq "migrations in supabase/migrations are found" "supabase/migrations/*.sql" "$(migration_glob_guess 'web/src/a.ts
supabase/migrations/0040_x.sql
supabase/config.toml')"
eq "root migrations are found" "migrations/*.sql" "$(migration_glob_guess 'migrations/0001_init.sql')"
eq "supabase wins when both exist" "supabase/migrations/*.sql" "$(migration_glob_guess 'migrations/0001.sql
supabase/migrations/0002.sql')"
eq "no migrations, no guess" "" "$(migration_glob_guess 'src/a.ts')"
paths='supabase/migrations/0021_chime_volume.sql
supabase/migrations/0022_station_chime_volume.sql
supabase/migrations/README.md
docs/0099_not_a_migration.sql
supabase\migrations\0023_testing_program.sql'
eq "numbers of matching files, padding kept, either slash" "0021
0022
0023" "$(numbers_in "$paths" 'supabase/migrations/*.sql')"
eq "the next free number" "0024" "$(next_free_number "$(numbers_in "$paths" 'supabase/migrations/*.sql')")"
eq "the first number when there are none" "0001" "$(next_free_number '')"
eq "padding follows the widest number" "00008" "$(next_free_number '00007
3')"
eq "two files sharing a number" "0022	0022_a.sql 0022_b.sql" "$(duplicate_numbers 'm/0021_x.sql
m/0022_a.sql
m/0022_b.sql' 'm/*.sql')"
eq "22 and 0022 are the same number" "0022	22_a.sql 0022_b.sql" "$(duplicate_numbers 'm/22_a.sql
m/0022_b.sql' 'm/*.sql')"
eq "no duplicates, nothing" "" "$(duplicate_numbers 'm/0021_x.sql
m/0022_y.sql' 'm/*.sql')"
eq "two spec folders sharing a number" "0032	032-notifications 032-system-quality" "$(duplicate_numbers 'specs/031-explore/spec.md
specs/032-notifications/spec.md
specs/032-system-quality/spec.md
specs/constitution.md' 'specs/*/spec.md')"
eq "spec folders with distinct numbers" "" "$(duplicate_numbers 'specs/032-system-quality/spec.md
specs/033-notifications/spec.md' 'specs/*/spec.md')"
eq "a spec folder is numbered by its folder" "031
033" "$(numbers_in 'specs/031-explore/spec.md
specs/033-notifications/spec.md
specs/constitution.md' 'specs/*/spec.md')"
eq "running task numbers are found" "## 14. Add the exporter
- [ ] 7: Fix the chime
T12) Rename the page
7p. Run the migration" "$(running_task_lines '## 14. Add the exporter
- [ ] 7: Fix the chime
T12) Rename the page
7p. Run the migration
## #231 Add the exporter
- [ ] #232 Fix the chime
Some prose with 3. in the middle')"
eq "issue-numbered tasks pass" "" "$(running_task_lines '## #231 Add the exporter
- [x] #45 Ship it')"
manual=$(cat "$fx/setup-manual.md")
eq "a migration still not run" "0024_station_chimes_off.sql	not yet run" "$(pending_migrations "$manual" 'supabase/migrations/0024_station_chimes_off.sql
src/chimes.ts' 'supabase/migrations/*.sql')"
eq "a migration marked done passes, even with the instruction text" "" "$(pending_migrations "$manual" 'supabase/migrations/0007_schedule_versions.sql' 'supabase/migrations/*.sql')"
eq "a migration the manual never mentions" "0025_new.sql	not in the manual" "$(pending_migrations "$manual" 'supabase/migrations/0025_new.sql' 'supabase/migrations/*.sql')"
eq "no migration added, nothing" "" "$(pending_migrations "$manual" 'src/a.ts' 'supabase/migrations/*.sql')"
eq "a manual line without the extension still counts, and still blocks when not yet run" "0002_profiles.sql	not yet run" "$(pending_migrations '| 0002_profiles | Not yet run |' 'supabase/migrations/0002_profiles.sql' 'supabase/migrations/*.sql')"
eq "a manual line without the extension marked done passes" "" "$(pending_migrations '| 0002_profiles | Done 2026-10-10 |' 'supabase/migrations/0002_profiles.sql' 'supabase/migrations/*.sql')"


# The queue's gate itself, on a real repository: a green change that adds an
# unrun database change is left in line with its reason, in every project,
# including one with no numbering file or a glob that misses its folder (#7211).
. "$root/templates/scripts/ci/git-bounded-lib.sh"
. "$root/templates/scripts/ci/queue/choose.sh"
mq=$(mktemp -d); git init -q -b main "$mq/origin"
(cd "$mq/origin" && git config user.email t@t && git config user.name t && git config core.autocrlf false &&
  printf '| 0001_plots.sql | Done 2026-12-01 |\n' > SETUP.md && git add -A && git commit -qm base &&
  git checkout -q -b pr && mkdir -p db/migrations && echo 'select 1;' > db/migrations/0002_beds.sql && git add -A && git commit -qm add && git checkout -q main)
git clone -q "$mq/origin" "$mq/work"; (cd "$mq/work" && git fetch -q origin pr:refs/remotes/origin/pr)
base=main; here="$mq/none"
pr_field() { echo pr; }
fetch_pr_head() { git rev-parse refs/remotes/origin/pr; }
mq_run() { (cd "$mq/work" && migration_blocks 7); }
eq "no numbering file: an added database change still waits" "it adds db/migrations/0002_beds.sql under a migrations folder that the migration glob in .claude/numbering.txt (none is set) does not match; add a migration line there so the gate can see it" "$(mq_run)"
mkdir -p "$mq/work/.claude"; printf 'migration db/migrations/*.sql\n' > "$mq/work/.claude/numbering.txt"
eq "a glob that fits: an unrun database change waits and says so" "it adds migration 0002_beds.sql, which is not in the manual in SETUP.md; run it, mark it Done in the manual on this branch, then queue it again" "$(mq_run)"
printf 'migration other/*.sql\n' > "$mq/work/.claude/numbering.txt"
eq "a glob that misses its folder waits" wait "$(case "$(mq_run)" in *"does not match"*) echo wait ;; *) echo passed ;; esac)"
