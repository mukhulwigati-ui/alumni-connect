import base64
from hashlib import sha512
from html import escape
import json
import tempfile
import unittest
from pathlib import Path
from tool.public_home_seo import prepare, PRIVATE, PUBLIC, TITLE, ORIGIN, ABOUT_SOURCE, ABOUT_URL
from tool.verify_public_seo import ABOUT_CSP, require_about, require_sitemap

SHELL = ('<!doctype html><html><head><title>FAM FAALUJA</title>'
         '<meta name="description" content="old">' + PRIVATE +
         '<meta name="fam-release" content="sample">'
         '<meta property="og:title" content="old"></head><body>'
         '<script src="flutter_bootstrap.hash.js" async></script></body></html>')


BEACON_JS = "window.__fam_beacon_executed = true; fetch('/cdn-cgi/rum', {method:'POST', body:'synthetic'});"
BEACON_SRC = 'https://static.cloudflareinsights.com/beacon.min.js/v' + 'a' * 45
BEACON_INTEGRITY = 'sha512-' + base64.b64encode(sha512(BEACON_JS.encode()).digest()).decode()
BEACON_CONFIG = escape(json.dumps({'version': '2024.11.0', 'token': '0' * 32, 'r': 1, 'spa': 2}), quote=True)
BEACON_TAG = (f'<script type="module" src="{BEACON_SRC}" integrity="{BEACON_INTEGRITY}" '
              f'data-cf-beacon="{BEACON_CONFIG}" crossorigin="anonymous"></script>')


