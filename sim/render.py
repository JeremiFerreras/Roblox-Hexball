"""Draws the simulator's GUI snapshots with Pillow: an approximation of how Roblox composes the
same rectangles, colours, gradients, corners, strokes, clipping and text. Fonts differ."""
import math
import pathlib
import re
import shutil
import subprocess

try:
    from PIL import Image, ImageChops, ImageDraw, ImageFont
except ImportError:  # pragma: no cover - the checks still run without pictures
    Image = None

# Gotham is not redistributable; Montserrat is the closest free face.
FONT_CANDIDATES = {
    "black": ["Montserrat-Black.ttf", "Montserrat-ExtraBold.ttf", "DejaVuSans-Bold.ttf", "LiberationSans-Bold.ttf"],
    "bold": ["Montserrat-Bold.ttf", "DejaVuSans-Bold.ttf", "LiberationSans-Bold.ttf"],
    "medium": ["Montserrat-Medium.ttf", "DejaVuSans.ttf", "LiberationSans-Regular.ttf"],
    "regular": ["Montserrat-Regular.ttf", "DejaVuSans.ttf", "LiberationSans-Regular.ttf"],
    "code": ["DejaVuSansMono.ttf", "LiberationMono-Regular.ttf"],
}
FONT_KIND = {"GothamBlack": "black", "GothamBold": "bold", "GothamMedium": "medium", "Gotham": "regular",
             "Code": "code"}
SUPER = 3


class Fonts:
    def __init__(self):
        self.files = {}
        for root in ("/usr/share/fonts", "/usr/local/share/fonts", str(pathlib.Path.home() / ".fonts")):
            for path in pathlib.Path(root).rglob("*.[ot]tf"):
                self.files.setdefault(path.name, str(path))
        self.cache = {}
        self.paths = {}
        for kind, names in FONT_CANDIDATES.items():
            self.paths[kind] = next((self.files[name] for name in names if name in self.files), None)

    def get(self, font, size):
        kind = FONT_KIND.get(font, "regular")
        size = max(1, int(round(size)))
        key = (kind, size)
        if key not in self.cache:
            path = self.paths.get(kind)
            self.cache[key] = ImageFont.truetype(path, size) if path else ImageFont.load_default(size)
        return self.cache[key]


def rgba(color, transparency=0.0):
    return (color[0], color[1], color[2], max(0, min(255, int(round(255 * (1 - transparency))))))


def sample(keys, t):
    for index in range(1, len(keys)):
        if t <= keys[index][0]:
            a, b = keys[index - 1], keys[index]
            span = b[0] - a[0]
            f = 0 if span <= 0 else (t - a[0]) / span
            return [a[i] + (b[i] - a[i]) * f for i in range(1, len(a))]
    return keys[-1][1:]


