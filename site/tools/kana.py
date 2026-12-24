"""Draws ローリング for the opening, as ragged as the headings' own face, which has no kana.

Each stroke is a line with a width at every point; what comes out is outlines for kana.blood, in
thousandths of the type's size, down the page. Run it as: python3 tools/kana.py > kana.blood
"""
import math, random

# Strokes: (points, widths). Drips: (x, from, how far, width).
KANA = [
    ('1', 'ロ', 690, [([(78, -668), (92, -400), (84, -180), (112, -10)], [92, 118, 104, 70]),
                      ([(40, -640), (300, -672), (585, -640)], [84, 112, 120]),
                      ([(560, -690), (548, -420), (566, -200), (532, 20)], [96, 122, 104, 66]),
                      ([(70, -112), (300, -86), (560, -118)], [80, 104, 84])], [(300, -80, 120, 40)]),
    ('2', 'ー', 690, [([(36, -432), (130, -372), (360, -392), (640, -366)], [70, 138, 104, 62])], [(170, -350, 190, 44), (470, -370, 100, 30)]),
    ('3', 'リ', 640, [([(120, -706), (138, -520), (122, -290)], [84, 118, 58]),
                      ([(474, -776), (492, -470), (440, -210), (236, 40)], [88, 124, 104, 34])], [(126, -330, 120, 34)]),
    ('4', 'ン', 700, [([(60, -676), (150, -610), (262, -492)], [64, 116, 74]),
                      ([(64, -8), (260, -86), (470, -300), (632, -664)], [128, 122, 100, 36])], [(150, -40, 130, 42)]),
    ('5', 'グ', 740, [([(246, -790), (190, -580), (40, -372)], [78, 108, 34]),
                      ([(200, -640), (340, -648), (512, -634)], [84, 98, 112]),
                      ([(500, -668), (452, -380), (330, -140), (110, 50)], [104, 120, 100, 34]),
                      ([(540, -800), (590, -706)], [66, 54]), ([(650, -820), (704, -724)], [66, 50])], [(486, -600, 260, 34)]),
]

def along(points, widths, step=14):
    """A smooth line through the points, and its width at each place."""
    p = [points[0]] + points + [points[-1]]
    w = [widths[0]] + widths + [widths[-1]]
    out = []
    for i in range(1, len(p) - 2):
        n = max(2, int(math.dist(p[i], p[i + 1]) / step))
        for k in range(n):
            t = k / n
            f = lambda a, b, c, d: 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3)
            out.append((f(*[q[0] for q in p[i - 1:i + 3]]), f(*[q[1] for q in p[i - 1:i + 3]]), f(*w[i - 1:i + 3])))
    return out + [(*points[-1], widths[-1])]

def rough(luck, n, size):
    """Bites and swellings along an edge: a few long ones and some short."""
    a = [(luck.uniform(0.10, 0.22), luck.uniform(0, 6.3), 0.6), (luck.uniform(0.3, 0.55), luck.uniform(0, 6.3), 0.5), (luck.uniform(0.8, 1.2), luck.uniform(0, 6.3), 0.3)]
    return [size * sum(m * math.sin(i * f + o) for f, o, m in a) for i in range(n)]

def stroke(luck, points, widths, ragged=0.17):
    line = along(points, widths)
    n = len(line)
    left, right = [], []
    bite = [rough(luck, n, 1), rough(luck, n, 1)]
    for i, (x, y, w) in enumerate(line):
        a, b = line[max(0, i - 1)], line[min(n - 1, i + 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        long = math.hypot(dx, dy) or 1
        nx, ny = -dy / long, dx / long
        end = min(1, 0.45 + 0.3 * min(i, n - 1 - i))
        for side, to, r in ((left, 1, bite[0][i]), (right, -1, bite[1][i])):
            h = w / 2 * end * (1 + ragged * r)
            side.append((x + nx * h * to, y + ny * h * to))
    return left + right[::-1]

def drip(x, y, far, w):
    line = [(x + 3 * math.sin(k), y + far * k / 8, w * (1.25 - 0.10 * k) if k < 5 else w * (0.62 + 0.16 * (k - 4))) for k in range(9)]
    left = [(a - b / 2, c) for a, c, b in line]
    right = [(a + b / 2, c) for a, c, b in line]
    end = [(x + w * 0.3, y + far + w * 0.5), (x - w * 0.3, y + far + w * 0.5)]
    return left + end[::-1] + right[::-1]

def turned(loop):
    """All the same way round, so that where strokes cross there is no hole."""
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(loop, loop[1:] + loop[:1]))
    return loop if area > 0 else loop[::-1]

def shapes():
    luck = random.Random(11)
    for key, name, wide, strokes, drips in KANA:
        yield key, name, wide, [turned(stroke(luck, *s)) for s in strokes] + [turned(drip(*d)) for d in drips]

if __name__ == '__main__':
    print('/// The opening\'s letters, ローリング, by the figures they are written with in cast.blood. Drawn by\n/// tools/kana.py. Each is a figure, how wide it is, and its outlines in thousandths of the type\'s size.\nnamespace site\n')
    print('const KANA: [(str, i32, str); 5] = [')
    for key, name, wide, loops in shapes():
        print(f'    ("{key}", {wide}, "' + ';'.join(' '.join(f'{round(x)} {round(y)}' for x, y in l) for l in loops) + '")')
    print(']')
