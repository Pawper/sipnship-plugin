# The drive's tick asks, before it starts Claude, whether the project's saved workflow gives small changes to a Hermes agent
# and who can work now (scripts/drive/hermes-turn.js): a project that saved nothing, or no Hermes, is left exactly as it was;
# Claude out of usage (by its own words, kept until its retry time) sends the one fit job to a Hermes agent, one job at a
# time for the project, claimed and released however it ends; a failed job is left for Claude with a note, once; a tick that
# ended leaves no Hermes agent behind. The agent and every outside step are stand-ins: no model runs, nothing reaches GitHub.
section 'the drive gives a round to a Hermes agent when Claude cannot take it'
. "$root/tests/node-cases-lib.sh"
node_cases "a project with no saved Hermes choice starts exactly the commands it did before; Claude keeps its round while it can work; out of usage the one fit job goes to Hermes with the choice the workflow named, under a claim on the lane and the job, released when it ends, fails, throws or is stopped; a failed job is not tried again on the same words; neither choice able says why and when Claude is asked again; a left-behind agent is ended by the next tick" "$root/console/test/hermes-turn.test.js" '.'
