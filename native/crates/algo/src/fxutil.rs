//! Shared helpers for the second filter batch: colour-model access, window
//! buffers, single-channel box/Gaussian blurs and jittered cell points.

use photocraft_color::{ColorMode, PixelFormat, SampleType};
use photocraft_geom::Rect;
use photocraft_raster::{from_rgba_into, to_rgba};

use crate::Ctx;
use crate::image::Image;
use crate::noise::hash01;

/// Max channels per pixel we keep on the stack (CMYK + alpha + spare).
pub(crate) const MAXC: usize = 8;

/// The context's model as an `f32` format (for colour conversions).
#[inline]
pub(crate) fn fmt(ctx: &Ctx) -> PixelFormat {
    PixelFormat::new(ctx.mode, SampleType::F32, ctx.alpha)
}

/// Colour channels (excluding alpha).
#[inline]
pub(crate) fn ncol(ctx: &Ctx, n: usize) -> usize {
    if ctx.alpha { n - 1 } else { n }
}

/// Whether channel values are ink amounts (1 = dark) rather than light.
#[inline]
pub(crate) fn subtractive(ctx: &Ctx) -> bool {
    ctx.mode == ColorMode::Cmyk
}

/// Whether per-channel "brightness" operations should run on an RGB
/// conversion instead of the native channels (Lab's a/b are not intensities).
#[inline]
pub(crate) fn via_rgb(ctx: &Ctx) -> bool {
    ctx.mode == ColorMode::Lab
}

/// Document coordinates of the `i`th pixel of `out`.
#[inline]
pub(crate) fn xy(out: Rect, i: usize) -> (i32, i32) {
    let w = out.width() as usize;
    (out.x0 + (i % w) as i32, out.y0 + (i / w) as i32)
}

/// Straight sRGB RGBA of a native pixel.
#[inline]
pub(crate) fn rgba(ctx: &Ctx, px: &[f32]) -> [f32; 4] {
    to_rgba(&fmt(ctx), px)
}

/// Writes straight sRGB RGBA into a native pixel.
#[inline]
pub(crate) fn set_rgba(ctx: &Ctx, px: &mut [f32], c: [f32; 4]) {
    let mut tmp = [0.0f32; MAXC];
    let n = from_rgba_into(&fmt(ctx), c, &mut tmp);
    let m = n.min(px.len());
    px[..m].copy_from_slice(&tmp[..m]);
}

/// A straight sRGB RGBA colour in the native model.
pub(crate) fn native(ctx: &Ctx, c: [f32; 4]) -> [f32; MAXC] {
    let mut tmp = [0.0f32; MAXC];
    from_rgba_into(&fmt(ctx), c, &mut tmp);
    tmp
}

/// Rec. 601 luma of a native pixel.
#[inline]
pub(crate) fn luma(ctx: &Ctx, px: &[f32]) -> f32 {
    match ctx.mode {
        ColorMode::Grayscale | ColorMode::Bitmap | ColorMode::Duotone => px[0],
        ColorMode::Lab => px[0],
        ColorMode::Rgb => 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2],
        _ => {
            let c = rgba(ctx, px);
            0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
        }
    }
}

/// Interleaved premultiplied copy of `src` over `win` (zero outside).
pub(crate) fn premul_window(src: &Image, win: Rect, alpha: bool) -> Vec<f32> {
    let n = src.ch;
    let mut v = Vec::with_capacity(win.width() as usize * win.height() as usize * n);
    for y in win.y0..win.y1 {
        for x in win.x0..win.x1 {
            let a = if alpha { src.get(x, y, n - 1) } else { 1.0 };
            for c in 0..n {
                let s = src.get(x, y, c);
                v.push(if alpha && c < n - 1 { s * a } else { s });
            }
        }
    }
    v
}

/// Unpremultiplies one interleaved pixel in place.
#[inline]
pub(crate) fn unpremul_px(px: &mut [f32], alpha: bool) {
    if !alpha {
        return;
    }
    let n = px.len();
    let a = px[n - 1];
    for v in px.iter_mut().take(n - 1) {
        *v = if a > 1e-7 { *v / a } else { 0.0 };
    }
}