class Painter:
    def __init__(self, fonts):
        self.fonts = fonts
        self.shapes = {}

    # Shapes ---------------------------------------------------------------
    def mask(self, w, h, radius, fx, fy):
        """Anti-aliased rounded rectangle of fractional size at a fractional offset."""
        key = (round(w, 1), round(h, 1), round(radius, 1), round(fx, 1), round(fy, 1))
        found = self.shapes.get(key)
        if found is None:
            W, H = max(1, int(math.ceil(w + fx))), max(1, int(math.ceil(h + fy)))
            big = Image.new("L", (W * SUPER, H * SUPER), 0)
            box = [fx * SUPER, fy * SUPER, max(fx * SUPER, (fx + w) * SUPER - 1), max(fy * SUPER, (fy + h) * SUPER - 1)]
            draw = ImageDraw.Draw(big)
            if radius > 0.4:
                draw.rounded_rectangle(box, radius=min(radius, w / 2, h / 2) * SUPER, fill=255)
            else:
                draw.rectangle(box, fill=255)
            found = big.resize((W, H), Image.Resampling.BOX)
            if len(self.shapes) > 4000:
                self.shapes.clear()
            self.shapes[key] = found
        return found

    def blit(self, canvas, tile, x, y):
        """alpha_composite that tolerates tiles partly outside the canvas."""
        left, top = max(0, -x), max(0, -y)
        right, bottom = min(tile.width, canvas.width - x), min(tile.height, canvas.height - y)
        if right <= left or bottom <= top:
            return
        canvas.alpha_composite(tile, (x + left, y + top), (left, top, right, bottom))

    def fill(self, canvas, node, rect):
        x, y, w, h = rect
        if w <= 0 or h <= 0:
            return
        ix, iy = math.floor(x), math.floor(y)
        if ix > canvas.width or iy > canvas.height or x + w < 0 or y + h < 0:
            return
        if w > canvas.width * 3 or h > canvas.height * 3:
            # A frame much larger than the picture (the lobby floor is the whole room): keep the part that can be
            # seen, with a margin, instead of cutting it from its top-left corner.
            left, top = max(x, -8), max(y, -8)
            right, bottom = min(x + w, canvas.width + 8), min(y + h, canvas.height + 8)
            if right <= left or bottom <= top:
                return
            x, y, w, h = left, top, right - left, bottom - top
            ix, iy = math.floor(x), math.floor(y)
        mask = self.mask(w, h, node.get("corner", 0), x - ix, y - iy)
        alpha = 1 - node.get("bgt", 0)
        gradient = node.get("gradient")
        if gradient:
            tile, strength = self.gradient(node["bg"], gradient, mask.size)
            shade = ImageChops.multiply(mask, strength) if strength else mask
            tile.putalpha(shade.point(lambda v: int(v * alpha)))
        else:
            tile = Image.new("RGBA", mask.size, rgba(node["bg"]))
            tile.putalpha(mask if alpha >= 1 else mask.point(lambda v: int(v * alpha)))
        self.blit(canvas, tile, ix, iy)

    def gradient(self, base, gradient, size):
        steps = 128
        strip = Image.new("RGB", (steps, 1))
        alpha = Image.new("L", (steps, 1))
        for i in range(steps):
            t = i / (steps - 1)
            c = sample(gradient["colors"], t)
            strip.putpixel((i, 0), tuple(int(base[k] * c[k] / 255) for k in range(3)))
            alpha.putpixel((i, 0), int(255 * (1 - sample(gradient["alphas"], t)[0])))
        angle = gradient.get("rot", 0) % 360
        w, h = size
        radians = math.radians(angle)
        span = max(1, int(math.ceil(abs(w * math.cos(radians)) + abs(h * math.sin(radians)))))
        side = int(math.ceil(math.hypot(w, h))) + 2

        def spread(image, mode):
            line = image.resize((span, 1), Image.Resampling.BILINEAR)
            wide = Image.new(mode, (side, side), line.getpixel((0, 0)))
            offset = (side - span) // 2
            wide.paste(line.resize((span, side)), (offset, 0))
            wide.paste(Image.new(mode, (side - offset - span, side), line.getpixel((span - 1, 0))), (offset + span, 0))
            if angle:
                wide = wide.rotate(-angle, resample=Image.Resampling.BILINEAR)
            left, top = (side - w) // 2, (side - h) // 2
            return wide.crop((left, top, left + w, top + h))

        tile = spread(strip, "RGB").convert("RGBA")
        opaque = all(key[1] == 0 for key in gradient["alphas"])
        return tile, None if opaque else spread(alpha, "L")

    def border(self, canvas, node, rect):
        stroke = node["stroke"]
        x, y, w, h = rect
        t = stroke["w"]
        ox, oy, ow, oh = x - t, y - t, w + 2 * t, h + 2 * t
        if ow <= 0 or oh <= 0 or ox > canvas.width or oy > canvas.height or ox + ow < 0 or oy + oh < 0:
            return
        ow, oh = min(ow, canvas.width * 3), min(oh, canvas.height * 3)
        ix, iy = math.floor(ox), math.floor(oy)
        radius = node.get("corner", 0)
        outer = self.mask(ow, oh, radius + t if radius > 0.4 else t * 0.5, ox - ix, oy - iy)
        inner = Image.new("L", outer.size, 0)
        if w > 0 and h > 0:
            jx, jy = math.floor(x), math.floor(y)
            hole = self.mask(min(w, canvas.width * 3), min(h, canvas.height * 3), radius, x - jx, y - jy)
            inner.paste(hole, (jx - ix, jy - iy))
        ring = ImageChops.subtract(outer, inner)
        alpha = 1 - stroke["t"]
        tile = Image.new("RGBA", ring.size, rgba(stroke["color"]))
        tile.putalpha(ring.point(lambda v: int(v * alpha)))
        self.blit(canvas, tile, ix, iy)

    def picture(self, canvas, node, rect):
        """Roblox assets and avatar thumbnails are not available: a faint head-and-shoulders stands in."""
        x, y, w, h = rect
        if w < 4 or h < 4 or w > canvas.width * 2 or h > canvas.height * 2:
            return
        W, H = int(math.ceil(w)), int(math.ceil(h))
        tile = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        draw = ImageDraw.Draw(tile)
        draw.ellipse([w * 0.3, h * 0.14, w * 0.7, h * 0.54], fill=(255, 255, 255, 70))
        draw.pieslice([w * 0.14, h * 0.58, w * 0.86, h * 1.3], 180, 360, fill=(255, 255, 255, 70))
        self.blit(canvas, tile, math.floor(x), math.floor(y))

    # Text -------------------------------------------------------------------
    def runs(self, node):
        text = node["text"]
        base = (node["tc"], None)
        if not node.get("rich"):
            return [(text,) + base]
        out, stack = [], [base]
        for piece in re.split(r"(<[^>]*>)", text):
            if piece.startswith("<"):
                if piece.startswith("<font"):
                    color, size = stack[-1]
                    found = re.search(r'color="#([0-9a-fA-F]{6})"', piece)
                    if found:
                        color = [int(found.group(1)[i:i + 2], 16) for i in (0, 2, 4)]
                    found = re.search(r'size="(\d+)"', piece)
                    if found:
                        size = int(found.group(1))
                    stack.append((color, size))
                elif piece.startswith("</font") and len(stack) > 1:
                    stack.pop()
                elif piece.startswith("<br"):
                    out.append(("\n",) + stack[-1])
            elif piece:
                piece = piece.replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")
                out.append((piece,) + stack[-1])
        return out

    def layout(self, node, size, width, wrap):
        """Lines of (text, color, font) runs at a TextSize, with their widths."""
        lines = [[]]
        widths = [0.0]
        for text, color, own in self.runs(node):
            font = self.fonts.get(node["font"], (own * node.get("k", 1) if own else size) * 0.86)
            for part in re.split(r"(\n| )", text):
                if part == "":
                    continue
                if part == "\n":
                    lines.append([])
                    widths.append(0.0)
                    continue
                length = font.getlength(part)
                if wrap and part != " " and lines[-1] and widths[-1] + length > width + 0.5:
                    lines.append([])
                    widths.append(0.0)
                if part == " " and not lines[-1]:
                    continue
                lines[-1].append((part, color, font))
                widths[-1] += length
        return lines, widths

    def text(self, canvas, node, rect):
        x, y, w, h = rect
        pad = node.get("pad", [0, 0, 0, 0])
        x, y, w, h = x + pad[0], y + pad[1], w - pad[0] - pad[2], h - pad[1] - pad[3]
        if w <= 0 or h <= 0:
            return
        size = node["ts"]
        wrap = node.get("wrap", False)
        if node.get("scaled"):
            low, high = 1, int(min(100, h)) or 1
            while low < high:
                middle = (low + high + 1) // 2
                lines, widths = self.layout(node, middle, w, wrap)
                fits = max(widths) <= w + 0.5 and len(lines) * middle <= h + 0.5
                # A word is never broken: shrinking is preferred over splitting.
                low, high = (middle, high) if fits else (low, middle - 1)
            size = low
            size = max(node.get("tmin", 1), min(node.get("tmax", 100), size))
        lines, widths = self.layout(node, size, w, wrap)
        line_height = size
        total = line_height * len(lines)
        top = y if node.get("ya") == "Top" else y + h - total if node.get("ya") == "Bottom" else y + (h - total) / 2
        margin = int(size) + 8
        box_w = int(math.ceil(max(w, max(widths)))) + 2 * margin
        box_h = int(math.ceil(max(h, total))) + 2 * margin
        if box_w > canvas.width * 3 or box_h > canvas.height * 3:
            return
        ox, oy = math.floor(x - margin), math.floor(min(top, y) - margin)
        if ox > canvas.width or oy > canvas.height or ox + box_w < 0 or oy + box_h < 0:
            return
        tile = Image.new("RGBA", (box_w, box_h), (0, 0, 0, 0))
        draw = ImageDraw.Draw(tile)
        outline, outline_color = 0, None
        stroke = node.get("stroke")
        if stroke and stroke.get("text"):
            outline, outline_color = max(1, int(round(stroke["w"]))), rgba(stroke["color"], stroke["t"])
        elif "stroke_text" in node:
            outline, outline_color = 1, rgba(node["stroke_text"], node["stroke_text_t"])
        for row, line in enumerate(lines):
            if node.get("xa") == "Left":
                cx = x
            elif node.get("xa") == "Right":
                cx = x + w - widths[row]
            else:
                cx = x + (w - widths[row]) / 2
            baseline = top + row * line_height + line_height * 0.79
            for part, color, font in line:
                draw.text((cx - ox, baseline - oy), part, font=font, anchor="ls", fill=rgba(color, node.get("tt", 0)),
                          stroke_width=outline, stroke_fill=outline_color)
                cx += font.getlength(part)
        self.blit(canvas, tile, ox, oy)

    # Tree -------------------------------------------------------------------
    def node(self, canvas, node, clip=None):
        x, y, w, h = node["r"]
        rect = (x, y, w, h)
        rotation = node.get("rot", 0) % 360
        group = node.get("group", 0)
        if rotation:
            self.rotated(canvas, node, rect, rotation)
            return
        if group > 0:
            if group >= 1:
                return
            layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
            self.plain(layer, node, rect)
            layer.putalpha(layer.getchannel("A").point(lambda v: int(v * (1 - group))))
            canvas.alpha_composite(layer)
            return
        self.plain(canvas, node, rect)

    def plain(self, canvas, node, rect):
        if "bg" in node and node.get("bgt", 0) < 1:
            self.fill(canvas, node, rect)
        stroke = node.get("stroke")
        if stroke and not stroke.get("text"):
            self.border(canvas, node, rect)
        if "image" in node:
            self.picture(canvas, node, rect)
        if "text" in node:
            self.text(canvas, node, rect)
        children = node.get("children")
        if not children:
            return
        if not node.get("clip"):
            for child in children:
                self.node(canvas, child)
            return
        x, y, w, h = rect
        left, top = max(0, math.floor(x)), max(0, math.floor(y))
        right, bottom = min(canvas.width, math.ceil(x + w)), min(canvas.height, math.ceil(y + h))
        if right <= left or bottom <= top:
            return
        # Children are drawn in the clip window's own coordinates.
        window = canvas.crop((left, top, right, bottom))
        for child in children:
            self.node(window, shifted(child, -left, -top))
        radius = node.get("corner", 0)
        if radius > 0.4:
            mask = Image.new("L", window.size, 0)
            shape = self.mask(w, h, radius, x - math.floor(x), y - math.floor(y))
            mask.paste(shape, (math.floor(x) - left, math.floor(y) - top))
            original = canvas.crop((left, top, right, bottom))
            window = Image.composite(window, original, mask)
        canvas.paste(window, (left, top))

    def rotated(self, canvas, node, rect, rotation):
        x, y, w, h = rect
        cx, cy = x + w / 2, y + h / 2
        if node.get("children"):
            side = int(math.ceil(math.hypot(w, h))) * 2 + 4
        else:
            side = int(math.ceil(math.hypot(w, h))) + 2 * int(node.get("stroke", {}).get("w", 0)) + 6
        side = min(side, 2 * max(canvas.width, canvas.height))
        layer = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        left, top = math.floor(cx - side / 2), math.floor(cy - side / 2)
        copy = shifted(node, -left, -top)
        copy.pop("rot", None)
        self.node(layer, copy)
        layer = layer.rotate(-rotation, resample=Image.Resampling.BICUBIC, center=(cx - left, cy - top))
        self.blit(canvas, layer, left, top)

    def draw(self, frame):
        canvas = Image.new("RGBA", (int(frame["w"]), int(frame["h"])), (20, 24, 28, 255))
        for screen in frame["screens"]:
            for child in screen["children"]:
                self.node(canvas, child)
        return canvas.convert("RGB")


