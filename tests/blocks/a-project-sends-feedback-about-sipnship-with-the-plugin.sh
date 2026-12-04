section 'a project sends feedback about SipNShip, with the plugin version and what failed (#2702)'
fb_dir=$(mktemp -d); fb_cli="$fb_dir/cli.sh"
printf '#!/bin/sh\nfor a in "$@"; do printf "[%%s]" "$a"; done; echo\n' > "$fb_cli"
fb_out=$(SIPNSHIP_CLI="sh $fb_cli" sh "$root/scripts/feedback.sh" --failed block-delete.sh "the hook refused a safe move")
eq "the words, the failing script and the plugin's own version go to the one command" "1" "$(printf '%s' "$fb_out" | grep -c '^\[feedback\]\[the hook refused a safe move\]\[--failed\]\[block-delete.sh\]\[--plugin-version\]\[[0-9][0-9.]*\]$')"
eq "the project's name goes only when the builder allows it" "0 1" "$(printf '%s' "$fb_out" | grep -c 'with-project') $(SIPNSHIP_CLI="sh $fb_cli" sh "$root/scripts/feedback.sh" --with-project "x" | grep -c 'with-project')"
eq "no words is refused with a line saying what to give" "1" "$(SIPNSHIP_CLI="sh $fb_cli" sh "$root/scripts/feedback.sh" 2>&1 | grep -c 'Say what happened')"
block_end

