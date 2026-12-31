"""Open new apps centered, then remember size, position, maximized and fullscreen state per app."""
import json, pathlib, select, time
from Xlib import X, Xutil, display, error
from Xlib.ext import randr
from Xlib.protocol import event

# Default size as a fraction of the screen, shared with center-window.py
SIZE = json.loads((pathlib.Path.home() / ".config/nicerice/window-size.json").read_text())
WIDTH, HEIGHT = SIZE["width"], SIZE["height"]
IGNORE = {"plank", "xfce4-panel", "xfdesktop", "wrapper-2.0", "xfce4-notifyd", "teamviewer"}

STATE_FILE = pathlib.Path.home() / ".local/state/window-memory.json"
try:
    saved = json.loads(STATE_FILE.read_text())
except (OSError, ValueError):
    saved = {}

d = display.Display()
d.set_error_handler(lambda *_: None)
root = d.screen().root
A = lambda n: d.intern_atom(n)
CLIENTS, STATE, TYPE = A("_NET_CLIENT_LIST"), A("_NET_WM_STATE"), A("_NET_WM_WINDOW_TYPE")
FULL, MAXV, MAXH = A("_NET_WM_STATE_FULLSCREEN"), A("_NET_WM_STATE_MAXIMIZED_VERT"), A("_NET_WM_STATE_MAXIMIZED_HORZ")
HIDDEN, SKIP = A("_NET_WM_STATE_HIDDEN"), A("_NET_WM_STATE_SKIP_TASKBAR")
windows, tasks, save_at = {}, [], None

def prop(w, atom):
    p = w.get_full_property(atom, X.AnyPropertyType)
    return list(p.value) if p else []

def later(seconds, f, *a):
    tasks.append((time.monotonic() + seconds, f, a))

def send(w, kind, data):
    root.send_event(event.ClientMessage(window=w, client_type=A(kind), data=(32, (list(data) + [0] * 5)[:5])),
                    event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask)
    d.flush()

def geometry(w):
    g, o = w.get_geometry(), w.translate_coords(root, 0, 0)
    return [-o.x, -o.y, g.width, g.height]

def frame(w):
    f = prop(w, A("_NET_FRAME_EXTENTS"))
    return f if len(f) == 4 else [0, 0, 0, 0]

def app_name(w):
    """Return the app name, or None if this window should be left alone."""
    k = w.get_wm_class()
    if not k or k[1].lower() in IGNORE or w.get_wm_transient_for():
        return None
    kind = prop(w, TYPE)
    if kind and kind[0] != A("_NET_WM_WINDOW_TYPE_NORMAL") or SKIP in prop(w, STATE):
        return None
    h = w.get_wm_normal_hints()
    if h and h.flags & Xutil.PMaxSize and h.flags & Xutil.PMinSize and (h.max_width, h.max_height) == (h.min_width, h.min_height):
        return None
    return k[1].lower()

def remember(w):
    global save_at
    win = windows.get(w.id)
    if not win or not win["ready"]:
        return
    s = prop(w, STATE)
    if HIDDEN in s:
        return
    entry = dict(saved.get(win["name"], {}))
    entry["fullscreen"], entry["maximized"] = FULL in s, MAXV in s and MAXH in s
    if not {FULL, MAXV, MAXH} & set(s):
        g = geometry(w)
        if g != win.get("initial"):           # only save if the user really moved or resized it
            entry["geometry"], win["initial"] = g, None
    if entry != saved.get(win["name"]):
        saved[win["name"]] = entry
        save_at = save_at or time.monotonic() + 0.7

def work_area(x, y):
    """Usable area of the monitor that contains the point x, y."""
    a = prop(root, A("_NET_WORKAREA"))[:4]
    m = [(i.x, i.y, i.width_in_pixels, i.height_in_pixels) for i in randr.get_monitors(root).monitors]
    m = next((i for i in m if i[0] <= x < i[0] + i[2] and i[1] <= y < i[1] + i[3]), m[0] if m else a)
    if len(a) < 4:
        return m
    left, top = max(a[0], m[0]), max(a[1], m[1])
    return left, top, min(a[0] + a[2], m[0] + m[2]) - left, min(a[1] + a[3], m[1] + m[3]) - top

