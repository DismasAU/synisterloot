# Builds Manual/SynisterLoot-User-Manual.pdf from Manual/manual.html with PyMuPDF.
#   python Manual/build.py
import io
import os
import re
import sys

import pymupdf

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
VERSION = "1.1.0"
OUT = os.path.join(HERE, "SynisterLoot-User-Manual.pdf")

GOLD = "#a87a1e"
INK = "#1d2330"

CSS = """
@font-face { font-family: body; src: url(BarlowSemiCondensed-Regular.ttf); }
@font-face { font-family: body; font-weight: bold; src: url(BarlowSemiCondensed-SemiBold.ttf); }
@font-face { font-family: title; src: url(Cinzel-Bold.ttf); }
body { font-family: body; font-size: 10.5pt; color: %(ink)s; line-height: 1.35; }
p { margin-top: 0; margin-bottom: 6pt; }
h1 { font-family: title; font-size: 20pt; color: %(gold)s; margin-top: 0; margin-bottom: 12pt; }
h1.part { font-size: 22pt; }
h2 { font-family: title; font-size: 14pt; color: %(gold)s; margin-top: 14pt; margin-bottom: 6pt; }
h3 { font-family: body; font-weight: bold; font-size: 11.5pt; color: %(ink)s; margin-top: 8pt; margin-bottom: 3pt; }
ul, ol { margin-top: 0; margin-bottom: 6pt; }
li { margin-bottom: 3pt; }
b { font-weight: bold; }
.code { font-family: monospace; font-size: 9pt; color: #6b3d0e; }
td.code { font-family: monospace; font-size: 8.5pt; color: #6b3d0e; }
table { border-collapse: collapse; width: 100%%; margin-bottom: 8pt; }
th { background-color: #2a3142; color: #f2d58c; font-weight: bold; text-align: left; padding: 4pt; font-size: 9.5pt; }
td { border-bottom: 0.5pt solid #c9ccd4; padding: 4pt; font-size: 9.5pt; vertical-align: top; }
.note { background-color: #f6efdd; border-left: 3pt solid %(gold)s; padding: 6pt; }
.example { background-color: #eef1f6; padding: 6pt; }
.tochead { font-weight: bold; font-size: 12pt; color: %(gold)s; margin-top: 8pt; }
.toc { line-height: 1.6; margin-left: 12pt; }
.cover { text-align: center; }
.covertitle { font-family: title; font-size: 34pt; color: %(gold)s; margin-top: 18pt; margin-bottom: 4pt; }
.covertag { font-size: 13pt; color: #555c6b; margin-bottom: 40pt; }
.coversub { font-family: title; font-size: 24pt; color: %(ink)s; margin-bottom: 12pt; }
.covermeta { font-size: 11pt; color: #555c6b; }
""" % {"gold": GOLD, "ink": INK}

html = open(os.path.join(HERE, "manual.html"), encoding="utf-8").read()
body = re.search(r"<body>(.*)</body>", html, re.S).group(1)

# Each chunk starts on a new page: cover, contents, part 1, part 2.
cover, rest = body.split("<h1>Contents</h1>", 1)
contents, rest = rest.split('<h1 class="part">', 1)
part1, part2 = rest.split('<h1 class="part">', 1)
cover = cover.replace('<div class="cover">', '<div class="cover"><p><img src="crest.png" width="190"/></p>', 1)
chunks = [cover, "<h1>Contents</h1>" + contents, '<h1 class="part">' + part1, '<h1 class="part">' + part2]


# The body font's ligatures ("ffi", "fl") extract as the wrong character, which breaks
# searching the PDF for words like "officer". Load copies of the fonts without them.
def without_ligatures(path):
    try:
        from fontTools.ttLib import TTFont
    except ImportError:
        return open(path, "rb").read()
    font = TTFont(path)
    if "GSUB" in font:
        table = font["GSUB"].table
        for record in table.FeatureList.FeatureRecord:
            if record.FeatureTag in ("liga", "dlig", "clig"):
                record.Feature.LookupListIndex = []
                record.Feature.LookupCount = 0
    out = io.BytesIO()
    font.save(out)
    return out.getvalue()


archive = pymupdf.Archive()
fonts = os.path.join(ROOT, "Media", "Fonts")
for name in os.listdir(fonts):
    if name.endswith(".ttf"):
        archive.add(without_ligatures(os.path.join(fonts, name)), name)
crest = os.path.join(ROOT, "assets", "7fed26cb7ef26366afb1e8b31fab5173.png")
archive.add(open(crest, "rb").read(), "crest.png")

PAGE = pymupdf.paper_rect("a4")
WHERE = PAGE + (54, 64, -54, -60)

writer = pymupdf.DocumentWriter(OUT)
for i, chunk in enumerate(chunks):
    story = pymupdf.Story(html="<body>" + chunk + "</body>", user_css=CSS, archive=archive)
    more = True
    while more:
        dev = writer.begin_page(PAGE)
        top = WHERE if i else PAGE + (54, 150, -54, -60)
        more, _ = story.place(top)
        story.draw(dev)
        writer.end_page()
writer.close()

# Running header and page numbers on every page but the cover.
doc = pymupdf.open(OUT)
font = pymupdf.Font(fontfile=os.path.join(ROOT, "Media", "Fonts", "BarlowSemiCondensed-Regular.ttf"))
for n, page in enumerate(doc):
    if n == 0:
        continue
    w = page.rect.width
    page.draw_line((54, 44), (w - 54, 44), color=(0.66, 0.48, 0.12), width=0.6)
    tw = pymupdf.TextWriter(page.rect)
    tw.append((54, 38), "Synister Loot  \u00b7  User Manual", font=font, fontsize=8.5)
    label = "Version " + VERSION
    tw.append((w - 54 - font.text_length(label, 8.5), 38), label, font=font, fontsize=8.5)
    num = str(n + 1)
    tw.append(((w - font.text_length(num, 9)) / 2, page.rect.height - 30), num, font=font, fontsize=9)
    tw.write_text(page, color=(0.33, 0.36, 0.42))
doc.set_metadata({"title": "Synister Loot User Manual", "subject": "Synister Loot " + VERSION,
                  "author": "Synister Loot"})
doc.saveIncr()
print(OUT, len(doc), "pages")
