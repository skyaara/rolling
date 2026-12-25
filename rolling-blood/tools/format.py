"""Lays out Blood source the one way it is written here: a statement a line, and no line past 120.

    python3 tools/format.py FILE...            writes the files again
    python3 tools/format.py --check FILE...    says which would change, and leaves them alone

Only line breaks, `;` between statements and the commas at the ends of lines change. That what is left
is the same, piece by piece, is checked before a file is written."""
import re, sys

WIDTH = 120
STEP = 4
OPEN, CLOSE = '([{', ')]}'

TOKEN = re.compile(r'''
    (?P<space>[ \t]+)
  | (?P<note>//.*)
  | (?P<char>'(?:\\.[^']*|[^'\\])')
  | (?P<word>[A-Za-z_][A-Za-z_0-9]*(?:\#[A-Za-z_][A-Za-z_0-9]*)?)
  | (?P<number>[0-9][A-Za-z_0-9]*(?:\.[0-9][A-Za-z_0-9]*)?(?:(?<=e)[-+][0-9]+)?)
  | (?P<sign>->|=>|\.\.=|\.\.|&&|\|\||==|!=|<=|>=|\+=|-=|\*=|/=|%=|<<|>>|\?\?|.)
''', re.X)


def text_end(s, i):
    """Where the string that starts at s[i] ends. What is worked out inside it may hold strings too."""
    i += 1
    while i < len(s):
        if s[i] == '\\': i += 2; continue
        if s[i] == '"': return i + 1
        if s.startswith('${', i):
            i += 2
            depth = 1
            while depth and i < len(s):
                if s[i] == '"': i = text_end(s, i); continue
                if s[i] == "'" and (m := re.match(r"'(?:\\.[^']*|[^'\\])'", s[i:])): i += m.end(); continue
                depth += (s[i] == '{') - (s[i] == '}')
                i += 1
            continue
        i += 1
    raise ValueError('a string that never ends: ' + s)


def pieces(line):
    """The line as (kind, text, whether a space comes before)."""
    out, i, spaced = [], 0, False
    while i < len(line):
        m = re.match(r'[a-z]?"', line[i:])
        if m and (m.end() == 1 or not out or spaced or out[-1][0] != 'word'):
            if line[i] == 'r':
                j = line.index('"', i + 2) + 1
            else:
                j = text_end(line, i + m.end() - 1)
            out.append(('text', line[i:j], spaced)); i = j; spaced = False
            continue
        m = TOKEN.match(line, i)
        if m.lastgroup == 'space': spaced = True
        else: out.append((m.lastgroup, m.group(), spaced)); spaced = False
        i = m.end()
    return out


def show(ps):
    return ''.join((' ' if p[2] and k else '') + p[1] for k, p in enumerate(ps))


def pairs(ps):
    """Which bracket closes which, both ways. One without its other half on this line has none."""
    stack, at = [], {}
    for i, p in enumerate(ps):
        if p[0] != 'sign': continue
        if p[1] in OPEN: stack.append(i)
        elif p[1] in CLOSE and stack: j = stack.pop(); at[i] = j; at[j] = i
    return at


def split(ps, on):
    """The pieces between those of `on` that are in no bracket."""
    out, now, depth = [], [], 0
    for p in ps:
        if p[0] == 'sign':
            if p[1] in OPEN: depth += 1
            elif p[1] in CLOSE: depth = max(0, depth - 1)
            elif depth == 0 and p[1] == on: out.append(now); now = []; continue
        now.append(p)
    out.append(now)
    return [x for x in out if x]


def has(ps, on):
    depth = 0
    for i, p in enumerate(ps):
        if p[0] != 'sign': continue
        if p[1] in OPEN: depth += 1
        elif p[1] in CLOSE: depth = max(0, depth - 1)
        elif depth == 0 and p[1] == on: return i
    return -1


def is_match(ps, i):
    """Whether the brace at i opens the arms of a match."""
    depth = 0
    for k in range(i - 1, -1, -1):
        p = ps[k]
        if p[0] == 'sign' and p[1] in CLOSE: depth += 1
        elif p[0] == 'sign' and p[1] in OPEN:
            if depth == 0: return False
            depth -= 1
        elif depth == 0 and p[1] == 'match': return True
        elif depth == 0 and p[1] in (';', '=', '=>', ',', 'else', 'return', 'in', 'if'): return False
    return False


