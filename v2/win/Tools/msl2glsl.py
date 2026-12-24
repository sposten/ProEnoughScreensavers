#!/usr/bin/env python3
"""msl2glsl.py <outdir> <file.metal> ...   Translates our Metal shaders to GLSL 4.10, one file per entry point.

The Metal files stay the only source. Each vertex/fragment function becomes <name>.vert/.frag holding just the helpers it
uses; `kernel` functions that write one texture become <name>.frag, drawn once per layer. Conventions the C# engine relies on:
  * textures keep Metal's layout (row 0 = top): vertex shaders multiply y by uClip.x, which is -1 when drawing to a texture
  * uClip.y = 1 when clip z is already 0..1 (glClipControl), 0 to remap it
  * `//@blk Name slot` and `//@tex name unit` lines list the uniform blocks and samplers
"""
import os, re, sys

PRE = '''#version 410
#define PI 3.14159265359
#define TAU 6.28318530718
#define atan2 atan
float sq(float x) { return x * x; } vec2 sq(vec2 x) { return x * x; } vec3 sq(vec3 x) { return x * x; }
// pow() of a negative number and smoothstep() with swapped edges are undefined in GLSL; Metal's behaviour is spelled out here
float pw(float x, float y) { return pow(max(x, 0.0), y); }
vec3 pw(vec3 x, float y) { return pow(max(x, vec3(0)), vec3(y)); }
float fmod(float x, float y) { return x - y * trunc(x / y); }
float sstep(float a, float b, float x) { float k = clamp((x - a) / (b - a), 0.0, 1.0); return k * k * (3 - 2 * k); }
vec2 sstep(vec2 a, vec2 b, vec2 x) { vec2 k = clamp((x - a) / (b - a), 0.0, 1.0); return k * k * (3 - 2 * k); }
vec3 sstep(float a, float b, vec3 x) { vec3 k = clamp((x - a) / (b - a), 0.0, 1.0); return k * k * (3 - 2 * k); }
vec2 sstep(float a, float b, vec2 x) { return sstep(vec2(a), vec2(b), x); }
vec3 selectLt(vec3 a, vec3 b, vec3 x, float y) { return mix(a, b, lessThan(x, vec3(y))); }
bool finite(vec3 c) { return !(any(isnan(c)) || any(isinf(c))); }
'''
# uint becomes int: GLSL compilers differ on mixing the two, and nothing here needs the top bit
TYPES = {'uint': 'int', 'float4x4': 'mat4', 'float3x3': 'mat3', 'float2x2': 'mat2'}
for n in '234':
    TYPES['float' + n] = 'vec' + n; TYPES['int' + n] = 'ivec' + n; TYPES['uint' + n] = 'ivec' + n; TYPES['bool' + n] = 'bvec' + n
SAMPLER = {'texture2d': 'sampler2D', 'texture3d': 'sampler3D', 'texturecube': 'samplerCube', 'depth2d_array': 'sampler2DArrayShadow'}


def close(s, i):                                   # index of the bracket matching s[i]
    d = 0; o = s[i]; c = {'(': ')', '{': '}', '[': ']'}[o]
    for j in range(i, len(s)):
        d += (s[j] == o) - (s[j] == c)
        if d == 0: return j
    raise SystemExit('unbalanced ' + s[i:i + 60])


def split(s, sep=','):                             # split at depth 0
    out, d, k = [], 0, 0
    for i, ch in enumerate(s):
        if ch in '([{': d += 1
        elif ch in ')]}': d -= 1
        elif ch == sep and d == 0: out.append(s[k:i]); k = i + 1
    out.append(s[k:]); return [x.strip() for x in out if x.strip()]


def calls(s, name, fn):                            # rewrite name(args), innermost last
    k = 0
    while True:
        m = re.compile(r'(?<![\w.])' + name + r'\s*\(').search(s, k)
        if not m: return s
        a = m.end() - 1; b = close(s, a); r = fn(split(s[a + 1:b])); s = s[:m.start()] + r + s[b + 1:]; k = m.start() + 1


