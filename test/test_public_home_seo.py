import json
import tempfile
import unittest
from pathlib import Path
from tool.public_home_seo import prepare, PRIVATE, PUBLIC, TITLE, ORIGIN, ABOUT_SOURCE, ABOUT_URL
from tool.verify_public_seo import require_about, require_sitemap

SHELL = ('<!doctype html><html><head><title>FAM FALUJA</title>'
         '<meta name="description" content="old">' + PRIVATE +
         '<meta name="fam-release" content="sample">'
         '<meta property="og:title" content="old"></head><body>'
         '<script src="flutter_bootstrap.hash.js" async></script></body></html>')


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
            self.assertNotIn('flutter-first-frame', home)
            schema = json.loads(home.split('<script type="application/ld+json">')[1].split('</script>')[0])
            self.assertEqual([v['@type'] for v in schema['@graph']], ['WebSite', 'Organization'])
            website = schema['@graph'][0]
            self.assertEqual((website['name'], website['alternateName'], website['url']), ('FAMEDIA', 'FAM FALUJA', ORIGIN))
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


if __name__ == '__main__':
    unittest.main()
