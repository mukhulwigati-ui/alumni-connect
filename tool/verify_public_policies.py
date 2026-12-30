"""Verify that deployed policy URLs serve public static pages rather than the SPA."""
import time
from urllib.request import Request, urlopen

ORIGIN = "https://famedia.web.id"
CHECKS = {
    "/privasi/": ("Kebijakan Privasi | FAM FAALUJA", "Supabase"),
    "/ketentuan/": ("Ketentuan Layanan | FAM FAALUJA", "CSAE"),
    "/hapus-akun/": ("Penghapusan Akun | FAM FAALUJA", "mailto:aris.suharyanto79@gmail.com", "30 hari kalender"),
    "/kebijakan.css": (":root", "--primary"),
}


def verify():
    for path, markers in CHECKS.items():
        url = ORIGIN + path
        request = Request(url, headers={"User-Agent": "FAMEDIA-Policy-Verification/1.0", "Cache-Control": "no-cache"})
        with urlopen(request, timeout=15) as response:
            if response.status != 200 or response.geturl() != url:
                raise RuntimeError(f"Unexpected response for {url}: {response.status} {response.geturl()}")
            source = response.read().decode("utf-8")
            for marker in markers:
                if marker not in source:
                    raise RuntimeError(f"Missing expected content at {url}: {marker}")
        print(f"Verified {url}", flush=True)


if __name__ == "__main__":
    for attempt in range(12):
        try:
            verify()
            break
        except Exception as exc:
            print(f"Attempt {attempt + 1}: {exc}", flush=True)
            if attempt == 11:
                raise
            time.sleep(5)
