//! Edge refinement ("Select and Mask" / Refine Edge) and colour decontamination.
//!
//! * Soft edges come from the **guided filter** (K. He, J. Sun and X. Tang, "Guided Image
//!   Filtering", ECCV 2010 / PAMI 2013): filtering the binary selection with the image as guide
//!   fits a local linear model `α ≈ aᵀI + b` in every window, so the mask takes on the image's
//!   soft transitions (hair, blur) inside a band of `radius` pixels around the selection edge.
//!   "Smart radius" adapts the band per pixel to the transition width observed in the image.
//! * Then, in Photoshop's order: Smooth, Feather (Gaussian, σ = feather / 2), Contrast and
//!   Shift Edge (grey dilation / erosion).
//! * **Decontaminate colours** replaces fringe colours by the normalised-convolution average of
//!   nearby fully selected pixels, blended by `amount` and the fringe's transparency.
//!
//! Work is tiled: only tiles near the selection boundary are processed (in parallel on native
//! targets), so cost scales with the boundary length rather than the selection area.

use photocraft_color::PixelFormat;
use photocraft_geom::Rect;
use photocraft_raster::Surface;
use serde::{Deserialize, Serialize};

use crate::segment::{RgbImage, Sampler};
use crate::selection::{Region, edt};

/// Select and Mask parameters (Photoshop's units).
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct RefineParams {
    /// Edge-detection band radius in pixels (0 = no edge detection).
    pub radius: f32,
    /// Adapt the band to the edge's observed softness.
    pub smart_radius: bool,
    /// 0–100.
    pub smooth: f32,
    /// Pixels.
    pub feather: f32,
    /// 0–100.
    pub contrast: f32,
    /// −100–100. A curve on the refined coverage, applied last: each pixel's odds (`a / (1 − a)`)
    /// are multiplied by `49^(shift / 100)`, so at −100% a half-covered pixel drops to 2% and at
    /// +100% it rises to 98%. Fully selected and unselected pixels never change, so Shift Edge
    /// moves only soft borders and a hard edge stays put (measured against the reference
    /// application: the fit holds within ±0.05 in log-odds at feathers of 2, 5 and 10 px).
    pub shift_edge: f32,
}

impl Default for RefineParams {
    fn default() -> Self {
        Self { radius: 0.0, smart_radius: false, smooth: 0.0, feather: 0.0, contrast: 0.0, shift_edge: 0.0 }
    }
}

/// Guided-filter regulariser (colour guide, samples in 0–1).
pub const EPS: f32 = 1e-4;
const TILE: i32 = 256;

/// Smooth without any other refinement uses outline geometry to find straight edges and Gaussian coverage to round
/// nearby corners (#31856, see [`round_corners`]). This is the σ in pixels at 100%. The ramps give the coverage at
/// which a pixel is removed or kept, fitted to the corner rows measured at 25, 50 and 100%.
const CORNER_SIGMA: f32 = 12.8;
const CORNER_RAMPS: [(f32, f32, f32); 3] = [(25.0, 0.18, 0.31), (50.0, 0.285, 0.484), (100.0, 0.37, 0.5)];
/// The share of a line through a pixel that has to be selected for the pixel to lie on a straight edge or in a stripe:
/// under the first it does not, from the second on it does.
const STRAIGHT: (f32, f32) = (0.8, 0.95);
/// An outline is straight where a piece of it this long (px, end to end) is.
const STRAIGHT_RUN: f32 = 32.0;
/// How far the fitted band can exceed the width of one pixel projected onto its normal.
/// The small tolerance accounts for fitting a direction to a finite rasterized segment.
const BENT: (f32, f32) = (0.15, 0.2);
/// How far past each end of a straight piece the outline has to stay in its line (steps), or else leave it, as a corner does.
const BEYOND: usize = 16;
/// An outline that has left the line of a straight piece by this much (px) within [`BEYOND`] steps turns in a corner. A large
/// circle, which also has a flat run along its top, is still within it there.
const TURN: f32 = 4.0;
/// How far the mask has to go on on both sides of a straight edge (px), and the share of the edge where it has to: under
/// the first the edge belongs to a stripe or a gap, from the second on it does not.
const DEEP: usize = 28;
const DEEP_SHARE: (f32, f32) = (0.5, 0.75);
/// Smooth on its own leaves a hard mask alone this close to a soft pixel.
const NEAR_SOFT: usize = 26;
/// The corner path follows the nearest outline for up to this many four-neighbour steps.
const BESIDE: usize = 13;
/// Two ends of outlines this close along a side of the buffer (px) are the tip of one shape, whichever outlines they belong to,
/// as long as both outlines are long enough to be straight: a speck beside an edge is no other branch of a tip.
const TIP: isize = 4;
/// An outline can continue across a buffer side this many steps from its endpoint. The halo exceeds this reach plus
/// [`BESIDE`], so a tile boundary cannot supply continuation evidence to an output pixel.
const TO_BORDER: usize = 56;

impl RefineParams {
    /// Whether Smooth is the only refinement. With another one it was not measured and blurs the mask as before.
    fn smooth_only(&self) -> bool {
        self.smooth > 0.0 && !self.uses_image() && self.feather_sigma() == 0.0 && self.contrast == 0.0 && self.shift_edge == 0.0
    }
    /// The ends of the ramp in [`CORNER_RAMPS`] at this Smooth.
    fn corner_ramp(&self) -> (f32, f32) {
        let s = self.smooth.clamp(CORNER_RAMPS[0].0, CORNER_RAMPS[2].0);
        let i = if s < CORNER_RAMPS[1].0 { 1 } else { 2 };
        let ((s0, lo0, hi0), (s1, lo1, hi1)) = (CORNER_RAMPS[i - 1], CORNER_RAMPS[i]);
        let t = (s - s0) / (s1 - s0);
        (lo0 + (lo1 - lo0) * t, hi0 + (hi1 - hi0) * t)
    }
    fn gf_radius(&self) -> usize {
        self.radius.ceil().clamp(1.0, 64.0) as usize
    }
    /// Whether Smooth is large enough to change the mask.
    fn smooths(&self) -> bool {
        self.smooth_sigma() >= 0.3
    }
    fn smooth_sigma(&self) -> f32 {
        self.smooth.clamp(0.0, 100.0) / 100.0 * 4.0
    }
    /// The σ of [`round_corners`].
    fn corner_sigma(&self) -> f32 {
        self.smooth.clamp(0.0, 100.0) / 100.0 * CORNER_SIGMA
    }
    /// Pixels Smooth reads around an output pixel.
    fn smooth_halo(&self) -> f32 {
        if !self.smooths() {
            0.0
        } else if self.smooth_only() {
            // The outline beside the pixel, the piece of it that has to be straight, and what lies on both sides of that.
            (3.0 * CORNER_SIGMA).max(STRAIGHT_RUN + (BESIDE + DEEP + 2) as f32)
        } else {
            3.0 * self.smooth_sigma()
        }
    }
    fn feather_sigma(&self) -> f32 {
        self.feather.max(0.0) / 2.0
    }
    /// The factor Shift Edge multiplies each pixel's odds by: `49^(shift / 100)`, 1 at 0%.
    fn shift_odds(&self) -> f32 {
        let s = self.shift_edge.clamp(-100.0, 100.0) / 100.0;
        if s.is_finite() { 49f32.powf(s) } else { 1.0 }
    }
    fn uses_image(&self) -> bool {
        self.radius > 0.0
    }
    /// Pixels read around an output pixel.
    pub fn halo(&self) -> i32 {
        let edge = if self.uses_image() {
            let g = self.gf_radius() as i32;
            (self.radius.ceil() as i32).max(2 * g + if self.smart_radius { g + 1 } else { 0 })
        } else {
            0
        };
        edge.saturating_add(self.smooth_halo().ceil() as i32).saturating_add((3.0 * self.feather_sigma()).ceil() as i32).saturating_add(2)
    }
    /// How far the refined mask can extend beyond the original.
    pub fn spread(&self) -> i32 {
        let smooth = if !self.smooths() {
            0.0
        } else if self.smooth_only() {
            self.corner_sigma()
        } else {
            self.smooth_sigma()
        };
        (if self.uses_image() { self.radius.ceil() as i32 } else { 0 })
            .saturating_add((3.0 * smooth).ceil() as i32)
            .saturating_add((3.0 * self.feather_sigma()).ceil() as i32)
            .saturating_add(1)
    }
}

/// Box mean with radius `r` (window clipped to the image, divided by the pixel count).
pub fn box_mean(src: &[f32], w: usize, h: usize, r: usize) -> Vec<f32> {
    let mut tmp = vec![0.0f32; w * h];
    let mut pre = vec![0.0f64; w.max(h) + 1];
    for y in 0..h {
        let row = &src[y * w..(y + 1) * w];
        for x in 0..w {
            pre[x + 1] = pre[x] + row[x] as f64;
        }
        for x in 0..w {
            let (lo, hi) = (x.saturating_sub(r), (x + r + 1).min(w));
            tmp[y * w + x] = ((pre[hi] - pre[lo]) / (hi - lo) as f64) as f32;
        }
    }
    let mut out = vec![0.0f32; w * h];
    let mut col = vec![0.0f64; (h + 1) * w];
    for y in 0..h {
        for x in 0..w {
            col[(y + 1) * w + x] = col[y * w + x] + tmp[y * w + x] as f64;
        }
    }
    for y in 0..h {
        let (lo, hi) = (y.saturating_sub(r), (y + r + 1).min(h));
        let n = (hi - lo) as f64;
        for x in 0..w {
            out[y * w + x] = ((col[hi * w + x] - col[lo * w + x]) / n) as f32;
        }
    }
    out
}

