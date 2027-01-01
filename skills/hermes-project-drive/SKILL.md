---
name: hermes-project-drive
description: "One round of reading the SipNShip board via MCP, proposing what to do next, stopping for approval only on real conflicts, then filing issues and delegating work. Use on session start, when asked what's next, or on a timer."
metadata:
  hermes:
    tags: [sipnship, orchestrator, drive, delegation]
    related_skills: [hermes-project-status]
---

# Project Drive (Hermes)

The board, the queue, and CI state say what is true. Read state, propose work,
**start everything that's ready**, and only ask the builder when there's a real
conflict or decision.

One invocation = one tick. No wait loops. A tick either reads state or pursues
an approved action. Never re-plan work that the Work tab has already bundled.

## The SipNShip tools

Call `board`, `work`, `asks` and `requests`, each with `repo` set to this
repository as `owner/name`. Call them by name as your runtime lists them. If it
only offers `tool_search` and `tool_call`, tool search is still on in this
profile; `hermes sipnship setup` turns it off, and a small model does better
with it off.

If a tool says you are signed out, tell the builder in the tool's own words and
stop. A machine's connection does not expire on a timer, so do not connect again
on your own.

## Asked whether rounds are running

Rounds belong to SipNShip and are switched on from the dashboard of a connected project; they are never a timer on the builder's computer. When someone asks whether a drive is running, answer from the drive issue and the connection: no drive settings file, no drive issue or no connection means the project has no rounds yet, and connecting comes first. Never offer to make a scheduled task on their computer. The template sync names what is still owed (`rounds:` lines) and, with `--apply`, adds the settings and files the drive issue.

## Step 1: Read the state

Call `board`, `work`, `asks` and `requests`.

## Step 2: Assess

From the output, identify:

| Signal | Action |
|---|---|
| Ready issues (bundled by Work tab) | Start immediately — don't re-plan |
| Standalone Ready issues | Check if any share areas — bundle if possible, else start individually |
| Red PRs | Needs fixing — flag, but don't block Ready work |
| Green PRs | Can land — propose queue drain |
| Waiting-on-owner | Needs a decision — surface to builder |

**Default: start everything that's ready.** Only stop to ask when:
- Two units share areas (can't run concurrently — bundle or sequence them)
- An issue needs builder input (waiting-on-owner with an open question)
- A PR is red and fixing it would conflict with starting new work

## Ask about Auto Drive, once

A round that would wait for the builder's reply first checks whether they were ever asked whether rounds
should start by themselves:

```
terminal(command="sh <plugin folder>/scripts/drive/auto-ask.sh", workdir="<the project's folder>")
```

On `ask N`, ask with `clarify()`, as one decision, "Should your rounds of work start by themselves?":

1. Start by themselves: each round starts as soon as the one before it has landed. Recommended. Your project keeps moving while you are away.
2. Wait for me: each round waits for your reply before anything starts.

Say with it that "on" also needs something that starts the rounds (a computer that is on with its
listener turned on, or a session left working on the project) and changes that may land by themselves once their checks pass. Record
the answer with `auto-ask.sh on` or `auto-ask.sh off`. `on` also prints a `starts:` line, what starts a round
from this computer: tell the builder that line, and carry on with this round so the first one starts now. With nobody there, run `auto-ask.sh round` instead: it
puts the question on the drive issue once, and reads the reply later. Any other line means there is nothing
to ask, so a builder who said no is not asked again. Never turn it on without their answer.

## Step 3: Start work (default path)

When no conflict applies, start every unit in one pass and say so in one line,
for example "Starting everything. Bundle of 4 as one unit, plus 3 standalones."
Do not list the units and ask which to pursue.

A start the builder asked for on the dashboard (from `requests`) is a unit too:
start it the same way, and the dashboard shows each step as it happens.

For each unit:

1. **Claim it first.** One issue has one agent:
   ```
   terminal(command="sh <plugin folder>/scripts/drive/claim.sh ISSUE claim TOKEN", workdir="<the project's folder>")
   ```
   Stop on a `taken` line. Release it at the end with `claim.sh ISSUE release TOKEN`.

2. **Make a worktree** named for the unit under the project's worktrees folder
   (`git worktree add --no-track PATH -b issue-N origin/main`), and install its packages
   there. Never link node_modules.

3. **Delegate to a worker.** The worker's model is chosen apart from this
   coordinator's. A small local model has not been shown fit to write code, so
   hand the code to a hosted model through Hermes and keep the local one for
   reading the board and the fixed steps (claim, worktree, queue):
   ```
   delegate_task(
     goal="Build <feature>: <one-line summary>",
     context="Issue: #N. Touches: <files>. Spec: specs/NNN-name/. 
              Rules: small remainder, file a leftover; only a first piece built, do not close. Tests per file.
              Open PR with: sh scripts/pr-open.sh 'TITLE' .scratch/body.md
              PR body must include: Closes #N (first piece only: Part of #N: what is left), Spec: specs/<feature>"
   )
   ```

4. **Report**: "Started unit #N in its worktree. Worker dispatched."

## Step 4: When there IS a conflict

Ask only for one of these reasons, and say which:
- Two units share areas: "Two units touch packages/web/. Start one and hold the other, or bundle them?"
- A decision is needed from the builder.
- A red pull request needs looking at before new work starts.

Start every unit that is not part of the conflict first, then ask. Use
`clarify()` with up to 4 choices, for example:

```
Two units touch packages/web/:
1. Start the bundle first, hold the standalone
2. Bundle everything into one unit
3. Start the standalone first, hold the bundle
4. Skip both for now
```

Always include a "do nothing / skip" option. Recommend one choice.

## Landing ready PRs

```
terminal(command="sh scripts/ci/merge-queue.sh --serial PR_NUMBER", workdir="<the project's folder>")
```

Never `gh pr merge` directly.

## Filing a new issue

Write body to `.scratch/body.md`, then:
```
terminal(command="sh scripts/issue-open.sh 'TITLE' .scratch/body.md state:ready", workdir="<the project's folder>")
```

Body MUST open with a `Touches:` line naming files or area.

## Rules

- **File the issue first**, with a State label.
- **One unit = one agent, one worktree, one PR.**
- **Never force-push. Never delete.** Move aside.
- **PR names its spec**: `Spec: specs/<feature>` in the body.
- **Stop what you started.** No servers or watchers left running.
- **The queue merges.** Never `gh pr merge` directly.
- **Dates are America/Los_Angeles.** Convert UTC from `gh` output.
- **An ask recommends one** — when setting waiting-on-owner, recommend one choice.
- **Report what was not done and why.**

## Non-goals

This skill does NOT write code, review PRs, modify specs without an issue,
make builder decisions, or run CI/queue in a loop. Those are delegated.
