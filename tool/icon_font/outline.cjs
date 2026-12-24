// Stroke the original 24-unit drawings before scaling their outlines into the font.
const { readFileSync } = require('node:fs');
const { DOMMatrix, FillType, Path2D, PathOp, StrokeCap, StrokeJoin } = require('@napi-rs/canvas');

const caps = { butt: StrokeCap.Butt, round: StrokeCap.Round, square: StrokeCap.Square };
const joins = { bevel: StrokeJoin.Bevel, round: StrokeJoin.Round, miter: StrokeJoin.Miter };
const outlines = {};
for (const [name, paints] of Object.entries(JSON.parse(readFileSync(0, 'utf8')))) {
  let merged = new Path2D();
  for (const { path, style, transform } of paints) {
    const shape = new Path2D(path);
    const matrix = new DOMMatrix(transform);
    const place = outline => matrix.isIdentity ? outline : outline.transform(matrix);
    if (style.fill !== 'none') {
      const fill = new Path2D(shape);
      if (style['fill-rule'] === 'evenodd') fill.setFillType(FillType.EvenOdd);
      merged = merged.op(place(fill), PathOp.Union);
    }
    if (style.stroke !== 'none') {
      const dash = style['stroke-dasharray'];
      let line = shape;
      if (dash !== 'none') {
        const intervals = dash.trim().split(/[\s,]+/).map(Number);
        if (intervals.length !== 2) throw new Error(`Unsupported dash pattern in ${name}`);
        // Skia measures curves with a fixed tolerance. Use a larger drawing
        // so short rounded corners preserve the path's dash spacing.
        const scale = 8;
        const zoom = new DOMMatrix().scale(scale);
        line = shape.transform(zoom)
          .dash(intervals[0] * scale, intervals[1] * scale, 0)
          .transform(zoom.inverse());
      }
      const stroke = line.stroke({
        width: Number(style['stroke-width']),
        cap: caps[style['stroke-linecap']],
        join: joins[style['stroke-linejoin']],
      });
      merged = merged.op(place(stroke), PathOp.Union);
    }
  }
  // Resolve overlaps, preserving counters in filled shapes such as the gear.
  // Skia's simplified path uses even-odd fill. build.py sets its TrueType winding.
  outlines[name] = merged.simplify().toSVGString();
  if (!outlines[name]) throw new Error(`Empty outline: ${name}`);
}
process.stdout.write(JSON.stringify(outlines));