def methods(s):                                    # tex.sample(...), .read, .get_width
    k = 0
    while True:
        m = re.compile(r'\b(\w+)\.(sample_compare|sample|gather|read|get_width|get_height|write)\s*\(').search(s, k)
        if not m: return s
        t, f = m.group(1), m.group(2); a = m.end() - 1; b = close(s, a); v = split(s[a + 1:b])
        if f == 'sample':
            lod = re.fullmatch(r'level\((.*)\)', v[2]) if len(v) > 2 else None
            r = 'textureLod(%s, %s, float(%s))' % (t, v[1], lod.group(1)) if lod else 'texture(%s, %s)' % (t, v[1])
        elif f == 'sample_compare': r = 'texture(%s, vec4(%s, %s, %s))' % (t, v[1], v[2], v[3])
        elif f == 'gather': r = 'textureGather(%s, %s, %d)' % (t, v[1], 'xyzw'.index(v[3][-1]))
        elif f == 'read': r = 'texelFetch(%s, ivec2(%s), 0)' % (t, v[0])
        elif f == 'write': r = 'outColor = ' + v[0]
        else: r = ('uSize.%s' if t == KOUT else 'textureSize(' + t + ', 0).%s') % ('x' if f == 'get_width' else 'y')
        s = s[:m.start()] + r + s[b + 1:]; k = m.start() + 1


def decls(s):                                      # float3 a = 0, b = c;  ->  vec3 a = vec3(0), b = c;
    def fix(m):
        t = m.group(1); out = []
        for d in split(m.group(2)):
            q = re.fullmatch(r'(\w+)\s*=\s*(-?[\d.]+(?:e-?\d+)?)', d); out.append('%s = %s(%s)' % (q.group(1), t, q.group(2)) if q else d)
        return t + ' ' + ', '.join(out) + ';'
    return re.sub(r'\b(vec[234])\s+(\w+\s*(?:=|,)[^;]*);', fix, s)


KOUT = None


def body(s):
    s = methods(s)
    s = calls(s, 'pow', lambda a: 'sq(%s)' % a[0] if re.fullmatch(r'2(\.0?)?', a[1]) else 'pw(%s, %s)' % (a[0], a[1]))
    s = calls(s, 'smoothstep', lambda a: 'sstep(%s)' % ', '.join(a))
    def sel(a):
        x, y = a[2].split(' < '); return 'selectLt(%s, %s, %s, %s)' % (a[0], a[1], x, y)
    s = calls(s, 'select', sel)
    for q in ('all', 'any'):
        def rel(a, q=q):
            for op, f in ((' >= ', 'greaterThanEqual'), (' <= ', 'lessThanEqual'), (' < ', 'lessThan'), (' > ', 'greaterThan')):
                if op in a[0]: x, y = a[0].split(op); return '%s(%s(%s, %s))' % (q, f, x, y)
            return '%s(%s)' % (q, a[0])
        s = calls(s, q, rel)
    s = re.sub(r'\ball\(isfinite\((\w+)\)\)', r'finite(\1)', s)
    s = re.sub(r'\(void\)\s*\w+;', '', s)
    s = re.sub(r'\b(' + '|'.join(TYPES) + r')\b', lambda m: TYPES[m.group(1)], s)
    s = re.sub(r'\b(0x[0-9a-fA-F]+|\d+)u\b', r'\1', s); s = re.sub(r'\bin\b', 'IN', s)
    s = re.sub(r'(finite\((\w+)\)\)\s*\2) = 0;', r'\1 = vec3(0);', s)
    s = re.sub(r'\b([ki]) % 2 \?', r'(\1 % 2) != 0 ?', s); s = re.sub(r'\(i \?', '(i != 0 ?', s)
    s = s.replace('; g = 0;', '; g = vec2(0);').replace('o.col = 0;', 'o.col = vec3(0);').replace('discard_fragment()', 'discard')
    s = re.sub(r'const (\w+) (\w+)\[(\d+)\] = \{([^{}]*)\};', r'const \1 \2[\3] = \1[\3](\4);', s)
    if 'length_squared' in s: s = re.sub(r'\blength_squared\(', 'len2(', s)
    if re.search(r'\bfmod\(bp', s): s = re.sub(r'\bfmod\(bp', 'fmod2(bp', s)
    s = re.sub(r'\bu\.hdr \?', 'u.hdr != 0 ?', s); s = re.sub(r'if \(u\.hdr\)', 'if (u.hdr != 0)', s)
    return decls(s)


