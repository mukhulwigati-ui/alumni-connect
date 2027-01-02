"""Prepare branded web icons and a lightweight, crawler-friendly social image.

Keep the legacy logo URL unchanged for organization schema and old references.
The versioned JPEG is a public brand image only: no alumni content is used.
"""
import argparse
import io
import json
import re
from pathlib import Path

ORIGIN = 'https://famedia.web.id/'
SOCIAL_PATH = 'images/fam_social_card_v4.jpg'
PREVIOUS_SOCIAL_PATH = 'images/fam_social_card_v3.jpg'
SOCIAL_URL = ORIGIN + SOCIAL_PATH
SOCIAL_WIDTH = 1200
SOCIAL_HEIGHT = 630
SOCIAL_MAX_BYTES = 200_000
UI_LOGO_PATH = 'images/fam_logo_ui.png'
UI_LOGO_MAX_BYTES = 60_000
UI_LOGO_EDGE = 320
SOCIAL_ALT = 'Logo FAM FAALUJA'
FALLBACK_TITLE = 'FAM FAALUJA | Forum Alumni Al Muttaqin'
FALLBACK_DESCRIPTION = ('Jejaring sosial resmi Forum Alumni Al Muttaqin. '
                        'Satu almamater, sejuta cerita.')


def install(web: Path, source: Path) -> None:
    from PIL import Image

    image = Image.open(source).convert('RGBA')

    def icon(size):
        copy = image.copy()
        copy.thumbnail((size, size), Image.Resampling.LANCZOS)
        canvas = Image.new('RGBA', (size, size))
        canvas.alpha_composite(copy, ((size - copy.width) // 2, (size - copy.height) // 2))
        return canvas

    icon(64).save(web / 'favicon.png')
    icon(64).save(web / 'favicon.ico', sizes=[(16, 16), (32, 32), (48, 48), (64, 64)])
    (web / 'icons').mkdir(exist_ok=True)
    for size in (192, 512):
        icon(size).save(web / 'icons' / f'Icon-{size}.png')
        icon(size).save(web / 'icons' / f'Icon-maskable-{size}.png')

    from shutil import copyfile
    (web / 'images').mkdir(exist_ok=True)
    copyfile(source, web / 'images/fam_logo.png')

    # The full-resolution master stays intact for old links, the Android
    # launcher and social artwork. Actual small UI marks use a compact,
    # transparent PNG, matching the dimensions needed on high-DPI screens.
    ui = image.copy()
    ui.thumbnail((UI_LOGO_EDGE, UI_LOGO_EDGE), Image.Resampling.LANCZOS)
    ui.save(web / UI_LOGO_PATH, optimize=True)
    if (web / UI_LOGO_PATH).stat().st_size > UI_LOGO_MAX_BYTES:
        raise ValueError('UI logo exceeds its transfer budget')

    # Preserve the smaller legacy brand asset used by existing references and schema.
    social = image.copy()
    legacy_path = web / 'images/fam_logo_social_v2.png'
    for edge in (600, 512, 400, 320, 256):
        social.thumbnail((edge, edge), Image.Resampling.LANCZOS)
        social.save(legacy_path, optimize=True)
        if legacy_path.stat().st_size <= SOCIAL_MAX_BYTES:
            break
    if legacy_path.stat().st_size > SOCIAL_MAX_BYTES:
        raise ValueError('Legacy social logo is too large')

    # Contain (never crop or stretch) the original FAM artwork. The logo
    # has large transparent regions and dark-green lettering; flattening
    # onto black makes the green mark nearly invisible in link previews.
    # Use an opaque warm-white background for every crawler and theme.
    artwork = image.copy()
    artwork.thumbnail((SOCIAL_WIDTH, SOCIAL_HEIGHT), Image.Resampling.LANCZOS)
    card = Image.new('RGBA', (SOCIAL_WIDTH, SOCIAL_HEIGHT), (250, 248, 242, 255))
    card.alpha_composite(artwork, ((SOCIAL_WIDTH - artwork.width) // 2,
                                  (SOCIAL_HEIGHT - artwork.height) // 2))
    card = card.convert('RGB')
    # Baseline JPEG, no source EXIF, and a hard byte budget for social crawlers.
    for quality in (92, 86, 80, 72, 64):
        output = io.BytesIO()
        card.save(output, format='JPEG', quality=quality, optimize=True, progressive=False)
        if output.tell() <= SOCIAL_MAX_BYTES:
            data = output.getvalue()
            (web / SOCIAL_PATH).write_bytes(data)
            # Existing shares may still point to v3 in a crawler cache. Keep
            # that URL working with the light image once its cache expires.
            (web / PREVIOUS_SOCIAL_PATH).write_bytes(data)
            break
    else:
        raise ValueError('Social card exceeds the crawler byte budget')

    index = web / 'index.html'
    html = index.read_text(encoding='utf-8')
    html = html.replace('href="favicon.png"', 'href="favicon.ico"').replace(
        'type="image/png" href="favicon.ico"', 'type="image/x-icon" href="favicon.ico"')
    html = re.sub(r'<title>.*?</title>', f'<title>{FALLBACK_TITLE}</title>', html, flags=re.S)
    html = re.sub(r'<meta\s+name="description"[^>]*>', '', html)
    metadata = f'''<meta name="description" content="{FALLBACK_DESCRIPTION}">
<meta name="robots" content="noindex, nofollow, noarchive, nosnippet">
<meta property="og:type" content="website">
<meta property="og:site_name" content="FAMEDIA">
<meta property="og:locale" content="id_ID">
<meta property="og:title" content="{FALLBACK_TITLE}">
<meta property="og:description" content="{FALLBACK_DESCRIPTION}">
<meta property="og:url" content="{ORIGIN}">
<meta property="og:image" content="{SOCIAL_URL}">
<meta property="og:image:type" content="image/jpeg">
<meta property="og:image:secure_url" content="{SOCIAL_URL}">
<meta property="og:image:width" content="{SOCIAL_WIDTH}">
<meta property="og:image:height" content="{SOCIAL_HEIGHT}">
<meta property="og:image:alt" content="{SOCIAL_ALT}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{FALLBACK_TITLE}">
<meta name="twitter:description" content="{FALLBACK_DESCRIPTION}">
<meta name="twitter:image" content="{SOCIAL_URL}">
<meta name="twitter:image:alt" content="{SOCIAL_ALT}">'''
    if html.count('</head>') != 1:
        raise ValueError('Expected generated web shell')
    index.write_text(html.replace('</head>', metadata + '\n</head>'), encoding='utf-8')

    manifest = web / 'manifest.json'
    data = json.loads(manifest.read_text(encoding='utf-8'))
    data.update(name='FAM FAALUJA', short_name='FAM FAALUJA')
    manifest.write_text(json.dumps(data), encoding='utf-8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--web', type=Path, default=Path('web'))
    parser.add_argument('--logo', type=Path, default=Path('assets/images/fam_logo.png'))
    args = parser.parse_args()
    install(args.web, args.logo)
