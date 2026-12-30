#!/usr/bin/env python3
"""Reads and writes Xfce settings through the running xfconfd.

Everything goes through xfconf-query. The daemon then knows every value and
does not overwrite it later with an old state from memory.

  xfconf.py apply FILE [NAME=VALUE ...]            set values, @NAME@ is replaced
  xfconf.py check FILE CHANNEL [NAME=VALUE ...]    compare values
  xfconf.py restore FOLDER                         restore a backup (XML per channel)
  xfconf.py collect FILE                           write current values to FILE
"""
import json
import os
import pathlib
import re
import socket
import subprocess
import sys
import xml.etree.ElementTree as ET

CHANNELS = ["xfwm4", "xsettings", "xfce4-keyboard-shortcuts",
           "xfce4-desktop", "xfce4-terminal", "xfce4-panel"]
# Decimal point independent of the system language
ENV = {**os.environ, "LC_ALL": "C.UTF-8"}
KEYS = "xfce4-keyboard-shortcuts"
# Machine specific, never belongs in the repo
SKIP = re.compile(r"known-items|known-legacy-items|base-directory|output-name")


def query(*args, check=True):
    r = subprocess.run(["xfconf-query", *args], capture_output=True, text=True, env=ENV)
    if check and r.returncode:
        sys.exit(f"xfconf-query {' '.join(args)}\n{(r.stderr or r.stdout).strip()}")
    return r.stdout.rstrip("\n") if r.returncode == 0 else None


def set_value(channel, path, type_, value):
    args = ["-c", channel, "-p", path, "-n"]
    if type_.endswith("[]"):
        args.append("-a")
        values = value
    else:
        values = [value]
    for w in values:
        args += ["-t", type_.removesuffix("[]"), "-s", str(w)]
    # xfconf refuses to switch between list and single value: delete first
    if query(*args, check=False) is None:
        query("-c", channel, "-p", path, "-r", check=False)
        query(*args)


def get_value(channel, path):
    t = query("-c", channel, "-p", path, check=False)
    if t is None:
        return None
    if re.match(r"Value is an array with \d+ items:", t):
        return t.split("\n")[2:]
    return t


def paths(channel, prefix="/"):
    t = query("-c", channel, "-l", check=False) or ""
    return [p for p in t.split("\n") if p.startswith(prefix)]


def same(type_, want, have):
    if have is None:
        return False
    if type_.endswith("[]"):
        return (isinstance(have, list) and len(have) == len(want)
                and all(same(type_[:-2], a, b) for a, b in zip(want, have)))
    if isinstance(have, list):
        return False
    if type_ == "double":
        return abs(float(want) - float(have)) < 1e-4
    return str(want) == have


def load(file, subst=()):
    text = pathlib.Path(file).read_text()
    for e in subst:
        name, value = e.split("=", 1)
        text = text.replace(f"@{name}@", json.dumps(value)[1:-1])
    return json.loads(text)


def prepare_keys():
    """Custom shortcuts only work if all default shortcuts are copied as well."""
    for group in ("commands", "xfwm4"):
        if get_value(KEYS, f"/{group}/custom/override") == "true":
            continue
        for p in paths(KEYS, f"/{group}/default/"):
            value = get_value(KEYS, p)
            type_ = "bool" if p.endswith("/startup-notify") else "string"
            set_value(KEYS, p.replace("/default/", "/custom/", 1), type_, value)
        set_value(KEYS, f"/{group}/custom/override", "bool", "true")


def remove_duplicate_keys(values):
    """xfwm4 remembers only one key per action. With two, a random one wins."""
    ours = {w: p for p, (_, w) in values.items() if p.startswith("/xfwm4/custom/")}
    for p in paths(KEYS, "/xfwm4/custom/"):
        value = get_value(KEYS, p)
        if value in ours and p not in values:
            query("-c", KEYS, "-p", p, "-r", check=False)
            # Delete ours as well: xfwm4 only reloads when apply() adds it again
            query("-c", KEYS, "-p", ours[value], "-r", check=False)


def apply(file, *subst):
    d = load(file, subst)
    for channel, entries in d["reset"].items():
        for p in entries:
            query("-c", channel, "-p", p, "-r", "-R", check=False)
    prepare_keys()
    remove_duplicate_keys(d["values"][KEYS])
    for channel, values in d["values"].items():
        for path, (type_, value) in values.items():
            set_value(channel, path, type_, value)


