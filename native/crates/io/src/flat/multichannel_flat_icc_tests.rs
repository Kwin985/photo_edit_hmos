use std::sync::Arc;

use super::{export_flat, export_png_streamed, single_layer};
use photocraft_codecs as codecs;
use photocraft_codecs::Format;
use photocraft_cms::{Builtin, ColorSpace, Profile};
use photocraft_color::{Color, ColorMode, PixelFormat, SampleType};
use photocraft_doc::{AlphaChannel, Document, Layer, LayerContent};
use photocraft_geom::{Rect, Size};
use photocraft_raster::Surface;
use crate::ExportOptions;

/// A valid minimal 5-colour (`5CLR`) ICC profile with no 4-channel AToB/BToA tags.
fn five_color_profile() -> Vec<u8> {
    let name = b"Synthetic 5-Color\0";
    let desc_offset = 128 + 4 + 12;
    let desc_size = 12 + name.len() + 67;
    let total = (desc_offset + desc_size + 3) & !3;
    let mut bytes = vec![0u8; total];
    bytes[0..4].copy_from_slice(&(total as u32).to_be_bytes());
    bytes[8..12].copy_from_slice(&0x0240_0000u32.to_be_bytes());
    bytes[12..16].copy_from_slice(b"prtr");
    bytes[16..20].copy_from_slice(b"5CLR");
    bytes[20..24].copy_from_slice(b"XYZ ");
    bytes[36..40].copy_from_slice(b"acsp");
    // D50 illuminant (ICC s15Fixed16Number).
    bytes[68..72].copy_from_slice(&0x0000_F6D6u32.to_be_bytes());
    bytes[72..76].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    bytes[76..80].copy_from_slice(&0x0000_D32Du32.to_be_bytes());
    // Tag table: 1 `desc` tag.
    bytes[128..132].copy_from_slice(&1u32.to_be_bytes());
    bytes[132..136].copy_from_slice(b"desc");
    bytes[136..140].copy_from_slice(&(desc_offset as u32).to_be_bytes());
    bytes[140..144].copy_from_slice(&(desc_size as u32).to_be_bytes());
    bytes[desc_offset..desc_offset + 4].copy_from_slice(b"desc");
    bytes[desc_offset + 8..desc_offset + 12].copy_from_slice(&(name.len() as u32).to_be_bytes());
    bytes[desc_offset + 12..desc_offset + 12 + name.len()].copy_from_slice(name);
    let parsed = Profile::parse(&bytes).expect("synthetic 5CLR profile must parse");
    assert_ne!(parsed.color_space, ColorSpace::Rgb);
    bytes
}

/// A Multichannel document with two spot inks over white paper and an arbitrary `icc_profile`.
fn multichannel_inks_doc(icc: Option<Vec<u8>>) -> Document {
    let mut doc = Document::new("mc", Size::new(8, 4), ColorMode::Multichannel, SampleType::U8);
    doc.icc_profile = icc.map(Arc::new);
    let gray_fmt = PixelFormat::new(ColorMode::Grayscale, SampleType::U8, false);
    let mut cyan = Surface::new(gray_fmt);
    cyan.fill_rect(Rect::new(0, 0, 4, 4), &[1.0]);
    let mut magenta = Surface::new(gray_fmt);
    magenta.fill_rect(Rect::new(4, 0, 8, 4), &[1.0]);
    doc.channels.push(AlphaChannel { spot: Some((Color::rgb(0.0, 0.8, 0.9), 0.0)), ..AlphaChannel::new("Cyan", cyan) });
    doc.channels.push(AlphaChannel { spot: Some((Color::rgb(0.9, 0.1, 0.6), 0.0)), ..AlphaChannel::new("Magenta", magenta) });
    doc
}

fn assert_embedded_srgb(bytes: &[u8], label: &str) {
    let img = codecs::decode(bytes).expect(label);
    let icc = img.icc.as_ref().unwrap_or_else(|| panic!("{label}: expected embedded sRGB profile"));
    let profile = Profile::parse(icc).unwrap_or_else(|e| panic!("{label}: invalid embedded ICC: {e}"));
    assert_eq!(profile.color_space, ColorSpace::Rgb, "{label}: embedded profile must be RGB");
    assert_eq!(profile.description, Builtin::Srgb.description(), "{label}: Option 1 embeds sRGB");
}

