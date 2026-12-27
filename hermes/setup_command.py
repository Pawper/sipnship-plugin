"""`hermes sipnship setup`: one command that puts SipNShip's rules, tools and skills in a builder's own Hermes profile."""
import os
import subprocess

PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))


def _words():
    return "Puts SipNShip's rules, tools and skills in a Hermes profile of yours (the default one unless you name another)."


def _arguments(parser):
    sub = parser.add_subparsers(dest="sipnship_command")
    one = sub.add_parser("setup", help=_words())
    one.add_argument("--profile", default="default", help="the Hermes profile to set up")


def _run(args, run=subprocess.run):
    if getattr(args, "sipnship_command", None) != "setup":
        print("Say what to do: hermes sipnship setup")
        return 1
    done = run(["node", os.path.join(PLUGIN, "console", "cli.js"), "hermes-install", args.profile],
               capture_output=True, text=True, timeout=300)
    print((done.stdout or "").strip() or "SipNShip could not set up this profile. " + ((done.stderr or "").strip().splitlines() or [""])[-1])
    return done.returncode


def register(ctx, rounds, run=subprocess.run):
    """Never in SipNShip's own profile for rounds, and nothing on a Hermes too old to take a command."""
    add = getattr(ctx, "register_cli_command", None)
    if add is None or rounds:
        return
    add("sipnship", _words(), _arguments, lambda args: _run(args, run))