def is_statement_start(ps):
    return ps and ps[0][1] in ('if', 'for', 'while', 'match', 'let', 'return', 'loop', 'defer', 'errdefer', 'fail', 'break', 'continue', 'provide', 'try')


def inside(ps, i, j):
    """What is between the brackets at i and j: how it is taken apart, what stays on the opening line,
    and the parts."""
    body = ps[i + 1:j]
    b = ps[i][1]
    if not body: return 'none', [], []
    if b in '([': return 'list', [], split(body, ',')
    if is_match(ps, i) or ps[i - 1][1] == 'catch': return 'arms', [], split(body, ',')
    head = []
    k = has(body, '=>')
    if k >= 0: head, body = body[:k + 1], body[k + 1:]
    if has(body, ';') >= 0 or is_statement_start(body) or head: return 'block', head, split(body, ';')
    before = ps[i - 1][1] if i else ''
    # Names with values, or a list of names: a record, what a function needs, or the kinds of an enum.
    if has(body, ',') >= 0 or has(body, ':') == 1 or before in ('needs', 'fails', 'provide'): return 'fields', [], split(body, ',')
    return 'block', [], split(body, ';')


def crowded(ps):
    """Whether some block here has more than one statement in it."""
    at = pairs(ps)
    if has(ps, ';') >= 0: return True
    for i, j in at.items():
        if i < j and ps[i][1] == '{' and len(inside(ps, i, j)[2]) > 1 and inside(ps, i, j)[0] == 'block': return True
    return False


def bare(ps):
    """Without the space before the first."""
    return [(ps[0][0], ps[0][1], False)] + list(ps[1:]) if ps else []


class Stuck(Exception): pass


def lay(ps, indent, tail='', forced=False):
    """The pieces as lines. `tail` is a comma that has to follow."""
    ps = bare(ps)
    pad = ' ' * indent
    if not ps: return []
    if ps[-1][0] == 'note' and len(ps) > 1:
        return [pad + ps[-1][1]] + lay(ps[:-1], indent, tail)
    if has(ps, ';') >= 0:
        out = []
        for s in split(ps, ';'): out += lay(s, indent)
        return out
    at = pairs(ps)
    for i, p in enumerate(ps):
        if i in at or p[1] not in '{}' or p[0] != 'sign': continue
        # Something after a brace that is closed further down, or before one that was opened further up.
        if p[1] == '{' and i + 1 < len(ps) and ps[-1][1] != '=>': return lone(ps, i, indent, tail)
        if p[1] == '}' and any(q[1] not in CLOSE for q in ps[:i]): return lay(ps[:i], indent) + lay(ps[i:], indent - STEP, tail)
    one = pad + show(ps) + tail
    many = crowded(ps)
    if not many and not forced and len(one) <= WIDTH: return [one]
    top, i = [], 0
    while i < len(ps):
        if i in at and at[i] > i: top.append((i, at[i])); i = at[i]
        i += 1
    top = [(i, j) for i, j in top if j > i + 1]
    # A block with several statements is opened, and so is every one it goes on with.
    for i, j in top:
        if ps[i][1] != '{' : continue
        kind = inside(ps, i, j)[0]
        if kind in ('block', 'arms') and (many and crowded(ps[i:j + 1]) or forced and is_chain(ps, i) or is_chain(ps, i) and goes_on(ps, i, j, many)):
            return open_up(ps, i, j, indent, tail)
    if many:
        for i, j in top:
            if crowded(ps[i:j + 1]): return open_up(ps, i, j, indent, tail)
        # The bracket it is in is closed on another line.
        for i, p in enumerate(ps):
            if p[0] == 'sign' and p[1] in OPEN and i not in at and i + 1 < len(ps): return lone(ps, i, indent, tail)
        raise Stuck(one)
    if len(one) <= WIDTH: return [one]
    if any(p[1] == 'fn' for p in ps[:3]) and ps[0][1] in ('fn', 'pub'):
        i = next(k for k, p in enumerate(ps) if p[1] == '(' and k in at)
        if at[i] > i + 1 and (ps[-1][1] == '{' or len(pad + show(ps[:at[i] + 1])) > WIDTH): return open_up(ps, i, at[i], indent, tail)
    # Too long. A block is opened first, then what the line ends with, then the widest there is.
    blocks = [(i, j) for i, j in top if ps[i][1] == '{' and inside(ps, i, j)[0] in ('block', 'arms') and is_chain(ps, i)]
    if blocks: return open_up(ps, *blocks[0], indent, tail)
    joined = broken_at_signs(ps, indent, tail)
    if joined: return joined
    best = None
    for i, j in top:
        if len(pad + show(ps[:i + 1])) > WIDTH: continue
        size = len(show(ps[i:j + 1]))
        if ps[i][1] == '<' or size < 12: continue
        # The last is best, unless one before it is much larger.
        if best is None or size * 2 >= len(show(ps[best[0]:best[1] + 1])): best = (i, j)
    if best: return open_up(ps, *best, indent, tail)
    for i, p in enumerate(ps):
        if p[0] == 'sign' and p[1] in OPEN and i not in at and 0 < i + 1 < len(ps) and has(ps[i + 1:], '=>') != len(ps) - i - 2: return lone(ps, i, indent, tail)
    return [one]


