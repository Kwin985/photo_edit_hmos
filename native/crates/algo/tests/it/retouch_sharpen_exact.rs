//! Frozen scalar sharpen from main, used as an exact-output oracle.
use photocraft_algo::retouch::{PROTECT_DETAIL_SIGMA, local_blur, local_blur3x3, local_sharpen, local_sharpen3x3};

const LIMIT: f32 = 6.0 / 255.0;

#[test]
fn matches_scalar_sharpen_bit_for_bit_across_layouts_edges_and_hdr() {
    for (w, h) in [(1, 1), (3, 7), (37, 29)] {
        for ch in 1..=5 {
            for alpha in std::iter::once(None).chain((0..ch).map(Some)) {
                let data: Vec<f32> = (0..w * h * ch)
                    .map(|i| if Some(i % ch) == alpha { [0.0, 1e-8, 0.25, 0.75, 1.0][(i / ch) % 5] } else { ((i * 73 + 19) % 113) as f32 / 17.0 - 2.0 })
                    .collect();
                for win in [(0, 0, w, h), (w / 2, h / 2, w, h), (0, 0, 1, 1), (0, 0, 0, h)] {
                    for amount in [0.0, 0.5, 1.0, 2.5] {
                        for protect_detail in [false, true] {
                            let expected = scalar_local_sharpen(&data, w, h, ch, alpha, win, amount, protect_detail);
                            let actual = local_sharpen(&data, w, h, ch, alpha, win, amount, protect_detail);
                            assert_eq!(actual.len(), expected.len());
                            for (i, (a, b)) in actual.iter().zip(&expected).enumerate() {
                                assert_eq!(
                                    a.to_bits(),
                                    b.to_bits(),
                                    "{w}x{h} ch={ch} alpha={alpha:?} win={win:?} amount={amount} protect={protect_detail} sample={i}"
                                );
                            }
                        }
                    }
                }
            }
        }
    }
}

#[test]
fn empty_channel_layout_remains_empty() {
    assert!(local_sharpen(&[], 5, 5, 0, None, (0, 0, 5, 5), 1.0, true).is_empty());
    assert!(local_sharpen3x3(&[], 5, 5, 0, None, (0, 0, 5, 5), (0, 0, 5, 5)).is_empty());
    assert!(local_blur3x3(&[], 5, 5, 0, None, (0, 0, 5, 5), (0, 0, 5, 5)).is_empty());
}

#[test]
fn sharpen3x3_matches_scalar_reference_across_layouts_bounds_and_edges() {
    for (w, h) in [(1, 1), (3, 7), (37, 29)] {
        for ch in 1..=5 {
            for alpha in std::iter::once(None).chain((0..ch).map(Some)) {
                let data: Vec<f32> = (0..w * h * ch)
                    .map(|i| if Some(i % ch) == alpha { [0.0, 1e-8, 0.25, 0.75, 1.0][(i / ch) % 5] } else { ((i * 73 + 19) % 113) as f32 / 17.0 - 2.0 })
                    .collect();
                let bounds = [(0, 0, w, h), (0, 0, w / 2 + 1, h / 2 + 1), (w / 3, h / 3, w, h), (1, 1, 1, 1), (2, 2, 2, 2)];
                for win in [(0, 0, w, h), (w / 2, h / 2, w, h), (0, 0, 1, 1), (0, 0, 0, h)] {
                    for b in bounds {
                        let expected = scalar_local_sharpen3x3(&data, w, h, ch, alpha, win, b);
                        let actual = local_sharpen3x3(&data, w, h, ch, alpha, win, b);
                        assert_eq!(actual.len(), expected.len());
                        for (i, (a, b)) in actual.iter().zip(&expected).enumerate() {
                            assert_eq!(a.to_bits(), b.to_bits(), "{w}x{h} ch={ch} alpha={alpha:?} win={win:?} bounds={b:?} sample={i}");
                        }
                    }
                }
            }
        }
    }
}