/// In-place running-sum box blur of every row of a `w × h × n` interleaved
/// buffer with radius `r` (edges clamped). `scratch` must hold `w × n`.
fn box_rows_n(buf: &mut [f32], w: usize, n: usize, r: usize, scratch: &mut Vec<f32>) {
    if r == 0 || w == 0 || n == 0 {
        return;
    }
    const MAXC: usize = 8;
    let norm = 1.0 / (2 * r + 1) as f64;
    let wi = w as isize;
    let ri = r as isize;
    for row in buf.chunks_exact_mut(w * n) {
        scratch.clear();
        scratch.extend_from_slice(row);
        // f64 sums: rounding must not depend on where a window starts (tile independence).
        let at = |x: isize, c: usize| scratch[(x.clamp(0, wi - 1) as usize) * n + c] as f64;
        if n > MAXC {
            for c in 0..n {
                let mut acc: f64 = (-(r as isize)..=r as isize).map(|x| at(x, c)).sum();
                for x in 0..w {
                    row[x * n + c] = (acc * norm) as f32;
                    acc += at(x as isize + r as isize + 1, c) - at(x as isize - r as isize, c);
                }
            }
            continue;
        }
        // #10425: clamp only the head and tail of the row; the interior uses direct indexing,
        // and a [f64; MAXC] accumulator walks the row once in pixel order. Tap and addition
        // order stay identical, so the f32 output is bit-for-bit the frozen reference.
        let mut acc = [0.0f64; MAXC];
        for c in 0..n {
            acc[c] = (-(r as isize)..=r as isize).map(|x| at(x, c)).sum();
        }
        let head = r.min(w);
        let tail = w.saturating_sub(r + 1).max(head);
        let mut x = 0;
        while x < head {
            for c in 0..n {
                row[x * n + c] = (acc[c] * norm) as f32;
            }
            let enter = (x as isize + ri + 1).clamp(0, wi - 1) as usize;
            let leave = (x as isize - ri).clamp(0, wi - 1) as usize;
            for c in 0..n {
                acc[c] += scratch[enter * n + c] as f64 - scratch[leave * n + c] as f64;
            }
            x += 1;
        }
        while x < tail {
            for c in 0..n {
                row[x * n + c] = (acc[c] * norm) as f32;
            }
            let (enter, leave) = (x + r + 1, x - r);
            for c in 0..n {
                acc[c] += scratch[enter * n + c] as f64 - scratch[leave * n + c] as f64;
            }
            x += 1;
        }
        while x < w {
            for c in 0..n {
                row[x * n + c] = (acc[c] * norm) as f32;
            }
            let enter = (x as isize + ri + 1).clamp(0, wi - 1) as usize;
            let leave = (x as isize - ri).clamp(0, wi - 1) as usize;
            for c in 0..n {
                acc[c] += scratch[enter * n + c] as f64 - scratch[leave * n + c] as f64;
            }
            x += 1;
        }
    }
}

/// One row of the column pass: write the accumulated result and slide the f64 sums.
#[inline]
fn step_cols(dst: &mut [f32], acc: &mut [f64], next: &[f32], prev: &[f32], norm: f64, n: usize) {
    for (((d, a), nx), pr) in dst.chunks_exact_mut(n).zip(acc.chunks_exact_mut(n)).zip(next.chunks_exact(n)).zip(prev.chunks_exact(n)) {
        for c in 0..n {
            d[c] = (a[c] * norm) as f32;
            a[c] += nx[c] as f64 - pr[c] as f64;
        }
    }
}

