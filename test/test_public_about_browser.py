"""Exercise the public information page through a real mobile/desktop browser."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import shutil
import tempfile
from threading import Thread
import unittest

from playwright.sync_api import sync_playwright

from tool.install_web_branding import install
from tool.public_home_seo import prepare
from tool.verify_public_seo import require_about
from test_public_home_seo import BEACON_JS, BEACON_SRC, BEACON_TAG

LOGO = Path(__file__).resolve().parents[1] / 'assets/images/fam_logo.png'


class PublicAboutBrowserTest(unittest.TestCase):
    def test_loading_status_is_replaced_by_first_frame_without_navigation(self):
        with tempfile.TemporaryDirectory() as tmp:
            web = Path(tmp)
            (web / 'index.html').write_text(
                '<!doctype html><html><head><title>Scaffold</title></head><body>'
                '<script src="/bootstrap.js" async></script><button id="app-control" hidden>Masuk</button>'
                '</body></html>', encoding='utf-8')
            (web / 'manifest.json').write_text('{"name":"scaffold"}', encoding='utf-8')
            # Simulate Flutter's asynchronous loader and actual first-frame
            # DOM event without loading an authenticated application in CI.
            (web / 'bootstrap.js').write_text(
                "window.loaderStarted = true; window.testFrame = () => {"
                "document.querySelector('#app-control').hidden = false;"
                "window.dispatchEvent(new Event('flutter-first-frame'));};", encoding='utf-8')
            install(web, LOGO)
            prepare(web)

            class Handler(SimpleHTTPRequestHandler):
                def log_message(self, *args):
                    pass

            server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=tmp))
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            origin = f'http://127.0.0.1:{server.server_port}'
            try:
                with sync_playwright() as playwright:
                    chrome = shutil.which('google-chrome') or shutil.which('google-chrome-stable')
                    options = {'executable_path': chrome} if chrome else {}
                    browser = playwright.chromium.launch(headless=True, **options)
                    try:
                        for width in (320, 390, 1440):
                            with self.subTest(width=width):
                                page = browser.new_page(viewport={'width': width, 'height': 850})
                                try:
                                    address = origin + '/?app=web#fixture'
                                    page.goto(address)
                                    self.assertTrue(page.locator('#fam-app-loading').is_visible())
                                    self.assertTrue(page.get_by_role('status').is_visible())
                                    self.assertTrue(page.evaluate('window.loaderStarted'))
                                    self.assertEqual(page.evaluate("document.querySelector('#fam-app-loading img').naturalWidth"), 320)
                                    self.assertFalse(page.locator('#app-control').is_visible())
                                    page.evaluate('window.testFrame()')
                                    self.assertEqual(page.locator('#fam-app-loading').count(), 0)
                                    self.assertTrue(page.get_by_role('button', name='Masuk').is_visible())
                                    page.get_by_role('button', name='Masuk').click()
                                    self.assertEqual(page.url, address)
                                    self.assertEqual(page.evaluate("performance.getEntriesByName('fam_flutter_first_frame').length"), 1)
                                finally:
                                    page.close()

                        page = browser.new_page(java_script_enabled=False)
                        try:
                            page.goto(origin + '/')
                            self.assertFalse(page.locator('#fam-app-loading').is_visible())
                            self.assertTrue(page.get_by_role('link', name='Tentang FAMEDIA', exact=True).is_visible())
                        finally:
                            page.close()
                    finally:
                        browser.close()
            finally:
                server.shutdown()
                server.server_close()
                thread.join(timeout=5)

    def test_responsive_information_and_existing_app_navigation(self):
        with tempfile.TemporaryDirectory() as tmp:
            web = Path(tmp)
            (web / 'index.html').write_text(
                '<!doctype html><html><head><title>Scaffold</title></head>'
                '<body>App entry fixture</body></html>', encoding='utf-8')
            (web / 'manifest.json').write_text('{"name":"scaffold"}', encoding='utf-8')
            install(web, LOGO)
            prepare(web)

            class Handler(SimpleHTTPRequestHandler):
                def log_message(self, *args):
                    pass

            server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Handler, directory=tmp))
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            origin = f'http://127.0.0.1:{server.server_port}'
            try:
                with sync_playwright() as playwright:
                    chrome = shutil.which('google-chrome') or shutil.which('google-chrome-stable')
                    options = {'executable_path': chrome} if chrome else {}
                    browser = playwright.chromium.launch(headless=True, **options)
                    try:
                        for width in (320, 390, 768, 1440):
                            with self.subTest(width=width):
                                page = browser.new_page(viewport={'width': width, 'height': 850})
                                try:
                                    response = page.goto(origin + '/tentang/', wait_until='networkidle')
                                    self.assertEqual(response.status, 200)
                                    self.assertTrue(page.get_by_role('heading', level=1).is_visible())
                                    call = page.get_by_role('link', name='Masuk atau daftar di FAMEDIA')
                                    self.assertTrue(call.is_visible())
                                    metrics = page.evaluate("""() => ({
                                        width:document.documentElement.clientWidth,
                                        scrollWidth:document.documentElement.scrollWidth,
                                        logoLoaded:document.querySelector('.hero-logo').naturalWidth === 1200,
                                        featureCount:document.querySelectorAll('.features article').length,
                                    })""")
                                    self.assertEqual(metrics, {
                                        'width': width, 'scrollWidth': width,
                                        'logoLoaded': True, 'featureCount': 6,
                                    })
                                    # Verify the real anchor leads back to the original app
                                    # URL; this is a public route fixture, not a login attempt.
                                    call.click()
                                    self.assertEqual(page.url, origin + '/?app=web')
                                finally:
                                    page.close()

                        # Browsers without JavaScript still get actual readable
                        # public content and working links, not a blank shell.
                        page = browser.new_page(viewport={'width': 390, 'height': 850},
                                                java_script_enabled=False)
                        try:
                            page.goto(origin + '/tentang/')
                            self.assertTrue(page.get_by_role('heading', level=1).is_visible())
                            self.assertTrue(page.get_by_role('heading', name='Cara bergabung').is_visible())
                            page.goto(origin + '/')
                            self.assertTrue(page.get_by_role('link', name='Tentang FAMEDIA').is_visible())
                            page.get_by_role('link', name='Tentang FAMEDIA').click()
                            self.assertEqual(page.url, origin + '/tentang/')
                        finally:
                            page.close()

                        # Simulate Cloudflare's exact provider tag with a
                        # synthetic token and matching SRI. No real analytics
                        # request is sent, even if CSP were to regress.
                        about_path = web / 'tentang' / 'index.html'
                        original = about_path.read_text(encoding='utf-8')
                        injected = original.replace('</body>', BEACON_TAG + '</body>')
                        require_about(injected)
                        about_path.write_text(injected, encoding='utf-8')
                        attempts = []
                        console = []
                        page = browser.new_page(viewport={'width': 390, 'height': 850})
                        try:
                            def intercept_beacon(route):
                                attempts.append('beacon')
                                route.fulfill(status=200, content_type='application/javascript',
                                              headers={'Access-Control-Allow-Origin': '*'},
                                              body=BEACON_JS)

                            def intercept_rum(route):
                                attempts.append('rum')
                                route.fulfill(status=204)

                            page.route('https://static.cloudflareinsights.com/**', intercept_beacon)
                            page.route('**/cdn-cgi/rum*', intercept_rum)
                            page.on('console', lambda message: console.append(message.text))
                            response = page.goto(origin + '/tentang/', wait_until='networkidle')
                            self.assertEqual(response.status, 200)
                            self.assertTrue(page.get_by_role('heading', level=1).is_visible())
                            self.assertEqual(attempts, [], 'CSP must block beacon before any network fetch')
                            self.assertEqual(page.evaluate("typeof window.__fam_beacon_executed"), 'undefined')
                            self.assertTrue(any(BEACON_SRC in message and 'Content Security Policy' in message
                                                and "script-src 'none'" in message for message in console),
                                            'Expected an explicit CSP block for the provider module')
                        finally:
                            page.close()
                            about_path.write_text(original, encoding='utf-8')
                    finally:
                        browser.close()
            finally:
                server.shutdown()
                server.server_close()
                thread.join(timeout=5)


if __name__ == '__main__':
    unittest.main()
