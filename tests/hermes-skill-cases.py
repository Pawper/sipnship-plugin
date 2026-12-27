"""The skill the Hermes plugin brings: listed for the builder's own Hermes, never in SipNShip's profile for rounds."""
import importlib.util
import os
import sys

sys.dont_write_bytecode = True
PLUGIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
spec = importlib.util.spec_from_file_location("sipnship_under_test", os.path.join(PLUGIN, "hermes", "skills.py"))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

got = []


class Ctx:
    def register_skill(self, name, path, description=""):
        got.append((name, os.path.isfile(path), bool(description)))


m.register(Ctx(), False)
print("listed=" + ("ok" if got == [("project-drive", True, True), ("project-status", True, True)] else repr(got)))

got.clear()
m.register(Ctx(), True)
print("rounds-none=" + ("ok" if not got else repr(got)))

m.register(object(), False)
print("older-hermes=ok")

with open(os.path.join(PLUGIN, "hermes", "plugin.yaml"), encoding="utf-8") as f:
    print("label=" + ("ok" if "\nlabel: SipNShip\n" in f.read().replace("\r", "") else "missing"))

# `hermes sipnship setup`: a command for the builder's own Hermes, never in the profile for rounds.
import types

cs = importlib.util.spec_from_file_location("sipnship_setup_under_test", os.path.join(PLUGIN, "hermes", "setup_command.py"))
c = importlib.util.module_from_spec(cs)
cs.loader.exec_module(c)
cmds = []


class CmdCtx:
    def register_cli_command(self, name, help, setup_fn, handler_fn):
        cmds.append((name, bool(help), callable(setup_fn), callable(handler_fn)))


c.register(CmdCtx(), False)
c.register(CmdCtx(), True)
c.register(object(), False)
print("command=" + ("ok" if cmds == [("sipnship", True, True, True)] else repr(cmds)))
ran = []
import contextlib, io
with contextlib.redirect_stdout(io.StringIO()):
    c._run(types.SimpleNamespace(sipnship_command="setup", profile="maya"), lambda a, **k: ran.append(a) or types.SimpleNamespace(stdout="", stderr="", returncode=0))
print("runs=" + ("ok" if ran and ran[0][-2:] == ["hermes-install", "maya"] else repr(ran)))
