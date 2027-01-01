section 'audit helpers'
eq "issues without a state label" "12
15" "$(issues_without_state '12 bug,task
14 state:ready,task
15
16 task,state:parked')"
eq "closing refs, unique, in order; a plain mention or Part of is not one" "4
12" "$(closed_refs 'Closes #4 and fixes #12; see #4 again, Part of #7. closes #4')"
eq "no closing refs, nothing" "" "$(closed_refs 'no numbers here, see #4')"
eq "clean audit says nothing" "" "$(audit_comment '' '')"
eq "missing only" "Open issues with no State label:
- #12
- #15" "$(audit_comment '12
15' '')"
eq "stale only" "Issues still open and labeled ready after their PR merged:
- #4 (merged in #30)" "$(audit_comment '' '30 4')"
eq "both, with a blank line between" "Open issues with no State label:
- #12

Issues still open and labeled ready after their PR merged:
- #4 (merged in #30)" "$(audit_comment '12' '30 4')"
eq "red main comes first" "Main is red and the issue is still open:
- #77

Open issues with no State label:
- #12" "$(audit_comment '12' '' '77')"
eq "red only" "Main is red and the issue is still open:
- #77" "$(audit_comment '' '' '77')"

eq "the drive's own issue, and the audit, queue and standing ones, are never a finding (#7190)" "30" "$(issues_without_state '20 drive
21 audit,task
22 queue
23 standing
30 task')"
