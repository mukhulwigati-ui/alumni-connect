"""Publish public FAMEDIA information without changing the private Flutter shell."""
from pathlib import Path
import argparse
import json
import re
from shutil import copyfile

ORIGIN = "https://famedia.web.id/"
TITLE = "FAMEDIA – Forum Alumni Al Muttaqin Jepara"
DESCRIPTION = ("FAMEDIA (FAM FAALUJA) adalah jejaring sosial Forum Alumni Al Muttaqin Jepara. "
               "Temukan teman seangkatan, Konsul, agenda, dan jaringan usaha alumni.")
ABOUT_PATH = "tentang/"
ABOUT_URL = ORIGIN + ABOUT_PATH
ABOUT_TITLE = "Tentang FAMEDIA | Forum Alumni Al Muttaqin Jepara"
ABOUT_DESCRIPTION = ("Kenali FAMEDIA (FAM FAALUJA), jejaring sosial Forum Alumni Al Muttaqin Jepara. "
                     "Temukan manfaat, cara bergabung, dan informasi privasi alumni.")
ABOUT_SOURCE = Path(__file__).resolve().parents[1] / "web_public" / "tentang"
PRIVATE = '<meta name="robots" content="noindex, nofollow, noarchive, nosnippet">'
PUBLIC = '<meta name="robots" content="index, follow">'
SCHEMA = {"@context": "https://schema.org", "@graph": [
    {"@type": "WebSite", "@id": ORIGIN + "#website", "name": "FAMEDIA",
     "alternateName": "FAM FAALUJA", "url": ORIGIN, "inLanguage": "id-ID",
     "description": DESCRIPTION,
     "publisher": {"@id": ORIGIN + "#organization"}},
    {"@type": "Organization", "@id": ORIGIN + "#organization",
     "name": "Forum Alumni Al Muttaqin", "alternateName": "FAM",
     "url": ORIGIN, "logo": ORIGIN + "images/fam_logo_social_v2.png",
     "description": "Forum alumni Al Muttaqin, Jepara, untuk silaturahmi dan informasi komunitas."}
]}
# A small, real loading state only while the usual application opens. It
# neither delays the Flutter loader nor covers rendered Flutter controls.
# The startup mark is explicitly the first Flutter frame, not the HTML
# loading state's earlier paint. No app session or URL state is touched.
LOADING_HEAD = '''<style id="fam-loading-style">
body:has(>#fam-app-loading){margin:0}
#fam-app-loading{box-sizing:border-box;min-height:100vh;min-height:100svh;
  display:grid;place-content:center;justify-items:center;padding:1.25rem;
  gap:.6rem;text-align:center;background:#fff;color:#202c27;
  font-family:system-ui,sans-serif;line-height:1.55}
#fam-app-loading img{display:block;width:128px;max-width:100%;height:auto}
#fam-app-loading h1{margin:0;font-size:1.45rem;line-height:1.25;color:#146049}
#fam-app-loading p{margin:0;max-width:32rem;color:#53645d}
#fam-app-loading a{color:#146049;text-underline-offset:.2em}
@media(prefers-color-scheme:dark){
  #fam-app-loading{background:#121b17;color:#e8f1ec}
  #fam-app-loading h1,#fam-app-loading a{color:#93d7b6}
  #fam-app-loading p{color:#b7c8bf}
  #fam-app-loading img{background:#fff;border-radius:.5rem}
}
</style>
<noscript><style>#fam-app-loading{display:none}</style></noscript>
<script id="fam-loading-lifecycle">
(() => {
  const node = () => document.getElementById('fam-app-loading');
  const remove = () => node()?.remove();
  const slow = setTimeout(() => {
    const status = document.getElementById('fam-loading-message');
    if (status) status.textContent = 'FAMEDIA masih memuat. Jika belum terbuka, coba muat ulang halaman.';
  }, 15000);
  window.addEventListener('flutter-first-frame', () => {
    clearTimeout(slow);
    performance.mark('fam_flutter_first_frame');
    remove();
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', remove, {once:true});
    }
  }, {once:true});
})();
</script>
'''
LOADING_BODY = '''<main id="fam-app-loading">
  <img src="/images/fam_logo_ui.png" alt="" width="128" height="85" fetchpriority="high">
  <h1>FAMEDIA</h1>
  <p>Forum Alumni Al Muttaqin Jepara</p>
  <p id="fam-loading-message" role="status">Membuka aplikasi FAMEDIA…</p>
  <a href="/tentang/">Informasi tentang FAMEDIA</a>
</main>
'''


