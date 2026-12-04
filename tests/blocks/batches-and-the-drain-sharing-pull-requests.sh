section 'batches and the drain, sharing pull requests'
eq "a batch body's members" "303
305" "$(batch_members "$(batch_pr_body "$(printf '303\tAI fill\n305\tHighlights\n')")")"
eq "the drain drops an open batch's members" "301	false	sha	main" "$(drop_members "$(printf '301\tfalse\tsha\tmain\n303\tfalse\tsha\tmain\n305\tfalse\tsha\tmain')" '303 305')"
eq "and the batch itself" "" "$(drop_members "$(printf '306\tfalse\tsha\tmain')" '303 305 306')"
eq "no batch open, nothing dropped" "301	false	sha	main" "$(drop_members "$(printf '301\tfalse\tsha\tmain')" '')"
eq "a change a stopped batch's failure pointed at waits while its head is that commit" "302	false	b2	main" "$(drop_suspects "$(printf '301\tfalse\ta1\tmain\n302\tfalse\tb2\tmain')" "$(printf '301\ta1\n')")"
eq "and goes back in with a new push" "301	false	a9	main" "$(drop_suspects "$(printf '301\tfalse\ta9\tmain')" "$(printf '301\ta1\n')")"
eq "nothing suspected, nothing dropped" "301	false	a1	main" "$(drop_suspects "$(printf '301\tfalse\ta1\tmain')" '')"
eq "jobs waiting on machines are said with a rough time" "6 job(s) queued, 2 of 2 runner(s) busy; about 12 minute(s) at one job per runner. Waiting on machines, not on a failure." "$(queue_eta 6 2 2 4)"
eq "queued with no runner online" "3 job(s) queued and no runner online." "$(queue_eta 3 0 0)"
eq "nothing queued, nothing said" "" "$(queue_eta 0 2 2)"

