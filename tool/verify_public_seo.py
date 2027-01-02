"""Verify the public SEO contract against production; never query member data."""
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from xml.etree import ElementTree
import argparse
import base64
import binascii
import json
import re
from html.parser import HTMLParser
from io import BytesIO

if __package__:
    from .install_web_branding import (
        SOCIAL_PATH, SOCIAL_URL, SOCIAL_WIDTH, SOCIAL_HEIGHT, SOCIAL_MAX_BYTES, SOCIAL_ALT,
        FALLBACK_TITLE, FALLBACK_DESCRIPTION, ORIGIN)
    from .public_home_seo import TITLE, DESCRIPTION, ABOUT_PATH, ABOUT_URL, ABOUT_TITLE, ABOUT_DESCRIPTION
else:
    from install_web_branding import (
        SOCIAL_PATH, SOCIAL_URL, SOCIAL_WIDTH, SOCIAL_HEIGHT, SOCIAL_MAX_BYTES, SOCIAL_ALT,
        FALLBACK_TITLE, FALLBACK_DESCRIPTION, ORIGIN)
    from public_home_seo import TITLE, DESCRIPTION, ABOUT_PATH, ABOUT_URL, ABOUT_TITLE, ABOUT_DESCRIPTION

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


def require_social_metadata(markup, title, description, canonical=ORIGIN):
    parser = HeadMetadata()
    parser.feed(markup)
    expected = {
        'og:type': 'website',
        'og:site_name': 'FAMEDIA',
        'og:locale': 'id_ID',
        'og:title': title,
        'og:description': description,
        'og:url': canonical,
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



ABOUT_CSP = ("default-src 'none'; script-src 'none'; connect-src 'none'; "
             "style-src 'self'; img-src 'self'; base-uri 'none'; "
             "form-action 'none'; object-src 'none'")


class PublicAboutHTML(HTMLParser):
    """Inspect the actual visible HTML, not an artificial crawler response."""

    def __init__(self):
        super().__init__()
        self.lang = None
        self.in_head = False
        self.in_body = False
        self.in_h1 = False
        self.in_script = False
        self.ignored = 0
        self.h1_count = 0
        self.heading = []
        self.words = []
        self.links = []
        self.canonical = []
        self.csp = []
        self.scripts = []
        self.script_text = []
        self.forms = []
        self.unsafe_attributes = False

    def handle_starttag(self, tag, attrs):
        # Reject duplicate attributes (the first wins in HTML, not the last)
        # and inline event handlers, independently of CSP's enforcement.
        if len(attrs) != len(dict(attrs)) or any(key.startswith('on') for key, _ in attrs):
            self.unsafe_attributes = True
        attrs = dict(attrs)
        if tag == 'html':
            self.lang = attrs.get('lang')
        if tag == 'head':
            self.in_head = True
        if tag == 'body':
            self.in_body = True
        if tag == 'h1' and self.in_body:
            self.in_h1 = True
            self.h1_count += 1
        if tag == 'link' and attrs.get('rel') == 'canonical':
            self.canonical.append(attrs.get('href'))
        if tag == 'meta' and attrs.get('http-equiv', '').lower() == 'content-security-policy':
            self.csp.append((self.in_head, len(self.scripts), attrs.get('content')))
        if tag == 'a' and self.in_body:
            self.links.append(attrs.get('href'))
        if tag in ('script', 'style'):
            self.ignored += 1
        if tag == 'script':
            self.in_script = True
            self.scripts.append((self.in_head, self.in_body, attrs))
            self.script_text.append('')
        if tag in ('form', 'input', 'iframe', 'object', 'embed'):
            self.forms.append(tag)

    def handle_endtag(self, tag):
        if tag in ('script', 'style'):
            self.ignored = max(0, self.ignored - 1)
        if tag == 'script':
            self.in_script = False
        if tag == 'h1':
            self.in_h1 = False
        if tag == 'head':
            self.in_head = False
        if tag == 'body':
            self.in_body = False

    def handle_data(self, data):
        if self.in_script:
            self.script_text[-1] += data
        if self.in_body and not self.ignored:
            self.words.extend(data.split())
            if self.in_h1:
                self.heading.append(data)


def blocked_cloudflare_beacon(attrs, script_text):
    # Cloudflare may inject one versioned Web Analytics module at the edge.
    # Recognize only the observed official tag shape, never permit its script
    # or any connection in CSP. Do not print the provider's beacon token.
    if set(attrs) != {'type', 'src', 'integrity', 'crossorigin', 'data-cf-beacon'}:
        return False
    if attrs['type'] != 'module' or attrs['crossorigin'] != 'anonymous' or script_text.strip():
        return False
    if not re.fullmatch(r'https://static\.cloudflareinsights\.com/beacon\.min\.js/v[0-9a-fA-F]{32,64}', attrs['src'] or ''):
        return False
    integrity = attrs['integrity'] or ''
    if not integrity.startswith('sha512-'):
        return False
    try:
        if len(base64.b64decode(integrity[7:], validate=True)) != 64:
            return False
        config = json.loads(attrs['data-cf-beacon'])
    except (ValueError, TypeError, binascii.Error):
        return False
    return (isinstance(config, dict) and set(config) == {'version', 'token', 'r', 'spa'}
            and isinstance(config['version'], str) and re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', config['version'])
            and isinstance(config['token'], str) and re.fullmatch(r'[0-9a-fA-F]{32}', config['token'])
            and type(config['r']) is int and config['r'] == 1
            and type(config['spa']) is int and config['spa'] == 2)


def require_about(markup):
    assert '<title>' + ABOUT_TITLE + '</title>' in markup
    assert '<meta name="robots" content="index, follow">' in markup
    require_social_metadata(markup, ABOUT_TITLE, ABOUT_DESCRIPTION, ABOUT_URL)
    parsed = PublicAboutHTML()
    parsed.feed(markup)
    assert parsed.lang == 'id' and parsed.canonical == [ABOUT_URL], 'About page language or canonical invalid'
    assert parsed.h1_count == 1 and 'FAMEDIA' in ''.join(parsed.heading) and 'Al Muttaqin Jepara' in ''.join(parsed.heading)
    assert len(parsed.words) >= 150, 'About page must contain real public information'
    assert set(('/', '/?app=web', '/privasi/', '/ketentuan/', '/hapus-akun/')).issubset(parsed.links), 'Public links missing'
    assert parsed.csp == [(True, 0, ABOUT_CSP)], 'About page must explicitly block all scripts and connections before loading content'
    assert not parsed.forms and not parsed.unsafe_attributes, 'About page must not load app or collect data'
    assert 1 <= len(parsed.scripts) <= 2 and parsed.scripts[0] == (True, False, {'type': 'application/ld+json'}), 'Unexpected script in about page'
    if len(parsed.scripts) == 2:
        in_head, in_body, attrs = parsed.scripts[1]
        assert not in_head and in_body and blocked_cloudflare_beacon(attrs, parsed.script_text[1]), 'Unexpected script beyond CSP-blocked Cloudflare beacon'
    schema = json.loads(parsed.script_text[0])
    assert schema['@type'] == 'AboutPage' and schema['url'] == ABOUT_URL
    assert schema['isPartOf'] == {'@id': ORIGIN + '#website'}
    assert schema['about'] == {'@id': ORIGIN + '#organization'}


def require_sitemap(xml, require_about_sitemap=True):
    urls = [e.text for e in ElementTree.fromstring(xml).findall(
        './/{http://www.sitemaps.org/schemas/sitemap/0.9}loc')]
    assert urls.count(ORIGIN) == 1
    assert len(urls) == len(set(urls)), 'Duplicate sitemap URL'
    static = {ORIGIN, ABOUT_URL}
    assert all(u in static or re.fullmatch(
        re.escape(ORIGIN) + r'[a-z0-9_]{3,30}/status/[1-9][0-9]{0,18}', u or '') for u in urls)
    if require_about_sitemap:
        assert urls.count(ABOUT_URL) == 1, 'About page missing from live sitemap'
    return urls


def get(path):
    try:
        response = urlopen(Request(ORIGIN + path, headers={
            'User-Agent': 'FAM SEO release verification', 'Accept-Encoding': 'identity'
        }), timeout=20)
    except HTTPError as error:
        response = error
    with response:
        return response.status, response.headers.get('X-Robots-Tag', ''), response.read(2_000_000).decode('utf-8')


def verify(fetch=get, require_about_sitemap=True):
    status, robots, home = fetch('')
    assert status == 200 and 'noindex' not in robots.lower(), 'Homepage blocked by HTTP robots'
    assert '<meta name="robots" content="index, follow">' in home, 'Homepage meta not indexable'
    assert '<link rel="canonical" href="' + ORIGIN + '">' in home
    assert 'FAMEDIA – Forum Alumni Al Muttaqin Jepara' in home
    assert '<html lang="id"' in home
    assert 'application/ld+json' in home
    assert '<main id="fam-app-loading">' in home and 'Membuka aplikasi FAMEDIA' in home
    assert "performance.mark('fam_flutter_first_frame')" in home
    assert 'src="/images/fam_logo_ui.png"' in home
    root_schema = json.loads(re.search(r'<script type="application/ld\+json">(.*?)</script>', home, re.S)[1])
    website = next(row for row in root_schema['@graph'] if row['@type'] == 'WebSite')
    assert website['name'] == 'FAMEDIA' and website['alternateName'] == 'FAM FAALUJA' and website['url'] == ORIGIN
    status, robots, about = fetch(ABOUT_PATH)
    assert status == 200 and 'noindex' not in robots.lower(), 'Public about page unavailable or blocked'
    require_about(about)
    status, _, css = fetch(ABOUT_PATH + 'tentang.css')
    assert status == 200 and '--ink:' in css, 'About page stylesheet unavailable'
    status, robots, fallback = fetch('404.html')
    assert status in (200, 404) and 'name="robots" content="noindex, nofollow, noarchive, nosnippet"' in fallback
    assert 'fam-public-intro' not in fallback and 'fam-app-loading' not in fallback
    require_social_metadata(fallback, FALLBACK_TITLE, FALLBACK_DESCRIPTION)
    status, robots, private = fetch('post/00000000-0000-0000-0000-000000000000')
    assert status == 404 and 'noindex' in robots.lower(), 'Private/unknown post not protected'
    assert 'application/ld+json' not in private
    status, _, robots_txt = fetch('robots.txt')
    assert status == 200 and 'Sitemap: ' + ORIGIN + 'sitemap.xml' in robots_txt
    status, _, xml = fetch('sitemap.xml')
    assert status == 200
    urls = require_sitemap(xml, require_about_sitemap)
    if ABOUT_URL not in urls:
        print('About page is live; sitemap awaits the second (Worker) release.')
    posts = len(set(urls) - {ORIGIN, ABOUT_URL})
    print(f'Public SEO verified: indexable homepage/about page, private fallback, private post denied, sitemap with {posts} public post(s).')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--allow-pending-about-sitemap', action='store_true',
                        help='One-time static publication before the Worker lists the about page')
    args = parser.parse_args()
    verify(require_about_sitemap=not args.allow_pending_about_sitemap)
    verify_social_card()
