section 'decision numbers inside a file'
brief='## Decisions

| ID | Decision | Date |
|---|---|---|
| D1 | Repo and board 5 are the source of truth. | 2026-09-25 |
| D2 | One-time price. | 2026-09-26 |
| D55 | Chimes per station. | 2026-10-07 |

The chime (D34) and the price (D38) are referenced here, not defined.
- **D56** Volume per station.
## D57 Wear tiles'
eq "the kind's prefix" "D" "$(numbering_prefix 'migration m/*.sql
decision docs/product-brief.md D' decision)"
eq "a file-name kind has no prefix" "" "$(numbering_prefix 'migration m/*.sql' migration)"
eq "definitions in table rows, bold and headings, not prose" "1
2
55
56
57" "$(id_definitions "$brief" D)"
eq "D10 is not a definition of D1" "10" "$(id_definitions '| D10 | x |' D)"
eq "a word that only starts with the prefix is not a definition" "" "$(id_definitions '- Done 2026-10-05' D)"
eq "no duplicates in a clean brief" "" "$(duplicate_ids "$brief" D)"
eq "two pull requests that both took D55" "D55" "$(duplicate_ids "$brief
| D55 | Another decision. | 2026-10-08 |" D)"
eq "the next free decision" "D58" "$(next_free_id "$(id_definitions "$brief" D)" D)"
eq "the first decision" "D1" "$(next_free_id '' D)"

