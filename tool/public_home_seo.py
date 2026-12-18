"""Publish SEO for the public homepage only; retain the private Flutter fallback."""
from pathlib import Path
import argparse
import json
import re

ORIGIN = "https://famedia.web.id/"
TITLE = "FAMEDIA – Forum Alumni Al Muttaqin Jepara"
DESCRIPTION = ("Jejaring sosial resmi Forum Alumni Al Muttaqin Jepara. "
               "Terhubung dengan Alumni Almuttaqin, berbagi cerita, informasi, kegiatan dan peluang usaha.")
PRIVATE = '<meta name="robots" content="noindex, nofollow, noarchive, nosnippet">'
PUBLIC = '<meta name="robots" content="index, follow">'
SCHEMA = {"@context": "https://schema.org", "@graph": [
    {"@type": "WebSite", "@id": ORIGIN + "#website", "name": "FAMEDIA",
     "alternateName": "FAM FALUJA", "url": ORIGIN, "inLanguage": "id-ID",
     "publisher": {"@id": ORIGIN + "#organization"}},
    {"@type": "Organization", "@id": ORIGIN + "#organization",
     "name": "Forum Alumni Al Muttaqin", "alternateName": "FAM",
     "url": ORIGIN, "logo": ORIGIN + "images/fam_logo_social_v2.png"}
]}
def prepare(directory: Path) -> None:
    index = directory / "index.html"
    private = index.read_text(encoding="utf-8")
    if private.count(PRIVATE) != 1 or private.count("</head>") != 1 or private.count("</body>") != 1:
        raise ValueError("Expected private app shell; refusing unexpected HTML")
    if re.search(r'<link\b[^>]*rel=["\']canonical["\']', private, re.I):
        raise ValueError("Unexpected canonical in private fallback")
    home = private.replace(PRIVATE, PUBLIC, 1)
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
    (directory / "404.html").write_text(private, encoding="utf-8")
    index.write_text(home, encoding="utf-8")
    (directory / "robots.txt").write_text("User-agent: *\nDisallow:\nSitemap: " + ORIGIN + "sitemap.xml\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    prepare(parser.parse_args().directory)
