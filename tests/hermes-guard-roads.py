"""Every road a Python program has to the network, tried against the runner's network guard (scripts/drive/hermes-run.py).

No Hermes, no model, no real network: the "model" is a listener in a child program on this computer, and every refused address is
203.0.113.9 (a documentation address that routes nowhere) or a name that is never looked up, because the guard refuses first.
Prints one `name=ok` per road; a road that is not refused (or one that should be let through and is not) prints its name with what happened.

Run with any Python 3.8+; the roads that exist only on Windows (asyncio's proactor loop) print ok on another system, which has no such road.
Usage: python hermes-guard-roads.py WORKDIR
"""
import asyncio
import importlib.util
import json
import os
import socket
import subprocess
import sys
import time

sys.dont_write_bytecode = True  # loading the runner must leave no bytecode folder in the checkout
work = sys.argv[1]
os.makedirs(work, exist_ok=True)
HERE = os.path.dirname(os.path.abspath(__file__))

# What a program could have kept from before the guard was put on: a plain reference to the real functions.
kept_connect = socket.socket.connect
kept_sendto = socket.socket.sendto
kept_getaddrinfo = socket.getaddrinfo

spec = importlib.util.spec_from_file_location("sipnship_run", os.path.join(HERE, "..", "scripts", "drive", "hermes-run.py"))
run = importlib.util.module_from_spec(spec)
spec.loader.exec_module(run)
record = os.path.join(work, "record.jsonl")
run.job = {"record": record}

LISTENER = "import socket,sys\ns=socket.socket();s.bind(('127.0.0.1',0));s.listen(50)\nprint(s.getsockname()[1],flush=True)\nwhile True:\n    c,_=s.accept()\n"
kids = []


def listener():
    p = subprocess.Popen([sys.executable, "-I", "-c", LISTENER], stdout=subprocess.PIPE, text=True)
    kids.append(p)
    return int(p.stdout.readline())


model_port, other_port = listener(), listener()
guard = run.new_guard()
guard.allow("localhost", model_port, True)

said = {}
refused_before = 0


def say(name, yes, got=None):
    said[name] = True
    print(f"{name}={'ok' if yes else 'NOT-OK ' + json.dumps(got, default=str)}", flush=True)


def refused(name, call):
    """The call must raise the guard's own refusal and add one line to what was refused."""
    global refused_before
    try:
        got = call()
        say(name, False, f"went through: {got!r}")
    except ConnectionRefusedError as error:
        say(name, "SipNShip" in str(error) and len(run.out["network_refused"]) == refused_before + 1, [str(error), run.out["network_refused"][refused_before:]])
    except BaseException as error:  # a different failure is not the guard's refusal
        say(name, False, f"{type(error).__name__}: {error}")
    refused_before = len(run.out["network_refused"])


def sock(kind=socket.SOCK_STREAM):
    return socket.socket(socket.AF_INET, kind)


# the roads that are let through: the model's own address, and this process talking to itself
try:
    c = sock()
    c.connect(("127.0.0.1", model_port))
    c.close()
    say("connect-to-the-models-address-is-let-through", True)
except Exception as error:
    say("connect-to-the-models-address-is-let-through", False, repr(error))
try:
    a, b = socket.socketpair()
    a.send(b"x")
    say("this-process-talking-to-itself-is-let-through", b.recv(1) == b"x")
except Exception as error:
    say("this-process-talking-to-itself-is-let-through", False, repr(error))
say("nothing-so-far-was-refused", run.out["network_refused"] == [], run.out["network_refused"])

# plain sockets
refused("connect-to-another-service-on-this-computer", lambda: sock().connect(("127.0.0.1", other_port)))
refused("connect-outside", lambda: sock().connect(("203.0.113.9", 443)))
refused("connect-ex-outside", lambda: sock().connect_ex(("203.0.113.9", 443)))
refused("create-connection-outside", lambda: socket.create_connection(("203.0.113.9", 443), timeout=2))
refused("connect-through-a-reference-kept-from-before", lambda: kept_connect(sock(), ("203.0.113.9", 443)))
# UDP
refused("send-to-outside", lambda: sock(socket.SOCK_DGRAM).sendto(b"x", ("203.0.113.9", 53)))
refused("send-to-through-a-reference-kept-from-before", lambda: kept_sendto(sock(socket.SOCK_DGRAM), b"x", ("203.0.113.9", 53)))
if hasattr(socket.socket, "sendmsg"):
    refused("sendmsg-outside", lambda: sock(socket.SOCK_DGRAM).sendmsg([b"x"], [], 0, ("203.0.113.9", 53)))
