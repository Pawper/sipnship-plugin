section 'state_label_from_body'
body="### State

waiting on owner

### Outcome

Something."
eq "reads the field" "state:waiting-on-owner" "$(state_label_from_body "$body")"
eq "ready" "state:ready" "$(state_label_from_body '### State
Ready')"
eq "after launch" "state:after-launch" "$(state_label_from_body '### State
After launch')"
eq "no field, no label" "" "$(state_label_from_body '### Outcome
x')"
eq "empty response, no label" "" "$(state_label_from_body '### State

_No response_')"
eq "CRLF body" "state:parked" "$(state_label_from_body "$(printf '### State\r\n\r\nparked\r\n')")"

