"""A `#NUMBER` in a reply that waits on the builder becomes a link to its review. Done in software, never by the model.

Which numbers wait, and where each one's review is, come only from what the `asks` tool returned in the same
conversation: its text gives each waiting item a line "Issue N on GitHub" (or "Pull request N on GitHub") and a line
"Review it: ADDRESS". An item that was answered has no such line, so it is never linked.
"""
import json
import re

_waiting = {}  # session id -> {number: address of its review}
_BLOCK_NUMBER = re.compile(r"(?m)^(?:Issue|Pull request) (\d+) on GitHub\s*$")
_REVIEW = re.compile(r"(?m)^Review it: (https?://\S+)\s*$")
_LEFT_ALONE = re.compile(r"(\[[^\]\n]*\]\([^)\n]*\)|https?://\S+|`[^`\n]*`)")  # links, addresses and code stay as written
_NUMBER = re.compile(r"(?<![\w/&\[])#(\d+)\b")
_ASKS = re.compile(r"(?:^|[_.:/-])asks$")


def is_asks(tool_name):
    return bool(_ASKS.search(str(tool_name or "")))


def read(tool_name, result, session_id):
    """After an asks call: keep each waiting item's number and the address of its review."""
    if not is_asks(tool_name) or not isinstance(result, str):
        return
    text = result
    try:  # a result may arrive wrapped as {"result": "..."}
        wrapped = json.loads(result)
        if isinstance(wrapped, dict) and isinstance(wrapped.get("result"), str):
            text = wrapped["result"]
    except ValueError:
        pass
    waiting = {}
    for block in text.split("\n\n"):
        number, address = _BLOCK_NUMBER.search(block), _REVIEW.search(block)
        if number and address:
            waiting[int(number.group(1))] = address.group(1)
    _waiting[session_id or ""] = waiting


def linked(text, session_id):
    """The reply with each waiting number linked, or None when nothing changes."""
    waiting = _waiting.get(session_id or "")
    if not waiting:
        return None

    def link(match):
        address = waiting.get(int(match.group(1)))
        return f"[#{match.group(1)}]({address})" if address else match.group(0)

    pieces = _LEFT_ALONE.split(str(text))
    out = "".join(piece if i % 2 else _NUMBER.sub(link, piece) for i, piece in enumerate(pieces))
    return out if out != text else None


def after_tool(tool_name=None, result=None, session_id="", **_):
    """Hermes' transform_tool_result hook: learns from an asks call and changes nothing."""
    read(tool_name, result, session_id)
    return None


def after_reply(response_text="", session_id="", **_):
    """Hermes' transform_llm_output hook: the reply with its waiting numbers linked, or None."""
    return linked(response_text, session_id)
