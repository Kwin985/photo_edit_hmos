//! Bloom / Glow: bright areas above a threshold are blurred and screened back
//! over the image. The threshold controls which tones bloom, radius the spread
//! and intensity the strength.

use photocraft_geom::Rect;

use crate::blur;
use crate::fxutil::{rgba, set_rgba};
use crate::image::Image;
use crate::Ctx;

/// Luma threshold (0–255), blur radius in px (0.1–100), intensity % (0–200).
pub(crate) fn bloom(src: &Image, out: Rect, ctx: &Ctx, threshold: f32, radius: f32, intensity: f32) -> Vec<f32> {
    let n = src.ch;
    if n == 0 || out.is_empty() {
        return Vec::new();
    }
    let radius = radius.clamp(0.1, 100.0);
    let t = (threshold / 255.0).clamp(0.0, 1.0);
    let mut highlights = Image::new(src.rect, n);
    let w = src.rect.width() as usize;
    for y in src.rect.y0..src.rect.y1 {
        for x in src.rect.x0..src.rect.x1 {
            let c = rgba(ctx, src.px(x, y));
            let l = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
            let k = if t < 1.0 && l > t {
                ((l - t) / (1.0 - t)).clamp(0.0, 1.0).powf(0.85)
            } else {
                0.0
            };
            let a = if ctx.alpha { c[3] } else { 1.0 };
            let hl = [c[0] * k, c[1] * k, c[2] * k, a];
            let idx = ((y - src.rect.y0) as usize * w + (x - src.rect.x0) as usize) * n;
            set_rgba(ctx, &mut highlights.data[idx..idx + n], hl);
        }
    }
    let blurred = blur::gaussian(&highlights, out, ctx, radius);
    let mut res = src.crop(out);
    let amount = (intensity / 100.0).clamp(0.0, 2.0);
    if amount <= 0.0 {
        return res;
    }
    for (i, px) in res.chunks_exact_mut(n).enumerate() {
        let base = rgba(ctx, px);
        if ctx.alpha && base[3] <= 0.0 {
            continue;
        }
        let glow = rgba(ctx, &blurred[i * n..i * n + n]);
        let mut out_c = base;
        for ch in 0..3 {
            let g = (glow[ch] * amount).clamp(0.0, 1.0);
            out_c[ch] = (1.0 - (1.0 - base[ch]) * (1.0 - g)).clamp(0.0, 1.0);
        }
        set_rgba(ctx, px, out_c);
    }
    res
}
