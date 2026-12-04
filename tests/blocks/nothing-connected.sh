section 'nothing connected'
. "$root/tests/node-cases-lib.sh"
node_cases "the plugin offline sends no heartbeat and ends once no session is seen" "$root/console/test/wake.test.js" 'nothing connected'
