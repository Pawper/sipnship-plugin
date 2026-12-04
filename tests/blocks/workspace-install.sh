section 'workspace install'
ws=$(mktemp -d)
mkdir -p "$ws/pn/packages/a" "$ws/pn/packages/b" "$ws/pn/packages/notpkg" "$ws/np/libs/x" "$ws/np/apps/y" "$ws/per/web"
printf 'packages:\n  - "packages/*"\n' > "$ws/pn/pnpm-workspace.yaml"
printf "lockfileVersion: '9.0'\n" > "$ws/pn/pnpm-lock.yaml"
echo '{"name":"a"}' > "$ws/pn/packages/a/package.json"
echo '{"name":"b"}' > "$ws/pn/packages/b/package.json"
echo '{"name":"root","workspaces":["libs/*","apps/y"]}' > "$ws/np/package.json"
echo '{}' > "$ws/np/package-lock.json"
echo '{"name":"x"}' > "$ws/np/libs/x/package.json"
echo '{"name":"y"}' > "$ws/np/apps/y/package.json"
echo '{"name":"web"}' > "$ws/per/web/package.json"
echo '{}' > "$ws/per/web/package-lock.json"
eq "a pnpm-workspace.yaml makes a pnpm root" "pnpm" "$(workspace_kind "$ws/pn")"
eq "a workspaces field with package-lock.json makes an npm root" "npm" "$(workspace_kind "$ws/np")"
eq "separate packages are not a workspace" "" "$(workspace_kind "$ws/per")"
eq "pnpm members come from the glob, only folders with a package.json" "packages/a
packages/b" "$(workspace_members "$ws/pn")"
eq "npm members come from the workspaces array" "apps/y
libs/x" "$(workspace_members "$ws/np")"
eq "the root lockfile is named by the tool" "pnpm-lock.yaml package-lock.json yarn.lock" "$(workspace_lockfile pnpm) $(workspace_lockfile npm) $(workspace_lockfile yarn)"
h1=$(workspace_hash "$ws/pn" pnpm)
eq "the hash names the lockfile and each member" "3" "$(echo "$h1" | tr ',' '\n' | wc -l | tr -d ' ')"
echo '{"name":"b","dependencies":{"z":"1"}}' > "$ws/pn/packages/b/package.json"
eq "a member's package.json changes the hash" "1" "$([ "$h1" != "$(workspace_hash "$ws/pn" pnpm)" ] && echo 1 || echo 0)"
eq "yarn installs immutably" "yarn install --immutable" "$(workspace_install_command "$ws/np" yarn)"
eq "npm installs with ci" "npm ci --no-audit --no-fund" "$(workspace_install_command "$ws/np" npm)"
eq "pnpm installs frozen" "1" "$(workspace_install_command "$ws/pn" pnpm | grep -c 'pnpm install --frozen-lockfile\|pnpm@9 install --frozen-lockfile')"
eq "the queue installs a workspace from its root" "1" "$(grep -c 'ensure_workspace "\$em_kind"' "$mq_all")"
# A packages folder is reused only when an install finished in it (#2768):
# one left half-built or emptied by an interrupted install once read main
# as red in the batch checkout, because only the lockfile's hash was
# checked, never whether the install behind it had completed.
mkdir -p "$ws/unfinished/node_modules/some-dep" "$ws/finished-npm/node_modules" "$ws/finished-queue/node_modules" "$ws/empty/node_modules"
echo '{}' > "$ws/finished-npm/node_modules/.package-lock.json"
printf 'abc123' > "$ws/finished-queue/node_modules/.queue-lock-hash"
eq "no node_modules at all is not finished" "no" "$(install_finished "$ws/missing")"
eq "a node_modules with real files but no completion record is not finished: the install that was interrupted left it" "no" "$(install_finished "$ws/unfinished")"
eq "an empty node_modules, same" "no" "$(install_finished "$ws/empty")"
eq "npm's own record is a finished install, installed by hand outside the queue" "yes" "$(install_finished "$ws/finished-npm")"
eq "npm's record names itself" ".package-lock.json" "$(install_record "$ws/finished-npm")"
eq "the queue's own marker, matching the hash it was written for" "yes" "$(install_finished "$ws/finished-queue" abc123)"
eq "the queue's own marker for a different hash is not this install, finished or not" "no" "$(install_finished "$ws/finished-queue" xyz789)"
eq "the queue's own marker read with no hash to match, by its mere presence" "yes" "$(install_finished "$ws/finished-queue")"
eq "the batch links main's packages only once main's own install is known finished" "1" "$(grep -c 'ew_main_ok=\$(install_finished "\$main_dir"' "$mq_all")"


