#!/bin/sh
# The Linux half of adding a build machine inside a Linux this computer already has (WSL's Ubuntu): installs a
# self-hosted runner under the signed-in Linux user's own home, with no root, and registers it. Run it by
# scripts/ci/add-linux-runner.ps1, which gets the one-hour registration token on the Windows side and hands it
# over in the environment (RUNNER_TOKEN, never on a command line and never printed) and makes the machine start
# by itself; this file is that script's inside half and can also be run by hand where there is no Windows.
#
#   sh scripts/ci/add-linux-runner.sh --check
#       says what is missing (Node, git, curl, tar, jq, the libraries the runner needs) and changes nothing
#   RUNNER_TOKEN=... sh scripts/ci/add-linux-runner.sh --repo OWNER/REPO --name NAME [--labels A,B] [--no-default-labels] [--root DIR]
#       downloads the current runner into DIR/NAME (default ~/actions-runner-REPO/NAME), registers it with the
#       labels self-hosted,linux,x64,linux-build (the label ci.yml's Linux job asks for), and writes its .env
#
# It installs no package and never asks for root: a tool that is missing is named and the script stops, so
# the person who owns the machine installs it the way they choose (an apt package, or the official tarballs
# into ~/.local, which this script puts first on the runner's PATH). It never copies a sign-in into the Linux:
# a job uses the token GitHub gives that job. To start the runner and keep it up, see add-linux-runner.ps1
# (without systemd the runner's own run.sh is the process; with it, WSL stays awake while that process runs).
set -u
mode=install; repo=; name=; labels=self-hosted,linux,x64,linux-build; root=; only=
while [ $# -gt 0 ]; do
  case "$1" in
    --check) mode=check ;;
    --start-script) mode=start; root=$2; shift ;;
    --write-start) mode=write-start; root=$2; shift ;;
    --repo) repo=$2; shift ;;
    --name) name=$2; shift ;;
    --labels) labels=$2; shift ;;
    --no-default-labels) only=--no-default-labels ;;
    --root) root=$2; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# The tools the runner's jobs use come first from the user's own folders, so a tarball install in ~/.local counts.
PATH="$HOME/.local/bin:$HOME/.local/node/bin:$PATH"; export PATH

# The launcher the Windows task runs (pure: prints it, touches nothing; --start-script DIR shows it). The task
# has no window, so the runner's output goes to runner.log in DIR, kept to its last 200 KB: trimmed at each start
# and every ten minutes while it runs. It sets a clean Linux PATH (the user's folders first, none of the Windows
# folders WSL adds, so Node and gh in ~/.local are found by a job) and runs run.sh as a child, so the trimmer ends with it.
start_script() {
  printf '#!/bin/sh\n'
  printf 'PATH=%s:%s:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\nexport PATH\n' "$HOME/.local/bin" "$HOME/.local/node/bin"
  # Every job here is headless (#4503): no session bus and no display, so nothing a job starts can ask the desktop's
  # keyring for a key and draw a prompt on the owner's screen through WSLg.
  printf 'unset DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY\n'
  printf 'cd "%s" || exit 1\n' "$1"
  # A job's temporary files go under the job's own work folder, which the runner empties between jobs, never the
  # machine's shared /tmp (a memory disk with a fixed number of file slots that filled and failed every check, #5050).
  printf 'TMPDIR="%s/_work/_temp"; export TMPDIR\nmkdir -p "$TMPDIR"\n' "$1"
  cat <<'LAUNCHER'
log=runner.log
trim() { [ -f "$log" ] && [ "$(wc -c < "$log")" -gt 200000 ] && { tail -c 200000 "$log" > "$log.new" && cat "$log.new" > "$log"; rm -f "$log.new"; }; return 0; }
trim
( while sleep 600; do trim; done ) >/dev/null 2>&1 </dev/null &
trimmer=$!
./run.sh >> "$log" 2>&1
code=$?
kill "$trimmer" 2>/dev/null
exit "$code"
LAUNCHER
}
if [ "$mode" = start ]; then start_script "$root"; exit 0; fi
if [ "$mode" = write-start ]; then
  # Remakes the launcher of a runner already installed (the task-only path): a new file moved over the old one, so a
  # runner running the old launcher right now is not cut off.
  [ -d "$root" ] || { echo "No runner folder at $root." >&2; exit 1; }
  start_script "$root" > "$root/start.sh.new" && chmod +x "$root/start.sh.new" && mv "$root/start.sh.new" "$root/start.sh" || exit 1
  echo "Launcher written: $root/start.sh (log: $root/runner.log)"; exit 0
