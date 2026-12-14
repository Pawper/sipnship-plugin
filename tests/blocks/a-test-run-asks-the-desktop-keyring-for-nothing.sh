section 'a test run asks the desktop keyring for nothing'
# On a Linux build machine under WSL a browser or gh that finds a session bus asks the desktop keyring for a key;
# with no keyring made it draws a "choose password for new keyring" window over the owner's screen (#4503). So a run
# starts headless: no bus, no display, gh's folder inside the run. Maya's rooftop-garden app has a screen "home".
eq "the run has no session bus" "" "${DBUS_SESSION_BUS_ADDRESS:-}"
eq "the run has no display" "" "${DISPLAY:-}"
eq "the run has no wayland display" "" "${WAYLAND_DISPLAY:-}"
eq "gh looks for its sign-in inside the run's own folder" "$SUITE_TMP_ROOT/no-gh-config" "${GH_CONFIG_DIR:-}"
kr_sd="$root/templates/scripts/design/screens-diff.mjs"
eq "the screen renderer keeps the browser off the keyring" "1" "$(grep -c -F -- "'--password-store=basic'" "$kr_sd")"
eq "the screen renderer hands the browser no bus or display" "1" "$(grep -c -F "'DBUS_SESSION_BUS_ADDRESS', 'DISPLAY', 'WAYLAND_DISPLAY'" "$kr_sd")"
# The real check, where there is a keyring daemon to watch and a browser to run: one render adds no "prompting failed" line.
kr_count() { journalctl --user -u gnome-keyring-daemon --no-pager 2>/dev/null | grep -c 'prompting failed'; }
kr_browser=$(node "$kr_sd" --browser 2>/dev/null)
if ! command -v journalctl >/dev/null 2>&1 || ! command -v gnome-keyring-daemon >/dev/null 2>&1; then
  printf 'skipped: no keyring daemon here (nothing to watch)\n'
elif [ -z "$kr_browser" ]; then
  printf 'skipped: no browser found (nothing to ask the keyring)\n'
else
  kr_fx="$root/tests/fixtures/screens-diff"
  kr_url=$(cd "$kr_fx" && pwd -W 2>/dev/null || pwd)
  kr_out="$SUITE_TMP_ROOT/keyring-watch"; mkdir -p "$kr_out"
  kr_before=$(kr_count)
  node "$kr_sd" home "$kr_fx/mocks/home.html" "file:///${kr_url#/}/mocks/home.html" "$kr_out" >/dev/null 2>&1
  sleep 2
  eq "a render adds no prompt to the keyring daemon's journal" "$kr_before" "$(kr_count)"
fi
