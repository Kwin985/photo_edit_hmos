//! 局部对比度（Clarity / Local Contrast）滤镜
//! 借鉴 darktable localcontrast / clarity 模块

pub struct ClarityParams {
    pub strength: i32,   // -100 到 100
    pub radius: u32,     // 1 到 100
}

/// 简化的局部对比度：使用积分图求局部均值，计算局部均值与原图差值。
pub fn apply_clarity(pixels: &mut [u8], width: u32, height: u32, params: &ClarityParams) {
    let w = width as usize;
    let h = height as usize;
    if w == 0 || h == 0 {
        return;
    }
    let strength = params.strength as f32 / 100.0;
    let radius = params.radius as usize;

    // 计算亮度图
    let mut lum = vec![0f32; w * h];
    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let pidx = idx * 4;
            lum[idx] = (pixels[pidx] as f32 * 0.2126
                + pixels[pidx + 1] as f32 * 0.7152
                + pixels[pidx + 2] as f32 * 0.0722) / 255.0;
        }
    }

    // 计算局部均值：积分图 O(W*H)，与半径无关（原框模糊为 O(W*H*r²)）。
    let stride = w + 1;
    let mut integral = vec![0f64; stride * (h + 1)];
    for y in 0..h {
        for x in 0..w {
            integral[(y + 1) * stride + (x + 1)] = lum[y * w + x] as f64
                + integral[y * stride + (x + 1)]
                + integral[(y + 1) * stride + x]
                - integral[y * stride + x];
        }
    }
    let mut mean = vec![0f32; w * h];
    for y in 0..h {
        let y0 = y.saturating_sub(radius);
        let y1 = (y + radius + 1).min(h);
        for x in 0..w {
            let x0 = x.saturating_sub(radius);
            let x1 = (x + radius + 1).min(w);
            let sum = integral[y1 * stride + x1]
                - integral[y0 * stride + x1]
                - integral[y1 * stride + x0]
                + integral[y0 * stride + x0];
            let count = (x1 - x0) * (y1 - y0);
            mean[y * w + x] = (sum / count as f64) as f32;
        }
    }

    // 应用 clarity：增强与局部均值的差异
    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let pidx = idx * 4;
            let diff = lum[idx] - mean[idx];
            let factor = 1.0 + diff * strength * 2.0;

            for c in 0..3 {
                let v = pixels[pidx + c] as f32 * factor;
                pixels[pidx + c] = v.clamp(0.0, 255.0) as u8;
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

    #[test]
    fn flat_image_is_untouched() {
        let mut px = image(8, 8, |_, _| [128, 128, 128, 255]);
        let before = px.clone();
        apply_clarity(&mut px, 8, 8, &ClarityParams { strength: 80, radius: 4 });
        assert_eq!(px, before);
    }

    #[test]
    fn zero_strength_is_identity() {
        let mut px = image(8, 8, |x, y| {
            [((x * 31) % 256) as u8, ((y * 47) % 256) as u8, 64, 255]
        });
        let before = px.clone();
        apply_clarity(&mut px, 8, 8, &ClarityParams { strength: 0, radius: 3 });
        assert_eq!(px, before);
    }

    #[test]
    fn positive_strength_changes_non_uniform_image() {
        let mut px = image(9, 9, |x, y| {
            let v = if x == 4 && y == 4 { 240 } else { 32 };
            [v, v, v, 255]
        });
        let before = px.clone();
        apply_clarity(&mut px, 9, 9, &ClarityParams { strength: 100, radius: 2 });
        assert_ne!(px, before);
    }

    #[test]
    fn radius_larger_than_image_is_finite_and_bounded() {
        let mut px = image(4, 4, |x, _| [((x * 60) % 256) as u8, 10, 20, 255]);
        apply_clarity(&mut px, 4, 4, &ClarityParams { strength: -100, radius: 100 });
        assert!(px.chunks_exact(4).all(|p| p[3] == 255));
    }
}