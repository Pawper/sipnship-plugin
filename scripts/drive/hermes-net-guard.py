"""The network guard of a Hermes round's runner (hermes-run.py): Python's own network calls may reach only the chosen model's address.

Kept in a file of its own so that what it covers can be read in one place. See the class for the roads it closes and the ones it does not.
"""
import socket
import sys
import threading
import weakref

LOOPBACK = {"localhost", "127.0.0.1", "::1"}


class Guard:
    """Python's own network calls may reach only the chosen model's address. Everything else is refused, recorded, and sets the round aside.

    The rule is held in Python's audit events (sys.addaudithook): a hook cannot be taken off again, and it sees a call made through a
    reference kept from before, which a replaced function would not. Where Python raises no such event, the road is closed apart:
    asyncio's Windows proactor loop connects and sends through _overlapped and never calls socket.connect, so IocpProactor's connect and
    sendto and _overlapped.WSAConnect are checked here as well. Not covered, and said so in the header: other processes, native code
    (ctypes), a call made straight on _overlapped, and a socket made from a file descriptor that was already connected.
    """

    CHECKED = ("socket.connect", "socket.sendto", "socket.sendmsg", "socket.bind", "socket.getaddrinfo", "socket.gethostbyname",
               "socket.gethostbyaddr", "socket.getnameinfo")

    def __init__(self, on_refuse):
        self.on_refuse = on_refuse
        self.names = set()
        self.ips = set()
        self.port = None
        self.bound = []  # weak references to the sockets this process bound: Windows builds a socket pair out of a loopback connection to itself
        self.busy = threading.local()
        self.lookup = socket.getaddrinfo  # kept to ask where the chosen name is, while the hook lets that one lookup through
        sys.addaudithook(self.audit)
        self.close_proactor()

    def allow(self, host, port, local):
        self.names = {host.lower()} | (LOOPBACK if local else set())
        self.ips = set(LOOPBACK) if local else set()
        self.port = port
        self.refresh()

    def refresh(self):
        """Where the chosen name is now, asked once and let through: a name on a content network answers differently from one hour to the next."""
        if getattr(self.busy, "on", False):
            return
        self.busy.on = True
        try:
            for name in list(self.names - LOOPBACK):
                try:
                    for item in self.lookup(name, None):
                        self.ips.add(item[4][0])
                except Exception:
                    pass
        finally:
            self.busy.on = False

    def refuse(self, what):
        self.on_refuse(what)
        raise ConnectionRefusedError("SipNShip: a Hermes round may reach only its model's own address, so this was refused.")

    def own_ports(self):
        ports = set()
        for ref in list(self.bound):
            sock = ref()
            try:
                if sock is not None:
                    ports.add(sock.getsockname()[1])
            except Exception:
                pass
        return ports

    def host_ok(self, host, fresh=False):
        if not isinstance(host, str):
            return False
        if host.lower() in self.names or host in self.ips:
            return True
        if fresh and self.names - LOOPBACK:
            self.refresh()
            return host in self.ips
        return False

    def check_address(self, address, how):
        """A connection or a send to this address: its host is the model's and its port is the model's, or it is this process talking to itself."""
        if not (isinstance(address, tuple) and len(address) >= 2):
            self.refuse(f"{how} {address}")
        host, port = address[0], address[1]
        if host in LOOPBACK and port in self.own_ports():
            return
        if not self.host_ok(host, fresh=True) or port != self.port:
            self.refuse(f"{how} {host}:{port}")

    def audit(self, event, args):
        if event not in self.CHECKED or getattr(self.busy, "on", False):
            return
        if event in ("socket.connect", "socket.sendto"):
            self.check_address(args[1], event[7:])
        elif event == "socket.sendmsg":
            if len(args) > 1 and args[1] is not None:
                self.check_address(args[1], "sendmsg")
        elif event == "socket.bind":
            address = args[1]
            if not (isinstance(address, tuple) and address and address[0] in LOOPBACK):
                self.refuse(f"bind {address}")
            try:
                self.bound.append(weakref.ref(args[0]))
            except TypeError:
                pass
        elif event in ("socket.getaddrinfo", "socket.gethostbyname", "socket.gethostbyaddr"):
            host = args[0]
            if not self.host_ok(host):
                self.refuse(f"name {host}")
        elif event == "socket.getnameinfo":
            address = args[0]
            if not (isinstance(address, tuple) and address and self.host_ok(address[0], fresh=True)):
                self.refuse(f"name of {address}")

    def close_proactor(self):
        """asyncio on Windows (its default loop) connects with _overlapped's ConnectEx and sends with WSASendTo: no socket event is raised."""
        try:
            import _overlapped
            from asyncio import windows_events
        except ImportError:
            return
        guard = self
        proactor = windows_events.IocpProactor
        real_connect, real_sendto, real_wsaconnect = proactor.connect, proactor.sendto, _overlapped.WSAConnect

        def connect(this, conn, address):
            guard.check_address(address, "proactor connect")
            return real_connect(this, conn, address)

        def sendto(this, conn, buf, flags=0, addr=None):
            if addr is not None:
                guard.check_address(addr, "proactor sendto")
            return real_sendto(this, conn, buf, flags, addr)

        def wsaconnect(handle, address):
            guard.check_address(address, "proactor connect")
            return real_wsaconnect(handle, address)

        proactor.connect, proactor.sendto, _overlapped.WSAConnect = connect, sendto, wsaconnect
