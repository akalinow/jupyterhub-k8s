#!/usr/bin/env python3
"""Build standalone pages of the animated event displays, for embedding in other web pages
(e.g. WordPress) with an <iframe>.

For each assets/<name>-event.html (the templates used by the JupyterHub login and spawn pages)
writes standalone/<name>.html: a complete HTML page with the animation, a few lines of CSS in
place of the Bootstrap classes the snippet uses, and the theme chosen with the URL query:
  <name>.html               light (default)
  <name>.html?theme=dark    dark
  <name>.html?theme=auto    follows the visitor's system setting
The page background is transparent, so it takes the colour of the page around the iframe.
Also writes standalone/index.html: all the displays, each with its iframe code.

Usage: python3 scripts/build_standalone.py   (from the repository root; re-run after changing
an animation)
"""
import html
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets"
OUT = ROOT / "standalone"

# name: (title, design width in px, page height at that width in px: measured, plus a few px for
# font differences between browsers). The page is laid out at the design width and scaled down as
# a whole in narrower iframes, so height / width stays constant and the iframe can use aspect-ratio.
DISPLAYS = {
    "cms": ("CMS", 320, 412),
    "sk": ("Super-Kamiokande", 320, 410),
    "dune": ("DUNE", 400, 280),
    "amber": ("AMBER", 560, 350),
    "na61": ("NA61/SHINE", 560, 332),
    "warsawtpc": ("WarsawTPC", 560, 544),
    "luxe": ("LUXE", 560, 342),
    "dmstack": ("DMStack", 360, 474),
}

PAGE = """<!DOCTYPE html>
<html lang="en" data-bs-theme="light">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} event display</title>
<style>
  html, body {{ margin: 0; background: transparent; overflow: hidden; }}
  body {{ font: 14px/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #212529; }}
  html[data-bs-theme="dark"] body {{ color: #dee2e6; }}
  figure {{ margin: 0; }}
  /* the display is laid out at its design width; narrower frames scale it down (script below) */
  figure {{ width: {width}px !important; max-width: none !important; margin: 0 auto !important; }}
  /* the Bootstrap classes the animation uses */
  .mx-auto {{ margin-left: auto !important; margin-right: auto !important; }}
  .mt-2 {{ margin-top: .5rem !important; }}
  .me-3 {{ margin-right: 1rem !important; }}
  .text-nowrap {{ white-space: nowrap !important; }}
  .text-muted {{ color: #6c757d !important; }}
  html[data-bs-theme="dark"] .text-muted {{ color: #adb5bd !important; }}
</style>
<script>
  // theme from the URL: ?theme=light (default), dark or auto (the visitor's system setting)
  (function () {{
    var m = /[?&]theme=(light|dark|auto)\\b/.exec(location.search), t = m ? m[1] : "light";
    if (t === "auto") document.documentElement.removeAttribute("data-bs-theme");
    else document.documentElement.setAttribute("data-bs-theme", t);
  }})();
</script>
</head>
<body>
{snippet}
<script>
  // lay the display out at its design width and scale it down as a whole in narrower frames
  (function () {{
    var f = document.querySelector("figure"), W0 = {width};
    function fit() {{
      var s = Math.min(1, window.innerWidth / W0);
      f.style.transformOrigin = "0 0";
      f.style.transform = s < 1 ? "scale(" + s + ")" : "";
      f.style.setProperty("margin-left", s < 1 ? "0" : "auto", "important");
    }}
    fit(); window.addEventListener("resize", fit);
  }})();
</script>
</body>
</html>
"""

INDEX = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Event displays for iframes</title>
<style>
  body {{ margin: 0; padding: 24px max(16px, 4vw); font: 15px/1.5 system-ui, sans-serif; color: #212529; background: #fff; }}
  h1 {{ font-size: 1.5rem; margin: 0 0 .25rem; }}
  .grid {{ display: flex; flex-wrap: wrap; gap: 32px; margin-top: 24px; align-items: flex-start; }}
  .item {{ flex: 0 1 auto; max-width: 100%; }}
  .item h2 {{ font-size: 1rem; margin: 0 0 8px; }}
  iframe {{ display: block; width: 100%; border: 0; }}
  pre {{ background: #f3f5f7; padding: 8px 10px; border-radius: 4px; font-size: 12px; overflow-x: auto;
         white-space: pre-wrap; word-break: break-all; margin: 8px 0 0; }}
</style>
</head>
<body>
<h1>Event displays for iframes</h1>
<p>Each display is a standalone page. Copy its iframe code into a Custom HTML block and replace
<code>BASE_URL</code> with the address where the <code>standalone/</code> files are served.
Add <code>?theme=dark</code> or <code>?theme=auto</code> to the page address for the dark or the
visitor's own theme.</p>
<div class="grid">
{items}
</div>
</body>
</html>
"""


def iframe_code(name, title, width, height, src):
    return (f'<iframe src="{src}" title="{title} event display" loading="lazy" '
            f'style="width:100%;max-width:{width}px;aspect-ratio:{width}/{height};border:0;"></iframe>')


def main():
    OUT.mkdir(exist_ok=True)
    items = []
    for name, (title, width, height) in DISPLAYS.items():
        src = (ASSETS / f"{name}-event.html").read_text(encoding="utf-8")
        snippet = re.sub(r"\{#-?.*?-?#\}\s*", "", src, count=1, flags=re.S)   # the template comment
        if "{{" in snippet or "{%" in snippet:
            raise SystemExit(f"{name}: unexpected template syntax")
        (OUT / f"{name}.html").write_text(PAGE.format(title=html.escape(title), snippet=snippet.strip(), width=width),
                                          encoding="utf-8")
        code = iframe_code(name, html.escape(title), width, height, f"BASE_URL/{name}.html")
        items.append(f'<div class="item" style="width:{width}px">\n  <h2>{html.escape(title)}</h2>\n  '
                     + iframe_code(name, html.escape(title), width, height, f"{name}.html")
                     + f"\n  <pre>{html.escape(code)}</pre>\n</div>")
        print(f"standalone/{name}.html")
    (OUT / "index.html").write_text(INDEX.format(items="\n".join(items)), encoding="utf-8")
    print("standalone/index.html")


if __name__ == "__main__":
    main()
