"""The installed Hermes's own code, asked in a throwaway home with a planted fake root and fake keys. Prints one line per case.

Arguments: LAYOUT (builders | ours), HERMES_AGENT_DIR (the installed Hermes's folder, for its code), REAL_HERMES_DIR (the
builder's own Hermes folder, which must not be touched). No model call, no network (any attempt fails), nothing written in the
builder's Hermes folder, and its real sign-in file is never opened: the account's home, the data folders and Hermes's home are all
moved into a throwaway folder before Hermes's code is imported, and an audit hook fails the run if anything but Hermes's own code is
opened under the builder's folder.

  builders: the profile sits under the (throwaway) native Hermes folder, where Hermes finds the root's sign-ins: the control.
  ours:     SipNShip's own root, outside it, as a round uses.
"""
import json
import os
import socket
import sys
import tempfile

layout, agent_dir, real_dir = sys.argv[1], sys.argv[2], os.path.realpath(sys.argv[3])
tmp = os.path.realpath(tempfile.mkdtemp(prefix="sns-real-"))
touched = []
code_dirs = [os.path.realpath(agent_dir)]


def audit(event, args):
    if event == "open" and args and isinstance(args[0], (str, bytes, os.PathLike)):
        try:
            p = os.path.realpath(os.fsdecode(args[0]))
        except Exception:
            return
        if p.startswith(real_dir) and not any(p.startswith(c) for c in code_dirs):
            touched.append(p)


sys.addaudithook(audit)
os.environ.update({"USERPROFILE": tmp, "HOME": tmp, "LOCALAPPDATA": os.path.join(tmp, "Local"), "APPDATA": os.path.join(tmp, "Roaming")})
for k in list(os.environ):
    if k.endswith(("_API_KEY", "_TOKEN")) or k in ("HERMES_HOME", "SIPNSHIP_EXPECT_KEY"):
        del os.environ[k]
native = os.path.join(tmp, "Local", "hermes")
root = native if layout == "builders" else os.path.join(tmp, "Local", "sipnship", "hermes-rounds")
home = os.path.join(root, "profiles", "sipnship-rounds")
os.makedirs(home)
os.makedirs(native, exist_ok=True)
os.environ["HERMES_HOME"] = home
planted = {"version": 1, "providers": {}, "credential_pool": {
    "openrouter": [{"id": "or1", "label": "or", "auth_type": "api_key", "priority": 0, "source": "manual", "access_token": "FAKE-OPENROUTER"}],
    "nebius-token-factory": [{"id": "nb1", "label": "nb", "auth_type": "api_key", "priority": 0, "source": "manual", "access_token": "FAKE-NEBIUS-PLANTED"}]}}
with open(os.path.join(native, "auth.json"), "w") as f:  # the BUILDER's root, in the throwaway account
    json.dump(planted, f)
with open(os.path.join(home, "config.yaml"), "w") as f:
    json.dump({"model": {"default": "qwen3.5-64k:9b", "provider": "ollama", "base_url": "http://127.0.0.1:11434/v1", "context_length": 64000},
               "fallback_providers": [], "plugins": {"enabled": []}}, f)
sys.path.insert(0, agent_dir)
from hermes_constants import get_default_hermes_root, get_hermes_home  # noqa: E402

for name, p in (("home", get_hermes_home()), ("root", get_default_hermes_root())):
    if not os.path.realpath(str(p)).startswith(tmp):
        print(f"abort=Hermes's {name} is outside the throwaway: {p}")
        sys.exit(3)


def no_network(*_a, **_k):
    raise OSError("network blocked by the test")


socket.socket.connect = no_network
socket.create_connection = no_network


def case(name, ok, got=None):
    print(f"{name}={'ok' if ok else repr(got)}")


def pool(provider):
    from agent.credential_pool import load_pool
    return sorted({str(getattr(e, "access_token", "")) for e in load_pool(provider).entries()} - {""})


def resolve(requested, **env):
    from hermes_cli.runtime_provider import resolve_runtime_provider
    os.environ.update(env)
    try:
        return resolve_runtime_provider(requested=requested)
    except Exception as e:
        return {"error": type(e).__name__}
    finally:
        for k in env:
            os.environ.pop(k, None)


case("throwaway-is-hermes-home-and-root", True)
fakes = ("FAKE-OPENROUTER", "FAKE-NEBIUS-PLANTED")
local = resolve("ollama")
chosen = resolve("nebius-token-factory", NEBIUS_API_KEY="FAKE-CHOSEN")
unkeyed = resolve("nebius-token-factory")
if layout == "builders":
    # the control: here Hermes does find the planted sign-ins, and they beat the chosen key, so the test can tell
    case("control-the-root-fallback-finds-them", pool("openrouter") == ["FAKE-OPENROUTER"] and pool("nebius-token-factory") == ["FAKE-NEBIUS-PLANTED"], [pool("openrouter"), pool("nebius-token-factory")])
    case("control-a-hosted-choice-gets-the-plants-not-its-own", chosen.get("api_key") == "FAKE-NEBIUS-PLANTED", chosen.get("api_key"))
else:
    case("our-root-finds-no-saved-sign-in", pool("openrouter") == [] and pool("nebius-token-factory") == [], [pool("openrouter"), pool("nebius-token-factory")])
    case("local-finds-none-and-stays-on-this-computer", local.get("base_url") == "http://127.0.0.1:11434/v1" and not any(x in json.dumps(local, default=str) for x in fakes), {k: v for k, v in local.items() if k != "api_key"})
    case("hosted-finds-only-the-chosen-key", chosen.get("api_key") == "FAKE-CHOSEN" and chosen.get("provider") == "nebius-token-factory", {k: v for k, v in chosen.items() if k != "api_key"})
    case("hosted-without-its-key-finds-none", unkeyed.get("error") == "AuthError" and not any(x in json.dumps(unkeyed, default=str) for x in fakes), unkeyed.get("error"))
    case("our-root-stays-empty", not os.path.exists(os.path.join(root, "auth.json")), os.listdir(root))
case("builders-own-folder-never-opened", not touched, touched[:3])