#[test]
fn blur3x3_matches_scalar_reference_across_layouts_bounds_and_edges() {
    for (w, h) in [(1, 1), (3, 7), (37, 29)] {
        for ch in 1..=5 {
            for alpha in std::iter::once(None).chain((0..ch).map(Some)) {
                let data: Vec<f32> = (0..w * h * ch)
                    .map(|i| if Some(i % ch) == alpha { [0.0, 1e-8, 0.25, 0.75, 1.0][(i / ch) % 5] } else { ((i * 73 + 19) % 113) as f32 / 17.0 - 2.0 })
                    .collect();
                let bounds = [(0, 0, w, h), (0, 0, w / 2 + 1, h / 2 + 1), (w / 3, h / 3, w, h), (1, 1, 1, 1), (2, 2, 2, 2)];
                for win in [(0, 0, w, h), (w / 2, h / 2, w, h), (0, 0, 1, 1), (0, 0, 0, h)] {
                    for b in bounds {
                        let expected = scalar_local_blur3x3(&data, w, h, ch, alpha, win, b);
                        let actual = local_blur3x3(&data, w, h, ch, alpha, win, b);
                        assert_eq!(actual.len(), expected.len());
                        for (i, (a, b)) in actual.iter().zip(&expected).enumerate() {
                            assert_eq!(a.to_bits(), b.to_bits(), "{w}x{h} ch={ch} alpha={alpha:?} win={win:?} bounds={b:?} sample={i}");
                        }
                    }
                }
            }
        }
    }
}

/// The v0.25.0 Sharpen highlight: a uniformly translucent layer sharpens colour as strongly as an
/// opaque one, and its alpha stays where it was (all neighbours share the same alpha).
#[test]
fn sharpen3x3_uniformly_translucent_layer_gets_opaque_strength() {
    let (w, h, ch) = (17, 11, 4);
    let colour: Vec<[f32; 3]> = (0..w * h).map(|i| ((i * 37 + 11) % 101) as f32 / 100.0).map(|v| [v, 1.0 - v, (v * 0.7).fract()]).collect();
    let run = |a: f32| -> Vec<f32> {
        let data: Vec<f32> = colour.iter().flat_map(|c| [c[0], c[1], c[2], a]).collect();
        local_sharpen3x3(&data, w, h, ch, Some(3), (0, 0, w, h), (0, 0, w, h))
    };
    let opaque = run(1.0);
    for a in [0.25f32, 0.5, 0.75] {
        let translucent = run(a);
        for (i, (o, t)) in opaque.chunks_exact(4).zip(translucent.chunks_exact(4)).enumerate() {
            for c in 0..3 {
                assert!((o[c] - t[c]).abs() < 1e-5, "alpha {a} pixel {i} channel {c}: opaque {:?} translucent {:?}", o, t);
            }
            assert!((t[3] - a).abs() < 1e-6, "uniform alpha must stay put: pixel {i} alpha {}", t[3]);
        }
    }
}

/// Fully transparent pixels keep the colour stored under them; their alpha stays 0.
#[test]
fn sharpen3x3_fully_transparent_pixels_keep_hidden_colours() {
    let (w, h, ch) = (9, 5, 4);
    // Left block opaque red, right side fully transparent with hidden green/blue values.
    let data: Vec<f32> = (0..w * h)
        .flat_map(|i| {
            let (x, y) = (i % w, i / w);
            if x < 3 {
                [0.9, 0.1, 0.2, 1.0]
            } else {
                [0.0, 0.2 + 0.05 * y as f32, 0.7 - 0.03 * x as f32, 0.0]
            }
        })
        .collect();
    let out = local_sharpen3x3(&data, w, h, ch, Some(3), (0, 0, w, h), (0, 0, w, h));
    for (i, (src, dst)) in data.chunks_exact(4).zip(out.chunks_exact(4)).enumerate() {
        let x = i % w;
        // Pixels at least one column away from the opaque block have only transparent
        // neighbours: their hidden colour and zero alpha stay exactly as they were.
        if x >= 4 {
            assert_eq!(dst[3], 0.0, "pixel {i} must stay transparent");
            assert_eq!(dst[..3], src[..3], "pixel {i} hidden colour must stay");
        }
    }
    // The opaque pixel at the edge of the block next to transparency overshoots above 1; the
    // caller mixes by strength first and clamps, so it stays opaque.
    let edge = 2usize * 4; // y = 0, x = 2
    assert!(out[edge + 3] >= 1.0, "opaque edge step should reach or pass 1: {}", out[edge + 3]);
}

