# T4 性能引擎调研：libvips / ImageMagick / Rust 图像生态

调研问题：从 libvips、ImageMagick 与 Rust 图像生态（photon、image-rs 及周边 crate）提炼可提升 photocraft Rust 算法核（crates/algo 滤镜算法、crates/compute SIMD+NNR 算力自适应）性能与实现质量的技术。

调研日期：2026-11-27。证据等级标注：**[一手代码]**（仓库源码）、**[官方文档]**、**[二手讨论]**（仅线索）。本地工作区无项目源码（只有 .zwork/background/），"落到本项目"一栏按共享上下文描述（algo=61 滤镜、compose、compute=NEON/SSE2+NNR、io 六格式）给建议，属**推断**。

> 注：任务原指定输出到 `.zwork/research/t4-perf-engines.md`，但平台限制 `.zwork/` 不可写，故落盘于 `research/t4-perf-engines.md`。

---

## 一、libvips 流式 / 分块 / 低内存设计

### 1.1 Partial image：像素是"函数"不是"数组"（按需生成）
**是什么**：libvips 不为中间结果存整幅图，partial image 只存一个 start/generate/stop 三段函数，`vips_region_prepare(rect)` 按需计算任意矩形区域的像素；已算过的 buffer 会被缓存复用。
**为何值得学**：内存占用与图幅解耦——只留当前正在处理的几条带在 RAM；start/generate/stop 三段式把"分配/同步"与"纯计算"分开，generate 之间互不通信，天然多线程安全。整条流水线搭好后运行期几乎零分配。
**落到本项目**：algo 的滤镜链（调整→混合→导出）不要为每一步物化整幅 `Vec<u8>`；定义 `trait TileSource { fn gen(&self, rect: &Rect, out: &mut [u8]) }`，compose/doc 的图层合成改为"对每个输出 tile 拉取所需输入区域"，中间结果用 `Rc<Buffer>`/copy-on-write 指针调整代替像素拷贝（libvips 大多数操作靠"只改指针"避免复制）。UI 预览路径（画布视口 tile）与导出路径共用同一 tile 生成函数。
**来源**：[How it works — libvips 官方架构文档](https://www.libvips.org/API/current/How-it-works.html)（Regions / Partial images / Operations 节）**[官方文档]**

### 1.2 滚动窗口的流式数据源与 write-behind 数据汇
**是什么**：读大文件时只保持"少数几条扫描线的滚动窗口"随线程需求上下移动；写盘时 sink 维护 ≥2 个与图等宽的缓冲，工作线程并行填 tile，独立后台线程看到某缓冲填满就整块写盘（write-behind），读、算、写三段重叠并行。
**为何值得学**：加载/处理/保存重叠，隐藏 IO 延迟；对非随机访问格式有专门的 sequential 模式（gaussblur 即标记 `VIPS_OPERATION_SEQUENTIAL`），保证解码器只前向推进、每行只解压一次。
**落到本项目**：io crate 的 PNG/JPEG/WebP 解码已具备流式能力；导出六格式时把"编码"放到独立线程做 write-behind（已有的异步 NAPI 之上再加 io 内部流水线）；algo 中卷积类滤镜标记"顺序访问"，从 doc 拉数据时用行窗口而非整图。
**来源**：同上（Data sources / Data sinks 节，含 sink 双缓冲示意图）；`VIPS_OPERATION_SEQUENTIAL` 见 [libvips/libvips · libvips/convolution/gaussblur.c](https://github.com/libvips/libvips/blob/master/libvips/convolution/gaussblur.c)（`operation_class->flags = VIPS_OPERATION_SEQUENTIAL;`）**[官方文档]+[一手代码]**

### 1.3 横向线程模型：每线程一份轻量流水线副本
**是什么**：多数库在每个算子内部用 OpenMP 切片并行；libvips 把并行放进 IO 层——每个线程持有整条流水线的一个"极轻的可写状态副本"，各自推进互不干扰；输出每个 tile 只需 4 次锁操作，与流水线长度无关。
**为何值得学**：锁开销不随线程数与算子数增长，SMP 近线性扩展；"几乎无 tile、几乎无锁"的区域重叠策略省掉 tile 边缘同步。
**落到本项目**：compute 的并行入口不要做"算子内分片再串行拼接"，而是"行带/task 队列 + 每任务自带全部只读参数 + 可写状态局部化"；用 rayon 的 `par_chunks_exact_mut(width*C)` 或自建工作窃取队列，避免共享计数器热路径；doc 图层树渲染出一个只读快照，多线程各自从快照生成 tile。
**来源**：[Why is libvips quick](https://github.com/libvips/libvips/wiki/Why-is-libvips-quick)（Threaded IO system / almost tile-less / almost lock-less 节）；How-it-works（"four lock operations per output tile"）**[官方文档]**

### 1.4 操作缓存（operation cache）与失效信号
**是什么**：操作无副作用 ⇒ 可按"操作名+全部参数"哈希缓存结果，默认 LRU 保留最近 100 次调用；有副作用的操作对图像发 invalidate 信号，下游缓存级联失效。
**为何值得学**：编辑器场景里"同一图层同一参数的预览反复求值"极常见，参数级哈希命中可直接跳过整段计算。
**落到本项目**：algo/compose 建 `OpCache: HashMap<u64, Arc<Buffer>>`（key = 算子 ID + 参数哈希 + 输入版本号），doc 图层任何编辑递增版本号触发级联失效；导出前先查缓存；LRU 上限按内存预算分档动态设定（高端机可放宽）。
**来源**：How-it-works（Operation cache 节：默认 100 条、invalidate 信号）**[官方文档]**

### 1.5 SIMD 抽象用 Highway 式运行时分发（官方口径：3–4×）
**是什么**：libvips 用 Google Highway 做向量化：同一操作写一份，运行时按 CPU 能力派发到最优实现（含 SVE 等可变长向量），官方口径 SIMD 通常带来 3–4 倍加速。
**为何值得学**：手机 SoC 碎片化（Cortex-A55/A7xx 混合），编译期定死 ISA 会丢失后端能力；运行时探测 + 多版本内核是成熟做法。
**落到本项目**：compute 在现有 NEON/SSE2 双路径上加"运行时探测层"（桌面 x86 探测 AVX2；ARM 侧 NEON 是基线，无需探测），参照 simdeez 的 `simd_runtime_generate!` 宏模式（见 §3.1）；重算子（blur/resize/色彩空间）优先做 SIMD 版并给 scalar 保底。
**来源**：How-it-works（SIMD optimisations 节："VIPS uses Highway… SIMD typically speeds operations up by a factor of three or four"）**[官方文档]**

---

## 二、大半径模糊：降采样 / 金字塔 / 线性时间近似

### 2.1 IM 官方技巧：先缩后糊再放大（大 σ 必用）
**是什么**：ImageMagick Usage 文档明确：大 σ 模糊慢的原因是核窗口大；技巧是先把图缩小、在小图上模糊、再放大——放大那一步本身贡献一半模糊量，"放大步的 σ 只需取目标 σ 的一半（尺寸翻倍时）"。官方定位：适合"σ≥10 的现代数码照片级大图"。
**为何值得学**：计算量下降与面积缩小同阶（×4~×16），而视觉结果对"精确高斯"不敏感；这是移动端最省的工程解。
**落到本项目**：algo 的 gaussblur 增加自适应路径：`σ ≥ 8px`（或核半径 > 24）时走 `shrink(2^k) → 小图 blur(σ/2^k) → upsample(2^k) → 收尾小 σ`；k 取到核半径 ≤ 8 为止。libvips 的 gaussblur 本身不这么做（见 2.3 对照），说明这是可选优化而非默认。
**来源**：[ImageMagick Usage — Blur: "Large Blur using Resize"](https://legacy.imagemagick.org/Usage/blur/)（"The technique is basically shrink the image, then enlarge it again… the sigma setting (used only on the enlargement step) is only half that actually desired as you are also doubling the image size… meant to be used for very very large sigma values… sigma of 10 or more"）**[官方文档]**

### 2.2 三趟 box 滑动窗口 = 任意半径线性时间（三源印证）
**是什么**：用 3 次不同宽度的 box 模糊（滑窗累加，每像素 O(1)，首/中/尾三段边界处理）近似高斯；`boxes_for_gauss(σ,3)` 给出三次 box 宽度。Rust 生态三处独立采用：photon `conv::gaussian_blur`（完整手写滑窗实现）；image 0.25 的 `imageops::fast_blur`（文档注明引自 Kovesi 2010《Fast Almost-Gaussian Filtering》）；fastblur crate（"Fast (linear time) implementation of the Gaussian Blur"，源自 ivank.net 博文）。
**为何值得学**：O(w·h) 与半径无关，滑窗整数累加器天然 SIMD 友好；移动端交互预览的最佳默认实现。
**落到本项目**：compute 提供 `box_blur_h/v` 滑窗内核（u32 累加器，iarr 用乘法代替除法），algo 的 gaussblur 全半径走 3-box 路径；photon 的 `boxes_for_gauss` 与三段边界循环可直接移植（Apache-2.0；其 ping-pong 双缓冲写法需改成 TileSource 约定）。垂直趟按列步进 stride=width*4 访存差，可先转置或按 tile 高度分块做列内滑窗。
**来源**：[photon conv.rs — gaussian_blur / boxes_for_gauss](https://github.com/silvia-odwyer/photon/blob/master/crate/src/conv.rs) **[一手代码]**；[image::imageops::fast_blur 文档](https://docs.rs/image/latest/image/imageops/fn.fast_blur.html)（"Approximation of Gaussian blur… Source: Kovesi, P.: Fast Almost-Gaussian Filtering, DICTA 2010"）**[官方文档]**；[fastblur crate 文档](https://docs.rs/fastblur/latest/fastblur/)（"Fast (linear time)… Original taken from http://blog.ivank.net/fastest-gaussian-blur.html"）**[一手代码]**

### 2.3 libvips 对照：可分离高斯核 + min_ampl 截断（大 σ 的反面教材）
**是什么**：libvips `vips_gaussblur` = `vips_gaussmat(σ, min_ampl, separable) + vips_convsep`：核由 min_ampl（幅度下限，默认 0.2）决定大小而非固定 3σ；σ<0.2 直接 copy；convsep 保证先横向后纵向两趟。
**为何值得学**：两条铁律可迁移——(a) 模糊永远可分离（两趟 1D，IM 文档称 -blur（两趟 1D 正交卷积）比 -gaussian-blur（2D 柱面卷积）快 10 倍以上）；(b) 核宽由精度需求（幅度截断）而非 σ 直接决定，同等视觉质量下核更小。但注意 libvips 对大 σ 没做降采样优化——我们应做（2.1）。
**落到本项目**：algo 所有卷积算子统一走 `convsep`（水平+垂直）抽象；核生成函数带 min_ampl 参数；边缘处理统一"复制边界 padding"一次做完，避免每像素分支。
**来源**：[gaussblur.c（min_ampl 默认 0.2、separable、convsep、σ<0.2 copy）](https://github.com/libvips/libvips/blob/master/libvips/convolution/gaussblur.c)；[IM Usage Blur — "Blur vs Gaussian Blur Operators"（10x 差距）](https://legacy.imagemagick.org/Usage/blur/) **[一手代码]+[官方文档]**

### 2.4 StackBlur：预览档备选 + 线性色彩空间警示
**是什么**：StackBlur（Mario Klingemann）滑动窗口近似，stackblur crate 提供 `blur / blur_horiz / blur_vert`，文档明言"Input is expected to be in linear RGB color space"；fastblur 同样快但仅支持 3 通道。
**为何值得学**：交互拖动滑杆时的草稿质量档；同时提醒模糊应在**预乘 alpha + 线性光**下做——image-rs 的 blur/fast_blur 文档均写明"This method assumes alpha pre-multiplication… assumes that the input is scene-linear light. If it is not, color distortion may occur"。
**落到本项目**：algo 预览管线：缩小画布→stackblur→放大；正式导出用 2.1/2.2。模糊前统一预乘 alpha、在 cms 里转线性光（或至少记录该假设），半透明图层模糊不做预乘会出现黑晕。
**来源**：[stackblur crate 文档](https://docs.rs/stackblur/latest/stackblur/)；[image::imageops::blur 文档](https://docs.rs/image/latest/image/imageops/fn.blur.html)（premultiplication / scene-linear 声明）**[一手代码]+[官方文档]**

---

## 三、SIMD 向量化模式

### 3.1 simdeez：一份代码 → SSE2/SSE41/AVX2/AVX-512/NEON/WASM-SIMD，运行时或编译期选择
**是什么**：稳定版 Rust 的 SIMD 抽象库：宏 `simd_runtime_generate!` 同时生成 `f_sse2 / f_sse41 / f_avx2 / f_avx512 / f_neon / f_runtime_select` 各版本；Intel 命名风格（`_mm_add_ps`→`add_ps`），运算符重载，no_std 可用。
**为何值得学**：compute 目前 NEON/SSE2 两套手写内核的痛点是"同一算法维护两份"；simdeez 模式（泛型 `S: Simd` + 宏派发）一条内核两 ISA，还能低成本扩 AVX2/AVX-512。`std::simd`（portable_simd）截至当前 nightly 仍是实验特性，不能依赖。
**落到本项目**：compute 建一层 `trait SimdKernel`（或直接引入 simdeez，MIT）：点运算、可分离卷积、色彩矩阵各写一份泛型内核；ARM 上 NEON 宽 16B、x86 SSE2 宽 16B 同宽，AVX2/AVX-512 版本仅桌面分支收益。内核里用 `S::Vf32::WIDTH` 常量驱动主循环 + scalar 收尾（宏示例即此结构）。
**来源**：[simdeez crate 文档](https://docs.rs/simdeez/latest/simdeez/)（功能清单与示例宏展开）；[core::simd nightly 文档](https://doc.rust-lang.org/nightly/core/simd/index.html)（"nightly-only experimental API (portable_simd #86656)"）**[一手代码]+[官方文档]**

### 3.2 fast_image_resize：像素格式 × ISA 全矩阵 + 运行时 CpuExtensions + 基准口径
**是什么**：纯 Rust resize 库，对 U8/U8x2/U8x3/U8x4/U16*/F32* 逐格式提供 SSE4.1/AVX2/NEON/Wasm32 SIMD128 实现；`Resizer::set_cpu_extensions(CpuExtensions::Sse4_1)` 运行时切换；README 基准：4928×3279→852×567 Bilinear，image crate 78.41ms / libvips 5.67ms / fir-avx2 3.53ms（单线程）。
**为何值得学**：示范了"逐格式特化 + ISA 矩阵 + 运行时选择"的完整工程结构，以及 RGBA8 的 `乘 alpha → resize → 除 alpha` 管线；同时提醒 LLVM 1.95-1.98 在 wasm SIMD128 上有回归（引用 rust-lang#157456）——升级工具链需回归测试。
**落到本项目**：compute 的 resize（画布缩放/导出降采样）参照其预乘-还原管线与逐格式内核；基准脚本固定同一 nasa 图口径便于跟踪回归；io 升级 Rust 版本时注意该回归问题。
**来源**：[fast_image_resize README（支持矩阵、基准表、colorspace 说明、rayon）](https://github.com/Cykooz/fast_image_resize) **[一手代码]**

### 3.3 RGBA 去交错（deinterleave）再算：NEON/SSE 通用模式
**是什么**：RGBA 交错存储会让 SIMD 通道错位：先 `vld4`(NEON)/shuffle(SSE) 把 R/G/B/A 各自聚成连续向量再运算，写回再交错。fast_image_resize 对 U8x4 的 alpha 除法即专门实现。
**为何值得学**：点运算/色彩矩阵若直接在交错数据上做会浪费一半通道；去交错后同一内核按单通道全宽处理，吞吐翻倍级。
**落到本项目**：compute 内核统一约定：入口先 `deinterleave_rgba`（NEON `vld4q_u8`、SSE `punpck` 序列），核心循环只碰连续通道向量，出口 `interleave`；对 61 个滤镜中的点类（白平衡/曝光/曲线 LUT）立即收益。
**来源**：[fast_image_resize README（像素格式矩阵、U8x4 alpha 除法说明）](https://github.com/Cykooz/fast_image_resize)；libvips Highway 派发机制（How-it-works）**[一手代码]+[官方文档]**

### 3.4 LUT 查表是 u8 点运算的最优解 + rayon 行并行
**是什么**：photon `adjust_contrast` 用 256 项 LUT（`(259·(c+255))/(255·(259-c))` 对比度公式）逐像素查表；imageproc `match_histogram` 用逆 CDF 的 256 项 LUT 做直方图匹配；imageproc `equalize_histogram_mut` 用 rayon `par_iter_mut` 并行查表（注释了为何用 `get_unchecked`：实测 1.1× 收益，256 项表保证安全）。
**为何值得学**：u8 点运算走 LUT 后每像素只剩一次查表；NEON `tbl`/SSE `pshufb` 受 16B 表限制，实用做法是标量查表 + 按行并行（imageproc 的取舍即此），或把曲线烘成宽表再向量化。跨 ISA 一致且无分支。
**落到本项目**：algo 的色阶/曲线/曝光/对比度全部烘成 256×N LUT 后走"LUT + rayon 行并行"统一内核；`map_without_alpha`（imageproc 的 alpha 旁路方法）直接借鉴：点运算永不改 alpha。
**来源**：[photon effects.rs — adjust_contrast（LUT 公式）](https://github.com/silvia-odwyer/photon/blob/master/crate/src/effects.rs) **[一手代码]**；[imageproc contrast.rs — match_histogram 逆 CDF LUT、equalize_histogram_mut 的 rayon+unchecked 注释](https://github.com/image-rs/imageproc/blob/master/src/contrast.rs) **[一手代码]**

### 3.5 积分图（summed-area table）：局部均值/局部统计 O(1) 化
**是什么**：imageproc `adaptive_threshold` 先 `integral_image::<_, u32>`，每个像素的 (2r+1)² 窗口均值用 4 次角点读数 `sum_image_pixels` 得到。
**为何值得学**：局部对比度/局部自适应类操作（含 CLAHE 的 tile 直方图、局部均值白平衡）用积分图把每像素成本与窗口半径解耦。
**落到本项目**：compute 提供共享 `IntegralImage<u32/u64>` 工具；algo 的"清晰度/局部对比度"底座、锐化蒙版（局部方差）、局部自适应阈值全部复用；边界用 clamp 取角点（imageproc 做法）。
**来源**：[imageproc contrast.rs — adaptive_threshold 用 integral_image](https://github.com/image-rs/imageproc/blob/master/src/contrast.rs)（`let integral = integral_image::<_, u32>(image); … sum_image_pixels(&integral, …)`）**[一手代码]**

---

## 四、缓存与并发

### 4.1 每线程 CacheView：共享像素缓存的无锁读模式
**是什么**：ImageMagick 像素缓存不直接暴露指针，线程通过 `AcquireAuthenticCacheView / AcquireVirtualCacheView` 获取私有视图，按矩形 `Get/Queue/SyncCacheView*Pixels` 批量进出；authentic（可写）与 virtual（只读 + VirtualPixel 边缘策略）分开。
**为何值得学**："一缓存多视图、每线程一视图、按矩形批量拿放"是 CPU 端并行像素访问的通用范式，避免全局锁与逐像素开销；virtual pixel 把边缘外推策略（ClampToEdge 等）统一进视图层。
**落到本项目**：compute 的 tile 调度器：每 worker 从 `FrameStore` 领取行带视图（`&mut [u8]` 分区 + 输入侧只读视图带边缘 pad），禁共享可变别名；algo 算子签名统一 `fn run(&self, vin: &View, vout: &mut ViewMut, edge: EdgeMode)`。
**来源**：[ImageMagick CacheView API（Acquire/Get/Queue/Sync 全家桶）](https://imagemagick.org/api/cache-view.php) **[官方文档]**

### 4.2 内存限额与记账：image Limits / IM resource limits
**是什么**：image crate 的 `Limits { max_image_width, max_image_height, max_alloc }`：宽高为**严格**限额，`max_alloc`（默认 512MiB，含输出缓冲）为尽力限额，解码器用 `reserve()/free()` 记账；IM 另有 `-limit memory/area/map/disk` 与 policy.xml 资源限额体系。
**为何值得学**：photocraft 已有"内存预算分档"，解码层需要与之一致的硬限额 API，而不是事后 OOM。
**落到本项目**：io crate 所有解码器入口接 `Budget`（对齐 image `Limits` 语义：尺寸硬限、字节数软限+记账）；解码中间缓冲都过 `reserve()`；超限返回结构化错误供 UI 降档。
**来源**：[image::Limits 文档](https://docs.rs/image/latest/image/struct.Limits.html)（字段语义、strict/non-strict、默认 512MiB）**[官方文档]**

### 4.3 解码器选型：zune-jpeg / png / dav1d 已被 image 0.25 验证
**是什么**：image 0.25 依赖清单：JPEG 走 `zune-jpeg 0.5`（文档声明"SSE and AVX accelerated functions… FAST and accurate 32 bit IDCT… RGBA/RGBX 色彩转换"；0.5 起 I/O 改为 `ZCursor`/`Read+Seek` 流式，可 `decode_headers()` 先取尺寸），PNG 走 `png 0.18`，WebP 走 `image-webp`，AV1 可选 `dav1d`，ICC 走 `moxcms`，并行可选 `rayon`。
**为何值得学**：这些是 image-rs 社区实测后的默认答案，直接对齐 photocraft io 六格式（PSD/PNG/JPEG/WebP/TIFF/HEIC）路线，避免自研 SIMD 解码。
**落到本项目**：io 的 JPEG/HEIC 路径确保走 zune-jpeg / dav1d（或平台硬解）而非纯软解；解码先 `decode_headers()` 判尺寸再分配（配合 4.2 Budget）；zune 的 `set_use_unsafe(false)` 可做安全模式。
**来源**：[zune-jpeg 文档（SIMD 特性、ZCursor 流式、decode_headers）](https://docs.rs/zune-jpeg/latest/zune_jpeg/)；[image::imageops::blur 文档页依赖清单（0.25.x）](https://docs.rs/image/latest/image/imageops/fn.blur.html) **[官方文档]**

### 4.4 photon 的反面教训：无并行 + 质量参差
**是什么**：photon 全库单线程、逐像素标量循环；实测源码存在明显 bug：`effects::primary()` 每个像素都读 `raw_pixels[0..2]` 常量而非当前下标；`effects::halftone()` 只 `put_pixel(x,y,px1)`，px2–px4 的写入被注释掉。
**为何值得学**：清单广 ≠ 质量高；61 个滤镜要靠"基准 + 黄金图快照测试"兜底，否则会复刻同类 bug。
**落到本项目**：algo 每个滤镜配 (a) criterion 微基准 (b) 固定输入的 golden PNG 快照 (c) 与参考实现（IM 命令/专家脚本）的参数对齐表；CI 断言三者。
**来源**：[photon effects.rs（primary/halftone）](https://github.com/silvia-odwyer/photon/blob/master/crate/src/effects.rs) **[一手代码]**

---

## 五、值得抄的滤镜实现

### 5.1 胶片颗粒：photon `noise::film_grain`（一手代码全文可得）
**是什么**：内联 XorShift32（`state^=<<13; ^=>>17; ^=<<5`，零种子回退 0xBAD5EED）；强度 clamp[0,1]，`max_grain = intensity*127.5`；**中间调加权** `midtone_weight = 1 - |luma/255 - 0.5|·2`（黑/白处颗粒归零，50% 灰最强），`grain = (rand-0.5)·2·grain_scale·midtone_weight`；`monochrome=true` 每像素一个样本三通道共享（银盐感），false 时三通道独立采样（彩色胶片的色偏颗粒）。README 注明来自 PR #216（2026 年随新版发布）。
**为何值得学**："物理动机 + 实现简单 + 天然可并行"的样板；每像素仅一次 PRNG + 少量 FLOP；带可复现 seed。
**落到本项目**：algo 移植该公式；SIMD 化建议：PRNG 每行不同 seed（或预生成 256×256 可平铺 grain 纹理 + 双线性采样，对 NPU 友好）；`midtone_weight` 烘进 256 项 LUT（luma→weight）；`seed` 入图层参数哈希（配合 §1.4 缓存）。对照组：IM 的胶片颗粒走 `-attenuate 0.4 +noise Gaussian`（`-attenuate`：加噪时减弱/增强，默认 1.0；IM 论坛语境 attenuate="thin out"）。
**来源**：[photon noise.rs — film_grain 全文](https://github.com/silvia-odwyer/photon/blob/master/crate/src/noise.rs) **[一手代码]**；[photon README — PR #216 更新说明](https://github.com/silvia-odwyer/photon#latest-updates) **[官方文档]**；[IM7 选项 -attenuate 定义](https://imagemagick.org/command-line-options) **[官方文档]**；[Simulating Film Grain（IM 论坛，二手）](https://jqmagick.imagemagick.org/discourse-server/viewtopic.php?t=14850)

### 5.2 清晰度 / 局部对比度（三段式实现菜单）
**是什么**：IM7 **没有** `-clarity` 选项（已核对官方选项索引）。局部对比度的可用积木：`-clahe 宽x高%+bins+clip-limit`（tile 化 CLAHE，官方建议 clip-limit 2–3 起步、tile 应大于要保留的特征、bins 默认 128）；`-adaptive-sharpen`（"边缘处效果递增"的 σ 驱动锐化）；大半径低强度 USM（`-unsharp 0xσ+gain+threshold`，"convolved with a Gaussian operator… radius 0 to auto"）；`-lat`（窗口均值±offset 的局部自适应阈值）。
**为何值得学**：清晰度 = 大 σ 模糊出的低频 + 高通增强/压暗，工程上就是"低频层 + 中间调保护 + soft-light/overlay 混合"；CLAHE 提供免调参的局部对比度基座。
**落到本项目**：algo 实现 `clarity(radius, strength)`：① 2.1 降采样路径取低频 L；② high-pass = I - L；③ overlay 提升细节层（中性点 50% 灰保证平场不动）；④ 可选"边缘权重"蒙版。另实现 `clahe(tile,bins,clip)`（tile 直方图 u16 计数；手机分辨率下 tile≤256px）。
**来源**：[IM7 选项页 -clahe/-lat/-unsharp 定义](https://imagemagick.org/command-line-options)（本地存档 `.zwork/runs/b3fe1d1c/fetch_content-call_1a3ecafdb73.md` 行 1272/3944/6305）**[官方文档]**；[IM Usage Blur — Sharpening/Unsharp 节](https://legacy.imagemagick.org/Usage/blur/) **[官方文档]**

### 5.3 白平衡：IM `-white-balance` = Lab 灰世界 + vibrance 保护
**是什么**：IM7 定义："Applies white balancing to an image according to a grayworld assumption in the LAB colorspace. Use -define white-balance:vibrance=value% to change the color vibrance of the a & b channels."；对照组 `-auto-gamma`（均值拉到 50% 灰的 gamma 估计，官方注明大天空/大阴影会失灵）、`-linear-stretch`（直方图 bin 定区间再 level，比 auto-level 抗离群点）。
**为何值得学**：Lab 的 a/b 通道是色偏的直接度量，灰世界只动 a/b 均值不动 L，天然不破坏明暗结构；vibrance 钩子解决"灰世界把饱和色拉灰"的副作用。
**落到本项目**：algo `auto_wb`：转 Lab（cms 已有 ICC 基座）→ a/b 均值归零（按 strength 插值）→ vibrance 在 a/b 上幅度调制 → 回 sRGB；另实现 `linear_stretch(pct)` 作为"自动色阶"的抗噪版（累计 0.1%/99.9% 而非 min/max）。大面积天空失效场景需 UI 提示（与 IM 同源）。
**来源**：[IM7 选项 -white-balance / -auto-gamma / -linear-stretch 定义](https://imagemagick.org/command-line-options)（本地存档行 6494/4175）**[官方文档]**

### 5.4 无饱和化对比度与色彩矩阵：`-sigmoidal-contrast`、`-color-matrix`
**是什么**：`-sigmoidal-contrast c x mid`：S 型传递函数增对比且"不饱和化高光/阴影"（官方示例 3 为典型值）；`-color-matrix`：5×5/6×6 矩阵允许"饱和度变化、色相旋转、亮度转 alpha"，与 Flash 矩阵同构（偏移在列 6）。
**为何值得学**：S 曲线是"高级对比度"滑杆的标准答案；色彩矩阵是 hue-rotate/saturation/色温 tint 的统一 SIMD 实现：每像素 9 乘 6 加，向量化零分支。
**落到本项目**：algo `sigmoidal_contrast(c, mid)`（作用于 L 通道或 luma 以免色相漂移）；compose 的色彩调整统一编译为 5×5 RGBA 矩阵走 compute 矩阵内核（预乘 alpha 的图在矩阵后除回）。
**来源**：[IM7 选项 -sigmoidal-contrast / -color-matrix 定义](https://imagemagick.org/command-line-options)（本地存档行 5673/1434）**[官方文档]**

### 5.5 边缘保护类算子：`-bilateral-blur`、`-kuwahara`、`-selective-blur`
**是什么**：IM7 内置三种保边平滑：bilateral（"权重依赖欧氏距离与辐射差（颜色强度差），保留锐边"）、kuwahara（"边缘保护降噪，σ=radius-0.5 自动"）、selective-blur（"只模糊对比度 ≤ 阈值的像素"）。
**为何值得学**：手机摄影降噪/磨皮/背景虚化的基础积木；三者代表三种"保边"定义（辐射差、方差择优、对比度门限），实现难度递减。
**落到本项目**：algo 优先实现 selective-blur（在 2.2 box 滑窗上加对比度门限，成本最低），次 kuwahara（4 象限均值/方差，方差用积分图算）；bilateral 给"精修"档（半径小、走分离近似）。大半径限制在降采样域。
**来源**：[IM7 选项 -bilateral-blur / -kuwahara / -selective-blur 定义](https://imagemagick.org/command-line-options)（本地存档行 801/3900/5451）**[官方文档]**

### 5.6 带透明度的模糊：alpha 可见度加权（IM 的历史教训）
**是什么**：IM Usage/blur 专章：模糊若不管 alpha，"完全透明的像素仍带有颜色"，会向可见区渗色（黄圆+透明红底→橙边）；IM 6.2.4-4 起 `-blur` 在 channel 含 A 时"只用按 alpha 可见的像素参与模糊，半透明像素的贡献按可见度折算"。
**为何值得学**：这是"预乘 alpha + 可见度加权"的工程化描述，是图层编辑器模糊黑晕问题的权威解；image-rs blur/fast_blur 文档同样声明假设预乘 alpha。
**落到本项目**：compose 的图层模糊/投影模糊统一：预乘→RGB 按未预乘 α 加权累计（等效于对预乘值与 α 各自模糊）→除回；边缘模式与 IM VirtualPixel 对齐（ClampToEdge/Transparent 可选）。
**来源**：[IM Usage Blur — "Blur uses the Channel Setting" 与 6.2.4-4 修复注记](https://legacy.imagemagick.org/Usage/blur/)；[image::imageops::blur 文档](https://docs.rs/image/latest/image/imageops/fn.blur.html) **[官方文档]**

### 5.7 有序抖动：photon `bayer_dither` 8×8 矩阵 + spread 参数
**是什么**：photon 内置 `BAYER_8X8: [[u8;8];8]`（0–63），对每像素把 Bayer 值缩放为居中的有符号偏置 `[-half_spread,+half_spread]` 后再量化到 `bit_depth` 位；参数 `(bit_depth, spread)`，spread=1.0 为标准 Bayer。另有 `vignette(intensity)`（径向衰减）与 `frosted_glass`（PerlinNoise2D 位移采样，双缓冲写法正确）。
**为何值得学**：有序抖动是低色深输出/艺术滤镜（报纸感）的廉价实现；无扩散误差（可并行、可 tile），比 Floyd–Steinberg 更适合 SIMD/tile 架构。
**落到本项目**：algo 抄该矩阵与"居中偏置"公式；tile 化实现时偏置依赖全局坐标 `(x&7,y&7)`——tile 原点必须传全局坐标，否则接缝可见（tile 化最易踩的坑）。
**来源**：[photon effects.rs — bayer_dither/vignette/frosted_glass](https://github.com/silvia-odwyer/photon/blob/master/crate/src/effects.rs) **[一手代码]**

### 5.8 直方图类小件：imageproc 的 match_histogram / stretch / equalize
**是什么**：`match_histogram` 用逆 CDF 生成 256 项 LUT（整数交叉比较 `target_histc[y]*source_total >= source_cum*target_total` 避免浮点）；`stretch_contrast_mut` 用 `map_without_alpha`（不动 alpha）；`equalize_histogram_mut` rayon 并行。
**为何值得学**：三件小件覆盖"影调匹配/自动对比/直方图均衡"，实现都是 LUT/双直方图，量级小、收益快。
**落到本项目**：algo 的"画廊 47 预设"引擎把每个预设编译为 {曲线 LUT×3, 5×5 矩阵, 可选局部对比度} 三件套；match_histogram 可做"以参考图为影调目标"的高级功能。
**来源**：[imageproc contrast.rs（match_histogram/histogram_lut/stretch_contrast_mut 原文）](https://github.com/image-rs/imageproc/blob/master/src/contrast.rs) **[一手代码]**

---

## 六、优先级建议（落到 photocraft 的落地顺序）

| 级别 | 事项 | 对应条目 |
|---|---|---|
| P0 | 大半径模糊自适应降采样路径 + 三趟 box 滑窗内核（含预乘 alpha 假设） | 2.1/2.2/2.4/5.6 |
| P0 | LUT 统一内核 + rayon 行并行 + map_without_alpha；61 滤镜 golden 测试兜底 | 3.4/4.4/5.8 |
| P1 | simdeez 式运行时 ISA 派发、RGBA 去交错内核约定 | 1.5/3.1/3.3 |
| P1 | OpCache（参数哈希+版本失效）；io 解码 Budget 记账；导出 write-behind | 1.4/4.2/4.3/1.2 |
| P2 | clarity/CLAHE、Lab 灰世界白平衡、sigmoidal、bayer 抖动、film grain 纹理化 | 5.1–5.7 |
| P2 | NNR 上放 conv/大半径模糊（grain 纹理法对 NPU 友好） | 2.1/5.1（推断，无一手来源） |

## 待证项 / 后续可挖
1. **Fred Weinhaus clarity 脚本**（fmwconcepts.com，本次两次抓取失败）：其参数化公式可作 clarity 参考实现；建议改用浏览器抓取或引 GitHub 镜像。
2. `image-rs/image` 的 `src/imageops/blur.rs` 在 master/main 均已 404（文件可能迁移），fast_blur 的具体 box 宽度公式建议从 docs.rs Source 链接的新路径确认。
3. libvips `vips_linecache/tilecache` 在"sequential 源 × 需要随机访问的算子"组合下的选型规则——若 algo 出现"局部多次回读"需求再查。
4. NPU NNR 侧：本次三个引擎均为 CPU 系，无直接可引证据；算子纹理化（grain、Bayer、LUT）是向 NPU 迁移的通用前置（推断）。