/// Guided filter with a grayscale guide.
pub fn guided_filter_gray(guide: &[f32], p: &[f32], w: usize, h: usize, r: usize, eps: f32) -> Vec<f32> {
    let mi = box_mean(guide, w, h, r);
    let mp = box_mean(p, w, h, r);
    let ip: Vec<f32> = guide.iter().zip(p).map(|(a, b)| a * b).collect();
    let ii: Vec<f32> = guide.iter().map(|a| a * a).collect();
    let mip = box_mean(&ip, w, h, r);
    let mii = box_mean(&ii, w, h, r);
    let mut a = vec![0.0f32; w * h];
    let mut b = vec![0.0f32; w * h];
    for i in 0..w * h {
        let var = mii[i] - mi[i] * mi[i];
        let cov = mip[i] - mi[i] * mp[i];
        a[i] = cov / (var + eps);
        b[i] = mp[i] - a[i] * mi[i];
    }
    let ma = box_mean(&a, w, h, r);
    let mb = box_mean(&b, w, h, r);
    (0..w * h).map(|i| ma[i] * guide[i] + mb[i]).collect()
}

/// Guided filter with a colour guide (He et al., Eq. 19–21: `a_k = (Σ_k + εU)⁻¹ cov_k(I, p)`).
pub fn guided_filter_color(guide: &RgbImage, p: &[f32], r: usize, eps: f32) -> Vec<f32> {
    let (w, h) = (guide.w, guide.h);
    let n = w * h;
    let ch = |c: usize| -> Vec<f32> { guide.px.iter().map(|q| q[c]).collect() };
    let chans = [ch(0), ch(1), ch(2)];
    let m: Vec<Vec<f32>> = chans.iter().map(|c| box_mean(c, w, h, r)).collect();
    let mp = box_mean(p, w, h, r);
    let mip: Vec<Vec<f32>> = chans.iter().map(|c| box_mean(&c.iter().zip(p).map(|(a, b)| a * b).collect::<Vec<_>>(), w, h, r)).collect();
    let pairs = [(0, 0), (0, 1), (0, 2), (1, 1), (1, 2), (2, 2)];
    let mii: Vec<Vec<f32>> = pairs.iter().map(|&(a, b)| box_mean(&chans[a].iter().zip(&chans[b]).map(|(x, y)| x * y).collect::<Vec<_>>(), w, h, r)).collect();
    let mut av = [vec![0.0f32; n], vec![0.0f32; n], vec![0.0f32; n]];
    let mut bv = vec![0.0f32; n];
    for i in 0..n {
        let mu = [m[0][i] as f64, m[1][i] as f64, m[2][i] as f64];
        let s = |k: usize, a: usize, b: usize| mii[k][i] as f64 - mu[a] * mu[b];
        let e = eps as f64;
        let (rr, rg, rb, gg, gb, bb) = (s(0, 0, 0) + e, s(1, 0, 1), s(2, 0, 2), s(3, 1, 1) + e, s(4, 1, 2), s(5, 2, 2) + e);
        let cov = [mip[0][i] as f64 - mu[0] * mp[i] as f64, mip[1][i] as f64 - mu[1] * mp[i] as f64, mip[2][i] as f64 - mu[2] * mp[i] as f64];
        // Inverse of the symmetric 3×3 matrix.
        let i00 = gg * bb - gb * gb;
        let i01 = gb * rb - rg * bb;
        let i02 = rg * gb - gg * rb;
        let i11 = rr * bb - rb * rb;
        let i12 = rb * rg - rr * gb;
        let i22 = rr * gg - rg * rg;
        let det = rr * i00 + rg * i01 + rb * i02;
        let (a0, a1, a2) = if det.abs() < 1e-30 {
            (0.0, 0.0, 0.0)
        } else {
            (
                (i00 * cov[0] + i01 * cov[1] + i02 * cov[2]) / det,
                (i01 * cov[0] + i11 * cov[1] + i12 * cov[2]) / det,
                (i02 * cov[0] + i12 * cov[1] + i22 * cov[2]) / det,
            )
        };
        av[0][i] = a0 as f32;
        av[1][i] = a1 as f32;
        av[2][i] = a2 as f32;
        bv[i] = (mp[i] as f64 - a0 * mu[0] - a1 * mu[1] - a2 * mu[2]) as f32;
    }
    let ma: Vec<Vec<f32>> = av.iter().map(|a| box_mean(a, w, h, r)).collect();
    let mb = box_mean(&bv, w, h, r);
    (0..n).map(|i| ma[0][i] * chans[0][i] + ma[1][i] * chans[1][i] + ma[2][i] * chans[2][i] + mb[i]).collect()
}

/// Separable Gaussian blur (edge-clamped).
pub fn gaussian_blur(src: &[f32], w: usize, h: usize, sigma: f32) -> Vec<f32> {
    if sigma < 0.1 {
        return src.to_vec();
    }
    let r = (sigma * 3.0).ceil() as i64;
    let k: Vec<f32> = (-r..=r).map(|i| (-(i * i) as f32 / (2.0 * sigma * sigma)).exp()).collect();
    let s: f32 = k.iter().sum();
    let k: Vec<f32> = k.iter().map(|v| v / s).collect();
    let mut tmp = vec![0.0f32; w * h];
    for y in 0..h {
        for x in 0..w {
            let mut a = 0.0;
            for (i, kv) in k.iter().enumerate() {
                let xx = (x as i64 + i as i64 - r).clamp(0, w as i64 - 1) as usize;
                a += src[y * w + xx] * kv;
            }
            tmp[y * w + x] = a;
        }
    }
    let mut out = vec![0.0f32; w * h];
    for y in 0..h {
        for x in 0..w {
            let mut a = 0.0;
            for (i, kv) in k.iter().enumerate() {
                let yy = (y as i64 + i as i64 - r).clamp(0, h as i64 - 1) as usize;
                a += tmp[yy * w + x] * kv;
            }
            out[y * w + x] = a;
        }
    }
    out
}

/// Grey dilation (`grow`) or erosion with the octagonal element of `r` alternating
/// 3×3 square/cross steps. Masks without NaNs or negative zero use O(w*h*log(r+1))
/// work; those values retain the original comparison order. Invalid sizes return an empty buffer.
pub fn morph(src: &[f32], w: usize, h: usize, r: usize, grow: bool) -> Vec<f32> {
    morphology::morph(src, w, h, r, grow)
}

mod brush;
mod morphology;

pub use brush::{EdgeBrush, EdgeStroke, MAX_SWEPT_AREA, SIZE_RANGE as BRUSH_SIZE_RANGE, brush_surface, painted_tiles, stroke_area, swept_area};

/// Running max (or min) over a window of radius `r` (edge-clipped), van Herk / Gil–Werman:
/// three comparisons per sample whatever the radius.
fn running_extreme(src: &[f32], out: &mut [f32], r: usize, max: bool, g: &mut Vec<f32>, hb: &mut Vec<f32>) {
    let n = src.len();
    let k = 2 * r + 1;
    let f = |a: f32, b: f32| if max { a.max(b) } else { a.min(b) };
    let pad = if max { f32::NEG_INFINITY } else { f32::INFINITY };
    let m = (n + 2 * r).div_ceil(k) * k;
    g.clear();
    g.resize(m, pad);
    hb.clear();
    hb.resize(m, pad);
    let p = |j: usize| if j >= r && j < r + n { src[j - r] } else { pad };
    for j in 0..m {
        g[j] = if j % k == 0 { p(j) } else { f(g[j - 1], p(j)) };
    }
    for j in (0..m).rev() {
        hb[j] = if j % k == k - 1 || j == m - 1 { p(j) } else { f(hb[j + 1], p(j)) };
    }
    for (i, o) in out.iter_mut().enumerate() {
        *o = f(hb[i], g[i + 2 * r]);
    }
}

/// Running max (or min) over a square window of radius `r` (edge-clipped), separable.
fn max_square(src: &[f32], w: usize, h: usize, r: usize, max: bool) -> Vec<f32> {
    let (mut g, mut hb) = (Vec::new(), Vec::new());
    let mut tmp = vec![0.0f32; w * h];
    for y in 0..h {
        running_extreme(&src[y * w..(y + 1) * w], &mut tmp[y * w..(y + 1) * w], r.min(w.saturating_sub(1)), max, &mut g, &mut hb);
    }
    let mut out = vec![0.0f32; w * h];
    let (mut col, mut res) = (vec![0.0f32; h], vec![0.0f32; h]);
    for x in 0..w {
        for y in 0..h {
            col[y] = tmp[y * w + x];
        }
        running_extreme(&col, &mut res, r.min(h.saturating_sub(1)), max, &mut g, &mut hb);
        for y in 0..h {
            out[y * w + x] = res[y];
        }
    }
    out
}

