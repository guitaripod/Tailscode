import subprocess, sys
from pencil import drawn, oval
from creatures import CREATURES
from workers import WORKERS
from places import PLACES
INK_EYES = {"openCode", "copilot"}

def runs(name, make):
    parts, eyes = make()
    out = []
    for p in parts: out += drawn(p)
    n = len(out)
    for e in eyes: out += drawn(oval(*e))
    return out, n

if __name__ == "__main__":
    out = sys.argv[1]; pick = sys.argv[2:] 
    groups = [("makers", CREATURES), ("programs", WORKERS), ("services", PLACES)]
    items = [(n, f) for _, g in groups for n, f in g.items() if not pick or n in pick or f.__name__ in pick]
    cols = 9 if not pick else 5; big = 5 if not pick else 10
    cw, ch = big*24+40, big*24+70
    W, H = cols*cw, ((len(items)+cols-1)//cols)*ch
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}"><rect width="100%" height="100%" fill="#0b0b0f"/>']
    for i, (n, f) in enumerate(items):
        r, k = runs(n, f); d = " ".join(r)
        x, y = (i % cols)*cw+20, (i//cols)*ch+10
        steps = d.count("L")+d.count("C")
        s.append(f'<path transform="translate({x},{y}) scale({big})" d="{d}" fill="#ececf2" fill-rule="evenodd"/>')
        s.append(f'<path transform="translate({x},{y+big*24+8}) scale(.75)" d="{d}" fill="#ececf2" fill-rule="evenodd"/><path transform="translate({x+26},{y+big*24+10}) scale(.58)" d="{d}" fill="#ececf2" fill-rule="evenodd"/>')
        s.append(f'<text x="{x+48}" y="{y+big*24+22}" fill="#99a" font-size="12" font-family="sans-serif">{f.__name__} {k} {steps}</text>')
    s.append('</svg>')
    open(out+'.svg','w').write("".join(s)); subprocess.run(["rsvg-convert", out+'.svg', "-o", out+'.png'], check=True)