def is_chain(ps, i):
    """Whether the block at i belongs to a statement here: an if, an else, a loop, a function."""
    start = ps[0][1]
    if start == '}': start = ps[1][1] if len(ps) > 1 else ''
    if start in ('if', 'else', 'for', 'while', 'loop', 'provide', 'match', 'try', 'catch', 'pub', 'fn', 'test', 'defer', 'errdefer'): return True
    k = has(ps[:i], '=>')
    if k >= 0: return True
    before = ps[i - 1][1] if i else ''
    if before in ('else', 'try', 'catch'): return True
    return any(p[1] in ('if', 'match', 'else') for p in ps[:i])


def goes_on(ps, i, j, many):
    """Whether a later block of the same if has several statements, so that this one is opened too."""
    if not many: return False
    return j + 1 < len(ps) and ps[j + 1][1] in ('else', 'catch') and crowded(ps[j + 1:])


def lone(ps, i, indent, tail):
    pad = ' ' * indent
    rest = ps[i + 1:]
    head = ps[:i + 1]
    k = has(rest, '=>')
    if ps[i][1] == '{' and k >= 0: head, rest = head + rest[:k + 1], rest[k + 1:]
    if not rest: raise Stuck(show(ps))
    return [pad + show(head)] + lay(rest, indent + STEP, tail)


def open_up(ps, i, j, indent, tail):
    pad = ' ' * indent
    kind, head, parts = inside(ps, i, j)
    if kind == 'none': raise Stuck(show(ps))
    first = ps[:i + 1] + head
    out = lay_head(first, indent)
    b = ps[i][1]
    if kind == 'list' and b == '(':
        hug = hugged(ps, i, j, indent, tail)
        if hug: return hug
    within = ' ' * (indent + STEP)
    if kind == 'list' and b == '[' and has(ps[i + 1:j], 'for') < 0 and not any(p[1] == 'for' for p in level(ps[i + 1:j])):
        line = ''
        for p in parts:
            said = lay(p, indent + STEP)
            if len(said) == 1:
                word = said[0].strip()
                if line and len(within + line + ', ' + word) <= WIDTH: line += ', ' + word; continue
                if line: out.append(within + line)
                line = word
            else:
                if line: out.append(within + line); line = ''
                out += said
        if line: out.append(within + line)
    elif kind == 'list' and b == '[':
        out += lay_choosing(ps[i + 1:j], indent + STEP)
    elif kind in ('list', 'fields') and not any(crowded(p) for p in parts) and len(within + ', '.join(show(bare(p)) for p in parts)) <= WIDTH:
        # All of it on a line of its own, when that is enough.
        out.append(within + ', '.join(show(bare(p)) for p in parts))
    elif kind == 'list':
        # Around a sum in brackets there is nothing to put a comma after.
        call = i > 0 and (ps[i - 1][0] == 'word' and ps[i - 1][1] not in ('if', 'while', 'return', 'in', 'match', 'else', 'assert', 'fail') or ps[i - 1][1] in ('>', '|')) or len(parts) > 1
        for p in parts: out += lay(p, indent + STEP, ',' if call else '')
    else:
        for p in parts: out += lay(p, indent + STEP)
    rest = ps[j:]
    chained = len(rest) > 1 and rest[1][1] in ('else', 'catch') and any(p[1] == '{' for p in rest)
    out += lay(rest, indent, tail, forced=chained)
    return out


