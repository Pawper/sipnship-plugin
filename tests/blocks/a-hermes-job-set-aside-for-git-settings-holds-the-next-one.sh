# A Hermes job set aside because git's settings changed while it ran leaves them changed, and git runs the commands those settings name.
# So the round keeps what the settings were and what they became (in the rounds' lasting folder, outside the project and its copy),
# and while a setting the job added or changed still has the value it left, no Hermes job starts there and no git command runs there,
# not even `git status`: proved with a git stand-in that writes down every call. The hold is by what the job changed, not the whole
# file, so ordinary git writing its own lines (a push with -u) does not release it; it is found from any worktree of the repository.
# The drive says it once, in plain words. Put back by hand, or changed on purpose after the set-aside, and rounds go on by themselves
# with nothing to confirm; a change made between two jobs that were not set aside is never held. SipNShip only reads the settings.
# Everything outside is a stand-in: no real Hermes, no model, no network. The trial folders are made in the machine's own temporary
# folder, git is told not to look above them, and the rounds' folder is a folder of the trial's own.
section 'a Hermes job set aside for git settings holds the next one'
hh_g() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
hh_before=$(hh_g)
hh_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hh_dir=$(mktemp -d "${TMPDIR:-/tmp}/hh-XXXXXX")
hh_all=$(node "$(hh_m "$root/tests/hermes-hold-cases.js")" "$(hh_m "$hh_dir/one")" 2>&1 | tr -d '\r')
printf '%s\n' "$hh_all" | grep '^NOT RUN'
hh_out=$(printf '%s\n' "$hh_all" | grep -v '^NOT RUN' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
hh_want="a-change-between-two-jobs-is-not-held=ok a-change-made-on-purpose-after-a-set-aside-is-not-held=ok an-unrelated-setting-from-ordinary-git-is-in-the-file=ok and-the-hold-stays-on=ok no-change-no-hold=ok next-job-is-not-started=ok said-once-holds-for-every-later-look=ok set-aside-keeps-what-they-were-and-became=ok settings-put-back-rounds-go-on=ok sipnship-never-edited-the-settings=ok the-drive-says-it-once=ok a-push-with-u-alone-holds-nothing-and-the-next-job-starts=ok a-push-with-u-during-the-job-writes-its-lines=ok a-push-with-u-plus-a-filter-is-held-and-only-the-filter-is-said=ok a-branch-remote-that-is-a-url-is-held=ok a-branch-remote-naming-a-remote-the-config-did-not-have-is-held=ok the-existing-set-aside-also-trips-on-a-push-with-u-during-the-job=ok the-lines-of-gits-own-are-kept-in-the-record=ok the-hold-was-moved-aside-not-deleted=ok the-hold-is-found-from-another-worktree-of-the-same-repository=ok the-hold-is-kept-in-one-place-for-the-repository=ok the-named-setting-removed-the-unrelated-lines-stay=ok the-record-is-in-the-rounds-folder-outside-the-project-and-its-copy=ok the-turn-starts-nothing-reads-nothing=ok the-words-name-the-setting-and-ask-a-person-to-look=ok the-words-never-show-a-value-that-may-be-a-command=ok the-words-say-what-makes-hermes-go-on=ok"
# Where a script can stand for git, the cases that watch every git call run too.
if ! printf '%s\n' "$hh_all" | grep -q '^NOT RUN'; then hh_want="$hh_want control-git-is-seen-when-it-runs=ok no-git-command-ran-in-the-project=ok checking-the-hold-runs-no-git-at-all=ok"; fi
hh_want=$(printf '%s\n' "$hh_want" | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
eq "a job set aside for changed git settings keeps what they were and became; no job and no git while a setting it left holds; ordinary git does not release it; said once; put back or changed on purpose and rounds go on; never edited" "$hh_want" "$hh_out"
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$hh_before" "$(hh_g)"
