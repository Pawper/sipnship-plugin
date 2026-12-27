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
