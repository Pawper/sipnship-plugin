section 'labels over REST, and waiting on a machine'
eq "the state label replaces the old one and keeps the rest" '{"labels":["bug","task","state:in-progress"]}' "$(state_labels_json 'bug
state:ready
task' 'state:in-progress')"
eq "no labels yet" '{"labels":["state:ready"]}' "$(state_labels_json '' 'state:ready')"
eq "a quote in a label survives" '{"labels":["say \"hi\"","state:ready"]}' "$(state_labels_json 'say "hi"' 'state:ready')"
eq "no new label takes every state label off and adds none, which is a closed issue's labels" '{"labels":["bug"]}' "$(state_labels_json 'bug
state:ready' '')"
eq "all queued is waiting on a machine" "yes" "$(checks_queued_only 'queued
queued
completed')"
eq "one running is waiting on tests" "no" "$(checks_queued_only 'queued
in_progress')"
eq "nothing queued is not" "no" "$(checks_queued_only 'completed')"
eq "queued with no runner online: stop" "stop" "$(runner_stall yes 0)"
eq "queued with a runner online: wait" "" "$(runner_stall yes 1)"
eq "queued and the runners unreadable: say so" "unknown" "$(runner_stall yes unknown)"
eq "running: wait" "" "$(runner_stall no 0)"

