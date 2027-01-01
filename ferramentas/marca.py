"""Põe a marca do Chaortic no app: textos, ícones e traduções que faltam. Pode rodar de novo à vontade."""
import glob, re, os, sys
from PIL import Image, ImageDraw
os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
R = "Natives/resources/"
def le(f): return open(f, encoding="utf8").read()
def grava(f, s): open(f, "w", encoding="utf8", newline="\n").write(s)

for f in glob.glob(R + "*.lproj/*.strings"):
    s = le(f)
    s2 = re.sub(r"(?:Angel Aura )?Amethyst", "Chaortic", s)
    if s2 != s: grava(f, s2)

esc = lambda t: t.replace('"', '\\"')
linhas = [l.split("\t") for l in le("ferramentas/traduz.tsv").splitlines() if l]
en = set(re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=', le(R + "en.lproj/Localizable.strings"), re.M))
for col, lg in ((1, "pt-BR"), (2, "es"), (1, "pt")):
    f = R + lg + ".lproj/Localizable.strings"
    s = le(f)
    for l in linhas:
        assert len(l) == 3 and l[0] in en, l
        nova = '"%s" = "%s";' % (l[0], esc(l[col]))
        pat = re.compile(r'^"%s"\s*=\s*"(?:[^"\\]|\\.)*";' % re.escape(l[0]), re.M)
        if pat.search(s):
            if lg != "pt": s = pat.sub(lambda m: nova, s, 1)
        else: s = s.rstrip("\n") + "\n" + nova + "\n"
    grava(f, s)

# ícone: o rosto do docs/img/icon.png do launcher, redesenhado em 1024
N = 1024
def grad(a, b, vertical=False):
    im = Image.new("RGB", (64, 64)); px = im.load()
    for y in range(64):
        for x in range(64):
            t = (x + y) / 126
            px[x, y] = tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
    return im.resize((N, N), Image.BICUBIC)
def rosto(d, cor, dy=0):
    u = 130; x0 = (N - 6 * u) // 2; y0 = 174 + dy
    for x, y, w, h in ((0, 0, 2, 2), (4, 0, 2, 2), (2, 2, 2, 1), (1, 3, 4, 1), (1, 4, 1, 1), (4, 4, 1, 1)):
        d.rectangle([x0 + x * u, y0 + y * u, x0 + (x + w) * u - 1, y0 + (y + h) * u - 1], fill=cor)
m = Image.new("L", (N, N), 0); rosto(ImageDraw.Draw(m), 255)
som = Image.new("L", (N, N), 0); rosto(ImageDraw.Draw(som), 255, 28)
fogo = grad((255, 40, 10), (255, 165, 20))
ic = grad((42, 22, 6), (74, 8, 4))
ic.paste((110, 52, 8), mask=som); ic.paste(fogo, mask=m)
A = "Natives/Assets.xcassets/"
ic.save(A + "AppIcon-Light.appiconset/1024x1024.png")
transp = fogo.convert("RGBA"); transp.putalpha(m)
transp.save(A + "AppIcon-Light.appiconset/1024x1024-Transparent.png")
mono = Image.new("RGBA", (N, N), (255, 255, 255, 0)); mono.putalpha(m)
mono.save(A + "AppIcon-Light.appiconset/1024x1024-Monochrome-White.png")
ic.save(A + "AppIcon-Dark.appiconset/AppIcon-Dark_1024x1024.png")
ic.save(A + "AppIcon-Development.appiconset/AppIcon-Development_1024x1024.png")
transp.crop((100, 88, 924, 912)).resize((108, 108), Image.LANCZOS).save(A + "AppLogo.imageset/logo.png")
transp.crop((100, 90, 924, 914)).save(A + "AppLogo-Vector.imageset/1024x1024-Transparent.png")
transp.crop((100, 90, 924, 914)).resize((256, 256), Image.LANCZOS).save(A + "DefaultProfile.imageset/256x256-Transparent.png")
for f in glob.glob(R + "AppIcon*.png"):
    with Image.open(f) as i: t = i.size
    ic.resize(t, Image.LANCZOS).save(f)