fi

missing=
need() { command -v "$1" >/dev/null 2>&1 || missing="$missing $1"; }
for t in git curl tar jq node; do need "$t"; done
# GitHub's command line is used by the scripts of the jobs; its own sign-in is never copied here.
command -v gh >/dev/null 2>&1 || missing="$missing gh"
libicu=$(ldconfig -p 2>/dev/null | grep -c 'libicu') || libicu=0
[ "$libicu" -gt 0 ] || missing="$missing libicu(the runner's own dependency)"

if [ "$mode" = check ]; then
  echo "Linux: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}"), user $(id -un), $(uname -m)"
  echo "Node: $(command -v node >/dev/null 2>&1 && node -v || echo missing)"
  echo "gh: $(command -v gh >/dev/null 2>&1 && gh --version | head -1 || echo missing)"
  # A machine whose launcher is the old kind lets its jobs reach the desktop; the task-only run remakes it.
  for l in "$HOME"/actions-runner-*/*/start.sh; do
    [ -f "$l" ] || continue
    if grep -q 'unset DBUS_SESSION_BUS_ADDRESS' "$l"; then echo "Launcher $l: headless."
    else echo "Launcher $l is the old one: its jobs can pop a keyring prompt on the desktop. Run add-linux-runner.ps1 with -TaskOnly -Name $(basename "$(dirname "$l")") to remake it."; fi
  done
  if [ -n "$missing" ]; then echo "Missing:$missing"; exit 1; fi
  echo "Nothing missing: the runner can be added."; exit 0
fi

[ -n "$missing" ] && { echo "Not added: this Linux lacks:$missing. Install them (nothing here installs for you), then run this again." >&2; exit 1; }
[ -n "$repo" ] && [ -n "$name" ] || { echo "usage: RUNNER_TOKEN=... sh add-linux-runner.sh --repo OWNER/REPO --name NAME" >&2; exit 2; }
[ -n "${RUNNER_TOKEN:-}" ] || { echo "RUNNER_TOKEN is not set: add-linux-runner.ps1 gets it and hands it over." >&2; exit 2; }
[ -n "$root" ] || root="$HOME/actions-runner-${repo#*/}"
dir="$root/$name"
[ ! -f "$dir/.runner" ] || { echo "A runner is already configured in $dir. Pick another --name." >&2; exit 1; }
mkdir -p "$dir" || exit 1

url=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r '.assets[] | select(.name | test("^actions-runner-linux-x64-[0-9.]+[.]tar[.]gz$")) | .browser_download_url' | head -1)
[ -n "$url" ] || { echo "Could not find the Linux runner download in the latest release." >&2; exit 1; }
echo "Downloading $(basename "$url") to $dir"
curl -fsSL -o "$dir/runner.tar.gz" "$url" && tar -xzf "$dir/runner.tar.gz" -C "$dir" || { echo "Could not download or unpack the runner." >&2; exit 1; }
mv "$dir/runner.tar.gz" "$dir/runner.tar.gz.downloaded"

# Nothing a runner starts may wait for a sign-in prompt.
printf 'GIT_TERMINAL_PROMPT=0\n' >> "$dir/.env"
cd "$dir" || exit 1
./config.sh --unattended --url "https://github.com/$repo" --token "$RUNNER_TOKEN" --name "$name" \
  --labels "$labels" $only --work _work --replace >/dev/null || { echo "The runner could not register (config.sh failed)." >&2; exit 1; }
start_script "$dir" > "$dir/start.sh"
chmod +x "$dir/start.sh"
echo "Runner $name is registered in $dir. Start it with: $dir/start.sh"