#[test]
fn sharpen_without_protect_sharpens_alpha_and_keeps_transparent_pixels_clear() {
    // 1-row RGBA strip: a lone semi-transparent red pixel among transparent ones.
    let (w, h, ch) = (5, 1, 4);
    let data: Vec<f32> = vec![
        0.0, 1.0, 0.0, 0.0, // x0 transparent
        0.0, 1.0, 0.0, 0.0, // x1 transparent
        1.0, 0.0, 0.0, 0.5, // x2 semi-transparent edge
        0.0, 1.0, 0.0, 0.0, // x3 transparent
        0.0, 1.0, 0.0, 0.0, // x4 transparent
    ];
    let out = local_sharpen(&data, w, h, ch, Some(3), (0, 0, w, h), 1.0, false);
    // The lone semi-transparent pixel sits above its blurred alpha, so its alpha rises.
    assert!(out[2 * 4 + 3] > 0.7, "alpha at the translucent pixel should rise: {}", out[2 * 4 + 3]);
    assert!(out[2 * 4 + 3] <= 1.0);
    // Its neighbours stay transparent (alpha clamped to 0..1).
    for x in [0usize, 1, 3, 4] {
        assert_eq!(out[x * 4 + 3], 0.0, "pixel {x} must stay transparent");
    }
    // With Protect Detail, alpha is left unchanged.
    let kept = local_sharpen(&data, w, h, ch, Some(3), (0, 0, w, h), 1.0, true);
    for (x, p) in kept.chunks_exact(4).enumerate() {
        assert_eq!(p[3], data[x * 4 + 3], "protect detail leaves alpha alone at {x}");
    }
}

#[test]
fn protect_detail_soft_limits_edges_and_leaves_flat_areas_exact() {
    // Flat area: nothing changes (up to f32 kernel rounding).
    let flat = vec![0.4f32; 9 * 9];
    let out = local_sharpen(&flat, 9, 9, 1, None, (0, 0, 9, 9), 4.0, true);
    assert!(out.iter().all(|&v| (v - 0.4).abs() < 1e-5), "flat area must stay put");
    // A hard step: the pass moves each pixel by less than LIMIT * amount (soft limit).
    let mut step = vec![0.0f32; 16 * 16];
    for y in 0..16 {
        for x in 8..16 {
            step[y * 16 + x] = 1.0;
        }
    }
    let out = local_sharpen(&step, 16, 16, 1, None, (0, 0, 16, 16), 4.0, true);
    for (i, (&a, &b)) in step.iter().zip(&out).enumerate() {
        assert!((a - b).abs() < 4.0 * LIMIT + 1e-6, "pixel {i}: {a} -> {b}");
    }
    assert_eq!(PROTECT_DETAIL_SIGMA, 2.5);
}