def placement(w, name):
    g = saved.get(name, {}).get("geometry")
    left, right, top, bottom = frame(w)
    x, y, width, height = g or geometry(w)
    ax, ay, aw, ah = work_area(x + width // 2, y + height // 2)
    ax, ay, aw, ah = ax + left, ay + top, aw - left - right, ah - top - bottom
    if not g:
        width, height = round(aw * WIDTH), round(ah * HEIGHT)
        x, y = ax + (aw - width) // 2, ay + (ah - height) // 2
    width, height = min(width, aw), min(height, ah)
    x, y = max(ax, min(x, ax + aw - width)), max(ay, min(y, ay + ah - height))
    # Shift additional windows of the same app a little
    taken = [geometry(o["w"])[:2] for i, o in list(windows.items()) if i != w.id and o["name"] == name]
    while any(abs(x - p) < 12 and abs(y - q) < 12 for p, q in taken) and x + 30 + width <= ax + aw and y + 30 + height <= ay + ah:
        x, y = x + 30, y + 30
    return x, y, width, height

def apply(w, target, wanted):
    if w.id not in windows:
        return
    s = prop(w, STATE)
    if not {FULL, MAXV, MAXH} & set(s) and tuple(geometry(w)) != target:
        send(w, "_NET_MOVERESIZE_WINDOW", (X.StaticGravity | 0xF << 8 | 2 << 12, *target))
    if wanted.get("maximized") and MAXV not in s:
        send(w, "_NET_WM_STATE", (1, MAXV, MAXH, 2))
    if wanted.get("fullscreen") and FULL not in s:
        send(w, "_NET_WM_STATE", (1, FULL, 0, 2))

def start_tracking(w):
    if w.id in windows:
        windows[w.id].update(ready=True, initial=geometry(w))

def new_window(w, existing):
    name = app_name(w)
    if not name:
        return
    windows[w.id] = {"w": w, "name": name, "ready": existing}
    w.change_attributes(event_mask=X.StructureNotifyMask | X.PropertyChangeMask)
    if existing:
        return
    target, wanted = placement(w, name), dict(saved.get(name, {}))
    apply(w, target, wanted)
    later(0.35, apply, w, target, wanted)     # some apps resize themselves after startup
    later(1.2, start_tracking, w)

seen = set()
def update_clients(existing=False):
    now = set(prop(root, CLIENTS))
    for i in seen - now:
        windows.pop(i, None)
    for i in now - seen:
        attempt(new_window, d.create_resource_object("window", i), existing)
    seen.clear()
    seen.update(now)

def attempt(f, *a):
    try:
        f(*a)
    except (error.XError, AttributeError):    # the window was just closed
        pass

root.change_attributes(event_mask=X.PropertyChangeMask)
update_clients(True)
while True:
    while d.pending_events():
        e = d.next_event()
        if e.type == X.PropertyNotify and e.window.id == root.id:
            if e.atom == CLIENTS:
                update_clients()
        elif e.type == X.ConfigureNotify or e.type == X.PropertyNotify and e.atom == STATE:
            attempt(remember, e.window)
    t = time.monotonic()
    for task in [task for task in tasks if task[0] <= t]:
        tasks.remove(task)
        attempt(task[1], *task[2])
    if save_at and save_at <= t:
        save_at = None
        STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STATE_FILE.with_suffix(".new")
        tmp.write_text(json.dumps(saved, indent=1))
        tmp.replace(STATE_FILE)
    if not d.pending_events():
        due = [task[0] for task in tasks] + ([save_at] if save_at else [])
        select.select([d.fileno()], [], [], max(0, min(due) - time.monotonic()) if due else None)
