use photocraft_color::{ColorMode, PixelFormat, SampleType};
use photocraft_geom::Rect;
use photocraft_raster::Surface;

use crate::{ExtrudeType, FilterParams, apply_in};

fn grey(canvas: Rect) -> Surface {
    let mut s = Surface::new(PixelFormat::new(ColorMode::Rgb, SampleType::F32, false));
    s.fill_rect(canvas, &[0.5, 0.5, 0.5]);
    s
}

fn params(kind: ExtrudeType, size: f32, mask_incomplete: bool) -> FilterParams {
    FilterParams::Extrude { kind, size, depth: 30.0, level_based: true, solid_front: false, mask_incomplete, seed: 3 }
}

fn selection(rect: Rect) -> Surface {
    let mut m = Surface::new(PixelFormat::new(ColorMode::Grayscale, SampleType::F32, false));
    m.fill_rect(rect, &[1.0]);
    m
}

#[test]
fn incomplete_cells_at_selection_edges_keep_their_pixels() {
    let canvas = Rect::new(0, 0, 64, 64);
    let sel = Rect::new(16, 16, 48, 48);
    let mask = selection(sel);
    for kind in [ExtrudeType::Blocks, ExtrudeType::Pyramids] {
        let src = grey(canvas);
        let before = src.read_region(canvas);
        let after = apply_in(&src, &params(kind, 16.0, true), canvas, canvas, Some(&mask), canvas).read_region(canvas);
        for y in canvas.y0..canvas.y1 {
            for x in canvas.x0..canvas.x1 {
                let i = ((y * 64 + x) * 3) as usize;
                let changed = after[i..i + 3] != before[i..i + 3];
                let complete_cell = (16..32).contains(&x) && (16..32).contains(&y);
                if complete_cell {
                    if kind == ExtrudeType::Pyramids {
                        assert!(changed, "pyramid cell 16..31 should change at ({x},{y})");
                    }
                } else {
                    assert!(!changed, "{kind:?}: pixel ({x},{y}) must stay unchanged");
                }
            }
        }
    }
}

#[test]
fn cells_ending_at_selection_edge_are_incomplete() {
    let canvas = Rect::new(0, 0, 64, 64);
    // Selection 20..44 contains no complete 16px cell on the image grid.
    let mask = selection(Rect::new(20, 20, 44, 44));
    for kind in [ExtrudeType::Blocks, ExtrudeType::Pyramids] {
        let src = grey(canvas);
        let before = src.read_region(canvas);
        let after = apply_in(&src, &params(kind, 16.0, true), canvas, canvas, Some(&mask), canvas).read_region(canvas);
        assert_eq!(after, before, "{kind:?}: no complete cell fits selection");
    }
}

#[test]
fn mask_incomplete_keeps_image_border_and_drops_only_edge_cells() {
    let canvas = Rect::new(0, 0, 64, 64);
    let src = grey(canvas);
    let before = src.read_region(canvas);
    for kind in [ExtrudeType::Blocks, ExtrudeType::Pyramids] {
        let after = apply_in(&src, &params(kind, 16.0, true), canvas, canvas, None, canvas).read_region(canvas);
        let mut interior_changed = false;
        for y in 0..64 {
            for x in 0..64 {
                let i = ((y * 64 + x) * 3) as usize;
                let changed = after[i..i + 3] != before[i..i + 3];
                if x >= 48 || y >= 48 {
                    assert!(!changed, "{kind:?}: border cell pixel ({x},{y}) changed");
                } else if changed {
                    interior_changed = true;
                }
            }
        }
        assert!(interior_changed, "{kind:?}: interior complete cells should change");
    }
}
