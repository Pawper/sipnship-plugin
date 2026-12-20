"""Every Hermes tool, and what SipNShip's rules do with it: judged by a hook (MAPPED), refused with a plain reason (REFUSED), or
allowed on purpose (ALLOWED). tests/hermes-tools-cases.py fails when a tool of the pinned Hermes is in none of the three, or
when the Hermes on the machine has a tool this list has not been read against.

PINNED: the Hermes the names were read from (its registry, its schemas and its sending code). A newer Hermes is read again
and this list changed in the same pull request.
"""
PINNED = "Hermes canary v0.23.6"

# Mapped by events() in __init__.py to the Claude Code tool call a hook already judges.
MAPPED = {
    "terminal": "Bash",
    "process": "Bash (text typed into a running shell)",
    "process_manage": "Bash (text typed into a running shell)",
    "write_file": "Write",
    "patch": "Edit, and a deletion as rm",
    "delegate_task": "Agent (the agent-model rule)",
}

_SENDS = "This would send something out or change the world beyond this project on the builder's behalf, which SipNShip's rules leave to the builder. Ask the builder to do it."
_CLICKS = "A browser or app driven by an agent can sign in, buy or send as the builder, and SipNShip's rules cannot read what a click does. Ask the builder to do it."
REFUSED = {
    "execute_code": "SipNShip's rules cannot read code run this way. Use the terminal and file tools.",
    "send_message": _SENDS,
    "message_agent": _SENDS,
    "react_to_message": _SENDS,
    "cronjob": "A scheduled job runs later with no one watching, outside the rules. Ask the builder to set it up.",
    "cronjob_manage": "A scheduled job runs later with no one watching, outside the rules. Ask the builder to set it up.",
    "manage_connections": "Connecting or changing an account is the builder's to do, not an agent's. Ask the builder to do it.",
    "manage_catalog": "Adding a connector changes what an agent can reach, which is the builder's to decide. Ask the builder to do it.",
    "skill_manage": "A skill an agent writes changes how every later agent behaves, and SipNShip's rules cannot read it. Ask the builder to add it.",
    "computer_use": _CLICKS,
    "browser_cdp": _CLICKS,
    "browser_dialog": _CLICKS,
    "browser_exec": _CLICKS,
    "browser_vault": "A browser vault holds the builder's sign-ins, which an agent here never uses. Ask the builder to do it.",
    "browser_harness": _CLICKS,
    "browser_navigate": _CLICKS,
    "browser_click": _CLICKS,
    "browser_type": _CLICKS,
    "browser_press": _CLICKS,
    "browser_scroll": _CLICKS,
    "browser_back": _CLICKS,
    "browser_snapshot": _CLICKS,
    "browser_console": _CLICKS,
    "browser_get_images": _CLICKS,
    "browser_vision": _CLICKS,
}
PREFIX_REFUSED = {
    "mcp__": "A tool from an outside server reaches things SipNShip's rules cannot read. Ask the builder to do it, or to let it be used.",
    "browser_": _CLICKS,
}

# Allowed on purpose: each only reads, keeps to this session, drives the builder's own app window, or is SipNShip's own.
ALLOWED = {
    "read_file", "search_files", "clarify", "memory", "session_search", "todo_list", "skill_view", "skills_list",
    "web_search", "web_extract", "x_search", "vision_analyze", "video_analyze", "image_generate", "video_generate",
    "text_to_speech", "file_issue", "desktop_project",
    "annotate_preview", "close_terminal", "desktop_preview", "drive_preview", "focus_pane", "gui_tour", "read_terminal",
    "read_window_below", "set_theme", "setup_beat", "show_tip",
    "kanban_attach", "kanban_attach_url", "kanban_attachments", "kanban_block", "kanban_comment", "kanban_complete",
    "kanban_create", "kanban_heartbeat", "kanban_link", "kanban_list", "kanban_request_changes", "kanban_request_review",
    "kanban_schedule", "kanban_show", "kanban_unblock",
}


def pinned_tools():
    return sorted(set(MAPPED) | set(REFUSED) | ALLOWED)


def refusal(tool_name):
    """In plain words why this tool is not done, or None."""
    name = str(tool_name or "")
    if name in REFUSED:
        return REFUSED[name]
    for prefix, why in PREFIX_REFUSED.items():
        if name.startswith(prefix) and name not in ALLOWED and name not in MAPPED:
            return why
    return None
