# What the browser's copy of the app does without, and what it does in another way. See tools/studio.py.
# main.blood starts the Mac app.
LEFT_OUT = {'main.blood'}
PACKS = ['kit', 'skill', 'psychoscript', 'phonemes']

E = 'rolling.easel.'
# Calls to macOS that the easel (studio/easel.blood) answers, by name.
OVERRIDE = {
    'retain': E + 'keep(easel, o)', 'release': E + 'drop(easel, o)', 'cf_release': E + 'drop(easel, o)', 'cf_autorelease': 'o',
    'bitmap': E + 'sheet(easel, w, h)', 'bitmap_image': E + 'drawn_out(easel, ctx)',
    'fill_color': E + 'stroke(easel, ctx, 1, [r, g, b, a])', 'stroke_color': E + 'stroke(easel, ctx, 2, [r, g, b, a])',
    'line_width': E + 'stroke(easel, ctx, 3, [w])', 'line_join': E + 'stroke(easel, ctx, 4, [join.to_f64()])',
    'move_to': E + 'stroke(easel, ctx, 5, [x, y])', 'line_to': E + 'stroke(easel, ctx, 6, [x, y])', 'close_path': E + 'stroke(easel, ctx, 7, [])',
    'add_ellipse': E + 'stroke(easel, ctx, 8, [r.x, r.y, r.w, r.h])', 'round_rect': E + 'path(easel, r, rx)', 'add_path': E + 'add_path(easel, ctx, path)',
    'draw_path': E + 'stroke(easel, ctx, 10, [mode.to_f64()])', 'blend_mode': E + 'stroke(easel, c, 11, [mode.to_f64()])',
    'shadow': E + 'shadow(easel, ctx, x, y, blur, color)', 'color': E + 'color(easel, r, g, b, a)',
    'text_position': E + 'stroke(easel, ctx, 14, [x, y])', 'draw_line': E + 'write(easel, line, ctx)', 'line_bounds': E + 'bounds(easel, line)',
    'buffer_width': E + 'film_width(easel)',
}
# And what the copy asks of it beside those.
EXTRA = [
    ('blank() -> Obj', E + 'blank(easel)'),
    ('over(top: Obj, under: Obj) -> Obj', E + 'over(easel, top, under)'),
    ('place(i: Obj, k: f64, x: f64, y: f64) -> Obj', E + 'place(easel, i, k, x, y)'),
    ('crop(i: Obj, x: f64, y: f64, w: f64, h: f64) -> Obj', E + 'crop(easel, i, x, y, w, h)'),
    ('fade(i: Obj, alpha: f64) -> Obj', E + 'fade(easel, i, alpha)'),
    ('masked(top: Obj, under: Obj, mask: Obj) -> Obj', E + 'masked(easel, top, under, mask)'),
    ('blur(i: Obj, by: f64) -> Obj', E + 'blur(easel, i, by)'),
    ('glass(i: Obj, by: f64, dark: bool) -> Obj', E + 'glass(easel, i, by, dark)'),
    ('flood(c: Obj) -> Obj', E + 'flood(easel, ' + E + 'color_of(easel, c))'),
    ('rounded(x: f64, y: f64, w: f64, h: f64, r: f64, thin: f64, c: Obj) -> Obj', E + 'rounded(easel, x, y, w, h, r, thin, ' + E + 'color_of(easel, c))'),
    ('drawn(t: Obj, on: bool) -> Obj', E + 'drawn(easel, t, on)'),
    ('filmed(film: Obj, round: f64, x: f64, y: f64, w: f64, h: f64) -> Obj', E + 'filmed(easel, film, round, x, y, w, h)'),
    ('slope(soft: bool, from: (f64, f64), to: (f64, f64), a: Obj, b: Obj) -> Obj', E + 'slope(easel, soft, from, to, ' + E + 'color_of(easel, a), ' + E + 'color_of(easel, b))'),
    ('light(x: f64, y: f64, reach: f64, c: Obj) -> Obj', E + 'light(easel, x, y, reach, ' + E + 'color_of(easel, c))'),
    ('seen(i: Obj, part: [f64; 4], fine: f64, to: [f64; 8]) -> Obj', E + 'seen(easel, i, part, fine, to)'),
    ('extent(i: Obj) -> Rect', E + 'extent(easel, i)'),
    ('room(w: u64, h: u64, kind: u64) -> Obj', E + 'room(easel, w, h, kind)'),
    ('paint(i: Obj, to: Obj, w: u64, h: u64)', E + 'paint(easel, i, to, w, h)'),
    ('pipe(code: str, corners: str, name: str, mixed: bool) -> Obj', E + 'pipe(easel, code, corners, name, mixed)'),
    ('pass(pipe: Obj, to: Obj, from: Vec<Obj>, first: [u8], second: [u8], third: [u8])', E + 'pass(easel, pipe, to, from, first, second, third)'),
    ('wipe(to: Obj)', E + 'wipe(easel, to)'),
    ('letters(pipe: Obj, to: Obj, from: [Obj; 3], page: [u8], parts: [u8], times: u64)', E + 'letters(easel, pipe, to, from, page, parts, times)'),
    ('face(family: str, weight: u64, size: f64) -> Obj', E + 'face(easel, family, weight, size)'),
    ('line(text: str, face: Obj, c: Obj) -> (Obj, f64)', E + 'line(easel, text, face, c)'),
    ('film(t: f64) -> Obj', E + 'film(easel, t)'),
]