class Fn: pass


def param(p):
    q = Fn(); q.attr = dict((a, b) for a, b in re.findall(r'\[\[(\w+)(?:\((\d+)\))?\]\]', p)); p = re.sub(r'\[\[.*?\]\]', '', p).strip()
    m = re.fullmatch(r'(.*?)\s*(\w+)', p); q.type, q.name = m.group(1).strip(), m.group(2); return q


def preprocess(src):                               # KIT is off on the PC so far; typedefs and templates go
    out, keep = [], [True]
    for l in src.split('\n'):
        if l.startswith('#ifdef'): keep.append(False)
        elif l.startswith('#else') and len(keep) > 1: keep[-1] = not keep[-1]
        elif l.startswith('#endif') and len(keep) > 1: keep.pop()
        elif all(keep) and not l.startswith(('typedef', 'template', '#define KRIG')): out.append(l)
    return re.sub(r'\bShTex\b', 'depth2d_array<float>', re.sub(r' KRIG\b', '', '\n'.join(out)))


def parse(src):
    src = re.sub(r'//[^\n]*', '', src); src = preprocess(re.sub(r'/\*.*?\*/', '', src, flags=re.S))
    items, i = [], 0
    while i < len(src):
        if src[i].isspace(): i += 1; continue
        if src[i] == '#':
            j = src.index('\n', i); l = src[i:j]; i = j
            if not re.match(r'#(include|define (PI|TAU)\b)', l): items.append(('def', re.match(r'#define (\w+)', l).group(1), l))
            continue
        j = min(x for x in (src.find(';', i), src.find('{', i)) if x >= 0); h = src[i:j]
        if h.startswith('using'): i = j + 1; continue
        if h.startswith('constexpr sampler'): i = src.index(';', i) + 1; continue
        if h.startswith('struct'):
            e = close(src, j); n = h.split()[1]; fields = []
            for d in src[j + 1:e].split(';'):
                if not d.strip(): continue
                at = re.findall(r'\[\[(\w+)', d); d = re.sub(r'\[\[.*?\]\]', '', d).strip(); t, r = d.split(None, 1); t = TYPES.get(t, t)
                for v in split(r): fields.append((t, v, at))
            items.append(('struct', n, fields)); i = src.index(';', e) + 1; continue
        if h.startswith('constant '):
            e = src.index(';', i); d = src[i + 9:e]; m = re.match(r'(\w+)\s+(\w+)\s*(\[\d+\])?', d); t = TYPES.get(m.group(1), m.group(1)); r = d[d.index('=') + 1:].strip()
            if m.group(3): r = t + m.group(3) + '(' + r.strip('{} ') + ')'
            items.append(('const', m.group(2), 'const %s %s%s = %s;' % (t, m.group(2), m.group(3) or '', body(r)))); i = e + 1; continue
        a = src.index('(', i); b = close(src, a); f = Fn(); f.head = src[i:a].split(); f.name = f.head[-1]; f.params = [param(p) for p in split(src[a + 1:b])]
        f.kind = f.head[0] if f.head[0] in ('vertex', 'fragment', 'kernel') else 'helper'; f.ret = TYPES.get(f.head[-2], f.head[-2])
        k = b + 1
        while src[k].isspace(): k += 1
        if src[k] == ';': i = k + 1; f.body = None; items.append(('proto', f.name, f)); continue
        e = close(src, k); f.body = src[k:e + 1]; i = e + 1; items.append(('fn', f.name, f))
    return items


