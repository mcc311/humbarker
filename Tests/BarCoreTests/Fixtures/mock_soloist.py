#!/usr/bin/python3 -I
"""Stands in for Soloist: same flags, files, exit codes and WebSocket messages, no audio.
<data>/mock.json changes its behaviour; <data>/mock.log records what it was asked."""
import base64, hashlib, json, os, signal, socket, struct, sys, threading, time
BUILT = 0  # replaced when a test packs it
VERSION = "2.1.0"
args = sys.argv[1:]
if "--version" in args:
    print(f"soloist {VERSION} build {BUILT} (20260101) osx arm64"); sys.exit(0)
if time.time() > BUILT + 90 * 86400: sys.exit(10)
opt = lambda name: args[args.index(name) + 1]
data = opt("--data-dir")
path = lambda name: os.path.join(data, name)
if args[0] == "setup-api-key":
    open(path("key"), "w").write(sys.stdin.readline().strip()); sys.exit(0)
def log(text):
    with open(path("mock.log"), "a") as f: f.write(text + "\n")
conf = json.load(open(path("mock.json"))) if os.path.exists(path("mock.json")) else {}
log("start " + VERSION)
log("args " + " ".join(args))
if conf.get("crash"): sys.exit(1)
if not os.path.exists(path("key")): sys.exit(1)
logged_in = conf.get("logged_in", True)
status, volume, track, active, dead = "paused", int(opt("--initial-volume")), 1, False, conf.get("lost_session", False)
if conf.get("elsewhere"): status = "playing"
modes = {"set_shuffle": False, "set_repeat_context": False, "set_repeat_track": False}
clients, lock = [], threading.Lock()
def entity(uri, name, **more): return {"uri": uri, "entity_type": "track", "decorations": {"identity": {"name": name}, **more}}
def auth(): return {"type": "auth_state", "logged_in": logged_in, "is_active": active, "device_name": opt("--device-name")}
def state():
    artist = {"entity": entity("spotify:artist:a", "測試歌手")}
    item = entity(f"spotify:track:{track}", f"第 {track} 首歌" + conf.get("suffix", "") * (track > 1), creators=[artist], visual_identity={"cover": [{"url": conf.get("cover", ""), "size": "default"}]}, playback={"duration_ms": 200000})
    if dead: item = {"uri": "", "entity_type": ""}
    return {"type": "playback_state", "status": "idle" if dead else status, "is_active": active, "volume": volume, "item": item,
            "options": {"shuffle": modes["set_shuffle"], "repeat": "track" if modes["set_repeat_track"] else "context" if modes["set_repeat_context"] else "off"},
            "context": {"uri": "" if dead else "spotify:playlist:p", "entity_type": "playlist"},
            "position": {"position_ms": 78000, "timestamp_ms": time.time() * 1000, "speed": 1.0 if status == "playing" else 0.0}}
def frame(message):
    raw = json.dumps(message).encode()
    return (b"\x81" + (bytes([len(raw)]) if len(raw) < 126 else b"\x7e" + struct.pack(">H", len(raw)))) + raw
def cast(message):
    with lock:
        for c in clients: c.sendall(frame(message))
def read(c, n):
    out = b""
    while len(out) < n:
        part = c.recv(n - len(out))
        if not part: raise EOFError
        out += part
    return out
def serve(c):
    global status, volume, track, active, dead
    head = b""
    while b"\r\n\r\n" not in head: head += c.recv(4096)
    key = [l.split(b":")[1].strip() for l in head.split(b"\r\n") if l.lower().startswith(b"sec-websocket-key")][0]
    accept = base64.b64encode(hashlib.sha1(key + b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest())
    c.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n")
    c.sendall(frame(auth()))
    if logged_in: c.sendall(frame(state()))
    clients.append(c)
    try:
        while True:
            op, size = read(c, 2)
            size &= 127
            if size == 126: size = struct.unpack(">H", read(c, 2))[0]
            mask = read(c, 4)
            raw = bytes(b ^ mask[i % 4] for i, b in enumerate(read(c, size)))
            if op & 15 == 8: break
            if op & 15 != 1: continue
            m = json.loads(raw); name = m["command"]
            log(name + " " + json.dumps({k: v for k, v in m.items() if k not in ("type", "command")}, sort_keys=True))
            if name == "play" and "uri" in m: dead = False
            if name == "activate": active = True; status = "paused" if conf.get("pauses_on_move") else status
            if name == "play" and not dead and not (status == "playing" and not active): status, active = "playing", True
            if name == "pause": status = "paused"
            if name == "skip_next": track += 1
            if name == "skip_prev": track -= 1
            if name in modes: modes[name] = m["enabled"]
            if name == "set_volume": volume = m["volume"]
            cast({"type": "command_result", "command": name}); cast(state())
    except (EOFError, OSError): pass
    clients.remove(c)
server = socket.socket(); server.bind(("127.0.0.1", 0)); server.listen()
def bye(*_):
    log("stop")
    for f in ("ws.port", "ws.addr", "soloist.pid"):
        if os.path.exists(path(f)): os.remove(path(f))
    os._exit(0)
signal.signal(signal.SIGTERM, bye)
open(path("soloist.pid"), "w").write(str(os.getpid()))
open(path("ws.port"), "w").write(str(server.getsockname()[1]))
def pair():
    global logged_in
    while not os.path.exists(path("pair-now")): time.sleep(0.05)
    logged_in = True; cast(auth()); cast(state())
if not logged_in: threading.Thread(target=pair, daemon=True).start()
def accept():
    while True: threading.Thread(target=serve, args=(server.accept()[0],), daemon=True).start()
threading.Thread(target=accept, daemon=True).start()
while True: time.sleep(0.1)
