# Self-hosted runners

A runner that fails quietly costs more than a slow one: every check sits queued or fails for no reason anyone can see. These are the rules that keep that from happening.

## Install each runner as a service

A runner started by hand in a terminal stops when the terminal closes, the user logs out, or the machine restarts, and nothing says so. Install it as a Windows service instead. `scripts/ci/add-runner.ps1 -Name NAME` (one runner) or `-Count N` (several) does the whole thing: registration token, download, configuration with the labels the workflows expect, service install and start. A runner installed by hand can be moved over with `config.cmd remove`, then the script.

The script needs an elevated PowerShell, because installing a service does, and it refuses to run without one. An agent can launch the elevated shell and the owner clicks the prompt once:

```powershell
Start-Process powershell -Verb RunAs -Wait -ArgumentList '-ExecutionPolicy Bypass -File scripts\ci\add-runner.ps1 -Name build-2'
```

Each repository's runners live under their own root, `C:\actions-runner-<repo>`, so a second project's runner never lands inside the first project's runner folder; `-Root` overrides it.

The service runs as NETWORK SERVICE, which sees only the machine PATH, not your user PATH. Git, Node and gh must be on the machine PATH. The doctor checks that. The doctor also knows when every runner on the machine is a service: the two warnings that only apply to a runner started by hand (the `NoDefaultCurrentDirectoryInExePath` variable and the execution policy) become notes.

## The shell every step runs in

A PowerShell step names its own execution policy: `shell: powershell -NoProfile -ExecutionPolicy Bypass -Command ". '{0}'"`. A bare `shell: powershell` runs the step's script under the machine's policy, and a machine set to AllSigned refuses it ("is not digitally signed"). The doctor warns about an AllSigned or Restricted machine policy.

On a Windows runner the service account's `bash` and `sh` resolve to the WSL stub, and every step fails before it starts. `ci.yml` and `queue-drain.yml` carry a `RUN_SHELL` placeholder in their workflow-level `defaults.run.shell`; on Windows runners set it to Git's bash by its short path, `'C:\PROGRA~1\Git\bin\bash.exe --noprofile --norc -eo pipefail {0}'`, and on hosted runners to `bash`. A PowerShell step says `shell: powershell`, never `pwsh`: PowerShell 7 from the Store lives in a user folder the service cannot see. The gh-only workflows (audit, board sync, state label, runner watch) stay on hosted runners and keep `shell: sh`.

## How many

The count is machine state, not code, so the repository holds no number. The doctor, the session brief and the watch read the runners GitHub has registered for the repository (`gh api repos/{owner}/{repo}/actions/runners`, one REST call; the brief makes it once per run) and the machine's own cores, and judge from those: how many registered runners are online, how many the rule allows (one per two cores), and whether jobs waited while the processor idled. Three is a good start: two so a pull request's jobs run side by side, one for a merge-queue drain, which holds a runner while it works and while a batch it opened runs, never while it only waits. One suits a quiet project that accepts waiting. Add one when the watch says jobs waited while the processor idled. The bootstrap asks how many to install and installs them; `add-runner.ps1 -Name NAME` adds one, `-Count N` adds several in one prompt, and `remove-runner.ps1 -Name NAME` takes one away (both need the elevated prompt; the folder is moved aside, never deleted). Neither writes anything to the repository, so changing the count never needs a pull request. A `.claude/runners.json` that still holds `"runners": N` is left as it is; the brief says once that the key is no longer read.

The machine, not the count, is the real limit. An idle runner holds about 90 MB of memory and almost no processor (one open request to GitHub at a time); a job's worker exists only while the job runs. What grows is disk: every runner keeps its work folder (the checkout, packages, build output). On a personal account a runner serves one repository, so a studio's projects each need their own, and fifteen on one machine is fine while they are idle.

## The watch runs here