/// Issue #36078: JPEG, TIFF and PNG (plus streamed PNG) exports of a Multichannel document
/// with a CMYK or 5-colour (`5CLR`) profile embed sRGB (never the non-RGB profile), respect
/// `embed_icc = false`, and round-trip with matching pixels and sRGB tag.
#[test]
fn multichannel_with_cmyk_or_5clr_profile_embeds_srgb_and_round_trips() {
    let profiles: [(&str, Vec<u8>); 2] = [("cmyk", Builtin::CoatedCmyk.profile().to_bytes().to_vec()), ("5clr", five_color_profile())];
    for (kind, profile_bytes) in profiles {
        let doc = multichannel_inks_doc(Some(profile_bytes));
        let expected = photocraft_compose::flatten(&doc);

        for (format, ext, tol) in [(Format::Png, "out.png", 0.01), (Format::Tiff, "out.tif", 0.01), (Format::Jpeg, "out.jpg", 0.08)] {
            let label = format!("{kind}/{format:?}");
            let res = export_flat(&doc, format, &ExportOptions::default()).unwrap();
            assert_embedded_srgb(&res.bytes, &label);

            // Round trip: re-import and verify the tag and pixels agree.
            let reopened = crate::import(ext, &res.bytes).unwrap().document;
            assert_eq!(reopened.mode, ColorMode::Rgb, "{label}: re-imported mode");
            let tag = reopened.icc_profile.as_ref().unwrap_or_else(|| panic!("{label}: re-imported doc missing ICC"));
            let parsed = Profile::parse(tag).unwrap();
            assert_eq!(parsed.color_space, ColorSpace::Rgb, "{label}: re-imported profile colour space");
            assert_eq!(parsed.description, Builtin::Srgb.description(), "{label}: re-imported profile is sRGB");

            let got = photocraft_compose::flatten(&reopened);
            for (x, y) in [(1, 1), (6, 1)] {
                let a = expected.get(x, y);
                let b = got.get(x, y);
                for c in 0..3 {
                    assert!((a[c] - b[c]).abs() <= tol, "{label} at ({x},{y}) ch {c}: expected {a:?}, got {b:?}");
                }
            }

            // With `embed_icc = false`, no profile is embedded.
            let mut no_icc = ExportOptions::default();
            no_icc.encode.embed_icc = false;
            let stripped = export_flat(&doc, format, &no_icc).unwrap();
            assert!(codecs::decode(&stripped.bytes).unwrap().icc.is_none(), "{label}: embed_icc=false must omit profile");
        }

        // Streamed PNG path must behave identically.
        let streamed = export_png_streamed(&doc, &ExportOptions::default(), &photocraft_raster::Interrupt::NONE, 2).unwrap();
        assert_embedded_srgb(&streamed.bytes, &format!("{kind}/streamed-png"));
    }
}