/// Per-pixel transition width (pixels) of the guide's luminance: local range / local max
/// gradient over a window of radius `r` (a sharp step gives ~2, a ramp of width L gives ~L).
pub fn edge_width(img: &RgbImage, r: usize) -> Vec<f32> {
    let (w, h) = (img.w, img.h);
    let y: Vec<f32> = img.px.iter().map(|p| 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]).collect();
    let mut g = vec![0.0f32; w * h];
    for yy in 0..h {
        for xx in 0..w {
            let at = |x: usize, y2: usize| y[y2 * w + x];
            let gx = (at((xx + 1).min(w - 1), yy) - at(xx.saturating_sub(1), yy)) / 2.0;
            let gy = (at(xx, (yy + 1).min(h - 1)) - at(xx, yy.saturating_sub(1))) / 2.0;
            g[yy * w + xx] = (gx * gx + gy * gy).sqrt();
        }
    }
    let gm = max_square(&g, w, h, r, true);
    let hi = max_square(&y, w, h, r, true);
    let lo = max_square(&y, w, h, r, false);
    (0..w * h).map(|i| (hi[i] - lo[i]) / gm[i].max(1e-4)).collect()
}

/// How far `v` is on the way from the first to the second value of `ends`.
fn between((from, to): (f32, f32), v: f32) -> f32 {
    ((v - from) / (to - from)).clamp(0.0, 1.0)
}

/// Smooth on its own (#31856): rounds the corners of the mask `m` in `smoothed`, which holds `m` blurred and steepened, and
/// makes its straight edges hard again. Corners that point outwards lose coverage and inner ones gain it in the same way.
/// `smoothed` stays near soft pixels and where the outline supplies no straight segment. A shallow arc can still qualify
/// if it rasterizes to a straight segment at this scale.
fn round_corners(m: &[f32], smoothed: &mut [f32], w: usize, h: usize, p: &RefineParams) {
    let soft: Vec<f32> = m.iter().map(|v| f32::from(*v > 0.0 && *v < 1.0)).collect();
    let soft = max_square(&soft, w, h, NEAR_SOFT, true);
    if soft.iter().all(|v| *v > 0.0) {
        return;
    }
    let Some(edges) = beside_straight_edges(m, w, h) else { return };
    let sigma = p.corner_sigma();
    let blurred = gaussian_blur(m, w, h, sigma);
    let ramp = p.corner_ramp();
    let lines = Lines::new(sigma);
    for (i, out) in smoothed.iter_mut().enumerate() {
        let edge = edges[i];
        let rounded = edge.straight * (1.0 - soft[i]);
        if rounded <= 0.0 {
            continue;
        }
        let selected = m[i] >= 0.5;
        // Two branches returning to the same side can form an apex there.
        let borders = edge.border_ends[0] ^ edge.border_ends[1];
        // The coverage of the pixel's own side.
        let mut stays = between(ramp, if selected { blurred[i] } else { 1.0 - blurred[i] });
        if stays < 1.0 {
            stays = stays.max(between(STRAIGHT, lines.longest(m, w, h, i, selected, borders)));
        }
        if stays < 1.0 && borders != 0 {
            stays = stays.max(between(ramp, lines.own_side_at_border(m, w, h, i, selected, borders)));
        }
        if edge.outline.is_none() {
            // Tied outlines can keep a shared pixel sharp, but cannot round it away from either side.
            stays = stays.max(if selected { *out } else { 1.0 - *out });
        }
        let value = if selected { stays } else { 1.0 - stays };
        *out += (value - *out) * rounded;
    }
}

/// What the outline of a mask is at a pixel on it or, away from it, where it is nearest.
#[derive(Clone, Copy, Default)]
struct Edge {
    /// 1 on a straight edge, 0 on a curve, a jagged edge or a thin or small shape.
    straight: f32,
    /// The nearby buffer sides reached at each end of the outline.
    border_ends: [u8; 2],
    /// Which outline is nearest, or None when different outlines are equally close, unless they end at a common side of the
    /// buffer (see [`Edge::join`]). Outlines that a diagonal contact cuts apart around one pixel count as one (see [`Shapes`]).
    outline: Option<usize>,
}

impl Edge {
    /// The buffer sides the nearby ends of the outline reach.
    fn reached(&self) -> u8 {
        self.border_ends[0] | self.border_ends[1]
    }
    fn join(&mut self, other: Edge) {
        self.straight = self.straight.max(other.straight);
        if self.outline.is_some() && self.outline == other.outline {
            self.border_ends[0] |= other.border_ends[0];
            self.border_ends[1] |= other.border_ends[1];
        } else if self.reached() & other.reached() != 0 {
            // Two outlines that end at the same side of the buffer are the two branches of one apex there. A block can cut the
            // outline between them in two, and its identity must not decide what the pixel between them is.
            self.border_ends = [self.reached(), other.reached()];
            self.outline = self.outline.min(other.outline);
        } else {
            self.outline = None;
            self.border_ends = [0; 2];
        }
    }
}

/// Which outlines of a mask are one, and which of them are long enough to be straight.
struct Shapes {
    /// The first outline each outline is one with, by the order the outlines are walked in.
    first: Vec<usize>,
    /// The steps of each outline together with those it is one with, by the first of them.
    steps: Vec<usize>,
    /// Where the long outlines end at the sides of the buffer.
    ends: Ends,
}

impl Shapes {
    /// A first walk over the outlines of `m`. Where an outline stops at a diagonal contact, it goes on around the same pixel
    /// with another. They are the two branches of one apex there, as they are when nothing cuts them in two, and whether a
    /// block of the canvas cuts the outline further away does not change that.
    fn new(m: &[f32], w: usize, h: usize) -> Self {
        let (mut first, mut own_steps): (Vec<usize>, Vec<usize>) = (Vec::new(), Vec::new());
        let (mut resumes, mut saddles, mut open) = (std::collections::HashMap::new(), Vec::new(), Vec::new());
        walk_outlines(m, w, h, |outline| {
            let id = first.len();
            first.push(id);
            own_steps.push(outline.steps.len());
            if outline.resumes {
                resumes.insert((outline.steps[0].selected, outline.steps[0].direction), id);
            }
            if let Some(next) = outline.saddle {
                saddles.push((id, next));
            }
            if let Some(ends) = outline.ends(w, h) {
                open.push((id, ends));
            }
        });
        let find = |first: &mut Vec<usize>, mut id: usize| {
            while first[id] != id {
                first[id] = first[first[id]];
                id = first[id];
            }
            id
        };
        for (id, next) in saddles {
            if let Some(&other) = resumes.get(&(next.selected, next.direction)) {
                let (a, b) = (find(&mut first, id), find(&mut first, other));
                first[a.max(b)] = a.min(b);
            }
        }
        let mut steps = vec![0; first.len()];
        for (id, own) in own_steps.into_iter().enumerate() {
            let root = find(&mut first, id);
            first[id] = root;
            steps[root] += own;
        }
        let mut shapes = Self { first, steps, ends: Ends::new(w, h) };
        let long: Vec<_> = open.into_iter().filter(|(id, _)| shapes.long(*id)).collect();
        for (_, ends) in long {
            for (corner, sides) in ends {
                shapes.ends.add(corner, sides);
            }
        }
        shapes
    }
    /// The first outline that outline `id` is one with.
    fn of(&self, id: usize) -> usize {
        self.first[id]
    }
    /// Whether the outlines that outline `id` is one with can be straight: they have enough steps for a straight piece.
    fn long(&self, id: usize) -> bool {
        self.steps[self.first[id]] >= STRAIGHT_RUN as usize
    }
}

/// The [`Edge`] of every pixel of the hard mask `m` up to [`BESIDE`] pixels from its outline, each from the outline it is
/// nearest to: a small shape next to a straight edge so keeps its own.
fn beside_straight_edges(m: &[f32], w: usize, h: usize) -> Option<Vec<Edge>> {
    let shapes = Shapes::new(m, w, h);
    let mut edges = vec![Edge::default(); w * h];
    let mut ring = vec![usize::MAX; w * h];
    let mut last = Vec::new();
    let mut id = 0;
    walk_outlines(m, w, h, |outline| {
        let straight = outline.straightness(m, w, h);
        let long = shapes.long(id);
        let [(first_border, first_tip), (last_border, last_tip)] = match outline.ends(w, h) {
            Some(ends) if long => ends.map(|(corner, sides)| (sides, shapes.ends.tip_at(corner, sides))),
            _ => [(0, false); 2],
        };
        let shape = shapes.of(id);
        for (k, step) in outline.steps.iter().enumerate() {
            let straight = straight.get(k).copied().unwrap_or(0.0);
            let (near_first, near_last) = (k < TO_BORDER, outline.steps.len() - 1 - k < TO_BORDER);
            let mut border_ends = [if near_first { first_border } else { 0 }, if near_last { last_border } else { 0 }];
            // The other branch of a tip ends right beside this end, so the outline cannot go on past the side there.
            if near_first && first_tip {
                border_ends[1] |= first_border;
            }
            if near_last && last_tip {
                border_ends[0] |= last_border;
            }
            let edge = Edge { straight, border_ends, outline: Some(shape) };
            for side in [step.selected, step.other(w)] {
                if ring[side] == 0 {
                    edges[side].join(edge);
                } else {
                    edges[side] = edge;
                    ring[side] = 0;
                    last.push(side);
                }
            }
        }
        id += 1;
    });
    if edges.iter().all(|edge| edge.straight <= 0.0) {
        return None;
    }
    // Propagate from the nearest transitions, staying on the same side of the mask. A shared
    // pixel carries the tie forward, so neither outline can lend border evidence to the other.
    for distance in 1..=BESIDE {
        let mut next = Vec::new();
        for &i in &last {
            let (x, y, edge) = (i % w, i / w, edges[i]);
            let neighbors = [(x > 0, i.wrapping_sub(1)), (x + 1 < w, i + 1), (y > 0, i.wrapping_sub(w)), (y + 1 < h, i + w)];
            for (inside, j) in neighbors {
                if !inside || (m[i] >= 0.5) != (m[j] >= 0.5) {
                    continue;
                }
                if ring[j] == usize::MAX {
                    ring[j] = distance;
                    edges[j] = edge;
                    next.push(j);
                } else if ring[j] == distance {
                    edges[j].join(edge);
                }
            }
        }
        if next.is_empty() {
            break;
        }
        last = next;
    }
    Some(edges)
}

