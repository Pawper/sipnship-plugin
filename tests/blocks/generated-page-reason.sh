section 'generated_page_reason'
pages="# comment
STATUS.md
docs/generated/*"
eq "matches by file name" "STATUS.md" "$(generated_page_reason /proj/STATUS.md /proj "$pages")"
eq "matches a Windows path" "STATUS.md" "$(generated_page_reason 'C:\proj\STATUS.md' 'C:\proj' "$pages")"
eq "matches a path pattern" "docs/generated/api.md" "$(generated_page_reason /proj/docs/generated/api.md /proj "$pages")"
eq "matches a path pattern when the root is unknown" "/other/docs/generated/api.md" "$(generated_page_reason /other/docs/generated/api.md /proj "$pages")"
eq "a stub is fine" "" "$(generated_page_reason /proj/status/stubs/x.md /proj "$pages")"
eq "an unrelated file is fine" "" "$(generated_page_reason /proj/src/a.ts /proj "$pages")"
eq "a comment line never matches" "" "$(generated_page_reason '/proj/# comment' /proj "$pages")"

