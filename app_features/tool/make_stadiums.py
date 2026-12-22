#!/usr/bin/env python3
"""Writes the shaped Bey Arena stadiums (assets/bey_arena/stadiums/<id>/).

Each one is a platform outline given as "distance from the middle at an angle", plus pockets attached to that
outline, a rail lying on the platform and the boundary around everything. Change a number, run it again, look at it
in the simulator:

    python3 tool/make_stadiums.py            # all of them
    python3 tool/make_stadiums.py hex_citadel

Stadiums drawn by hand (standard, obstacles) are never touched. Angles: 0 = right, 90 = bottom (SVG).
"""
import json
import math
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / 'assets' / 'bey_arena' / 'stadiums'
C = 500  # middle of the 1000 x 1000 drawing


def near(a, b):
    """Signed difference of two angles in degrees, -180..180."""
    return (a - b + 180) % 360 - 180


def oval(rx, ry, n=2.4):
    return lambda a: (abs(math.cos(math.radians(a)) / rx) ** n + abs(math.sin(math.radians(a)) / ry) ** n) ** (-1 / n)


def lobes(r, count, amount, turn):
    return lambda a: r * (1 + amount * math.cos(math.radians(count * (a - turn))))


def polygon(r, sides, turn):
    def f(a):
        t = math.radians((a - turn) % (360 / sides) - 180 / sides)
        return r * math.cos(math.pi / sides) / math.cos(t)
    return f


def pts(f, a0=0.0, a1=360.0, step=2.0):
    n = max(2, round((a1 - a0) / step))
    return [(C + f(a) * math.cos(math.radians(a)), C + f(a) * math.sin(math.radians(a)))
            for a in (a0 + (a1 - a0) * i / n for i in range(n + 1))]


def d(points, close=True):
    s = 'M' + ' L'.join(f'{x:.1f} {y:.1f}' for x, y in points)
    return s + ('Z' if close else '')


def svg(*body):
    return ('<svg width="1000" height="1000" viewBox="0 0 1000 1000" fill="none" xmlns="http://www.w3.org/2000/svg">\n'
            + '\n'.join(body) + '\n</svg>\n')


def build(sid, info, edge, pockets, notches=(), rail=(0.0, 360.0), rail_at=0.9, bumpers=(), depth=62):
    """pockets: (angle, half width in degrees, 'over' | 'xtreme'). notches: where the rail throws beys inward."""
    folder = OUT / sid
    folder.mkdir(parents=True, exist_ok=True)

    def files(name, *body):
        (folder / name).write_text(svg(*body), encoding='utf-8')

    files('platform.svg', f'<path d="{d(pts(edge)[:-1])}" fill="#F9F9F9"/>')

    def sector(a, w):
        inner = pts(lambda x: edge(x) - 5, a - w, a + w)
        outer = pts(lambda x: edge(x) + depth, a - w + 2, a + w - 2)
        return d(inner + outer[::-1])

    over = [f'<path d="{sector(a, w)}" fill="#4D4D4D"/>' for a, w, k in pockets if k == 'over']
    xtreme = [f'<path d="{sector(a, w)}" fill="#4B4B4B"/>' for a, w, k in pockets if k == 'xtreme']
    if over:
        files('pockets.svg', *over)
    if xtreme:
        files('xtreme.svg', *xtreme)

    def rail_r(a):
        r = edge(a) * rail_at
        for n in notches:
            off = abs(near(a, n))
            if off < 11:
                r -= edge(a) * 0.13 * (1 - off / 11)  # a V that points at the middle
        return r
    if rail[1] - rail[0] >= 360:
        outer = d(pts(lambda a: rail_r(a) + 6)[:-1])
        inner = d(pts(lambda a: rail_r(a) - 6)[:-1])
        files('rail.svg', f'<path d="{outer} {inner}" fill-rule="evenodd" clip-rule="evenodd" fill="#740000"/>')
    else:
        files('rail.svg', f'<path d="{d(pts(rail_r, *rail), False)}" stroke="#740000" stroke-width="12"/>')

    def opening(a):
        for p, w, _ in pockets:
            if abs(near(a, p)) <= w:
                return edge(a) + depth + 3
        return edge(a) - 1
    body = d(pts(lambda a: edge(a) + depth + 26)[:-1])
    hole = d(pts(opening, step=1)[:-1])
    files('barriers.svg', f'<path id="boundary" d="{body} {hole}" fill-rule="evenodd" clip-rule="evenodd" fill="#1B1B1B"/>',
          *(f'<circle id="bumper-{i}" cx="{C + r * math.cos(math.radians(a)):.1f}" '
            f'cy="{C + r * math.sin(math.radians(a)):.1f}" r="{size}" fill="#1B1B1B"/>'
            for i, (a, r, size) in enumerate(bumpers, 1)))
    files('decorations.svg', f'<path d="{d(pts(lambda a: edge(a) * 0.55)[:-1])}" stroke="#2A3346" stroke-width="3"/>')
    (folder / 'stadium.json').write_text(json.dumps({'id': sid, **info}, indent=2) + '\n', encoding='utf-8')


STADIUMS = {
    'twin_oval': dict(
        info={'name': 'Twin Oval', 'diameterMm': 460, 'concavity': 1.0,
              'description': 'A long floor with steep short sides. The rail throws beys in from both ends.',
              'floor': {'slant': 0.6, 'dish': {'radius': 0.3, 'depth': 1.5}}},
        edge=oval(400, 315), notches=(90, 270),
        pockets=[(38, 6, 'over'), (142, 6, 'over'), (90, 12, 'xtreme')]),
    'tri_breaker': dict(
        info={'name': 'Tri Breaker', 'diameterMm': 430, 'concavity': 1.05,
              'description': 'Three corners, three pockets, three rail exits.',
              'floor': {'slant': 0.7, 'dish': {'radius': 0.24, 'depth': 2}}},
        edge=lobes(340, 3, 0.13, 90), notches=(30, 150, 270),
        pockets=[(90, 12, 'xtreme'), (210, 9, 'over'), (330, 9, 'over')]),
    'hex_citadel': dict(
        info={'name': 'Hex Citadel', 'diameterMm': 430, 'concavity': 1.0, 'barrierRestitution': 0.8,
              'description': 'Three bumpers guard a deep dish.',
              'floor': {'slant': 0.5, 'dish': {'radius': 0.26, 'depth': 3}}},
        edge=polygon(385, 6, 0), notches=(270,),
        pockets=[(90, 11, 'xtreme'), (30, 8, 'over'), (150, 8, 'over')],
        bumpers=[(270, 190, 20), (30, 190, 20), (150, 190, 20)]),
    'tilt_deck': dict(
        info={'name': 'Tilt Deck', 'diameterMm': 420, 'concavity': 1.1,
              'description': 'The whole floor leans toward the Xtreme pocket. The rail only runs along the top.',
              'floor': {'slant': 0.8, 'dish': {'radius': 0.2, 'depth': 2}, 'tilt': {'towards': 90, 'amount': 0.12}},
              'spawns': [[-85, -20], [85, -20], [0, -90], [0, 60]]},
        edge=oval(370, 370, 4), rail=(170.0, 370.0),
        pockets=[(90, 13, 'xtreme'), (45, 7, 'over'), (135, 7, 'over')]),
}

if __name__ == '__main__':
    for sid in sys.argv[1:] or STADIUMS:
        s = dict(STADIUMS[sid])
        build(sid, s.pop('info'), s.pop('edge'), s.pop('pockets'), **s)
        print('wrote', OUT / sid)