def level(ps):
    """The pieces in no bracket."""
    out, depth = [], 0
    for p in ps:
        if p[0] == 'sign' and p[1] in CLOSE: depth = max(0, depth - 1)
        if depth == 0: out.append(p)
        if p[0] == 'sign' and p[1] in OPEN: depth += 1
    return out


def lay_choosing(ps, indent):
    """`x.name for x in all if x.ok`, a line for each part."""
    out, now, depth = [], [], 0
    seen = False
    for p in ps:
        if p[0] == 'sign' and p[1] in OPEN: depth += 1
        elif p[0] == 'sign' and p[1] in CLOSE: depth -= 1
        if depth == 0 and (p[1] == 'for' or p[1] == 'if' and seen) and now:
            out += lay(now, indent); now = []
            seen = True
        now.append(p)
    return out + lay(now, indent)


def lay_head(ps, indent):
    """A line that ends in an opening bracket. When it is still too long, it is taken apart itself."""
    one = ' ' * indent + show(bare(ps))
    if len(one) <= WIDTH: return [one]
    ps = bare(ps)
    at = pairs(ps)
    if ps[0][1] in ('fn', 'pub') and any(p[1] == 'fn' for p in ps[:3]):
        i = next(k for k, p in enumerate(ps) if p[1] == '(' and k in at)
        if at[i] > i + 1: return open_up(ps, i, at[i], indent, '')
    signs = broken_at_signs(ps, indent, '')
    if signs: return signs
    top, i = [], 0
    while i < len(ps):
        if i in at and at[i] > i + 1: top.append((at[i] - i, i, at[i])); i = at[i]
        i += 1
    if top: _, i, j = max(top); return open_up(ps, i, j, indent, '')
    return [one]


def broken_at_signs(ps, indent, tail):
    """A long condition, a line for each `||` part, or each `&&` part when there is no `||`."""
    for sign in ('||', '&&'):
        depth, cuts, start = 0, [], 0
        for k, p in enumerate(ps):
            if p[0] != 'sign': continue
            if p[1] in OPEN: depth += 1
            elif p[1] in CLOSE: depth -= 1
            elif depth == 0 and p[1] == sign and k: cuts.append(k)
        if not cuts: continue
        # Closures between bars aren't conditions.
        out, last = [], 0
        for k in cuts + [len(ps)]:
            part = ps[last:k]
            # Further in than what follows an opening brace, so the two aren't taken for one another.
            here = indent if last == 0 else indent + (STEP * 2 if ps[-1][1] == '{' else STEP)
            said = ' ' * here + show(bare(part)) + (tail if k == len(ps) else '')
            if len(said) > WIDTH: return None
            out.append(said); last = k
        return out
    return None


def hugged(ps, i, j, indent, tail):
    """`f(a, b, { … })` and `f(Thing { … })` open only the last thing, when what is before it fits."""
    parts = split(ps[i + 1:j], ',')
    last = parts[-1]
    if last[-1][1] not in '}]' or last[-1][0] != 'sign': return None
    at = pairs(ps)
    e = j - 1
    while ps[e][1] == ',': e -= 1
    if e not in at: return None
    b = at[e]
    if b <= i or e == b + 1 or len(' ' * indent + show(bare(ps[:b + 1]))) > WIDTH: return None
    # With only a name before the bracket. `if a { b } else { c }` isn't hugged.
    k = b - 1
    while k > i and (ps[k][0] == 'word' or ps[k][1] in ('.', '&')): k -= 1
    if ps[k][1] not in ('(', ',') or any(p[1] in ('if', 'match', 'else', 'catch') for p in ps[k + 1:b]): return None
    if len(parts) > 1 and any(len(show(p)) > 60 for p in parts[:-1]): return None
    return open_up(ps, b, e, indent, tail)