/// Same as [`box_rows_n`] over columns. Neighbouring columns are gathered into a
/// 64 KiB L2-resident transposed strip so each row read pulls one cache line instead of one
/// per column (#10426); when even two columns don't fit, a single-column walk avoids the
/// gather cost. Head/tail rows clamp, interior rows index directly. Output is bit-identical
/// to the fully clipped strided walk.
fn box_cols_n(buf: &mut [f32], w: usize, h: usize, n: usize, r: usize, scratch: &mut Vec<f32>) {
    if r == 0 || w == 0 || h == 0 || n == 0 {
        return;
    }
    const STRIP_BYTES: usize = 64 << 10;
    let strip = (STRIP_BYTES / (h * n * 4)).clamp(1, 64).min(w);
    let norm = 1.0 / (2 * r + 1) as f64;
    let hi = h as isize;
    let ri = r as isize;
    let mut sums = vec![0.0f64; strip * n];
    for x0 in (0..w).step_by(strip) {
        let bw = strip.min(w - x0);
        let cols = bw * n;
        scratch.clear();
        if scratch.capacity() < cols * h {
            scratch.reserve_exact(cols * h);
        }
        for y in 0..h {
            let start = (y * w + x0) * n;
            scratch.extend_from_slice(&buf[start..start + cols]);
        }
        for (x, sum) in sums[..cols].chunks_exact_mut(n).enumerate() {
            for (c, acc) in sum.iter_mut().enumerate() {
                let mut value = -0.0f64;
                for y in (-(r as isize)..=r as isize).map(|y| y.clamp(0, hi - 1) as usize) {
                    value += scratch[(y * bw + x) * n + c] as f64;
                }
                *acc = value;
            }
        }
        let head = r.min(h);
        let tail = h.saturating_sub(r + 1).max(head);
        let mut y = 0;
        while y < head {
            let out = (y * w + x0) * n;
            let enter = ((y as isize + ri + 1).clamp(0, hi - 1) as usize) * cols;
            let leave = ((y as isize - ri).clamp(0, hi - 1) as usize) * cols;
            step_cols(&mut buf[out..out + cols], &mut sums[..cols], &scratch[enter..enter + cols], &scratch[leave..leave + cols], norm, n);
            y += 1;
        }
        while y < tail {
            let out = (y * w + x0) * n;
            let enter = (y + r + 1) * cols;
            let leave = (y - r) * cols;
            step_cols(&mut buf[out..out + cols], &mut sums[..cols], &scratch[enter..enter + cols], &scratch[leave..leave + cols], norm, n);
            y += 1;
        }
        while y < h {
            let out = (y * w + x0) * n;
            let enter = ((y as isize + ri + 1).clamp(0, hi - 1) as usize) * cols;
            let leave = ((y as isize - ri).clamp(0, hi - 1) as usize) * cols;
            step_cols(&mut buf[out..out + cols], &mut sums[..cols], &scratch[enter..enter + cols], &scratch[leave..leave + cols], norm, n);
            y += 1;
        }
    }
}

/// Box blur of an interleaved buffer (radius `r` in both directions).
pub(crate) fn box_blur_n(buf: &mut [f32], w: usize, h: usize, n: usize, r: usize) {
    let mut scratch = Vec::with_capacity(w.max(h) * n);
    box_rows_n(buf, w, n, r, &mut scratch);
    box_cols_n(buf, w, h, n, r, &mut scratch);
}

