"""Copies the app's own Studio out of ../rolling-blood and readies the copy for a browser.

    python3 tools/studio.py OUT [--own]

Nothing in the app is changed. In the copy, macOS is a stand-in that answers nothing but the time,
and the few files under studio/ go beside the app's own: they say what a browser does instead.
With --own only those are put in, and the app is left as it was last copied."""
import re, os, sys, glob, shutil

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
app = os.path.join(os.path.dirname(here), 'rolling-blood')
out = os.path.abspath(sys.argv[1])

def fresh(path, text):
    """Written only when it says something else, so that what is already built stays built."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if not os.path.exists(path) or open(path).read() != text: open(path, 'w').write(text)

ZERO = {
    'Obj': 'raw: 0', 'Sel': 'raw: 0', 'Point': 'x: 0.0, y: 0.0', 'Size': 'w: 0.0, h: 0.0', 'Rect': 'x: 0.0, y: 0.0, w: 0.0, h: 0.0',
    'Affine': 'a: 1.0, b: 0.0, c: 0.0, d: 1.0, tx: 0.0, ty: 0.0', 'Range': 'at: 0, length: 0', 'Time': 'value: 0, scale: 1, flags: 1, epoch: 0',
}

def answer(sig, clock):
    kind = re.search(r'\) -> (.+)$', sig)
    name = sig[:sig.index('(')]
    if not kind: return '{}'
    kind = kind.group(1)
    if clock and name in ('now', 'wall'): return '{ now }' if kind == 'f64' else '{ now.to_i64() }'
    if kind in ('u64', 'i64', 'i32', 'u32', 'i16', 'u16', 'u8'): return '{ 0 }'
    if kind in ('f64', 'f32'): return '{ 0.0 }'
    if kind == 'bool': return '{ false }'
    if 'CFn' in kind: return '{ std.ffi.CFn.null() }'
    if 'Ptr' in kind: return '{ std.ffi.Ptr.null() }'
    zero = ZERO.get(kind.split('.')[-1])
    return '{ loop {} }' if zero is None else '{ %s { %s } }' % (kind, zero)

def one_line(says):
    """The same, with what is in brackets on one line however the app has it laid out."""
    lines, open_ = [], 0
    for line in says.split('\n'):
        if open_ and line.strip():
            before = lines[-1]
            lines[-1] = before + ('' if before.endswith('(') or line.strip().startswith(')') else ' ' if before.endswith(',') else ', ') + line.strip()
            lines[-1] = re.sub(r', *\)', ')', lines[-1])
        elif not open_: lines.append(line)
        open_ += 0 if line.strip().startswith('//') else line.count('(') - line.count(')')
    return lines

def quiet(text, service, clock):
    """A service of macOS as an ordinary one, and a stand-in for it."""
    head = 'pub extern service %s {' % service
    i = text.index(head)
    j = text.index('\n}\n', i)
    says, does = [], []
    own = service == 'C'
    for line in one_line(text[i + len(head):j]):
        m = re.match(r'(?:@c_symbol\("[^"]*"\) )?fn (.*?)(?: = "[^"]*")?$', line.strip())
        if not m: says.append(line); continue
        sig = m.group(1).replace('@ptr ', '')
        says.append('    fn ' + sig)
        name = sig[:sig.index('(')]
        does.append('    fn ' + sig + ' ' + ('{ %s }' % OVERRIDE[name] if own and name in OVERRIDE else answer(sig, clock)))
    for sig, body in EXTRA if own else []:
        says.append('    fn ' + sig)
        does.append('    fn ' + sig + ' { ' + body + ' }')
    return text[:i] + 'pub service %s {' % service + '\n'.join(says) + '\n}\n\npub layer %s.Quiet(now: f64%s): %s {\n' % (service, ', easel: u64' if own else '', service) + '\n'.join(does) + text[j:]

def provided(space, text):
    def fix(m):
        b = m.group(1)
        b = re.sub(r'\brolling\.mac\.C\b', 'rolling.mac.C.Quiet(0.0, 0)', b)
        b = re.sub(r'\brolling\.bar\.Native\b', 'rolling.bar.Native.Quiet(0.0)', b)
        if space == 'mac': b = re.sub(r'(?<![.\w])C\b(?!\.)', 'C.Quiet(0.0, 0)', b)
        if space == 'bar': b = re.sub(r'(?<![.\w])Native\b(?!\.)', 'Native.Quiet(0.0)', b)
        return 'provide {' + b + '}'
    return re.sub(r'provide \{([^{}]*)\}', fix, text)

# The app's own files by name, each with its namespace. What is changed in them is told by namespace and by the
# name of the function, so it doesn't matter which file of a namespace that is in, or how it is laid out.
files = {}

def only(space, find, what):
    """The one file of a namespace that has it, and where."""
    all_ = [(name, m) for name, (at, text) in files.items() if at == space for m in re.finditer(find, text, re.S | re.M)]
    if len(all_) != 1: raise SystemExit('studio.py: %s is in the app %d times' % (what, len(all_)))
    return all_[0]

def swap(space, name, body):
    """Another body for one function of the app's, whose name and kind stay what they are."""
    file, m = only(space, r'^(?:pub )?fn %s\(' % re.escape(name), 'the function %s.%s' % (space, name))
    text = files[file][1]
    at, open_ = m.end(), 1
    while open_: open_ += {'(': 1, ')': -1}.get(text[at], 0); at += 1
    head = re.compile(r'(?:\s*->\s*[^{]*?)?(?:\s*needs\s*\{[^}]*\})?(?:\s*fails\s*\{[^}]*\})?\s*\{').match(text, at)
    line = text[head.end():text.index('\n', head.end())]
    end = head.end() + len(line) + 1 if line.endswith('}') else text.index('\n}\n', head.end() - 1) + 3
    files[file] = (space, text[:head.end()] + '\n' + body.strip('\n') + '\n}\n' + text[end:])

