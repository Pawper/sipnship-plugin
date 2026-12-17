# Stop and the clean-up of a job left behind end SipNShip's own Hermes agent only when it is still the one that was started.
# On Linux that is the start ticks and the boot they were counted in, never the program's name or path, which a program may
# change while it runs; a state file of an earlier form never ends anything; macOS and Windows compare as before.
section 'a process is known by its start and boot on Linux, not by its name'
. "$root/tests/node-cases-lib.sh"
node_cases "a program that renames itself is still ours, a different program under the same number and an earlier form of identity are left alone, and an unreadable system is never a guess" "$root/console/test/process-identity.test.js" '.'
