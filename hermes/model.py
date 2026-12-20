"""The model a Hermes hand-off will run on, read the way Hermes reads it, so the agent-model rule can judge it.

Hermes' delegate_task has no model field of its own (read from the installed Hermes: its schema is goal, context, tasks and
a few switches; "children inherit the parent model unless pinned via delegation.model in config.yaml"). So a helper's model is,
in the order Hermes uses: one the call names (a `model` key on the call or its task, taken if a Hermes version offers it),
else `delegation.model` in the profile's config.yaml, else the profile's own `model.default`, which a helper inherits.
Nothing named in any of those places means the helper runs on whatever default the builder's setup has, and the rule refuses.
"""
import json
import os
import re


def _config_path():
    home = os.environ.get("HERMES_HOME", "")
    if not home:
        try:
            from hermes_constants import get_hermes_home
            home = str(get_hermes_home())
        except Exception:
            home = os.path.join(os.path.expanduser("~"), ".hermes")
    return os.path.join(home, "config.yaml")


def _section(text, name):
    """The indented lines under a top-level `name:` key, as one string (a small reader, for a computer with no YAML module)."""
    found = re.search(rf"(?m)^{name}:[ \t]*\r?\n((?:[ \t]+.*\r?\n?|[ \t]*\r?\n)+)", text)
    return found.group(1) if found else ""


def _value(block, key):
    found = re.search(rf"(?m)^[ \t]+{key}:[ \t]*(.*?)[ \t]*\r?$", block)
    return found.group(1).strip().strip("'\"") if found else ""


def from_config():
    """(the delegation model, else the profile's own model), from the profile's config.yaml; '' when none is named."""
    try:
        with open(_config_path(), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return ""
    try:
        data = json.loads(text)  # a profile SipNShip makes is JSON, which is YAML
    except ValueError:
        try:
            import yaml
            data = yaml.safe_load(text)
        except Exception:
            data = None
    if isinstance(data, dict):
        delegation = data.get("delegation") if isinstance(data.get("delegation"), dict) else {}
        model = data.get("model")
        own = model.get("default") if isinstance(model, dict) else model
        return str(delegation.get("model") or own or "").strip()
    return _value(_section(text, "delegation"), "model") or _value(_section(text, "model"), "default")


def named(call, args):
    """The model one task of a hand-off runs on, or ''. `call` is the task's own arguments, `args` the whole call's."""
    for where in (call, args):
        if isinstance(where, dict) and str(where.get("model") or "").strip():
            return str(where["model"]).strip()
    return from_config()
