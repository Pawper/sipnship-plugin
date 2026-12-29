# FEATURE

Follows `specs/constitution.md`. Copy this folder to `specs/<feature-name>/` before building. The PR that builds the feature changes this folder and nothing in any other feature's folder.

## Outcome

One or two sentences: what is true when this feature exists.

## Who it serves

Who uses it and what they see, in plain words.

## Data

| Reads | Writes | Lives in |
|---|---|---|
| | | |

## Screens

The screens this feature owns, by their names in `scripts/ci/mocks.txt`, one per line: `- **A bed** (a-bed): one bed and its plants`. Leave it out when the feature has no screen.

## Stories

How a person moves through the screens, one story per subsection. Leave it empty when the feature has no screens. A step is a numbered line: the screen's name, a colon, what the person does there. An "Or" line under a step is a branch; "then step N" leads to step N instead of the next one.

<!--
### Water each morning
1. My roof: sees which beds are dry today and opens a dry bed.
2. A bed: marks it watered, then step 1.
   - Or, Share a bed: asks a neighbor to water it this week.
-->

## Setup it adds

Steps the PR also adds to `SETUP.md`. "None" when there are none.

## Not in scope

What this feature does not do, so nobody builds it here by accident.

## Open questions

Each one becomes a comment on the task's issue when it is decided. Remove it from here then.
