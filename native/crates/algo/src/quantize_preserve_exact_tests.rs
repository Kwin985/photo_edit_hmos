//! Indexed Preserve Exact Colors (#29045): Pattern/Noise always keep exact palette colours,
//! Diffusion keeps them only when requested, and a transparent entry is never used for opaque pixels.

use crate::quantize::{Dither, QuantizeOptions, quantize_with_options, quantize_with_step};

fn pal() -> Vec<[u8; 3]> {
    vec![[0, 0, 0], [255, 255, 255], [128, 64, 32]]
}

fn exact(index: usize, pal: &[[u8; 3]]) -> [f32; 4] {
    let c = pal[index];
    [f32::from(c[0]) / 255.0, f32::from(c[1]) / 255.0, f32::from(c[2]) / 255.0, 1.0]
}

#[test]
fn pattern_and_noise_always_keep_exact_palette_colours() {
    let pal = pal();
    for dither in [Dither::Pattern, Dither::Noise] {
        let mut px = vec![exact(2, &pal), exact(0, &pal), exact(1, &pal), [0.3, 0.4, 0.5, 1.0]];
        let idx = quantize_with_step(&mut px, 2, &pal, dither, 1.0, None, None);
        assert_eq!(&idx[..3], &[2, 0, 1], "{dither:?}");
        for (p, &want) in px[..3].iter().zip(&[2usize, 0, 1]) {
            let c = pal[want];
            assert_eq!(p, &[f32::from(c[0]) / 255.0, f32::from(c[1]) / 255.0, f32::from(c[2]) / 255.0, 1.0]);
        }
    }
}

#[test]
fn diffusion_preserves_exact_colours_only_when_requested() {
    let pal = pal();
    // A noisy gradient with exact palette colours scattered through it: diffusion error from
    // neighbours would otherwise move some of them to other entries.
    let w = 16usize;
    let mut base = Vec::new();
    let mut exact_at = Vec::new();
    for y in 0..16usize {
        for x in 0..w {
            if (x + y) % 3 == 0 {
                let k = (x + 2 * y) % pal.len();
                base.push(exact(k, &pal));
                exact_at.push((y * w + x, k));
            } else {
                let v = ((x * 37 + y * 53) % 256) as f32 / 255.0;
                base.push([v, (v * 0.8 + 0.05).clamp(0.0, 1.0), (v * 0.6 + 0.1).clamp(0.0, 1.0), 1.0]);
            }
        }
    }
    let mut plain = base.clone();
    let idx_plain = quantize_with_step(&mut plain, w, &pal, Dither::Diffusion, 1.0, None, None);
    let opts = QuantizeOptions { dither: Dither::Diffusion, amount: 1.0, transparent: None, cube_step: None, preserve_exact: true };
    let mut kept = base.clone();
    let idx_kept = quantize_with_options(&mut kept, w, &pal, opts);
    assert_ne!(idx_plain, idx_kept, "preserve_exact changes exact pixels under diffusion");
    for &(i, k) in &exact_at {
        assert_eq!(idx_kept[i], k as u8, "exact colour at {i} moved");
        assert_eq!(kept[i], base[i], "exact colour at {i} changed");
    }
}

#[test]
fn transparent_entry_is_not_used_for_an_opaque_exact_colour() {
    let pal = vec![[0, 0, 0], [0, 0, 0], [255, 255, 255]];
    for dither in [Dither::Pattern, Dither::Noise] {
        let mut px = vec![[0.0, 0.0, 0.0, 1.0], [0.0, 0.0, 0.0, 0.0]];
        let idx = quantize_with_step(&mut px, 2, &pal, dither, 1.0, Some(0), None);
        assert_eq!(idx[0], 1, "{dither:?}: opaque black must use the opaque duplicate");
        assert_eq!(idx[1], 0, "{dither:?}: transparent pixel uses the transparent entry");
        assert_eq!(px[1], [0.0, 0.0, 0.0, 0.0]);
    }
}
