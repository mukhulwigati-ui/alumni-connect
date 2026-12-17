"""Verify the public SEO contract against production; never query member data."""
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from xml.etree import ElementTree
import re

ORIGIN = 'https://famedia.web.id/'


def get(path):
    try:
        response = urlopen(Request(ORIGIN + path, headers={
            'User-Agent': 'FAM SEO release verification', 'Accept-Encoding': 'identity'
        }), timeout=20)
    except HTTPError as error:
        response = error
    with response:
        return response.status, response.headers.get('X-Robots-Tag', ''), response.read(2_000_000).decode('utf-8')


def verify(fetch=get):
    status, robots, home = fetch('')
    assert status == 200 and 'noindex' not in robots.lower(), 'Homepage blocked by HTTP robots'
    assert '<meta name="robots" content="index, follow">' in home, 'Homepage meta not indexable'
    assert '<link rel="canonical" href="' + ORIGIN + '">' in home
    assert 'FAMEDIA – Forum Alumni Al Muttaqin Jepara' in home
    assert 'application/ld+json' in home
    status, robots, fallback = fetch('404.html')
    assert status in (200, 404) and 'name="robots" content="noindex, nofollow, noarchive, nosnippet"' in fallback
    assert 'fam-public-intro' not in fallback
    status, robots, private = fetch('post/00000000-0000-0000-0000-000000000000')
    assert status == 404 and 'noindex' in robots.lower(), 'Private/unknown post not protected'
    assert 'application/ld+json' not in private
    status, _, robots_txt = fetch('robots.txt')
    assert status == 200 and 'Sitemap: ' + ORIGIN + 'sitemap.xml' in robots_txt
    status, _, xml = fetch('sitemap.xml')
    assert status == 200
    urls = [e.text for e in ElementTree.fromstring(xml).findall('.//{http://www.sitemaps.org/schemas/sitemap/0.9}loc')]
    assert urls.count(ORIGIN) == 1
    assert all(u == ORIGIN or re.fullmatch(re.escape(ORIGIN) + r'[a-z0-9_]{3,30}/status/[1-9][0-9]{0,18}', u or '') for u in urls)
    print(f'Public SEO verified: indexable homepage, private fallback, private post denied, sitemap with {len(urls)-1} public post(s).')


if __name__ == '__main__':
    verify()
