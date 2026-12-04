section 'decisions, one file each'
. "$root/templates/scripts/decisions-lib.sh"
eq "table rows become number, date and text" "123	2026-10-13	Voice long lines in chunks.
124	2026-10-13	No affirmation in the meditation." "$(decision_rows '| Decision | Date | What |
|---|---|---|
| D123 | 2026-10-13 | Voice long lines in chunks. |
| D124 | 2026-10-13 | No affirmation in the meditation. |')"
eq "a row without a date" "7		Sign-in is by email link." "$(decision_rows '| D7 | Sign-in is by email link. |')"
eq "a slug from the first words" "voice-long-lines-in-sentence-chunks" "$(decision_slug 'Voice long lines in sentence chunks of about 40 tokens.')"
eq "four-digit names" "0124-no-affirmation.md" "$(decision_name 124 no-affirmation)"
eq "the table is in number order, whatever the file order" "| Decision | Date | What was decided |
|---|---|---|
| D123 | 2026-10-13 | Voice long lines in chunks. |
| D124 | 2026-10-13 | No affirmation in the meditation. |" "$(decision_table "$(decision_file 124 2026-10-13 'No affirmation in the meditation.')
@@@
$(decision_file 123 2026-10-13 'Voice long lines in chunks.')
@@@")"
dd=$(mktemp -d)
(
  cd "$dd" && mkdir -p docs .claude scripts && cp "$root/templates/scripts/decisions.sh" "$root/templates/scripts/decisions-lib.sh" scripts/
  printf '# Brief\n\nIntro.\n\n## Decisions\n\n| Decision | Date | What |\n|---|---|---|\n| D1 | 2026-10-01 | First thing. |\n| D2 | 2026-10-02 | Second thing. |\n\n## After\n\nMore.\n' > docs/product-brief.md
  printf 'migration supabase/migrations/*.sql\ndecision docs/product-brief.md D\n' > .claude/numbering.txt
  sh scripts/decisions.sh split >/dev/null
  ls docs/decisions | tr '\n' ' '; echo
  grep -c '^| D' docs/product-brief.md
  grep -c 'scripts/decisions.sh new' docs/product-brief.md
  grep -c '^## After' docs/product-brief.md
  grep '^decision' .claude/numbering.txt
  sh scripts/decisions.sh list | tail -n 1
) > "$dd.out" 2>&1
eq "split writes one file per decision" "0001-first-thing.md 0002-second-thing.md " "$(sed -n 1p "$dd.out")"
eq "split leaves no decision row in the brief" "0" "$(sed -n 2p "$dd.out")"
eq "split leaves a pointer" "1" "$(sed -n 3p "$dd.out")"
eq "split keeps the rest of the brief" "1" "$(sed -n 4p "$dd.out")"
eq "split numbers decisions by file" "decision docs/decisions/*.md" "$(sed -n 5p "$dd.out")"
eq "list reads them back" "| D2 | 2026-10-02 | Second thing. |" "$(sed -n 6p "$dd.out")"

