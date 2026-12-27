//! Camera Raw as a destructive filter: one whole-region develop pass with the
//! same selection masking and cancellation contract as the other filters.

use photocraft_color::SampleType;
use photocraft_geom::Rect;
use photocraft_raster::{Interrupt, Surface, from_rgba_into};

use super::CameraRaw;
use crate::Ctx;
use crate::fxutil::{rgba, set_rgba};
use crate::image::Image;

/// Pixels Camera Raw develops in one pass: the pipeline keeps RGBA f32 copies of
/// the region, so larger documents are refused instead of exhausting memory.
pub(crate) const MAX_PIXELS: usize = 64 * 1024 * 1024;

/// Clamp every control to the documented range so untrusted parameters cannot
/// turn into unbounded work (noise radii, `2^exposure`) or invalid curves.
pub(crate) fn clamped(p: &CameraRaw) -> Result<CameraRaw, String> {
    p.validate()?;
    let mut q = p.clone();
    q.temperature = q.temperature.clamp(-100.0, 100.0);
    q.tint = q.tint.clamp(-100.0, 100.0);
    q.exposure = q.exposure.clamp(-5.0, 5.0);
    for v in [
        &mut q.contrast,
        &mut q.highlights,
        &mut q.shadows,
        &mut q.whites,
        &mut q.blacks,
        &mut q.texture,
        &mut q.clarity,
        &mut q.dehaze,
        &mut q.vibrance,
        &mut q.saturation,
        &mut q.curve_highlights,
        &mut q.curve_lights,
        &mut q.curve_darks,
        &mut q.curve_shadows,
        &mut q.grade_balance,
        &mut q.vignette_amount,
        &mut q.vignette_roundness,
        &mut q.shadow_tint,
    ] {
        *v = v.clamp(-100.0, 100.0);
    }
    q.curve_splits = q.curve_splits.map(|v| v.clamp(0.0, 100.0));
    q.curve_splits.sort_by(|a, b| a.total_cmp(b));
    for band in [&mut q.hsl_hue, &mut q.hsl_sat, &mut q.hsl_lum] {
        for v in band.iter_mut() {
            *v = v.clamp(-100.0, 100.0);
        }
    }
    for wheel in [&mut q.grade_shadows, &mut q.grade_midtones, &mut q.grade_highlights, &mut q.grade_global] {
        wheel.hue = wheel.hue.clamp(0.0, 360.0);
        wheel.sat = wheel.sat.clamp(0.0, 100.0);
        wheel.lum = wheel.lum.clamp(-100.0, 100.0);
    }
    q.grade_blending = q.grade_blending.clamp(0.0, 100.0);
    q.sharpen_amount = q.sharpen_amount.clamp(0.0, 150.0);
    q.sharpen_radius = q.sharpen_radius.clamp(0.5, 3.0);
    q.sharpen_detail = q.sharpen_detail.clamp(0.0, 100.0);
    q.sharpen_masking = q.sharpen_masking.clamp(0.0, 100.0);
    q.noise_luminance = q.noise_luminance.clamp(0.0, 100.0);
    q.noise_luminance_detail = q.noise_luminance_detail.clamp(0.0, 100.0);
    q.noise_color = q.noise_color.clamp(0.0, 100.0);
    q.noise_color_detail = q.noise_color_detail.clamp(0.0, 100.0);
    q.grain_amount = q.grain_amount.clamp(0.0, 100.0);
    q.grain_size = q.grain_size.clamp(0.0, 100.0);
    q.grain_roughness = q.grain_roughness.clamp(0.0, 100.0);
    q.vignette_midpoint = q.vignette_midpoint.clamp(0.0, 100.0);
    q.vignette_feather = q.vignette_feather.clamp(0.0, 100.0);
    q.vignette_highlights = q.vignette_highlights.clamp(0.0, 100.0);
    if !matches!(q.vignette_style.as_str(), "highlightPriority" | "colorPriority" | "paintOverlay") {
        q.vignette_style = "highlightPriority".into();
    }
    for v in q.calibration_hue.iter_mut().chain(q.calibration_sat.iter_mut()) {
        *v = v.clamp(-100.0, 100.0);
    }
    // The filter always develops at full resolution; proxy scaling belongs to previews.
    q.pixel_scale = 1.0;
    Ok(q)
}

fn tiles(r: Rect, mut f: impl FnMut(Rect) -> Result<(), String>) -> Result<(), String> {
    let mut y = r.y0;
    while y < r.y1 {
        let y1 = y.saturating_add(64).min(r.y1);
        let mut x = r.x0;
        while x < r.x1 {
            let x1 = x.saturating_add(64).min(r.x1);
            f(Rect::new(x, y, x1, y1))?;
            x = x1;
        }
        y = y1;
    }
    Ok(())
}