`scripts/ci/runner-watch.sh` runs every fifteen minutes as a scheduled task on the runners' machine (`powershell -ExecutionPolicy Bypass -File scripts\ci\runner-watch-install.ps1`, once, as the signed-in user, no admin; `-Remove` takes it away; cron elsewhere). It spends no hosted minutes and sees what a hosted job cannot: the machine's processor, memory, free disk where the runners work, jobs running, how long jobs waited for a runner lately, and every project's runners on this machine. It keeps a day of samples under `~/.sipnship/runner-watch/` and says one plain line on the issue labeled `audit` when a condition starts and when it ends, never on every run:

- jobs waited while the processor idled: one more runner would help;
- jobs waited while the processor was saturated: more runners would slow each job; fewer runners, or a second machine;
- memory above 90%, with the runner count;
- free disk below 15 GB (urgent below 5), where the runners' work folders are;
- more runners than half the cores across the projects on this machine;
- a registered runner offline, fewer than two online, or a run queued over ten minutes.

`sh scripts/ci/runner-watch.sh --print` shows what it sees without writing or commenting. The session brief repeats the conditions that hold. The trade of nothing hosted: when the machine itself is off, nothing reports it within the hour. There is no hosted Runner watch any more: it ran hosted so it could speak when every runner was off, and in a private repository whose hosted minutes are used up it failed at every schedule and emailed the owner. "All runners off" is now said the next morning, by the nightly audit once a runner is back (a run queued over ten minutes, a runner offline, hosted runs not starting), and at every session start, where the brief names a run queued over ten minutes and the queue says "no runner online".

The same run starts the watchdog (`scripts/ci/watchdog.mjs`) and makes sure a one-minute task keeps it going, so there is nothing more to set up. It ends a runaway process of the agents' tools (more than 20 GB, or over three hours with no live session or job above it), records what it was in `~/.sipnship/runner-watch/watchdog.log` first, and says so once on the session brief. It never ends the coordinating session, a runner or its listener, or the drive. Limits are in `~/.sipnship/watchdog.json`; `node scripts/ci/watchdog.mjs --print` shows what it would end.

## Run two

One runner is a queue of one: a slow job makes every other job wait, and when it goes offline everything stops. Run at least two, on the same machine or on two. One run of `add-runner.ps1 -Count 2` adds both, with one Windows prompt; or run it once for each with a different `-Name`.

## Keep the runner's environment clean

A runner picks up whatever environment it starts with, and so does every job it launches. Keep tool settings out of the machine environment and out of the runner's `.env` file; set what a job needs in the workflow's `env:` block, where it is visible and scoped to that job. The `Runner check` workflow prints what a job actually sees.

**The one that bit a real project: `NoDefaultCurrentDirectoryInExePath`.** Git Bash sets it to 1. A runner started with `run.cmd` from a Git Bash window inherits it, and so does every job. With it set, the Windows command prompt will not run a program from the current folder by its bare name. An Android step that ran `gradlew.bat` failed with "'gradlew.bat' is not recognized as an internal or external command", while the `if not exist gradlew.bat` check just before it passed, because that looks for a file, not a program. Three fixes, any one of which holds:

1. **Run the runner as a service** (`add-runner.ps1`). A service never inherits a shell's environment. This is the fix.
2. **Call programs from the repository with a path**: `.\gradlew.bat`, not `gradlew.bat`. That works whatever the setting, and is right in the workflow regardless.
3. **Clear it at the start of a cmd step**: `set NoDefaultCurrentDirectoryInExePath=`.

To start a runner by hand from Git Bash anyway, strip it first: `env -u NoDefaultCurrentDirectoryInExePath cmd //c run.cmd`. The doctor warns when the shell you run it from sets the variable.

## How many runners

Each runner runs one job at a time, so a CI run's length is roughly its number of jobs divided by the runners, times a job's length. Ten jobs on two runners is five jobs deep: most of the wall time is jobs queued, not tests running. The queue says so while it waits ("6 jobs queued, 2 of 2 runners busy; about 12 minutes"). When queue time dominates, add a runner with `add-runner.ps1`, or trim jobs a change does not need; `QUEUE_JOB_MINUTES` sets the queue's estimate of one job's length.

