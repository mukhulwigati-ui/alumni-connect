import json
import tempfile
import unittest
from pathlib import Path
from html.parser import HTMLParser
from tool.public_home_seo import prepare, PRIVATE, PUBLIC, TITLE, ORIGIN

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


if __name__ == '__main__':
    unittest.main()