/// The buffer sides beyond a sample (left, right, top, bottom).
fn outside(x: isize, y: isize, w: usize, h: usize) -> u8 {
    u8::from(x < 0) | (u8::from(x >= w as isize) << 1) | (u8::from(y < 0) << 2) | (u8::from(y >= h as isize) << 3)
}

/// One step of an outline: the side of a selected pixel towards one that is not, walked with the selected one on the right.
#[derive(Clone, Copy)]
struct Step {
    selected: usize,
    /// 0 to the right along the top side, 1 down the right side, 2 to the left along the bottom side, 3 up the left side.
    direction: u8,
}

impl Step {
    fn delta(self) -> (isize, isize) {
        [(1, 0), (0, 1), (-1, 0), (0, -1)][usize::from(self.direction)]
    }
    /// The pixel on the left, which is not selected.
    fn other(self, w: usize) -> usize {
        match self.direction {
            0 => self.selected - w,
            1 => self.selected + 1,
            2 => self.selected + w,
            _ => self.selected - 1,
        }
    }
    /// The pixel corner the step starts at.
    fn start(self, w: usize) -> (isize, isize) {
        let (x, y) = ((self.selected % w) as isize, (self.selected / w) as isize);
        [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)][usize::from(self.direction)]
    }
}

/// The pixel corners on each side of the buffer (left, right, top, bottom) where an outline that can be straight ends. A
/// shorter one, such as a speck, is no other branch of a tip.
struct Ends([Vec<bool>; 4]);

impl Ends {
    fn new(w: usize, h: usize) -> Self {
        Self([vec![false; h + 1], vec![false; h + 1], vec![false; w + 1], vec![false; w + 1]])
    }
    /// The index of the side and the place of the pixel corner `(x, y)` along it.
    fn place((x, y): (isize, isize), side: u8) -> Option<(usize, usize)> {
        let along = match side {
            0b0001 | 0b0010 => y,
            0b0100 | 0b1000 => x,
            _ => return None,
        };
        Some((side.trailing_zeros() as usize, usize::try_from(along).ok()?))
    }
    fn add(&mut self, corner: (isize, isize), side: u8) {
        if let Some(end) = Self::place(corner, side).and_then(|(side, along)| self.0[side].get_mut(along)) {
            *end = true;
        }
    }
    /// Whether an outline ends at the pixel corner `(x, y)` on the buffer `side` and another one within [`TIP`] pixels along it.
    fn tip_at(&self, corner: (isize, isize), side: u8) -> bool {
        let Some((index, at)) = Self::place(corner, side) else { return false };
        let ends = |along: Option<usize>| along.and_then(|along| self.0[index].get(along)).copied().unwrap_or(false);
        (1..=TIP as usize).any(|d| ends(at.checked_add(d)) || ends(at.checked_sub(d)))
    }
}

/// A connected outline of the hard mask, split at diagonal contacts and at the buffer border.
struct Outline {
    steps: Vec<Step>,
    closed: bool,
    /// Where the outline stops at a diagonal contact, the step that goes on around the same pixel. It starts another outline.
    saddle: Option<Step>,
    /// Whether the outline starts where another one stopped at a diagonal contact.
    resumes: bool,
}

/// The outlines of the hard mask `m`. The border of the buffer is none: the mask goes on there.
fn walk_outlines(m: &[f32], w: usize, h: usize, mut visit: impl FnMut(&Outline)) {
    let on = |x: isize, y: isize| {
        let inside = (0..w as isize).contains(&x) && (0..h as isize).contains(&y);
        inside.then(|| m[y as usize * w + x as usize] >= 0.5)
    };
    let is_step = |i: usize, direction: u8| {
        let (x, y) = ((i % w) as isize, (i / w) as isize);
        let (dx, dy) = [(0, -1), (1, 0), (0, 1), (-1, 0)][usize::from(direction)];
        on(x, y) == Some(true) && on(x + dx, y + dy) == Some(false)
    };
    // Stop at a saddle where two boundaries touch diagonally. This separates them for both
    // mask polarities, so tracing a hole cannot connect outlines that tracing a shape separates.
    // The step that goes on around the same pixel where `after` stops at a saddle.
    let turn = |step: Step| Step { direction: (step.direction + 1) % 4, ..step };
    let after = |step: Step| {
        let ((x, y), (dx, dy)) = (((step.selected % w) as isize, (step.selected / w) as isize), step.delta());
        let ahead = on(x + dx, y + dy)?;
        // The pixel ahead on the left, one to the left of the walking direction.
        let (lx, ly) = (x + dx + dy, y + dy - dx);
        let ahead_left = on(lx, ly) == Some(true);
        if !ahead {
            return (!ahead_left).then_some(turn(step));
        }
        let at = |x: isize, y: isize| y as usize * w + x as usize;
        Some(if ahead_left {
            Step { selected: at(lx, ly), direction: (step.direction + 3) % 4 }
        } else {
            Step { selected: at(x + dx, y + dy), direction: step.direction }
        })
    };
    let mut walked = vec![0u8; w * h];
    let mut outline = Outline { steps: Vec::new(), closed: false, saddle: None, resumes: false };
    let mut walk = |first: Step, resumes: bool| {
        outline.steps.clear();
        outline.resumes = resumes;
        outline.closed = false;
        outline.saddle = None;
        let mut step = Some(first);
        while let Some(at) = step {
            let bit = 1u8 << at.direction;
            if walked[at.selected] & bit != 0 {
                outline.closed = true;
                break;
            }
            walked[at.selected] |= bit;
            outline.steps.push(at);
            step = after(at);
            if step.is_none() {
                // At a saddle the pixel ahead is not selected and the one ahead on the left is.
                let ((x, y), (dx, dy)) = (((at.selected % w) as isize, (at.selected / w) as isize), at.delta());
                outline.saddle = (on(x + dx, y + dy) == Some(false) && on(x + dx + dy, y + dy - dx) == Some(true)).then(|| turn(at));
            }
        }
        if !outline.steps.is_empty() {
            visit(&outline);
        }
    };
    // Start open outlines at a buffer side or a saddle before walking closed outlines.
    let mut remaining = Vec::new();
    for i in 0..w * h {
        for direction in 0..4 {
            if !is_step(i, direction) {
                continue;
            }
            let step = Step { selected: i, direction };
            let ((x, y), (dx, dy)) = (((i % w) as isize, (i / w) as isize), step.delta());
            let behind = on(x - dx, y - dy);
            let behind_left = on(x - dx + dy, y - dy - dx);
            let resumes = behind == Some(false) && behind_left == Some(true);
            if behind.is_none() || resumes {
                walk(step, resumes);
            } else {
                remaining.push(step);
            }
        }
    }
    for step in remaining {
        walk(step, false);
    }
}

impl Outline {
    /// The pixel corners at the two ends of an open outline and the buffer sides they lie on.
    fn ends(&self, w: usize, h: usize) -> Option<[((isize, isize), u8); 2]> {
        if self.closed {
            return None;
        }
        let border = |(x, y): (isize, isize)| outside(x - 1, y - 1, w, h) | outside(x, y, w, h);
        let first = self.steps[0].start(w);
        let last = self.steps[self.steps.len() - 1];
        let ((end_x, end_y), (dx, dy)) = (last.start(w), last.delta());
        let end = (end_x + dx, end_y + dy);
        Some([first, end].map(|corner| (corner, border(corner))))
    }

    /// How straight the outline is at each step: the best of the pieces of [`STRAIGHT_RUN`] length the step is in, for those
    /// that stay in their line for [`BEYOND`] steps on both sides, or end there, or turn away in a corner.
    fn straightness(&self, m: &[f32], w: usize, h: usize) -> Vec<f32> {
        let n = self.steps.len();
        if n < STRAIGHT_RUN as usize {
            return Vec::new();
        }
        let mut straight = vec![0.0f32; n];
        let (mut piece, mut beyond) = (Vec::new(), Vec::new());
        for first in 0..n {
            let Some(len) = self.piece(first, &mut piece) else { continue };
            let bend = bend(&piece);
            let mut score = 1.0 - bend.excess_beyond(BENT);
            for tail in [false, true] {
                if score > 0.0 {
                    score = score.min(self.goes_on(first, len, tail, &bend, &piece, &mut beyond));
                }
            }
            if score > 0.0 {
                score *= between(DEEP_SHARE, self.deep_share(first, len, bend.along, m, w, h));
            }
            if score > 0.0 {
                for k in first..first + len {
                    straight[k % n] = straight[k % n].max(score);
                }
            }
        }
        straight
    }

    /// The pixel corners of the piece of [`STRAIGHT_RUN`] length from step `first` on, and its number of steps. None where the
    /// outline ends before, or goes back, as it does around noise, teeth and corners.
    fn piece(&self, first: usize, corners: &mut Vec<(f32, f32)>) -> Option<usize> {
        corners.clear();
        let (mut x, mut y, mut seen) = (0isize, 0isize, 0u8);
        corners.push((0.0, 0.0));
        for k in 0..self.steps.len() {
            let step = match self.steps.get(first + k) {
                Some(step) => step,
                None if self.closed => &self.steps[first + k - self.steps.len()],
                None => return None,
            };
            seen |= 1 << step.direction;
            if seen & 0b0101 == 0b0101 || seen & 0b1010 == 0b1010 {
                return None;
            }
            let (dx, dy) = step.delta();
            (x, y) = (x + dx, y + dy);
            corners.push((x as f32, y as f32));
            if (x * x + y * y) as f32 >= STRAIGHT_RUN * STRAIGHT_RUN {
                return Some(k + 1);
            }
        }
        None
    }