Windows Defender's real-time scan is the other limit. A shell suite is thousands of short process starts, and every start and every file a job writes is scanned. Measured on 2026-10-30: 32 cores at 39% load, and a ten-minute suite that took twenty-five, because every process start is scanned. `add-runner.ps1` excludes the runner root (`C:\actions-runner-<repo>`), its `_work` folder, Git's folder (`C:\Program Files\Git`), node's folder and pnpm's store (`pnpm store path`) from the scan when it can; exclusions are only ever added, never removed. When it cannot, run this by hand in an elevated PowerShell, with the folders that exist on the machine:

```powershell
Add-MpPreference -ExclusionPath 'C:\actions-runner-<repo>','C:\actions-runner-<repo>\<name>\_work','C:\Program Files\Git','<node folder>','<pnpm store>'
```

The `Runner check` workflow says "scan exclusions missing on NAME" on the audit issue when a work folder is still scanned, and the session brief repeats it.

A slow suite split into test parts (`!parts` lines in `classes.txt`) runs as one `tests` job per part, so each part is a job here: three parts on three runners finish in the time of the longest, and the first red part cancels the rest and frees their runners.

## A run's jobs join the line together

GitHub hands a waiting job to the next free runner in the order the jobs were queued, and it has no priority between runs. A job that waits on another job joins the line only when that one ends, behind everything queued meanwhile. So `app`, `tests` and `screens` wait only on `classify`, a job of a few seconds that reads which classes and test parts the change touches, and never on `checks`: a run's jobs queue within seconds of each other. When a check fails, `checks` names the failed step and then cancels its own run (`failure-report.sh cancel`, with `actions: write`), so a run that cannot merge gives back the jobs still waiting; the report job reads a cancelled job with a failed step as failed.

## One runner kept for the batch and main

With several runners, every one of them can be taken by pull requests' own checks while a batch waits, and those checks go stale the moment the batch lands. So one runner is kept for the batch and main: every runner carries the `pr` label but the kept one, and a pull request's jobs ask for `pr` while the repository variable `CI_KEEP_RUNNER` is `on`. A batch's run (a `batch-*` branch) and a rush test head's (`rush-*`) ask for neither label: a batch's run may take any machine (#3733). The kept machines are its own, since no change's checks can take them, and it takes the ordinary ones too whenever they are free; asking for `kept` alone once ran a batch of eight on two machines for twenty-eight minutes while the others stood free. The queue still gives `kept` to exactly the runners that lack `pr`, and a deploy still asks for it. The variable is `off` when no machine is kept, so every job then takes any runner. Main's own run takes any runner. Each pull-request job in `ci.yml` that does work (checks, app, tests, screens) carries the same `runs-on`; the last one, CI passed, only reads the others' results in seconds and does not carry it: it takes any machine, or the place of its own below where the project's `ci.yml` gives it one:

```yaml
runs-on: ${{ fromJSON(github.event_name == 'pull_request' && vars.CI_KEEP_RUNNER == 'on' && ((startsWith(github.head_ref, 'batch-') || startsWith(github.head_ref, 'rush-')) && '["self-hosted","windows"]' || '["self-hosted","windows","pr"]') || '["self-hosted","windows"]') }}
```

