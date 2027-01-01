# Setup

The one manual for this project. It holds what a person or an agent needs to run the project from a clean machine: configuration, the names of keys, and the migrations that have been run. It never holds anything that changes per feature; that belongs in the feature's spec and its status stub.

When a PR changes a setup step, it changes the line here in the same PR.

## Requirements

- RUNTIME and version
- DATABASE and version
- Any tool a developer must install by hand

## Configuration

Every value comes from the environment. List the name, what it is for, and where the value lives. Never the value itself.

| Name | What it is for | Where it lives |
|---|---|---|
| `DATABASE_URL` | The main database | The team password manager, entry PROJECT_NAME |
| `SERVICE_API_KEY` | Access to SERVICE | The team password manager, entry PROJECT_NAME |
| `QUEUE_APP_ID` and `QUEUE_APP_KEY` | The queue's own GitHub App: the drain, the audit and Deploy mint a short token from it at each run, so no one's personal token merges. The dashboard's handle does this first; without it, run `npx sipnship queue-identity` once (two clicks); it sets both secrets and opens the install page, and the key is kept nowhere else. Until then the queue uses `QUEUE_TOKEN`, and with neither the workflow's own token, starting CI itself. After it, `QUEUE_TOKEN`, `RUNNER_WATCH_TOKEN` and `ADMIN_TOKEN` can go. The drain sends to SipNShip with the run's own identity token; no token is pasted | Two repository secrets |

## First run

1. Clone the repository and install the dependencies with `INSTALL_COMMAND`.
2. Copy `.env.example` to `.env` and fill in the names above.
3. Your agent runs the migrations (`MIGRATE_COMMAND`) after looking for a database tool already signed in on this computer. A person never types it, and no password goes in a command.
4. Start the app with `START_COMMAND`.
5. Add the agent's permissions yourself: use the dashboard's Choose handle when the project is connected; without the service, run `node console/cli.js permissions` from the plugin in a terminal (the agent is not allowed to grant itself permissions). It writes `.claude/settings.json`, opens the pull request, and asks you to restart the session.

## Migrations run

How a database change is run: your agent runs it with the database company's tool signed in on this computer. It adds on its own and asks you before anything is removed or changed. You are not asked to type a command or paste a password; when nothing is signed in, you are asked to sign in in your browser.

One line per migration, in order, with the date it ran in production. The newest line is at the bottom.

| Migration | Ran in production |
|---|---|
| `0001_initial` | YYYY-MM-DD |

## Services

| Service | What it does for us | Status page |
|---|---|---|
| SERVICE | One line | URL |

## Deploys

How main reaches production, written by `sh scripts/deploy-setup.sh` into `.claude/deploy.json`. Build CPU is most of a Vercel bill, so nothing builds a branch, nothing builds for a change that does not ship, and at most one deploy runs per interval.

| Setting | Value |
|---|---|
| Path | DEPLOY_PATH: `runner` (built on our runner, deployed prebuilt), `vercel` (a scheduled deploy Vercel builds) or `guard` (Git deploys from main, skipped when nothing ships, throttled) |
| App folder | APP_ROOT |
| Interval | INTERVAL minutes |
| Secrets, for `runner` and `vercel` | `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID`; optional `ADMIN_TOKEN` |
| Build machine | Standard, in the Vercel project's settings |
| Spend cap | Set in the Vercel team's billing |

To deploy now: use the dashboard's handle for it, or run the Deploy workflow from the Actions tab (`runner`, `vercel`), or push to main (`guard`).