    /// How far the outline stays in the line of the piece of `len` steps from `first` on, beyond its start (`tail` false) or its
    /// end, for [`BEYOND`] steps: 1 where it does, where it ends, or where it turns away in a corner, 0 where it bends away
    /// gradually, as the top of a large circle does. `corners` are those of the piece.
    fn goes_on(&self, first: usize, len: usize, tail: bool, line: &Bend, corners: &[(f32, f32)], beyond: &mut Vec<(f32, f32)>) -> f32 {
        let n = self.steps.len();
        // A closed outline must not run into itself from both sides.
        let reach = if self.closed { BEYOND.min((n - len) / 2) } else { BEYOND };
        beyond.clear();
        let (mut x, mut y) = if tail { corners[len] } else { corners[0] };
        for k in 0..reach {
            let at = if tail { (first + len + k) as isize } else { first as isize - 1 - k as isize };
            let at = if self.closed { at.rem_euclid(n as isize) } else { at };
            let Some(step) = usize::try_from(at).ok().and_then(|at| self.steps.get(at)) else { break };
            let (dx, dy) = step.delta();
            (x, y) = if tail { (x + dx as f32, y + dy as f32) } else { (x - dx as f32, y - dy as f32) };
            beyond.push((x, y));
        }
        if beyond.is_empty() {
            return 1.0;
        }
        let side = |(x, y): (f32, f32)| y * line.along.0 - x * line.along.1;
        let left = beyond.iter().map(|c| (line.band.0 - side(*c)).max(side(*c) - line.band.1)).fold(0.0, f32::max);
        if left >= TURN {
            return 1.0;
        }
        let mut all = corners.to_vec();
        all.extend_from_slice(beyond);
        1.0 - bend(&all).excess_beyond(BENT)
    }

    /// The share of the piece of `len` steps from `first` on whose two sides go on for [`DEEP`] pixels, straight away from its
    /// direction `along`. The border of the buffer ends nothing.
    fn deep_share(&self, first: usize, len: usize, along: (f32, f32), m: &[f32], w: usize, h: usize) -> f32 {
        // To the right of the walking direction, where the selected side is.
        let normal = (-along.1, along.0);
        let goes_on = |step: Step, sign: f32| {
            let (x, y) = step.start(w);
            let (dx, dy) = step.delta();
            let middle = (x as f32 + dx as f32 / 2.0, y as f32 + dy as f32 / 2.0);
            // The first pixels may still belong to a step of the edge.
            (2..=DEEP).all(|t| {
                let at = |v: f32, n: f32| (v + sign * n * t as f32).floor();
                let (x, y) = (at(middle.0, normal.0), at(middle.1, normal.1));
                let inside = x >= 0.0 && y >= 0.0 && x < w as f32 && y < h as f32;
                !inside || (m[y as usize * w + x as usize] >= 0.5) == (sign > 0.0)
            })
        };
        let (mut asked, mut deep) = (0u32, 0u32);
        for k in (first..first + len).step_by(3) {
            let step = self.steps[k % self.steps.len()];
            asked += 1;
            deep += u32::from(goes_on(step, 1.0) && goes_on(step, -1.0));
        }
        deep as f32 / asked as f32
    }
}

/// How a piece of outline lies around its line.
struct Bend {
    /// The width of the band its corners take up.
    width: f32,
    /// The direction of the line, one pixel long, from the first corner to the last.
    along: (f32, f32),
    /// Where the corners lie across the line: the lowest and the highest of `y * along.0 - x * along.1`.
    band: (f32, f32),
}

impl Bend {
    /// How far the band is wider than one pixel projected across the line, as a share from 0 to 1 of the span of `ends`.
    fn excess_beyond(&self, ends: (f32, f32)) -> f32 {
        between(ends, self.width - (self.along.0.abs() + self.along.1.abs()))
    }
}

/// The corners on the convex hull of `corners`, in order around it.
fn hull(corners: &[(f32, f32)]) -> Vec<(f32, f32)> {
    let mut sorted = corners.to_vec();
    sorted.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.total_cmp(&b.1)));
    sorted.dedup();
    if sorted.len() < 3 {
        return sorted;
    }
    let turn = |o: (f32, f32), a: (f32, f32), b: (f32, f32)| (a.0 - o.0) * (b.1 - o.1) - (a.1 - o.1) * (b.0 - o.0);
    let mut hull: Vec<(f32, f32)> = Vec::with_capacity(sorted.len() + 1);
    // The lower half from left to right, then the upper half back.
    let half = |corner: (f32, f32), least: usize, hull: &mut Vec<(f32, f32)>| {
        while hull.len() >= least && turn(hull[hull.len() - 2], hull[hull.len() - 1], corner) <= 0.0 {
            hull.pop();
        }
        hull.push(corner);
    };
    for corner in &sorted {
        half(*corner, 2, &mut hull);
    }
    let lower = hull.len() + 1;
    for corner in sorted.iter().rev().skip(1) {
        half(*corner, lower, &mut hull);
    }
    hull.pop();
    hull
}

/// The line that fits `corners` best, and the band around it. The direction is the one in which the band is the narrowest next
/// to the width of a pixel: the least squares line, or the direction of a side of the hull of the corners. A straight edge
/// with few steps in a piece has its corners unevenly spread, and the least squares line then leaves its direction.
fn bend(corners: &[(f32, f32)]) -> Bend {
    let n = corners.len() as f32;
    let sum = corners.iter().fold((0.0, 0.0), |sum, c| (sum.0 + c.0, sum.1 + c.1));
    let mean = (sum.0 / n, sum.1 / n);
    let (mut xx, mut xy, mut yy) = (0.0f32, 0.0f32, 0.0f32);
    for (x, y) in corners.iter().map(|c| (c.0 - mean.0, c.1 - mean.1)) {
        (xx, xy, yy) = (xx + x * x, xy + x * y, yy + y * y);
    }
    let (first, last) = (corners[0], corners[corners.len() - 1]);
    let across =
        |(sin, cos): (f32, f32)| corners.iter().map(|(x, y)| y * cos - x * sin).fold((f32::INFINITY, f32::NEG_INFINITY), |(lo, hi), v| (lo.min(v), hi.max(v)));
    let bend = |(sin, cos): (f32, f32)| {
        let sign = if (last.0 - first.0) * cos + (last.1 - first.1) * sin < 0.0 { -1.0 } else { 1.0 };
        let (lo, hi) = across((sin, cos));
        Bend { width: hi - lo, along: (cos * sign, sin * sign), band: if sign > 0.0 { (lo, hi) } else { (-hi, -lo) } }
    };
    let excess = |bend: &Bend| bend.width - (bend.along.0.abs() + bend.along.1.abs());
    let mut best = bend((0.5 * (2.0 * xy).atan2(xx - yy)).sin_cos());
    let hull = hull(corners);
    for (i, a) in hull.iter().enumerate() {
        let b = hull[(i + 1) % hull.len()];
        let length = (b.0 - a.0).hypot(b.1 - a.1);
        if length > 0.0 {
            let candidate = bend(((b.1 - a.1) / length, (b.0 - a.0) / length));
            if excess(&candidate) < excess(&best) {
                best = candidate;
            }
        }
    }
    best
}

/// Lines through a pixel in eight directions, weighted like a Gaussian from the pixel outwards.
struct Lines {
    /// The steps of each direction, nearest first: both ends of a step have the same weight.
    steps: Vec<Vec<(isize, isize, f32)>>,
    centre: f32,
    /// The Gaussian by the distance from the pixel, in one direction; both directions add up to 1.
    weights: Vec<f32>,
}

impl Lines {
    fn new(sigma: f32) -> Self {
        let reach = (3.0 * sigma).ceil() as i32;
        let weight = |i: i32| (-(i * i) as f32 / (2.0 * sigma * sigma)).exp();
        let total: f32 = (-reach..=reach).map(weight).sum();
        // Look along at most one straight outline segment. A short side can have strong
        // directional support even when the larger corner blur reaches past both its ends.
        let line_reach = reach.min((STRAIGHT_RUN / 2.0) as i32);
        let line_total: f32 = (-line_reach..=line_reach).map(weight).sum();
        let steps = (0..8)
            .map(|d| {
                let (sin, cos) = (std::f32::consts::PI * d as f32 / 8.0).sin_cos();
                (1..=line_reach).map(|i| ((i as f32 * cos).round() as isize, (i as f32 * sin).round() as isize, weight(i) / line_total)).collect()
            })
            .collect();
        Self { steps, centre: 1.0 / line_total, weights: (0..=reach).map(|i| weight(i) / total).collect() }
    }

