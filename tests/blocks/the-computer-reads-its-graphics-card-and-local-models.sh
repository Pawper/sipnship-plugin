# specs/045-local-models: what the computer reads of its card, memory and local models, and what it sends. The cases run
# in console/test/local-models.test.js (node); the card's tool, the model server and the service are stand-ins.
section 'the computer reads its graphics card and local models'
. "$root/tests/node-cases-lib.sh"
node_cases "the card, memory and models are sent as figures and names, at most once a minute and only when changed; nothing without a local model server or a connection; only this computer is asked, and a shared memory is the card" "$root/console/test/local-models.test.js" '.'