def home_language(match):
    # Only the public root gets an explicit language; leave the private
    # fallback byte-for-byte as provided by the app build.
    attrs = re.sub(r"""\s+lang\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""", "", match[1], flags=re.I)
    return '<html lang="id"' + attrs + '>'


def install_about(directory: Path) -> None:
    output = directory / ABOUT_PATH
    output.mkdir(parents=True, exist_ok=True)
    for name in ("index.html", "tentang.css"):
        copyfile(ABOUT_SOURCE / name, output / name)


def prepare(directory: Path) -> None:
    index = directory / "index.html"
    private = index.read_text(encoding="utf-8")
    if private.count(PRIVATE) != 1 or private.count("</head>") != 1 or private.count("</body>") != 1:
        raise ValueError("Expected private app shell; refusing unexpected HTML")
    if re.search(r'<link\b[^>]*rel=["\']canonical["\']', private, re.I):
        raise ValueError("Unexpected canonical in private fallback")
    home = private.replace(PRIVATE, PUBLIC, 1)
    home, n = re.subn(r"<html\b([^>]*)>", home_language, home, count=1, flags=re.I)
    if n != 1:
        raise ValueError("Missing HTML root element")
    home, n = re.subn(r"<title>.*?</title>", f"<title>{TITLE}</title>", home, count=1, flags=re.S)
    if n != 1:
        raise ValueError("Missing HTML title")
    home = re.sub(r'(<meta name="description" content=")[^"]*(">)',
                  lambda m: m[1] + DESCRIPTION + m[2], home, count=1)
    for name in ("og:title", "twitter:title", "og:description", "twitter:description"):
        value = TITLE if name.endswith(":title") else DESCRIPTION
        home = re.sub(r'(<meta (?:property|name)="' + name + r'" content=")[^"]*(">)',
                      lambda m: m[1] + value + m[2], home, count=1)
    markup = ('<link rel="canonical" href="' + ORIGIN + '">\n'
              '<script type="application/ld+json">' + json.dumps(SCHEMA, ensure_ascii=False) + '</script>\n')
    if not re.search(r'<meta\s+name=["\']viewport["\']', home, re.I):
        markup += '<meta name="viewport" content="width=device-width,initial-scale=1">\n'
    home = home.replace("</head>", markup + LOADING_HEAD + "</head>", 1)
    home, n = re.subn(r"<body\b[^>]*>", lambda m: m[0] + "\n" + LOADING_BODY, home, count=1, flags=re.I)
    if n != 1:
        raise ValueError("Missing body element")
    # Genuine fallback for browsers where JavaScript is disabled. Enabled
    # browsers enter the same Flutter login/app immediately; the initial
    # status above is not a navigation gate or an added waiting period.
    no_script = (
        '<noscript><main><h1>FAMEDIA — Forum Alumni Al Muttaqin Jepara</h1>'
        '<p>Aktifkan JavaScript untuk menggunakan aplikasi FAMEDIA (FAM FAALUJA). '
        'Informasi tentang komunitas, manfaat dan cara bergabung dapat dibaca tanpa JavaScript.</p>'
        '<p><a href="/tentang/">Tentang FAMEDIA</a> · <a href="/privasi/">Kebijakan Privasi</a></p>'
        '</main></noscript>'
    )
    home = home.replace("</body>", no_script + "\n</body>", 1)
    install_about(directory)
    (directory / "404.html").write_text(private, encoding="utf-8")
    index.write_text(home, encoding="utf-8")
    # A direct HTTPS app link still has a usable browser fallback, even if
    # Android verification is disabled or the app is not installed.
    open_app = directory / "buka-aplikasi" / "index.html"
    open_app.parent.mkdir(parents=True, exist_ok=True)
    open_app.write_text(
        '<!doctype html><html lang="id"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<meta name="referrer" content="no-referrer">' + PRIVATE +
        '<title>Buka FAMEDIA</title></head><body>'
        '<main><h1>FAMEDIA</h1><p>Jika aplikasi belum terbuka, Anda dapat tetap memakai versi web.</p>'
        '<a href="/?app=web">Lanjutkan di web</a></main></body></html>',
        encoding="utf-8")
    (directory / "robots.txt").write_text("User-agent: *\nDisallow:\nSitemap: " + ORIGIN + "sitemap.xml\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    prepare(parser.parse_args().directory)
