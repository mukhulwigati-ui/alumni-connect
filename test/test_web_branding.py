"""Exercise the exact production icon/metadata pipeline with the real FAM logo."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import json
from pathlib import Path
import tempfile
from threading import Thread
import unittest
from urllib.request import Request, urlopen

from PIL import Image, ImageChops, ImageStat

from tool.install_web_branding import (
    install, SOCIAL_PATH, PREVIOUS_SOCIAL_PATH, SOCIAL_WIDTH, SOCIAL_HEIGHT, SOCIAL_MAX_BYTES,
    FALLBACK_TITLE, FALLBACK_DESCRIPTION, UI_LOGO_PATH, UI_LOGO_EDGE, UI_LOGO_MAX_BYTES,
)
from tool.public_home_seo import prepare, PRIVATE, PUBLIC, TITLE, DESCRIPTION, ABOUT_PATH
from tool.verify_public_seo import (
    CRAWLERS, require_about, require_light_card, require_social_metadata, verify_social_card,
)

LOGO = Path(__file__).resolve().parents[1] / 'assets/images/fam_logo.png'
SHELL = ('<!doctype html><html lang="id"><head><title>Scaffold</title>'
         '<meta name="description" content="Scaffold">'
         '<link rel="icon" type="image/png" href="favicon.png">'
         '<meta name="fam-release" content="fixture"></head><body>'
         '<script src="flutter_bootstrap.hash.js" async></script></body></html>')


class BrandingTest(unittest.TestCase):
    def test_real_logo_and_public_crawler_contract(self):
        with tempfile.TemporaryDirectory() as tmp:
            web = Path(tmp)
            (web / 'index.html').write_text(SHELL, encoding='utf-8')
            (web / 'manifest.json').write_text('{"name":"scaffold"}', encoding='utf-8')
            install(web, LOGO)
            self.assertEqual((web / 'images/fam_logo.png').read_bytes(), LOGO.read_bytes())
            generated = web / UI_LOGO_PATH
            app_logo = LOGO.with_name('fam_logo_ui.png')
            for path in (generated, app_logo):
                self.assertLessEqual(path.stat().st_size, UI_LOGO_MAX_BYTES)
                with Image.open(path) as compact:
                    self.assertEqual(compact.format, 'PNG')
                    self.assertEqual(compact.mode, 'RGBA')
                    self.assertLessEqual(max(compact.size), UI_LOGO_EDGE)
            with Image.open(generated) as expected, Image.open(app_logo) as actual:
                self.assertEqual(expected.size, actual.size)
                # The UI mark is the preserved source artwork at the actual
                # display size, not an unrelated or flattened substitute.
                self.assertLess(max(ImageStat.Stat(ImageChops.difference(expected, actual)).mean), 1.0)
            self.assertLess(app_logo.stat().st_size, LOGO.stat().st_size * .05)
            self.assertTrue((web / 'images/fam_logo_social_v2.png').exists())
            self.assertLessEqual((web / 'images/fam_logo_social_v2.png').stat().st_size, SOCIAL_MAX_BYTES)
            self.assertTrue((web / 'favicon.ico').exists())
            self.assertTrue((web / 'icons/Icon-512.png').exists())
            self.assertEqual(json.loads((web / 'manifest.json').read_text())['name'], 'FAM FAALUJA')
            actual_card = (web / SOCIAL_PATH).read_bytes()
            self.assertTrue(SOCIAL_PATH.endswith('v4.jpg'))
            self.assertEqual((web / PREVIOUS_SOCIAL_PATH).read_bytes(), actual_card)
            self.assertLessEqual(len(actual_card), SOCIAL_MAX_BYTES)
            with Image.open(BytesIO(actual_card)) as card:
                card.load()
                self.assertEqual(card.size, (SOCIAL_WIDTH, SOCIAL_HEIGHT))
                self.assertEqual(card.format, 'JPEG')
                self.assertEqual(card.mode, 'RGB')
                self.assertFalse(card.getexif())
                self.assertFalse(card.info.get('progressive', False))
                require_light_card(card)
                # A black background (v3 failure) and a blank light image
                # must both fail the same production pixel contract.
                for fill in ((0, 0, 0), (250, 248, 242)):
                    with self.assertRaises(AssertionError):
                        require_light_card(Image.new('RGB', card.size, fill))

            prepare(web)
            home = (web / 'index.html').read_text(encoding='utf-8')
            fallback = (web / '404.html').read_text(encoding='utf-8')
            self.assertIn(PUBLIC, home)
            self.assertNotIn(PRIVATE, home)
            self.assertIn(PRIVATE, fallback)
            self.assertNotIn('application/ld+json', fallback)
            self.assertNotIn('rel="canonical"', fallback)
            self.assertIn('flutter_bootstrap.hash.js', home)
            self.assertIn('fam-release', home)
            require_social_metadata(home, TITLE, DESCRIPTION)
            require_social_metadata(fallback, FALLBACK_TITLE, FALLBACK_DESCRIPTION)

            # Exercise an actual local HTTP response with crawler user agents.
            # The only files served are synthetic HTML and public brand assets.
            observed = []

            class Handler(SimpleHTTPRequestHandler):
                def do_GET(self):
                    observed.append((self.path, self.headers.get('User-Agent')))
                    super().do_GET()

                def log_message(self, *args):
                    pass

            server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=str(web)))
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                def fetch(path, user_agent):
                    url = f'http://127.0.0.1:{server.server_port}/' + path
                    with urlopen(Request(url, headers={'User-Agent': user_agent}), timeout=5) as response:
                        return response.status, response.headers.get_content_type(), response.read()

                verify_social_card(fetch)
                # A Googlebot smartphone request and an ordinary mobile UA
                # receive the same genuine, script-free public information page.
                mobile_agents = ('Googlebot/2.1 (+http://www.google.com/bot.html)', 'Mozilla/5.0 Mobile')
                pages = []
                for agent in mobile_agents:
                    status, mime, raw = fetch(ABOUT_PATH, agent)
                    self.assertEqual((status, mime), (200, 'text/html'))
                    require_about(raw.decode('utf-8'))
                    pages.append(raw)
                    status, mime, raw = fetch(ABOUT_PATH + 'tentang.css', agent)
                    self.assertEqual((status, mime), (200, 'text/css'))
                    self.assertIn(b'@media(max-width:36rem)', raw)
                self.assertEqual(pages[0], pages[1])
                self.assertEqual(observed, [
                    (path, agent)
                    for agent in CRAWLERS
                    for path in ('/', '/' + SOCIAL_PATH)
                ] + [
                    (path, agent)
                    for agent in mobile_agents
                    for path in ('/' + ABOUT_PATH, '/' + ABOUT_PATH + 'tentang.css')
                ])
            finally:
                server.shutdown()
                server.server_close()
                thread.join(timeout=5)


if __name__ == '__main__':
    unittest.main()