/// Box blur of interleaved `f64` samples (radius `r` in both directions). Used where a
/// running sum in `f32` would lose precision or differ across tile boundaries (Sponge moments).
pub(crate) fn box_blur_n64(buf: &mut [f64], w: usize, h: usize, n: usize, r: usize) {
    if r == 0 || w == 0 || h == 0 || n == 0 || buf.len() < w.saturating_mul(h).saturating_mul(n) {
        return;
    }
    let norm = 1.0 / (2 * r + 1) as f64;
    let ri = r as isize;
    let wi = w as isize;
    let hi = h as isize;
    let mut line = vec![0.0f64; w * n];
    for y in 0..h {
        let row = &mut buf[y * w * n..(y + 1) * w * n];
        line.copy_from_slice(row);
        for c in 0..n {
            let mut acc = (-ri..=ri).map(|d| line[d.clamp(0, wi - 1) as usize * n + c]).sum::<f64>();
            for x in 0..w {
                row[x * n + c] = acc * norm;
                let enter = (x as isize + ri + 1).clamp(0, wi - 1) as usize;
                let leave = (x as isize - ri).clamp(0, wi - 1) as usize;
                acc += line[enter * n + c] - line[leave * n + c];
            }
        }
    }
    let mut col = vec![0.0f64; h];
    for x in 0..w {
        for c in 0..n {
            for y in 0..h {
                col[y] = buf[(y * w + x) * n + c];
            }
            let mut acc = (-ri..=ri).map(|d| col[d.clamp(0, hi - 1) as usize]).sum::<f64>();
            for y in 0..h {
                buf[(y * w + x) * n + c] = acc * norm;
                let enter = (y as isize + ri + 1).clamp(0, hi - 1) as usize;
                let leave = (y as isize - ri).clamp(0, hi - 1) as usize;
                acc += col[enter] - col[leave];
            }
        }
    }
}

/// Odd box widths whose 3-fold convolution approximates a Gaussian of `sigma`
/// (Kovesi 2010), returned as radii.
pub(crate) fn gauss_box_radii(sigma: f32) -> [usize; 3] {
    let n = 3.0f32;
    let w_ideal = (12.0 * sigma * sigma / n + 1.0).sqrt();
    let mut wl = w_ideal.floor() as i32;
    if wl % 2 == 0 {
        wl -= 1;
    }
    let wl = wl.max(1);
    let wu = wl + 2;
    let m = ((12.0 * sigma * sigma - n * (wl * wl) as f32 - 4.0 * n * wl as f32 - 3.0 * n) / (-4.0 * wl as f32 - 4.0)).round().clamp(0.0, n) as usize;
    let mut radii = std::array::from_fn(|i| if i < m { (wl as usize - 1) / 2 } else { (wu as usize - 1) / 2 });
    // Kovesi's rounded triple degenerates below sigma ~ 0.577: `wl` floors to 1 and every
    // radius becomes 0, so the passes would be no-ops and callers with documented small
    // sigmas (Camera Raw `sharpenRadius` 0.5, colour noise, HDR Toning `radius` 1) would
    // silently change nothing (issue #706). One radius-1 pass is the smallest real blur;
    // it only engages where the ideal widths are already at their floor, leaving larger
    // sigmas exactly as the paper prescribes.
    if radii.iter().all(|&r| r == 0) {
        radii[0] = 1;
    }
    radii
}

/// Approximate Gaussian blur (three box passes) of an interleaved buffer.
/// Exact small kernels are not needed here: callers use it for smoothing
/// fields and blur levels, where cost independent of `sigma` matters more.
pub(crate) fn gauss_blur_n(buf: &mut [f32], w: usize, h: usize, n: usize, sigma: f32) {
    if sigma < 0.3 {
        return;
    }
    let mut scratch = Vec::with_capacity(w.max(h) * n);
    for r in gauss_box_radii(sigma) {
        box_rows_n(buf, w, n, r, &mut scratch);
    }
    for r in gauss_box_radii(sigma) {
        box_cols_n(buf, w, h, n, r, &mut scratch);
    }
}

/// Jittered feature point of grid cell `(cx, cy)` (cells of `cell` px anchored at `origin`).
#[inline]
pub(crate) fn cell_point(cx: i32, cy: i32, cell: f32, seed: u32, origin: (f32, f32)) -> (f32, f32) {
    (origin.0 + (cx as f32 + 0.1 + 0.8 * hash01(cx, cy, 11, seed)) * cell, origin.1 + (cy as f32 + 0.1 + 0.8 * hash01(cx, cy, 12, seed)) * cell)
}

#[inline]
pub(crate) fn smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    if e1 <= e0 {
        return if x >= e1 { 1.0 } else { 0.0 };
    }
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

#[cfg(test)]
mod tests {
    use super::{box_cols_n, box_rows_n};

