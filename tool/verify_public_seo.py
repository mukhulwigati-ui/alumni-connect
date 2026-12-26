"""Verify the public SEO contract against production; never query member data."""
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from xml.etree import ElementTree
import re
from html.parser import HTMLParser
from io import BytesIO

if __package__:
    from .install_web_branding import (
        SOCIAL_PATH, SOCIAL_URL, SOCIAL_WIDTH, SOCIAL_HEIGHT, SOCIAL_MAX_BYTES, SOCIAL_ALT,
        FALLBACK_TITLE, FALLBACK_DESCRIPTION, ORIGIN)
    from .public_home_seo import TITLE, DESCRIPTION
else:
    from install_web_branding import (
        SOCIAL_PATH, SOCIAL_URL, SOCIAL_WIDTH, SOCIAL_HEIGHT, SOCIAL_MAX_BYTES, SOCIAL_ALT,
        FALLBACK_TITLE, FALLBACK_DESCRIPTION, ORIGIN)
    from public_home_seo import TITLE, DESCRIPTION

CRAWLERS = (
    'WhatsApp/2.26',
    'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)',
)


class HeadMetadata(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.values = {}

    def handle_starttag(self, tag, attrs):
        if tag == 'head':
            self.in_head = True
        if self.in_head and tag == 'meta':
            attrs = dict(attrs)
            key = attrs.get('property') or attrs.get('name')
            if key:
                self.values.setdefault(key, []).append(attrs.get('content'))

    def handle_endtag(self, tag):
        if tag == 'head':
            self.in_head = False


def require_social_metadata(markup, title, description):
    parser = HeadMetadata()
    parser.feed(markup)
    expected = {
        'og:type': 'website',
        'og:site_name': 'FAMEDIA',
        'og:locale': 'id_ID',
        'og:title': title,
        'og:description': description,
        'og:url': ORIGIN,
        'og:image': SOCIAL_URL,
        'og:image:secure_url': SOCIAL_URL,
        'og:image:type': 'image/jpeg',
        'og:image:width': str(SOCIAL_WIDTH),
        'og:image:height': str(SOCIAL_HEIGHT),
        'og:image:alt': SOCIAL_ALT,
        'twitter:card': 'summary_large_image',
        'twitter:title': title,
        'twitter:description': description,
        'twitter:image': SOCIAL_URL,
        'twitter:image:alt': SOCIAL_ALT,
    }
    for name, value in expected.items():
        assert parser.values.get(name) == [value], f'Invalid or duplicate social metadata: {name}'


def get_card_response(path, user_agent):
    # Only the public homepage and known, versioned brand image are requested.
    assert path in ('', SOCIAL_PATH)
    request = Request(ORIGIN + path, headers={
        'User-Agent': user_agent, 'Accept-Encoding': 'identity'})
    try:
        response = urlopen(request, timeout=20)
    except HTTPError as error:
        response = error
    with response:
        limit = SOCIAL_MAX_BYTES + 1 if path else 2_000_000
        return response.status, response.headers.get_content_type(), response.read(limit)


def require_light_card(card):
    # Reject the observed black-card regression as well as a blank white
    # replacement. Validate decoded pixels, not just dimensions or MIME.
    assert card.mode == 'RGB', 'Social card must be opaque RGB'
    for point in ((8, 8), (card.width - 9, 8),
                  (8, card.height - 9), (card.width - 9, card.height - 9)):
        assert min(card.getpixel(point)) >= 230, 'Social card must have a light background'
    histogram = card.convert('L').histogram()
    pixels = card.width * card.height
    assert sum(histogram[220:]) >= pixels * 0.60, 'Social card is too dark'
    assert sum(histogram[:65]) >= pixels * 0.04, 'Dark-green brand mark is not visible'


def verify_social_card(fetch=get_card_response):
    from PIL import Image
    for user_agent in CRAWLERS:
        status, mime, raw = fetch('', user_agent)
        assert status == 200 and mime == 'text/html', 'Crawler cannot read homepage'
        require_social_metadata(raw.decode('utf-8'), TITLE, DESCRIPTION)
        status, mime, data = fetch(SOCIAL_PATH, user_agent)
        assert status == 200 and mime == 'image/jpeg', 'Crawler cannot read JPEG card'
        assert 0 < len(data) <= SOCIAL_MAX_BYTES, 'Social card exceeds byte budget'
        with Image.open(BytesIO(data)) as card:
            assert card.format == 'JPEG' and card.size == (SOCIAL_WIDTH, SOCIAL_HEIGHT), \
                'Social card encoding or dimensions do not match metadata'
            card.load()
            require_light_card(card)
    print('Social card verified: both WhatsApp and Facebook user agents can read HTML and light 1200×630 JPEG.')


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
    require_social_metadata(fallback, FALLBACK_TITLE, FALLBACK_DESCRIPTION)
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
    verify_social_card()