Nobody sets the labels. `add-runner.ps1` gives a new runner `pr`, so it takes pull requests' jobs from its first one, and the merge queue keeps the rest at the start of every drain, the scheduled one too: it reads the runners GitHub lists and, where `ci.yml` names `CI_KEEP_RUNNER`, leaves online runners without `pr`: one while nothing waits green and no batch is in its checks (an open `batch-*` or `rush-*` pull request); while either is so, half the online machines and at least two (the drain holds one and a batch's dozen jobs need the rest); never the last machine. The counts are read from GitHub at each drain and again at the start of each round of one, so the labels follow the line: back to one kept as soon as it is clear, more as soon as a batch is in its checks; the drain's log says how many are kept and why ("3 of 6 machines kept for landing: 2 changes wait green."), and the Queue says "N machines kept for landing". While more are kept, pull requests' own checks share the other machines, so a newly opened change's checks may wait longer; the next drain with the line clear gives them back. The kept ones are the online runners already without it, the oldest by id first, so a role moves only when its runner goes offline; with fewer than two online, none is kept. It writes nothing when the labels are already right, and prints one line for each label it changes. It sets `CI_KEEP_RUNNER` to `on` once they are right. When its token (`QUEUE_TOKEN` in the scheduled drain) cannot manage the repository's runners, it sets `CI_KEEP_RUNNER` to `off`, so pull requests take any runner rather than wait on a label nobody keeps, and the Queue and the nightly audit say so; unset counts as off. The audit also says when no online runner is kept or none carries `pr`.

