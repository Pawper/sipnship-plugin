# specs/037-any-agent: a project that uses only Hermes. Hermes' own moments run the session sample's sending script; the cases run in console/test/hermes-sample.test.js.
section 'a Hermes session shows on Work with no other agent'
. "$root/tests/node-cases-lib.sh"
node_cases "a session starting, a tool call and a turn ending in Hermes each send its session, and a new reply reads as changed" "$root/console/test/hermes-sample.test.js" '.'
