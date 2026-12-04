section 'no test fails on how long something took'
# Time is watched, never gated: a measured duration is printed as a time line
# and warned about, and no check passes or fails on seconds.
eq "no -le or -ge check on a measured duration in the suite" "0" "$(suite_text "$root/tests/run.sh" | grep -nE '\[ "?\$\{?(sb_took|tl_secs|[a-z_]*took|[a-z_]*elapsed|[a-z_]*duration)\}?"? +-(le|ge)' | grep -vc 'grep -nE')"