When the queue cannot move labels (#3003): the workflow's own token cannot manage runners or repository variables, so the labels stay wherever the last drain able to write them left them, and `CI_KEEP_RUNNER` may stay `on` while asking for a label one machine carries. Every new runner therefore carries `pr` and `kept` both from `add-runner.ps1` (the choice: a batch can run on any machine until the queue, when it can write, narrows `kept` to the kept ones; the cost is that, until then, a batch's jobs may share machines with changes' checks, which wastes fewer machine-minutes than a batch idling beside free machines, and the queue's narrowing is unchanged once it can write). The drain says it in plain words ("The queue cannot manage which machines are kept for landing (1 of 5 online machines carry the kept label as they stand) ... Give the queue's own App the repository permission Administration: read and write"), and the Queue tab carries the same note under what needs a person. A batch whose jobs have waited ten minutes for a machine says so on the drain and on its Queue card: which label it waits for and how many online machines carry it. The queue is given the right through its own App (`npx sipnship queue-identity`): the repository permission Administration, read and write.

A project that wants no machine kept for landing says so itself: a person sets the repository variable `CI_KEEP_RUNNER` to `never`. The queue reads it and never changes it, even when its sign-in is able to write variables: at each round of a drain and at each ten-minute look it sets and moves no label, lends nothing, publishes that no machine is kept (so neither the Queue nor the Machines list calls one kept), and its log says once "none kept for landing, because this project asked for none". The labels already on the machines are left as they are, and nothing started after the switch asks for them: every workflow asks for `pr` or `kept` only while the value is exactly `on`, so every new job takes any free machine. Jobs already waiting when it is set keep waiting for the machines they asked for; starting them again is not done here. The queue must be able to read repository variables for `never` to count: a read that fails is tried once more, and when it fails again the queue writes nothing over the value, says so once in its log ("could not read whether this project keeps machines for landing"), and keeps the labels as before for that round. The nightly audit says nothing about kept machines for such a project. `off` is not the same: it is the queue's own word for "it cannot manage the machines", and the queue turns it back `on` as soon as it can. What keeping none gives up: a batch or a deploy may then wait behind changes' own checks, since GitHub gives a free machine to whichever job has waited longest. To keep machines again, set the variable back to `on`; the queue sets the labels at its next round.

The kept machines follow the need between drains too (#2906). The drain re-reads it at the start of each round; and when no drain is owed, the frequent schedule of `queue-drain.yml` (every ten minutes) runs `sh scripts/ci/queue/keep.sh`, which reads the same counts and sets the labels the same way: all but one go back to pull requests' checks within ten minutes of nothing waiting green and no batch being in its checks, and more come back as soon as a change is green or a batch starts. It does nothing while a drain holds the queue's lock, since the drain keeps them itself. A kept machine that has been free for three minutes while pull requests' jobs wait (queued runs of CI), with no batch in its checks and no main check or deploy waiting or running, is lent: it takes the pr label back, never leaving fewer than one kept, and is kept again as soon as landing work appears, finishing the job it has (#3642). The ten-minute tick runs only when no drain is owed, so changes waiting green are then a line that is not moving and are no reason to keep more than one; a batch in its checks still keeps half. The drain's line and the Queue say how many are kept and how many are lent ("3 machines kept for landing, 2 lent to waiting checks while nothing lands"). A lent machine is never given a long job that makes a batch wait: with a main check or a deploy waiting, nothing is lent. When it first saw each kept machine free is remembered in `~/.sipnship/queue/kept-idle` (the checkout is cleaned between runs). The published state lists each free kept machine with `Kept for landing` and the time it has been free since (`keptMachines`), so the Machines list says why a machine is free while builds wait.

### The deploy takes a kept machine (#3516)

A deploy of main never waits behind pull requests' checks. While `CI_KEEP_RUNNER` is `on`, both jobs of `deploy.yml` (plan and deploy) ask for the `kept` label, which only the kept machines carry, so a landed fix goes to a machine at once instead of joining the line a pull request's `pr` jobs wait in. With the variable off or unset they take any runner, as before. A kept machine held by a batch or the drain is the one wait left; the queue keeps at least two while a batch is in its checks.

A run for a branch whose pull request merged or closed gives its place back: each landing's Deploy run, and the ten-minute look (`keep.sh`), run `scripts/ci/cancel-ended-runs.sh`, which cancels queued pull-request runs whose branch has no open pull request. A run that already has a machine is never cancelled.

## A place for the last step

This applies only where a project's own `ci.yml` asks for it in its "CI passed" job; the `ci.yml` the plugin ships does not, and with no such line nothing below changes anything. "CI passed" only reads the other jobs' results and takes about ten seconds, but on any machine it joins the same line as whole test parts, and a change that had passed everything once waited about ten minutes for it. A project that gives it a place of its own writes its `runs-on` as one expression:

```yaml
runs-on: ${{ fromJSON(vars.CI_SIGNOFF_RUNNER == 'on' && '["signoff"]' || '["self-hosted","windows"]') }}
```

While the repository variable `CI_SIGNOFF_RUNNER` is `on` the job asks for the one mark `signoff` and nothing else; off or unset it takes any machine, as before. The mark is read from that line and nowhere else: what turns the variable on asks for a runner carrying exactly the marks the line names, so the two cannot drift apart.

Who keeps the variable: SipNShip's service, where the project is connected, at each read of the runner list (every five minutes while builds run): it reads the variable afresh each time and sets it `on` only while an online runner carries the mark, `off` as soon as none does, so a sign-off never waits for a machine nobody has, whoever wrote the variable last. Its App already writes the repository's variables, so nothing more is set up. The merge queue does the same at each drain round and ten-minute look where its token may write variables, and says once, not every round, when it may not. A sign-off already queued for the place when it goes away keeps asking for it, since a job keeps the machine it asked for when it was queued; so the queue's look stops such a run and, in the same step, once the run has ended and the variable is off, starts that one job again, which then takes an ordinary machine. The queue reads such a run as being started again, never as failed, so no test part runs again; a sign-off a person stopped while the place is online is started again there at once, and a start GitHub refuses makes the queue run the whole run again, as it always has. Only a run of an open pull request at its head is touched, and never one whose tests were stopped too or one paused for a rushed change. The queue's rescue of stuck builds leaves such a sign-off to this one.

The place is not a build machine: wherever machines are counted or listed (the queue's machines online and free, the ones it keeps for landing, its published state, the nightly audit, the runner watch and the runner doctor, the session brief and the drive's plan, and on the dashboard its machines, the reason a run gives for going elsewhere, the Health tab and the setup checklist) it is left out, so an idle place never reads as a free machine while tests wait, nor as one online when every build machine is off. No other job can take it: every other job asks for a mark it does not carry (`self-hosted`, `windows`, `drive`), and the queue's own drain asks for `self-hosted` unless `QUEUE_RUNS_ON` says otherwise.

Register the place as the drive's is registered below, with its own folder and without the default labels, so it carries the one mark and no job asking for `self-hosted` or `windows` can take it. It must be a runner of its own, never the drive's, which a round holds for up to ninety minutes:

```text
.\config.cmd --unattended --url https://github.com/OWNER/REPO --token TOKEN --name signoff --labels signoff --no-default-labels --work _work --runasservice --replace
```

One runner is enough: the step takes seconds. Give it the same Defender exclusion as the drive's runner. It is measured: each run's "CI passed" job writes in its summary how many seconds after the last test's end it reached a machine, and, while the place is on, the nightly audit says how many recent runs the sign-off waited more than a minute after the tests, counting only sign-offs that ran.

## A runner for the drive

The Drive wake workflow (`.github/workflows/drive-wake.yml`) runs one drive tick when a drain finishes, a Start this round request is left, or a dispatch arrives. A tick that starts a round holds its runner while the round's agents work, up to ninety minutes, so it must never take one of the CI runners: CI would wait behind it. It runs on a runner labeled `drive`, registered for that job alone and without the default `windows` label, so no `runs-on: [self-hosted, windows]` job can pick it. One runner is enough for the rounds themselves, and a look never waits behind them: the wake is two jobs, a look (scripts only, a few seconds, on the CI runners, one at a time) and the work (this runner), so a look every ten minutes reads the board, sets right what is stalled, answers requests and says what is ready whatever agents are working (#2443). A second runner with the same labels lets a second round start beside the first; with one, that round waits for the runner, never the look.

Register it from an elevated PowerShell, as `add-runner.ps1` does, but with the labels changed and the defaults off. Get a token with `gh api -X POST repos/{owner}/{repo}/actions/runners/registration-token --jq .token`, then in a new folder (say `C:\actions-runner-drive`) after unpacking the runner:

```text
.\config.cmd --unattended --url https://github.com/OWNER/REPO --token TOKEN --name drive --labels drive --no-default-labels --work _work --runasservice --replace
```

`claude` (Claude Code) must be on the machine PATH, since the service account sees only that. The runner counts as one of the repository's runners to the doctor and the watch; the CI count rule (one per two cores) is judged on the others.

Give it the same Defender exclusion `add-runner.ps1` gives a registered runner. Registering it by hand, as above, skips the script's own exclusion step, and a folder outside `C:\actions-runner-<repo>` (the drive's is `C:\actions-runner-drive`) is not one `add-runner.ps1` finds on its own later either (#1543). In an administrator PowerShell:

```powershell
Add-MpPreference -ExclusionPath 'C:\actions-runner-drive','C:\actions-runner-drive\drive\_work'
```

The doctor (`sh scripts/ci/runner-doctor.sh`) checks every `C:\actions-runner-*` folder on the machine against Defender's exclusion list, the drive's included, and warns by name on the one still scanned, so a folder added by hand is never missed silently.

## Nobody stops the daemon

A build daemon (Gradle's, Nx's, the .NET build server) is one process for every build on the machine. On a machine that also hosts a runner, an agent that runs `gradlew --stop` from its worktree, meaning to tidy up, kills the runner's daemon mid-build, and the android job fails with "Gradle build daemon has been stopped". The `block-loose-ends` hook refuses `gradlew --stop`, `gradle --stop`, `nx reset`, `nx daemon --stop` and `dotnet build-server shutdown`. Stopping what you started means your own servers and watchers; a daemon idles out on its own. If no runner is on the machine, `DAEMON_STOP_OK=1` in front of the command says so.

## Before the first run, and after any change to the machine

1. `sh scripts/ci/runner-doctor.sh` on the machine: which bash a step gets, whether Git, Node and gh are on the machine PATH, whether the shell you are in would leak `NoDefaultCurrentDirectoryInExePath` into a runner, PowerShell's execution policy, and whether each runner is online.
2. The `Runner check` workflow from the Actions tab: Git's bash named by path, a PowerShell step, the tools the job sees, and a cmd step that says whether jobs inherited `NoDefaultCurrentDirectoryInExePath` and runs a program from the current folder by path.

## When it goes wrong anyway

The nightly `audit` workflow, on the project's own runners, comments on the issue labeled `audit` when any run has sat queued for more than ten minutes, when a runner is offline or fewer than two are online (with a fine-grained token with Administration: read as the secret `RUNNER_WATCH_TOKEN`), and when GitHub would not start a hosted run because the account's hosted minutes are used up, and says nothing otherwise. A job that must stay hosted (the smoke check, which needs a clean browser) is guarded: with the repository variable `HOSTED_MINUTES` set to `gone`, as the audit's line says, it ends as skipped, not failed, and sends no email. The merge queue also says "GitHub Actions is down, not your code" when the hosted side is the problem, so the two are never confused.

## A build machine inside the Linux this computer already has

Shell work is several times faster in Linux than in Git's shell on Windows. A computer with a Linux beside Windows (WSL) can carry one more runner inside it, and `ci.yml` sends it the test parts named in `scripts/ci/linux-parts.txt`, one part a line. Everything else keeps running on the Windows machines.

Add it with `powershell -ExecutionPolicy Bypass -File scripts\ci\add-linux-runner.ps1` from an ordinary PowerShell (`-Check` first says what the Linux lacks and changes nothing). Node and the GitHub command line must already be in that Linux: the script installs nothing and never asks for root. It gets the registration token with `gh` on the Windows side and hands it over in the environment, so the Linux never holds a sign-in of its own (a job uses the token GitHub gives that job). The runner lives under the Linux user's home and carries the labels `self-hosted,linux,x64,linux-build`; its name follows the Windows runners' ("garden-7").

It starts by itself and stays up without root or systemd: a Windows scheduled task, "SipNShip Linux runner NAME", starts the runner's launcher (`start.sh` in the runner folder, which runs `run.sh`) through `wsl.exe` inside `conhost.exe --headless`, so no window shows on the desktop, when this Windows user signs in, and restarts it when it ends; WSL stays awake while that process runs. With no window to read, the runner's output goes to `runner.log` in its folder (in the Linux, `~/actions-runner-REPO/NAME/runner.log`), cut to its last 200 KB at each start and every ten minutes. A machine made before this has the visible kind of task: `add-linux-runner.ps1 -Check` says so, and `-TaskOnly -Name NAME` replaces it with the hidden one. The one thing it cannot do without a stored password is start before anyone has signed in; the Windows runners are services and do. A computer that restarts unattended needs automatic sign-in for this machine to come back; while it is away, every part runs on the Windows machines.

The choice is made when a run starts (`scripts/ci/linux-machine.sh`): the classify job, and the gate on main, read the runners with the queue's token and send the listed parts to a runner with the label `linux-build` only while one is online and idle. With none, with no list, or with no token that can read the runners, every part runs where it always ran and nothing waits. The Linux job is named "tests" like the other, so a part's check keeps its name, "tests (shell-3)". A project with no such machine changes nothing and does nothing.

The quick checks (the `checks` job) can take the same road: name `checks` on a line of `scripts/ci/linux-parts.txt` and the classify job, which already reads the runners once as a run starts, answers for it too (`sh scripts/ci/linux-machine.sh placed checks`). The `checks` job then waits only on classify, a few seconds, and runs on the Linux machine with the same steps and the same names; with no machine online, no such line or no token that can read the runners, it runs on the usual machines as before. Its steps run through `bash` there and through Git's bash on Windows, chosen by the same answer. The usual way stays the fallback for every run, so a Linux that is away costs nothing but the old speed.

The sign-off, which only reads each part's result and posts "CI passed", can take the same road: name `signoff` on a line of the list. It is placed when the line sends it, to a free Linux machine or a free Windows one, and never counted as a test part, so it never appears in a change's run or on main's matrix. A change whose parts all passed then has its sign-off sent at once, even while every Windows machine is busy with tests. A project that already has the list adds the line by hand; with no Linux machine online nothing changes.
