#!/usr/bin/env python3
"""Merges LibreWolf policies, later files win.

Usage: policies.py TARGET SOURCE [SOURCE ...]   (missing sources are skipped)
"""
import json
import pathlib
import sys


def merge(a, b):
    for k, v in b.items():
        if isinstance(v, dict) and isinstance(a.get(k), dict):
            merge(a[k], v)
        else:
            a[k] = v
    return a


if len(sys.argv) < 3:
    sys.exit(__doc__)
result = {}
for q in map(pathlib.Path, sys.argv[2:]):
    if q.exists():
        merge(result, json.loads(q.read_text()))
pathlib.Path(sys.argv[1]).write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n")