    fn frozen_cols(
        buf: &mut [f32],
        w: usize,
        h: usize,
        n: usize,
        r: usize,
        scratch: &mut Vec<f32>,
    ) {
        if r == 0 || h == 0 {
            return;
        }
        let norm = 1.0 / (2 * r + 1) as f64;
        for x in 0..w {
            scratch.clear();
            for y in 0..h {
                scratch.extend_from_slice(&buf[(y * w + x) * n..(y * w + x + 1) * n]);
            }
            let at =
                |y: isize, c: usize| scratch[(y.clamp(0, h as isize - 1) as usize) * n + c] as f64;
            for c in 0..n {
                let mut acc: f64 = (-(r as isize)..=r as isize).map(|y| at(y, c)).sum();
                for y in 0..h {
                    buf[(y * w + x) * n + c] = (acc * norm) as f32;
                    acc += at(y as isize + r as isize + 1, c) - at(y as isize - r as isize, c);
                }
            }
        }
    }

    /// The original clamped every tap version, kept as the oracle for the split head/middle/tail
    /// row pass (#10425).
    fn frozen_rows(buf: &mut [f32], w: usize, n: usize, r: usize, scratch: &mut Vec<f32>) {
        if r == 0 || w == 0 || n == 0 {
            return;
        }
        let norm = 1.0 / (2 * r + 1) as f64;
        for row in buf.chunks_exact_mut(w * n) {
            scratch.clear();
            scratch.extend_from_slice(row);
            let at = |x: isize, c: usize| scratch[(x.clamp(0, w as isize - 1) as usize) * n + c] as f64;
            for c in 0..n {
                let mut acc: f64 = (-(r as isize)..=r as isize).map(|x| at(x, c)).sum();
                for x in 0..w {
                    row[x * n + c] = (acc * norm) as f32;
                    acc += at(x as isize + r as isize + 1, c) - at(x as isize - r as isize, c);
                }
            }
        }
    }

    #[test]
    fn box_rows_matches_frozen_clamped_kernel_bit_for_bit() {
        let values = [0.0, -0.0, 1.0, -1.0, 1e30, -1e30, 1e-30, -1e-30, 0.125];
        for w in [1, 2, 5, 7, 16, 31, 32, 33, 65] {
            for h in [1, 2, 3] {
                for n in [1, 3, 4, 8, 10] {
                    let source: Vec<f32> = (0..w * h * n)
                        .map(|i| {
                            if i % 97 == 0 {
                                f32::NAN
                            } else if i % 89 == 0 {
                                f32::INFINITY
                            } else {
                                values[(i * 17 + w + h + n) % values.len()]
                            }
                        })
                        .collect();
                    for r in [0, 1, 2, 5, 40] {
                        let mut want = source.clone();
                        let mut got = source.clone();
                        frozen_rows(&mut want, w, n, r, &mut Vec::new());
                        box_rows_n(&mut got, w, n, r, &mut Vec::new());
                        for (i, (&got, &want)) in got.iter().zip(&want).enumerate() {
                            assert!(
                                got.to_bits() == want.to_bits() || (got.is_nan() && want.is_nan()),
                                "w={w} h={h} n={n} r={r} sample={i}: {got} != {want}"
                            );
                        }
                    }
                }
            }
        }
    }