#[allow(clippy::too_many_arguments)]
fn scalar_local_sharpen(
    data: &[f32],
    w: usize,
    h: usize,
    ch: usize,
    alpha: Option<usize>,
    win: (usize, usize, usize, usize),
    amount: f32,
    protect_detail: bool,
) -> Vec<f32> {
    let (x0, y0, x1, y1) = win;
    let (ow, oh) = (x1 - x0, y1 - y0);
    if ow == 0 || oh == 0 || ch == 0 {
        return Vec::new();
    }
    let sigma = if protect_detail { PROTECT_DETAIL_SIGMA } else { 1.0 };
    let blur = local_blur(data, w, h, ch, alpha, win, sigma);
    let mut out = vec![0.0f32; blur.len()];
    for y in y0..y1 {
        for x in x0..x1 {
            let o = ((y - y0) * ow + (x - x0)) * ch;
            let i = (y * w + x) * ch;
            for c in 0..ch {
                let v = data[i + c];
                if Some(c) == alpha {
                    out[o + c] = if protect_detail { v } else { (v + amount * (v - blur[o + c])).clamp(0.0, 1.0) };
                    continue;
                }
                let d = v - blur[o + c];
                let d = if protect_detail { d * LIMIT / (LIMIT + d.abs()) } else { d };
                out[o + c] = v + amount * d;
            }
        }
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn scalar_local_sharpen3x3(
    data: &[f32],
    w: usize,
    h: usize,
    ch: usize,
    alpha: Option<usize>,
    win: (usize, usize, usize, usize),
    bounds: (usize, usize, usize, usize),
) -> Vec<f32> {
    let (x0, y0, x1, y1) = win;
    let (ow, oh) = (x1.saturating_sub(x0), y1.saturating_sub(y0));
    if ow == 0 || oh == 0 || ch == 0 || x1 > w || y1 > h || data.len() < w * h * ch {
        return Vec::new();
    }
    let (bx0, by0, bx1, by1) = (bounds.0, bounds.1, bounds.2.min(w), bounds.3.min(h));
    if bx0 >= bx1 || by0 >= by1 {
        return (y0..y1).flat_map(|y| data[(y * w + x0) * ch..(y * w + x1) * ch].to_vec()).collect();
    }
    let mut out = vec![0.0f32; ow * oh * ch];
    for oy in 0..oh {
        let y = y0 + oy;
        for ox in 0..ow {
            let x = x0 + ox;
            let o = (oy * ow + ox) * ch;
            let mut sum = vec![0.0f32; ch];
            for dy in 0..3 {
                let sy = (y + dy).saturating_sub(1).clamp(by0, by1 - 1);
                for dx in 0..3 {
                    if (dx, dy) == (1, 1) {
                        continue;
                    }
                    let sx = (x + dx).saturating_sub(1).clamp(bx0, bx1 - 1);
                    let i = (sy * w + sx) * ch;
                    let src = &data[i..i + ch];
                    let k = alpha.map_or(1.0, |a| src[a]);
                    for c in 0..ch {
                        sum[c] += if Some(c) == alpha { src[c] } else { k * src[c] };
                    }
                }
            }
            let i = (y * w + x) * ch;
            let own = &data[i..i + ch];
            let weight = alpha.map_or(8.0, |a| sum[a]);
            for c in 0..ch {
                out[o + c] = if Some(c) == alpha {
                    own[c] + 0.5 * (own[c] - sum[c] / 8.0)
                } else if weight > 1e-6 {
                    own[c] + 0.5 * (own[c] - sum[c] / weight)
                } else {
                    own[c]
                };
            }
        }
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn scalar_local_blur3x3(
    data: &[f32],
    w: usize,
    h: usize,
    ch: usize,
    alpha: Option<usize>,
    win: (usize, usize, usize, usize),
    bounds: (usize, usize, usize, usize),
) -> Vec<f32> {
    let (x0, y0, x1, y1) = win;
    let (ow, oh) = (x1.saturating_sub(x0), y1.saturating_sub(y0));
    if ow == 0 || oh == 0 || ch == 0 || x1 > w || y1 > h || data.len() < w * h * ch {
        return Vec::new();
    }
    let (bx0, by0, bx1, by1) = (bounds.0, bounds.1, bounds.2.min(w), bounds.3.min(h));
    if bx0 >= bx1 || by0 >= by1 {
        return (y0..y1).flat_map(|y| data[(y * w + x0) * ch..(y * w + x1) * ch].to_vec()).collect();
    }
    const K: [f32; 3] = [0.25, 0.5, 0.25];
    let mut out = vec![0.0f32; ow * oh * ch];
    for oy in 0..oh {
        let y = y0 + oy;
        for ox in 0..ow {
            let x = x0 + ox;
            let o = (oy * ow + ox) * ch;
            let mut sum = vec![0.0f32; ch];
            for (dy, &wy) in K.iter().enumerate() {
                let sy = (y + dy).saturating_sub(1).clamp(by0, by1 - 1);
                for (dx, &wx) in K.iter().enumerate() {
                    let sx = (x + dx).saturating_sub(1).clamp(bx0, bx1 - 1);
                    let i = (sy * w + sx) * ch;
                    let src = &data[i..i + ch];
                    let k = wy * wx;
                    let k = alpha.map_or(k, |a| k * src[a]);
                    for c in 0..ch {
                        sum[c] += if Some(c) == alpha { wy * wx * src[c] } else { k * src[c] };
                    }
                }
            }
            let i = (y * w + x) * ch;
            for c in 0..ch {
                out[o + c] = if let Some(a) = alpha {
                    if c != a {
                        if sum[a] > 1e-6 { sum[c] / sum[a] } else { data[i + c] }
                    } else {
                        sum[c]
                    }
                } else {
                    sum[c]
                };
            }
        }
    }
    out
}
