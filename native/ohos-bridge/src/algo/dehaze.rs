//! 去雾滤镜
//! 借鉴 darktable 去雾 + 暗通道先验 (He et al., 2009)

use std::collections::VecDeque;

pub struct DehazeParams {
    pub strength: i32,   // 0-100
    pub radius: u32,     // 暗通道滤波半径
}

impl Default for DehazeParams {
    fn default() -> Self {
        Self { strength: 50, radius: 15 }
    }
}

/// 一维滑动窗口最小值（单调队列，均摊 O(1)/像素）。
fn min_filter_1d(src: &[u8], radius: usize) -> Vec<u8> {
    let len = src.len();
    if len == 0 {
        return Vec::new();
    }
    let mut out = vec![0u8; len];
    let mut deque: VecDeque<usize> = VecDeque::new();
    let mut right = 0usize;
    for i in 0..len {
        let end = (i + radius).min(len - 1);
        while right <= end {
            while let Some(&back) = deque.back() {
                if src[back] >= src[right] {
                    deque.pop_back();
                } else {
                    break;
                }
            }
            deque.push_back(right);
            right += 1;
        }
        let start = i.saturating_sub(radius);
        while let Some(&front) = deque.front() {
            if front < start {
                deque.pop_front();
            } else {
                break;
            }
        }
        out[i] = src[*deque.front().unwrap_or(&i)];
    }
    out
}

/// 暗通道：先取每像素 RGB 最小值，再做两趟 O(W*H) 最小值滤波。
fn dark_channel(pixels: &[u8], width: usize, height: usize, radius: usize) -> Vec<u8> {
    if width == 0 || height == 0 {
        return Vec::new();
    }
    let mut min_channel = vec![0u8; width * height];
    for i in 0..width * height {
        let p = i * 4;
        min_channel[i] = pixels[p].min(pixels[p + 1]).min(pixels[p + 2]);
    }

    let mut horiz = vec![0u8; width * height];
    for y in 0..height {
        let row = &min_channel[y * width..(y + 1) * width];
        let filtered = min_filter_1d(row, radius);
        horiz[y * width..(y + 1) * width].copy_from_slice(&filtered);
    }

    let mut dc = vec![0u8; width * height];
    let mut col = vec![0u8; height];
    for x in 0..width {
        for y in 0..height {
            col[y] = horiz[y * width + x];
        }
        let filtered = min_filter_1d(&col, radius);
        for y in 0..height {
            dc[y * width + x] = filtered[y];
        }
    }
    dc
}

fn estimate_atmospheric_light(pixels: &[u8], width: usize, height: usize, dc: &[u8]) -> u8 {
    let total = width * height;
    let top_count = (total as f32 * 0.001).max(1.0) as usize;
    let mut indexed: Vec<(u8, usize)> = dc.iter().enumerate().map(|(i, &v)| (v, i)).collect();
    indexed.sort_by(|a, b| b.0.cmp(&a.0));
    let mut max_val = 0u8;
    for i in 0..top_count.min(indexed.len()) {
        let idx = indexed[i].1;
        let pidx = idx * 4;
        let channel_max = pixels[pidx].max(pixels[pidx + 1]).max(pixels[pidx + 2]);
        max_val = max_val.max(channel_max);
    }
    max_val
}

pub fn apply_dehaze(pixels: &mut [u8], width: u32, height: u32, params: &DehazeParams) {
    let w = width as usize;
    let h = height as usize;
    if w == 0 || h == 0 {
        return;
    }
    let radius = params.radius as usize;
    let strength = params.strength as f32 / 100.0;

    let dc = dark_channel(pixels, w, h, radius);
    let atmosphere = estimate_atmospheric_light(pixels, w, h, &dc) as f32;
    if atmosphere < 1.0 {
        return;
    }

    let omega = 0.95;
    let t0 = 0.1;
    let mut transmission = vec![0f32; w * h];

    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let pidx = idx * 4;
            let cmin = pixels[pidx].min(pixels[pidx + 1]).min(pixels[pidx + 2]) as f32;
            let t = 1.0 - omega * (cmin / atmosphere).clamp(0.0, 1.0);
            transmission[idx] = t.clamp(t0, 1.0);
        }
    }

    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let pidx = idx * 4;
            let t = transmission[idx];
            for c in 0..3 {
                let i = pixels[pidx + c] as f32;
                let j = (i - atmosphere) / t + atmosphere;
                let j = j.clamp(0.0, 255.0);
                let blended = i + (j - i) * strength;
                pixels[pidx + c] = blended.clamp(0.0, 255.0) as u8;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image(w: usize, h: usize, f: impl Fn(usize, usize) -> [u8; 4]) -> Vec<u8> {
        let mut px = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let p = f(x, y);
                let i = (y * w + x) * 4;
                px[i..i + 4].copy_from_slice(&p);
            }
        }
        px
    }

    fn reference_dark_channel(pixels: &[u8], width: usize, height: usize, radius: usize) -> Vec<u8> {
        let mut dc = vec![255u8; width * height];
        let r = radius as i32;
        for y in 0..height {
            for x in 0..width {
                let mut min_val = 255u8;
                for dy in -r..=r {
                    for dx in -r..=r {
                        let ny = y as i32 + dy;
                        let nx = x as i32 + dx;
                        if ny >= 0 && ny < height as i32 && nx >= 0 && nx < width as i32 {
                            let pidx = (ny as usize * width + nx as usize) * 4;
                            let cmin = pixels[pidx].min(pixels[pidx + 1]).min(pixels[pidx + 2]);
                            min_val = min_val.min(cmin);
                        }
                    }
                }
                dc[y * width + x] = min_val;
            }
        }
        dc
    }

    #[test]
    fn dark_channel_matches_reference_for_small_radii() {
        let (w, h) = (7, 5);
        let px = image(w, h, |x, y| {
            [((x * 37 + y * 11) % 256) as u8, ((x * 13 + y * 29) % 256) as u8, ((x * 7 + y * 53) % 256) as u8, 255]
        });
        for radius in [0usize, 1, 2, 4] {
            assert_eq!(dark_channel(&px, w, h, radius), reference_dark_channel(&px, w, h, radius), "radius {radius}");
        }
    }

    #[test]
    fn dark_channel_radius_zero_is_rgb_min() {
        let px = image(4, 3, |x, y| [(x * 20) as u8, (y * 30) as u8, 200, 255]);
        let dc = dark_channel(&px, 4, 3, 0);
        for i in 0..12 {
            assert_eq!(dc[i], px[i * 4].min(px[i * 4 + 1]).min(px[i * 4 + 2]));
        }
    }

    #[test]
    fn zero_strength_is_identity() {
        let mut px = image(8, 8, |x, y| [(x * 20 + 30) as u8, (y * 20 + 40) as u8, 120, 255]);
        let before = px.clone();
        apply_dehaze(&mut px, 8, 8, &DehazeParams { strength: 0, radius: 2 });
        assert_eq!(px, before);
    }

    #[test]
    fn black_image_is_untouched() {
        let mut px = image(4, 4, |_, _| [0, 0, 0, 255]);
        let before = px.clone();
        apply_dehaze(&mut px, 4, 4, &DehazeParams { strength: 100, radius: 2 });
        assert_eq!(px, before);
    }
}