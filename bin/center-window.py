"""Center the active window and reset it to the default size."""
import json, pathlib
from Xlib import X, display
from Xlib.ext import randr
from Xlib.protocol import event

# Default size as a fraction of the screen, shared with window-memory.py
SIZE = json.loads((pathlib.Path.home() / ".config/nicerice/window-size.json").read_text())
WIDTH, HEIGHT = SIZE["width"], SIZE["height"]
d = display.Display()
root = d.screen().root
A = d.intern_atom

def prop(w, name):
    p = w.get_full_property(A(name), X.AnyPropertyType)
    return list(p.value) if p else []

def send(w, kind, *data):
    root.send_event(event.ClientMessage(window=w, client_type=A(kind), data=(32, list(data))),
                    event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask)
    d.sync()

active = prop(root, "_NET_ACTIVE_WINDOW")
if active and active[0]:
    w = d.create_resource_object("window", active[0])
    if A("_NET_WM_WINDOW_TYPE_DESKTOP") not in prop(w, "_NET_WM_WINDOW_TYPE"):
        s = "_NET_WM_STATE"
        send(w, s, 0, A(s + "_FULLSCREEN"), 0, 2, 0)
        send(w, s, 0, A(s + "_MAXIMIZED_VERT"), A(s + "_MAXIMIZED_HORZ"), 2, 0)
        g, o = w.get_geometry(), w.translate_coords(root, 0, 0)
        cx, cy = g.width // 2 - o.x, g.height // 2 - o.y
        ax, ay, aw, ah = prop(root, "_NET_WORKAREA")[:4]
        for m in randr.get_monitors(root).monitors:
            if m.x <= cx < m.x + m.width_in_pixels and m.y <= cy < m.y + m.height_in_pixels:
                x2, y2 = min(ax + aw, m.x + m.width_in_pixels), min(ay + ah, m.y + m.height_in_pixels)
                ax, ay = max(ax, m.x), max(ay, m.y)
                aw, ah = x2 - ax, y2 - ay
                break
        l, r, t, b = (prop(w, "_NET_FRAME_EXTENTS") + [0] * 4)[:4]
        ax, ay, aw, ah = ax + l, ay + t, aw - l - r, ah - t - b
        ww, hh = round(aw * WIDTH), round(ah * HEIGHT)
        send(w, "_NET_MOVERESIZE_WINDOW", X.StaticGravity | 0xF << 8 | 2 << 12, ax + (aw - ww) // 2, ay + (ah - hh) // 2, ww, hh)
