//! Retro Print: a vintage print look made of rotated halftone dots, paper
//! tone, ink wear, film grain and a soft highlight glow.

use photocraft_geom::Rect;

use crate::blur;
use crate::fxutil::{rgba, set_rgba, smoothstep};
use crate::image::Image;
use crate::noise::hash01;
use crate::Ctx;

/// Dot cell px (2–80), grain 0–100, ink wear 0–100, glow 0–100, deterministic seed.
pub(crate) fn retro_print(src: &Image, out: Rect, ctx: &Ctx, dot_size: f32, grain: f32, ink_wear: f32, glow: f32, seed: u32) -> Vec<f32> {
    let n = src.ch;
    if n == 0 || out.is_empty() {
        return Vec::new();
    }
    let cell = dot_size.clamp(2.0, 80.0);
    let grain_amt = (grain / 100.0).clamp(0.0, 1.0);
    let wear = (ink_wear / 100.0).clamp(0.0, 1.0);
    let glow_amt = (glow / 100.0).clamp(0.0, 1.0);
    let glow_radius = (cell * 0.75 + 1.0).clamp(0.5, 60.0);

    let mut highlights = Image::new(src.rect, n);
    let w = src.rect.width() as usize;
    for y in src.rect.y0..src.rect.y1 {
        for x in src.rect.x0..src.rect.x1 {
            let c = rgba(ctx, src.px(x, y));
            let l = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
            let k = ((l - 0.62) / 0.38).clamp(0.0, 1.0).powf(0.9);
            let a = if ctx.alpha { c[3] } else { 1.0 };
            let idx = ((y - src.rect.y0) as usize * w + (x - src.rect.x0) as usize) * n;
            set_rgba(ctx, &mut highlights.data[idx..idx + n], [c[0] * k, c[1] * k, c[2] * k, a]);
        }
    }
    let blurred = blur::gaussian(&highlights, out, ctx, glow_radius);

    let mut res = src.crop(out);
    let (sin_a, cos_a) = (std::f32::consts::FRAC_1_SQRT_2, std::f32::consts::FRAC_1_SQRT_2);
    let paper = [0.93, 0.88, 0.78];
    for (i, px) in res.chunks_exact_mut(n).enumerate() {
        let x = out.x0 + (i % out.width() as usize) as i32;
        let y = out.y0 + (i / out.width() as usize) as i32;
        let base = rgba(ctx, px);
        if ctx.alpha && base[3] <= 0.0 {
            continue;
        }
        let l = 0.299 * base[0] + 0.587 * base[1] + 0.114 * base[2];
        let u = (x as f32 * cos_a + y as f32 * sin_a) / cell;
        let v = (-x as f32 * sin_a + y as f32 * cos_a) / cell;
        let fx = u - u.floor() - 0.5;
        let fy = v - v.floor() - 0.5;
        let dist = (fx * fx + fy * fy).sqrt() * std::f32::consts::SQRT_2;
        let coverage = (1.0 - l).clamp(0.0, 1.0);
        let dot_radius = coverage.sqrt() * 0.66;
        let mut dot = 1.0 - smoothstep(dot_radius - 0.12, dot_radius + 0.12, dist);
        // Ink wear: low-frequency blotches plus fine speckle.
        let low = hash01(x.div_euclid(9), y.div_euclid(9), 3, seed);
        let fine = hash01(x, y, 5, seed);
        dot *= (1.0 - wear * (0.30 * low + 0.25 * fine)).clamp(0.25, 1.0);

        let mut c = [0.0f32; 3];
        for ch in 0..3 {
            let ink = base[ch] * 0.55 + [0.07, 0.06, 0.05][ch];
            c[ch] = paper[ch] + (ink - paper[ch]) * dot;
        }
        if grain_amt > 0.0 {
            let gn = (hash01(x, y, 7, seed) + hash01(x, y, 9, seed) - 1.0) * grain_amt * 0.16;
            for v in &mut c {
                *v += gn;
            }
        }
        if glow_amt > 0.0 {
            let glow_c = rgba(ctx, &blurred[i * n..i * n + n]);
            for ch in 0..3 {
                let g = (glow_c[ch] * glow_amt * 0.55).clamp(0.0, 1.0);
                c[ch] = (1.0 - (1.0 - c[ch]) * (1.0 - g)).clamp(0.0, 1.0);
            }
        }
        set_rgba(ctx, px, [c[0].clamp(0.0, 1.0), c[1].clamp(0.0, 1.0), c[2].clamp(0.0, 1.0), base[3]]);
    }
    res
}
