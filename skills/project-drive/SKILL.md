---
name: project-drive
description: One round of proposing what a project should do next from its board and its checks, and pursuing only what a person approved. Use on a timer (/loop or a scheduled session) or by hand. It reads the state, proposes goals, stops for approval, then lands, fixes, starts and sets right only the approved ones, and interrupts a person again only for a decision.
---

# Project drive

There is no goals file. The board, the CI state and the project's own checks say what is true: an issue
labeled ready is work that could start, a green pull request is work that could land, a red one is work that
needs fixing, an audit comment is a record that drifted. This skill reads that state, proposes what to do about
it, and does nothing until a person says which parts to do. The loop is the timer; the proposal is the ask;
the audit is the check without the work; a person is interrupted for an approval and for a decision, never for
a status report.

One invocation is one tick: do the next step, then end. No wait loops. A tick either proposes or pursues an
approved proposal, decided in step a.

## Asked whether rounds are running

Rounds belong to SipNShip and are switched on from the dashboard of a connected project; they are never a timer on the builder's computer. When someone asks whether a drive is running, answer from the drive issue and the connection: no drive settings file, no drive issue or no connection means the project has no rounds yet, and connecting comes first. With Auto Drive on, SipNShip wakes the rounds itself: a round's last change landing, ready work appearing, a press or an answer wakes the builder's own listener; so when a round did not start, never offer an hourly or scheduled task on their computer, and say instead that the product wakes rounds and what the drive issue and connection show. Never offer to make a scheduled task on their computer. The template sync names what is still owed (`rounds:` lines) and, with `--apply`, adds the settings and files the drive issue.

## Rounds of units

The drive works the ready list in rounds, so many issues land in little time without overwhelming the queue.

- **A unit** is one agent, one worktree, one pull request. It is a bundle of issues that touch the same files,
  or a loose issue that shares files with nothing else. The plan script makes the bundles (step c,
  `dispatch`).
- **Units in a round share no area**, so their pull requests batch together and land in one pass. An area is
  a name from the list the project keeps in `.claude/areas.txt`: one area a line, its name and then the paths
  it covers (its spec folder and source folders; a folder ends in `/`). A unit names its areas from that list,
  by name or by a path inside one, so two units in the same files are seen as such whatever words they use.
  `publish-round.sh` refuses two units that share an area, with what to do: bundle them, or hold one behind
  the other. When two issues in one area must still run side by side, an `apart:` line says why, and the
  Work tab shows it. A project with no such list needs none written and nobody is asked for one: a unit names
  the files it changes, or names none and takes its issues' `Touches` lines.
- **File to fit one change.** An issue is written to fit one pull request: when a request has more than a few
  unrelated points, split it into issues at filing (`scripts/issue-open.sh`), one per change, so none is built in
  pieces and left open. A leftover is filed the same way, before the pull request that leaves it opens.