    /// #10426: the L2-resident strip gather plus head/middle/tail split must match the
    /// fully clipped strided walk bit-for-bit, including degenerate and short-height cases.
    #[test]
    fn cols_match_the_strided_walk() {
        let cases: [(usize, usize, usize, usize); 14] = [
            (0, 0, 1, 1), (1, 1, 1, 1), (1, 1, 2, 1), (7, 5, 2, 1),
            (13, 3, 1, 2), (7, 1, 2, 3), (9, 37, 4, 5), (61, 1122, 4, 79),
            (324, 324, 2, 9), (65, 19, 3, 40), (3, 3, 4, 10), (33, 7, 2, 0),
            (17, 91, 3, 1), (129, 13, 4, 2),
        ];
        for (w, h, n, r) in cases {
            let source: Vec<f32> = (0..w * h * n)
                .map(|i| ((i % 97) as f32 - 48.0) * 0.017 + (i % 7) as f32 * 1e-6)
                .collect();
            let mut want = source.clone();
            let mut got = source.clone();
            frozen_cols(&mut want, w, h, n, r, &mut Vec::new());
            box_cols_n(&mut got, w, h, n, r, &mut Vec::new());
            for (i, (&got, &want)) in got.iter().zip(&want).enumerate() {
                assert!(
                    got.to_bits() == want.to_bits() || (got.is_nan() && want.is_nan()),
                    "w={w} h={h} n={n} r={r} sample={i}: {got} != {want}"
                );
            }
        }
    }

    #[test]
    fn box_cols_matches_frozen_strided_kernel_bit_for_bit() {
        let values = [0.0, -0.0, 1.0, -1.0, 1e30, -1e30, 1e-30, -1e-30, 0.125];
        for w in [1, 7, 31, 32, 33, 65] {
            for h in [1, 2, 9, 37] {
                for n in [1, 3, 4, 8] {
                    let source: Vec<f32> = (0..w * h * n)
                        .map(|i| {
                            if i % 97 == 0 {
                                f32::NAN
                            } else if i % 89 == 0 {
                                f32::INFINITY
                            } else {
                                values[(i * 17 + w + h + n) % values.len()]
                            }
                        })
                        .collect();
                    for r in [0, 1, 2, 5, 40] {
                        let mut want = source.clone();
                        let mut got = source.clone();
                        frozen_cols(&mut want, w, h, n, r, &mut Vec::new());
                        box_cols_n(&mut got, w, h, n, r, &mut Vec::new());
                        for (i, (&got, &want)) in got.iter().zip(&want).enumerate() {
                            assert!(
                                got.to_bits() == want.to_bits() || (got.is_nan() && want.is_nan()),
                                "w={w} h={h} n={n} r={r} sample={i}: {got} != {want}"
                            );
                        }
                    }
                }
            }
        }
    }
}

/// Adds the premultiplied bilinear sample of `src` at `(x, y)` (pixel centres at .5, edges
/// clamped to `clip`, which must lie inside `src.rect`) into `acc`. A fast path for blurs that
/// average many samples; unpremultiply the sum once at the end.
#[inline]
pub(crate) fn add_sample_premul(src: &Image, x: f32, y: f32, clip: Rect, alpha: bool, acc: &mut [f32]) {
    if !x.is_finite() || !y.is_finite() || clip.is_empty() {
        return;
    }
    let n = src.ch;
    let fx = (x - 0.5).clamp(clip.x0 as f32, (clip.x1 - 1) as f32);
    let fy = (y - 0.5).clamp(clip.y0 as f32, (clip.y1 - 1) as f32);
    let (x0, y0) = (fx.floor() as i32, fy.floor() as i32);
    let (x1, y1) = ((x0 + 1).min(clip.x1 - 1), (y0 + 1).min(clip.y1 - 1));
    let (ax, ay) = (fx - x0 as f32, fy - y0 as f32);
    let w = src.rect.width() as usize;
    let idx = |xx: i32, yy: i32| ((yy - src.rect.y0) as usize * w + (xx - src.rect.x0) as usize) * n;
    for (i, k) in [(idx(x0, y0), (1.0 - ax) * (1.0 - ay)), (idx(x1, y0), ax * (1.0 - ay)), (idx(x0, y1), (1.0 - ax) * ay), (idx(x1, y1), ax * ay)] {
        if k <= 0.0 {
            continue;
        }
        let px = &src.data[i..i + n];
        let a = if alpha { px[n - 1] * k } else { k };
        if alpha {
            for c in 0..n - 1 {
                acc[c] += px[c] * a;
            }
            acc[n - 1] += a;
        } else {
            for c in 0..n {
                acc[c] += px[c] * a;
            }
        }
    }
}
