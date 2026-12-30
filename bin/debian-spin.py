import math, os, signal, sys, time

TURN = 4.8   # seconds per turn
FPS = 30
TOP = 2      # top margin in lines
LEFT = 5     # left margin in characters

LOGO = r'''
        _,met$$$$$gg.
     ,g$$$$$$$$$$$$$$$P.
   ,g$$P""       """Y$$.".
  ,$$P'              `$$$.
',$$P       ,ggs.     `$$b:
`d$$'     ,$P"'   .    $$$
 $$P      d$'     ,    $$P
 $$:      $$.   -    ,d$$'
 $$;      Y$b._   _,d$P'
 Y$$.    `.`"Y$$$$P"'
 `$$b      "-.__
  `Y$$b
   `Y$$.
     `$$b.
       `Y$$b.
         `"Y$b._
             `""""
'''.strip("\n").split("\n")
B = 27                      # logo width
COLUMN = 32 + LEFT                 # column where the text starts
LOGO = [z.ljust(B) for z in LOGO]
MIRROR = str.maketrans("`'dbPYgq", "'`bdYPgp")
WEIGHT = {c: i for i, c in enumerate(" .`',-_:;\"^itesmgdbYP$")}

COLORS = [(78, 220, 232), (78, 220, 232), (150, 110, 255), (255, 45, 210), (255, 45, 210)]   # cyan, purple, pink

def gradient(y, x):
    if x is None: return 37
    k = 0.75 * y / (len(LOGO) - 1) + 0.25 * x / (B - 1)
    k = round(30 * min(1, k * 1.1)) / 30 * (len(COLORS) - 1)
    i = min(int(k), len(COLORS) - 2)
    return "38;2;" + ";".join(str(round(v + (w - v) * (k - i))) for v, w in zip(COLORS[i], COLORS[i + 1]))

def frame(angle):
    c, middle, lines = math.cos(angle), (B - 1) / 2, []
    for y, z in enumerate(LOGO):
        row, color = [], None
        for x in range(B):
            if abs(c) < 0.04:
                r = range(B) if x == B // 2 else []
            else:
                a, b = sorted((middle + (x - middle - .5) / c, middle + (x - middle + .5) / c))
                r = [q for q in range(max(0, math.ceil(a - 1e-9)), min(B, math.ceil(b - 1e-9)))]
            q = max(r, key=lambda q: WEIGHT.get(z[q], 5), default=None)
            char = " " if q is None else z[q]
            if c < 0:
                char = char.translate(MIRROR)
            f = gradient(y, q)
            if char != " " and f != color:
                row.append(f"\x1b[1;{f}m")
                color = f
            row.append(char)
        lines.append(f"\x1b[{y + 1 + TOP};{1 + LEFT}H" + "".join(row) + "\x1b[0m")
    return "".join(lines)

class Done(Exception):
    pass

def stop(*_):
    raise Done

def main():
    info = sys.stdin.read().rstrip("\n").split("\n")
    tty = os.open("/dev/tty", os.O_WRONLY)
    def out(s):
        os.write(tty, s.encode())
    time.sleep(0.15)
    size = os.get_terminal_size(tty)
    height = size.lines
    end = max(len(info), len(LOGO)) + TOP
    front = frame(0)
    out("\x1b[?7l\x1b[0m\x1b[r\x1b[H\x1b[2J" + front
         + "".join(f"\x1b[{i + 1 + TOP};{COLUMN}H{z}" for i, z in enumerate(info)) + "\x1b[0m\x1b[?7h")
    if height < end + 5:
        out(f"\x1b[{min(end, height)};1H\n\n")
        return
    # Only the lower part scrolls, the logo stays in place
    out(f"\x1b[{end + 1};{height}r\x1b[{end + 2};1H")
    n = int(TURN * FPS)
    frames = []
    for i in range(n):
        w = i / n
        c = 0.25 * math.cos(2 * math.pi * w) + 0.75 * (abs(4 * w - 2) - 1)
        x = frame(math.acos(max(-1, min(1, c))))
        if not frames or x != frames[-1]:
            frames.append(x)
    while len(frames) > 1 and frames[-1] == frames[0]:
        frames.pop()
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    signal.signal(signal.SIGTERM, stop)
    child = os.fork()
    if child:
        print(child)
        return
    null = os.open(os.devnull, os.O_RDWR)
    for f in (0, 1, 2):
        os.dup2(null, f)
    shell = int(sys.argv[1])
    try:
        while True:
            for x in frames:
                if os.get_terminal_size(tty) != size or not os.path.exists(f"/proc/{shell}"):
                    raise Done
                out("\x1b7" + x + "\x1b8")
                time.sleep(1 / FPS)
    except Done:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        same = os.get_terminal_size(tty) == size
        out("\x1b7\x1b[r" + (front if same else "") + "\x1b8")

try:
    main()
except (Done, OSError):
    pass
