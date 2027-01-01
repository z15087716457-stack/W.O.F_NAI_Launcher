"""Export metadata-free README captures and 2000px contact sheets (Pillow)."""
from __future__ import annotations

import argparse
import io
import json
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / '.dart_tool/readme-shots/out'
DEST = ROOT / 'docs/images/readme'
PANELS = {'blocks-random', 'blocks-sequential', 'blocks-locked', 'translation', 'tag-expansion'}
ASCII_THEMES = {
    'pelagic': ('深海浮游', 'Pelagic'),
    'nimbus': ('暮光云海', 'Nimbus Dusk'),
    'cumulus': ('晴空云海', 'Cumulus Sky'),
    'aurora': ('极光雪原', 'Aurora Snowfield'),
    'strata': ('声纹潮汐', 'Acoustic Strata'),
}
SHADER_WORLDS = [
    ('tidalAtrium', '无垠泳池', 'Tidal Atrium'),
    ('hangingCity', '悬城 · 垂天', 'Hanging City'),
    ('districtZero', '零号街区', 'District Zero'),
    ('oneillColony', '奥尼尔殖民地', "O'Neill Colony"),
    ('whiteFoundry', '白色工业海', 'White Industrial Sea'),
    ('searail', '海上铁道 · 晴空线', 'Sea Rail'),
    ('lanterndrift', '浮灯古城', 'Lantern Drift'),
    ('brutalistDam', '砼巨坝', 'Brutalist Dam'),
    ('subterraneanCistern', '地下砼渊', 'Subterranean Cistern'),
    ('leviathanWall', '隐雾利维坦', 'Unseen Titan'),
    ('nuclearWinter', '核冬荒原', 'Nuclear Winter'),
    ('level0', '后室黄廊', 'Backrooms Lv.0'),
    ('tideBells', '千瀑水都', 'City of Cascades'),
    ('sleepingHarbor', '沉眠之城', 'The Sleeping City'),
    ('eighthAfternoon', '星期八的午后', 'The Eighth Afternoon'),
    ('afterTheEbb', '退潮之后', 'After the Ebb'),
    ('ringSea', '环海', 'Ring Sea'),
    ('northCoast', '北海环城', 'North Ring'),
    ('deepBlue', '深蓝工业区', 'Blue Works'),
    ('glassAge', '玻璃纪元', 'Glass Age'),
    ('seaWall', '海平面以下', 'Below Sea Level'),
    ('warmBed', '温床', 'Warm Bed'),
]
AGENT_CARDS = [
    'agent-card-diff', 'agent-card-position', 'agent-card-settings',
    'agent-card-gallery', 'agent-card-tags', 'agent-card-ask',
    'agent-card-gate', 'agent-card-images', 'agent-card-thinking',
    'agent-card-promptset',
]
TOTAL_LIMIT = 10_000_000


def trim(image: Image.Image, padding: int = 32) -> Image.Image:
    bg = Image.new('RGB', image.size, image.getpixel((0, 0)))
    diff = ImageChops.difference(image, bg).convert('L').point(lambda x: 255 if x > 16 else 0)
    box = diff.getbbox()
    if not box:
        raise ValueError('Capture is blank')
    l, t, r, b = box
    return image.crop((max(0, l-padding), max(0, t-padding), min(image.width, r+padding), min(image.height, b+padding)))


def content_frame(path: Path, image: Image.Image, padding: int) -> Image.Image:
    """Use render-object geometry, not white-pixel detection on a white panel."""
    frame = json.loads(path.with_suffix('.frame.json').read_text('utf-8'))['box']
    l, t, r, b = frame
    # crop intentionally permits padding outside the original edge.
    panel = image.crop((round(l), round(t), round(r), round(b)))
    result = Image.new('RGB', (panel.width + padding*2, panel.height + padding*2), '#f5f5f7')
    result.paste(panel, (padding, padding))
    return result


