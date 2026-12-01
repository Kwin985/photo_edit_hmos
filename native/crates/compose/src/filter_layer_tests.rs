use super::*;
use crate::render::has_active_filter_layers;
use photocraft_algo::FilterParams;
use photocraft_color::{BlendMode, Color, ColorMode, SampleType};
use photocraft_doc::{FilterLayer, Layer, LayerMask, PixelFormat};
use photocraft_geom::{Rect, Size};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

fn solid(name: &str, rect: Rect, rgba: [f32; 4]) -> Layer {
    let mut layer = Layer::raster(name, PixelFormat::RGBA8);
    layer.surface_mut().unwrap().fill_rect(rect, &rgba);
    layer
}

fn filter_doc() -> Document {
    let mut doc = Document::with_background("paper", Size::new(32, 32), ColorMode::Rgb, SampleType::U8, Color::WHITE);
    doc.layers.push(solid("ink", Rect::new(12, 12, 20, 20), [0.0, 0.0, 0.0, 1.0]));
    doc.layers.push(Layer::new("blur", LayerContent::Filter(vec![FilterLayer {
        filter: FilterParams::GaussianBlur { radius: 2.0 },
        blend: BlendMode::Normal,
        opacity: 1.0,
        visible: true,
    }])));
    doc
}

#[test]
fn filter_layer_is_non_destructive_and_matches_detail_render() {
    let doc = filter_doc();
    let original = render(&Document {
        layers: doc.layers[..2].to_vec(),
        ..doc.clone()
    }, doc.bounds());
    let full = render(&doc, doc.bounds());
    let detail = Rect::new(14, 14, 18, 18);
    let part = render(&doc, detail);
    for y in detail.y0..detail.y1 {
        for x in detail.x0..detail.x1 {
            let part_index = ((y - detail.y0) as usize) * detail.width() as usize + (x - detail.x0) as usize;
            let full_index = (y as usize) * doc.bounds().width() as usize + x as usize;
            assert_eq!(part.px[part_index], full.px[full_index]);
        }
    }
    assert_ne!(full.px, original.px);
    let unchanged = render(&Document {
        layers: doc.layers[..2].to_vec(),
        ..doc.clone()
    }, doc.bounds());
    assert_eq!(unchanged.px, original.px);
}

#[test]
fn filter_layers_match_across_export_bands() {
    for filter in [
        FilterParams::GaussianBlur { radius: 2.0 },
        FilterParams::Twirl { angle: 45.0 },
    ] {
        let mut doc = Document::with_background(
            "paper",
            Size::new(32, 600),
            ColorMode::Rgb,
            SampleType::U8,
            Color::WHITE,
        );
        doc.layers.push(solid("ink", Rect::new(12, 254, 20, 258), [0.0, 0.0, 0.0, 1.0]));
        doc.layers.push(filter_doc().layers[2].clone());
        if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
            filters[0].filter = filter;
        }
        let expected = render(&doc, doc.bounds());
        let global = if let LayerContent::Filter(filters) = &doc.layers[2].content {
            filters[0].filter.halo() == photocraft_algo::Halo::Bounds
        } else {
            false
        };
        let mut rows = Vec::new();
        render_bands(&doc, doc.bounds(), 8, |band| -> Result<(), ()> {
            rows.push(band);
            Ok(())
        }).unwrap();
        assert_eq!(rows.len(), if global { 1 } else { 3 });
        let mut actual = Vec::new();
        for mut band in rows {
            actual.append(&mut band.px);
        }
        assert_eq!(actual, expected.px);
    }
}

#[test]
fn inactive_filter_layers_keep_tiled_rendering_available() {
    let mut doc = filter_doc();
    assert!(!crate::proxy::proxy_faithful(&doc));
    doc.layers[2].opacity = 0.0;
    assert!(!has_active_filter_layers(&doc.layers));
    assert!(crate::proxy::proxy_faithful(&doc));
    doc.layers[2].opacity = 1.0;
    if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
        filters[0].visible = false;
    }
    assert!(!has_active_filter_layers(&doc.layers));
    if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
        filters[0].visible = true;
    }
    doc.layers[2].mask = Some(LayerMask::hide_all());
    assert!(!has_active_filter_layers(&doc.layers));
}

