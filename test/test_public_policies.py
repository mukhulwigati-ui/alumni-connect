"""Regression checks for publicly accessible FAMEDIA policies."""
from html.parser import HTMLParser
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
EMAIL = "aris.suharyanto79@gmail.com"
PAGES = {
    "privasi": "Kebijakan Privasi",
    "ketentuan": "Ketentuan Layanan",
    "hapus-akun": "Penghapusan Akun",
}


class PolicyHTML(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.tags = []
        self.links = []
        self.feed(source)

    def handle_starttag(self, tag, attrs):
        self.tags.append(tag)
        attrs = dict(attrs)
        if "href" in attrs:
            self.links.append(attrs["href"])


class PublicPoliciesTest(unittest.TestCase):
    def page(self, path):
        return (ROOT / "web_policy" / path / "index.html").read_text(encoding="utf-8")

    def test_public_pages(self):
        for path, title in PAGES.items():
            with self.subTest(path=path):
                source = self.page(path)
                html = PolicyHTML(source)
                self.assertIn(f"<title>{title} | FAM FAALUJA</title>", source)
                self.assertIn(EMAIL, source)
                self.assertIn("/kebijakan.css", html.links)
                self.assertIn("/tentang/", html.links)
                self.assertIn(f"https://famedia.web.id/{path}/", html.links)
                for target in PAGES:
                    self.assertIn(f"/{target}/", html.links)
                self.assertFalse(set(html.tags) & {"script", "form", "iframe", "input"})
        self.assertIn(":root", (ROOT / "web_policy/kebijakan.css").read_text())

    def test_deletion_without_login(self):
        source = self.page("hapus-akun")
        html = PolicyHTML(source)
        self.assertTrue(any(link.startswith(f"mailto:{EMAIL}?subject=") for link in html.links))
        self.assertIn("tanpa perlu masuk", source)
        self.assertIn("30 hari kalender", source)

    def test_privacy_and_child_safety(self):
        self.assertIn("Supabase", self.page("privasi"))
        self.assertIn('id="keselamatan-anak"', self.page("ketentuan"))
        self.assertIn("CSAE", self.page("ketentuan"))
        self.assertIn("26 Desember 2026", self.page("ketentuan"))
        self.assertIn("profil alumni untuk membuat laporan", self.page("ketentuan"))
        self.assertIn("famTermsVersion = '2026-12-26'", (ROOT / "lib/fam_social.dart").read_text())

    def test_inbox_privacy(self):
        privacy = self.page("privasi")
        self.assertIn("Pesan dalam aplikasi:", privacy)
        self.assertIn("pengirim dan penerima", privacy)
        self.assertIn("tidak dapat membuka percakapan pribadi", privacy)
        self.assertIn("tidak ditampilkan dalam notifikasi perangkat", privacy)
        self.assertIn("Pesan pribadi Inbox", self.page("hapus-akun"))
        self.assertIn("Inbox hanya untuk pesan teks", self.page("ketentuan"))

    def test_app_and_deployment_links(self):
        app = (ROOT / "lib/online.dart").read_text()
        workflow = (ROOT / ".github/workflows/web-preview.yml").read_text()
        for target in PAGES:
            self.assertIn(f"openPolicyPage('/{target}/')", app)
            self.assertIn(f"web_policy/{target}", workflow)
        self.assertIn("verify_public_policies.py", workflow)
        self.assertIn("if (kIsWeb) TextButton(onPressed: () => openPolicyPage('/tentang/')", app)
        self.assertIn("allow_pending_about_sitemap", workflow)


if __name__ == "__main__":
    unittest.main()
