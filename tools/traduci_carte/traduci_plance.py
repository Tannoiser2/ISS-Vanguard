"""Traduce in italiano le scritte fisse delle quattro plance Reparto (web/img/plance/*.webp),
lasciando intatta la grafica. Le plance hanno tutte la stessa impaginazione: i riquadri sono fissi.

Uso: python3 traduci_plance.py      (scrive web/img/it/plance/ e aggiorna data/carte_it.json)
"""
import glob, json, os
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

QUI = os.path.dirname(os.path.abspath(__file__))
RADICE = os.path.dirname(os.path.dirname(QUI))
EXO = QUI + "/font/exo-2-latin-600-normal.ttf"
EXO_R = QUI + "/font/exo-2-latin-400-normal.ttf"
ORB = QUI + "/font/orbitron-latin-700-normal.ttf"

NOMI = {"scienza": "SCIENZA", "ingegneria": "INGEGNERIA", "ricognizione": "RICOGNIZIONE", "sicurezza": "SICUREZZA"}

# (x, y, w, h) in frazioni, testo, font, allineamento (c/s/d), rotazione (0, 90 orario, -90), spaziatura lettere
def voci(rep):
    return [
        ((.113, .029, .146, .030), "DADI DISPONIBILI", EXO_R, "c", 0, 0.12),
        ((.375, .020, .262, .044), NOMI[rep], ORB, "nome", 0, 0.10),
        ((.758, .032, .116, .030), "DADI SPESI", EXO_R, "c", 0, 0.12),
        ((.010, .400, .022, .205), "MAZZO REPARTO", EXO_R, "c", 90, 0.04),
        ((.966, .412, .022, .185), "SCARTI", EXO_R, "c", -90, 0.08),
        ((.452, .768, .100, .034), "CARICHE", EXO_R, "c", 0, 0.12),
        ((.440, .850, .130, .032), "Limite carte Reparto:", EXO_R, "c", 0, 0.0),
        ((.700, .842, .070, .034), "Sforzo:", EXO, "d", 0, 0.0),
        ((.801, .842, .135, .034), "per Ricaricare 5 dadi.", EXO, "s", 0, 0.0),
        ((.408, .934, .080, .034), "FERITA", EXO_R, "c", 0, 0.22),
        ((.623, .934, .080, .034), "FERITA", EXO_R, "c", 0, 0.22),
        ((.780, .936, .194, .031), "CARTA FERITA – ATTENZIONE!", EXO, "c", 0, 0.0),
        ((.790, .966, .174, .029), "Alta probabilità di morire!", EXO_R, "c", 0, 0.0),
    ]