#[test]
fn dissolve_filter_layer_replaces_alpha_with_the_filtered_result() {
    let mut doc = Document::with_background("paper", Size::new(8, 8), ColorMode::Rgb, SampleType::U8, Color::WHITE);
    let mut layer = Layer::new("dissolve", LayerContent::Filter(vec![FilterLayer {
        filter: FilterParams::ColorToAlpha {
            color: [1.0; 4],
            transparency_threshold: 0.0,
            opacity_threshold: 1.0,
        },
        blend: BlendMode::Normal,
        opacity: 1.0,
        visible: true,
    }]));
    layer.blend = BlendMode::Dissolve;
    doc.layers.push(layer);
    assert_eq!(render(&doc, doc.bounds()).px[0][3], 0.0);
}

#[test]
fn clipped_filter_layer_preserves_base_alpha() {
    let mut doc = Document::new("clipped", Size::new(32, 32), ColorMode::Rgb, SampleType::U8);
    doc.layers.push(solid("ink", Rect::new(12, 12, 20, 20), [0.0, 0.0, 0.0, 1.0]));
    let mut filter = Layer::new(
        "clipped blur",
        LayerContent::Filter(vec![FilterLayer {
            filter: FilterParams::GaussianBlur { radius: 4.0 },
            blend: BlendMode::Normal,
            opacity: 1.0,
            visible: true,
        }]),
    );
    filter.clipped = true;
    doc.layers.push(filter);
    let rendered = render(&doc, doc.bounds());
    for (index, pixel) in rendered.px.iter().enumerate() {
        let x = index % 32;
        let y = index / 32;
        let inside = x >= 12 && x < 20 && y >= 12 && y < 20;
        assert_eq!(pixel[3], if inside { 1.0 } else { 0.0 }, "pixel {x},{y}");
        if !inside {
            assert_eq!(*pixel, [0.0; 4]);
        }
    }
}

#[test]
fn interruptible_surface_cancels_before_global_filter_tiles() {
    let mut doc = filter_doc();
    if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
        filters[0].filter = FilterParams::Twirl { angle: 45.0 };
    }
    let checks = AtomicUsize::new(0);
    let cancelled = AtomicBool::new(false);
    let is_cancelled = || {
        if checks.fetch_add(1, Ordering::Relaxed) >= 2 {
            cancelled.store(true, Ordering::Relaxed);
        }
        cancelled.load(Ordering::Relaxed)
    };
    let ctl = photocraft_raster::Interrupt::cancel_only(&is_cancelled);
    let surface = composite_to_surface_interruptible(
        &doc,
        doc.bounds(),
        PixelFormat::RGBA8,
        None,
        &ctl,
    );
    assert!(surface.is_none());
    assert!(ctl.cancelled());
    assert!(checks.load(Ordering::Relaxed) >= 3);
}

#[test]
fn filter_layer_opacity_visibility_and_mask_are_honored() {
    let mut doc = filter_doc();
    let full = render(&doc, doc.bounds());
    doc.layers[2].opacity = 0.0;
    let base = render(&Document {
        layers: doc.layers[..2].to_vec(),
        ..doc.clone()
    }, doc.bounds());
    assert_eq!(render(&doc, doc.bounds()).px, base.px);
    doc.layers[2].opacity = 1.0;
    if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
        filters[0].visible = false;
    }
    let hidden = render(&doc, doc.bounds());
    assert_eq!(hidden.px[16 * 32 + 16], [0.0, 0.0, 0.0, 1.0]);
    if let LayerContent::Filter(filters) = &mut doc.layers[2].content {
        filters[0].visible = true;
    }
    doc.layers[2].mask = Some(LayerMask::hide_all());
    let masked = render(&doc, doc.bounds());
    assert_eq!(masked.px, hidden.px);
    assert_ne!(masked.px, full.px);
}
