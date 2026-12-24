"""Rebuild ReaderIcons with fonttools==4.63.0 and @napi-rs/canvas@0.1.100.

Run python3 tool/icon_font/build.py. Node resolves @napi-rs/canvas locally
or through NODE_PATH. Only maintainers changing these glyphs need either tool.
"""
import json
import re
import subprocess
from math import radians
from pathlib import Path
from xml.etree.ElementTree import Element, fromstring

from fontTools.fontBuilder import FontBuilder
from fontTools.misc.arrayTools import pointInRect
from fontTools.misc.transform import Identity, Transform
from fontTools.pens.areaPen import AreaPen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.pointInsidePen import PointInsidePen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.svgLib.path.shapes import PathBuilder

SOURCE = Path(__file__).resolve().parent
ROOT = SOURCE.parents[1]
FAMILY = "ReaderIcons"
EM = 960
# Match the 24 × 24 design square exactly to one Flutter Icon, independent of size.
TO_FONT = Transform(EM / 24, 0, 0, -EM / 24, 0, EM)


def parse_transform(value):
    transform = Identity
    for operation, arguments in re.findall(r"(\w+)\(([^)]*)\)", value):
        numbers = [float(number) for number in re.split(r"[\s,]+", arguments.strip())]
        if operation == "translate" and len(numbers) in (1, 2):
            transform = transform.translate(*numbers)
        elif operation == "scale" and len(numbers) in (1, 2):
            transform = transform.scale(*numbers)
        elif operation == "rotate" and len(numbers) in (1, 3):
            angle, *origin = numbers
            x, y = origin or (0, 0)
            transform = transform.translate(x, y).rotate(radians(angle)).translate(-x, -y)
        elif operation == "matrix" and len(numbers) == 6:
            transform = transform.transform(numbers)
        else:
            raise ValueError(f"Unsupported SVG transform: {operation}({arguments})")
    return transform


def flatten_svg(drawing):
    defaults = {
        "fill": "none",
        "stroke": "currentColor",
        "fill-rule": "nonzero",
        "stroke-width": drawing["strokeWidth"],
        "stroke-linecap": "round",
        "stroke-linejoin": "round",
        "stroke-dasharray": "none",
    }

    def visit(node, style, transform):
        style = {name: node.get(name, value) for name, value in style.items()}
        transform = transform.transform(parse_transform(node.get("transform", "")))
        if node.tag in {"svg", "g"}:
            for child in node:
                yield from visit(child, style, transform)
            return
        if any(style[name] not in {"none", "currentColor"} for name in ("fill", "stroke")):
            raise ValueError("ReaderIcons glyphs must use a single foreground color")
        geometry = Element(node.tag, {
            key: value for key, value in node.attrib.items() if key != "transform"
        })
        builder = PathBuilder()
        if not builder.add_path_from_element(geometry):
            raise ValueError(f"Unsupported SVG shape: {node.tag}")
        (path,) = builder.paths
        if node.tag in {"circle", "ellipse"}:
            path += " Z"
        yield {"path": path, "style": style, "transform": transform}

    return list(visit(fromstring(f'<svg>{drawing["svg"]}</svg>'), defaults, Identity))


def load_glyphs():
    catalogue = (ROOT / "lib/shared/widgets/app_icons.dart").read_text()
    declared = re.findall(
        r"static const IconData (\w+)\s*=\s*IconData\(\s*(0x[0-9a-fA-F]+)",
        catalogue,
    )
    codepoints = {int(code, 16): name for name, code in declared}
    if not codepoints or len(codepoints) != len(declared):
        raise ValueError("AppIcons must declare unique code points")

    drawings = {}
    for source in (SOURCE / "library.json", SOURCE / "actions.json", SOURCE / "devices.json"):
        group = json.loads(source.read_text())
        if drawings.keys() & group.keys():
            raise ValueError(f"Duplicate glyph names in {source.name}")
        drawings.update(group)
    mismatch = set(drawings).symmetric_difference(codepoints.values())
    if mismatch:
        raise ValueError(f"Paths and AppIcons declarations differ: {sorted(mismatch)}")

    result = subprocess.run(
        ["node", str(SOURCE / "outline.cjs")],
        input=json.dumps({name: flatten_svg(drawing) for name, drawing in drawings.items()}),
        text=True,
        stdout=subprocess.PIPE,
        check=True,
    )
    return codepoints, json.loads(result.stdout)


def make_glyph(outline):
    # Skia exports disjoint even-odd contours. TrueType uses clockwise outer
    # contours and counterclockwise holes in its y-up coordinate system.
    contours = []
    for subpath in re.findall(r"M[^M]+", outline):
        contour = RecordingPen()
        parse_path(subpath, TransformPen(contour, TO_FONT))
        bounds = BoundsPen(None)
        contour.replay(bounds)
        contours.append((contour, bounds.bounds))

    glyph = TTGlyphPen(None)
    quadratics = Cu2QuPen(glyph, max_err=0.5)
    for contour, bounds in contours:
        start = contour.value[0][1][0]
        nesting = 0
        for other, outer_bounds in contours:
            # A disjoint sibling may share the test point's y coordinate; it
            # cannot enclose this contour unless it also encloses its bounds.
            if (other is not contour and pointInRect(bounds[:2], outer_bounds)
                    and pointInRect(bounds[2:], outer_bounds)):
                inside = PointInsidePen(None, start, evenOdd=True)
                other.replay(inside)
                nesting += inside.getResult()
        area = AreaPen()
        contour.replay(area)
        clockwise = area.value < 0
        contour.replay(quadratics if clockwise == (nesting % 2 == 0)
                       else ReverseContourPen(quadratics))
    return glyph.glyph()


def build_font():
    codepoints, outlines = load_glyphs()
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    glyphs.update({name: make_glyph(path) for name, path in outlines.items()})

    font = FontBuilder(EM)
    font.setupGlyphOrder([".notdef"] + [codepoints[c] for c in sorted(codepoints)])
    font.setupCharacterMap(codepoints)
    font.setupGlyf(glyphs)
    font.setupHorizontalMetrics({
        name: (EM, getattr(glyph, "xMin", 0)) for name, glyph in glyphs.items()
    })
    font.setupHorizontalHeader(ascent=EM, descent=0, lineGap=0)
    font.setupNameTable({
        "familyName": FAMILY, "styleName": "Regular", "fullName": FAMILY,
        "psName": FAMILY, "uniqueFontIdentifier": f"{FAMILY} Regular 1.0",
        "version": "Version 1.0",
    })
    font.setupOS2(sTypoAscender=EM, sTypoDescender=0, sTypoLineGap=0,
                  usWinAscent=EM, usWinDescent=0, fsType=0)
    font.setupPost()
    # Use a fixed OpenType timestamp so unchanged drawings produce identical bytes.
    font.font["head"].created = font.font["head"].modified = 2082844800
    output = ROOT / "assets/icon/reader_icons.ttf"
    font.save(output)
    print(f"{len(codepoints)} glyphs, {output.stat().st_size} bytes: {output}")


if __name__ == "__main__":
    build_font()