/// Whole-owner Camera Raw develop; the selection and `area` only limit what is
/// written back. Returns the input unchanged when the settings are neutral.
pub(crate) fn apply_with(
    surface: &Surface,
    p: &CameraRaw,
    area: Rect,
    domain: Rect,
    selection: Option<&Surface>,
    ctl: &Interrupt<'_>,
) -> Result<Surface, String> {
    if ctl.cancelled() {
        return Err("camera raw cancelled".into());
    }
    let p = clamped(p)?;
    if p.is_identity() {
        return Ok(surface.clone());
    }
    // Develop the layer's own pixels: a small layer on a large canvas must not be
    // measured against empty canvas, and full-canvas layers keep the whole bounds.
    let domain = domain.intersect(&surface.content_bounds());
    let area = area.intersect(&domain);
    if area.is_empty() {
        return Ok(surface.clone());
    }
    let w = usize::try_from(i64::from(domain.x1) - i64::from(domain.x0)).map_err(|_| "camera raw domain is invalid")?;
    let h = usize::try_from(i64::from(domain.y1) - i64::from(domain.y0)).map_err(|_| "camera raw domain is invalid")?;
    let count = w.checked_mul(h).filter(|n| *n <= MAX_PIXELS).ok_or("camera raw area is too large")?;
    let mut px = vec![[0.0f32; 4]; count];
    surface.read_rgba_into(domain, &mut px);
    if ctl.cancelled() {
        return Err("camera raw cancelled".into());
    }
    let fmt = surface.format();
    super::develop(&mut px, w, h, &p, fmt.sample == SampleType::F32);
    let n = fmt.channels().max(1);
    let mut output = surface.clone();
    tiles(area, |tile| {
        if ctl.cancelled() {
            return Err("camera raw cancelled".into());
        }
        let original = surface.read_region(tile);
        let mut raw = vec![0.0f32; original.len()];
        let tw = tile.width() as usize;
        for (i, q) in raw.chunks_exact_mut(n).enumerate() {
            let x = (i % tw) + (tile.x0 - domain.x0) as usize;
            let y = (i / tw) + (tile.y0 - domain.y0) as usize;
            let src = px.get(y * w + x).copied().unwrap_or([0.0, 0.0, 0.0, 1.0]);
            from_rgba_into(&fmt, src, q);
        }
        if let Some(mask) = selection {
            let before = Image { rect: tile, ch: n, data: original.clone() };
            crate::mix_selection(&mut raw, tile, mask, &before, fmt.alpha);
        }
        if fmt.alpha {
            // Alpha-0 pixels keep their hidden colour, as the rest of the editor does.
            for (q, before) in raw.chunks_exact_mut(n).zip(original.chunks_exact(n)) {
                if before.last().is_some_and(|a| *a <= 0.0) {
                    q.copy_from_slice(before);
                }
            }
        }
        output.try_write_region(tile, &raw).map_err(|_| "camera raw could not write its result".to_string())
    })?;
    if ctl.cancelled() {
        return Err("camera raw cancelled".into());
    }
    ctl.progress(1.0);
    Ok(output)
}

/// Kernel fallback for direct `kernel` callers: develop the whole source and
/// crop `out`, keeping the surface's colour model and alpha.
pub(crate) fn run_image(src: &Image, out: Rect, ctx: &Ctx, p: &CameraRaw) -> Vec<f32> {
    let r = src.rect;
    let (w, h) = (r.width() as usize, r.height() as usize);
    let Some(count) = w.checked_mul(h).filter(|n| *n <= MAX_PIXELS) else {
        return src.crop(out);
    };
    if w == 0 || h == 0 {
        return src.crop(out);
    }
    let Ok(p) = clamped(p) else {
        return src.crop(out);
    };
    if p.is_identity() {
        return src.crop(out);
    }
    let mut px = vec![[0.0f32; 4]; count];
    for y in r.y0..r.y1 {
        for x in r.x0..r.x1 {
            let idx = (y - r.y0) as usize * w + (x - r.x0) as usize;
            px[idx] = rgba(ctx, src.px(x, y));
        }
    }
    super::develop(&mut px, w, h, &p, false);
    let n = src.ch.max(1);
    let mut res = src.crop(out);
    let ow = out.width() as usize;
    for (i, px_out) in res.chunks_exact_mut(n).enumerate() {
        let x = out.x0 + (i % ow) as i32;
        let y = out.y0 + (i / ow) as i32;
        let idx = (y - r.y0) as usize * w + (x - r.x0) as usize;
        if let Some(q) = px.get(idx) {
            let base = rgba(ctx, px_out);
            set_rgba(ctx, px_out, [q[0], q[1], q[2], base[3]]);
        }
    }
    res
}