def same(lines):
    """What a file says, without how it is laid out."""
    out = []
    for kind, line in lines:
        if kind == 'raw': out.append(line); continue
        for p in pieces(line):
            if p[1] in (';', ','): continue
            out.append(p[1])
    return out


def rows(text):
    """The file's lines, and which are in a text of several lines and so stay as they are."""
    out, raw = [], False
    for line in text.split('\n'):
        n = line.count('"""')
        out.append(('raw' if raw or n % 2 or n else 'code', line))
        if n % 2: raw = not raw
    return out


def indented(text):
    """Every line as far in as the brackets round it say."""
    out, stack, was = [], [], 0
    for kind, line in rows(text):
        if kind == 'raw':
            # Only the brackets of its first line and its last count.
            code = re.sub(r'""".*?"""|""".*$|^.*?"""', '""', line) if '"""' in line else ''
            here = len(line) - len(line.lstrip(' '))
            out.append(line)
            for p in pieces(code):
                if p[0] != 'sign': continue
                if p[1] in OPEN: stack.append((len(out) - 1, here))
                elif p[1] in CLOSE and stack: stack.pop()
            continue
        if not line.strip(): out.append(''); continue
        ps = pieces(line.strip())
        while ps:
            n = 0
            while n < len(ps) and ps[n][0] == 'sign' and ps[n][1] in CLOSE and n < len(stack) and stack[-1 - n][0] == stack[-1][0]: n += 1
            here = stack[-1][1] if n else stack[-1][1] + STEP if stack else 0
            more = n < len(ps) and n and ps[n][0] == 'sign' and ps[n][1] in CLOSE
            now, ps = (ps[:n], ps[n:]) if more else (ps, [])
            base = here
            if not n and now[0][1] in ('&&', '||', '.', '|', '+', '-', '*', '/', '??') and now[0][0] == 'sign' and out:
                far = len(line) - len(line.lstrip(' ')) - was
                # `.Some(x) => …` starts an arm. Only what goes on from the line before is further in.
                if now[0][1] != '.' or far == STEP and not out[-1].rstrip().endswith(('{', '=>', '[', '(')): here += max(0, min(far, STEP * 2)) if far > 0 else 0
                else: was = len(line) - len(line.lstrip(' '))
            else: was = len(line) - len(line.lstrip(' '))
            out.append(' ' * here + show(bare(now)))
            # What a condition of several lines opens is as far in as its first line.
            if now[0][1] not in ('&&', '||'): base = here
            for p in now:
                if p[0] != 'sign': continue
                if p[1] in OPEN: stack.append((len(out) - 1, base))
                elif p[1] in CLOSE and stack: stack.pop()
    return '\n'.join(out)


def laid(text):
    out = []
    for kind, line in rows(text):
        indent = len(line) - len(line.lstrip(' '))
        if kind == 'raw' or not line.strip() or line.lstrip().startswith('//'): out.append(line); continue
        ps = pieces(line)
        comma = ''
        try: got = lay(ps, indent)
        except Stuck as e: print('left as it is: ' + str(e)[:150], file=sys.stderr); got = [line]
        out += got
    return '\n'.join(out)


def main():
    asks = '--check' in sys.argv
    odd = 0
    for path in [a for a in sys.argv[1:] if a != '--check']:
        text = open(path).read()
        new = text
        for _ in range(4):
            next_ = indented(laid(new))
            if next_ == new: break
            new = next_
        notes = lambda t: sorted(x for x in same(rows(t)) if x.startswith('//'))
        words = lambda t: [x for x in same(rows(t)) if not x.startswith('//')]
        if words(text) != words(new) or notes(text) != notes(new):
            print(path + ': would say something else, so it is left alone', file=sys.stderr); odd = 1; continue
        if new == text: continue
        if asks: print(path); odd = 1
        else: open(path, 'w').write(new)
    return odd


if __name__ == '__main__': sys.exit(main())