def encode(image: Image.Image, name: str, quality: int, agent_panel_width: int = 1600) -> bytes:
    card = name in AGENT_CARDS
    agent_panel = name.startswith('agent-') and not card
    is_hero = name in {'hero', 'hero-dark'}
    width = 2400 if is_hero or name == 'channel-themes' else 1920
    if card:
        width = 920
    elif agent_panel:
        width = agent_panel_width
    elif name.startswith('blocks-') and name not in {'blocks-library', 'blocks-dock'}:
        width = 1600
    limit = 200_000 if card else 700_000 if is_hero else 500_000 if name == 'channel-themes' else 400_000
    image = image.convert('RGB')
    while True:
        content_width = width - 48 if agent_panel else width
        resized = image.resize((content_width, round(image.height * content_width / image.width)), Image.Resampling.LANCZOS)
        if agent_panel:
            padded = Image.new('RGB', (width, resized.height + 48), '#f5f5f7')
            padded.paste(resized, (24, 24))
            resized = padded
        for q in range(quality, 45, -4):
            output = io.BytesIO()
            # Reconstruct pixels: remove all inherited metadata.
            clean = Image.frombytes('RGB', resized.size, resized.tobytes())
            clean.save(output, 'WEBP', quality=q, method=6)
            data = output.getvalue()
            if len(data) <= limit:
                return data
        if card or agent_panel or width == 1600 or is_hero or name == 'channel-themes':
            raise ValueError(f'{name}: cannot meet byte limit without sacrificing minimum resolution')
        width = max(1600, width - 160)


def font(size: int) -> ImageFont.ImageFont:
    for path in [ROOT / 'assets/fonts/HarmonyOS_Sans_SC_Regular.ttf', Path('C:/Windows/Fonts/msyh.ttc')]:
        if path.exists():
            return ImageFont.truetype(str(path), size)
    raise FileNotFoundError('A CJK-capable font is required for theme labels')


