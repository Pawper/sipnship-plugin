section 'needs_rerun'
eq "no overlap merges" "no" "$(needs_rerun 'app' 'docs')"
eq "overlap reruns" "yes" "$(needs_rerun 'app tests' 'data app')"
eq "other on main reruns" "yes" "$(needs_rerun 'app' 'other')"
eq "other on the PR reruns" "yes" "$(needs_rerun 'other' 'docs')"
eq "ci on main reruns" "yes" "$(needs_rerun 'app' 'ci')"
eq "main unchanged merges" "no" "$(needs_rerun 'app' '')"
eq "an unclassified file on the PR merges when main has not moved" "no" "$(needs_rerun 'ci docs other' '')"
eq "blank main classes count as unmoved" "no" "$(needs_rerun 'other' ' ')"