- **Name the files in the first line, or the issue is not filed at all (#3196).** An issue opens with a line
  naming the files or area it touches (`Touches: src/beds/ specs/030-watering/`); `scripts/issue-open.sh`
  refuses a body that does not open with one, naming the line to add, rather than filing an issue the plan can
  only hold and say nothing useful about until a person happens to press Start now and reads the reason by
  hand. An agent filing a leftover names the files it just worked in, the same way it would for any other
  issue. A filer with no files to name yet (the coordinator, taking down a person's feedback before it has
  been read in full) sets `ISSUE_OPEN_TOUCHES_LATER=1` and works the files out as its very next step, writing
  the `Touches:` line onto the first line of the issue itself (`scripts/drive/name-files.sh N PATH PATH`; only the
  first line of the issue's own text is read, by the plan and by the service, never a comment) before the drive plans it; never leave such an issue unplanned with
  no line at all. The plan places an issue by the paths in its whole text, and by its spec line or its title
  when they say an area; an issue that still names none when the plan reads it is held, and a `name-files` goal
  (below) proposes the agent that names its files.
- **Feedback during a round joins the plan, not a new agent.** When a person brings up a change while a round
  runs, the coordinator files it as a ready issue (`scripts/issue-open.sh`, State ready) and leaves the
  planning to the drive. The files are rarely known yet at that moment, so file with
  `ISSUE_OPEN_TOUCHES_LATER=1` and add the `Touches:` line right after, once a reader has looked at what the
  person described (above). An issue in an area a running unit owns goes to that unit: the same agent, in the
  same pull request or the one after it, published again with the issue on that unit's line. Otherwise it
  waits in Ready for the next round, where the plan looks at it beside the others and bundles it. Three
  exceptions start work at once: the person says to start it now; something is broken and blocks work; or it
  is a fix to an open pull request that is red or conflicts with main. A round published by hand is held to
  the same rule: `publish-round.sh` refuses a unit in an area the running round owns.
- **Bundles rank before loose issues**: a round fills with the units that carry the most issues first, up to
  `unitsPerRound`. Splitting one big issue into parts is not a bundle.
- **Only work that can clash holds other work.** A change that edits code, or an agent building, holds what
  shares its files; a design held for the builder's read lands nothing and holds nothing. A whole folder on an
  issue's `Touches:` line (`plugin/`, `packages/service/src/`) holds nobody either: that issue holds by the
  files it names and by what its open change really edits. The round's note says when a folder line would have
  held others back ("name the files"), and when one issue is holding back more than a few.
- **A wait is read from the issue's own words.** Every "It waits on #N" counts until that issue closes. An
  issue released as waiting for a new failure stays held until its text is edited or someone comments on it,
  such as to record the failure; an updated time alone never proposes it again.
- **A hold takes no slot twice.** An issue the drive published as a `hold:` in its last round, while its
  reason is still true (what it waits on is still open, its pull request still open), is left out of the next
  plan's slots, so they go to the next ready unit, after the project's `priorities`. The `defer` line says how
  many held issues kept out of the round, so a small round is explained. A held issue's reason is read again
  each run; when it ends, the issue is planned like any other.
- **A project's plugin or CI work goes in one bundle.** Issues touching `plugin/`, `scripts/ci/` or
  `.github/` share one test suite, so they always clash; the plan puts every such issue into one bundle and
  holds plugin work while a plugin unit is running.
- **A draft for the builder's read is its own unit.** Work that will be held for the builder's read when it
  opens (a change under the specs or mocks folders alone, or an issue that says it is a draft for their read and
  touches no code) is never bundled with work that needs no read: `reads_held` in `bundle-lib.sh` tells them
  apart from the issue's words and its files, and the draft goes in a unit of its own, started beside the rest
  and keeping only the files no other unit has. If a change in progress turns out to need a hold, split it
  before opening the pull request: the part to read is its own pull request with `Queue: hold`, the rest lands.
  A design is held when it opens, by the queue itself (`hold_designs`): a change of only specs and boards, or a spec with an open decision, gets `queue:hold` and its issue moves to Waiting on you; the build filed as its leftover is held with a comment saying it waits on the read, and no agent starts on it. An agent without the queue opens it with `Queue: hold` and holds that build the same way.
  The Work tab says on a held change how many other changes wait behind its read.
- **One round, and it takes new units.** A round lands as one batch, but it is not closed to new work: a
  proposed unit that shares no area with any unit running in it (asked for by name or not) starts at once, as
  a unit of that round. `approval.sh` lets such a `dispatch` through and holds one that shares an area with a
  running unit, or whose areas are unknown, saying so on a `held:` line; it waits for that unit alone. When you
  start the added units, publish the round as `status: started` with only the new `unit:` lines:
  `publish-round.sh` keeps the units still at work in the marker beside them, so the round stays one. A
  round has landed once none of its issues is In progress and none of its pull requests is open and not held,
  whatever State its issues were left in; its holds end in that same run. Landing, fixing and asking go ahead
  meanwhile.
- **In progress is not taken on faith.** An issue is In progress only while an agent is on it. Before it judges
  whether the round has landed, the plan checks each In progress issue: with no open pull request and nothing
  touched in two hours (no comment, no commit on a branch named for it or for any issue of its unit), or with
  its pull request held for the person, it is not a running unit. The issues of one started unit are touched
  together and go back together, and an open pull request that names an issue in a `Part of` line, or is its
  unit's own `pr`, counts as its pull request. The plan prints a `stale:` line naming it and sets it right over REST: back
  to Ready, or to Waiting on you when its pull request is held, with the hold's ask on it (one question,
  numbered choices, exactly one recommended). The queue does the same at a merge: an issue a merged pull request
  left In progress returns to Ready. Never leave an issue In progress with nobody on it.
  A project's first look moves none of them: it lists the moves in one question on the drive issue, and they stay
  unmade until the person writes "move them" there. Never answer that question for them or make the moves by hand.
  A round has landed when every unit's pull request has merged or closed, whatever its issues show: an issue
  of such a unit that the pull request did not name (found already done, or left in part, with a closing note)
  does not hold the next round, and the plan sets it back to Ready on that tick with a `stale:` line, not two
  hours later. `approval.sh` holds a dispatch only while a unit has an open pull request (held ones too) or has
  none yet and an issue In progress. A drive without this reading does it by hand on the tick: for each started
  unit whose pull request is no longer open, put every issue of it still In progress back to Ready (one comment
  saying the pull request landed without it), then plan.
  An issue that an open pull request already closes (a `Closes #N` line, in a member of the running batch or in
  a held one) is never proposed as `dispatch`: the plan prints a `hold` line naming the pull request instead.
- **Every open pull request keeps moving**, except one held for the builder to read (`queue:hold`, or a
  `Queue: hold` line; a unit's brief says a change for the owner's read opens with that line in its body, and `pr-open.sh` adds the label from it). Send no fixer and no merge-main to a held one, red or conflicting: its rule checks show
  on its card for the builder, and it runs no test parts until they let it land (`full_run_decide`). The plan
  reads each open pull request
  over REST and its `mergeable_state`: one that conflicts with main and is not held by the queue is a
  `merge-main` goal, and a red one no unit owns is a `fix-pr` or `set-aside` goal like any other. Nobody has
  to ask for this. Never put two agents on the same pull request: one a running unit owns goes to that unit's
  agent, not a new one. And never send an agent to a pull request someone else is already working on: one
  whose last push (the head commit's time, never the pull request's update time) is under 10 minutes old when red, or under 30 when it conflicts, has an agent at work (a comment, your own post, a worktree or a check re-run never counts: none ends when the agent does),
  so the plan shows it on an unnumbered `busy` line instead of `merge-main` or `fix-pr`, and a later
  tick looks again.
- **A `closes:` line in the plan is acted on by the coordinator, on the tick that prints it.** It means an open pull request
  names no issue it closes, and it is not a numbered goal. Run `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/closes-pass.sh" --apply`:
  a change that is only a spec and mocks, a design-only one held for the builder's read included (the hold stays), gets a small
  issue filed In progress and a `Closes #N` line; any other change is listed for a person, so leave one ask on its issue (or on the
  pull request when it names none) saying which issue it should close. It is safe to run again, and no agent is sent for it.

## a. Read the state and the standing approval

**A scheduled tick starts with no model reply.** Before reading anything, run
`sh <plugin path>/scripts/drive/wake-check.sh`. Before anything else, by script, it brings the checkout it runs
from level with main (`checkout_level_with_main`, `scripts/drive/checkout-lib.sh`): a checkout left behind for
hours would read every fact that follows as stale as it was itself (#3315). It prints nothing while already
level; one line, `checkout: N commit(s) behind main and could not be brought level with it`, when a
fast-forward is not possible (local changes, or no network) — carry that line into the round's report too. It
runs the plan, which publishes the proposed round to the Work tab by itself, then reads the approval and the
requests owed with plain scripts. It runs two scripts of its own, so no model decides either:
`release/update-if-behind.sh`, before the plan, brings the installed copy up to the newest published version when
it is behind, and `release/prepare.sh`, beside the plan and the approval so it delays neither, prepares the release (issue, bump, pull request) when plugin changes sit on main with
no release open. **In a project that holds the plugin's own source** (a `plugin/.claude-plugin/plugin.json`
file of its own, this project included), that release step runs from **the project's own checkout**, never an
installed copy that may be older — `release_prepare_script` (`release-lib.sh`) picks it, so a fix that lands in
the step mends it at once rather than wait on a release of its own, which the step itself would then be needed
to prepare; it could never mend itself (#3315). Every other project, which only consumes the plugin, is
untouched. When the checkout above could not be brought level with main, the step is not attempted at all: a
release prepared from a checkout known to be stale would only fail for a reason main may already have fixed,
which is not a new gap to file — the one line above already says why, and `wake-check.sh` prints
`release: not attempted; the checkout is behind main (see above), so it is left for the next tick` instead.
Carry their lines (`plugin: moved from X to Y`, and `release: opened ...`, which comes once the approval has
been read) into the round's report on the drive issue. While the release is being prepared the plan names it and
proposes no second one. The look also prints the plan's `published:` or `not published:` line; carry a
`not published:` line into the round's report on the drive issue, in its own words. A plan that ran out of
time says so there and names the step it was in; the look then prints `nothing: the plan did not finish ...`
and starts no owed request that tick, because there is no plan to turn it into units (a fix agent owed
for a red change still starts). When it prints
`nothing: ...`, end the tick with those lines: no plan of your own, no report. The one thing written first is
the daily summary: when the look's last line is `summary: due; ...`, write it once (see The daily summary), even
though nothing is started, and then end the tick. When it prints
`start: ...`, go on, and read the plan it already ran from `.scratch/drive/plan.txt` instead of running it
again. The scheduled task itself runs on `roundModel` (Config), so even a tick that goes on is not on a heavy
model; a decision that needs one is a dispatched agent, which the model check can see.

**The look keeps a floor of its own (#2863).** The PreToolUse hook that refuses a single `gh` command when the
hour's budget is low never sees the many calls a look's own process makes once it has started, so the plan
checks the same floor itself, before it reads the board: below it, it says so ("GitHub's hourly budget is
nearly spent..."), stops before the GraphQL read, and skips to `not published:`, so a look never spends the
rest of the hour to zero by its own doing. `wake-check.sh` reads that same line and ends the tick there too,
rather than reading the drive issue and the approval afresh. This local floor runs on every tick, scheduled or
not, since a scheduled workflow run has no Claude Code hook watching the calls its own shell makes.

**An identity of its own, where one exists.** When the owner sets `SIPNSHIP_DRIVE_TOKEN` (as the queue's own
`QUEUE_MERGE_TOKEN`, `scripts/ci/QUEUE.md`), `wake-check.sh`, `plan.sh` and `claim.sh` export it as `GH_TOKEN`
at their very start, so every `gh` call that process and the scripts it runs make afterward sign in under it
instead of the owner's: a builder's own hourly budget stays theirs. This machine's own tally of calls (kept
locally, by kind, for the brief's spend line) is also posted once a tick to the service
(`scripts/drive/spend-send.sh`, never a gate: a repository with no identity to sign in under, or a send that
fails, is skipped quietly), so Cost shows the drive, the agents and check polling beside the app's own reads.

**One look reads each answer once.** Several of a look's scripts read the same things: the drive issue and its
newest comments, the open pull requests, each head commit's checks. While the wake check's look runs, a gh of its
own comes first on the path (`scripts/drive/look-gh/gh`, `look-cache-lib.sh`): it passes each read to the real gh
with gh's own response cache on, kept in a folder of the look's own under `~/.sipnship/look-cache`, so the same
request read again in the same look costs nothing. A write empties what it could have changed first (the issue it
wrote to and the lists), the plan's end empties it all, and the folder goes when the look ends, so an agent it
starts reads afresh. Counted against the suite's stand-in (`tests/look-count.sh`), a look on a small board went
from 62 calls to 46. `LOOK_CACHE=off` turns it off.

First make sure the picture is complete. Labels and titles are not the state; bodies and comments are. Run
`/project-status`, which has light readers summarize only the items that changed since their last summary and
leaves you one line per item. On a quiet board that is no readers at all. A proposal made without it is made
from labels alone, and the plan script says so in its first line.

Then run the plan script (unless the wake check ran it this tick). It gathers the facts, adds what the digest
shows, prints a numbered proposal, and publishes that proposal as the proposed round on the Work tab:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/plan.sh" --snapshot
```

The facts: open pull requests with CI state and mergeability, issues labeled ready, in progress and waiting
on owner, the audit issue's latest comment, red-main issues, whether a queue log was written in the last two
hours, the last commits on main. If the session brief printed at session start, it already shows most of this.

Then check whether a proposal is already approved:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/approval.sh"
```

It prints the approved goals and who approved them, or one line saying why there is nothing: no drive issue,
no proposal, no reply yet, or a reply that approved nothing. A reply that approved nothing and was not "none"
is answered once on the drive issue (`reply-answer.sh`, run by the wake): nothing was started, and how to reply.
A reply is read by its first line alone: all, none, numbers, or all but numbers, with a short lead-in or ending
(`reply-lib.sh`); the drive's own notes are never a reply. A reply that named a goal but approved none of it
says which check held it in the same breath, not only the reply: a proposed unit on no known area, or a goal
already recorded done in an earlier look and so never derived again from the same static proposal (`#2052`,
`#3192`, `#3312`) — the stall line (`wake_repeat_note`) carries that same reason once the round has been
proposed three times running with nothing started. This step is cheap on purpose: a timed wake that finds
nothing approved should cost a few calls and end.

**Auto Drive.** The drive issue may carry the label `drive:auto`, which the builder sets with the Auto Drive
switch on the dashboard or by hand on GitHub. Both scripts read it with the one REST call that finds the drive
issue; the plan's last line says which it is. With the label on, approval is standing: `approval.sh` approves
the latest proposal whole, ending "approved by Auto Drive", so the round starts the next round as soon as the
current one has landed (its last pull request merged), with no reply. "Start this round" on the dashboard
still starts it at once: SipNShip's app leaves it on the drive issue as `Queue request: start-round by LOGIN`,
and `approval.sh` approves the proposal whole for that person, even while a round runs. A round published
with `publish-round.sh` counts as the proposal when no numbered one covers it, one `dispatch` goal per unit,
and once that round is published as started, the request is spent. With the label off,
dispatch only on a reply or that request: post the proposal and wait, as below. **What a `start-next` request may
start with Auto Drive off (#2561):** the request is a person's word about one issue, so it starts that issue whether
or not Auto Drive is on, and the work is really done (claim, agent, branch); or it waits and claims nothing. A tick
never claims an issue and walks away: one that ends with a claim of its own and no branch or open change frees the
claim and sets the issue back to Ready before it ends (`claim-stale.sh --apply`, the workflow's last step), with one
note saying nothing was built, and its summary and the log say what it claimed and that it built nothing.

**Asking about Auto Drive, once.** A project whose drive issue has never had the question answered is asked,
not left waiting for a reply every round. Before posting a proposal, or waiting on one, run:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/auto-ask.sh"
```

`ask N` means the question is owed on drive issue N. In a session, ask it with the question tool, as one decision
with two choices and one recommended: "Start by themselves: each round starts as soon as the one before it has
landed. Recommended. Your project keeps moving while you are away." and "Wait for me: each round waits for your
reply." Say with it that "on" also needs something that starts the rounds (a computer that is on with its
listener turned on, or a session left working on the project) and changes that may land by themselves once their checks pass, and say which
of the two this project has. Record their answer with `auto-ask.sh on` or `auto-ask.sh off`. `on` also prints a
`starts:` line, what starts a round from this computer: tell the builder that line in your own reply, and carry on
with this look so the first round starts now rather than at the next one. With nobody there,
run `auto-ask.sh round`: it puts the same question on the drive issue, once, and a later look reads the reply
`auto on` or `auto off` (the wake does this itself when the proposal has no reply). Any other line it prints means
there is nothing to ask. Never turn Auto Drive on without the builder's own answer.

**How rounds are switched on, and what the switch means (#7094).** Rounds that start by themselves are the Auto Drive
label `drive:auto`, and this skill sets it: the question above is the builder's one decision, answered in the session
with `auto-ask.sh on`, so it is never a switch only the builder can press, and never a reason to wait without asking.
Once it is on, a round starts as soon as the one before it has landed, so do not ask whether to start the next one;
ask only about a real conflict. With it off, say once how to turn it on and that a round waits for a reply.

**Requests from the Work tab.** SipNShip's app also leaves `Queue request: start-next #N by LOGIN` and
`Queue request: start-now #N by LOGIN` and `Queue request: hold-agent #N by LOGIN` and `Queue request: send-agent
#N by LOGIN` on the drive issue. They are a person's word about one issue, so they
need no proposal or reply. Read them on every tick, whatever `approval.sh` said:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/work-requests.sh"
```

It prints one line per request still owed, `start-next N by LOGIN`, `start-now N by LOGIN` (N is 0 for the round-wide button; one that carries the builder's own words prints as `start-now ? by LOGIN: WORDS`, one line each, so read the words and match each to its issue; `Queue answer: start-now #0: ...` spends them all), `hold-agent N by LOGIN`,
`send-agent N by LOGIN` or `start-round by LOGIN`, or nothing. Do each (step c). Every request is answered on the drive issue in the fixed
form `Queue answer: KIND #N: outcome` (start-round's N is 0), one comment each, saying what happened or what it
waits on, so the dashboard's waiting line ends; a request still printed on the next tick is one you owe, so answer
it then. A request nobody answers tells the person it did not happen: a start after a day, a hold after an hour
(`send-agent` too, within the hour).

**Rushing a change through the queue.** There are three ways, asked with `node "$CLAUDE_PLUGIN_ROOT/console/cli.js" land-next N` or
`node "$CLAUDE_PLUGIN_ROOT/console/cli.js" land-now N`, and the dashboard's buttons say the same words in their tips. Pick the gentlest one that
does the job: Land next for a change that should be in the next landing, Land now only when it must not wait for
anything (an agent's machine token may ask Land next; Land now needs the builder's own sign-in, so propose it to
them). A Land next on a change still in its checks is kept and goes in once its checks pass.

- Land next: Puts this change at the front of the next batch, with whatever else is ready. Nothing is paused while it waits. Only when its checks or its batch would otherwise wait for a machine do other changes' checks pause, and they start again by themselves once it has landed. No run of its own: it shares the next batch's one full run. It is offered once its checks have passed; until then only Land now is.
- Land now, on one change: Lands this change by itself, before everything else. Other changes' checks pause until it has landed, then start again by themselves. One full run for this change alone. It runs its checks first if they have not passed.
- Land now, on more than one change: Lands those changes together, as one batch of only them, before everything else. Other changes' checks pause until they have landed, then start again by themselves. One full run for all of them together, never one after another.

**A red change with nobody on it comes first (#1897).** The wake check also prints `fix agents owed: N, M` and a
`fix-agent N` line for each pull request whose checks ended red, that is not held, with a last push about five
minutes old and no `Fix agent asked` comment since that push (`scripts/drive/fix-owed.sh`; a quick look every ten
minutes finds them, with no plan and no model unless one is owed). **It is never one of somebody's own, though
(#3084).** The same look reads the claim the round's own dispatch reads (`claim-lib.sh`, the same TTL
`idle-lib.sh` uses): a pull request whose issue or itself carries a live claim, or whose last push is under
twenty minutes old whatever its claim says, is read as worked on, not owed, so the quick look never lands a
second agent in a worktree the first is still in. Before anything else this tick, and without planning the
board, dispatch one fix agent for each change `fix-owed.sh` does print (exactly as `fix-pr N` below says, never a
second on a pull request that has one), then leave one comment on that pull request with the line
`wake_fix_owed`'s companion `wake_fix_asked_comment` (in `scripts/drive/wake-lib.sh`) prints, so the next look reads it as
asked until a new push lands. The plan and the rest of the tick follow. A `fix-waits N: WHY` line means an agent would
be turned away at its claim (the issue is marked as taken, or a folder here has unsent work): send nobody, and say who
has it. A `fix-sent N` line means this look sent the unsent work of an agent that had ended; send nobody for it.

**A red main with nobody on it comes first too (#3122).** The wake check also prints `red main owed a fix, nobody on
it: #N` for an open red-main issue (`ci-red`) with no live claim and no comment from an agent since it opened,
counted from the issue's own opened time rather than a push (`scripts/drive/fix-main-owed.sh`; the same five-minute
grace and the same quick look as a red pull request, `fix-owed.sh`'s pattern). Dispatch it as `fix-main N` says below,
before anything else this tick and without waiting for a proposal or a reply: a red main left unattended for an
hour, once seen only at the next person-run round, is the gap this closes. Claim the issue first, the same way a fix
agent claims a pull request's issue (below), so a second look never sends a second agent once the first is on it.

**A fix agent claims before it touches the folder, the same way the unit's own agent did (#3084).** Claim the
issue the pull request closes with `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" ISSUE claim TOKEN fix PR` (PR is
the pull request it was sent to; without `fix PR` the open change itself turns the claim away, #3841, and the same
form works for `check`) before the worktree is touched, so the building agent (should it still be there) and anyone else reading the issue sees
the fix is claimed too. Every agent sent to a pull request takes this claim, one sent only to merge main in
(`merge-main`, `fix-conflict`) too, and stops with one line when it says `taken`: another agent is on that branch, or
another worktree has it out with work not yet pushed that changed within the claim's time limit (four hours). An older
worktree is nobody's: the claim goes ahead with a `note:` line naming it. Leave that folder alone: never stage or commit
anything in it, since its checkout is most often only behind the branch, and committing it would undo the branch's later
work. Work at the branch's newest commit in its own worktree, or in a new one of yours when only an old folder has it out
(`git worktree add --force PATH BRANCH`); commits the note names as not yet pushed are on the branch already, so that
keeps them. Never reset a branch to its remote (`checkout -B`, `branch -f`, `reset --hard origin/...`). Release the claim the same way
(`claim.sh ISSUE release TOKEN`) when the turn ends: it is kept while the change's checks run, as a builder's is, so
stay for them, or give the reason you must leave (`claim.sh ISSUE release TOKEN WHY`). If the turn ends with commits made but not pushed (the push was refused and
no side branch could take it either, or the turn ran out), say so plainly in the last comment, with the
commits' own hashes, before releasing the claim: the next agent starts from them rather than from the branch's
last pushed state.

**A green change the queue will not land comes first too (#3064).** The queue leaves one note on a change it refuses,
for each head commit ("The queue will not land this: ...", with the reason and the one step that fixes it), and the
same look prints a `fix-refused N: WORDS` line for one whose step an agent can take (files left uncommitted, a release
number to raise, the migration pattern to fix) with nobody sent since that note. Dispatch one agent to that pull
request's branch with WORDS as its brief: take that one step on the branch and push, nothing else. Then leave one
comment on the pull request with the line `refused_asked_comment "WORDS"` prints (in `scripts/drive/refused-lib.sh`;
it starts `Fix agent asked`), so the next look reads it as sent and the dashboard shows the agent on it; the queue
looks again after the push. A `refused-ask N: WORDS` line means two agents were sent and the queue still refuses: send
nobody, leave the ask `refused_ask_body "TITLE" "WORDS"` prints on the issue the change closes (on the pull request
when it closes none), and set that issue to `state:waiting-on-owner`. A database change to run and a release already
out are the builder's own steps, so the look prints nothing for them and the change's card already says so.

**A red change that waits on another open change is left alone (#5587).** When a change is red only because of
something another open change fixes, say so in one comment on the red one, naming it: `Waits on: #N`. No fix is
asked for it while #N is open, and the round says what it waits on; once #N ends, main is merged in and the checks
run again, and a failure of its own is proposed as before. A red main whose fix is already an open change (one that
closes the red-main issue) is not owed a second fix: if that change ends red, the fix agent goes to it (#5600).

**A change sent back with findings gets an agent, whatever its checks say (#4087).** A reader who did not write a change
pauses it and leaves one note beginning `Findings:`, the plain list of what to mend. Paused means it joins no batch, not
that nobody may work on it. The same look prints `fix-findings N: WORDS` for a paused change whose newest `Findings:` note
is newer than its last push, with nobody on it and no `Fix agent asked` note since: dispatch one agent to that pull
request's branch with WORDS and the notes since its last commit as its brief, and leave a `Fix agent asked` comment. When
the agent pushes, tell whoever paused it (one comment naming them, `pauser_note LOGIN PR COMMENTS`, #5121) so it can be read again and released. Offer the change in the round as a unit that can move (`findings_unit`, `findings_ahead` in `fix-side-lib.sh`): it leads new work in the same area and is not counted as stalled. Never send one
The plan does this by itself (#5160): its round holds that unit under the issue the change closes, so a `fix-findings` line and that
unit are one piece of work, for one agent. It tells the pauser itself too.
to a change nobody paused for findings: a paused change with no findings note is paused on purpose. "Send an agent"
on any open change works the same way; when none can be sent, answer `Queue answer: send-agent #N: not-sent: REASON`
with `not_sent_reason KIND DETAIL`'s words (`fix-side-lib.sh`: no agent free, the round's limit, a claim another agent
holds, the branch missing), never bare.

**A change set aside for a conflict gets an agent by itself (#3379).** When the queue cannot take a change because it
changes the same lines as main, it leaves one note for that head commit and labels the change blocked (a clash a plain
merge with main settles has no note: the queue's own update step merges main in, and no agent is needed). The same look
prints `fix-conflict N: WORDS` for one with nobody on it and no agent asked since that note, within a few minutes and
with nobody asking. Dispatch one agent to that pull request's branch with WORDS (the queue's own words) as its brief:
merge main in, fix the files, run their tests, push. Then leave one comment on the pull request with the line
`conflict_asked_comment "WORDS"` prints (`scripts/drive/fix-side-lib.sh`; it starts `Fix agent asked`), so the next look
reads it as sent. A `fix-replaced N: WORDS` line (#5503) means every issue the change closes was already closed by a
change that landed: send no agent, not even for a "Send an agent" press, and end it as WORDS says, closing the pull
request with a comment naming what landed. Say in the tick's report that it was replaced. Nobody is on it when its claim was released, when the agent said it was leaving before its checks
ended, or when it has not been heard from for a quarter hour (`agent_on_it`); an issue In progress is not an agent.

**A change behind a landing is brought up to date ahead of it, so its checks run once.** Where SipNShip keeps the
line for runners, it names on the drive issue the changes a landing on course to pass would leave behind main (`Queue
ahead: #L SHA before #N #M`), and the same look prints `bring-ahead N: WORDS` for each still worth an agent
(`scripts/drive/ahead.sh`): not closed, a draft, held, paused or blocked, not from a fork, not already holding that
commit, not already asked, and never a fix for a red main (#5606): it would then wait on a change that cannot land
while main is red. Nothing is brought up ahead of a landing that is held, by itself or through the issue
it closes, and the queue lands no change that carries a held one's commits (#5919). Where such a fix already carries unlanded work, a clean copy of it is the one to land: the refused
one is told to close, never the copy. Dispatch one agent to each pull request's branch, on a light model, before anything
else this tick and with no proposal. It claims as any agent sent to a pull request does (below) and stops on `taken`:
a change an agent is already on is left to that agent. Its whole work: fetch `pull/L/head`, check it is still the
commit named and #L has not failed since (else stop), merge that commit into the branch, resolve a small conflict, and
push; nothing else. A conflict it cannot resolve is left: `git merge --abort`, and say so in one comment. Once the
agent is sent, leave the comment the line gives (`Fix agent asked: ...`), so no look sends a second. The change then
carries #L's commits, so should #L close without landing, do not let such a change land before they are taken out.

**A change owed a bring-ahead and a fix in the same look gets one agent, merging first, then fixing.** This is a
`bring-ahead N` line beside a `fix-agent N`, `fix-pr N` or any other line asking for work on N's branch. Send that
one agent, never two: it takes the fix's model and brief with the bring-ahead line added, claims once, merges #L's
head, then fixes, re-runs the touched tests per file and pushes once, so the checks run once. The bring-ahead's "merge
and push, nothing else" does not limit it. Should the merge not be possible (the commit moved, #L failed, a conflict it
cannot resolve), it aborts the merge, says so in one comment and still does the fix. Leave the bring-ahead line's note
as the one `Fix agent asked` comment for both. No look names a bring-ahead whose push would be refused because #L's
screens come without their mocks and only #L's body says why (#6373).

**Answers to what was asked.** A choice pressed on a Needs you card is written on the issue (or on its pull
request, when the question was asked there) as two lines, the second in a fixed form: `Builder answer: #N
choice K by LOGIN`, ending `changes <comment id>` when it replaces an earlier answer. A person may write the
same line by hand on GitHub, and it counts. Read them on every tick too:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/answers.sh"
```

It prints one line per answer not yet read, `answer #N choice K by LOGIN (comment ID)`, or nothing; `--all`
lists every answer still owed, read before or not. The answer is the builder's decision: carry on from it on
that issue, in the next round's proposal or at once when the round already holds it, and say on the issue
what you are doing with it. A comment from anyone else after the answer means it was acted on, and the line
stops. The issue has already moved to Ready, so a round that missed the line still proposes it with the
answer above it. A held pull request: an answer whose choice lets it land already lifted its `queue:hold` in
the service when it was written, so no session changes the label, and you never do. A plan line starting
`held:` names a pull request still held although its question was answered: that answer did not let it land,
so it stays held until the builder lets it land; say so on the issue, and do not try to release it.

The plan's closing lines also say the round's settings (`rounds:`, with the units per round, the dispatch
model and the red limit), `summary: due` when the daily summary should be written (below), and `health:`
when a health note is set (below). A `plugin:` line says the copy running the drive is older than the latest
release; carry it into the report on the drive issue. The builder said a drive may update the installed copy
itself, and the wake check does it before anything else (`release/update-if-behind.sh`, by script, whoever
started the tick: no model judges what kind of session this is). Its
`plugin:` line says which release the copy moved to, or that the update could not run and why; put it in the
report. When it says the update could not run, run `sh <plugin path>/scripts/release/update-installed.sh`
once yourself. The new scripts apply from the next start: when the copy the look runs was just replaced, the look
ends with `nothing: the plugin moved from X to Y ...` and the next look acts. A look that a newer version has
already published past approves nothing from its own plan.

## b. Propose, or pursue

**When nothing is approved and the proposal has goals:** put the proposal to a person and stop.

- In an interactive session, use the question tool: list the numbered goals as options, let the person pick
  several, and treat the picks as the approval. Go to step c in the same round.
- In a scheduled or non-interactive session, post the numbered proposal as one comment on the open issue
  labeled `drive`, starting with the word "Proposal" and ending with one line: "Reply with the numbers to
  approve, all, none, or all but some." Then end the round. The person answers on the issue; the next round
  reads it.

Every comment the drive writes from a file goes through `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/comment.sh" ISSUE
FILE`, never a hand-written `gh` call: `gh api -f body=@file` posts the file's name, so the script posts with `-F`
and refuses a missing or empty file and a body that is only a path. The readers of the drive issue skip a
comment whose whole text is a bare `@path`, so one slip is never read as an answer. `comment.sh` is also how the
note is posted by the app: it hands the note to the service, and the builder's own sign-in posts one only where the
service cannot take it, and the next note then says so in one line. A `gh issue comment` or a hand-written
`gh api ... comments` call posts under the builder's name, so the drive never uses one for a note of its own: the
proposed round, the round started and the report below all go through `comment.sh` or `publish-round.sh`, and a
round already on the issue exactly as it stands is never posted again.

If the proposal is the same as the one already posted and unanswered, do not post it again; end the round in
one line. If the proposal's only lines are `defer` and `stop`, end in one line.

**When goals are approved:** pursue them in proposal order, step c, and nothing else. A goal that is no longer
true (the pull request merged by hand, the issue closed, a release already published) is skipped with one line
in the report, and run `sh <plugin path>/scripts/drive/goal-done.sh "GOAL LINE"` (the exact line `approval.sh`
printed) so the same static proposal and reply never derive it as approved again on a later tick; without this
it is carried forward and skipped again, in silence or noise, every round after.

## c. Pursue an approved goal

The goal lines and what each means:

- **`merge N` or `merge-batch N N N`.** Land through the project's queue: `sh scripts/ci/merge-queue.sh
  --serial N`, or `--batch N N N` for the batch. See `scripts/ci/QUEUE.md`. Never merge anything that is not
  green at the moment of merging, whatever the proposal said. This is for a project whose queue does not land by itself; where the drain and wake are on, leave a green change to them and run no queue command from the session, which the desktop app's safety check refuses (an update's change included).
- **`landing N N: ...`** (unnumbered). In a project whose queue drains by itself, green pull requests are
  left to it; nothing to do. When the `queue` fact reads `batch N`, an open pull request carries the queue's
  batch marker and its members are already landing: no drain is proposed while it is open.
- **`drain N N`.** Green pull requests have sat 15 minutes without landing (their age is read from each head
  commit's own check runs; one whose age cannot be read counts as old enough, and the line says so): run `sh
  scripts/ci/merge-queue.sh --drain` once, in the background, and end the tick. One drain, never a loop.
- **`fix-pr N`.** The line names which commit it is red on (reds_words, `round-words-lib.sh`): put that, and
  the pull request's own text the look already read (`.scratch/board/items/pr-N.md`), in the brief rather than
  sending the agent to discover its own change's state again. From there, read the failing check. If the cause
  is inside the pull request's own scope or is a test-environment problem (a flaky test, a cancelled run, a
  missing fixture), fix it on that branch (or have the unit's own agent fix it in its worktree), re-run the
  touched tests locally, and push; CI runs again. Otherwise leave one comment on the pull request naming the
  cause and set its issue to `state:blocked`.
  **A fix whose push is refused is never left only in the agent's checkout (#2260).** When the push to the change's branch
  is refused, push the commit to the side branch `fixside/pr-N` (`git push origin HEAD:fixside/pr-N`; the queue never lands
  it and the claim never reads it as work) and leave one comment on the pull request that starts with the line
  `Fix waits: #M | side: fixside/pr-N`, M being the issue or pull request the push waits on, and says whether the project's
  own check before a push refused it or GitHub did (`fix-side-lib.sh` writes the note). The wake check's `fix-side.sh`
  merges the side branch into the change's branch when #M lands, with no model, and removes it when the change lands or
  closes; only if that merge fails is a fix agent owed again, and it starts from the side branch.
- **`set-aside N TITLE (red K times)`.** The pull request has been red `setAsideAfterReds` times (on
  different commits; a red whose failing check was also failing on main at the time is not counted, and
  such a pull request is proposed as `merge-main` once main is right). Stop fixing it: one comment on its issue naming the cause in plain words, set the issue
  to `state:blocked`, and the unit leaves the round, so the round can land without it.
- **`merge-main N TITLE`.** The pull request conflicts with main and the queue does not hold it. Dispatch one
  agent (`dispatchModel`) to its branch's worktree (`unit-worktree.sh ISSUE --branch BRANCH`): merge origin/main, keep both sides, regenerate
  any generated files, re-run the touched tests per file, and push. Never a second agent on a pull request
  that already has one; a unit's own pull request goes to that unit's agent. The agent's first step is the fix
  agent's claim (`claim.sh ISSUE claim TOKEN fix PR`, above), and it stops when that says `taken`.
- **`busy N TITLE`** (unnumbered). The pull request would get `merge-main` or `fix-pr`, but its head commit
  is recent (under 10 minutes when red, 30 when conflicting): an agent is at work. The wait runs from the last push alone; a comment, label or check finishing never restarts it, and once it passes, a fix agent goes at the next tick. Send nobody; a later tick looks again. A red pull request with nobody on it is never a reason to hold the round: dispatch the units in other areas anyway, and say in the proposal's waits-on line what waits and since when once it passes an hour.
- **`busy N TITLE` and `hold N TITLE` for the rest.** Every open pull request gets one line: one whose checks are
  still running or whose merge state is not known yet is `busy`, one held for the builder's read is `hold`.
  Nothing is sent to either.
- **`held N N: green, waiting for the builder's read`.** A green pull request held for the builder (the
  `queue:hold` label or a `Queue: hold` line) is never landed by the queue, so it is off the `landing` line and out
  of the count that proposes a `drain`; this one unnumbered line keeps it in the proposal. Nothing is sent to it.
- **Tidy ended worktrees without being asked.** When the brief names a backlog of worktrees (more than ten besides
  the main checkout), or counts more than ten made for dispatched agents in `.claude/worktrees` (a count it keeps apart
  and never calls a backlog), run `sh scripts/worktrees.sh prune --apply --closed` once in the round's tidying step. It covers
  both folders: the project's worktrees folder and `.claude/worktrees`, where an agent's folder stays locked, and so
  left alone, while the agent runs. It removes only
  clean worktrees whose pull request ended, keeps every commit in its branch (a closed one under a `closed/NAME` tag), and names each one it skipped and why;
  it never deletes a folder with uncommitted files, and the drive does not remove anything by hand.
- **Check the worktrees folder before any agent starts.** A tick woken on a self-hosted runner runs as the runner's
  service account, which may not reach the folder worktrees live in, and every agent it started would fail at its
  first step. `approval.sh` runs `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/worktree-access.sh"` and drops `dispatch`,
  `merge-main`, `fix`, `start-next` and `start-now` goals with one `held:` line when it prints `held:`, `waits:` and
  `detail:` lines instead of `ok`. It tries what an agent does first, making a worktree, twice before holding (the
  `held:` line says "not allowed" only for a refusal), and `claim.sh` runs
  it too, so a claim from such a run is refused with `taken:` whatever road the starter came by; run it yourself before starting an agent by any other road. On a `held:`, start no
  agent, set no issue In progress, and put the `waits:` line in the published round (the Work tab shows it, in plain
  words) and the `detail:` line in a secondary line of the proposal comment; landing, proposing and tidying go on.
  The folder is `worktreesDir` in the config when set, else where the project's worktrees already live. Never
  work around it by making a worktree somewhere else. (An isolated agent kept in the folder its runtime gave it is
  not that: the brief's "where to work" line below says so.)
- **Check that a build's commands can run before any unit is claimed.** `approval.sh` also runs
  `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/commands-access.sh"` (node, npx and git, bounded) and, when it prints
  `held:` instead of `ok`, drops `dispatch`, `start-next`, `start-now`, `fix` and `fix-pr` goals with one `held:` line: claim
  nothing, set nothing In progress, start no agent, and say the `waits:` line on the Work tab. A fix re-runs
  tests, so it waits like a build (#6476); only an agent whose whole step is git plumbing (`merge-main`) still goes. The next session that can run commands starts the
  same units, with no Start press (#5347).
- **The agents, not only this session, must be able to run them (#6148).** Your shell running a command says
  nothing about the agents you start. Before the first claim of a tick, run `commands-access.sh agents`; on
  `unknown`, start one probe agent on a light model, before any claim, told to run `node --version`,
  `npx --version`, `git --version` and `git merge-base HEAD HEAD`, each as its own command, and to say which were
  refused. Then keep the answer: `commands-access.sh record ok`, or `commands-access.sh record "refused the test
  command"` (naming what was refused). `claim.sh` and `approval.sh` read it: for four hours that kind of session
  claims nothing for a refused build, sends no fix agent (it re-runs tests), and sends no merge agent where the claim or merge was refused. An agent
  that reports refused commands and could not release is released by you with that reason
  (`claim.sh N release TOKEN "it was refused its claim command"`), which keeps it the same way. Before sending
  any agent whose whole step is merging one commit into a change's branch (`merge-main`, `fix-conflict`,
  `bring-ahead`), run `commands-access.sh merge` and send none on `held:`.
- **`dispatch N`.** (A `First: why` field on the line says the project's priorities put it first; keep it in
  the posted proposal: "First: it unblocks your reviews".) Make the agent's worktree first (below, "Every agent gets its own worktree"), then start an agent for the issue
  in it, with the model `dispatchModel`
  names (or, when it is empty, the model the plugin's agent-model hook allows for its tier; and the effort `dispatchEffort`
  names, when the plan's `rounds:` line says one, as the agent's own effort setting), and a brief that
  names the issue, the files it may touch, the rules in CLAUDE.md or AGENTS.md (install right after the
  worktree is made, run every touched test per file (for the plugin, the blocks near what you touched, `sh tests/run.sh --block NAME`; a whole part is CI's, never run beside it), keep test files inside `.scratch/`, merge origin/main
  before pushing, never run the queue or re-run CI), the pull request it must open with `Closes #N`, and, when
  it must ask the owner, to write the ask for a builder who is not technical as "How to write an ask" below
  says (what happened, the question about their project, short-named choices, the reason as their benefit).
  **Hand the agent what the look already read (#2863).** When `/project-status` or the plan has the issue's
  text (`.scratch/board/items/issue-N.md`), put it in the brief rather than telling the agent to read it again
  over GitHub: the look paid for that read once, and a brief that only points at a `gh api` call makes every
  agent of the round pay for it a second time. The same goes for the issue's own change, where one is already
  open: its text (`.scratch/board/items/pr-N.md`, mergeable state and all) and, for a red one, which commit
  the round's own line named it red on (#3186) belong in the brief too, so an agent sent to a unit with an
  open pull request starts from what the look paid for rather than reading the change over again.
  The brief also says: your first step, before a worktree or any work, is `sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/claim.sh" N begin TOKEN`
  for each issue, run once (it takes the claim's one seat, so a second agent handed the same token is refused; to start
  an agent again after one died, release the claim and claim anew): when it prints `taken:` for an open pull request, a branch or another starter's claim, stop with one
  line saying so and build nothing; your own token is not a reason to stop.
  The brief also says: push your branch at your first commit (`git push -u origin HEAD`), so the card on Work shows the
  branch within minutes and nothing is lost when the run ends at its time limit; push again as you go (#2437).
  Before that first push, write the pull request's description to `.scratch/body.md` with the lines it will need
  (`Closes #N`, or `Part of #N: ...`, and `Spec:`): the quick checks before a push read it there, and refuse a push
  with no description. Change it as the work changes, up to the moment the pull request opens (#6798).
  **Every agent gets its own worktree, made before it starts (#7237).** After the claim and before the agent, run
  `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh" N WORDS` for a new unit, or
  `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh" N --branch BRANCH` for an agent sent to an open change. It
  makes the worktree in the folder the access check probed, on a branch that does not follow main, and installs its
  packages. On `held:`, start no agent and say the line. Start the agent without isolation, and say in the brief:
  work only in the folder printed on the `worktree:` line, on its branch, with `cd PATH && ...` or `git -C PATH`;
  use that folder even where the project's instructions name another, which this run's account may not reach; push
  under that same branch name; when the `install:` line says failed, install there before the first test. Never
  edit, commit or switch branches in the main checkout: every agent of the round shares it, and in a tick the hooks
  refuse it. Only where the runtime puts every agent in a folder of its own and refuses any other does the agent
  work there instead, on a branch named `issue-N-WORDS`. Say in the final report which folder was used.
  A session shows on an issue only when it works that issue (it holds the claim, or is in a worktree or on a branch
  for it): the drive's own session, which plans and starts agents, is the drive on the round, never an agent on
  each issue it only read, and two runs at once report under their own identities side by side (#2633).
  The brief also says: **an issue too large for one change is built a piece at a time** (#3791): build the first step
  the issue names, or the remainder you found, and open that pull request by the one rule for a first piece, below
  (`Part of`). "Not built this round" while a next piece can be named is not an ending. An agent that still ends
  with nothing gives its reason at release (`claim.sh N release TOKEN "WHY"`), naming the piece as
  "remainder is X": the release writes a `Left:` note, so the next plan carries X as its own piece. It puts every
  line the release printed in its final report.
  An agent that built nothing because the design has not landed says so in those words, naming the design
  (`claim.sh N release TOKEN "the design in #M has not landed"`), and the plan holds N until M lands (#5869). One
  whose remainder waits on another issue says `"remainder is X, which waits on #M"`, and N is held until M closes.
  One where all that is left is design calls says so, or writes a `Left:` line naming only those, and the plan holds N
  until N or its files change, or the design it names lands (#6593).
  One where all that is left is a step only a person can take says so (`"remainder is X, which needs a person at the
  machine"`), and posts the step as an `Instructions:` comment before it releases. The plan holds N and starts no agent
  on it (#7298). When a hold line says that and the issue has no `Instructions:` comment, have one reader write it as in
  "How to write an ask", post it with `comment.sh`, and set the issue to waiting on the owner. Once the step is done,
  close the issue, or write a newer `Left:` line naming what an agent can build.
  An agent whose issue has nothing left to do until a check fails again says so (`claim.sh N release TOKEN "waits for a new failure"`), and the plan holds N, saying what it waits for on the Work tab, until the issue changes (#6413).
  One that waits for a number of landed changes or for a day says it in those words, first (`"waits for 20 landings"`,
  the number still to come, in digits; or `"not before 2027-01-05"`), and the plan holds N, saying what it waits for,
  until the condition is met or the issue changes (#7386).
  The brief also says: when the issue's first line names no files (`Touches:`), write it once you know them
  (`scripts/drive/name-files.sh`, with the issue and its files), so the next look can place what is left of
  it (#7362).
  **A release that prints `start-again N`** means the agent could not run commands: a fault of the start, not of
  the issue, and no round of it. Claim N again and start an agent in this same tick, once (a release for refused
  commands prints no such line, and that kind of session starts no other: #6148); a second such fault is said in the tick's report and left for the next look.
  The brief also says: once the pull request is open, check that it can merge (its mergeable state, not the
  checks); a push that lands on main while you worked can make yours conflict, and GitHub starts no checks on
  a pull request that conflicts, so waiting for them would wait forever (#2096). When it conflicts, merge
  origin/main in your own worktree, regenerate any generated files, re-run the touched tests per file, and push
  again before you wait for anything. Checks that have not started are most often waiting in line, not failing
  to start (#2559): `sh scripts/pr-checks.sh N` prints a `Line:` line with the runs waiting ahead of yours and the
  machines online and working. While a machine is online, wait, and say on the pull request "waiting behind N
  runs"; leave only when no machine that can take your jobs is online, or after the bound for the line (twenty
  minutes and eight more for each run ahead: `checks_wait_decide` in `scripts/pr-lib.sh` says which). Read once
  every few minutes, never in a tight loop, and slower as the hour's budget falls (`checks_poll_gap`). An agent
  that must leave says on the pull request exactly where it stopped, what it had done and what it expected the
  checks to show, so the next agent does not start cold. Once they start, stay for them to end (up to thirty
  minutes, longer as the line allows): a red change with nobody on it is the stall this project most wants not to
  happen (#1897), and the drive sends a fix agent the moment the checks end red, not at a later look. If they
  end green, your turn ends there. If they end red from a mistake in your own change, fix it on your own
  branch (the same way `fix-pr` below does), re-run the touched tests per file, and push once; wait for that
  one push's checks to end too, then end your turn whichever way they end. Never a second fix attempt and
  never a loop: a check still red after that one fix, or whose cause is outside your own change (shared code,
  or already failing on main), gets one comment naming the cause, `state:blocked` when the cause is not yours
  to fix, and your turn ends there; the drive's own `fix-pr` goal picks it up from the next tick.
  Dispatch every unit of the round at once. **Claim every issue of the unit first, before any agent starts**: run
  `sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/claim.sh" N claim` (the scheduled drive, the wake and a Start now press all
  claim through this one script, so the second starter sees the first, #2238). A unit of several issues is claimed as a
  whole, in one call with all of them (`claim.sh N,M claim`), never one issue at a time: one starter gets every issue of
  it under one token, or gives back what it got and starts nothing (`taken: #M: WHY`, #5311). A session taking an issue by hand may instead
  comment a first line starting "Taken by": it holds the issue for a day, or until a comment starting "No longer taken" (#5202); a note that also says no round should start it does not run out (#5766). `taken: WHY` means another starter, a
  branch or an open pull request already has the issue: start no agent for it, say the why in one line and go on. Only
  when it prints `claimed TOKEN`, start the agent; publishing the round as started sets its issues In progress
  (below), so there is nothing to set by hand. Where this skill says to set a State with `scripts/state.sh`, the whole
  call is `sh scripts/state.sh PROJECT_NUMBER OWNER N "Ready"` (the State's own words, such as "Waiting on owner"),
  with the number and owner from the board's address, `github.com/users/OWNER/projects/PROJECT_NUMBER`. Put
  the token in the brief, so the agent releases it at its end (`claim.sh N release TOKEN`). An agent that opened a change
  stays with it: the release is kept (`kept: ...`) while that change's checks have not finished, unless the agent gives the
  plain reason it cannot stay (`claim.sh N release TOKEN "WHY"`), which is left on the pull request (#2445). The release
  itself sets the issue's State, by script, never left for the agent to remember (#2441): closed stays closed; open with
  a change that closes it stays In progress; open with nothing that closes it goes back to Ready at once, whatever note
  of what is left the agent already wrote as a comment. `claim-stale.sh --apply` frees what a tick left running the same
  way, so an issue it frees is never left In progress with nobody on it either.
  Keep the brief in a file and the prompt short: name the issue, the worktree and the pull request to open, and
  point at the brief file ("read your brief first and follow it"). The agent-model hook reads such a prompt as a
  unit of work, never a lookup, so `dispatchModel` is allowed for it whatever its length.
  The brief also says (#7319): download and run no program that is not already on the machine or installed by the project's own package install; if the work truly needs one, stop and say which, from where and why, so the coordinator can ask the owner. An auto mode refusal to install something refuses the whole goal, not only that one command, so no other road to the same program is taken. The final report ends with one fixed line, `Programs downloaded or started: <each, and where it came from>` or `none`, and the coordinator carries any that is not `none` to the owner.
  The brief also says how a pull request that does not do everything its issue asked names it, by one rule, the same
  one the closes check holds. **The main ask is built** (what "What done looks like" asks for, but for something
  small): file a new issue for what is left before the pull request opens (`sh scripts/issue-open.sh`, with the
  original's State), and write `Closes #N` and `Leftover: #M`. **Only a first piece is built** (#2399, #6088): write
  `Part of #N: <what is still to build>` in place of `Closes #N`, and no closing word for #N in the body or a commit.
  The issue stays open; file no leftover for the rest, since that only repeats the ask under a new number. Add a
  `Built #N: <line>` line for each line of "What done looks like" the piece finishes whole, and only when the
  issue has such lines: the closes check fails a `Built` line that matches none (#7190), so the brief asks for one
  only after reading the issue's own lines, and for an issue with none it asks for no `Built` line at all; comment on the issue with
  the `Left:` line set out below, and release the claim
  (`claim.sh N release TOKEN`). The issue stays In progress while that pull request is open and goes back to Ready
  when it lands, planned from the `Left:` line. Closed always means the whole ask landed. A `Leftover:` line is for
  a small remainder, never a way to close an issue whose real ask was never built: two issues were once closed that
  way, and one request became three open issues while the two filed first read as done.
  A leftover is filed Ready, always: `issue-open.sh` refuses In progress for a new issue
  unless the caller passes the claim it holds (`ISSUE_OPEN_CLAIM=TOKEN`), and an issue In progress with no claim, no
  branch and no open pull request is set back to Ready by the plan after a short grace and planned that run (#2365).
  It also refuses a body that opens with no `Touches:` line (#3196): name the files the leftover's own part
  touches, the same ones named on the original issue or in what the pull request actually changed, never a
  guess at what the rest of the original might still need. The leftover carries the original's "Start this next" mark and its place in the
  round. An agent that finds its part already landed or in another area says so on the issue and leaves one comment,
  with a line of its own, `Left: <what is still to build> | areas: <area names>`;
  the plan plans the issue from that line (the areas file names the areas) instead of from its whole body, and
  never reads an issue as partly landed.
  An agent that finds nothing left to build closes the issue itself (`gh api -X PATCH repos/{owner}/{repo}/issues/N -f state=closed
  -f state_reason=completed`, its finding first as the closing comment) and takes the State label off with it, so the issue
  never sits In progress with nobody on it (#2267): an In progress issue with no agent, no open pull request and no commit
  on its branch is free to pick up again, and the plan never reads it as running. A closed issue is never a running unit
  and never something another issue waits on (#2198): the plan asks whether an issue is open before it reads its label.
  An agent that finds nothing it can build for another reason does not only say so and leave. **A decision that is the
  builder's** is put to them as an ask (the shape in "How to write an ask"), posted before the release, which then sets
  the issue waiting on them; **a step only they can take** is an `Instructions:` comment. **A result to be read from a
  run** is read by that agent: it closes the issue with what it found, or says what is missing. An issue released with
  nothing built and no `Left:` piece is not proposed again until the issue or its files change (#5212).
  The plan groups ready issues by the files they are guessed to touch (the paths and specs the body names,
  the project's mocks map, and the files past work on the same spec changed). `dispatch 12 14` with a
  third column "Why together: both change ..." is a bundle: one agent, one worktree, one pull request that
  closes every issue named, with a `Closes #N` line for each. Units in one proposal never share an area, so
  they run side by side. When the agent starts, note how it started so the machine can report it: append
  `WORKTREE-NAME<TAB>round` (or `next` for a one-off start, `hand` for a terminal) to
  `.scratch/drive/started-with.tsv`. One round runs at a time: propose the next while this one runs, planned
  against the files the running bundles change.
  **The plan publishes its own proposal.** The dashboard's Work tab draws a round from a comment on the open
  issue labeled `drive`. Every run of `plan.sh`, a timed tick, a wake or a run by hand, writes the round it
  built to `.scratch/drive/round.txt` (one `unit:` line per `dispatch` goal with its `why:` and `areas:`, a
  `hold:` line for each held issue with its reason in plain words, a hold for each unit the limit left out,
  and the `sized:` line) and publishes it with `publish-round.sh` as `status: proposed`, with no step of
  yours in between. A look that finds nothing new updates the same comment with the time it looked; one that
  finds no ready work says so. Its last line is `published: ...`, or `not published: WHY` when it could not
  (the board could not be read, the plan was stopped, the publish was refused); a `not published:` line goes
  into the round's report on the drive issue, in its own words, and the nightly audit names a proposed round
  over an hour old while ready work waits. Never write the proposed round by hand, and never post a
  proposal that differs from it: what starts is the published round.
  **What starts is what was proposed.** `approval.sh` takes the dispatches from the latest published proposed
  round, unit for unit, whatever a numbered proposal comment says, so dispatch exactly the `dispatch` goals
  it prints, each with the issues its unit names, and no other unit. With Auto Drive on it also prints the
  plan's other goals (bringing main in, a fix, a drain, a deploy, a release), so pursue them on the same
  tick. When you start the dispatches, publish the round
  as started (the approval writes that file from the
  published round it read, so it matches what was approved, even after a short look or a publish that failed; where
  the two ever differ, what the approval printed wins): copy those `unit:` lines from `.scratch/drive/round.txt` into a file with `status: started`
  and run `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/publish-round.sh" --claim TOKEN FILE`, one `--claim` for each
  claim token you hold for the round (so your own claims are never read as another session's, even when an issue
  is already In progress). With `status: started` it also
  sets each unit's issues to In progress, so dispatching a unit is what moves its issues; publish again with
  `pr:` filled in when an agent opens its pull request. Name the issues in the agent's brief or its branch
  (`issue-538`) so the machine's session report finds the unit. A fix for main started while a round runs
  is the one unit you add to a started round yourself (below).
  If the script says "Another session may have started this round" (every issue of the unit is already
  In progress, this run did not set it and no `--claim` of yours holds it), another tick is at work on it: start no agent, publish nothing
  as started, and report it in one line. Two agents never work one unit.
  **No round of delay with Auto Drive on.** The wake check runs the plan before it reads the approval, so
  the run that proposes also starts when no round is running. While one runs, the proposal stands on the
  tab and its dispatches wait (`held:`); the queue's drain finishing wakes the drive, whose plan publishes
  the round again and starts it, not the next timed look. The service keeps the started round and the
  proposed one apart, so both show.
  When your judgement declines what the plan proposed, do not edit the round: leave a comment on the issue
  saying why and file what it needs, so the next plan holds it with that reason; the builder can overrule it
  with Start this next.
- **A rush: `start-next N by LOGIN` or `start-now N by LOGIN` (N above 0).** Replan and bundle a rush on the tick it is read,
  never on the next round. The plan reads both from the drive
  issue itself (a Start now still owed, and every Start this next not cancelled) and leads its proposal with
  the issue's unit, then publishes it, so the request reshapes the published round before anything starts.
  An answered ask does the same: the answer puts the issue back in Ready and wakes the drive. Then what
  starts is the published round's unit that holds N: dispatch it this tick when no running unit or open pull
  request touches its area; otherwise it leads the next round. `RUSH_ISSUES="N M"` before `plan.sh` still
  puts more issues first when you need it.
- **An issue asked for by name keeps its place until it is done.** The plan reads every `Queue request: start-next #N`
  on the drive issue, answered or not, because an answer only says it started once. An open Ready issue one names
  leads the next round when it returns to Ready with work left, bundled by the files it shares with any other
  issue, asked for or not, and only a fix for a red main goes ahead of it; no carried hold keeps it back, and
  the builder presses nothing again. The plan prints one
  `asked: N WORDS` line for each, the plain words of its request (a part landed, what is left, still first); say
  those words on the drive issue as the request's line. Never close or drop the request yourself; it ends when the issue
  closes or the builder cancels it on its card, which leaves `Queue answer: start-next #N: cancelled` on the drive issue.
  The plan remembers each request (`.scratch/drive/asked.tsv`), so it holds after the comment is older than what a
  look reads or the drive issue is replaced, and the round's note says the builder asked for it. A run that cannot
  start builds leaves the request unanswered; it says "first in line" only for a request the plan reads this way.
- **`start-now N by LOGIN`, N above 0.** Read the issue's state now, not what it was when the press was made (a
  press waits behind this tick's own board read, and another session, or this round's own dispatch, may have
  started it meanwhile, #2096; claim it with `claim.sh N claim` before starting, as for any dispatch, #2238): if it already carries `state:in-progress`, has an open pull request, or is one of
  the units this tick already dispatched, start nothing new for it and answer `Queue answer: start-now #N:
  started-now` at once, since it already is. Otherwise, start the published round's unit that
  holds it (the plan has already led the round with it), at once, when it shares no area with a running unit or
  an open pull request. Never answer it with a new proposal. Answer `Queue answer: start-now #N: started-now` once
  its agent has claimed it; the dashboard says started only when the issue shows that claim. Each issue asked for is
  its own request with its own answer: several add up, and none replaces another. When it cannot start this tick,
  answer `Queue answer: start-now #N: not-started: WORDS`, WORDS the reason in plain words for the builder (it shares
  the watering schedule with work in progress, no agent was free, it waits on another change), never an issue number.
  Check the reason against what is so now before you say it (#4060): a build "held for its design's read" is read
  from the design's own pull request (open, merged or closed), never from the older note on the build, which only the
  queue's "No longer held" line retires. A design that has landed is no reason: start the build.
  When the reason is a change the issue waits for, name it by its title with `not_started_why N REASONS`
  (`asked-lib.sh`, #5121), which reads the plan's own hold line, so the answer names the change the plan really holds
  it behind and no other. With Auto Drive off, when a landing frees an issue the builder asked for, leave one note on
  the drive issue with `freed_note COMMENTS N TITLE AFTER off`: which piece can start now, and that one press starts it.
  It prints nothing once posted.
  The plan posts that note and a not-started answer for a change waited on by itself (`answered:` and `freed:` lines), so never post
  either again. An agent that builds nothing because a design is unread releases its claim with `waits on the read of #N`, and
  the plan holds the issue until that lands (#5179).
- **`start-now 0 by LOGIN`.** Dispatch every unit of the proposed round that shares no area with a pull request
  still landing, this tick; the rest wait for what they share. Answer it as below, or say what it waits on.
  The dashboard's round-wide button leaves `Queue request: start-now by LOGIN` with no
  issue, which prints as `start-now 0 by LOGIN`: it names no rush, so it means exactly this, for every unit,
  and its answer is `Queue answer: start-now #0: started-now` (or what it waits on).
- **`start-round by LOGIN`.** Answer it once the round started: `Queue answer: start-round #0: started-round`.
- **`start-next N by LOGIN`.** Read the issue's state now, not what it was when the press was made (another
  session, or this round's own dispatch, may have started it meanwhile, #2096): if it already carries
  `state:in-progress` or has an open pull request, start nothing new for it and answer `Queue answer: start-next
  #N: started-next` at once, since it already is. Otherwise, start this issue now if nothing running touches its
  files: dispatch the published
  round's unit that holds it (the plan led the round with it), set `state:in-progress` (from Parked or another set-aside State too, since the person
  asked for it by name), note `next` in `started-with.tsv`, and answer `Queue answer: start-next #N: started-next`.
  Otherwise make it the first unit of the next round you publish, and leave it unanswered: the dashboard says
  "First in the next round" until it starts. If the issue closed, answer `Queue answer: start-next #N: not-open`.
  If it cannot start at all, say why in one comment on the issue and answer `... : not-started`.
- **`hold-agent N by LOGIN`.** Tell the agent working the issue, if this session started it (your runtime's
  message to a running agent): finish the current step, commit and push what is done, and stop. Then set
  `state:waiting-on-owner` with `scripts/state.sh`, which moves the card to Needs you, and answer
  `Queue answer: hold-agent #N: held-agent`. An agent you cannot reach (another session's, or one in a person's
  terminal) is not held: change no State and answer `Queue answer: hold-agent #N: not-held`, so the person hears
  it at once. Never set the State without stopping the agent.
  An issue no agent has started needs nobody reached: add the label `queue:paused` to it (the plan and `claim.sh`
  then keep every starter off it until it is resumed), change no State and answer `held-agent`. The service does
  this itself where the project is connected.
- **`send-agent N by LOGIN`.** The press on a stalled row's handle (./change-stall): N is a pull request or an
  issue, whichever the row named, and either may already have an agent by the time you read this, so check first.
  - A pull request, red or dropped from a batch by the queue, with nobody on it (no running unit owns it, no recent
    push): do what `fix-pr N` below
    does, on that one change, then answer `Queue answer: send-agent #N: sent`.
  - An issue In progress with nobody on it (no open pull request, no running unit): start it now, the same way
    `start-next N` below does (dispatch the published round's unit that holds it, or, when none is published
    for it yet, dispatch it directly with isolation as `dispatch N` does), then answer `Queue answer: send-agent
    #N: sent`.
  - A pull request the queue set aside for a conflict with main (labeled blocked, its clash note for the head
    commit), with nobody on it: send an agent as `fix-conflict N` above does, then answer `sent`.
  - Decide before you answer, never after: `Sending an agent` is the card's word while the press is open, so look
    first and answer in the same tick. "A unit owns it" is true only while an agent is working it: read the issue's
    and the change's comments with `agent_signs` and the change's last push, and call `agent_on_it LEFT HEARD NOW`
    (`scripts/drive/fix-side-lib.sh`). An issue In progress whose agent left (its claim released, or its note that it
    was leaving before its checks ended) or was not heard from for a quarter hour is owned by nobody: send one.
  - Either already has an agent working it: send nothing new, and answer `Queue answer: send-agent #N: not-sent: REASON`
    with `send_agent_answer yes "REASON"`'s reason in plain words (who is on it and when they were last heard from).
    The reason is what the card shows the builder where they asked; never leave `not-sent` bare.
  - N is closed, or neither red, dropped from a batch nor In progress by the time you read it: answer `Queue answer: send-agent #N:
    not-sent: REASON` in plain words; nothing was stalled to send one to.
- **`hold N TITLE After: RUNNING TITLE`.** The issue touches files a running bundle touches. Do not start it;
  it is shown as waiting after that bundle and is planned again in the next proposal. It needs no approval
  and does nothing.
- **`hold N TITLE Waits on ... (after: M)`.** The issue says it comes after #M, which waits on the owner or is
  still open. Do not start it; publish it as `hold: N | after: M | why: <those words>`. A hold the plan no
  longer prints has ended: start it like any ready issue.
- **`ask-owner N`.** A ready issue whose words touch something the owner has said is theirs. The line says which
  phrase matched and the sentence it matched in (`matched "prices" in: ...`), because a phrase also matches as an
  ordinary verb. A match is a candidate, not a decision: read the issue with one reader first, and when it does
  not leave that decision open, add its number to `.scratch/drive/no-ask.txt` (one `N` or `N<TAB>why` a line) so
  the plan does not propose it again, and start it as an ordinary ready issue. Otherwise put one comment
  on it written for the builder as "How to write an ask" says (what happened, the question about their
  project, short-named choices, the recommendation's reason as their benefit), and set `state:waiting-on-owner`. This is a
  proposal line so the person sees it, but it is the one goal that may run without approval, since it asks
  rather than acts. Ask once, then wait: the issue leaves the ready list and is never asked again until the
  owner answers (`set-ready`). The same goes for an issue that turns out, on reading it in full, to need a
  decision: a design not yet approved, a spec not yet written. Write the comment as an ask (below), so the
  dashboard's Needs you card can say it.
- **`fix-main N`.** Treat the red run like a red pull request on main itself: fix within scope or report the
  cause on the issue.
  A ready issue whose title or body says a test or check fails on main is ranked first as well: the plan puts its
  dispatch ahead of every bundle, so it is never the one deferred for want of a runner. Whoever files such an issue
  can also label it `ci-red`. Its goal also opens the proposal and carries `First: A fix for a failure on main`, so
  `approval.sh` never holds it behind the running round (the round it blocks could not land without it), and
  the plan proposes no `drain` while one is ready: it prints a `landing` line saying the round waits on the fix.
  A fix you start for a red main while a round runs goes into the published round in the same step, as a
  unit of that round (with its `pr:` once the pull request is open; `publish-round.sh`, `status: started`), so
  the Work tab shows it and the queue knows it. The queue lands a pull request that closes the red-main issue
  first and alone, whether or not the round names it, and never says it waits for the next round.
  A `fix-main batch` line (no number) or a `fix-pr N` line naming a failing test comes from a batch that went
  red on the same commits and the same main: the plan proposes no `drain` for those pull requests until one is
  pushed again or main moves. When two went red alone on the same test, the queue has opened the red-main
  issue; treat that test as main's.
  When the plan's last line says `auto drive: not known`, the lookup of the drive issue failed; it does not mean
  there is no drive issue or that Auto Drive is off, so run the plan again.
  When it says `auto drive: off; there is no open issue labeled drive`, the drive issue is closed: no round can be
  published, so the wake line becomes `nothing: the drive issue is closed ...` and no goal from an older proposal is
  approved or started (a fix agent owed to a red change still goes). Say plainly in the session that the drive issue
  must be reopened, or one labeled `drive` filed, and stop there.
- **`note: N branch(es) are still on the remote ...`** (unnumbered, never a goal). Branches left on the remote after their pull request ended are the nightly audit's to report; nothing the drive may do ends one, so the plan shows the count as a note and proposes no action for it.
- **A round never waits on an unrelated ask.** With Auto Drive on, a proposed round starts as soon as its areas and runners are free. A change held for the owner's read, or a red change waiting on a fix agent, holds no runner and does not count as the running round (`approval.sh` leaves a `queue:hold` pull request out of the running ones); only its areas stay taken. A unit waits on another only when it truly depends on it (the same files or area, or it needs the answer to be built), and the band's "Waits on" names that dependency, never "the current round has not finished".
- **`audit TEXT`.** When the facts are plain (an issue with no State whose title says what it is, an issue
  still ready after its pull request merged), set the state or close it. When they are not plain, leave it;
  the audit will say it again tomorrow.
- **`#N "Title" has every line of its "What done looks like" built and is still open.`** (the nightly audit's "Open issues with every line built"). Close it the way a goal the proposal marks `done` is closed: one comment saying why, in plain words ("Every line of what done looks like is built, by the changes that carry the `Built` marks"), then close it as completed (`gh api -X PATCH repos/{owner}/{repo}/issues/N -f state=closed -f state_reason=completed`). Re-read the issue first; leave it open when a line was added since or the marks do not cover it.
- **`set-ready N`.** The digest says the owner has answered an issue still labeled waiting on owner. Confirm it
  by having one reader re-read that issue, then set it to ready with `scripts/state.sh`.
- **`mark-waiting N`.** The digest says a question to the owner is open on an issue labeled ready or in
  progress. Confirm the same way; when the ask is more than ten minutes old, post it again (rewritten for the
  builder, below, when it is not already), then set `state:waiting-on-owner`: an older ask is not read as the
  wait's reason, and the hook refuses the State without a fresh one. When the reader finds no open question
  (a design note or a list "to settle in the spec" is not an ask), leave the State alone and run
  `sh "${CLAUDE_PLUGIN_ROOT}/scripts/board/digest.sh" no-question N`, which records it in the digest, so the same
  `mark-waiting` is not proposed on every tick until the issue changes. Like `ask-owner`, it runs without approval,
  since it only moves an issue to where the question already is, and only for an ask in the shape: the latest
  comment gives the question and numbered choices, exactly one ending "Recommended." (`scripts/ci/ask-lib.sh` is
  the one reader, and the state-label hook refuses the change otherwise). An open question that is not in that
  shape is not marked: ask the agent that wrote it to put it in the shape, and mark it then, so Ready holds only
  what can start. The plan checks this itself with the one reader before it proposes `mark-waiting`; an open
  question not in the shape comes out as `ask-fix N` instead, with what to change. A closing note an agent left
  of what it did not build (a comment with a `Left:` or `Not changed, because` line that asks nothing and offers
  no choices) is not a question: the plan reads the newest comment and prints no `mark-waiting` or `ask-fix` for
  it, so the issue stays as it is.
- **`ask-fix N`.** An open question to the owner that is not in the ask shape. Ask the agent that wrote it to put
  it in the shape when that agent is reachable (an interactive session). A scheduled tick has no such agent: the
  agent that wrote it ended long ago. Then the drive acts itself, after one reader confirms what the issue
  really waits on. A decision becomes an ask with choices, written from the issue's own words (below, "How to
  write an ask"); a step only the owner can do outside the app (a measurement that needs an administrator, a
  secret, a runner) becomes an `Instructions:` comment with numbered steps. Post it with `comment.sh`, then set
  `state:waiting-on-owner` with `scripts/state.sh`. When the reader cannot tell, or the drive cannot write it
  without guessing, leave the issue and run `sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/ask-fix-seen.sh" N`: the
  plan then prints it as an unnumbered `hold` (not a goal) until the issue changes, so it is not proposed again
  every tick. When the one reader finds the comment is only a note of what was left, not a question, run
  the digest's `no-question` word for that issue (as for `mark-waiting`) and leave the issue as it is. An issue with an `ask-fix` or `mark-waiting` line is never in a `dispatch` line of the same
  proposal; it is a `hold` that says it waits on the owner.
- **`name-files N`.** A ready issue is held because its files are not known: it names none, or only folders too
  wide to place (#3759), or only paths no area holds, such as a test named without its folder (#6529), which the
  agent names again by their whole path from the repository's top. Never leave it waiting for a person to notice. Start one agent on the cheapest model that
  fits (a reading task, no code), and first run `sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/goal-seen.sh" name-files N`, so
  the plan knows an agent is on it and says so in plain words on the Work tab. The agent reads the issue and the
  repository and runs `sh "${CLAUDE_PLUGIN_ROOT}/scripts/drive/name-files.sh" N PATH PATH` with the files the
  change would touch: that writes them as the first line of the issue's own text (`Touches: PATH PATH`, the only
  place the plan and the service read; a comment is never read), so the next look places the issue. It changes no
  file in the repository and opens no pull request. When it cannot tell, it leaves one comment saying what it
  needs to know (`scripts/comment.sh`), then runs `name-files.sh N --cannot-tell`, and the issue stays held. Either
  way the plan proposes no second agent for the issue until the issue changes. A round starts at most one such
  agent, and none when its dispatches and the agents already working have used the builder's limit on agents
  (`maxAgents`).
- **`unasked N`.** The issue is set to waiting on the owner, but no ask or `Instructions:` comment is in force
  on it (none was left since the State was set or in the ten minutes before), so the builder's card has nothing
  to answer. It is the drive's to set right on this tick, never the builder's, and it runs without approval.
  Have one reader say what the issue waits on. When a decision or an owner's step is open, write it (as for
  `ask-fix`, below in "How to write an ask") and post it with `comment.sh`; the issue keeps its State. Otherwise
  set it back to Ready with `scripts/state.sh`, with a one-line comment saying nothing waits on the builder.
- **`release X.Y.Z`.** Merged plugin changes sit unshipped on the remote's main (the plan fetches it, so a stale checkout proposes the same release). One release carries every plugin change landed since the last (#3813): `release_wait_reason` in `release-lib.sh` holds it while another open plugin change that is not a draft, held or paused is on its way to main, and lets it go when none is, or when the oldest unreleased plugin change has waited the gap (`RELEASE_GAP_MINUTES`, 20 by default), whichever comes first; the plan then prints a `note:` line, `prepare.sh` prints `release: waiting for ...`, and no change waits past the gap, an urgent one included. When an open issue already names that release the plan prints an unnumbered `hold` naming it instead: never file a second release issue or open a second bump. File a release issue first
  (`sh scripts/issue-open.sh`, State ready). In a worktree run `sh plugin/scripts/release/bump.sh X.Y.Z`, run
  the blocks near the change (`sh tests/run.sh --block NAME` from `plugin/`; the release pull request runs the whole suite in CI, and a whole part run here beside it slows both), commit, open the pull request with `Closes #N` for that
  release issue, and queue it. Publishing the split to the public repository happens by the release procedure
  after the merge (the publish workflow, once the publish token exists).
- **`deploy (N landed changes are not live yet, the oldest for M minutes)`.** Changes that ship landed on the
  remote's main at least ten minutes ago, none is deploying, and production still holds an older commit. A landing
  starts its own deploy (the queue, and the Deploy workflow when a drain finishes), so this is the net under both:
  start the Deploy workflow once with `gh api -X POST repos/{owner}/{repo}/actions/workflows/deploy.yml/dispatches -f ref=main`
  (REST, so it spends no GraphQL points), then say in the report on the drive issue that it was started and
  at what time. Never start a second while one is running (the plan prints nothing then). When the agent is not
  allowed to start it, say so and give the owner that one command instead of retrying. Do not wait for it to
  finish; the next tick's plan shows whether production caught up.
- **`restart-queue`.** Stop the queue process if one is still running, look in the main checkout for a stray
  modified tracked file and move it aside, then run the queue again.

## Reading a change before it lands

Spec: `specs/009-queue-requests`, "A change is read by another agent before it lands". When a change an agent built opens
or is pushed to, start readers beside its checks (`reading-lib.sh` holds the choices). Start none when `reading_rule_on` fails: the
builder turned the rule off on Rules. Read only what they chose there: `reading_wanted WHO PATHS` (`agent` or `person`,
and the changed files) fails for a change the choice leaves out, and none is started for it. With no choice made, every
change an agent built is read; `every` reads a person's too; `shared` reads only what touches shared code, sign-in, money
or data.

- `reading_readers` says how it is read: `one` reader for a change with no code, the `first` reader only for a few lines
  to an unshared file, otherwise `both`. Start each in a folder it cannot write to, from the change, its issue and its spec,
  never from the building agent's own account. `reading_may_start` refuses the agent that built the change and, after two
  readings, answers `ask`: a third goes to the builder as an ask.
- Each reader and each refuter runs on the balanced model (`dispatchModel`), never the lightest: judging a change to shared code
  is not a lookup, and the agent-model hook reads a prompt naming a reader or a refuter as a unit of work.
- The first reader asks "does it do what was asked, as the real thing will use it?" (a test fed a shape the real code never
  makes, a path the owner's click never reaches, work claimed and not done). The second asks "what else does it touch, and
  for whom?" (one person's figures shown to another, a check that would fail every later change, landing after a pause,
  anything that could stop the queue).
- Each finding goes to a refuter whose only job is to show it wrong, by running the code or reading what it does.
  `reading_standing` keeps only what was not refuted. Post `reading_line HEAD STATE N` with one plain comment on the change
  (`reading` when started, then `sound` or `sent-back`); a standing finding goes to the building agent as that comment.
- A finding that would not hurt a person, break something working, miss what was asked or land past a pause does not keep
  the change back: file it as its own issue. Read a change's marks only with `reading_comments N`, which keeps those
  from people and apps that may write to the repository; anyone else's counts for nothing. A change whose
  `reading_state` for its head is `reading` or `sent-back` is not put in a batch (`reading_holds`).

## d. Hangups while pursuing

Three kinds, three moves, never a fourth.

1. **A fixable blocker**: a flaky test, a merge conflict, a cancelled run, a stuck queue. Fix it within the
   issue's own scope and go on.
2. **A decision only a person can make**: a price, a policy, a holder to ask, anything in the config's owner
   decisions list, anything the owner has said is theirs. One comment on the issue with the question, the
   options and a recommendation, written as an ask (below); set `state:waiting-on-owner`; move on. Never guess
   on a decision the owner has stated.
3. **Work outside the goal's own words**: file a new issue with a State label and leave it. Never widen the
   round. Widening is a new proposal, next round.

**What waits on the builder.** Needs you holds three kinds of thing and no other: a decision, a design to read,
and a step only the builder can do. Never set an issue to waiting on the builder to ask whether a fix works
("Done" or "Not right yet"): that is a confirmation, and the ask check refuses it, naming why. A fix closes when
it is built and its tests pass and, where it is a screen, when whoever lands it has seen it on the live page; the
builder reports anew if it is wrong. Never write "stays open until the owner says it shows" in a brief or an
issue. Answering Done on a step ends the step: the issue moves on to what the steps unblock, or closes when
nothing is left, and never goes back to Ready as if unbuilt. The nightly audit names any confirmation ask that
reached the builder another way.

**Only a change the owner must read is held for a read.** Three kinds, and no other: a new or amended design (a
spec or a mock), a change to prices, policy or what is asked of users, or one whose issue says the owner wants to
read it. A fix with tests, a change to the project's own scripts, a release and a regenerated file are never held;
they land when green, whatever else is open on the project. Never ask "Should this change go into your project?"
about work the owner already asked for: that is a confirmation wearing a decision's shape (it offers "Approve it"
and "Ask for changes" but changes nothing between them that the owner has not already settled), and the plan's
ask gate declines it, naming the pull request it wrongly named as held (plugin's `ask-gate-lib.sh`,
`mark_waiting_goals`); the queue's own hold (`scripts/ci/waiting-hold-lib.sh`, `hold_prs_for_issue`) holds a pull
request only while the issue's own comments name it this way too, never because the issue merely shares an
unrelated wait with it. A held change's ask says which of the three it is, in its first sentence, so the owner
knows why they are asked, not only that they are.

**A question reaches the builder only when its answers lead to different products.** Before a design or an
ask puts a question to the builder, apply two tests: would the builder's product differ between the choices,
in a way they could see? Would changing the answer later cost real work? When one answer is plainly right, or
cheap to change later, or about work nobody has started (which adapter comes third, what a case that does not
exist yet should show, whether to keep old words after a rename is public), the writer takes it: it goes under
"Choices made here" in the design, with its reason in one line, and nothing waits. The decisions check says so on
the pull request when a design holds more than a few open decisions, naming those that offer a choice with no
difference a builder could see, so a writer cuts before it reaches the builder.

**What the app can read, it shows and never asks.** A setting whose answer the service or the machine already
knows (which coding agent the project uses, its language, its default branch) is a field the app fills in, not a
question or a setup step. The decisions check names a decision that asks for such a fact.

**An agent's loose end is never an ask.** An observation an agent made along the way is filed as an issue, not
put to the builder as a question. An issue too big to finish in one go, or one that goes round without
finishing, is split by the drive into pieces that each finish; never ask the builder to "try again" or "set it
aside". The ask check refuses that pair of choices, in the words of `ask-fix`.

**A design's approval leaves its build.** A design opened for a read names the issue that holds its build in its
description from the start (a `Build: #N` line, or a new Ready issue filed with the design when none exists), and
the check that reads the description says so when it names none. When the builder approves a design, make sure,
before the design lands, that its build has an open, ready issue: the one the design names, or a new one titled
for the build, naming the spec and carrying what the builder said when approving ("Maya wants the frost alert
to reach her phone first"). The design's own issue closes when the design lands; the build must never exist only
in what was said on approving. The approval's card says what happens next in plain words ("Your agent builds it
from this design"), with the build as a row.

**How to write an ask.** Whoever sets `state:waiting-on-owner`, the drive or a coordinator, leaves one comment
the dashboard reads onto the issue's Needs you card. Its reader is the builder the mission names: someone who
is not yet technical, who knows their project and not our machinery. Write it for them, in this order:

1. **What happened**, in one or two plain sentences about their project: "A change that broke the watering
   schedule was added to your app, and nothing warned you." Not the agent's working words ("the skip
   detection", "both gaps").
2. **The question**, as a decision about their project, not about our tools: "Should every change to the
   watering schedule be tested before it is added?", not "Should the CI template close both gaps?".
3. **The choices**, two to four. Each starts with a short name of a few words, then a colon, then what it
   means for them: what they get, what it costs in time or money, what stays as it is.
4. **The recommendation**: end the one you would pick with "Recommended" and its reason as a benefit to them
   ("Recommended, so a broken schedule never reaches your beds"), never where something is written ("since
   the issue's Done when line asks for it").

An ask is about the one issue it is posted on. Never name a second issue's work in the question, and never post
the same question on two issues: when one change built two, each issue gets its own question saying what to look
at for that issue alone (the hook refuses both, in the words of `ask-fix`).

A term such as CI, spec or pull request is allowed, never forbidden: make it easier where it stands ("a pull
request, the proposed change with what it does") and link it when it names something they can open. Never leave
it bare, and never put a script name, file name, label name or path in the question or a choice's name.

A bad ask, written in our words (the builder cannot tell what happened, what each choice changes for them or
what it costs; the reason points at a line in an issue; two choices have no short name, so the card cuts them):

```
Should the watering job close both gaps at once?
1. Yes, fix both: tighten the skip detection so the moisture job never skips when the sensor source changed, and make the nightly run open beds-red. Recommended, since the issue's own "Done when" line asks for exactly this.
2. Only add the automatic beds-red filing for a red nightly run; leave the skip detection as it is for now.
3. Leave the watering template alone for now; treat Saturday's case as a one-off and do nothing more.
```

The same ask, rewritten for the builder:

```
On Saturday a change that broke the watering schedule was added to the garden app, and nothing warned you: the test that would have caught it was skipped. It showed up an hour later, when the nightly run failed.

Should every change to the watering schedule be tested before it is added?
1. Test every change first: a broken change never gets in, and each change takes about five more minutes to land. Recommended, so a broken schedule never reaches your beds.
2. Warn me within minutes: changes land as fast as now, and you hear the moment one breaks something.
3. Keep it as it is: nothing changes, and a break like Saturday's can happen again.
```

Both are fixtures of the check (the plugin's `tests/fixtures/ask-plain/`). The shape, which the card reads:

- The question is one line ending in a question mark, right before the choices. Name the decision in it:
  "Keep a year of watering history, or ninety days?", not "Which would you like?". The card shows that line
  alone, cut at 160 characters.
- The choices are a numbered list starting at 1, right after the question, no more than four. Start each with
  a short name, then a colon, then what it means for them: the card shows the name whole only up to 80
  characters, and a choice with no colon is named by its first sentence, so a long one is cut mid-sentence.
- Every ask with choices recommends exactly one, however many there are: end the one you would pick with
  "Recommended." and its reason as a benefit ("Recommended, so the watering log covers a whole season."). The
  card marks it in words and always shows it, even past the fourth choice; an ask with none recommended says
  "No choice was recommended." on the card.
- Setting `state:waiting-on-owner` is refused when no ask or `Instructions:` comment was left in the last ten
  minutes (the builder would find nothing to answer), and while that ask gives choices and none, or more than
  one, is recommended, is a question with no choices, offers reading as a choice, has a choice whose short name
  the card would cut, gives a reason that points at an issue's section, a file or a number, or carries a script,
  file, label or path in its question or a choice's name (the `require-state-label` hook, in all three forms:
  `gh issue edit`, the REST labels call and `sh scripts/state.sh`; the nightly audit names any that got there
  another way, and the plan proposes them as `unasked N`). Each refusal says how to fix the ask. Fix the
  comment, then set the state. Whether the words read plainly beyond these is your judgement: read the ask
  once as the builder before you post it. Posting it through `comment.sh` tries the same read once more,
  through the deployed service's model, when that read can be had; it is never fatal when it cannot (not
  signed in, the model not set up, the day's ceiling reached), so your own read stays the one that always
  runs.
- Reading is never a choice. An ask about something to read (a spec, a mock, a held change) names it by its
  title, with a link that opens it, and its choices are the outcomes that follow the read: "Approve it",
  "Ask for changes" (the builder says what, and the agent takes it from there), and any real alternative
  ("Split it: the spec waits for your read, the rest lands now"). No choice reads: never "Read it first",
  "Read it and let it land", "Look at it later" or "Decide later": the builder is in the drawer to read it,
  and a choice that only puts the decision off decides nothing. The hook and the audit refuse such an ask,
  saying what to write instead. An open ask in an old shape is rewritten once, keeping its place in line.
- The scripts' own ask about a held change (the queue's and the plan's, `held_ask` in `scripts/ci/ask-lib.sh`)
  is written this way and goes on the issue the held pull request closes, once; never on an issue it only
  names or one that was In progress in the same round.
- A step asked of the builder is one that exists. Never write an Instructions step naming a permission the
  builder cannot grant, such as a "Checks" permission on a fine-grained token (GitHub offers none): the
  drive reads checks from the Actions runs and commit statuses, so its token needs Actions, Administration
  (read, to list runners), Commit statuses, Contents, Issues, Pull requests and Workflows.
- A question that starts out open is turned into choices too, your best guess first, so the card always has
  buttons and a suggested one. Write the draft you would send as the first choice, and let the last be the
  builder's own words:

  ```
  What should the welcome email for new gardeners say?
  1. Use this draft: "Welcome to Maya's rooftop garden. Your first bed is ready to plant." Recommended, it says the garden's name in its first line.
  2. I will write my own on the issue.
  ```
- Comment and set the State together: a comment more than ten minutes older than the State is not read as its
  reason, and a later ask on the issue replaces an earlier one. To put an issue in front of the builder for an
  ask left earlier, post it again (rewritten in this shape when it is not), then set the State.
- **A held change that adds a migration is run by the drive, not asked for (spec 050, open decision answered
  "on its own").** Never write an ask about running it before trying. For a Supabase project, once the change's
  checks pass and it is not held for the builder's read, run this one script from the project's folder and write
  no database command of your own: `node "<the Plugin path>/scripts/migrate/run.js" PR`. It looks for the signed-in
  command line, does a dry run, applies once, confirms from the database, says on the change what was added and
  marks the manual's line with the date on the change's branch (update a worktree of that branch before you add
  to it). It runs only files that only add. Its first words say what happened:
  - `done:` nothing more to do; the change lands when its checks pass again.
  - `held:` leave it held and say on the change why. When it needs the builder's yes (a file removes, renames or
    changes something), ask it as a decision, saying what would be lost with a count read from the database; only
    the builder's own answer counts, and the script never takes a yes.
  - `no way in:` ask only for a sign-in in the browser, never a command and never a password in a command.
  - `failed:` read why, fix the database file on the change; never run the database update by hand to get past it.
  For another database company, find the signed-in tool (read-only checks that take no typed input), and by the
  same rules run its dry run, apply once, confirm and mark the line.
- A step the owner does outside the app (add a secret, bring a runner online) is Instructions,
  never a decision, and the last resort: before writing one, say on the issue why the app, the service or a
  runner cannot do it; a step the app could do with a button becomes an issue for that button instead. Start
  the comment's first line with the word `Instructions:` and a short title. Then one or two plain sentences:
  what this turns on for the builder and why it cannot be done for them. Then the steps as a numbered list,
  each one action, and eight at most: the card keeps no more, so a longer list is refused. **Never a command to type (spec 050):** no step, question or choice tells the builder to
  run a command, show a fenced block or a code span that starts with a program and what to do with it, or send
  them to a terminal, a command prompt or PowerShell. Look for what you can already run first: see whether the
  tool is installed and signed in, and run it yourself; when it needs a sign-in, ask for that in the browser;
  when the step really is theirs, say which page to open and what to press. Never ask a person to make a
  secret by a command: the app or the tool makes it, or one button does. The one exception is the step that
  grants the agent its permissions on a computer with no service. The last step says how to tell it worked. No
  choices and no "Recommended.". The card shows the steps with Done, and the hook, `comment.sh` and the
  nightly audit refuse Instructions with no opening sentence, with a step that is only a name in code, or with
  any command for the builder to type:

  ```
  Instructions: Set up the sensor hub for the herb beds

  This lets the frost alert reach your phone before a cold night. Only you can do it, because the secret
  belongs to your repository and the hub runs on your rooftop network.

  1. Add a repository secret named `FROST_SENDER_KEY` in the repository's settings, under Secrets, so the alert may send messages for you.
  2. Open the hub's setup page on your rooftop network and press Connect, which links the soil sensors to the alert.
  3. To tell it worked, open the herb bed page: the hub shows as connected within a minute.
  ```

  Use choices only for a real decision. Two choices that are "do the step" and "set it aside" are an owner
  action dressed as a decision: the hook refuses them and the nightly audit names them. When you can see the
  steps are already done (the secret exists, the runner is online), say so on the issue and move it on
  instead of waiting.
- No quoted lines or code in the ask itself; they are never read. The card shows the words as written, in
  quotation marks, so write them to the owner, plainly.

## e. Stop

A round ends when its proposal is posted, when the approved goals are done or blocked, when the ready list is
empty, or when everything left waits on a person. Say which in one line. A round also stops when it has
dispatched its agent budget (`maxAgents`, default four) or run for its minute budget (`maxMinutes`, default
ninety); past either it reports and ends. Never keep working to look busy.

When the proposal carries a `wake:` line, a pull request's checks are still running and nothing will bring
the round back when they finish. In an interactive session, schedule exactly one wake-up for that many
seconds (your loop skill's self-paced wake, or your cron tool with `recurring: false`), never a poll; when it
fires, run a new round. On a scheduled session the next tick already covers it, so do nothing. In the desktop
app its own pull request watch reports a red check; the wake is for the green case.

### A woken tick stays until its agents are done

A tick is headless two ways, not one: the project's own runner starts one (`GITHUB_ACTIONS` is set and the
session is no timed run), and a builder's own machine's connection starts the other, by a press it took or by
its own periodic look (`SIPNSHIP_WAKE_KIND` is set, specs/030-plugin-wake, `console/wake-tick.js`). Both run
Claude Code print mode (`claude -p`) for one turn, and print mode can end the background agents it started
within moments of that turn's own answer finishing, before they can push anything, whatever
`CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` is set to: it only raises how long print mode waits once it has decided
an agent is worth waiting for, never whether a just-started one is recognised as such at all (#3418, confirmed:
a press taken on a builder's own machine claimed nothing and started nothing, every time, because this section
once watched only for `GITHUB_ACTIONS`). So in a tick either road starts, and only there:

1. Do not end the turn while an agent you started is still working. Each agent's finish arrives as a notice;
   wait for them (no poll, no sleep loop) until every one has finished or the minute budget ends. The wake's
   job allows 100 minutes; `maxMinutes` stays the cap. A session that stays open (a person's, the desktop's
   timed run) needs none of this. This tick never waits an hour for one agent on its own: `dispatch N`'s brief
   already bounds an agent's own wait for its pull request's checks (#2096), so a conflicting or stalled change
   ends that agent's turn, its finish notice arrives, and this tick moves on; it never holds a later wake.
   **"Still waiting on it, nothing to report yet" is never a line to end the turn on (#2328).** An agent
   running its own tests in the background, installing something, or simply taking a while, is normal and is
   not a reason to summarize and stop: the turn is not done until every dispatched agent's finish notice has
   arrived. If you find yourself about to write a sentence like that one, that is exactly the moment to go
   back to waiting instead.
2. A unit counts as started only once its agent has made its branch. Until then its dot says "starting", not
   "agent on it": report it as `starting`, never as being worked. Read each started unit with
   `wake_units_read` (`scripts/drive/wake-lib.sh`: the unit's dispatch time, its branch, its pull request, its
   commits, whether its agent runs).
3. A unit `wake_units_read` calls `restart` (no branch, commit or pull request, past ten minutes, no agent
   running) goes back to Ready at this tick, first in the round, with the one line `wake_restart_comment`
   says, not after two hours; its dot is never blue meanwhile.
4. The report's last line is `wake_agents_left COUNT`, how many agents the tick left running when it ended
   (none, when it waited).
5. **A backstop for when it happens anyway.** `claim.sh` leaves the run's own id on a claim it makes here
   (`GITHUB_RUN_ID`), and `drive-wake.yml`'s last step, `if: always()`, runs
   `claim-stale.sh --apply` with `CLAIM_STALE_OWN_RUN` naming this run: an issue this very tick claimed and
   left with no branch and no open pull request is freed at once, the same job, rather than sitting claimed
   for up to its four-hour TTL. This is the net under rule 1, never a reason to treat ending early as fine.
   It catches only the project's own runner: a builder's own machine's tick names no run (rule 6), so a claim
   it leaves idle sits for the plain TTL until a later look frees it, making rule 1 there the whole of the net.
6. **A later tick never waits out another's dead claim either.** Before the plan, `wake-check.sh` also runs
   `claim-stale.sh --apply` (plain scripts, no model): any open issue In progress whose claim names a run
   that has since completed, with no open pull request on it, is released and set back to Ready, with one
   line saying so, carried into this tick's report rather than said as "nothing to do" (#2328). A claim made
   outside GitHub Actions (a person's session, the desktop app) names no run and is never touched by this; its
   four-hour TTL still governs, as before. A claim in any other State is read too, closed issues included: it
   is released, saying what happened, and the State kept, so no round waits on an issue whose only holder is a
   run that is over (#2716).
7. **A look never waits behind an agent's work (#2443).** The wake is two jobs, not one: the look (`wake-check.sh`:
   the plan, stalled claims, requests, what is approved) runs on the project's CI runners in seconds and has a place
   in line of its own, so a look every ten minutes runs whatever agents are working; the work (this tick, the model
   and its agents) runs on a `drive` runner and has no place in line with the look. The agents stay inside the
   work job, which ends only when they have, so nothing an agent made is lost when a look ends, and the last step
   above still frees whatever a work job left. A second `drive` runner lets a second round's work start beside the
   first; with one, it waits for the runner, but never the look. Two looks at once never start one issue: `claim.sh`
   gives it to the lowest claim and the other stands down. Cost: a look is about half a minute of a CI runner
   (self-hosted, no hosted minutes), against the whole of a work job's ninety minutes held before by a look that
   only waited.

## f. Report

After a pursuit, one short block as a comment on the drive issue and in the session, nothing else written
anywhere; the issues and pull requests are the record.

```text
Done from the proposal approved by OWNER:
Merged: #41, #42, #45 as one batch
Dispatched: #12 (haiku), #14 (sonnet)
Blocked: #13 on the owner (price of the plan), #9 on the payment provider
Filed: #51 (the exporter needs a date format, outside #12)
Skipped: #46, already merged by hand
```

## The daily summary (optional)

With `summaryAt` set (a local time such as `"07:00"`), the plan prints `summary: due` once that time has
passed and today's summary is not on the drive issue yet. Write it once, as one comment on the drive issue
starting "Summary for YYYY-MM-DD" (the local day), then carry on with the tick, or end it when the look printed
`nothing:` (a summary is owed on its day whether or not anything is approved to start): each round with its units,
what landed and when, what deployed, what was set aside and why, what waits on the owner, and the last health
note if one is set. Plain words. Without `summaryAt`, no summary.

## The health note (optional)

With `healthNote` set, the plan runs its command (which prints one number) and prints a `health:` line. Over
`above`, it recommends a restart: say so in the report and the daily summary. It only recommends; it never
pauses or holds work, and a figure it cannot read changes nothing. Without it, no note.

## Holding work back for a focus

When changes that speed up landing wait behind other work, the round names a focus (what matters now) and holds the
rest back so the machines go to it first. In order:

1. What is broken now goes alone ("Land now" on one). Everything else is ordered, not rushed.
2. What makes every later change faster goes before what does not.
3. Pause what is outside the focus only while machines are short; with machines free, pause nothing.
4. Never pause a change that is in a batch's run, and never cancel a run that is about to finish.
5. When a batch goes red, name the culprit from the failing test before anything else; take only that one out.
6. Release in batches, oldest first, and stop releasing the moment priority work is waiting again.
7. Say what was paused and released, and why, in one line each, where the builder will see it.

A pause is nobody's turn: its row says no action is needed, and it is never counted as waiting on the builder.
Keep the list of what was paused with who, why and since when, so a release is never guesswork; a pause older than a
day is said once. Answer every request with what the state shows afterwards, never the hopeful first word.

## What a round never does

It never acts on a goal nobody approved, except asking. It never edits the owner's settings, CLAUDE.md or
AGENTS.md, the plugin, or the project's hooks. It never force-pushes, never deletes, never merges anything that
is not green, and never changes a State the owner set to waiting on owner except back to ready when the owner
has answered on the issue.

Work that loosens what an unattended agent may do (its permissions, allowed commands or safety checks) is never
approved for an unattended agent, Auto Drive on or off: the plan holds it, and the round says it needs a session
the builder is in.

## Scheduling

Two ways to run it. A timed wake costs tokens even when nothing changed; the first step is cheap on purpose so
an idle wake is short, but it is not free. Match the interval to how fast the state can change.

**Inside an open session, with /loop.** Minutes while agents and merges are in flight; an hour when everything
waits on a person. In a session the approval is the question tool, so the person is present.

In the desktop app, ask the agent in plain words ("start the drive loop every ten minutes"); the input box
refuses a command typed inside another, so the agent starts the loop itself. In a terminal session, type the
loop command below. A scheduled session, next, takes `/project-drive` as its prompt, unchanged.

```text
/loop 10m /project-drive
```

```text
/loop 1h /project-drive
```

**A scheduled session, for overnight runs.** In the desktop app, a scheduled task whose prompt is
`/project-drive`, started in the project folder. Or a cron entry that starts a non-interactive session there:

```bash
cd /path/to/project && claude -p "/project-drive"
```

As a cron line, every hour on the half hour: `30 * * * * cd /path/to/project && claude -p "/project-drive"`.
Overnight the approval is a reply on the drive issue, so an unanswered proposal simply waits; the morning's
first round finds the reply and pursues it.

## Config

`.claude/project-drive.json` in the project, all keys optional:

- `runners`: an optional cap on how many agents work at once, no longer used to size a round: free runners never set the number of agents. A round starts every unit that conflicts with nothing, up to `maxAgents` (the builder's limit) and nothing else: the figure the health note reads (`healthCommand`) is a recommendation to restart, printed on the `health:` line, and never holds or halves a round. Units the limit leaves out say "The limit of N agents a round is reached; it starts as soon as one finishes.", and a unit holding an issue the builder asked for is never the one left out while another starts (after a fix for a failure on main, asked-for units lead in the order asked, then the priority areas, then the rest). The runners are looked at once, for the round as a whole: with none online the `sized:` words say checks wait until one is, and the round starts anyway
- `maxAgents`: the most agents at work at once (default 4). A bundle is one agent whatever its number of issues, a unit held for another reason takes no place, and an issue a session marked as taken takes none, since the drive started no agent for it
- `maxMinutes`: the most one round runs (default 90)
- `worktreesDir`: the folder the project keeps its agents' worktrees in; with no key it is the folder the existing worktrees share, else a `worktrees` folder beside the project. The drive checks it can write there before it starts an agent, and the runner install grants the runner's account access to it
- `queueLogGlob`: where the merge queue writes its logs
- `ownerDecisions`: short phrases naming what is always the owner's, for example `["prices", "policy",
  "holders to ask"]`; a ready issue whose title or body contains one is asked about, never dispatched
- `priorities`: an ordered list of the kinds of work that go first, after fixes for a failure on main. Each entry
  is one string, `"NAME: why"`: NAME an area from the project's areas file or a label, and why the words a unit
  says for going first, for example `["review: it unblocks your reviews", "queue: it makes your rounds faster"]`.
  The plan fills free slots from these first (the earliest entry first), and prints `First: why` on the unit's
  `dispatch` line, so say it in the proposal. A unit that went first is not held behind a running round (the
  plan already holds one that shares an area with it); on approval its dispatch goes ahead beside the round.
- `unitsPerRound`: the most units one round holds, within `maxAgents` (default 2)
- `dispatchModel`: the model each unit's agent runs on, for example `"sonnet"` (default empty: the model the
  agent-model hook allows for the issue's tier)
- `roundModel`: the model a timed round itself runs on, for example `"sonnet"` (default empty: the app's default
  model). A round mostly runs fixed scripts and writes a report. `sh <plugin path>/scripts/drive/round-model.sh
  TASK_FILE` writes it as the `model:` line in the scheduled task's own file, and `--check` says whether the file
  already names it; setup runs it when it makes the task, so a builder never picks it by hand
- `workflowModels`: the saved choice of who does each kind of work, as the two models above, written as one line,
  `"workflowModels": {"round": "haiku", "dispatch": "sonnet"}`. It fills `roundModel` or `dispatchModel` only where
  the project left that one empty; a model written by hand always wins, and a project with no line is unchanged.
  When the builder saves the choice in Settings, a connected machine also keeps the whole of it (first and second
  choice for every kind of work) in the repository variable `SIPNSHIP_WORKFLOW_MODELS`, which the drive reads where the
  project's own file has no such line: the Claude model of the round and of each unit's agent, and the unit agent's
  effort (`dispatchEffort`). Only a Claude choice is followed; a Hermes choice falls to the second choice when that is
  Claude, else to the default above, and the variable is never written to a tracked file
- `setAsideAfterReds`: how many reds, on different commits, before a pull request is set aside instead of
  fixed again (default 2; 0 never sets aside)
- `summaryAt`: the local time of the once-a-day summary, `"HH:MM"` (default empty: no summary)
- `healthNote`: `{"command": "...", "name": "...", "above": N}`, a command that prints one number about the
  machine, what it is in plain words, and the figure over which a restart is recommended (default empty
  command: no note). It never pauses work.

The drive issue is created once by hand or by the bootstrap skill: one open issue labeled `drive`, titled
"Drive". `scripts/labels.sh` creates the label. The plugin's templates have a commented config example at
`templates/.claude/project-drive.json`.

**It moves itself before GitHub's 2,500-comment cap, not after.** `publish-round.sh` calls `rollover.sh`
(`scripts/drive/rollover-lib.sh` for the pure part) before it reads or posts anything, whenever the issue it
found by the `drive` label (never one named with `--issue`) is at or past 2,200 comments: a fresh issue
opens with the same labels, the latest round and any request still waiting on a reply carry across as fresh
comments, the old issue's body gains one line pointing at the new one, loses its labels and closes. Nothing
is deleted, and no other script needs to know: every reader already finds the drive issue by its label
fresh on each call, never by a stored number, so the very next look already reads the new one. The same
mechanism covers the merge queue's issue (found by title) and the audit's (found by its own label).
