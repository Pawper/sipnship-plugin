section 'long_command_reason'
eq "a short titled command is fine" "" "$(long_command_reason 'git status' 'Show the working tree')"
eq "no description is named" "no description" "$(long_command_reason 'git status' '')"
eq "a whitespace description is no description" "no description" "$(long_command_reason 'git status' '  ')"
eq "too many lines is named by count" "14 lines" "$(long_command_reason "$(seq 1 14 | sed 's/^/echo /')" 'Echo fourteen lines')"
eq "too many characters is named by count" "1200 characters" "$(long_command_reason "$(head -c 1200 /dev/zero | tr '\0' 'x')" 'A long one')"
eq "the limits can be set" "3 lines" "$(long_command_reason 'a
b
c' 'Three' 2)"
eq "a long quoted body is not counted" "" "$(long_command_reason "gh api -X POST repos/o/r/pulls -f title=x -f body=\"$(head -c 1500 /dev/zero | tr '\0' 'y')\"" 'Open the pull request')"
eq "a long quoted body with newlines is not counted" "" "$(long_command_reason "gh api -f body=\"$(seq 1 30 | tr '\n' ' ' | sed 's/ /\
/g')\"" 'Open it')"
eq "a long program in a heredoc still counts" "14 lines" "$(long_command_reason "python - <<'EOF'
$(seq 1 12 | sed 's/^/print(/; s/$/)/')
EOF" 'Run it')"
eq "a rate limit is a refusal, not a sign-out" "yes" "$(gh_refusal 'GraphQL: API rate limit exceeded for user ID 1')"
eq "unknown owner type is a refusal" "yes" "$(gh_refusal 'unknown owner type: someone')"
eq "a sign-out is not" "no" "$(gh_refusal 'You are not logged into any GitHub hosts')"

