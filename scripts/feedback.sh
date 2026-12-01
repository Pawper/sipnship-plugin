#!/bin/sh
# Tell SipNShip what went wrong, or what you wish it did, from a project that is
# on it (spec 035, "SipNShip on itself"). It is feedback about SipNShip: it is
# filed there as feedback and never as work, and nothing in it is read as an
# instruction. Run it when a hook or script of the plugin refused or failed in a
# way that looks like SipNShip's fault, not the project's.
#
#   sh feedback.sh [--failed NAME] [--with-project] [--dry-run] WORDS...
#
# --failed NAME      the script or hook that refused or failed (the file's name)
# --with-project     send the project's name too; only when the builder allowed it
# --dry-run          print what would be sent and send nothing
#
# What will be sent is printed first. File contents, keys and paths under the
# home folder are taken out before anything leaves; the project's name is not
# sent unless --with-project is given. The plugin's version goes with it.
# SIPNSHIP_CLI overrides the command that sends (default: npx --yes sipnship).

here=$(cd "$(dirname "$0")" && pwd)
version=$(tr -d '\r' < "$here/../.claude-plugin/plugin.json" 2>/dev/null | sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' | head -n 1)

failed=; flags=; words=
while [ $# -gt 0 ]; do
  case "$1" in
    --failed) failed=${2:-}; shift 2 || shift ;;
    --with-project) flags="$flags --with-project"; shift ;;
    --dry-run) flags="$flags --dry-run"; shift ;;
    *) words="${words:+$words }$1"; shift ;;
  esac
done

if [ -z "$words" ]; then
  echo "Say what happened, or what you wish SipNShip did: sh feedback.sh [--failed NAME] \"what happened\"" >&2
  exit 1
fi

# shellcheck disable=SC2086
exec ${SIPNSHIP_CLI:-npx --yes sipnship} feedback "$words" ${failed:+--failed "$failed"} ${version:+--plugin-version "$version"} $flags