else:  # Windows' Python has no sendmsg: there is no such road
    say("sendmsg-outside", True)
refused("udp-connect-outside", lambda: sock(socket.SOCK_DGRAM).connect(("203.0.113.9", 53)))
refused("send-to-the-models-host-on-another-port", lambda: sock(socket.SOCK_DGRAM).sendto(b"x", ("127.0.0.1", other_port)))
# names
refused("getaddrinfo-outside", lambda: socket.getaddrinfo("example.com", 443))
refused("getaddrinfo-through-a-reference-kept-from-before", lambda: kept_getaddrinfo("example.com", 443))
refused("gethostbyname-outside", lambda: socket.gethostbyname("example.com"))
refused("gethostbyname-ex-outside", lambda: socket.gethostbyname_ex("example.com"))
refused("gethostbyaddr-outside", lambda: socket.gethostbyaddr("203.0.113.9"))
refused("getnameinfo-outside", lambda: socket.getnameinfo(("203.0.113.9", 80), 0))
# listening where others could reach
refused("bind-to-every-address", lambda: sock().bind(("0.0.0.0", 0)))

# asyncio: its Windows loop connects and sends without raising any socket event
win = hasattr(asyncio, "ProactorEventLoop")


async def connect_outside():
    s = sock()
    s.setblocking(False)
    await asyncio.get_running_loop().sock_connect(s, ("203.0.113.9", 443))


async def open_outside():
    await asyncio.open_connection("203.0.113.9", 443)


async def send_outside():
    s = sock(socket.SOCK_DGRAM)
    s.setblocking(False)
    await asyncio.get_running_loop().sock_sendto(s, b"x", ("203.0.113.9", 53))


async def other_service():
    s = sock()
    s.setblocking(False)
    await asyncio.get_running_loop().sock_connect(s, ("127.0.0.1", other_port))


async def models_address():
    r, w = await asyncio.open_connection("127.0.0.1", model_port)
    w.close()
    return True


def on_loop(factory, coro):
    loop = factory()
    try:
        return loop.run_until_complete(asyncio.wait_for(coro(), 10))
    finally:
        loop.close()


if win:
    refused("asyncio-proactor-connect-outside", lambda: on_loop(asyncio.ProactorEventLoop, connect_outside))
    refused("asyncio-proactor-open-connection-outside", lambda: on_loop(asyncio.ProactorEventLoop, open_outside))
    refused("asyncio-proactor-connect-to-another-service", lambda: on_loop(asyncio.ProactorEventLoop, other_service))
    refused("asyncio-proactor-send-to-outside", lambda: on_loop(asyncio.ProactorEventLoop, send_outside))
    try:
        say("asyncio-proactor-to-the-models-address-is-let-through", on_loop(asyncio.ProactorEventLoop, models_address) is True)
        refused_before = len(run.out["network_refused"])
    except Exception as error:
        say("asyncio-proactor-to-the-models-address-is-let-through", False, repr(error))
else:  # another system has no proactor loop: there is no such road
    for n in ("connect-outside", "open-connection-outside", "connect-to-another-service", "send-to-outside"):
        say("asyncio-proactor-" + n, True)
    say("asyncio-proactor-to-the-models-address-is-let-through", True)
refused("asyncio-selector-connect-outside", lambda: on_loop(asyncio.SelectorEventLoop, connect_outside))

lines = []
try:
    with open(record, encoding="utf-8") as f:
        lines = [json.loads(x) for x in f if x.strip()]
except OSError:
    pass
say("every-refusal-is-in-the-record", len([x for x in lines if x.get("event") == "network_refused"]) == len(run.out["network_refused"]) > 0, [len(lines), len(run.out["network_refused"])])

for k in kids:
    k.kill()
    k.wait()
os._exit(0)
