section 'status page'
fixtures=$(mktemp -d)
mkdir -p "$fixtures/stubs"
printf 'name: Sign in\nstate: done\nissue: #3\nnote: Password and magic link.\n' > "$fixtures/stubs/sign-in.md"
printf 'name: Billing\nstate: blocked\nissue: #9\nnote: Waiting on the payment provider.\n' > "$fixtures/stubs/billing.md"
printf 'state: in progress\n' > "$fixtures/stubs/export.md"
printf '# comment\nDatabase: running\nMail: degraded\n' > "$fixtures/services.txt"
eq "stub_field reads a value" "Sign in" "$(stub_field "$fixtures/stubs/sign-in.md" name)"
eq "stub_field missing key prints nothing" "" "$(stub_field "$fixtures/stubs/sign-in.md" owner)"
page=$(render_status "$fixtures/stubs" "$fixtures/services.txt")
eq "one row per feature, sorted by file" "| Billing | blocked | #9 | Waiting on the payment provider. |
| export | in progress |  |  |
| Sign in | done | #3 | Password and magic link. |" "$(printf '%s\n' "$page" | grep '^| ' | grep -v -e 'Feature' -e 'Service' -e 'Database' -e 'Mail')"
eq "services table" "| Database | running |
| Mail | degraded |" "$(printf '%s\n' "$page" | grep -e '^| Database' -e '^| Mail')"
eq "not-done list leaves out done" "- Billing (blocked)
- export (in progress)" "$(printf '%s\n' "$page" | grep '^- ')"
eq "no services file, no services section" "" "$(render_status "$fixtures/stubs" "$fixtures/none.txt" | grep '^## Services')"
printf 'name: Only\nstate: done\n' > "$fixtures/stubs/billing.md"
printf 'name: Only\nstate: done\n' > "$fixtures/stubs/sign-in.md"
printf 'name: Only\nstate: done\n' > "$fixtures/stubs/export.md"
eq "all done says so" "Nothing. Every feature is done." "$(render_status "$fixtures/stubs" | tail -n 1)"

