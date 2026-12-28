//! Selection Brush (upstream PhotoCraft PR #20485): paints a round brush stroke directly into
//! the selection, with stroke-level opacity, Add/Subtract composition and closed-stroke fill.

use photocraft_algo::selection::polygon_window;
use photocraft_geom::Rect;

/// Bounds the dab count for hostile or enormous input paths.
const MAX_DABS: usize = 20_000;

/// Paints `points` (document coordinates) into `old` (a `w × h` selection mask over `area`) and
/// returns the new mask. One call is one history step; unchanged pixels keep their exact values.
pub(crate) fn apply(
    old: &[f32],
    area: Rect,
    points: &[[f64; 2]],
    size: f32,
    hardness: f32,
    opacity: f32,
    subtract: bool,
) -> Vec<f32> {
    let mut out = old.to_vec();
    let (w, h) = (area.width() as usize, area.height() as usize);
    if old.len() != w * h || points.is_empty() || size <= 0.0 || opacity <= 0.0 {
        return out;
    }
    let radius = (size / 2.0).max(0.5) as f64;
    let soft = radius * (1.0 - (hardness.clamp(0.0, 100.0) / 100.0) as f64);
    let op = (opacity.clamp(0.0, 100.0) / 100.0) as f64;

    // Bounding window of the stroke, clipped to the canvas.
    let mut x0 = f64::INFINITY;
    let mut y0 = f64::INFINITY;
    let mut x1 = f64::NEG_INFINITY;
    let mut y1 = f64::NEG_INFINITY;
    for p in points {
        x0 = x0.min(p[0]);
        y0 = y0.min(p[1]);
        x1 = x1.max(p[0]);
        y1 = y1.max(p[1]);
    }
    let window = Rect::new(
        (x0 - radius).floor() as i32,
        (y0 - radius).floor() as i32,
        (x1 + radius).ceil() as i32 + 1,
        (y1 + radius).ceil() as i32 + 1,
    )
    .intersect(&area);
    if window.is_empty() {
        return out;
    }
    let (bw, bh) = (window.width() as usize, window.height() as usize);

    // 10% spacing round dabs, accumulated with the measured build-up `c + dab*(1-c)`.
    let spacing = (size as f64 * 0.1).max(0.5);
    let mut dabs: Vec<(f64, f64)> = Vec::new();
    for pair in points.windows(2) {
        let (ax, ay) = (pair[0][0], pair[0][1]);
        let (bx, by) = (pair[1][0], pair[1][1]);
        let dist = (bx - ax).hypot(by - ay);
        let steps = (dist / spacing).ceil().max(1.0) as usize;
        for i in 0..=steps {
            if dabs.len() >= MAX_DABS {
                break;
            }
            let t = i as f64 / steps as f64;
            let (dx, dy) = (ax + (bx - ax) * t, ay + (by - ay) * t);
            if dabs.last().is_none_or(|&(lx, ly)| (dx - lx).abs() + (dy - ly).abs() > 0.1) {
                dabs.push((dx, dy));
            }
        }
        if dabs.len() >= MAX_DABS {
            break;
        }
    }
    if dabs.len() < MAX_DABS {
        let last = points[points.len() - 1];
        let (lx, ly) = (last[0], last[1]);
        if dabs.last().is_none_or(|&(dx, dy)| (dx - lx).abs() + (dy - ly).abs() > 0.1) {
            dabs.push((lx, ly));
        }
    }

    let mut cov = vec![0.0f32; bw * bh];
    for (cx, cy) in dabs {
        let gx0 = ((cx - radius).floor() as i32).max(window.x0);
        let gy0 = ((cy - radius).floor() as i32).max(window.y0);
        let gx1 = ((cx + radius).ceil() as i32 + 1).min(window.x1);
        let gy1 = ((cy + radius).ceil() as i32 + 1).min(window.y1);
        if gx0 >= gx1 || gy0 >= gy1 {
            continue;
        }
        for gy in gy0..gy1 {
            let py = gy as f64 + 0.5;
            let row = (gy - window.y0) as usize * bw;
            for gx in gx0..gx1 {
                let px = gx as f64 + 0.5;
                let dist = (px - cx).hypot(py - cy);
                let c = if soft <= 0.0 {
                    f64::from(dist <= radius)
                } else {
                    ((radius - dist) / soft).clamp(0.0, 1.0)
                };
                if c > 0.0 {
                    let idx = row + (gx - window.x0) as usize;
                    cov[idx] = (cov[idx] as f64 + c * (1.0 - cov[idx] as f64)) as f32;
                }
            }
        }
    }

    // Closed strokes (Add only): close the gap with a straight line and fill the centre-line
    // polygon even-odd at the stroke's opacity (#20485).
    if !subtract && points.len() >= 3 {
        let first = points[0];
        let last = points[points.len() - 1];
        let gap = (last[0] - first[0]).hypot(last[1] - first[1]);
        let mean_side = ((x1 - x0) + (y1 - y0)) / 2.0;
        let gap_limit = 0.25 * mean_side + 0.7 * size as f64 - 6.0;
        if gap <= gap_limit {
            let mut poly: Vec<(f32, f32)> = points.iter().map(|p| (p[0] as f32, p[1] as f32)).collect();
            poly.push((first[0] as f32, first[1] as f32));
            let fill = polygon_window(&poly, area, window, true);
            for (c, f) in cov.iter_mut().zip(&fill) {
                *c = c.max(((*f as f64) * op) as f32);
            }
        }
    }

    // Stroke-level opacity, then exact 8-bit Add/Subtract composition with halves rounding up.
    for (i, c) in cov.iter().enumerate() {
        let o8 = ((*c as f64 * op * 255.0) + 0.5) as u32;
        if o8 == 0 {
            continue;
        }
        let gx = window.x0 as usize + i % bw;
        let gy = window.y0 as usize + i / bw;
        let idx = (gy - area.y0 as usize) * w + (gx - area.x0 as usize);
        let old8 = (old[idx].clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
        let new8 = if subtract {
            old8 - (old8 * o8 + 127) / 255
        } else {
            old8 + (o8 * (255 - old8) + 127) / 255
        };
        out[idx] = new8 as f32 / 255.0;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn area() -> Rect {
        Rect::new(0, 0, 64, 64)
    }

    fn mask() -> Vec<f32> {
        vec![0.0; 64 * 64]
    }

    #[test]
    fn hard_click_bounds_and_flat_opacity() {
        let m = apply(&mask(), area(), &[[32.0, 32.0]], 20.0, 100.0, 100.0, false);
        let mut count = 0;
        for y in 0..64 {
            for x in 0..64 {
                if m[y * 64 + x] > 0.0 {
                    assert!((x as f64 + 0.5 - 32.0).hypot(y as f64 + 0.5 - 32.0) <= 10.0 + 0.75, "outside the tip at {x},{y}");
                    count += 1;
                }
            }
        }
        assert!(count > 280 && count < 340, "tip pixels: {count}");
        assert_eq!(m[32 * 64 + 32], 1.0, "hard centre");

        let half = apply(&mask(), area(), &[[32.0, 32.0]], 20.0, 100.0, 50.0, false);
        assert_eq!(half[32 * 64 + 32], 128.0 / 255.0, "flat Opacity 50 gives 128");

        // Three Opacity 50 clicks build up 128 → 192 → 224.
        let mut cum = mask();
        for _ in 0..3 {
            cum = apply(&cum, area(), &[[32.0, 32.0]], 20.0, 100.0, 50.0, false);
        }
        assert_eq!(cum[32 * 64 + 32], 224.0 / 255.0);
    }

    #[test]
    fn add_and_subtract_compose_with_old_selection() {
        let a = apply(&mask(), area(), &[[20.0, 32.0]], 20.0, 100.0, 100.0, false);
        let b = apply(&a, area(), &[[32.0, 32.0]], 20.0, 100.0, 100.0, false);
        assert_eq!(b[32 * 64 + 32], 1.0, "second stroke adds");
        let c = apply(&b, area(), &[[32.0, 32.0]], 20.0, 100.0, 100.0, true);
        assert_eq!(c[32 * 64 + 32], 0.0, "subtract removes the overlap");
        assert_eq!(c[32 * 64 + 20], 1.0, "subtract leaves the rest");
    }

    #[test]
    fn soft_brush_falls_off_from_centre() {
        let m = apply(&mask(), area(), &[[32.0, 32.0]], 20.0, 0.0, 100.0, false);
        assert!(m[32 * 64 + 32] > 0.85);
        assert!(m[32 * 64 + 37] > 0.2 && m[32 * 64 + 37] < 0.6);
        assert_eq!(m[32 * 64 + 43], 0.0);
    }

    #[test]
    fn closed_stroke_fills_its_inside_and_open_stroke_does_not() {
        let square = [[16.0, 16.0], [48.0, 16.0], [48.0, 48.0], [16.0, 48.0], [17.0, 16.0]];
        let closed = apply(&mask(), area(), &square, 6.0, 100.0, 100.0, false);
        assert_eq!(closed[32 * 64 + 32], 1.0, "inside the closed loop is selected");
        let open = [[16.0, 16.0], [48.0, 16.0], [48.0, 48.0], [16.0, 48.0]];
        let open_mask = apply(&mask(), area(), &open, 6.0, 100.0, 100.0, false);
        assert_eq!(open_mask[32 * 64 + 32], 0.0, "open stroke does not fill");
        // Subtract never fills, even for a closed loop.
        let sub = apply(&mask(), area(), &square, 6.0, 100.0, 100.0, true);
        assert_eq!(sub[32 * 64 + 32], 0.0);
    }

    #[test]
    fn bad_params_and_out_of_canvas_strokes_are_noops() {
        let m = mask();
        assert_eq!(apply(&m, area(), &[], 20.0, 100.0, 100.0, false), m);
        assert_eq!(apply(&m, area(), &[[32.0, 32.0]], 0.0, 100.0, 100.0, false), m);
        assert_eq!(apply(&m, area(), &[[32.0, 32.0]], 20.0, 100.0, 0.0, false), m);
        assert_eq!(apply(&m, area(), &[[200.0, 200.0]], 20.0, 100.0, 100.0, false), m);
    }
}