def maschera_testo(zona):
    """Il testo è la classe meno numerosa fra chiaro e scuro (soglia di Otsu)."""
    g = cv2.cvtColor(zona, cv2.COLOR_RGB2GRAY)
    g = cv2.GaussianBlur(g, (3, 3), 0)
    _, m = cv2.threshold(g, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    if m.mean() > 127:
        m = 255 - m
    return m


def senza_icona(m):
    """Nel riquadro del nome c'è anche il simbolo del Reparto: è il gruppo di colonne più alto delle
    lettere, a sinistra. Lo si toglie dalla maschera, così resta al suo posto."""
    col = (m > 0).any(axis=0)
    gruppi, inizio = [], None
    for x, pieno in enumerate(list(col) + [False]):
        if pieno and inizio is None:
            inizio = x
        elif not pieno and inizio is not None:
            ys = np.where(m[:, inizio:x] > 0)[0]
            gruppi.append((inizio, x, ys.max() - ys.min() + 1))
            inizio = None
    if len(gruppi) < 3:
        return m
    tipica = float(np.median([g[2] for g in gruppi]))
    out = m.copy()
    for a, b, alt in gruppi:
        if alt > tipica * 1.18 or alt < tipica * 0.6:
            out[:, a:b] = 0
        else:
            break   # dalla prima lettera in poi è tutto testo
    return out


_CMAP = {}


def controlla_glifi(testo, font):
    """Ogni carattere deve esistere nel font, altrimenti comparirebbe un quadratino."""
    if font not in _CMAP:
        from fontTools.ttLib import TTFont
        _CMAP[font] = set(TTFont(font).getBestCmap().keys())
    mancanti = [ch for ch in testo if ord(ch) not in _CMAP[font]]
    assert not mancanti, "glifi mancanti in %s: %r" % (os.path.basename(font), mancanti)


def striscia(testo, font, corpo, colore, spazio):
    controlla_glifi(testo, font)
    f = ImageFont.truetype(font, corpo)
    larg = sum(f.getlength(ch) for ch in testo) + spazio * corpo * (len(testo) - 1)
    asc, desc = f.getmetrics()
    im = Image.new("RGBA", (int(larg) + 6, asc + desc + 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    x = 3.0
    for ch in testo:
        d.text((x, 2), ch, font=f, fill=colore + (255,))
        x += f.getlength(ch) + spazio * corpo
    return im.crop(im.getbbox())


def traduci(rep):
    img = Image.open(f"{RADICE}/web/img/plance/{rep}.webp").convert("RGB")
    W, H = img.size
    a = np.asarray(img).copy()
    lavori = []
    tot = np.zeros(a.shape[:2], np.uint8)
    for box, testo, font, al, rot, spazio in voci(rep):
        x, y, w, h = int(box[0] * W), int(box[1] * H), int(box[2] * W), int(box[3] * H)
        zona = a[y:y + h, x:x + w]
        m = maschera_testo(zona)
        if m.max() == 0:
            continue
        if al == "nome":
            m = senza_icona(m)
        colore = tuple(int(v) for v in np.median(zona[m > 0], axis=0))
        ys, xs = np.where(m > 0)
        # altezza delle maiuscole del testo originale: guida il corpo di quello italiano
        alto = (xs.max() - xs.min() + 1) if rot else (ys.max() - ys.min() + 1)
        tot[y:y + h, x:x + w] = np.maximum(tot[y:y + h, x:x + w], cv2.dilate(m, np.ones((5, 5), np.uint8)))
        lavori.append((x, y, w, h, testo, font, al, rot, spazio, colore, alto, xs.min(), xs.max(), ys.min(), ys.max()))
    a = cv2.inpaint(a, tot, 4, cv2.INPAINT_TELEA)
    out = Image.fromarray(a)
    for x, y, w, h, testo, font, al, rot, spazio, colore, alto, x0, x1, y0, y1 in lavori:
        lungo = h if rot else w
        if not rot and al in ("s", "nome"):
            lungo = w - x0      # parte da dove partiva l'originale: se è più lungo si rimpicciolisce
        elif not rot and al == "d":
            lungo = x1 + 1
        corpo = max(8, int(alto * 1.42))
        while True:
            s = striscia(testo, font, corpo, colore, spazio)
            if s.width <= lungo * 0.99 or corpo <= 8:
                break
            corpo -= 1
        if rot:
            s = s.rotate(-rot, expand=True)
            px = x + x0 + ((x1 - x0 + 1) - s.width) // 2
            py = y + (h - s.height) // 2
        else:
            py = y + y0 + ((y1 - y0 + 1) - s.height) // 2
            if al in ("s", "nome"):
                px = x + x0
            elif al == "d":
                px = x + x1 + 1 - s.width
            else:
                px = x + (w - s.width) // 2
            px = max(x, min(px, x + w - s.width))
        out.paste(s, (int(px), int(py)), s)
    dest = f"{RADICE}/web/img/it/plance/{rep}.webp"
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    out.save(dest, quality=92)
    return dest


if __name__ == "__main__":
    for rep in NOMI:
        print(traduci(rep))
    os.chdir(RADICE + "/web/img/it")
    elenco = sorted(glob.glob("carte/**/*.webp", recursive=True) + glob.glob("plance/*.webp"))
    json.dump(elenco, open(RADICE + "/data/carte_it.json", "w"), indent=0)
    print(len(elenco), "immagini italiane in elenco")