/// Issue #36078: A Multichannel document with a single plain RGB-format layer must not leak
/// its non-RGB profile on the `native` early-return path, and when that layer is translucent
/// it must composite over the Multichannel ink backdrop instead of skipping the compositor.
#[test]
fn multichannel_single_plain_layer_embeds_srgb_and_preserves_inks_under_transparency() {
    for (kind, profile_bytes) in [("cmyk", Builtin::CoatedCmyk.profile().to_bytes().to_vec()), ("5clr", five_color_profile())] {
        // 1. Opaque single plain RGB-format layer (hits `native` early return).
        let mut opaque_doc = multichannel_inks_doc(Some(profile_bytes.clone()));
        let mut surface = Surface::new(opaque_doc.pixel_format());
        surface.fill_rect(opaque_doc.bounds(), &[0.2, 0.5, 0.8, 1.0]);
        opaque_doc.layers.push(Layer::new("Layer", LayerContent::Raster(surface)));
        assert!(single_layer(&opaque_doc).is_some(), "{kind}: opaque layer uses single_layer");
        for (format, ext, tol) in [(Format::Png, "o.png", 0.01), (Format::Tiff, "o.tif", 0.01), (Format::Jpeg, "o.jpg", 0.06)] {
            let label = format!("opaque/{kind}/{format:?}");
            let res = export_flat(&opaque_doc, format, &ExportOptions::default()).unwrap();
            assert_embedded_srgb(&res.bytes, &label);
            let reopened = crate::import(ext, &res.bytes).unwrap().document;
            let px = photocraft_compose::flatten(&reopened).get(1, 1);
            for (c, want) in [0.2, 0.5, 0.8].into_iter().enumerate() {
                assert!((px[c] - want).abs() <= tol, "{label} ch {c}: {px:?}");
            }
        }

        // 2. Translucent single plain RGB-format layer over spot inks (must NOT skip compositor).
        let mut partial_doc = multichannel_inks_doc(Some(profile_bytes));
        let mut partial = Surface::new(partial_doc.pixel_format());
        partial.fill_rect(Rect::new(0, 0, 4, 4), &[0.9, 0.2, 0.1, 1.0]);
        partial_doc.layers.push(Layer::new("Partial", LayerContent::Raster(partial)));
        assert!(single_layer(&partial_doc).is_some(), "{kind}: fixture is a single plain layer");
        let expected = photocraft_compose::flatten(&partial_doc);
        for (format, ext, tol) in [(Format::Png, "p.png", 0.01), (Format::Tiff, "p.tif", 0.01), (Format::Jpeg, "p.jpg", 0.08)] {
            let label = format!("translucent/{kind}/{format:?}");
            let res = export_flat(&partial_doc, format, &ExportOptions::default()).unwrap();
            assert_embedded_srgb(&res.bytes, &label);
            let reopened = crate::import(ext, &res.bytes).unwrap().document;
            let got = photocraft_compose::flatten(&reopened);
            // Right half (x=6) is clear in the layer, so the Magenta spot ink must show through.
            let want = expected.get(6, 1);
            let actual = got.get(6, 1);
            for c in 0..3 {
                assert!((actual[c] - want[c]).abs() <= tol, "{label} right-half ink ch {c}: expected {want:?}, got {actual:?}");
            }
        }
    }
}

/// Issue #36078: Even when a Multichannel document carries a wide-gamut RGB profile (e.g.
/// Display P3), the Multichannel ink compositor renders in sRGB (`InkSpace::of` sets
/// `to_own = None` for non-RGB documents), so flat export embeds sRGB (Option 1).
#[test]
fn multichannel_with_wide_gamut_rgb_profile_embeds_srgb() {
    let doc = multichannel_inks_doc(Some(Builtin::DisplayP3.profile().to_bytes().to_vec()));
    for format in [Format::Png, Format::Tiff, Format::Jpeg] {
        let res = export_flat(&doc, format, &ExportOptions::default()).unwrap();
        assert_embedded_srgb(&res.bytes, &format!("p3/{format:?}"));
    }
}

/// Issue #36078: A Multichannel document with an unparsable ICC profile exports cleanly
/// without panicking and embeds sRGB.
#[test]
fn multichannel_with_unparsable_profile_exports_without_panicking() {
    let bogus = b"not-a-valid-icc-profile".to_vec();
    let inks_only = multichannel_inks_doc(Some(bogus.clone()));
    let mut with_layer = multichannel_inks_doc(Some(bogus));
    let mut surface = Surface::new(with_layer.pixel_format());
    surface.fill_rect(with_layer.bounds(), &[0.3, 0.6, 0.4, 1.0]);
    with_layer.layers.push(Layer::new("Layer", LayerContent::Raster(surface)));

    for (name, doc) in [("inks", &inks_only), ("layer", &with_layer)] {
        for format in [Format::Png, Format::Tiff, Format::Jpeg] {
            let res = export_flat(doc, format, &ExportOptions::default()).unwrap();
            assert_embedded_srgb(&res.bytes, &format!("unparsable/{name}/{format:?}"));
        }
    }
}