    /// The blurred share of pixel `i`'s own side where the blur reaches over the border of the hard mask `m`, else 0. The
    /// outline continues only across the sides it actually reaches. Across those sides, reflect the opposite coverage.
    fn own_side_at_border(&self, m: &[f32], w: usize, h: usize, i: usize, selected: bool, borders: u8) -> f32 {
        let (x, y) = ((i % w) as isize, (i / w) as isize);
        let reach = self.weights.len() as isize - 1;
        let window_borders = outside(x - reach, y - reach, w, h) | outside(x + reach, y + reach, w, h);
        if window_borders & borders == 0 {
            return 0.0;
        }
        let own = |x: isize, y: isize| (m[y as usize * w + x as usize] >= 0.5) == selected;
        let mut share = 0.0;
        let mut total = 0.0;
        for dy in -reach..=reach {
            let mut row = 0.0;
            let mut weight = 0.0;
            for dx in -reach..=reach {
                let beyond = outside(x + dx, y + dy, w, h);
                let opposite = outside(x - dx, y - dy, w, h);
                // Near a canvas corner, omit pairs that would require guessing across an
                // unrelated side, or pairs with neither sample in the canvas.
                if (beyond | opposite) & !borders != 0 || beyond != 0 && opposite != 0 {
                    continue;
                }
                let wx = self.weights[dx.unsigned_abs()];
                weight += wx;
                let sample_is_own = if beyond == 0 { own(x + dx, y + dy) } else { !own(x - dx, y - dy) };
                if sample_is_own {
                    row += wx;
                }
            }
            let wy = self.weights[dy.unsigned_abs()];
            share += row * wy;
            total += weight * wy;
        }
        share / total
    }

    /// The largest share of a line through pixel `i` of the hard mask `m` that lies on the pixel's own side, up to the
    /// share that makes a straight edge. Samples beyond a side the outline reaches can support the line.
    fn longest(&self, m: &[f32], w: usize, h: usize, i: usize, selected: bool, borders: u8) -> f32 {
        let (x, y) = ((i % w) as isize, (i / w) as isize);
        let own = |dx: isize, dy: isize| {
            if outside(x + dx, y + dy, w, h) & !borders != 0 {
                return false;
            }
            let (x, y) = ((x + dx).clamp(0, w as isize - 1), (y + dy).clamp(0, h as isize - 1));
            (m[y as usize * w + x as usize] >= 0.5) == selected
        };
        let mut longest = 0.0f32;
        for steps in &self.steps {
            let share: f32 = steps.iter().map(|(dx, dy, weight)| weight * f32::from(u8::from(own(*dx, *dy)) + u8::from(own(-dx, -dy)))).sum();
            longest = longest.max(share + self.centre);
            if longest >= STRAIGHT.1 {
                break;
            }
        }
        longest
    }
}


/// Refines a soft mask buffer `m` (`w × h`) with `img` as guide (required when `radius > 0`).
pub fn refine_buffer(img: Option<&RgbImage>, m: &[f32], w: usize, h: usize, p: &RefineParams) -> Vec<f32> {
    refine_buffer_with(img, m, w, h, p, None)
}

/// The Refine Edge Brush over one buffer: signed coverage (`w × h`, see [`EdgeBrush`]) and the
/// box radius of its colour estimate.
#[derive(Clone, Copy)]
struct BrushBuf<'a> {
    v: &'a [f32],
    window: usize,
}

fn refine_buffer_with(img: Option<&RgbImage>, m: &[f32], w: usize, h: usize, p: &RefineParams, brush: Option<BrushBuf>) -> Vec<f32> {
    let mut a = m.to_vec();
    if let (true, Some(img)) = (p.uses_image(), img) {
        let bin: Vec<bool> = m.iter().map(|v| *v >= 0.5).collect();
        let mut boundary = vec![false; w * h];
        let mut any = false;
        for y in 0..h {
            for x in 0..w {
                let i = y * w + x;
                let v = bin[i];
                let diff = (x > 0 && bin[i - 1] != v) || (x + 1 < w && bin[i + 1] != v) || (y > 0 && bin[i - w] != v) || (y + 1 < h && bin[i + w] != v);
                boundary[i] = diff;
                any |= diff;
            }
        }
        if any {
            let dist = edt(&boundary, w, h);
            let r = p.gf_radius();
            let q = guided_filter_color(img, m, r, EPS);
            let widths = p.smart_radius.then(|| edge_width(img, r));
            for i in 0..w * h {
                let reff = match &widths {
                    Some(wd) => wd[i].clamp(1.5, p.radius.max(1.5)),
                    None => p.radius,
                };
                let mut wgt = (reff + 1.0 - dist[i]).clamp(0.0, 1.0);
                // Restored by the brush: the original edge.
                if let Some(b) = brush.and_then(|b| b.v.get(i)).filter(|b| **b < 0.0) {
                    wgt *= 1.0 + b;
                }
                if wgt > 0.0 {
                    a[i] = m[i] + (q[i].clamp(0.0, 1.0) - m[i]) * wgt;
                }
            }
        }
    }
    // Added by the brush: coverage estimated from the image.
    if let (Some(b), Some(img)) = (brush.filter(|b| b.v.iter().any(|v| *v > 0.0)), img) {
        let est = brush::estimate(img, m, b.v, w, h, b.window);
        for ((ai, ei), bi) in a.iter_mut().zip(&est).zip(b.v) {
            if *bi > 0.0 {
                *ai += (ei - *ai) * bi;
            }
        }
    }
    let ss = p.smooth_sigma();
    if p.smooths() {
        let hard = p.smooth_only().then(|| a.clone());
        a = gaussian_blur(&a, w, h, ss);
        let gain = 1.0 + ss;
        for v in &mut a {
            *v = ((*v - 0.5) * gain + 0.5).clamp(0.0, 1.0);
        }
        if let Some(hard) = hard {
            round_corners(&hard, &mut a, w, h, p);
        }
    }
    a = gaussian_blur(&a, w, h, p.feather_sigma());
    if p.contrast > 0.0 {
        let gain = 1.0 / (1.0 - 0.99 * p.contrast.clamp(0.0, 100.0) / 100.0);
        for v in &mut a {
            *v = ((*v - 0.5) * gain + 0.5).clamp(0.0, 1.0);
        }
    }
    let k = p.shift_odds();
    if (k - 1.0).abs() >= 1.0e-6 {
        for v in &mut a {
            *v = shift_coverage(*v, k);
        }
    }
    a
}

/// Shift Edge on one coverage value: its odds times `k`. 0 and 1 stay exact.
fn shift_coverage(v: f32, k: f32) -> f32 {
    let v = v.clamp(0.0, 1.0);
    if v <= 0.0 || v >= 1.0 {
        return v;
    }
    let shifted = k * v / (k * v + (1.0 - v));
    if shifted.is_finite() { shifted.clamp(0.0, 1.0) } else { v }
}

/// Most pixels one refine should cover. Its result is a dense [`Region`] over [`refine_area`]
/// (about two bytes a pixel while it is assembled), so callers refuse a larger refine up front
/// rather than allocate it: 2³⁰ pixels, a 32k × 32k selection.
pub const MAX_REFINE_AREA: u64 = 1 << 30;

/// The area [`refine_mask`] and [`refine_mask_brushed`] compute and allocate their result over:
/// `content` grown by how far `p` can spread it, plus where `brush` adds, within `canvas`. Empty
/// when `content` misses the canvas.
pub fn refine_area(content: Rect, canvas: Rect, p: &RefineParams, brush: Option<&EdgeBrush>) -> Rect {
    let content = content.intersect(&canvas);
    if content.is_empty() {
        return Rect::EMPTY;
    }
    content.inflate(p.spread()).union(&brush.map_or(Rect::EMPTY, EdgeBrush::added_bounds)).intersect(&canvas)
}

/// Refines a selection mask. `mask(r)` returns coverage over `r` (row-major); `content` bounds
/// its non-zero pixels; the result is clipped to `canvas`. `sampler` supplies the guide image
/// (only read when `radius > 0`). Returns `None` when nothing remains selected.
pub fn refine_mask(sampler: &dyn Sampler, mask: &(dyn Fn(Rect) -> Vec<f32> + Sync), content: Rect, canvas: Rect, p: &RefineParams) -> Option<Region> {
    refine_mask_with(sampler, mask, content, canvas, p, None)
}

/// [`refine_mask`] with the Refine Edge Brush: where `brush` adds, coverage comes from the image
/// (the area can reach beyond the edge-detection band); where it restores, the original edge
/// stays. The sampler is read wherever the brush adds, whatever the radius.
pub fn refine_mask_brushed(
    sampler: &dyn Sampler,
    mask: &(dyn Fn(Rect) -> Vec<f32> + Sync),
    content: Rect,
    canvas: Rect,
    p: &RefineParams,
    brush: Option<&EdgeBrush>,
) -> Option<Region> {
    refine_mask_with(sampler, mask, content, canvas, p, brush)
}

