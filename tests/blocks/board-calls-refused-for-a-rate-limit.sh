section 'board calls refused for a rate limit'
eq "gh's unknown owner type is a refusal" "yes" "$(board_refusal 'unknown owner type: someone')"
eq "a rate limit message is a refusal" "yes" "$(board_refusal 'GraphQL: API rate limit exceeded for user ID 1')"
eq "a secondary limit is a refusal" "yes" "$(board_refusal 'You have exceeded a secondary rate limit')"
eq "a missing field is not" "no" "$(board_refusal 'Project 3 has no State field')"
eq "empty output is not" "no" "$(board_refusal '')"

