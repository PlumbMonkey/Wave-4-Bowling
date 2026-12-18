"""Paint the billiard room's textures into ../assets/textures/room/.

    python tools/make_room_textures.py        (needs numpy + scipy + pillow)

Everything is drawn from code: herringbone parquet, damask wallpaper, wainscot
panels, a Persian rug, the gothic window with its moonlit grounds, and three oil
paintings of the estate. *_n files are tangent-space normal maps (OpenGL, +Y up).
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "room")
rng = np.random.default_rng(1887)


def noise(h, w, beta=1.6, sx=1.0, sy=1.0):
    """Tileable 1/f^beta noise in 0..1; sx/sy stretch it into grain."""
    fy = np.fft.fftfreq(h)[:, None] * h * sy
    fx = np.fft.rfftfreq(w)[None, :] * w * sx
    f = np.sqrt(fx * fx + fy * fy)
    f[0, 0] = 1
    spec = f ** (-beta) * np.exp(1j * rng.uniform(0, 2 * np.pi, f.shape))
    spec[0, 0] = 0
    x = np.fft.irfft2(spec, (h, w))
    lo, hi = np.percentile(x, (1, 99))
    return np.clip((x - lo) / (hi - lo), 0, 1)


def mix(a, b, k):
    k = k[..., None] if np.ndim(k) == 2 else k
    return np.asarray(a, float) * (1 - k) + np.asarray(b, float) * k


def save(name, rgb, alpha=None):
    os.makedirs(OUT, exist_ok=True)
    a = np.clip(rgb, 0, 1)
    if alpha is not None:
        a = np.dstack([a, np.clip(alpha, 0, 1)])
    Image.fromarray((a * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, name + ".png"), optimize=True)
    print("  ", name, a.shape)


def normal(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(height)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return n * 0.5 + 0.5


def blur(x, s):
    return ndimage.gaussian_filter(x, s, mode="wrap")


# ------------------------------------------------------------------ parquet ---
def parquet():
    """Herringbone oak, tileable: boards 1 x 4 units laid in L-shaped pairs."""
    n, u = 1024, 64                          # 16 units across
    yy, xx = np.mgrid[0:n, 0:n]
    gx, gy = xx // u, yy // u
    # in a herringbone, (x - y) mod 8 says which board you are on and how far along
    d = (gx - gy) % 8
    horiz = d < 4
    along = np.where(horiz, d * u + xx % u, (7 - d) * u + yy % u)
    across = np.where(horiz, yy % u, xx % u)
    # the board's identity, wrapped so the tile repeats
    bx = np.where(horiz, (gx - d) % 16, gx)
    by = np.where(horiz, gy, (gy - (7 - d)) % 16)
    idx = (by * 16 + bx + horiz * 256).astype(int)
    tone = rng.uniform(0, 1, 512)[idx]
    grain_h, grain_v = noise(n, n, 1.1, 0.25, 4.0), noise(n, n, 1.1, 4.0, 0.25)
    grain = np.where(horiz, grain_h, grain_v)
    base = mix([0.125, 0.062, 0.032], [0.30, 0.165, 0.085], np.clip(tone * 0.6 + grain * 0.5 - 0.05, 0, 1))
    edge = np.minimum.reduce([across, u - 1 - across, along, 4 * u - 1 - along])
    gap = np.clip(edge / 2.2, 0, 1)
    rgb = base * (0.25 + 0.75 * gap[..., None])
    h = blur(np.clip(edge / 4.0, 0, 1), 0.8) + grain * 0.10 + tone * 0.04
    save("parquet", rgb)
    save("parquet_n", normal(h, 1.1))


# ---------------------------------------------------------------- wallpaper ---
def damask_motif(w, h):
    """One ogee medallion as a soft mask."""
    S = 3
    im = Image.new("L", (w * S, h * S), 0)
    d = ImageDraw.Draw(im)
    cx, cy = w * S / 2, h * S / 2

    def petal(angle, r0, r1, width):
        a = np.linspace(0, 1, 30)
        r = r0 + (r1 - r0) * a
        half = width * np.sin(np.pi * a) ** 0.8
        ca, sa = np.cos(angle), np.sin(angle)
        left = [(cx + r_ * ca - h_ * sa, cy + r_ * sa + h_ * ca) for r_, h_ in zip(r, half)]
        right = [(cx + r_ * ca + h_ * sa, cy + r_ * sa - h_ * ca) for r_, h_ in zip(r, half)]
        d.polygon(left + right[::-1], fill=255)
    R = w * S
    for k in range(5):                                   # the upper and lower palmettes
        for up in (-1, 1):
            a = up * np.pi / 2 + (k - 2) * 0.36
            petal(a, R * 0.10, R * (0.62 - 0.07 * abs(k - 2)), R * 0.045)
    for side in (0, np.pi):
        for k in (-1, 0, 1):
            petal(side + k * 0.42, R * 0.10, R * (0.36 - 0.04 * abs(k)), R * 0.035)
    d.ellipse([cx - R * .08, cy - R * .08, cx + R * .08, cy + R * .08], fill=255)
    for k in (1.0, 0.93):                                # the ogee that frames it
        pts = []
        for s in np.linspace(0, 2 * np.pi, 160):
            rx = abs(np.sin(s)) ** 1.5 * np.sign(np.sin(s))
            pts.append((cx + rx * w * S * 0.47 * k, cy - np.cos(s) * h * S * 0.49 * k))
        d.line(pts + pts[:1], fill=255, width=int(R * 0.012))
    return np.asarray(im.resize((w, h), Image.LANCZOS), float) / 255


def wallpaper():
    w, h = 256, 384
    m = damask_motif(w, h)
    tile = np.maximum(np.tile(m, (2, 2)), np.roll(np.tile(m, (2, 2)), (h // 2, w // 2), (0, 1)) * 0.9)
    H, W = tile.shape
    weave = noise(H, W, 0.5) * 0.5 + noise(H, W, 1.8) * 0.5
    rgb = mix([0.030, 0.072, 0.062], [0.120, 0.150, 0.098], tile * (0.65 + 0.35 * weave))
    rgb = rgb * (0.78 + 0.35 * noise(H, W, 2.0))[..., None]
    save("wallpaper", rgb)


# ------------------------------------------------------------------ panels ---
def panel():
    """One mahogany wainscot bay: stiles, rails and a raised, fielded panel."""
    n = 512
    yy, xx = np.mgrid[0:n, 0:n]
    e = np.minimum.reduce([xx, n - 1 - xx, yy, n - 1 - yy]).astype(float)
    height = np.interp(e, [0, 3, 8, 58, 62, 70, 78, 104, 110, 256], [0.2, 0.7, 1.0, 1.0, 0.7, 0.25, 0.30, 0.82, 0.86, 0.86])
    vert = (xx < 62) | (xx > n - 62) | (e > 62)
    grain = np.where(vert, noise(n, n, 1.2, 4.5, 0.22), noise(n, n, 1.2, 0.22, 4.5))
    fig = noise(n, n, 2.2, 1.6, 0.5)
    rgb = mix([0.090, 0.030, 0.018], [0.290, 0.112, 0.056], np.clip(0.55 * grain + 0.5 * fig, 0, 1))
    occl = np.interp(e, [0, 5, 60, 70, 82, 108], [0.35, 1, 1, 0.45, 0.75, 1])
    save("panel", rgb * occl[..., None])
    save("panel_n", normal(blur(height, 1.0) + grain * 0.02, 5.0))


# -------------------------------------------------------------------- rug ---
def rug():
    w, h = 1536, 1024
    yy, xx = np.mgrid[0:h, 0:w].astype(float)
    cx, cy = (w - 1) / 2, (h - 1) / 2
    X, Y = np.abs(xx - cx), np.abs(yy - cy)                # four-way symmetry
    e = np.minimum(cx - X, cy - Y)
    red, navy, gold = np.array([0.235, 0.034, 0.036]), np.array([0.035, 0.045, 0.095]), np.array([0.46, 0.31, 0.14])
    cream, green = np.array([0.50, 0.42, 0.29]), np.array([0.060, 0.115, 0.080])
    rgb = np.empty((h, w, 3)); rgb[:] = red

    def paint(mask, col):
        rgb[mask] = col

    def floral(px, py, size, petals=8):
        """Repeating rosettes: distance field per cell."""
        u, v = (px / size) % 1 - 0.5, (py / size) % 1 - 0.5
        r = np.hypot(u, v); a = np.arctan2(v, u)
        return r, r < 0.30 * (0.72 + 0.28 * np.cos(petals * a))
    # field: a small all-over pattern
    r1, f1 = floral(X, Y, 74)
    paint(f1, navy); paint(r1 < 0.12, gold)
    r2, f2 = floral(X + 37, Y + 37, 74, 4)
    paint(f2 & (r2 < 0.21), green); paint(r2 < 0.07, cream)
    vine = np.abs(np.sin(X / 37 * np.pi / 2) * np.cos(Y / 37 * np.pi / 2)) < 0.035
    paint(vine, gold * 0.75)
    # the centre medallion and the corner spandrels that answer it
    for cxy, s in (((0, 0), 1.0), ((cx - 150, cy - 150), 0.62)):
        dx, dy = np.abs(X - cxy[0]), np.abs(Y - cxy[1])
        r = np.hypot(dx * 0.72, dy); a = np.arctan2(dy, dx * 0.72)
        lobes = 1 + 0.075 * np.cos(16 * a)
        for rad, col in ((300, gold), (290, navy), (236, gold), (229, red), (168, cream), (162, green), (104, gold), (98, navy), (44, gold), (36, red)):
            paint(r < rad * s * lobes, col)
        ring = (r > 240 * s * lobes) & (r < 286 * s * lobes) & (np.cos(32 * a) > 0.55)
        paint(ring, cream)
        ring = (r > 172 * s * lobes) & (r < 224 * s * lobes) & (np.cos(16 * a + np.pi) > 0.35)
        paint(ring, navy)
    # borders
    paint(e < 150, gold); paint(e < 145, navy)
    along = np.where(cx - X < cy - Y, Y, X)
    u = (along / 92) % 1 - 0.5
    v = (e - 84) / 92
    r = np.hypot(u, v); a = np.arctan2(v, u)
    paint((e < 145) & (r < 0.40 * (0.8 + 0.2 * np.cos(8 * a))), red)
    paint((e < 145) & (r < 0.24), gold); paint((e < 145) & (r < 0.17), navy); paint((e < 145) & (r < 0.07), cream)
    paint((e < 145) & (np.hypot(np.abs(u) - 0.5, v) < 0.11), cream)
    paint(e < 30, gold); paint(e < 25, red); paint((e < 25) & (((xx + yy) / 14).astype(int) % 2 == 0), navy * 1.4)
    paint(e < 6, navy * 0.6)
    # wool: knots, fading and wear
    knots = 0.86 + 0.14 * np.sin(xx * np.pi / 1.5) * np.sin(yy * np.pi / 1.5)
    out = ndimage.gaussian_filter(rgb, (0.7, 0.7, 0)) * knots[..., None]
    out *= (0.72 + 0.42 * noise(h, w, 1.5))[..., None] * (0.88 + 0.16 * noise(h, w, 0.8, 0.15, 5))[..., None]
    save("rug", out)


# ------------------------------------------------------- the moonlit grounds ---
def branches(d, x, y, length, angle, width, depth, r, fill):
    if depth == 0 or length < 2:
        return
    x2, y2 = x + np.cos(angle) * length, y + np.sin(angle) * length
    d.line([(x, y), (x2, y2)], fill=fill, width=max(1, int(width)))
    for _ in range(2 if depth < 7 else 3):
        branches(d, x2, y2, length * r.uniform(0.64, 0.84), angle + r.uniform(-0.62, 0.62), width * 0.66, depth - 1, r, fill)


def grounds(w, h, horizon=0.72, moon=(0.62, 0.24), moon_r=0.07, manor=None, seed=1, tint=(1.0, 1.0, 1.0)):
    r = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:h, 0:w].astype(float)
    mx, my, mr = moon[0] * w, moon[1] * h, moon_r * w
    d = np.hypot(xx - mx, yy - my)
    sky = mix([0.020, 0.032, 0.070], [0.120, 0.170, 0.260], np.clip(yy / (h * horizon), 0, 1) ** 1.6)
    cl = noise(h, w, 2.1, 0.5, 1.5)
    halo = np.exp(-d / (w * 0.28))
    sky += (cl ** 2)[..., None] * np.array([0.10, 0.13, 0.19]) * (0.35 + 1.8 * halo[..., None])
    sky += halo[..., None] * np.array([0.16, 0.20, 0.28])
    disc = np.clip((mr - d) / 1.6, 0, 1)
    face = 0.82 + 0.18 * noise(h, w, 1.7)
    sky = mix(sky, np.array([0.93, 0.95, 0.90]) * face[..., None], disc * (1 - 0.35 * np.clip(cl - 0.6, 0, 1)))
    img = Image.fromarray((np.clip(sky, 0, 1) * 255).astype(np.uint8))
    for layer in range(4):                               # ridges of trees, each nearer and darker
        k = layer / 3
        ov = Image.new("RGBA", (w, h), (0, 0, 0, 0)); g = ImageDraw.Draw(ov)
        base = h * (horizon - 0.07 + 0.11 * k)
        ph = r.uniform(0, 6, 3)
        ridge = [base + h * 0.022 * (np.sin(x / w * 5 + ph[0]) + 0.5 * np.sin(x / w * 13 + ph[1])) for x in range(w + 1)]
        col = tuple(int(255 * c) for c in mix([0.085, 0.115, 0.170], [0.006, 0.010, 0.016], k)) + (255,)
        g.polygon([(0, h)] + [(x, ridge[x]) for x in range(w + 1)] + [(w, h)], fill=col)
        if layer == 1 and manor:
            mcx, s = manor[0] * w, manor[1] * w
            by = ridge[int(np.clip(mcx, 0, w))] + 4
            def tower(x0, tw, th, spire):
                g.rectangle([mcx + x0 * s, by - th * s, mcx + (x0 + tw) * s, by + 6], fill=col)
                g.polygon([(mcx + (x0 - .01) * s, by - th * s), (mcx + (x0 + tw + .01) * s, by - th * s), (mcx + (x0 + tw / 2) * s, by - (th + spire) * s)], fill=col)
            tower(-0.50, 1.00, 0.20, 0.0)
            for x0, tw, th, sp in ((-.50, .09, .34, .18), (-.30, .16, .28, .14), (-.06, .12, .46, .26), (.14, .18, .27, .13), (.40, .10, .36, .20), (.08, .05, .40, .16)):
                tower(x0, tw, th, sp)
            for _ in range(26):
                wx, wy = mcx + r.uniform(-.46, .46) * s, by - r.uniform(.03, .18) * s
                g.rectangle([wx, wy, wx + max(1, s * .008), wy + max(2, s * .018)], fill=(255, 176, 84, 255))
        if layer < 3:
            for _ in range(int(w / 9)):
                x = r.uniform(0, w); th = h * r.uniform(0.02, 0.06) * (0.5 + k)
                y = ridge[int(x)] + 3
                g.polygon([(x - th * .24, y), (x + th * .24, y), (x, y - th)], fill=col)
        img.paste(ov, (0, 0), ov)
        mist = Image.fromarray((np.clip(np.exp(-((yy - base - h * 0.05) / (h * 0.035)) ** 2) * (0.25 + 0.75 * noise(h, w, 1.9, 0.4, 2)) * (0.50 - 0.34 * k), 0, 1) * 255).astype(np.uint8))
        img.paste(Image.new("RGB", (w, h), (84, 104, 136)), (0, 0), mist)
    ov = Image.new("RGBA", (w, h), (0, 0, 0, 0)); g = ImageDraw.Draw(ov)
    branches(g, w * 0.10, h * 1.02, h * 0.20, -np.pi / 2 + 0.12, w * 0.030, 9, r, (3, 5, 9, 255))
    branches(g, w * 0.97, h * 1.02, h * 0.15, -np.pi / 2 - 0.20, w * 0.022, 8, r, (4, 6, 11, 255))
    img.paste(ov, (0, 0), ov)
    return np.asarray(img.filter(ImageFilter.GaussianBlur(0.6)), float) / 255 * np.array(tint)


# ------------------------------------------------------------------- window ---
def window():
    """A two-light gothic window. Albedo is the stonework, _e is the lit glass."""
    w, h, S = 512, 1024, 2
    im = Image.new("L", (w * S, h * S), 0); d = ImageDraw.Draw(im)         # 255 = glass
    shape = Image.new("L", (w * S, h * S), 0); sd = ImageDraw.Draw(shape)  # 255 = inside the opening

    def arch(dr, x0, x1, spring, bottom, fill):
        W = x1 - x0; pts = [(x0, bottom), (x0, spring)]
        th = np.linspace(np.pi, 2 * np.pi / 3, 40)
        pts += [(x1 + W * np.cos(t), spring - W * np.sin(t)) for t in th]
        pts += [(x0 - W * np.cos(t), spring - W * np.sin(t)) for t in th[::-1]]
        dr.polygon(pts + [(x1, spring), (x1, bottom)], fill=fill)
    arch(sd, 6 * S, (w - 6) * S, 456 * S, (h - 4) * S, 255)
    arch(d, 34 * S, (w - 34) * S, 452 * S, (h - 34) * S, 255)
    m = 13 * S                                                              # tracery bars
    cx = w * S // 2
    tr = Image.new("L", im.size, 0); t = ImageDraw.Draw(tr)
    arch(t, 34 * S, cx - m // 2, 520 * S, (h - 34) * S, 255)
    arch(t, cx + m // 2, (w - 34) * S, 520 * S, (h - 34) * S, 255)
    R = 78 * S; cy = 250 * S
    for k in range(4):
        a = k * np.pi / 2 + np.pi / 4
        x, y = cx + np.cos(a) * R * .55, cy + np.sin(a) * R * .55
        t.ellipse([x - R * .5, y - R * .5, x + R * .5, y + R * .5], fill=255)
    for k in (-1, 1):
        x, y = cx + k * 112 * S, 372 * S
        t.ellipse([x - 26 * S, y - 34 * S, x + 26 * S, y + 34 * S], fill=255)
    for y in range(470, h - 34, 92):
        t.rectangle([0, y * S, w * S, (y + 5) * S], fill=0)
    for x in (w // 4 + 8, 3 * w // 4 - 8):
        t.rectangle([(x - 2) * S, 380 * S, (x + 2) * S, h * S], fill=0)
    glass = np.minimum(np.asarray(im, float), np.asarray(tr, float))
    glass = np.asarray(Image.fromarray(glass.astype(np.uint8)).resize((w, h), Image.LANCZOS), float) / 255
    inside = np.asarray(shape.resize((w, h), Image.LANCZOS), float) / 255
    view = grounds(w, h, 0.80, (0.66, 0.40), 0.085, None, seed=5)
    old = 0.80 + 0.20 * noise(h, w, 1.3)                                    # uneven old glass
    bevel = np.clip(ndimage.gaussian_filter(1 - glass, 3), 0, 1)
    stone = mix([0.075, 0.078, 0.092], [0.155, 0.158, 0.175], noise(h, w, 1.4)) * (0.5 + 0.5 * bevel[..., None])
    save("window", mix(stone, view * 0.2, glass), inside)
    save("window_e", view * (glass * old)[..., None])


# ---------------------------------------------------------------- paintings ---
def paintings():
    for i, (hz, moon, r, manor, tint) in enumerate((
            (0.70, (0.74, 0.22), 0.035, (0.36, 0.42), (1.25, 1.02, 0.74)),
            (0.60, (0.24, 0.30), 0.045, (0.70, 0.26), (0.95, 1.08, 0.90)),
            (0.78, (0.52, 0.34), 0.060, (0.50, 0.55), (1.20, 0.92, 0.80)))):
        w, h = (640, 448) if i < 2 else (448, 576)
        p = grounds(w, h, hz, moon, r, manor, seed=20 + i, tint=tint)
        strokes = noise(h, w, 0.9, 0.5, 2.0)
        yy, xx = np.mgrid[0:h, 0:w]
        vig = 1 - 0.55 * np.clip(np.hypot((xx / w - .5) * 1.7, (yy / h - .5) * 1.7) ** 2.2, 0, 1)
        save("painting_%d" % (i + 1), (p * (0.80 + 0.35 * strokes[..., None]) + np.array([.018, .011, .004])) * vig[..., None])


if __name__ == "__main__":
    print("writing", os.path.normpath(OUT))
    parquet(); wallpaper(); panel(); rug(); window(); paintings()
