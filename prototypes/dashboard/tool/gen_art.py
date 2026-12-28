"""Convert the SVG symbols in the approved study to Dart paths.

Usage: python3 -I tool/gen_art.py ../../docs/design/odometrix-signal.html > lib/art_data.g.dart
"""
import re
import sys
import xml.etree.ElementTree as ET

ARITY = {"M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "A": 7, "Z": 0}
NUM = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?"
VARS = ["b1", "b2", "gl", "ln", "ty", "rim", "lt", "mt", "ch"]
NAMES = {"wm": "wordmark", "v0": "avanza", "v1": "xsr", "v2": "vario"}


def tokens(d):
    """Yield (command, args). Arc flags may be packed without separators."""
    pos, cmd = 0, None
    def skip():
        nonlocal pos
        while pos < len(d) and d[pos] in " ,\n\t":
            pos += 1
    while True:
        skip()
        if pos >= len(d):
            return
        if d[pos].isalpha():
            cmd = d[pos]
            pos += 1
        elif cmd in "Mm":
            cmd = "L" if cmd == "M" else "l"
        args = []
        for i in range(ARITY[cmd.upper()]):
            skip()
            if cmd.upper() == "A" and i in (3, 4):
                args.append(float(d[pos]))
                pos += 1
                continue
            m = re.compile(NUM).match(d, pos)
            args.append(float(m.group()))
            pos = m.end()
        yield cmd, args


def f(n):
    return f"{round(n, 3):g}"


def path(d, dx=0, dy=0):
    out, x, y, sx, sy, ctrl = [], 0, 0, 0, 0, None
    for cmd, a in tokens(d):
        c, rel = cmd.upper(), cmd.islower()
        ox, oy = (x, y) if rel else (0, 0)
        next_ctrl = None
        if c == "Z":
            out.append("close()")
            x, y = sx, sy
        elif c in "ML":
            x, y = a[0] + ox, a[1] + oy
            out.append(f"{'moveTo' if c == 'M' else 'lineTo'}({f(x+dx)}, {f(y+dy)})")
            if c == "M":
                sx, sy = x, y
        elif c in "HV":
            if c == "H":
                x = a[0] + ox
            else:
                y = a[0] + oy
            out.append(f"lineTo({f(x+dx)}, {f(y+dy)})")
        elif c in "CS":
            if c == "S":
                c1 = (2 * x - ctrl[0], 2 * y - ctrl[1]) if ctrl else (x, y)
            else:
                c1 = (a[0] + ox, a[1] + oy)
                a = a[2:]
            next_ctrl = (a[0] + ox, a[1] + oy)
            x, y = a[2] + ox, a[3] + oy
            p = [c1[0]+dx, c1[1]+dy, next_ctrl[0]+dx, next_ctrl[1]+dy, x+dx, y+dy]
            out.append(f"cubicTo({', '.join(map(f, p))})")
        elif c == "Q":
            p = [a[0]+ox+dx, a[1]+oy+dy, a[2]+ox+dx, a[3]+oy+dy]
            x, y = a[2] + ox, a[3] + oy
            out.append(f"quadraticBezierTo({', '.join(map(f, p))})")
        elif c == "A":
            x, y = a[5] + ox, a[6] + oy
            out.append(
                f"arcToPoint(const Offset({f(x+dx)}, {f(y+dy)}), "
                f"radius: const Radius.elliptical({f(a[0])}, {f(a[1])}), "
                f"largeArc: {str(a[3] == 1).lower()}, clockwise: {str(a[4] == 1).lower()})")
        ctrl = next_ctrl
    return "Path()" + "".join(f"..{o}" for o in out)


def color(v):
    if v in (None, "none"):
        return None
    if v == "currentColor":
        return "Ink.current"
    m = re.fullmatch(r"var\(--(\w+)\)", v)
    if m:
        return "Ink.accent" if m.group(1) == "ac" else f"Ink.{m.group(1)}"
    h = v[1:]
    h = "".join(c * 2 for c in h) if len(h) == 3 else h
    return f"Color(0xff{h})"


def shapes(el, base, ids, dx=0, dy=0):
    a = dict(base)
    a.update({k: v for k, v in el.attrib.items() if k != "id"})
    if a.pop("class", None) == "k":
        a["stroke"] = "var(--ac)"
    t = re.fullmatch(r"translate\((\S+) (\S+)\)", a.pop("transform", ""))
    if t:
        dx, dy = dx + float(t.group(1)), dy + float(t.group(2))
    g = lambda k: float(el.attrib.get(k, 0))
    if el.tag == "use":
        yield from shapes(ids[el.attrib["href"][1:]], base, ids, dx + g("x"), dy + g("y"))
        return
    if el.tag in ("g", "symbol"):
        for child in el:
            yield from shapes(child, base, ids, dx, dy)
        return
    if el.tag == "path":
        p = path(a["d"], dx, dy)
    elif el.tag in ("circle", "ellipse"):
        rx = g("r") or g("rx")
        ry = g("r") or g("ry")
        p = (f"Path()..addOval(Rect.fromCenter(center: const Offset({f(g('cx')+dx)}, {f(g('cy')+dy)}), "
             f"width: {f(2*rx)}, height: {f(2*ry)}))")
    elif el.tag == "rect":
        p = (f"Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH({f(g('x')+dx)}, {f(g('y')+dy)}, "
             f"{f(g('width'))}, {f(g('height'))}), const Radius.circular({f(g('rx'))})))")
    else:
        raise SystemExit(f"unsupported element {el.tag}")
    out = [p]
    fill, stroke = color(a.get("fill", "#000")), color(a.get("stroke"))
    if fill:
        out.append(f"fill: {fill}")
    if stroke:
        out.append(f"stroke: {stroke}")
        out.append(f"width: {a.get('stroke-width', '1')}")
        if a.get("stroke-linecap") == "round":
            out.append("round: true")
        if a.get("stroke-linejoin") == "round":
            out.append("roundJoin: true")
        if a.get("stroke-dasharray"):
            on, off = a["stroke-dasharray"].split()
            out.append(f"dash: ({on}, {off})")
    op = float(a.get("opacity", 1)) * float(a.get("stroke-opacity", 1))
    if op != 1:
        out.append(f"opacity: {op:g}")
    yield f"Shape({', '.join(out)})"


html = open(sys.argv[1], encoding="utf-8").read()
defs = re.search(r"<defs>(.*?)</defs>", html, re.S).group(1)
root = ET.fromstring(f"<svg>{defs}</svg>")
ids = {e.attrib["id"]: e for e in root.iter() if "id" in e.attrib}
line = {"fill": "none", "stroke": "currentColor", "stroke-width": "1.7",
        "stroke-linecap": "round", "stroke-linejoin": "round"}
word = {"fill": "none", "stroke": "currentColor", "stroke-width": "3.1", "stroke-linejoin": "round"}
print("// Generated by tool/gen_art.py from docs/design/odometrix-signal.html. Do not edit.")
print("// ignore_for_file: prefer_const_constructors\nimport 'dart:ui';\n\nimport 'art.dart';\n")
for s in root.findall("symbol"):
    i = s.attrib["id"]
    w, h = s.attrib["viewBox"].split()[2:]
    base = word if i == "wm" else {} if re.fullmatch(r"v\d", i) else line
    name = NAMES.get(i, f"icon{i.capitalize()}")
    print(f"final {name} = Art(const Size({w}, {h}), [")
    for shape in shapes(s, base, ids):
        print(f"  {shape},")
    print("]);\n")