fn refine_mask_with(
    sampler: &dyn Sampler,
    mask: &(dyn Fn(Rect) -> Vec<f32> + Sync),
    content: Rect,
    canvas: Rect,
    p: &RefineParams,
    brush: Option<&EdgeBrush>,
) -> Option<Region> {
    let bbox = refine_area(content, canvas, p, brush);
    if bbox.is_empty() {
        return None;
    }
    let halo = p.halo() + brush.map_or(0, |b| i32::try_from(b.window() * 4).unwrap_or(i32::MAX));
    let mut tiles = Vec::new();
    let mut y = bbox.y0;
    while y < bbox.y1 {
        let mut x = bbox.x0;
        while x < bbox.x1 {
            tiles.push(Rect::new(x, y, (x + TILE).min(bbox.x1), (y + TILE).min(bbox.y1)));
            x += TILE;
        }
        y += TILE;
    }
    let run = |t: &Rect| -> (Rect, Vec<u8>) {
        let r = t.inflate(halo).intersect(&canvas);
        let m = mask(r);
        let (rw, rh) = (r.width() as usize, r.height() as usize);
        let first = m.first().copied().unwrap_or(0.0);
        let q = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
        let (cx, cy, cw, ch) = ((t.x0 - r.x0) as usize, (t.y0 - r.y0) as usize, t.width() as usize, t.height() as usize);
        let core = |buf: &[f32]| -> Vec<u8> {
            let mut out = Vec::with_capacity(cw * ch);
            for yy in 0..ch {
                out.extend(buf[(cy + yy) * rw + cx..(cy + yy) * rw + cx + cw].iter().map(|v| q(*v)));
            }
            out
        };
        let painted = brush.filter(|b| !b.bounds().intersect(&r).is_empty()).map(|b| b.read(r));
        let adds = painted.as_ref().is_some_and(|v| v.iter().any(|v| *v > 0.0));
        if !adds && (first == 0.0 || first == 1.0) && m.iter().all(|v| *v == first) {
            return (*t, vec![q(first); cw * ch]);
        }
        let img = (p.uses_image() || adds).then(|| sampler.rgb(r));
        let bb = match (&painted, brush) {
            (Some(v), Some(b)) => Some(BrushBuf { v, window: b.window() }),
            _ => None,
        };
        let out = refine_buffer_with(img.as_ref(), &m, rw, rh, p, bb);
        (*t, core(&out))
    };
    #[cfg(not(target_arch = "wasm32"))]
    let results: Vec<(Rect, Vec<u8>)> = {
        use rayon::prelude::*;
        tiles.par_iter().map(run).collect()
    };
    #[cfg(target_arch = "wasm32")]
    let results: Vec<(Rect, Vec<u8>)> = tiles.iter().map(run).collect();
    let bw = bbox.width() as usize;
    let mut out = vec![0u8; bw * bbox.height() as usize];
    for (t, data) in results {
        let cw = t.width() as usize;
        for (yy, row) in data.chunks_exact(cw).enumerate() {
            let o = ((t.y0 - bbox.y0) as usize + yy) * bw + (t.x0 - bbox.x0) as usize;
            out[o..o + cw].copy_from_slice(row);
        }
    }
    crate::segment::trim_region(Region { bbox, mask: out })
}

/// A mask reader over a [`Region`] (zero outside its box).
pub fn region_reader(reg: &Region) -> impl Fn(Rect) -> Vec<f32> + Sync + '_ {
    move |r: Rect| {
        let mut v = Vec::with_capacity(r.width() as usize * r.height() as usize);
        for y in r.y0..r.y1 {
            for x in r.x0..r.x1 {
                v.push(reg.at(x, y));
            }
        }
        v
    }
}

/// A mask reader over a selection surface (channel 0).
pub fn surface_reader(s: &Surface) -> impl Fn(Rect) -> Vec<f32> + Sync + '_ {
    move |r: Rect| crate::selection::mask_from_surface(Some(s), r)
}

/// GRAY8 surface (default 0) holding a region's coverage (a selection or a layer mask).
pub fn region_surface(reg: &Region) -> Surface {
    let mut s = Surface::from_interleaved(PixelFormat::GRAY8, reg.bbox, &reg.mask);
    s.prune();
    s
}

fn tiles_of(area: Rect) -> Vec<Rect> {
    let mut tiles = Vec::new();
    let mut y = area.y0;
    while y < area.y1 {
        let mut x = area.x0;
        while x < area.x1 {
            tiles.push(Rect::new(x, y, (x + TILE).min(area.x1), (y + TILE).min(area.y1)));
            x += TILE;
        }
        y += TILE;
    }
    tiles
}

fn par_tiles<T: Send>(tiles: &[Rect], f: impl Fn(&Rect) -> Option<T> + Sync + Send) -> Vec<T> {
    #[cfg(not(target_arch = "wasm32"))]
    {
        use rayon::prelude::*;
        tiles.par_iter().filter_map(f).collect()
    }
    #[cfg(target_arch = "wasm32")]
    {
        tiles.iter().filter_map(f).collect()
    }
}

/// Decontaminates colours in the soft fringe of `alpha`: each fringe pixel moves towards the
/// average colour of nearby fully selected pixels (normalised convolution with a box of radius
/// `max(radius, 3)`, widened ×4 where no such pixel is near), by `amount`% scaled by its
/// transparency. Works in the surface's own colour channels (any model / depth).
pub fn decontaminate(src: &Surface, alpha: &Region, radius: f32, amount: f32) -> Surface {
    let fmt = src.format();
    let n = fmt.channels();
    let nc = n - fmt.alpha as usize;
    let rad = radius.max(3.0).ceil() as usize;
    let halo = (rad * 4) as i32;
    let amount = amount.clamp(0.0, 100.0) / 100.0;
    let soft = |a: f32| a > 0.02 && a < 0.98;
    let results = par_tiles(&tiles_of(alpha.bbox), |t| {
        if !(t.y0..t.y1).any(|y| (t.x0..t.x1).any(|x| soft(alpha.at(x, y)))) {
            return None;
        }
        let r = t.inflate(halo);
        let (rw, rh) = (r.width() as usize, r.height() as usize);
        let mut px = Vec::new();
        src.read_region_into(r, &mut px);
        let al: Vec<f32> = (r.y0..r.y1).flat_map(|y| (r.x0..r.x1).map(move |x| alpha.at(x, y))).collect();
        let wts: Vec<f32> = (0..rw * rh).map(|i| if al[i] >= 0.98 { if fmt.alpha { px[i * n + n - 1] } else { 1.0 } } else { 0.0 }).collect();
        let den = box_mean(&wts, rw, rh, rad);
        let den2 = box_mean(&wts, rw, rh, rad * 4);
        let mut nums = Vec::with_capacity(nc);
        for c in 0..nc {
            let v: Vec<f32> = (0..rw * rh).map(|i| wts[i] * px[i * n + c]).collect();
            nums.push((box_mean(&v, rw, rh, rad), box_mean(&v, rw, rh, rad * 4)));
        }
        let (cx, cy, cw, ch) = ((t.x0 - r.x0) as usize, (t.y0 - r.y0) as usize, t.width() as usize, t.height() as usize);
        let mut out = Vec::with_capacity(cw * ch * n);
        for yy in 0..ch {
            for xx in 0..cw {
                let i = (cy + yy) * rw + cx + xx;
                let a = al[i];
                let k = if soft(a) { amount * ((1.0 - a) * 4.0).clamp(0.0, 1.0) } else { 0.0 };
                for c in 0..n {
                    let v = px[i * n + c];
                    if c >= nc || k == 0.0 {
                        out.push(v);
                        continue;
                    }
                    let f = if den[i] > 1e-4 {
                        nums[c].0[i] / den[i]
                    } else if den2[i] > 1e-4 {
                        nums[c].1[i] / den2[i]
                    } else {
                        v
                    };
                    out.push(v + (f - v) * k);
                }
            }
        }
        Some((*t, out))
    });
    let mut out = src.clone();
    for (t, data) in results {
        out.write_region(t, &data);
    }
    out
}

