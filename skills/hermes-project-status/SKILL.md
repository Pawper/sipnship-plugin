---
name: hermes-project-status
description: "Say where each open piece of work in the builder's project really stands, in plain words, from the SipNShip tools. Use when asked where things stand, or before proposing work."
metadata:
  hermes:
    tags: [sipnship, status, board]
    related_skills: [hermes-project-drive]
---

# Project status (Hermes)

The board and the waiting questions say where work stands. Read them, then tell the builder in a few calm
lines. Do not read every issue body yourself.

## Step 1: Read

Call `board`, `asks` and `work`, each with `repo` set to this repository as `owner/name`. If a tool says you
are signed out, tell the builder in the tool's own words and stop.

## Step 2: Say it

Group what you read by what the builder needs to know:

- Waiting on them: each question, as a decision about their project.
- Moving: what is being built or checked, one line each.
- Ready to land: changes whose checks passed.
- Stuck: what is blocked, and why, in one line.

Name a piece of work by its title, never by a number or a field name. Count long lists; do not print them.
End with what you would do next and why, as one sentence. This skill changes nothing; starting work is the
`hermes-project-drive` skill.