class SEOTest(unittest.TestCase):
    def test_public_root_only_and_fingerprint_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / 'index.html').write_text(SHELL)
            prepare(path)
            home = (path / 'index.html').read_text()
            fallback = (path / '404.html').read_text()
            self.assertEqual(fallback, SHELL)
            self.assertIn(PUBLIC, home)
            self.assertIn('<html lang="id">', home)
            self.assertIn('<noscript><main><h1>FAMEDIA', home)
            self.assertIn('<a href="/tentang/">Tentang FAMEDIA</a>', home)
            self.assertNotIn('<noscript>', fallback)
            self.assertNotIn(PRIVATE, home)
            self.assertIn(TITLE, home)
            self.assertIn(f'rel="canonical" href="{ORIGIN}"', home)
            self.assertIn('fam-release', home)
            self.assertIn('flutter_bootstrap.hash.js', home)
            self.assertNotIn('fam-public-intro', home)
            self.assertNotIn('fam-public-startup', home)
            self.assertNotIn('Memuat FAMEDIA', home)
            self.assertIn('<main id="fam-app-loading">', home)
            self.assertIn('Membuka aplikasi FAMEDIA', home)
            self.assertIn('src="/images/fam_logo_ui.png"', home)
            self.assertIn('flutter-first-frame', home)
            self.assertIn("performance.mark('fam_flutter_first_frame')", home)
            self.assertIn('name="viewport"', home)
            self.assertNotIn('fam-app-loading', fallback)
            self.assertNotIn('flutter-first-frame', fallback)
            lifecycle = home.split('<script id="fam-loading-lifecycle">')[1].split('</script>')[0]
            for forbidden in ('localStorage', 'sessionStorage', 'indexedDB', 'document.cookie', 'location.', 'fetch('):
                self.assertNotIn(forbidden, lifecycle)
            schema = json.loads(home.split('<script type="application/ld+json">')[1].split('</script>')[0])
            self.assertEqual([v['@type'] for v in schema['@graph']], ['WebSite', 'Organization'])
            website = schema['@graph'][0]
            self.assertEqual((website['name'], website['alternateName'], website['url']), ('FAMEDIA', 'FAM FAALUJA', ORIGIN))
            about = path / 'tentang' / 'index.html'
            self.assertEqual(about.read_bytes(), (ABOUT_SOURCE / 'index.html').read_bytes())
            require_about(about.read_text(encoding='utf-8'))
            self.assertEqual((path / 'tentang' / 'tentang.css').read_bytes(), (ABOUT_SOURCE / 'tentang.css').read_bytes())
            self.assertNotIn('application/ld+json', fallback)
            self.assertNotIn('fam-public-intro', fallback)
            self.assertIn('Sitemap: ' + ORIGIN + 'sitemap.xml', (path / 'robots.txt').read_text())
            app_fallback = (path / 'buka-aplikasi' / 'index.html').read_text()
            self.assertIn(PRIVATE, app_fallback)
            self.assertIn('href="/?app=web"', app_fallback)
            self.assertNotIn('<script', app_fallback)

    def test_fail_closed_if_input_is_not_private(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / 'index.html').write_text(SHELL.replace(PRIVATE, PUBLIC))
            with self.assertRaises(ValueError):
                prepare(path)
            self.assertFalse((path / '404.html').exists())

    def test_language_does_not_change_private_fallback(self):
        source = SHELL.replace('<html>', '<html lang="en" class="shell">')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / 'index.html').write_text(source)
            prepare(path)
            self.assertIn('<html lang="id" class="shell">', (path / 'index.html').read_text())
            self.assertEqual((path / '404.html').read_text(), source)

    def test_sitemap_accepts_only_canonical_public_targets(self):
        def sitemap(*urls):
            return '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' + ''.join(
                '<url><loc>' + url + '</loc></url>' for url in urls) + '</urlset>'

        public_post = ORIGIN + 'alumni_test/status/1000000001'
        self.assertEqual(require_sitemap(sitemap(ORIGIN, ABOUT_URL, public_post)),
                         [ORIGIN, ABOUT_URL, public_post])
        with self.assertRaises(AssertionError):
            require_sitemap(sitemap(ORIGIN, public_post))
        self.assertEqual(require_sitemap(sitemap(ORIGIN, public_post), require_about_sitemap=False),
                         [ORIGIN, public_post])
        for private in (ORIGIN + '404.html', ORIGIN + 'aktivasi/', ORIGIN + 'profile/alumni_test',
                        ORIGIN + 'foto/1000000001', 'https://example.invalid/tentang/'):
            with self.subTest(private=private), self.assertRaises(AssertionError):
                require_sitemap(sitemap(ORIGIN, ABOUT_URL, private), require_about_sitemap=False)
        with self.assertRaises(AssertionError):
            require_sitemap(sitemap(ORIGIN, ABOUT_URL, ABOUT_URL))

    def test_only_csp_blocked_provider_beacon_is_recognized(self):
        page = (ABOUT_SOURCE / 'index.html').read_text(encoding='utf-8')
        require_about(page)
        injected = page.replace('</body>', BEACON_TAG + '</body>')
        require_about(injected)

        bad_tags = [
            '<script src="/flutter_bootstrap.js"></script>',
            '<script src="https://evil.example/beacon.min.js"></script>',
            BEACON_TAG.replace('static.cloudflareinsights.com', 'static.cloudflareinsights.com.evil.example'),
            BEACON_TAG.replace(BEACON_SRC, BEACON_SRC + '?extra=1'),
            BEACON_TAG.replace('integrity="' + BEACON_INTEGRITY + '" ', ''),
            BEACON_TAG.replace('crossorigin="anonymous"', 'crossorigin="use-credentials"'),
            BEACON_TAG.replace('type="module"', 'type="module" onclick="unexpected()"'),
            BEACON_TAG.replace('src="' + BEACON_SRC + '"', 'src="/other.js" src="' + BEACON_SRC + '"'),
            BEACON_TAG.replace('</script>', 'unexpected()</script>'),
            BEACON_TAG + BEACON_TAG,
            '<form action="/"><input name="email"></form>',
            '<iframe src="/"></iframe>',
        ]
        for i, tag in enumerate(bad_tags):
            with self.subTest(invalid_tag=i), self.assertRaises(AssertionError):
                require_about(page.replace('</body>', tag + '</body>'))

        csp_tag = f'<meta http-equiv="Content-Security-Policy" content="{ABOUT_CSP}">'
        policies = [
            injected.replace(csp_tag, ''),
            injected.replace("script-src 'none'", "script-src https://static.cloudflareinsights.com"),
            injected.replace("connect-src 'none'", "connect-src 'self'"),
            injected.replace(csp_tag, csp_tag + csp_tag),
            injected.replace(csp_tag, '').replace('</head>', csp_tag + '</head>'),
        ]
        for i, content in enumerate(policies):
            with self.subTest(invalid_policy=i), self.assertRaises(AssertionError):
                require_about(content)
        with self.assertRaises(AssertionError):
            require_about(page.replace('</head>', BEACON_TAG + '</head>'))


if __name__ == '__main__':
    unittest.main()
