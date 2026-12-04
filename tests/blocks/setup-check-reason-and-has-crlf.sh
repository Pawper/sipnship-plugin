section 'setup_check_reason and has_crlf'
setup_pats=$(cat "$root/templates/scripts/ci/setup-paths.txt")
eq "migration without SETUP.md" "migrations/0002_x.sql" "$(setup_check_reason 'src/a.ts
migrations/0002_x.sql' "$setup_pats")"
eq "migration with SETUP.md is fine" "" "$(setup_check_reason 'migrations/0002_x.sql
SETUP.md' "$setup_pats")"
eq "no setup file, nothing to check" "" "$(setup_check_reason 'src/a.ts
docs/b.md' "$setup_pats")"
eq "a workflow change is not a setup step" "" "$(setup_check_reason '.github/workflows/ci.yml' "$setup_pats")"
eq "a dependency bump is not a setup step" "" "$(setup_check_reason 'package.json' "$setup_pats")"
eq "a migration is a setup step" "migrations/002_x.sql" "$(setup_check_reason 'migrations/002_x.sql' "$setup_pats")"
own_pats="manual docs/setup.md
$setup_pats"
eq "the manual defaults to SETUP.md" "SETUP.md" "$(setup_manual "$setup_pats")"
eq "a manual line names the project's own" "docs/setup.md" "$(setup_manual "$own_pats")"
eq "the project's own manual satisfies the check" "" "$(setup_check_reason 'migrations/0002_x.sql
docs/setup.md' "$own_pats")"
eq "SETUP.md no longer counts when the manual is elsewhere" "migrations/0002_x.sql" "$(setup_check_reason 'migrations/0002_x.sql
SETUP.md' "$own_pats")"
eq "crlf found" "yes" "$(has_crlf "$(printf 'a\r\nb')")"
eq "lf only" "" "$(has_crlf "$(printf 'a\nb')")"

