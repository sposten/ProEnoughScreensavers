"""sub(path, [(old, new), ...]): exact, must-match-once text edits."""
def sub(p, prs):
    s = open(p).read()
    for a, b in prs:
        assert s.count(a) == 1, (p, a[:120], s.count(a)); s = s.replace(a, b)
    open(p, 'w').write(s)
