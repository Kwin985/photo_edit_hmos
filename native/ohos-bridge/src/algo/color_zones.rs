//! 分区调色（Color Balance RGB）
//! 借鉴 darktable color balance rgb

pub struct ColorZoneParams {
    pub shadow_rgb: [f32; 3],   // 阴影 R/G/B 增益
    pub mid_rgb: [f32; 3],      // 中间调 R/G/B 增益
    pub highlight_rgb: [f32; 3], // 高光 R/G/B 增益
}

impl Default for ColorZoneParams {
    fn default() -> Self {
        Self {
            shadow_rgb: [1.0, 1.0, 1.0],
            mid_rgb: [1.0, 1.0, 1.0],
            highlight_rgb: [1.0, 1.0, 1.0],
        }
    }
}

pub fn apply_color_zones(pixels: &mut [u8], width: u32, height: u32, params: &ColorZoneParams) {
    let w = width as usize;
    let h = height as usize;

    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let pidx = idx * 4;

            let lum = (pixels[pidx] as f32 * 0.2126
                + pixels[pidx + 1] as f32 * 0.7152
                + pixels[pidx + 2] as f32 * 0.0722) / 255.0;

            let shadow_w = (1.0 - lum * 3.0).clamp(0.0, 1.0);
            let mid_w = (1.0 - (lum - 0.5).abs() * 2.0).clamp(0.0, 1.0);
            let highlight_w = (lum * 3.0 - 2.0).clamp(0.0, 1.0);

            let total_w = shadow_w + mid_w + highlight_w;
            if total_w == 0.0 { continue; }

            let r_gain = (shadow_w * params.shadow_rgb[0]
                + mid_w * params.mid_rgb[0]
                + highlight_w * params.highlight_rgb[0]) / total_w;
            let g_gain = (shadow_w * params.shadow_rgb[1]
                + mid_w * params.mid_rgb[1]
                + highlight_w * params.highlight_rgb[1]) / total_w;
            let b_gain = (shadow_w * params.shadow_rgb[2]
                + mid_w * params.mid_rgb[2]
                + highlight_w * params.highlight_rgb[2]) / total_w;

            pixels[pidx] = (pixels[pidx] as f32 * r_gain).clamp(0.0, 255.0) as u8;
            pixels[pidx + 1] = (pixels[pidx + 1] as f32 * g_gain).clamp(0.0, 255.0) as u8;
            pixels[pidx + 2] = (pixels[pidx + 2] as f32 * b_gain).clamp(0.0, 255.0) as u8;
        }
    }
}