C = 'rolling.mac.C.'
SWAPS = {
    'image': {
        'crop': '    %scrop(i, x, y, w, h)' % C,
        'over': '    %sover(top, under)' % C,
        'place': '    %splace(i, scale, x, y)' % C,
        'fade': '    %sfade(i, alpha)' % C,
        'masked': '    %smasked(top, under, mask)' % C,
        'color': '    %scolor(r, g, b, a)' % C,
        'from_buffer': '    %sdrawn(b, false)' % C,
        'from_texture': '    %sdrawn(t, false)' % C,
        'rounded': '    %srounded(x, y, w, h, r, 0.0, ink)' % C,
        'block': '    %srounded(x, y, w, h, r, 0.0, color(c.r, c.g, c.b, 1.0))' % C,
        'blurred': '    %sblur(i, radius)' % C,
        'glass': '    %sglass(i, soft, dark)' % C,
        'slope': '    %sslope(kind == "CISmoothLinearGradient", from, to, a, b)' % C,
        'light': '    %slight(x, y, reach, tint(rgb, strength))' % C,
        # Bands are kept away where the ramp is drawn.
        'grained': '    crop(i, 0.0, 0.0, w, h)',
        'extent': '    %sextent(i)' % C,
        'empty': '    %sblank()' % C,
        'flood': '    %sflood(ink)' % C,
        'endless': '    i',
        'plain': '    crop(%sflood(tint(rgb, alpha)), 0.0, 0.0, w, h)' % C,
        'finish': '''    let image = rolling.mac.C.retain(rolling.mac.C.drawn(rolling.mac.C.bitmap_image(ctx), false))
    Sprite { image, w: w.to_f64(), h: h.to_f64(), ax, ay }''',
        'rim': '''    let thin = std.f64.max(1.0, s.scale)
    let all = empty()
    for i in 0..std.num.max(1u64, panes.len()) {
        let (x, y) = if panes.is_empty() { (s.x, s.y) } else { s.at(panes[i].x, panes[i].y) }
        let (w, h) = if panes.is_empty() { (s.w, s.h) } else { (panes[i].w * s.scale, panes[i].h * s.scale) }
        all = over(rolling.mac.C.rounded(x, canvas_h - y - h, w, h, radius * s.scale, thin, color(1.0, 0.97, 0.94, bright)), all)
    }
    all''',
        'seen': '''    let p = m.ahead(part)
    let (x0, y0) = (std.f64.floor(p.x0), std.f64.floor(p.y0))
    let (x1, y1) = (std.f64.ceil(p.x1), std.f64.ceil(p.y1))
    if x1 - x0 < 2.0 || y1 - y0 < 2.0 { return empty() }
    if m.is_straight() {
        let (left, low) = m.at(x0, y0)
        let (right, high) = m.at(x1, y1)
        let (zx, zy) = m.at(0.0, 0.0)
        return crop(place(flat, (right - left) / (x1 - x0), zx, zy), left, low, right - left, high - low)
    }
    let (a, b, c, d) = (m.at(x0, y1), m.at(x1, y1), m.at(x1, y0), m.at(x0, y0))
    rolling.mac.C.seen(flat, [x0, y0, x1 - x0, y1 - y0], fine, [a.0, a.1, b.0, b.1, c.0, c.1, d.0, d.1])''',
    },
    'scene': {
        'new_buffer': '    rolling.mac.C.room(w, h, 80)',
        'paint_with': '    rolling.mac.C.paint(image, into, w.to_u64(), h.to_u64())',
        # A backdrop is a few sums for each pixel here, so there is nothing to gain by keeping it.
        'Scene.settled': '    was',
        # All that puts a recorded picture right is done as it is read.
        'tidy': '''    let round: f64 = 0.0
    for w in s.windows { round = rolling.image.bend(w.1 * scale) }
    if s.look.window_buttons || s.buttons.is_empty() { return rolling.mac.C.filmed(picture, round, 0.0, 0.0, 0.0, 0.0) }
    let b = s.buttons[0]
    let x = std.f64.max(1.0, b.x - 4.0)
    rolling.mac.C.filmed(picture, round, x * scale, (s.window_h - b.y - b.h - 3.0) * scale, (b.x + b.w + 4.0 - x) * scale, (b.h + 6.0) * scale)''',
        'Scene.start': '''    rolling.mac.C.paint(image, into, s.w.to_u64(), s.h.to_u64())
    Job { task: rolling.mac.NIL, mark: rolling.mac.NIL }''',
    },
    'shade': {
        'graphics': '    rolling.easel.SOMETHING',
        'Card.open': '    Card { device: rolling.easel.SOMETHING, queue: rolling.easel.SOMETHING, context: rolling.easel.SOMETHING, kits: [], pipes: .None }',
        'room_for': '    rolling.mac.C.room(w, h, kind)',
        # Only shaders that come with the app are drawn here, and a browser can't be asked how long one took.
        'Card.bears': '    ()',
        'compiled': '    rolling.mac.C.pipe(code, corners, name, mixed)',
        'pass_with': '    rolling.mac.C.pass(pipeline, to, from, first, second, third)',
        'into_texture': '    rolling.mac.C.paint(picture, to, w, h)',
        'Card.kit': '''    for i in 0..c.kits.len() { if c.kits[i].id == id { return i } }
    let (_, schema, part) = load(id)?
    let text = written(id) ?? ""
    let code = shader.assemble("$text${rolling.easel.READING}${match part { .Over => rolling.easel.PICTURE, .Cut => rolling.easel.PICTURES, .Ground => "" }}")
    code = code.replace("shade(pos.xy / frame.resolution, pos.xy)", "shade((pos.xy + starting.xy) / frame.resolution, pos.xy + starting.xy)")
    // What takes long and changes gently is worked out at the points of a grid, as on the Mac.
    let gridded = part is .Ground && code.contains("fn field(px: vec2f) -> vec4f")
    let counted = gridded && code.contains("fn once(k: i32) -> vec4f")
    let main = if gridded { code.replace("fn field(px: vec2f)", "fn field_sum(px: vec2f)") } else { code.clone() }
    if gridded { main.push(rolling.easel.GRID) }
    let inner = code.clone()
    if counted { inner = inner.replace("fn once(k: i32)", "fn once_sum(k: i32)"); inner.push(rolling.easel.STRIP) }
    inner.push(rolling.easel.FIELD_OUT)
    let pipeline = compile(c.device, main, "shader_fs_pm")?
    let once = if counted { compile(c.device, "$code${rolling.easel.ONCE_OUT}", "shader_once")? } else { rolling.mac.NIL }
    let field = if gridded { compile(c.device, inner, "shader_field")? } else { rolling.mac.NIL }
    c.kits.push(Kit { id: id.clone(), schema: move schema, pipeline, part, field, once })
    c.kits.len() - 1''',
    },
    'letters': {
        'Press.draw': '''    let k = turn % 3 + if behind { 3 } else { 0 }
    if p.layers[k].raw == 0 { p.layers[k] = rolling.shade.texture(p.device, p.w, p.h) }
    let to = p.layers[k]
    rolling.mac.C.wipe(to)
    p.lay(to, jobs, signs, at, flow, lamp)
    to''',
    },
    'studio': {
        'menus': '    ()',
        # The page holds on to what was changed itself.
        'keep': '    ()',
        # A browser keeps the rest of the Mac's shortcuts for itself.
        'keys_for': '''    for k in KEYS { if k.0 == said && (!k.1.contains("⌘") || k.1.ends_with("Z")) { return k.1.clone() } }
    ""''',
    },
    'caption': {
        'font': '    rolling.mac.C.face(family, weight, size)',
        'line': '    rolling.mac.C.line(words, font, color)',
        'has': '''    for d in DESIGNS { if d.0 == family { return true } }
    for d in WIDTHS { if d.0 == family { return true } }
    for f in rolling.easel.FAMILIES { if f == family { return true } }
    family.is_empty()''',
        # The pane is cut out by its shape, not by a picture of it.
        'Set.draw': '''    let words = rolling.image.place(s.words(age), 1.0, x, y)
    if s.pane is .None { return rolling.image.over(words, rolling.image.place(s.plate.image, 1.0, x, y)) }
    let margin = (s.plate.w - s.w) / 2.0
    let glass = rolling.image.glass(ground, x, y, s.plate.w, s.plate.h, s.size * 0.5, s.pane is .Dark)
    let shape = %srounded(x + margin, y + margin, s.w, s.h, s.size * 0.5, 0.0, %scolor(1.0, 1.0, 1.0, 1.0))
    rolling.image.over(words, rolling.image.masked(glass, rolling.image.empty(), shape))''' % (C, C),
        'families': '''    [f.clone() for f in rolling.easel.FAMILIES]''',
    },
    'reel': {
        'open': '    Reel { asset: rolling.mac.NIL, starts: [0.0], reader: rolling.mac.NIL, output: rolling.mac.NIL, now: rolling.mac.NIL, at: 0, turned: 1 }',
        'Shelf.frame': '    rolling.mac.C.film(t)',
        # The page has the film ready by itself, so no reader is started before a cut.
        'Shelf.expect_of': '    ()',
        # This writes to memory that macOS hands out. There is none here, and nothing to read with it.
        'Reel.leap': '    false',
    },
    'mac': {'send': '', 'string': '    NIL', 'put': ''},
}
PATCHES = {
    'caption': [('rolling.mac.C.get(rolling.mac.C.class(c"CIImage"), rolling.mac.C.sel(c"emptyImage"))', 'rolling.mac.C.blank()')],
    'shade': [
        ('let i = rolling.image.from_texture(s.drawn(n, t, rolling.mac.NIL, k, view.x * k, view.y * k), s.h.to_f64())', 'let i = rolling.mac.C.drawn(s.drawn(n, t, rolling.mac.NIL, k, view.x * k, view.y * k), true)'),
        ('rolling.mac.C.get(i, rolling.mac.C.sel(c"imageByClampingToExtent"))', 'i'),
    ],
    'letters': [
        ('for i in 0..3u64 { let _ = rolling.mac.C.at_index(pen, rolling.mac.C.sel(c"setFragmentTexture:atIndex:"), three[i], i) }', ''),
        ('rolling.mac.C.set_bytes(pen, rolling.mac.C.sel(c"setVertexBytes:length:atIndex:"), page, 1)', ''),
        ('rolling.mac.C.set_bytes(pen, rolling.mac.C.sel(c"setFragmentBytes:length:atIndex:"), page, 0)', ''),
        ('rolling.mac.C.set_bytes(pen, rolling.mac.C.sel(c"setVertexBytes:length:atIndex:"), rolling.shade.floats(all.slice(from, to)), 0)', ''),
        ('rolling.mac.C.draw_many(pen, rolling.mac.C.sel(c"drawPrimitives:vertexStart:vertexCount:instanceCount:"), 4, 0, 4, (to - from) / EACH)', 'rolling.mac.C.letters(p.pipeline, pen, three, page, rolling.shade.floats(all.slice(from, to)), (to - from) / EACH)'),
    ],
}
# The app's passes, in the browser's language.
CONSTS = {
    'shade': {'ROOM': 'rolling.easel.METAL'}, 'cross': {'CODE': '"${rolling.easel.ALL_OF_IT}${rolling.easel.CROSSING}"'},
    'smear': {'CODE': '"${rolling.easel.ALL_OF_IT}${rolling.easel.SMEARING}"'}, 'finish': {'CODE': '"${rolling.easel.ALL_OF_IT}${rolling.easel.FINISHING}"'},
    'letters': {'CODE': '"${rolling.easel.ALL_OF_IT}${rolling.easel.LETTERS}"'},
}

# What the page asks of the app's own parts beside what they do on the Mac.
ADDED = [
    ('player', 'Player.wanted', '''
/// Has the frame that is on show drawn again.
pub fn Player.stale(mut p: Player) needs { rolling.mac.C } {
    if p.playing { return }
    // The picture a join goes on from may have been drawn before the film was there.
    for s in mut p.scene {
        s.frozen.clear()
        for c in mut s.cross { c.held = 0 }
        for q in mut s.seams { q.1.let_go() }
    }
    p.drawn = .None
}
'''),
    ('shade', 'Card.sample', '''
/// The same small picture as `sample`, in a texture.
pub fn Card.sample_into(mut c: Card, id: str, w: u64, h: u64, to: rolling.mac.Obj) needs { rolling.mac.C, std.sys.Fs, std.Unsafe } fails { Broken } {
    let s = c.shade(id, [], w, h)?
    defer s.close()
    SHOWN
    rolling.mac.C.paint(shown, to, w, h)
}
'''),
]