def main():
    global KOUT
    out, files = sys.argv[1], sys.argv[2:]; os.makedirs(out, exist_ok=True)
    items = parse('\n'.join(open(f).read() for f in files)); structs = {n: x for k, n, x in items if k == 'struct'}
    # constant references are globals in GLSL: drop them from helper signatures and calls
    shared, drop = {}, {}
    for k, n, f in items:
        if k in ('fn', 'proto') and f.kind == 'helper':
            idx = [i for i, p in enumerate(f.params) if p.type.startswith('constant ')]
            if idx: drop[n] = idx
            for i in idx: shared[f.params[i].name] = f.params[i]
    def undrop(s):
        for n, idx in drop.items(): s = calls(s, n, lambda a, n=n, idx=idx: '%s(%s)' % (n, ', '.join(x for i, x in enumerate(a) if i not in idx)))
        return s
    def sig(f):
        ps = []
        for i, p in enumerate(f.params):
            if f.name in drop and i in drop[f.name]: continue
            t = p.type; nm = 'IN' if p.name == 'in' else p.name; m = re.match(r'((?:texture|depth)\w+)<', t)
            if m: ps.append(SAMPLER[m.group(1)] + ' ' + nm); continue
            io = 'inout ' if '&' in t else ''; t = t.replace('thread', '').replace('&', '').strip(); ps.append(io + TYPES.get(t, t) + ' ' + nm)
        return '%s %s(%s)' % (f.ret, f.name, ', '.join(ps))
    text = {}
    for k, n, x in items:
        if k == 'def': text[id(x)] = body(x)
        elif k == 'struct': text[id(x)] = 'struct %s { %s };' % (n, ' '.join('%s %s;' % (t, v) for t, v, _ in x))
        elif k == 'const': text[id(x)] = x
        elif k == 'proto': text[id(x)] = sig(x) + ';'
        elif x.kind == 'helper': text[id(x)] = sig(x) + ' ' + undrop(body(x.body))
    count = 0
    for k, n, f in items:
        if k != 'fn' or f.kind == 'helper': continue
        KOUT = next((p.name for p in f.params if 'write' in p.type), None)
        main_ = undrop(body(f.body)); decl, meta, args = [], [], []
        blocks = {}
        loc = 0
        for p in f.params:
            m = re.match(r'const\s+device\s+(\w+)', p.type)
            if m:                                  # vertex and instance arrays arrive as attributes, numbered in order
                fl = structs[m.group(1)]
                for t, v, _ in fl: decl.append('layout(location = %d) in %s a%s_%s;' % (loc, t, p.name, v)); loc += 4 if t == 'mat4' else 1
                main_ = re.sub(r'\b%s\[\w+\]' % p.name, '%s(%s)' % (m.group(1), ', '.join('a%s_%s' % (p.name, v) for _, v, _ in fl)), main_)
            elif 'buffer' in p.attr: blocks[p.name] = (p.type, p.attr['buffer'])
            elif 'texture' in p.attr and p.name != KOUT:
                decl.append('uniform %s %s;' % (SAMPLER[re.match(r'\w+', p.type).group(0)], p.name)); meta.append('//@tex %s %s' % (p.name, p.attr['texture']))
        need, todo = set(), [main_] + [p.type for p in f.params] + [f.ret]
        while todo:
            for w in set(re.findall(r'\b[A-Za-z_]\w*', todo.pop())):
                for kk, nn, xx in items:
                    if nn == w and id(xx) not in need and not (kk == 'fn' and xx.kind != 'helper'): need.add(id(xx)); todo.append(text[id(xx)])
        lib = [text[id(x)] for kk, nn, x in items if id(x) in need]; alltext = '\n'.join(lib) + main_
        for name, p in shared.items():
            if name not in blocks and re.search(r'\b%s\b' % name, alltext): blocks[name] = (p.type, '0' if name == 'F' else '1')
        bl = []
        for name, (t, slot) in blocks.items():
            m = re.match(r'constant\s+(\w+)\s*([&*])', t); ty = TYPES.get(m.group(1), m.group(1)); arr = '[%s]' % os.environ.get('ARRAY_' + name, '20') if m.group(2) == '*' else ''
            bl.append('layout(std140) uniform Blk_%s { %s %s%s; };' % (name, ty, name, arr)); meta.append('//@blk Blk_%s %s' % (name, slot))
            if ty in structs and text[id(structs[ty])] not in lib: lib.insert(0, text[id(structs[ty])])
        # structs, then blocks and samplers, then everything that uses them
        st = [x for x in lib if x.startswith('struct')]; rest = [x for x in lib if not x.startswith('struct')]
        g = '\n'.join(meta) + '\n' + '\n'.join(st + bl + decl)
        if f.kind == 'vertex':
            if f.ret == 'vec4':                    # position only (shadow maps)
                structs['P4'] = [('vec4', 'p', ['position'])]; rest.append('struct P4 { vec4 p; };'); main_ = re.sub(r'return ([^;]*);', r'return P4(\1);', main_); f.ret = 'P4'
            fl = structs[f.ret]; vary = ''.join('%sout %s v_%s;\n' % ('flat ' if 'flat' in a else '', t, v) for t, v, a in fl if 'position' not in a); pos = next(v for t, v, a in fl if 'position' in a)
            vs = ', '.join('int ' + p.name for p in f.params if 'vertex_id' in p.attr or 'instance_id' in p.attr); ca = ', '.join('gl_VertexID' if 'vertex_id' in p.attr else 'gl_InstanceID' for p in f.params if 'vertex_id' in p.attr or 'instance_id' in p.attr)
            e = '%suniform vec2 uClip;\n%s\n%s %s(%s) %s\nvoid main() {\n  %s o_ = %s(%s);\n  gl_Position = vec4(o_.%s.x, o_.%s.y * uClip.x, uClip.y > .5 ? o_.%s.z : 2 * o_.%s.z - o_.%s.w, o_.%s.w);\n%s}\n' % (
                vary, '\n'.join(rest), f.ret, n, vs, main_, f.ret, n, ca, pos, pos, pos, pos, pos, pos, ''.join('  v_%s = o_.%s;\n' % (v, v) for t, v, a in fl if 'position' not in a)); ext = '.vert'
        elif f.kind == 'fragment':
            si = next((p for p in f.params if 'stage_in' in p.attr), None); fl = structs[si.type]; ext = '.frag'
            vary = ''.join('%sin %s v_%s;\n' % ('flat ' if 'flat' in a else '', t, v) for t, v, a in fl if 'position' not in a)
            e = '%slayout(location = 0) out vec4 outColor;\n%s\n%s %s(%s IN) %s\nvoid main() {\n  %s i_;\n%s  outColor = %s(i_);\n}\n' % (vary, '\n'.join(rest), f.ret, n, si.type, main_, si.type,
                ''.join('  i_.%s = %s;\n' % (v, 'gl_FragCoord' if 'position' in a else 'v_' + v) for t, v, a in fl), n)
        else:
            tid = next(p for p in f.params if 'thread_position_in_grid' in p.attr); t = TYPES[tid.type]; ext = '.frag'
            e = 'layout(location = 0) out vec4 outColor;\nuniform ivec3 uSize; uniform int uLayer;\n%s\nvoid main() {\n  %s %s = %s(ivec3(ivec2(gl_FragCoord.xy), uLayer));\n  %s\n}\n' % ('\n'.join(rest), t, tid.name, t, main_)
        if 'len2(' in e: e = 'float len2(vec3 v) { return dot(v, v); }\n' + e
        if 'fmod2(' in e: e = 'vec2 fmod2(vec2 x, float y) { return x - y * trunc(x / y); }\n' + e
        open(os.path.join(out, n + ext), 'w').write(PRE + g + '\n' + e); count += 1
    if any(n == 'stage_shadow_vs' for _, n, _ in items): open(os.path.join(out, 'depth_fs.frag'), 'w').write('#version 410\nvoid main() {}\n'); count += 1
    print('%d shaders -> %s' % (count, out))


main()
