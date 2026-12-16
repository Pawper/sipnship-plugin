# specs/030-plugin-wake: a wake that stepped back because the project's own drive run was going is held, once, and taken again as a
# wake (so the check runs) when that run has ended. The cases run in console/test/wake-held.test.js (node); every outside step is a stand-in.
section 'a wake that stepped back for the project'"'"'s own run is held and taken again'
. "$root/tests/node-cases-lib.sh"
node_cases "a wake that steps back names its run; a project with no drive-wake.yml runs the same commands and asks GitHub nothing; a look is never held; the held run is asked about no more than every two minutes, by REST, for its one number; once ended the wake is taken again as a wake, not a look; it is given up after the run's own time limit and the log says so; at most one is held; nothing approved any more starts no model; a round the runner already started is turned away by the claim" "$root/console/test/wake-held.test.js" '.'