def collage(panels: list[tuple[str, Image.Image]], columns=3, width=768, ratio=.625, label=50, gap=16) -> Image.Image:
    h = round(width * ratio)
    result = Image.new('RGB', (columns*(width+gap)+gap, math.ceil(len(panels)/columns)*(h+label)+gap), '#edf0f5')
    draw = ImageDraw.Draw(result)
    for i, (name, original) in enumerate(panels):
        pic = original.copy()
        pic.thumbnail((width, h), Image.Resampling.LANCZOS)
        x = gap+(i % columns)*(width+gap)
        y = gap+(i // columns)*(h+label)
        result.paste(pic, (x+(width-pic.width)//2, y+(h-pic.height)//2))
        draw.text((x+8, y+h+8), name, fill='#202734', font=font(28 if label > 50 else 19))
    return result


def agent_contact() -> Image.Image:
    """Zh cards, full aspect ratios, in three compact masonry columns."""
    gap, width, label = 20, 640, 44
    columns: list[list[tuple[str, Image.Image]]] = [[], [], []]
    heights = [gap, gap, gap]
    for i, name in enumerate(AGENT_CARDS):
        with Image.open(DEST / 'zh' / f'{name}.webp') as source:
            image = source.convert('RGB')
        image = image.resize((width, round(image.height * width / image.width)), Image.Resampling.LANCZOS)
        column = i % 3
        columns[column].append((name, image))
        heights[column] += image.height + label + gap
    result = Image.new('RGB', (2000, max(heights)), '#edf0f5')
    draw = ImageDraw.Draw(result)
    for column, cards in enumerate(columns):
        x, y = gap + column * (width + gap), gap
        for name, image in cards:
            result.paste(image, (x, y))
            draw.text((x + 8, y + image.height + 8), name, fill='#202734', font=font(23))
            y += image.height + label + gap
    return result


def theme_detail(image: Image.Image) -> Image.Image:
    """Join both decoration wings; omit the uninformative middle of the art.

    Each wing retains the source image edge. A narrow gutter makes the
    editorial splice explicit; no decoration is painted or enhanced here.
    """
    wing = round(image.width * .30)
    result = Image.new('RGB', (wing*2+12, image.height), '#edf0f5')
    result.paste(image.crop((0, 0, wing, image.height)), (0, 0))
    result.paste(image.crop((image.width-wing, 0, image.width, image.height)), (wing+12, 0))
    return result


def channel_themes_collage(locale: str, folder: Path) -> Image.Image:
    """Show all GPU worlds in three balanced rows, then the ASCII themes."""
    zh = locale == 'zh'
    cols = 5
    gap = 18
    pad = 28
    cell_w = 440
    cell_h = 192  # Leave room for the longest localized label.
    label_h = 38
    header_h = 46
    sec_gap = 20
    total_w = pad * 2 + cols * cell_w + (cols - 1) * gap
    row_h = cell_h + label_h
    total_h = (
        pad
        + header_h + 3 * row_h + 2 * gap
        + sec_gap
        + header_h + 1 * row_h
        + pad
    )
    canvas = Image.new('RGB', (total_w, total_h), '#0f1117')
    draw = ImageDraw.Draw(canvas)
    title_font = font(26)
    sub_font = font(18)
    label_font = font(20)

    def fit_cover(img: Image.Image, tw: int, th: int) -> Image.Image:
        src_ratio = img.width / img.height
        dst_ratio = tw / th
        if src_ratio > dst_ratio:
            nh = img.height
            nw = round(nh * dst_ratio)
            x0 = (img.width - nw) // 2
            cropped = img.crop((x0, 0, x0 + nw, nh))
        else:
            nw = img.width
            nh = round(nw / dst_ratio)
            y0 = (img.height - nh) // 2
            cropped = img.crop((0, y0, nw, y0 + nh))
        return cropped.resize((tw, th), Image.Resampling.LANCZOS)

    def paste_card(x: int, y: int, pic: Image.Image, text: str, width: int = cell_w) -> None:
        card = fit_cover(pic, width, cell_h)
        mask = Image.new('L', (width, cell_h), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, width - 1, cell_h - 1), radius=12, fill=255)
        canvas.paste(card, (x, y), mask)
        draw.rounded_rectangle((x, y, x + width - 1, y + cell_h - 1), radius=12, outline='#2a2f3d', width=1)
        draw.text((x + 6, y + cell_h + 8), text, fill='#e6e9f2', font=label_font)

    y = pad
    draw.text(
        (pad, y + 6),
        f'GPU 实时背景世界（{len(SHADER_WORLDS)} 景）' if zh else f'GPU Real-time Worlds ({len(SHADER_WORLDS)})',
        fill='#ffffff',
        font=title_font,
    )
    draw.text(
        (pad + (410 if zh else 455), y + 12),
        '支持鼠标视差、默认随机切换与侧栏通透' if zh else 'Mouse parallax, startup shuffle & frosted sidebars',
        fill='#8b93a7',
        font=sub_font,
    )
    y += header_h

    thumb_dir = ROOT / 'assets/channel_thumbs'
    for row in range(3):
        start = row * len(SHADER_WORLDS) // 3
        end = (row + 1) * len(SHADER_WORLDS) // 3
        worlds = SHADER_WORLDS[start:end]
        stride = (total_w - 2 * pad + gap) / len(worlds)
        for col, (stem, zh_name, en_name) in enumerate(worlds):
            with Image.open(thumb_dir / f'{stem}.webp') as src:
                pic = src.convert('RGB')
            cx = pad + round(col * stride)
            cy = y + row * (row_h + gap)
            width = round((col + 1) * stride) - round(col * stride) - gap
            paste_card(cx, cy, pic, zh_name if zh else en_name, width)

    y += 3 * row_h + 2 * gap + sec_gap
    draw.text(
        (pad, y + 6),
        '字符艺术动态主题（5 景）' if zh else 'ASCII & Glyph Art Themes (5)',
        fill='#ffffff',
        font=title_font,
    )
    draw.text(
        (pad + (330 if zh else 400), y + 12),
        '矢量烘焙符号图集，生成期间持续流动' if zh else 'Vector-baked glyph atlas, continuously animated',
        fill='#8b93a7',
        font=sub_font,
    )
    y += header_h

    for idx, (stem, labels) in enumerate(ASCII_THEMES.items()):
        path = folder / f'theme-{stem}.png'
        with Image.open(path) as src:
            pic = content_frame(path, src.convert('RGB'), 0)
        cx = pad + idx * (cell_w + gap)
        paste_card(cx, y, pic, labels[0 if zh else 1])

    return canvas


def collect(locale: str) -> list[tuple[str, Image.Image]]:
    folder = SOURCE / locale
    if not folder.exists():
        raise FileNotFoundError(f'Capture folder missing: {folder}')
    outputs = []
    for path in sorted(folder.glob('*.png')):
        if path.stem.startswith('theme-'):
            continue  # Consumed in channel_themes_collage below.
        with Image.open(path) as source:
            image = source.convert('RGB')
        if path.stem in AGENT_CARDS:
            panel = content_frame(path, image, 0)
            if panel.width != 920:
                raise ValueError(f'{locale}/{path.stem}: expected 460 logical px at 2x')
            # Preserve exact width/side margins and add only vertical breathing
            # room, without leaking any part of the preceding user message.
            image = Image.new('RGB', (920, panel.height + 72), '#ffffff')
            image.paste(panel, (0, 36))
        elif path.stem == 'blocks-rules' or path.stem.startswith('agent-'):
            image = content_frame(path, image, 32 if path.stem == 'blocks-rules' else 0)
        elif path.stem in PANELS:
            image = trim(image)
        outputs.append((path.stem, image))
    outputs.append(('channel-themes', channel_themes_collage(locale, folder)))
    if len(outputs) != 35 + len(AGENT_CARDS):
        raise ValueError(f'{locale}: expected {35 + len(AGENT_CARDS)} scenes, got {len(outputs)}')
    return outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--contact-dir', type=Path, default=ROOT / '.dart_tool/readme-shots')
    parser.add_argument('--scene', action='append', choices=[*AGENT_CARDS, 'channel-themes'],
                        help='Export only this scene (repeatable); preserve other WebPs and refresh contact sheets')
    args = parser.parse_args()
    args.contact_dir.mkdir(parents=True, exist_ok=True)
    existing = DEST / 'manifest.json'
    manifest = {
        (e['locale'], e['name']): e
        for e in (json.loads(existing.read_text('utf-8')) if existing.exists() else [])
        if (DEST / e['locale'] / f"{e['name']}.webp").exists()
    }
    captures = {locale: collect(locale) for locale in ['zh', 'en']}
    # Keep existing resolution unless the new card set exceeds the total cap.
    attempts = [(82, 1600)] + [(q, 1200) for q in [82, 78, 74, 70, 66, 62, 58]]
    for quality, agent_panel_width in attempts:
        encoded = {(locale, name): encode(image, name, quality, agent_panel_width)
                   for locale, scenes in captures.items() for name, image in scenes
                   if not args.scene or name in args.scene}
        # Count preserved files too: exporting never silently deletes old images.
        untouched = sum(p.stat().st_size for p in DEST.rglob('*') if p.is_file() and p != existing and (p.parent.name, p.stem) not in encoded)
        # Leave room for the JSON manifest itself.
        if sum(map(len, encoded.values())) + untouched <= TOTAL_LIMIT - 32_000:
            break
    else:
        raise ValueError('Cannot meet combined 10 MB budget')
    for locale, scenes in captures.items():
        for name, _ in scenes:
            if (locale, name) not in encoded:
                continue
            output = DEST / locale / f'{name}.webp'
            output.parent.mkdir(parents=True, exist_ok=True)
            data = encoded[locale, name]
            output.write_bytes(data)
            with Image.open(output) as check:
                if any(k in check.info for k in ('exif', 'icc_profile', 'xmp', 'comment')):
                    raise ValueError(f'Unexpected metadata: {output}')
                w, h = check.size
            manifest[locale, name] = dict(name=name, locale=locale, w=w, h=h, bytes=len(data))
            print(f'{locale}/{name}: {w}x{h}, {len(data)/1024:.1f} KiB')
        overview = collage([(name, Image.open(DEST/locale/f'{name}.webp').convert('RGB')) for name, _ in scenes], columns=4, width=480)
        assert overview.width == 2000
        overview.save(args.contact_dir/f'contact-{locale}.jpg', quality=90)
    agent_contact().save(args.contact_dir / 'contact-agent-cards.jpg', quality=90)
    existing.write_text(json.dumps(sorted(manifest.values(), key=lambda e: (e['locale'], e['name'])), ensure_ascii=False, indent=2)+'\n', 'utf-8')
    total = sum(p.stat().st_size for p in DEST.rglob('*') if p.is_file())
    if total > TOTAL_LIMIT:
        raise ValueError(f'Combined output too large: {total} bytes')
    print(f'TOTAL: {total:,} bytes; quality ceiling {quality}; Agent panels {agent_panel_width}px; metadata/size checks passed')


if __name__ == '__main__':
    main()
