//! Filter Gallery random patterns (#28820, #28862): eleven Sketch and Texture filters take a
//! seed, seed 0 keeps the historical fixed pattern, and Grain's Speckle type stays fixed.

use photocraft_color::{ColorMode, PixelFormat, SampleType};
use photocraft_geom::Rect;
use photocraft_raster::Surface;

use crate::{FilterParams, GalleryEffect, GalleryFilter, apply_tiled};

const BOUNDS: Rect = Rect::new(0, 0, 64, 48);

fn pattern() -> Surface {
    let mut s = Surface::new(PixelFormat::new(ColorMode::Rgb, SampleType::F32, false));
    for y in 0..BOUNDS.height() as i32 {
        for x in 0..BOUNDS.width() as i32 {
            let v = ((x * 7 + y * 5) % 29) as f32 / 28.0;
            let px = if (x / 7 + y / 5) % 2 == 0 {
                [v, 0.35 + 0.4 * v, 1.0 - v, 1.0]
            } else {
                [0.9 - 0.5 * v, v * 0.6, 0.25, 1.0]
            };
            s.write_pixel(x, y, &px);
        }
    }
    s
}

fn run(s: &Surface, effect: GalleryEffect) -> Vec<f32> {
    let params = FilterParams::FilterGallery { effects: vec![effect] };
    apply_tiled(s, &params, BOUNDS, BOUNDS, None, 32, Some(BOUNDS)).read_region(BOUNDS)
}

fn bits_equal(a: &[f32], b: &[f32]) -> bool {
    a.len() == b.len() && a.iter().zip(b).all(|(x, y)| x.to_bits() == y.to_bits())
}

fn pinned() -> [&'static str; 11] {
    [
        "chalkCharcoal",
        "graphicPen",
        "notePaper",
        "reticulation",
        "tornEdges",
        "waterPaper",
        "craquelure",
        "grain",
        "mosaicTiles",
        "patchwork",
        "stainedGlass",
    ]
}

#[test]
fn only_the_eleven_sketch_and_texture_filters_take_a_seed() {
    let mut found: Vec<&str> = GalleryFilter::ALL.iter().filter(|f| f.draws_new_pattern()).map(|f| f.key()).collect();
    found.sort_unstable();
    let mut want = pinned().to_vec();
    want.sort_unstable();
    assert_eq!(found, want);
    for f in GalleryFilter::ALL {
        assert!(f.params().iter().all(|p| p.key != "seed"), "{} exposes the seed as a window parameter", f.key());
    }
    let mut e = GalleryEffect::new(GalleryFilter::Grain);
    assert_eq!(e.seed, 0);
    e.seed = 7;
    let back: GalleryEffect = serde_json::from_str(&serde_json::to_string(&e).unwrap()).unwrap();
    assert_eq!(back.seed, 7);
    let old: GalleryEffect = serde_json::from_value(serde_json::json!({ "filter": "grain", "values": {} })).unwrap();
    assert_eq!(old.seed, 0);
}

#[test]
fn every_seeded_filter_draws_a_new_pattern_when_the_seed_changes() {
    let s = pattern();
    for key in pinned() {
        let filter = GalleryFilter::from_key(key).unwrap();
        let base = GalleryEffect::new(filter);
        let mut one = GalleryEffect::new(filter);
        one.seed = 1;
        let zero_out = run(&s, base.clone());
        let one_out = run(&s, one.clone());
        assert_ne!(zero_out, one_out, "{key} ignored its seed");
        // The same seed is reproducible and default seed 0 matches the previous fixed pattern.
        assert!(bits_equal(&one_out, &run(&s, one)));
        let mut explicit_zero = GalleryEffect::new(filter);
        explicit_zero.seed = 0;
        assert!(bits_equal(&zero_out, &run(&s, explicit_zero)));
    }
}

#[test]
fn grain_speckle_stays_fixed_across_seeds() {
    let s = pattern();
    let mut base = GalleryEffect::new(GalleryFilter::Grain);
    base.set_choice("grainType", "speckle");
    let mut moved = base.clone();
    moved.seed = 9;
    assert!(bits_equal(&run(&s, base), &run(&s, moved)));
    // Other Grain types do move with the seed.
    for ty in ["regular", "soft", "sprinkles", "clumped", "contrasty", "enlarged", "stippled", "horizontal", "vertical"] {
        let mut a = GalleryEffect::new(GalleryFilter::Grain);
        a.set_choice("grainType", ty);
        let mut b = a.clone();
        b.seed = 9;
        assert_ne!(run(&s, a), run(&s, b), "grainType={ty} ignored the seed");
    }
}