/// The pixels of `src` with their alpha multiplied by `alpha` (zero outside its box); the result
/// has an alpha channel even if `src` does not.
pub fn masked_copy(src: &Surface, alpha: &Region) -> Surface {
    let fmt = src.format();
    let n = fmt.channels();
    let out_fmt = PixelFormat { alpha: true, ..fmt };
    let m = out_fmt.channels();
    let results = par_tiles(&tiles_of(alpha.bbox), |t| {
        let mut px = Vec::new();
        src.read_region_into(*t, &mut px);
        let mut out = Vec::with_capacity(t.width() as usize * t.height() as usize * m);
        let mut any = false;
        let mut i = 0;
        for y in t.y0..t.y1 {
            for x in t.x0..t.x1 {
                let a = alpha.at(x, y);
                let p = &px[i * n..(i + 1) * n];
                out.extend_from_slice(&p[..m - 1]);
                let sa = if fmt.alpha { p[n - 1] } else { 1.0 };
                out.push(sa * a);
                any |= sa * a > 0.0;
                i += 1;
            }
        }
        any.then_some((*t, out))
    });
    let mut out = Surface::new(out_fmt);
    for (t, data) in results {
        out.write_region(t, &data);
    }
    out.prune();
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::segment::ImageSampler;
    use photocraft_color::SampleType;

    /// Horizontal blend from `a` (left) to `b` (right) across a Gaussian-blurred edge at x = 40.
    fn blurred_edge(w: usize, h: usize, sigma: f32) -> (RgbImage, Vec<f32>) {
        let (a, b) = ([0.9f32, 0.8, 0.2], [0.1f32, 0.2, 0.6]);
        // True foreground fraction (a = foreground) = 1 − Φ((x − 40) / σ).
        let erf = |x: f32| {
            let t = 1.0 / (1.0 + 0.327_591_1 * x.abs());
            let y = 1.0 - (((((1.061_405_4 * t - 1.453_152_1) * t) + 1.421_413_7) * t - 0.284_496_74) * t + 0.254_829_6) * t * (-x * x).exp();
            if x >= 0.0 { y } else { -y }
        };
        let alpha: Vec<f32> = (0..w).map(|x| 0.5 * (1.0 - erf((x as f32 + 0.5 - 40.0) / (sigma * std::f32::consts::SQRT_2)))).collect();
        let img = RgbImage::from_fn(w, h, |x, _| [0, 1, 2].map(|c| a[c] * alpha[x] + b[c] * (1.0 - alpha[x])));
        (img, alpha)
    }

    #[test]
    fn max_square_matches_naive() {
        let (w, h) = (17, 11);
        let src: Vec<f32> = (0..w * h).map(|i| ((i * 37) % 23) as f32).collect();
        for r in [1usize, 2, 5] {
            for max in [true, false] {
                let fast = max_square(&src, w, h, r, max);
                for y in 0..h {
                    for x in 0..w {
                        let mut v = if max { f32::MIN } else { f32::MAX };
                        for yy in y.saturating_sub(r)..(y + r + 1).min(h) {
                            for xx in x.saturating_sub(r)..(x + r + 1).min(w) {
                                v = if max { v.max(src[yy * w + xx]) } else { v.min(src[yy * w + xx]) };
                            }
                        }
                        assert_eq!(fast[y * w + x], v, "r={r} max={max} ({x},{y})");
                    }
                }
            }
        }
    }

    #[test]
    fn box_mean_matches_naive() {
        let (w, h) = (13, 9);
        let src: Vec<f32> = (0..w * h).map(|i| ((i * 7) % 11) as f32).collect();
        let fast = box_mean(&src, w, h, 2);
        for y in 0..h {
            for x in 0..w {
                let (mut s, mut n) = (0.0, 0.0);
                for yy in y.saturating_sub(2)..(y + 3).min(h) {
                    for xx in x.saturating_sub(2)..(x + 3).min(w) {
                        s += src[yy * w + xx];
                        n += 1.0;
                    }
                }
                assert!((fast[y * w + x] - s / n).abs() < 1e-4);
            }
        }
    }

    #[test]
    fn guided_filter_matting_softens_blurred_edge() {
        let (w, h) = (80usize, 20usize);
        let (img, truth) = blurred_edge(w, h, 3.0);
        let m: Vec<f32> = (0..w * h).map(|i| if (i % w) < 40 { 1.0 } else { 0.0 }).collect();
        let p = RefineParams { radius: 10.0, ..Default::default() };
        let a = refine_buffer(Some(&img), &m, w, h, &p);
        let row = &a[10 * w..11 * w];
        let soft = row.iter().filter(|v| **v > 0.05 && **v < 0.95).count();
        assert!(soft >= 6, "only {soft} soft pixels: {row:?}");
        for x in 0..w {
            assert!((row[x] - truth[x]).abs() < 0.12, "x={x}: {} vs {}", row[x], truth[x]);
            if x > 0 {
                assert!(row[x] <= row[x - 1] + 0.02, "not monotone at {x}");
            }
        }
        // Outside the band the mask is untouched.
        assert_eq!(row[5], 1.0);
        assert_eq!(row[75], 0.0);
        // Smart radius keeps a sharp edge sharp.
        let sharp = RgbImage::from_fn(w, h, |x, _| if x < 40 { [0.9, 0.8, 0.2] } else { [0.1, 0.2, 0.6] });
        let s = refine_buffer(Some(&sharp), &m, w, h, &RefineParams { radius: 10.0, smart_radius: true, ..Default::default() });
        let soft = s[10 * w..11 * w].iter().filter(|v| **v > 0.05 && **v < 0.95).count();
        assert!(soft <= 2, "sharp edge became soft: {soft}");
    }

    #[test]
    fn feather_contrast_and_shift() {
        let (w, h) = (60usize, 10usize);
        let m: Vec<f32> = (0..w * h).map(|i| if (i % w) < 30 { 1.0 } else { 0.0 }).collect();
        let f = refine_buffer(None, &m, w, h, &RefineParams { feather: 6.0, ..Default::default() });
        assert!(f[5 * w + 29] > 0.5 && f[5 * w + 29] < 0.8 && f[5 * w + 31] > 0.1);
        let c = refine_buffer(None, &f, w, h, &RefineParams { contrast: 100.0, ..Default::default() });
        assert!(c[5 * w + 29] == 1.0 && c[5 * w + 31] == 0.0);
        // Shift Edge leaves a hard edge where it is, at any amount: only soft coverage moves.
        for shift_edge in [-100.0, -50.0, 50.0, 100.0] {
            let s = refine_buffer(None, &m, w, h, &RefineParams { shift_edge, ..Default::default() });
            assert_eq!(s, m, "Shift Edge {shift_edge}% moved a hard edge");
        }
        // Coverage before → after, read off the reference application's feathered edges.
        for (shift_edge, before, after) in [
            (-100.0, 0.898, 0.153),
            (-100.0, 0.612, 0.031),
            (-100.0, 0.965, 0.357),
            (-50.0, 0.537, 0.141),
            (-50.0, 0.898, 0.557),
            (100.0, 0.102, 0.847),
            (100.0, 0.388, 0.969),
        ] {
            let flat = vec![before; w * h];
            let s = refine_buffer(None, &flat, w, h, &RefineParams { shift_edge, ..Default::default() });
            assert!((s[5 * w + 30] - after).abs() < 0.01, "{shift_edge}%: {before} became {}, expected {after}", s[5 * w + 30]);
        }
        // So a feathered edge moves: at −100% its half-covered point lands where it was 98%.
        let soft = refine_buffer(None, &m, w, h, &RefineParams { feather: 6.0, ..Default::default() });
        let pulled = refine_buffer(None, &m, w, h, &RefineParams { feather: 6.0, shift_edge: -100.0, ..Default::default() });
        let half = |v: &[f32]| (0..w).find(|x| v[5 * w + x] < 0.5).unwrap_or(w);
        assert!(half(&pulled) < half(&soft), "−100% did not pull the soft edge in");
        let sm = refine_buffer(None, &m, w, h, &RefineParams { smooth: 50.0, ..Default::default() });
        assert!(sm[5 * w + 10] == 1.0 && sm[5 * w + 50] == 0.0);
    }

    #[test]
    fn refine_mask_tiles_match_single_buffer() {
        // Tiled processing gives the same result as processing the whole image at once.
        let (w, h) = (600usize, 300usize);
        let (img, _) = blurred_edge(w, h, 2.0);
        let s = ImageSampler { img: &img, origin: (0, 0) };
        let mut mask = vec![0u8; w * h];
        for y in 0..h {
            for x in 0..w {
                let (dx, dy) = (x as f32 - 40.0, y as f32 - 150.0);
                mask[y * w + x] = if dx * dx * 0.05 + dy * dy < 120.0 * 120.0 || x < 40 { 255 } else { 0 };
            }
        }
        let reg = Region { bbox: Rect::new(0, 0, w as i32, h as i32), mask };
        let p = RefineParams { radius: 6.0, feather: 2.0, contrast: 10.0, ..Default::default() };
        let canvas = reg.bbox;
        let out = refine_mask(&s, &region_reader(&reg), canvas, canvas, &p).unwrap();
        let whole: Vec<f32> = reg.mask.iter().map(|v| *v as f32 / 255.0).collect();
        let full = refine_buffer(Some(&img), &whole, w, h, &p);
        let mut maxd = 0.0f32;
        for y in 0..h {
            for x in 0..w {
                maxd = maxd.max((out.at(x as i32, y as i32) - full[y * w + x]).abs());
            }
        }
        assert!(maxd <= 1.5 / 255.0, "tiles differ by {maxd}");
    }

    #[test]
    fn decontaminate_and_masked_copy_any_depth() {
        for sample in [SampleType::U8, SampleType::U16, SampleType::F32] {
            let fmt = PixelFormat::RGBA8.with_sample(sample);
            let mut s = Surface::new(fmt);
            // Foreground red on the left, background blue on the right; fringe pixel at x = 10 is a mix.
            s.fill_rect(Rect::new(0, 0, 10, 8), &[1.0, 0.0, 0.0, 1.0]);
            s.fill_rect(Rect::new(10, 0, 20, 8), &[0.5, 0.0, 0.5, 1.0]);
            s.fill_rect(Rect::new(11, 0, 20, 8), &[0.0, 0.0, 1.0, 1.0]);
            let mask: Vec<u8> = (0..20 * 8)
                .map(|i| match i % 20 {
                    x if x < 10 => 255,
                    10 => 128,
                    _ => 0,
                })
                .collect();
            let a = Region { bbox: Rect::new(0, 0, 20, 8), mask };
            let d = decontaminate(&s, &a, 3.0, 100.0);
            let p = d.pixel(10, 4);
            assert!(p[0] > 0.9 && p[2] < 0.1, "{sample:?}: {p:?}");
            assert_eq!(d.pixel(15, 4), s.pixel(15, 4));
            let c = masked_copy(&d, &a);
            assert_eq!(c.format(), fmt);
            assert!((c.pixel(10, 4)[3] - 128.0 / 255.0).abs() < 0.01);
            assert_eq!(c.pixel(15, 4)[3], 0.0);
            assert_eq!(c.pixel(3, 3)[0], 1.0);
        }
        // Sources without alpha gain an alpha channel.
        let mut g = Surface::new(PixelFormat::GRAY8);
        g.fill_rect(Rect::new(0, 0, 4, 4), &[0.5]);
        let a = Region { bbox: Rect::new(0, 0, 2, 4), mask: vec![255; 8] };
        let c = masked_copy(&g, &a);
        assert_eq!(c.format(), PixelFormat::GRAYA8);
        assert_eq!(c.pixel(3, 1)[1], 0.0);
        assert!((c.pixel(1, 1)[0] - 0.5).abs() < 0.01 && c.pixel(1, 1)[1] == 1.0);
    }
}

#[cfg(test)]
#[path = "matting_smooth_straight_tests.rs"]
mod matting_smooth_straight_tests;
