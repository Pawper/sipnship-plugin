section 'force_push_reason'
eq "--force" "--force" "$(force_push_reason 'git push --force origin main')"
eq "--force-with-lease" "--force-with-lease=main" "$(force_push_reason 'git push --force-with-lease=main origin main')"
eq "-f" "-f" "$(force_push_reason 'git push -f')"
eq "combined short flags" "-uf" "$(force_push_reason 'git push -uf origin x')"
eq "plus refspec" "+main" "$(force_push_reason 'git push origin +main')"
eq "quoted plus refspec" "+main" "$(force_push_reason "git push origin '+main'")"
eq "after git -C" "--force" "$(force_push_reason 'git -C /repo push --force')"
eq "plain push is fine" "" "$(force_push_reason 'git push -u origin feature')"
eq "a commit named force is fine" "" "$(force_push_reason 'git commit -m "force"')"
eq "push in a later command" "-f" "$(force_push_reason 'git fetch && git push -f')"

