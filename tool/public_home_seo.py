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
    home = home.replace("</head>", markup + "</head>", 1)
    # This is a genuine fallback for browsers where JavaScript is disabled,
    # not a startup overlay or content hidden from users. JS-enabled browsers
    # still enter the normal Flutter login/app immediately.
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
