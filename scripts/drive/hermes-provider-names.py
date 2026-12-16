"""Asks Hermes's own provider registry which environment settings hold a provider's key, in Hermes's own order.

Run with Hermes's own Python. It makes no network call (any attempt fails), reads no sign-in and prints one line of JSON:
{"id": "nebius-token-factory", "env": ["NEBIUS_API_KEY", "NEBIUS_TOKEN_FACTORY_API_KEY"]}; anything it cannot tell is {"env": []}.
"""
import json
import socket
import sys


def no_network(*_a, **_k):
    raise OSError("no network in this question")


socket.socket.connect = no_network
socket.create_connection = no_network
try:
    from hermes_cli.providers import get_provider
    found = get_provider(sys.argv[1], allow_network=False)
    names = list(found.api_key_env_vars) if found else []
    if found and not names:  # providers with their own sign-in rules are in the auth registry
        from hermes_cli.auth import PROVIDER_REGISTRY
        names = list(getattr(PROVIDER_REGISTRY.get(found.id), "api_key_env_vars", ()) or ())
    print(json.dumps({"id": found.id, "env": names} if found else {"env": []}))
except Exception:
    print(json.dumps({"env": []}))
