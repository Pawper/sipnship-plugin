"""The skills this plugin brings, so a builder's Hermes lists them with no folder to set up."""
import os

PLUGIN = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))


def register(ctx, rounds):
    """Never in SipNShip's own profile for rounds, which carries no skill, and nothing on a Hermes too old to take one."""
    add = getattr(ctx, "register_skill", None)
    path = os.path.join(PLUGIN, "skills", "hermes-project-drive", "SKILL.md")
    if add is None or rounds or not os.path.exists(path):
        return
    add("project-drive", path, "Read the SipNShip board, propose what to do next, and start what is ready.")