def check(file, channel, *subst):
    wrong = [p for p, (t, w) in load(file, subst)["values"][channel].items()
              if not same(t, w, get_value(channel, p))]
    if channel == KEYS:
        values = load(file, subst)["values"][KEYS]
        ours = {w for p, (_, w) in values.items() if p.startswith("/xfwm4/custom/")}
        wrong += [p for p in paths(KEYS, "/xfwm4/custom/")
                  if p not in values and get_value(KEYS, p) in ours]
    for p in wrong:
        print(f"  differs: {channel} {p}", file=sys.stderr)
    sys.exit(bool(wrong))


def from_xml(node, path=""):
    for k in node.findall("property"):
        p, type_ = f"{path}/{k.get('name')}", k.get("type")
        if type_ == "array":
            w = k.findall("value")
            if w:
                yield p, w[0].get("type") + "[]", [x.get("value") for x in w]
        elif type_ != "empty":
            yield p, type_, k.get("value")
        yield from from_xml(k, p)


def restore(folder):
    for channel in CHANNELS:
        query("-c", channel, "-p", "/", "-r", "-R", check=False)
        file = pathlib.Path(folder, channel + ".xml")
        if file.exists():
            for p, type_, value in from_xml(ET.parse(file).getroot()):
                set_value(channel, p, type_, value)


def personal(value):
    t = json.dumps(value, ensure_ascii=False)
    names = [os.environ.get("USER", ""), socket.gethostname()]
    return "/home/" in t or any(n and re.search(rf"\b{re.escape(n)}\b", t) for n in names)


def collect(file):
    d = json.loads(pathlib.Path(file).read_text())
    for channel, values in d["values"].items():
        for path, (type_, old) in list(values.items()):
            if "@" in json.dumps(old):
                continue
            new = get_value(channel, path)
            if new is None:
                print(f"removed: {channel} {path}")
                del values[path]
            elif personal(new):
                print(f"NOT taken over, personal value: {channel} {path}")
            elif not same(type_, old, new):
                if isinstance(new, list) != type_.endswith("[]"):
                    print(f"NOT taken over, different type: {channel} {path}")
                    continue
                print(f"changed: {channel} {path}: {old} -> {new}")
                values[path][1] = new

    # New shortcuts that differ from the Xfce defaults
    keys = d["values"][KEYS]
    for group in ("commands", "xfwm4"):
        for p in paths(KEYS, f"/{group}/custom/"):
            value = get_value(KEYS, p)
            if p in keys or p.endswith("/override"):
                continue
            if value == get_value(KEYS, p.replace("/custom/", "/default/", 1)):
                continue
            if personal(value):
                print(f"NOT taken over, personal value: {p}")
                continue
            print(f"new: {p} = {value}")
            keys[p] = ["bool" if p.endswith("/startup-notify") else "string", value]

    # New panel settings: the type is only in the XML file
    xml = pathlib.Path(os.environ.get("XDG_CONFIG_HOME", pathlib.Path.home() / ".config"),
                       "xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml")
    if xml.exists():
        panel = d["values"]["xfce4-panel"]
        for p, type_, value in from_xml(ET.parse(xml).getroot()):
            if p in panel or SKIP.search(p):
                continue
            if personal(value):
                print(f"NOT taken over, personal value: {p}")
                continue
            print(f"new: xfce4-panel {p} = {value}")
            panel[p] = [type_, value]
    save(file, d)


def save(file, d):
    z = ["{", '  "reset": ' + json.dumps(d["reset"]) + ",", '  "values": {']
    channels = list(d["values"].items())
    for i, (channel, values) in enumerate(channels):
        z.append(f'    {json.dumps(channel)}: {{')
        z.append(",\n".join(f"      {json.dumps(p)}: {json.dumps(w, ensure_ascii=False)}"
                            for p, w in values.items()))
        z.append("    }" + ("," if i < len(channels) - 1 else ""))
    z += ["  }", "}", ""]
    pathlib.Path(file).write_text("\n".join(z))


if __name__ == "__main__":
    COMMANDS = {"apply": apply, "check": check,
               "restore": restore, "collect": collect}
    if len(sys.argv) < 3 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    # Without the daemon every value would look deleted
    if query("-l", check=False) is None:
        sys.exit("The settings daemon xfconfd is not reachable. Is the desktop session running?")
    COMMANDS[sys.argv[1]](*sys.argv[2:])
