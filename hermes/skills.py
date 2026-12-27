"""The skills this plugin brings, so a builder's Hermes lists them with no folder to set up."""
import os

PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))

SKILLS = [
    ("project-drive", "hermes-project-drive", "Read the SipNShip board, propose what to do next, and start what is ready."),
    ("project-status", "hermes-project-status", "Say where each piece of work stands, in plain words."),
]


def register(ctx, rounds):
    """Never in SipNShip's own profile for rounds, which carries no skill, and nothing on a Hermes too old to take one."""
    add = getattr(ctx, "register_skill", None)
    if add is None or rounds:
        return
    for name, folder, words in SKILLS:
        path = os.path.join(PLUGIN, "skills", folder, "SKILL.md")
        if os.path.exists(path):
            add(name, path, words)