def shifted(node, dx, dy):
    copy = dict(node)
    x, y, w, h = node["r"]
    copy["r"] = [x + dx, y + dy, w, h]
    if node.get("children"):
        copy["children"] = [shifted(child, dx, dy) for child in node["children"]]
    return copy


SHEET_COLUMNS, SHEET_WIDTH, SHEET_MAX = 4, 320, 60


class Video:
    def __init__(self, painter, path, fps):
        self.painter, self.path, self.fps = painter, path, fps
        self.process = None
        self.size = None
        # One small picture per second of video, for the contact sheet.
        self.count = 0
        self.stills = []
        self.sheet = None

    def add(self, frame):
        image = self.painter.draw(frame)
        every = max(1, int(round(self.fps)))
        if self.count % every == 0 and len(self.stills) < SHEET_MAX:
            still = image.copy()
            still.thumbnail((SHEET_WIDTH, SHEET_WIDTH))
            self.stills.append((self.count / self.fps, still))
        self.count += 1
        if self.process is None:
            self.size = (image.width // 2 * 2, image.height // 2 * 2)
            self.process = subprocess.Popen(
                ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                 "-s", "%dx%d" % self.size, "-r", "%g" % self.fps, "-i", "-", "-c:v", "libx264", "-pix_fmt",
                 "yuv420p", "-crf", "24", str(self.path)], stdin=subprocess.PIPE)
        self.process.stdin.write(image.crop((0, 0) + self.size).tobytes())

    def close(self):
        if not self.process:
            return None
        self.process.stdin.close()
        self._write_sheet()
        return self.path.name if self.process.wait() == 0 else None


    def _write_sheet(self):
        """A grid of stills with their time: finds the moment of a problem without playing the video."""
        if not self.stills:
            return
        width = max(still.width for _, still in self.stills)
        height = max(still.height for _, still in self.stills)
        rows = (len(self.stills) + SHEET_COLUMNS - 1) // SHEET_COLUMNS
        sheet = Image.new("RGB", (SHEET_COLUMNS * width, rows * (height + 20)), (24, 24, 24))
        draw = ImageDraw.Draw(sheet)
        font = self.painter.fonts.get("Gotham", 14)
        for index, (seconds, still) in enumerate(self.stills):
            x, y = (index % SHEET_COLUMNS) * width, (index // SHEET_COLUMNS) * (height + 20)
            draw.text((x + 6, y + 2), "%.1f s" % seconds, font=font, fill=(255, 255, 255))
            sheet.paste(still, (x, y + 20))
        path = self.path.with_name(self.path.stem + "-hoja.png")
        sheet.save(path)
        self.sheet = path.name


class NoVideo:
    sheet = None

    def add(self, frame):
        pass

    def close(self):
        return None


class Media:
    def __init__(self, out):
        self.out = pathlib.Path(out)
        self.painter = Painter(Fonts()) if Image else None

    def font_name(self):
        if not self.painter:
            return "Pillow not installed: no pictures"
        return pathlib.Path(self.painter.fonts.paths.get("bold") or "default").name

    def shot(self, data):
        if not self.painter:
            return data["name"] + " (sin Pillow)"
        path = self.out / (data["name"] + ".png")
        self.painter.draw(data["frame"]).save(path)
        return path.name

    def video(self, name, fps):
        if not self.painter or not shutil.which("ffmpeg"):
            return NoVideo()
        return Video(self.painter, self.out / (name + ".mp4"), fps)

    def plot(self, scenario, data):
        name = "%s-%s.png" % (scenario, data["name"])
        if not self.painter or not data["rows"]:
            return name + " (sin datos)"
        rows, labels = data["rows"], data["labels"]
        w, h, pad = 900, 420, 55
        image = Image.new("RGB", (w, h), (255, 255, 255))
        draw = ImageDraw.Draw(image)
        font = self.painter.fonts.get("Gotham", 14)
        xs = [row[0] for row in rows]
        x0, x1 = min(xs), max(max(xs), min(xs) + 1e-6)
        top = max(max(row[1:]) for row in rows) * 1.1 or 1

        def point(x, y):
            return (pad + (x - x0) / (x1 - x0) * (w - 2 * pad), h - pad - y / top * (h - 2 * pad))

        for i in range(6):
            y = top * i / 5
            draw.line([point(x0, y), point(x1, y)], fill=(225, 225, 225))
            draw.text((8, point(x0, y)[1] - 8), "%.2f" % y, font=font, fill=(60, 60, 60))
            x = x0 + (x1 - x0) * i / 5
            draw.text((point(x, 0)[0] - 12, h - pad + 8), "%.1f" % x, font=font, fill=(60, 60, 60))
        colors = [(33, 102, 172), (178, 24, 43), (27, 120, 55)]
        for series in range(1, len(labels)):
            color = colors[(series - 1) % len(colors)]
            draw.line([point(row[0], row[series]) for row in rows], fill=color, width=2)
            draw.text((pad + 140 * (series - 1), 12), "● " + labels[series] + " (unidades/tick)", font=font, fill=color)
        draw.text((w / 2 - 30, h - 24), labels[0], font=font, fill=(60, 60, 60))
        image.save(self.out / name)
        return name