def constant(space, name, says):
    """Another value for one of the app's long texts."""
    file, m = only(space, r'^((?:pub )?const %s: str = )""".*?^"""\n' % name, 'the text %s.%s' % (space, name))
    text = files[file][1]
    files[file] = (space, text[:m.start()] + m.group(1) + says + '\n' + text[m.end():])

def loose(code):
    """What finds a piece of code wherever its lines are broken."""
    parts = re.findall(r'"[^"]*"|\w+|[^\w\s]', code)
    return r'\s*'.join(',?' if p == ',' else r',?\s*\)' if p == ')' else re.escape(p) for p in parts)

def patch(space, old, new):
    file, m = only(space, loose(old), 'in %s, %r' % (space, old))
    text = files[file][1]
    files[file] = (space, text[:m.start()] + new + text[m.end():])

def add(space, beside, more):
    """More functions, in the file that has `beside`."""
    file, _ = only(space, r'^(?:pub )?fn %s\(' % re.escape(beside), 'the function %s.%s' % (space, beside))
    files[file] = (space, files[file][1] + more)

exec(open(os.path.join(here, 'studio', 'swaps.py')).read())

keep = set()
def put(path, text):
    keep.add(path)
    fresh(os.path.join(out, path), text)

def put_own():
    for path in sorted(glob.glob(here + '/studio/*.blood.part')):
        put('src/web_' + os.path.basename(path).replace('.part', ''), open(path).read())
if '--own' in sys.argv: put_own(); sys.exit()

# macOS itself is asked through a package of its own, which here is part of the app, since it is answered by it.
for path in sorted(glob.glob(app + '/src/**/*.blood', recursive=True) + glob.glob(app + '/packages/mac/src/*.blood')):
    name = os.path.basename(path)
    if name.endswith('_tests.blood') or name in LEFT_OUT: continue
    if name in files: raise SystemExit('studio.py: two files of the app are called %s' % name)
    text = open(path).read()
    files[name] = (re.search(r'^namespace (?:rolling\.)?(\S+)$', text, re.M).group(1), text)
shown = only('shade', r'^    let shown = if s\.next\.raw.*?^    \}\n', 'the small picture of a shader')[1].group(0)
for space, all_ in CONSTS.items():
    for name, says in all_.items(): constant(space, name, says)
for space, beside, more in ADDED: add(space, beside, more.replace('    SHOWN\n', shown))
for space, service in [('mac', 'C'), ('bar', 'Native')]:
    file, _ = only(space, r'^pub extern service %s \{' % service, 'the service %s.%s' % (space, service))
    files[file] = (space, quiet(files[file][1], service, True))
for space, all_ in PATCHES.items():
    for old, new in all_: patch(space, old, new)
for space, all_ in SWAPS.items():
    for name, body in all_.items(): swap(space, name, body)
for name, (space, text) in files.items(): put('src/' + name, provided(space, text))
put_own()

take = app + '/app/sample.take/'
def said(name, file):
    text = open(take + file).read()
    # One part in ten thousand is less than can be seen.
    text = re.sub(r'(\.\d{4})\d+', r'\1', text)
    return 'pub const %s: str = "%s"\n' % (name, text.replace('\\', '\\\\').replace('"', '\\"').replace('$', '\\$').replace('\n', '\\n'))
put('src/web_files.blood', 'namespace rolling.studio\n\n' + said('SAMPLE_TRACK', 'track.json') + said('SAMPLE_EDIT', 'edit.json') + said('SAMPLE_LOOK', 'look.txt'))

for pack in PACKS:
    for path in sorted(glob.glob(app + '/packages/%s/**/*.blood' % pack, recursive=True)):
        if path.endswith('_tests.blood'): continue
        put('packages/' + os.path.relpath(path, app + '/packages'), open(path).read())
put('src/web_main.blood', 'namespace rolling\n\n' + re.search(r'pub const VERSION[^\n]*\n', open(app + '/src/main.blood').read()).group(0))
package = open(app + '/package.blood').read()
package = re.sub(r' *Dep \{ name: "rolling\.mac"[^\n]*\n', '', package)
package = package.replace('"rolling.main"', '"rolling.studio.web_open"').replace('        Dep { name: "shader"', '        Dep { name: "ui.web", source: .Blood }\n        Dep { name: "shader"')
put('package.blood', package)
put('workspace.blood', 'Workspace {\n    members: [%s]\n    %s\n}\n' % (', '.join(['"."'] + ['"packages/%s"' % p for p in PACKS]), re.search(r'toolchain: "[^"]*"', open(app + '/../workspace.blood').read()).group(0)))

for path in glob.glob(out + '/src/*.blood') + glob.glob(out + '/packages/**/*.blood', recursive=True):
    if os.path.relpath(path, out) not in keep: os.remove(path)
