import native from 'libentry.so';
import { hilog } from '@kit.PerformanceAnalysisKit';

// 与 Index.ets 保持同值，保证 `hdc shell hilog | findstr PERF` 能一并抓到两侧日志。
const PERF_DOMAIN: number = 0x0A01;
const PERF_TAG: string = 'PERF';

export interface LayerInfo {
  id: number;
  name: string;
  kind: string;
  visible: boolean;
  opacity: number;
  fillOpacity: number;
  blend: string;
  clipped: boolean;
  depth: number;
  isGroup: boolean;
  /** 组取原生 `Group.expanded`；非组恒为 true（保证 UI 统一消费） */
  expanded: boolean;
  /** 内容包围盒 [x0,y0,x1,y1]（`transform_content_bounds` 口径；空层/未栅格化为空数组）。 */
  contentBounds?: number[];
  children: LayerInfo[];
}

export interface DocumentInfo {
  name: string;
  width: number;
  height: number;
  mode: string;
  depth: string;
  resolution: number;
  layers: LayerInfo[];
  canUndo: boolean;
  canRedo: boolean;
}

export interface OpenOutcome {
  id: number;
  warnings: string[];
  info: DocumentInfo;
}

export interface LevelsChannelInfo {
  inBlack: number;
  inWhite: number;
  gamma: number;
  outBlack: number;
  outWhite: number;
}

export interface LevelsAdjustmentInfo {
  type: 'levels';
  master: LevelsChannelInfo;
  perChannel: [LevelsChannelInfo, LevelsChannelInfo, LevelsChannelInfo];
  space: string;
  black: LevelsChannelInfo;
}

export interface CurvePointInfo {
  input: number;
  output: number;
}

export interface CurvesAdjustmentInfo {
  type: 'curves';
  master: CurvePointInfo[];
  perChannel: [CurvePointInfo[], CurvePointInfo[], CurvePointInfo[]];
  space: string;
  black: CurvePointInfo[];
  pencil: boolean;
}

export interface GradientStopInfo {
  location: number;
  color: number[];
}

export interface HueRangeInfo {
  hue: number;
  saturation: number;
  lightness: number;
  bounds: number[];
}

export interface AdjustmentInfo {
  type: string;
  brightness: number;
  contrast: number;
  exposure: number;
  offset: number;
  gamma: number;
  vibrance: number;
  saturation: number;
  hue: number;
  lightness: number;
  levels: number;
  level: number;
  colorize: boolean;
  // 色彩平衡/通道混合器/照片滤镜/白平衡（桥接 adjustment_json 的 camelCase 字段；旧文档可能缺省）。
  temperature?: number;
  tint?: number;
  shadows?: number[];
  midtones?: number[];
  highlights?: number[];
  preserveLuminosity?: boolean;
  matrix?: number[][];
  monochrome?: boolean;
  color?: number[];
  density?: number;
  // 暗角（vignette）：amount −100..100，midpoint/feather 0..100，roundness −100..100。
  amount?: number;
  midpoint?: number;
  roundness?: number;
  feather?: number;
  weights?: number[];
  tinted?: boolean;
  tintColor?: number[];
  gradientStops?: GradientStopInfo[];
  reverse?: boolean;
  dither?: boolean;
  lookupName?: string;
  lut?: string;
  lookupSize?: number;
  lookupTetrahedral?: boolean;
  hueRanges?: HueRangeInfo[];
  selectiveRelative?: boolean;
  selectiveAdjustments?: number[][];
  levelsData?: LevelsAdjustmentInfo;
  curvesData?: CurvesAdjustmentInfo;
}

/** 渐变色标（`C-EFFECTS-API@2`）：`p` 为 0..1 位置，`color` 为 BGR 顺序 `[b, g, r, a]`。 */
export interface FxGradientStop {
  p: number;
  color: number[];
}

/** 渐变叠加的几何与色标（`C-EFFECTS-API@2` 的 `gradient` 字段）。 */
export interface FxGradientInfo {
  stops: FxGradientStop[];
  style: string;
  angle: number;
  scale: number;
  reverse: boolean;
  align: boolean;
}

export interface LayerEffectInfo {
  index: number;
  kind: string;
  label: string;
  enabled: boolean;
  blend: string;
  opacity: number;
  color: number[];
  angle: number;
  distance: number;
  spread: number;
  size: number;
  position: string;
  technique: string;
  knocksOut: boolean;
  antiAlias: boolean;
  // C-EFFECTS-API@2 新增字段：全部可选，旧引擎响应缺字段时由 normalizeLayerEffect 补齐。
  /** gradientOverlay 抖动。 */
  dither?: boolean;
  /** gradientOverlay 的色标与几何。 */
  gradient?: FxGradientInfo;
  /** innerGlow 的源：edge / center。 */
  source?: string;
  /** bevelEmboss 的样式（渐变样式在 gradient.style 内）。 */
  style?: string;
  /** bevelEmboss 的技术：smooth / chiselHard / chiselSoft。 */
  bevelTechnique?: string;
  /** bevelEmboss 深度，Rust 原生 0..=10（1 = 100%）。 */
  depth?: number;
  /** bevelEmboss 方向：true = 上。 */
  up?: boolean;
  /** bevelEmboss 柔化 px。 */
  soften?: number;
  /** bevelEmboss 高度角（度）。 */
  altitude?: number;
  /** bevelEmboss 高光色（BGR）。 */
  highlightColor?: number[];
  /** bevelEmboss 高光不透明度 0..=1。 */
  highlightOpacity?: number;
  /** bevelEmboss 阴影色（BGR）。 */
  shadowColor?: number[];
  /** bevelEmboss 阴影不透明度 0..=1。 */
  shadowOpacity?: number;
}

export interface LayerEffectsInfo {
  enabled: boolean;
  items: LayerEffectInfo[];
}

/**
 * 单个文字/形状图层的可编辑参数（`C-EDIT-API@1 §B`）。
 *
 * 扁平、全字段必填；不适用的字段返回零值。颜色数组为 BGR + a `[b, g, r, a]`，
 * 与 `hexToRgba` 同序，往返不做任何通道交换。
 */
export interface LayerEditInfo {
  /** "Type" | "Shape" */
  kind: string;
  text: string;
  fontFamily: string;
  size: number;
  color: number[];
  x: number;
  y: number;
  w: number;
  h: number;
  /** "rect" | "ellipse" | "polygon" | "line" | "arrowLine" | "path"（Type 层为 ""） */
  shapeKind: string;
  fromX: number;
  fromY: number;
  toX: number;
  toY: number;
  weight: number;
  radius: number;
  fillColor: number[];
  fillEditable: boolean;
  strokeColor: number[];
  strokeEditable: boolean;
  strokeWidth: number;
}

/**
 * 图层蒙版状态（`C-MASK-API@1 §B`）。全字段必填，`present=false` 时其余为契约默认值。
 */
export interface LayerMaskInfo {
  /** 该层是否有蒙版 */
  present: boolean;
  /** 停用后渲染等同于无蒙版；`present=false` 时为 true */
  enabled: boolean;
  /** 蒙版是否随图层变换移动（本轮恒为 true） */
  linked: boolean;
  /** 0..1；`present=false` 时为 1 */
  density: number;
  /** 羽化像素半径 0..1000；`present=false` 时为 0 */
  feather: number;
}

/**
 * 参考线与标尺原点（`C-GUIDES-API@1`）。
 *
 * `horizontal` / `vertical` 是文档像素坐标（引擎侧已排序去重），`origin` 是标尺零点
 * `[x, y]`（默认 `[0, 0]`）。
 */
export interface GuidesInfo {
  horizontal: number[];
  vertical: number[];
  origin: number[];
}

/**
 * 图层自由变换结果（`C-XFORM-API@1 §2.4`）。
 *
 * `bounds` 是变换后的内容包围盒（文档坐标，整数，`[x0, y0, x1, y1]`）；`scaleX` / `scaleY` /
 * `angle` 回显本次提交的缩放倍率与旋转增量（角度）。
 */
export interface LayerTransformInfo {
  bounds: number[];
  scaleX: number;
  scaleY: number;
  angle: number;
}

interface OpenPayload {
  id: number;
  warnings: string[];
  info: DocumentInfo;
}

export interface HistoryLabels {
  undo: string[];
  redo: string[];
}

interface HistoryResponse {
  ok: boolean;
  error: string;
  data: HistoryLabels;
}

export interface HistoryJump {
  steps: number;
  info: DocumentInfo;
}

interface HistoryJumpResponse {
  ok: boolean;
  error: string;
  data: HistoryJump;
}

interface ApiResponse {
  ok: boolean;
  error: string;
  data: OpenPayload;
}

/** `pc_adjustment_get` 的 levels/curves 参数在 data 顶层（master/perChannel/space/black），
 * 而 UI 侧消费的是 `levelsData`/`curvesData`。本接口只用于把两种形状对齐。 */
interface RawAdjustmentInfo extends AdjustmentInfo {
  master?: LevelsChannelInfo | CurvePointInfo[];
  perChannel?: LevelsChannelInfo[] | CurvePointInfo[][];
  space?: string;
  black?: LevelsChannelInfo | CurvePointInfo[];
  pencil?: boolean;
  ranges?: HueRangeInfo[];
  relative?: boolean;
  adjustments?: number[][];
  stops?: GradientStopInfo[];
}

/** 合成结果的 RGB 直方图（`pc_histogram`）：每通道 256 桶，透明与非有限像素单独计数。 */
export interface HistogramInfo {
  width: number;
  height: number;
  samples: number;
  transparent: number;
  invalid: number;
  shadows: number[];
  highlights: number[];
  rgb: number[][];
  ms: number;
}

interface HistogramResponse {
  ok: boolean;
  error: string;
  data: HistogramInfo;
}

/** `pc_metadata` 的 EXIF 拍摄参数（缺失字段由 Engine 补空串/0）。 */
export interface ExifInfo {
  make: string;
  model: string;
  lens: string;
  exposureTime: number;
  fNumber: number;
  iso: number;
  focalLength: number;
  focalLength35mm: number;
  dateTaken: string;
}

/** 图像信息面板：文档基础字段 + EXIF。`exif` 为 undefined 表示图片不含拍摄参数。 */
export interface ImageMetadataInfo {
  name: string;
  width: number;
  height: number;
  mode: string;
  depth: string;
  resolution: number;
  layers: number;
  selection: boolean;
  iccBytes: number;
  iccName: string;
  iccColorSpace: string;
  iccManaged: boolean;
  xmp: boolean;
  exif: ExifInfo | undefined;
}

interface MetadataResponse {
  ok: boolean;
  error: string;
  data: ImageMetadataInfo;
}

interface InfoResponse {
  ok: boolean;
  error: string;
  data: DocumentInfo;
}

/** `pc_document_turn` 的响应把文档元数据包在 `data.info` 内（与 undo/redo 不同）。 */
interface TurnPayload {
  info: DocumentInfo;
}

interface TurnResponse {
  ok: boolean;
  error: string;
  data: TurnPayload;
}

interface AdjustmentResponse {
  ok: boolean;
  error: string;
  data: AdjustmentInfo;
}

export interface PaintOutcome {
  layerId: number;
}

interface PaintResponse {
  ok: boolean;
  error: string;
  data: PaintOutcome;
}

export interface SelectionInfo {
  active: boolean;
  x0: number;
  y0: number;
  x1: number;
  y1: number;
}

interface SelectionResponse {
  ok: boolean;
  error: string;
  data: SelectionInfo;
}

export interface ShapeOutcome {
  layerId: number;
  info: DocumentInfo;
}

interface ShapeResponse {
  ok: boolean;
  error: string;
  data: ShapeOutcome;
}

/** D2 智能抠图结果：非破坏性蒙版已挂到图层，bounds 为主体外接框。 */
export interface CutoutOutcome {
  layer: number;
  bounds: number[];
  info: DocumentInfo;
}

interface CutoutResponse {
  ok: boolean;
  error: string;
  data: CutoutOutcome;
}

export interface LayerOutcome {
  layerId: number;
  info: DocumentInfo;
}

/** 外部照片填入指定像素图层的结果；photoWidth/photoHeight 为解码后的原始尺寸。 */
export interface PhotoFillOutcome {
  layerId: number;
  fit: string;
  photoWidth: number;
  photoHeight: number;
  info: DocumentInfo;
}

interface PhotoFillResponse {
  ok: boolean;
  error: string;
  data: PhotoFillOutcome;
}

/** 内容识别填充结果：bounds 为采样窗口（文档 px），filled 为实际填充像素数。 */
export interface ContentAwareFillOutcome {
  layerId: number;
  bounds: number[];
  filled: number;
  info: DocumentInfo;
}

interface ContentAwareFillResponse {
  ok: boolean;
  error: string;
  data: ContentAwareFillOutcome;
}

/** 网格变形结果：bounds 为变形后图层内容包围盒（文档 px）。 */
export interface WarpOutcome {
  layerId: number;
  bounds: number[];
  info: DocumentInfo;
}

interface WarpResponse {
  ok: boolean;
  error: string;
  data: WarpOutcome;
}

export interface BlendIfRangeInfo {
  thisLayer: number[];
  underlying: number[];
}

export interface BlendIfInfo {
  supported: boolean;
  channels: string[];
  ranges: BlendIfRangeInfo[];
}

interface BlendIfResponse {
  ok: boolean;
  error: string;
  data: BlendIfInfo;
}

export interface FilterLayerEntry {
  filter: Record<string, string | number>;
  blend: string;
  opacity: number;
  visible: boolean;
}

export interface FilterLayerInfo {
  filters: FilterLayerEntry[];
  blend: string;
  opacity: number;
}

interface LayerDuplicateResponse {
  ok: boolean;
  error: string;
  data: LayerOutcome;
}

interface LayerOutcomeResponse {
  ok: boolean;
  error: string;
  data: LayerOutcome;
}

interface FilterLayerResponse {
  ok: boolean;
  error: string;
  data: FilterLayerInfo;
}

export interface LayerBatchOutcome {
  layerIds: number[];
  info: DocumentInfo;
}

interface LayerBatchResponse {
  ok: boolean;
  error: string;
  data: LayerBatchOutcome;
}

export interface TextOutcome {
  layerId: number;
  info: DocumentInfo;
}

interface TextResponse {
  ok: boolean;
  error: string;
  data: TextOutcome;
}

interface FontFamilies {
  families: string[];
}

interface FontResponse {
  ok: boolean;
  error: string;
  data: FontFamilies;
}

interface EffectsResponse {
  ok: boolean;
  error: string;
  data: LayerEffectsInfo;
}

interface LayerEditResponse {
  ok: boolean;
  error: string;
  data: LayerEditInfo;
}

interface LayerMaskResponse {
  ok: boolean;
  error: string;
  data: LayerMaskInfo;
}

/** P1-3 算子缓存统计（随 clarity/dehaze/colorZones 响应返回）。 */
export interface OpCacheStats {
  entries: number;
  maxEntries: number;
  hits: number;
  misses: number;
  hitRate: number;
}

export interface OpCacheOutcome {
  hit: boolean;
  width: number;
  height: number;
  cache: OpCacheStats;
}

interface OpCacheResponse {
  ok: boolean;
  error: string;
  data: OpCacheOutcome;
}

/** 成组结果：新组 id 与其完整图层信息（含 children）。 */
export interface LayerGroupOutcome {
  groupId: number;
  group: LayerInfo;
}

interface LayerGroupResponse {
  ok: boolean;
  error: string;
  data: LayerGroupOutcome;
}

interface UngroupData {
  /** 提到父级的子层数 */
  count: number;
}

interface UngroupResponse {
  ok: boolean;
  error: string;
  data: UngroupData;
}

interface ExpandedData {
  expanded: boolean;
}

interface ExpandedResponse {
  ok: boolean;
  error: string;
  data: ExpandedData;
}

interface ClippedData {
  clipped: boolean;
}

interface ClippedResponse {
  ok: boolean;
  error: string;
  data: ClippedData;
}

interface DeleteManyData {
  /** 实际删除的图层数（已剔除「祖先也被选中」的后代，随父组消失的子层不计入） */
  deleted: number;
}

interface DeleteManyResponse {
  ok: boolean;
  error: string;
  data: DeleteManyData;
}

interface RevisionData {
  revision: number;
}

interface RevisionResponse {
  ok: boolean;
  error: string;
  data: RevisionData;
}

/** 设备算力档案（`pc_compute_profile`）：CPU SIMD 档位 + GPU/AI 能力。 */
export interface ComputeProfileInfo {
  /** `std::env::consts::ARCH`：aarch64 / x86_64。 */
  arch: string;
  /** 已探测的 CPU 向量档位：neon / avx2 / sse2 / scalar。 */
  simd: string;
  /** 当前档位是否有手写向量内核（无则走标量回落）。 */
  vectorKernel: boolean;
  /** 系统 Vulkan loader 是否可用（GPU compute 能力，当前仅上报）。 */
  vulkan: boolean;
  /** 系统 Neural Network Runtime loader 是否可用（NPU 能力探测，回落 CPU 的判定入口之一）。 */
  npu: boolean;
}

interface ComputeProfileResponse {
  ok: boolean;
  error: string;
  data: ComputeProfileInfo;
}

interface ConfigureMemoryData {
  warnings: string[];
}

/** 共享内存探测器的当前读数（诊断与真机回归：HarmonyOS 不可读 cgroup 时须回退 host 值）。 */
export interface MemoryAvailableInfo {
  availableRam: number | null;
  swapFree: number | null;
  constraintUnreadable: boolean;
}

interface MemoryAvailableResponse {
  ok: boolean;
  error: string;
  data: MemoryAvailableInfo;
}

interface ConfigureMemoryResponse {
  ok: boolean;
  error: string;
  data: ConfigureMemoryData;
}

interface GuidesResponse {
  ok: boolean;
  error: string;
  data: GuidesInfo;
}

/** 原生 `pc_layer_transform` 响应的顶层 `perf` 段（性能取证用）。 */
interface LayerTransformPerf {
  totalMs: number;
  resampleMs: number;
  readMs?: number;
  fillMs?: number;
  writeMs?: number;
  pruneMs?: number;
  resamplePixels: number;
  resampleCalls: number;
  threads: number;
}

interface LayerTransformResponse {
  ok: boolean;
  error: string;
  data: LayerTransformInfo;
  perf?: LayerTransformPerf;
}

function clamp01(value: number, fallback: number): number {
  return Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : fallback;
}

export function identityLevelsChannel(): LevelsChannelInfo {
  return { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0, outWhite: 1 };
}

export function identityCurve(): CurvePointInfo[] {
  return [{ input: 0, output: 0 }, { input: 1, output: 1 }];
}

export function defaultLevelsAdjustment(): LevelsAdjustmentInfo {
  return {
    type: 'levels',
    master: identityLevelsChannel(),
    perChannel: [identityLevelsChannel(), identityLevelsChannel(), identityLevelsChannel()],
    space: 'rgb',
    black: identityLevelsChannel()
  };
}

export function defaultCurvesAdjustment(): CurvesAdjustmentInfo {
  return {
    type: 'curves',
    master: identityCurve(),
    perChannel: [identityCurve(), identityCurve(), identityCurve()],
    space: 'rgb',
    black: identityCurve(),
    pencil: false
  };
}

export function defaultHueRanges(): HueRangeInfo[] {
  return [
    { hue: 0, saturation: 0, lightness: 0, bounds: [-45, -15, 15, 45] },
    { hue: 0, saturation: 0, lightness: 0, bounds: [15, 45, 75, 105] },
    { hue: 0, saturation: 0, lightness: 0, bounds: [75, 105, 135, 165] },
    { hue: 0, saturation: 0, lightness: 0, bounds: [135, 165, 195, 225] },
    { hue: 0, saturation: 0, lightness: 0, bounds: [195, 225, 255, 285] },
    { hue: 0, saturation: 0, lightness: 0, bounds: [255, 285, 315, 345] }
  ];
}

export function defaultSelectiveAdjustments(): number[][] {
  return [
    [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0],
    [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0],
    [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]
  ];
}

function normalizeLevelsChannel(raw: LevelsChannelInfo | undefined): LevelsChannelInfo {
  const fallback = identityLevelsChannel();
  if (raw === undefined) {
    return fallback;
  }
  let inBlack = clamp01(raw.inBlack, fallback.inBlack);
  let inWhite = clamp01(raw.inWhite, fallback.inWhite);
  if (inBlack >= inWhite) {
    inBlack = fallback.inBlack;
    inWhite = fallback.inWhite;
  }
  let outBlack = clamp01(raw.outBlack, fallback.outBlack);
  let outWhite = clamp01(raw.outWhite, fallback.outWhite);
  if (outBlack > outWhite) {
    outBlack = fallback.outBlack;
    outWhite = fallback.outWhite;
  }
  const gamma = Number.isFinite(raw.gamma) ? Math.max(0.01, Math.min(100, raw.gamma)) : fallback.gamma;
  return { inBlack, inWhite, gamma, outBlack, outWhite };
}

function normalizeLevels(raw: LevelsAdjustmentInfo | undefined): LevelsAdjustmentInfo {
  const fallback = defaultLevelsAdjustment();
  if (raw === undefined) {
    return fallback;
  }
  const channels = raw.perChannel ?? fallback.perChannel;
  return {
    type: 'levels',
    master: normalizeLevelsChannel(raw.master),
    perChannel: [
      normalizeLevelsChannel(channels[0]),
      normalizeLevelsChannel(channels[1]),
      normalizeLevelsChannel(channels[2])
    ],
    space: raw.space === 'cmyk' || raw.space === 'lab' ? raw.space : 'rgb',
    black: normalizeLevelsChannel(raw.black)
  };
}

export function normalizeCurvePoints(points: CurvePointInfo[] | undefined): CurvePointInfo[] {
  if (points === undefined || points.length === 0) {
    return identityCurve();
  }
  const normalized: CurvePointInfo[] = [];
  for (const point of points) {
    if (!Number.isFinite(point.input) || !Number.isFinite(point.output)) {
      continue;
    }
    const input = clamp01(point.input, 0);
    const output = clamp01(point.output, 0);
    if (normalized.length > 0 && input <= normalized[normalized.length - 1].input) {
      continue;
    }
    normalized.push({ input, output });
  }
  return normalized.length >= 2 ? normalized : identityCurve();
}

function normalizeCurves(raw: CurvesAdjustmentInfo | undefined): CurvesAdjustmentInfo {
  const fallback = defaultCurvesAdjustment();
  if (raw === undefined) {
    return fallback;
  }
  const channels = raw.perChannel ?? fallback.perChannel;
  return {
    type: 'curves',
    master: normalizeCurvePoints(raw.master),
    perChannel: [
      normalizeCurvePoints(channels[0]),
      normalizeCurvePoints(channels[1]),
      normalizeCurvePoints(channels[2])
    ],
    space: raw.space === 'cmyk' || raw.space === 'lab' ? raw.space : 'rgb',
    black: normalizeCurvePoints(raw.black),
    pencil: raw.pencil === true
  };
}

export function curveSamples(points: CurvePointInfo[], pencil: boolean, count: number = 65): number[] {
  const normalized = normalizeCurvePoints(points);
  if (pencil || normalized.length === 2) {
    const samples: number[] = [];
    let segment = 0;
    for (let i = 0; i < count; i++) {
      const input = count <= 1 ? 0 : i / (count - 1);
      while (segment < normalized.length - 2 && input > normalized[segment + 1].input) {
        segment++;
      }
      const a = normalized[segment];
      const b = normalized[segment + 1];
      const span = b.input - a.input;
      const t = span > 0 ? Math.max(0, Math.min(1, (input - a.input) / span)) : 0;
      samples.push(a.output + (b.output - a.output) * t);
    }
    return samples;
  }
  const n = normalized.length;
  const second: number[] = new Array<number>(n).fill(0);
  const upper: number[] = new Array<number>(n).fill(0);
  const diagonal: number[] = new Array<number>(n).fill(0);
  for (let i = 1; i < n - 1; i++) {
    const h0 = normalized[i].input - normalized[i - 1].input;
    const h1 = normalized[i + 1].input - normalized[i].input;
    const a = h0 / 6;
    const b = (h0 + h1) / 3;
    const c = h1 / 6;
    const r = (normalized[i + 1].output - normalized[i].output) / h1
      - (normalized[i].output - normalized[i - 1].output) / h0;
    const denominator = b - a * upper[i - 1];
    upper[i] = c / denominator;
    diagonal[i] = (r - a * diagonal[i - 1]) / denominator;
  }
  for (let i = n - 2; i >= 1; i--) {
    second[i] = diagonal[i] - upper[i] * second[i + 1];
  }
  const samples: number[] = [];
  for (let k = 0; k < count; k++) {
    const input = count <= 1 ? 0 : k / (count - 1);
    let segment = 0;
    while (segment < n - 2 && input > normalized[segment + 1].input) {
      segment++;
    }
    const a = normalized[segment];
    const b = normalized[segment + 1];
    if (input <= a.input) {
      samples.push(a.output);
      continue;
    }
    if (input >= b.input) {
      samples.push(b.output);
      continue;
    }
    const h = b.input - a.input;
    const wa = (b.input - input) / h;
    const wb = (input - a.input) / h;
    const output = wa * a.output + wb * b.output
      + ((wa * wa * wa - wa) * second[segment]
      + (wb * wb * wb - wb) * second[segment + 1]) * h * h / 6;
    samples.push(Math.max(0, Math.min(1, output)));
  }
  return samples;
}

export function emptyAdjustment(): AdjustmentInfo {
  return {
    type: '',
    brightness: 0,
    contrast: 0,
    exposure: 0,
    offset: 0,
    gamma: 1,
    vibrance: 0,
    saturation: 0,
    hue: 0,
    lightness: 0,
    levels: 4,
    level: 0.5,
    colorize: false,
    levelsData: defaultLevelsAdjustment(),
    curvesData: defaultCurvesAdjustment()
  };
}

function normalizeBlendIf(raw: BlendIfInfo): BlendIfInfo {
  return {
    supported: raw.supported,
    channels: raw.channels ?? [],
    ranges: (raw.ranges ?? []).map((range: BlendIfRangeInfo) => {
      const normalized: BlendIfRangeInfo = {
        thisLayer: range.thisLayer ?? [0, 0, 255, 255],
        underlying: range.underlying ?? [0, 0, 255, 255]
      };
      return normalized;
    })
  };
}

function normalizeLayer(raw: LayerInfo): LayerInfo {
  return {
    id: raw.id,
    name: raw.name,
    kind: raw.kind,
    visible: raw.visible,
    opacity: raw.opacity,
    fillOpacity: raw.fillOpacity ?? raw.opacity,
    blend: raw.blend ?? 'Normal',
    clipped: raw.clipped,
    depth: raw.depth,
    isGroup: raw.isGroup,
    expanded: raw.expanded ?? true,
    contentBounds: raw.contentBounds ?? [],
    children: (raw.children ?? []).map((child: LayerInfo) => normalizeLayer(child))
  };
}

function normalizeInfo(raw: DocumentInfo): DocumentInfo {
  return {
    name: raw.name,
    width: raw.width,
    height: raw.height,
    mode: raw.mode,
    depth: raw.depth,
    resolution: raw.resolution,
    layers: (raw.layers ?? []).map((layer: LayerInfo) => normalizeLayer(layer)),
    canUndo: raw.canUndo,
    canRedo: raw.canRedo
  };
}

/** 归一化单个渐变色标：只补缺省，不改数值、不交换颜色通道。 */
function normalizeGradientStop(raw: FxGradientStop): FxGradientStop {
  return { p: raw.p ?? 0, color: raw.color ?? [] };
}

/** 归一化渐变信息；旧引擎不返回 `gradient` 时回落到契约缺省值。 */
function normalizeGradient(raw: FxGradientInfo | undefined): FxGradientInfo {
  return {
    stops: (raw?.stops ?? []).map((stop: FxGradientStop) => normalizeGradientStop(stop)),
    style: raw?.style ?? 'linear',
    angle: raw?.angle ?? 90,
    scale: raw?.scale ?? 1,
    reverse: raw?.reverse ?? false,
    align: raw?.align ?? true
  };
}

function normalizeLayerEffect(raw: LayerEffectInfo): LayerEffectInfo {
  return {
    index: raw.index ?? 0,
    kind: raw.kind ?? 'unsupported',
    label: raw.label ?? '',
    enabled: raw.enabled ?? true,
    blend: raw.blend ?? 'Normal',
    opacity: raw.opacity ?? 1,
    color: raw.color ?? [],
    angle: raw.angle ?? 0,
    distance: raw.distance ?? 0,
    spread: raw.spread ?? 0,
    size: raw.size ?? 0,
    position: raw.position ?? 'outside',
    technique: raw.technique ?? 'softer',
    knocksOut: raw.knocksOut ?? false,
    antiAlias: raw.antiAlias ?? false,
    dither: raw.dither ?? false,
    gradient: normalizeGradient(raw.gradient),
    source: raw.source ?? 'edge',
    style: raw.style ?? 'innerBevel',
    // 契约存在一处自相矛盾：响应 JSON 示例给的是顶层 `technique: "smooth"`，而本接口字段名为
    // `bevelTechnique`。这里以 `technique` 作为回退来源，保证 UI 能读到引擎真实值。
    bevelTechnique: raw.bevelTechnique ?? (raw.kind === 'bevelEmboss' && raw.technique ? raw.technique : 'smooth'),
    depth: raw.depth ?? 1,
    up: raw.up ?? true,
    soften: raw.soften ?? 0,
    altitude: raw.altitude ?? 30,
    highlightColor: raw.highlightColor ?? [1, 1, 1, 1],
    highlightOpacity: raw.highlightOpacity ?? 0.75,
    shadowColor: raw.shadowColor ?? [0, 0, 0, 1],
    shadowOpacity: raw.shadowOpacity ?? 0.75
  };
}

function normalizeLayerEffects(raw: LayerEffectsInfo): LayerEffectsInfo {
  const items: LayerEffectInfo[] = (raw.items ?? []).map((item: LayerEffectInfo) => normalizeLayerEffect(item));
  return { enabled: raw.enabled ?? true, items: items };
}

/** 归一化图层编辑读数：只补缺省，不改数值、不交换颜色通道。 */
function normalizeLayerEdit(raw: LayerEditInfo): LayerEditInfo {
  return {
    kind: raw.kind ?? '',
    text: raw.text ?? '',
    fontFamily: raw.fontFamily ?? '',
    size: raw.size ?? 0,
    color: raw.color ?? [],
    x: raw.x ?? 0,
    y: raw.y ?? 0,
    w: raw.w ?? 0,
    h: raw.h ?? 0,
    shapeKind: raw.shapeKind ?? '',
    fromX: raw.fromX ?? 0,
    fromY: raw.fromY ?? 0,
    toX: raw.toX ?? 0,
    toY: raw.toY ?? 0,
    weight: raw.weight ?? 0,
    radius: raw.radius ?? 0,
    fillColor: raw.fillColor ?? [],
    fillEditable: raw.fillEditable ?? false,
    strokeColor: raw.strokeColor ?? [],
    strokeEditable: raw.strokeEditable ?? false,
    strokeWidth: raw.strokeWidth ?? 0
  };
}

/** 归一化蒙版读数：只补缺省，不改数值（`C-MASK-API@1 §A.4`）。 */
function normalizeLayerMask(raw: LayerMaskInfo | undefined): LayerMaskInfo {
  return {
    present: raw?.present ?? false,
    enabled: raw?.enabled ?? true,
    linked: raw?.linked ?? true,
    density: raw?.density ?? 1,
    feather: raw?.feather ?? 0
  };
}

/** 归一化参考线读数：缺字段补空数组 / `[0, 0]`，不改数值（`C-GUIDES-API@1`）。 */
function normalizeGuides(raw: GuidesInfo | undefined): GuidesInfo {
  return {
    horizontal: raw?.horizontal ?? [],
    vertical: raw?.vertical ?? [],
    origin: raw?.origin ?? [0, 0]
  };
}

/** 归一化变换结果：`bounds` 补空数组、数值补 0，不改数值（`C-XFORM-API@1 §2.4`）。 */
function normalizeLayerTransform(raw: LayerTransformInfo | undefined): LayerTransformInfo {
  return {
    bounds: raw?.bounds ?? [],
    scaleX: raw?.scaleX ?? 0,
    scaleY: raw?.scaleY ?? 0,
    angle: raw?.angle ?? 0
  };
}

export class Engine {
  static async open(name: string, data: ArrayBuffer): Promise<OpenOutcome> {
    const parsed = JSON.parse(await native.openImage(name, data)) as ApiResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { id: parsed.data.id, warnings: parsed.data.warnings ?? [], info: normalizeInfo(parsed.data.info) };
  }

  static newDocument(width: number, height: number, name: string): OpenOutcome {
    const parsed = JSON.parse(native.newDocument(width, height, name)) as ApiResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { id: parsed.data.id, warnings: parsed.data.warnings ?? [], info: normalizeInfo(parsed.data.info) };
  }

  static documentTurn(documentId: number, turn: number): DocumentInfo {
    const parsed = JSON.parse(native.documentTurn(documentId, turn)) as TurnResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data.info);
  }

  static history(documentId: number): HistoryLabels {
    const parsed = JSON.parse(native.history(documentId)) as HistoryResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  /** 一次跳转多步撤销：引擎侧只递增一次 revision，返回实际步数与最新元数据。 */
  static undoSteps(documentId: number, steps: number): HistoryJump {
    const parsed = JSON.parse(native.undoSteps(documentId, steps)) as HistoryJumpResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { steps: parsed.data.steps, info: normalizeInfo(parsed.data.info) };
  }

  static redoSteps(documentId: number, steps: number): HistoryJump {
    const parsed = JSON.parse(native.redoSteps(documentId, steps)) as HistoryJumpResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { steps: parsed.data.steps, info: normalizeInfo(parsed.data.info) };
  }

  static close(documentId: number): void {
    native.close(documentId);
  }

  static info(documentId: number): DocumentInfo {
    const parsed = JSON.parse(native.info(documentId)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static preview(documentId: number, maxSide: number): ArrayBuffer {
    return native.preview(documentId, maxSide);
  }

  static async previewAsync(documentId: number, maxSide: number): Promise<ArrayBuffer> {
    return native.previewAsync(documentId, maxSide);
  }

  static layerThumbnail(documentId: number, layerId: number, side: number): ArrayBuffer {
    return native.layerThumbnail(documentId, layerId, side);
  }

  static render(documentId: number, x: number, y: number, w: number, h: number): ArrayBuffer {
    return native.render(documentId, x, y, w, h);
  }

  static paintStroke(documentId: number, layerId: number, paramsJson: string, pointsJson: string): number {
    const parsed = JSON.parse(native.paintStroke(documentId, layerId, paramsJson, pointsJson)) as PaintResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.layerId;
  }

  /**
   * CMP-SELECT@1：选区形态学（Expand / Contract / Border）。
   * 对标 Compositor 1.6.4「Expand, Contract and Feather share one amount」：
   * radius 为共享 amount，feather 可在变换后叠加。
   */
  static selectionMorph(documentId: number, op: 'expand' | 'contract' | 'border', radius: number, feather: number = 0): SelectionInfo {
    const params = JSON.stringify({ kind: op, radius: radius, feather: feather });
    return Engine.select(documentId, params);
  }

  /** 选区笔（对标上游 Selection Brush）：单笔提交，支持添加/减去与封闭区域填充。 */
  static selectBrush(documentId: number, points: number[][], size: number, hardness: number, opacity: number, mode: string): SelectionInfo {
    const params = JSON.stringify({ kind: 'brush', points: points, size: size, hardness: hardness, opacity: opacity, mode: mode });
    return Engine.select(documentId, params);
  }

  static select(documentId: number, paramsJson: string): SelectionInfo {
    const parsed = JSON.parse(native.select(documentId, paramsJson)) as SelectionResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return {
      active: d.active ?? false,
      x0: d.x0 ?? 0,
      y0: d.y0 ?? 0,
      x1: d.x1 ?? 0,
      y1: d.y1 ?? 0
    };
  }

  static selectionInfo(documentId: number): SelectionInfo {
    const parsed = JSON.parse(native.selectionInfo(documentId)) as SelectionResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return {
      active: d.active ?? false,
      x0: d.x0 ?? 0,
      y0: d.y0 ?? 0,
      x1: d.x1 ?? 0,
      y1: d.y1 ?? 0
    };
  }

  static async filterApply(
    documentId: number,
    layerId: number,
    paramsJson: string,
    onJobId?: (jobId: number) => void
  ): Promise<DocumentInfo> {
    const parsed = JSON.parse(
      await native.filterApply(documentId, layerId, paramsJson, (jobId: number) => {
        if (onJobId !== undefined) {
          onJobId(jobId);
        }
      })
    ) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static cancelFilter(jobId: number): boolean {
    return native.filterCancel(jobId);
  }

  static filterProgress(jobId: number): number {
    return native.filterProgress(jobId);
  }

  private static parseOpCache(raw: string): OpCacheOutcome {
    const parsed = JSON.parse(raw) as OpCacheResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  static clarity(documentId: number, layerId: number, strength: number, radius: number): OpCacheOutcome {
    return Engine.parseOpCache(native.clarity(documentId, layerId, Math.round(strength), Math.round(radius)));
  }

  static dehaze(documentId: number, layerId: number, strength: number, radius: number): OpCacheOutcome {
    return Engine.parseOpCache(native.dehaze(documentId, layerId, Math.round(strength), Math.round(radius)));
  }

  static colorZones(documentId: number, layerId: number,
    shadowR: number, shadowG: number, shadowB: number,
    midR: number, midG: number, midB: number,
    highlightR: number, highlightG: number, highlightB: number): OpCacheOutcome {
    return Engine.parseOpCache(native.colorZones(documentId, layerId,
      shadowR, shadowG, shadowB, midR, midG, midB, highlightR, highlightG, highlightB));
  }

  // COMPUTE-BRIDGE@2：未注册的 6 个像素级 ABI 与重复封装已删除；保留下方 computeProfile()
  // 作为唯一的设备算力探测入口。GPU/NPU/SIMD 能力由 Rust 合成/调整热路径内部使用。

  static shapeCreate(documentId: number, paramsJson: string): ShapeOutcome {
    const parsed = JSON.parse(native.shapeCreate(documentId, paramsJson)) as ShapeResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static textCreate(documentId: number, paramsJson: string): TextOutcome {
    const parsed = JSON.parse(native.textCreate(documentId, paramsJson)) as TextResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  // ──────────────────────────────────────────────────────────────────────
  // A1 矢量绘图（1.2.0）
  // ──────────────────────────────────────────────────────────────────────
  static vectorPathCreate(documentId: number, paramsJson: string): ShapeOutcome {
    const parsed = JSON.parse(native.vectorPathCreate(documentId, paramsJson)) as ShapeResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static vectorPathEdit(documentId: number, paramsJson: string): DocumentInfo {
    const parsed = JSON.parse(native.vectorPathEdit(documentId, paramsJson)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static vectorPathRasterize(documentId: number, paramsJson: string): DocumentInfo {
    const parsed = JSON.parse(native.vectorPathRasterize(documentId, paramsJson)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  /** 矢量路径转选区（返回原始 selection 状态 JSON，由调用方解析）。 */
  static vectorPathToSelection(documentId: number, layerId: number, mode: string = 'replace', feather: number = 0): SelectionInfo {
    const params = JSON.stringify({ layer: layerId, mode: mode, feather: feather });
    const parsed = JSON.parse(native.vectorPathToSelection(documentId, params)) as SelectionResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return {
      active: d.active ?? false,
      x0: d.x0 ?? 0,
      y0: d.y0 ?? 0,
      x1: d.x1 ?? 0,
      y1: d.y1 ?? 0
    };
  }

  // ──────────────────────────────────────────────────────────────────────
  // D2 智能抠图（1.2.0，传统算法纯离线）
  // ──────────────────────────────────────────────────────────────────────
  static async cutoutRemoveBackground(documentId: number, layerId: number, refine: boolean = true): Promise<CutoutOutcome> {
    const params = JSON.stringify({ layer: layerId, refine: refine });
    const parsed = JSON.parse(await native.cutoutRemoveBackground(documentId, params)) as CutoutResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { layer: parsed.data.layer, bounds: parsed.data.bounds, info: normalizeInfo(parsed.data.info) };
  }

  static async cutout(documentId: number, layerId: number, seedX: number, seedY: number, tolerance: number = 32, feather: number = 0): Promise<boolean> {
    const params = JSON.stringify({
      layer_id: layerId,
      seed_x: Math.round(seedX),
      seed_y: Math.round(seedY),
      tolerance: Math.round(tolerance),
      feather: Math.round(feather)
    });
    const parsed = JSON.parse(await native.cutout(documentId, params)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return true;
  }

  /** 实时预览：返回按当前种子/容差/羽化裁出的小尺寸 PNG，不改文档、不进撤销栈。 */
  static async previewCutout(documentId: number, layerId: number, seedX: number, seedY: number,
    tolerance: number = 32, feather: number = 0): Promise<ArrayBuffer> {
    return native.previewCutout(documentId, layerId, Math.round(seedX), Math.round(seedY),
      Math.round(tolerance), Math.round(feather));
  }

  static layerEditGet(documentId: number, layerId: number): LayerEditInfo {
    const parsed = JSON.parse(native.layerEditGet(documentId, layerId)) as LayerEditResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerEdit(parsed.data);
  }

  static layerEditApply(documentId: number, layerId: number, paramsJson: string): LayerEditInfo {
    const parsed = JSON.parse(native.layerEditApply(documentId, layerId, paramsJson)) as LayerEditResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerEdit(parsed.data);
  }

  static filterLayerCreate(documentId: number, aboveLayerId: number, paramsJson: string): LayerOutcome {
    const parsed = JSON.parse(native.filterLayerCreate(documentId, aboveLayerId, paramsJson)) as LayerOutcomeResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return { layerId: parsed.data.layerId, info: normalizeInfo(parsed.data.info) };
  }

  static filterLayerGet(documentId: number, layerId: number): FilterLayerInfo {
    const parsed = JSON.parse(native.filterLayerGet(documentId, layerId)) as FilterLayerResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  static filterLayerSet(documentId: number, layerId: number, paramsJson: string): void {
    native.filterLayerSet(documentId, layerId, paramsJson);
  }

  static fontRegister(data: ArrayBuffer): string[] {
    const parsed = JSON.parse(native.fontRegister(data)) as FontResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.families ?? [];
  }

  static setLayerVisible(documentId: number, layerId: number, visible: boolean): void {
    native.setLayerVisible(documentId, layerId, visible);
  }

  static setLayerOpacity(documentId: number, layerId: number, opacity: number): void {
    native.setLayerOpacity(documentId, layerId, opacity);
  }

  static setLayerFillOpacity(documentId: number, layerId: number, opacity: number): void {
    native.setLayerFillOpacity(documentId, layerId, opacity);
  }

  static setLayerBlend(documentId: number, layerId: number, mode: string): void {
    native.setLayerBlend(documentId, layerId, mode);
  }

  static layerBlendIfGet(documentId: number, layerId: number): BlendIfInfo {
    const parsed = JSON.parse(native.layerBlendIfGet(documentId, layerId)) as BlendIfResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeBlendIf(parsed.data);
  }

  static setLayerBlendIf(documentId: number, layerId: number, paramsJson: string): void {
    native.layerBlendIfSet(documentId, layerId, paramsJson);
  }

  static async fillLayerFromPhoto(
    documentId: number,
    layerId: number,
    name: string,
    fit: string,
    data: ArrayBuffer
  ): Promise<PhotoFillOutcome> {
    const parsed = JSON.parse(await native.fillLayerFromPhoto(documentId, layerId, name, fit, data)) as PhotoFillResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  static renameLayer(documentId: number, layerId: number, name: string): void {
    native.renameLayer(documentId, layerId, name);
  }

  static moveLayer(documentId: number, layerId: number, delta: number): DocumentInfo {
    const parsed = JSON.parse(native.moveLayer(documentId, layerId, delta)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static createLayer(documentId: number, aboveLayerId: number, name: string): LayerOutcome {
    const parsed = JSON.parse(native.createLayer(documentId, aboveLayerId, name)) as LayerDuplicateResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static duplicateLayer(documentId: number, layerId: number): LayerOutcome {
    const parsed = JSON.parse(native.duplicateLayer(documentId, layerId)) as LayerDuplicateResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static duplicateLayerMany(documentId: number, idsJson: string): LayerBatchOutcome {
    const parsed = JSON.parse(native.duplicateLayerMany(documentId, idsJson)) as LayerBatchResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerIds: d.layerIds ?? [], info: normalizeInfo(d.info) };
  }

  static mergeLayer(documentId: number, layerId: number): LayerOutcome {
    const parsed = JSON.parse(native.mergeLayer(documentId, layerId)) as LayerDuplicateResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static deleteLayer(documentId: number, layerId: number): void {
    native.deleteLayer(documentId, layerId);
  }

  /**
   * 批量删除图层：引擎在一次 checkpoint 内删完整批，因此**一次撤销即可恢复全部**。
   * 父子同时出现在 `ids` 时，引擎会剔除「祖先也被选中」的后代，返回实际删除数。
   */
  static layerDeleteMany(documentId: number, ids: number[]): number {
    const parsed = JSON.parse(native.layerDeleteMany(documentId, JSON.stringify(ids ?? []))) as DeleteManyResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.deleted ?? 0;
  }

  /** 复制可见：把所有可见图层从底到顶合成到一个新像素图层（不改变原图层）。 */
  static async copyVisible(documentId: number): Promise<LayerOutcome> {
    const parsed = JSON.parse(await native.copyVisible(documentId)) as LayerOutcomeResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { layerId: d.layerId, info: normalizeInfo(d.info) };
  }

  static addAdjustment(documentId: number, kind: string, paramsJson: string): void {
    native.addAdjustment(documentId, kind, paramsJson);
  }

  static updateAdjustment(documentId: number, layerId: number, paramsJson: string): void {
    native.updateAdjustment(documentId, layerId, paramsJson);
  }

  static adjustment(documentId: number, layerId: number): AdjustmentInfo {
    const parsed = JSON.parse(native.getAdjustment(documentId, layerId)) as AdjustmentResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data as RawAdjustmentInfo;
    // native 返回 levels/curves 顶层参数（adjustment_json），优先采用；旧路径仍兼容 levelsData/curvesData。
    let levelsData: LevelsAdjustmentInfo | undefined = d.levelsData;
    if (levelsData === undefined && d.type === 'levels' && d.master !== undefined) {
      levelsData = {
        type: 'levels',
        master: d.master as LevelsChannelInfo,
        perChannel: (d.perChannel ?? []) as [LevelsChannelInfo, LevelsChannelInfo, LevelsChannelInfo],
        space: d.space ?? 'rgb',
        black: (d.black ?? identityLevelsChannel()) as LevelsChannelInfo
      };
    }
    let curvesData: CurvesAdjustmentInfo | undefined = d.curvesData;
    if (curvesData === undefined && d.type === 'curves' && d.master !== undefined) {
      curvesData = {
        type: 'curves',
        master: d.master as CurvePointInfo[],
        perChannel: (d.perChannel ?? []) as [CurvePointInfo[], CurvePointInfo[], CurvePointInfo[]],
        space: d.space ?? 'rgb',
        black: (d.black ?? identityCurve()) as CurvePointInfo[],
        pencil: d.pencil ?? false
      };
    }
    return {
      type: d.type ?? '',
      brightness: d.brightness ?? 0,
      contrast: d.contrast ?? 0,
      exposure: d.exposure ?? 0,
      offset: d.offset ?? 0,
      gamma: d.gamma ?? 1,
      vibrance: d.vibrance ?? 0,
      saturation: d.saturation ?? 0,
      hue: d.hue ?? 0,
      lightness: d.lightness ?? 0,
      levels: d.levels ?? 4,
      level: d.level ?? 0.5,
      colorize: d.colorize ?? false,
      // 色彩平衡/通道混合器/照片滤镜/白平衡（可选字段，原样透传）。
      temperature: d.temperature,
      tint: d.tint,
      shadows: d.shadows,
      midtones: d.midtones,
      highlights: d.highlights,
      preserveLuminosity: d.preserveLuminosity,
      matrix: d.matrix,
      monochrome: d.monochrome,
      color: d.color,
      density: d.density,
      amount: d.amount,
      midpoint: d.midpoint,
      roundness: d.roundness,
      feather: d.feather,
      weights: d.weights,
      tinted: d.tinted,
      tintColor: d.tintColor,
      gradientStops: d.gradientStops ?? d.stops,
      reverse: d.reverse,
      dither: d.dither,
      lookupName: d.lookupName,
      lut: d.lut,
      lookupSize: d.lookupSize,
      lookupTetrahedral: d.lookupTetrahedral,
      hueRanges: d.hueRanges ?? d.ranges,
      selectiveRelative: d.selectiveRelative ?? d.relative,
      selectiveAdjustments: d.selectiveAdjustments ?? d.adjustments,
      levelsData: normalizeLevels(levelsData),
      curvesData: normalizeCurves(curvesData)
    };
  }

  static undo(documentId: number): DocumentInfo {
    const parsed = JSON.parse(native.undo(documentId)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static redo(documentId: number): DocumentInfo {
    const parsed = JSON.parse(native.redo(documentId)) as InfoResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  static async exportImage(documentId: number, format: string, quality: number, maxSide: number = 0): Promise<ArrayBuffer> {
    return native.exportImage(documentId, format, quality, maxSide);
  }

  static layerEffects(documentId: number, layerId: number): LayerEffectsInfo {
    const parsed = JSON.parse(native.layerEffects(documentId, layerId)) as EffectsResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerEffects(parsed.data);
  }

  static updateLayerEffect(documentId: number, layerId: number, paramsJson: string): LayerEffectsInfo {
    const parsed = JSON.parse(native.updateLayerEffect(documentId, layerId, paramsJson)) as EffectsResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerEffects(parsed.data);
  }

  static updateLayerEffectsBatch(documentId: number, layerId: number, paramsJson: string): LayerEffectsInfo {
    const parsed = JSON.parse(native.updateLayerEffectsBatch(documentId, layerId, paramsJson)) as EffectsResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerEffects(parsed.data);
  }

  // The native side returns bare RGBA8 bytes (no size header), so they go straight to PixelMap.
  static renderPixels(documentId: number, x: number, y: number, w: number, h: number): ArrayBuffer {
    return native.renderPixels(documentId, x, y, w, h);
  }

  static async renderPixelsAsync(documentId: number, x: number, y: number, w: number, h: number): Promise<ArrayBuffer> {
    return native.renderPixelsAsync(documentId, x, y, w, h);
  }

  static revision(documentId: number): number {
    const parsed = JSON.parse(native.revision(documentId)) as RevisionResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.revision ?? 0;
  }

  /** 合成结果的 RGB 直方图（条带合成，异步工作线程，不阻塞 UI）。 */
  static async histogram(documentId: number): Promise<HistogramInfo> {
    const parsed = JSON.parse(await native.histogram(documentId)) as HistogramResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return {
      width: d.width ?? 0,
      height: d.height ?? 0,
      samples: d.samples ?? 0,
      transparent: d.transparent ?? 0,
      invalid: d.invalid ?? 0,
      shadows: d.shadows ?? [0, 0, 0],
      highlights: d.highlights ?? [0, 0, 0],
      rgb: d.rgb ?? [[], [], []],
      ms: d.ms ?? 0
    };
  }

  /** 图像信息/EXIF（只读小 JSON，同步）。 */
  static metadata(documentId: number): ImageMetadataInfo {
    const parsed = JSON.parse(native.metadata(documentId)) as MetadataResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    const raw = d.exif as ExifInfo | null | undefined;
    const exif: ExifInfo | undefined = (raw === null || raw === undefined) ? undefined : {
      make: raw.make ?? '',
      model: raw.model ?? '',
      lens: raw.lens ?? '',
      exposureTime: raw.exposureTime ?? 0,
      fNumber: raw.fNumber ?? 0,
      iso: raw.iso ?? 0,
      focalLength: raw.focalLength ?? 0,
      focalLength35mm: raw.focalLength35mm ?? 0,
      dateTaken: raw.dateTaken ?? ''
    };
    return {
      name: d.name ?? '',
      width: d.width ?? 0,
      height: d.height ?? 0,
      mode: d.mode ?? '',
      depth: d.depth ?? '',
      resolution: d.resolution ?? 0,
      layers: d.layers ?? 0,
      selection: d.selection ?? false,
      iccBytes: d.iccBytes ?? 0,
      iccName: d.iccName ?? '',
      iccColorSpace: d.iccColorSpace ?? '',
      iccManaged: d.iccManaged ?? false,
      xmp: d.xmp ?? false,
      exif: exif
    };
  }

  /** 设备算力档案（native 进程级缓存，仅首次调用探测）。 */
  static computeProfile(): ComputeProfileInfo {
    const parsed = JSON.parse(native.computeProfile()) as ComputeProfileResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  /**
   * 进程级内存预算（打开任何文档前调用一次）。单位 MB；0 = 恢复 crate 默认（回退点），
   * dir 空 = 关闭溢写。溢写目录不可用只产生 warning，fx/scratch 预算仍生效。
   */
  static configureMemory(dir: string, spillMB: number, fxMB: number, scratchMB: number): string[] {
    const parsed = JSON.parse(native.configureMemory(dir, spillMB, fxMB, scratchMB)) as ConfigureMemoryResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.warnings ?? [];
  }

  /** 共享内存探测器的当前读数：availableRam 为 null 表示未知；constraintUnreadable 为真表示 fail-closed。 */
  static memoryAvailable(): MemoryAvailableInfo {
    const parsed = JSON.parse(native.memoryAvailable()) as MemoryAvailableResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return {
      availableRam: parsed.data.availableRam ?? null,
      swapFree: parsed.data.swapFree ?? null,
      constraintUnreadable: parsed.data.constraintUnreadable ?? false
    };
  }

  static layerMaskGet(documentId: number, layerId: number): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskGet(documentId, layerId)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  static layerMaskAdd(documentId: number, layerId: number, fill: string): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskAdd(documentId, layerId, fill)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  static layerMaskSet(documentId: number, layerId: number, paramsJson: string): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskSet(documentId, layerId, paramsJson)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  static layerMaskFillFromSelection(documentId: number, layerId: number, mode: string): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskFillFromSelection(documentId, layerId, mode)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  static layerMaskApply(documentId: number, layerId: number): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskApply(documentId, layerId)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  static layerMaskRemove(documentId: number, layerId: number): LayerMaskInfo {
    const parsed = JSON.parse(native.layerMaskRemove(documentId, layerId)) as LayerMaskResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return normalizeLayerMask(parsed.data);
  }

  /** 把多个图层合并成一个新组；`ids` 顺序即组内子层顺序（引擎会去重保序）。 */
  static layerGroup(documentId: number, ids: number[], name: string): LayerGroupOutcome {
    const parsed = JSON.parse(native.layerGroup(documentId, JSON.stringify(ids ?? []), name)) as LayerGroupResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    const d = parsed.data;
    return { groupId: d.groupId ?? 0, group: normalizeLayer(d.group) };
  }

  /** 解散组，返回提到父级的子层数。 */
  static layerUngroup(documentId: number, layerId: number): number {
    const parsed = JSON.parse(native.layerUngroup(documentId, layerId)) as UngroupResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.count ?? 0;
  }

  /** 设置组的展开/折叠；纯面板状态，不占撤销栈、不触发重渲染。 */
  static layerExpanded(documentId: number, layerId: number, expanded: boolean): boolean {
    const parsed = JSON.parse(native.layerExpanded(documentId, layerId, expanded)) as ExpandedResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.expanded ?? expanded;
  }

  /**
   * 设置图层的剪贴蒙版：开启时该层必须 clip 到同一父级内它下方最近的图层。
   * 同值调用是空操作（不占撤销栈）；成功后返回文档里的实际状态。
   */
  static layerClipped(documentId: number, layerId: number, clipped: boolean): boolean {
    const parsed = JSON.parse(native.layerClipped(documentId, layerId, clipped)) as ClippedResponse;
    if (!parsed.ok) {
      throw new Error(parsed.error);
    }
    return parsed.data.clipped ?? false;
  }

  /**
   * 裁剪到文档坐标矩形 `x0,y0,x1,y1`（`x1`/`y1` 独占，`C-CANVAS-API@1` 第 5 段）。
   *
   * 失败（矩形越界等）抛错；"是否真的改变"由调用方用宽高比较判定（引擎无变化时仍返回
   * `ok=true` 与当前 `DocumentInfo`）。
   */
  static documentCrop(documentId: number, x0: number, y0: number, x1: number, y1: number): DocumentInfo {
    const parsed = JSON.parse(native.documentCrop(documentId, x0, y0, x1, y1)) as InfoResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  /** 透视裁剪：corners 为 TL,TR,BR,BL 四边形（文档 px），异步执行，可撤销。 */
  static async documentPerspectiveCrop(documentId: number, paramsJson: string): Promise<DocumentInfo> {
    const parsed = JSON.parse(await native.documentPerspectiveCrop(documentId, paramsJson)) as InfoResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  /** 扩展背景：按四边留白扩画布并生成边缘像素层，mode 为 mirror / contentAware，可撤销。 */
  static async documentExtendBackground(documentId: number, paramsJson: string): Promise<DocumentInfo> {
    const parsed = JSON.parse(await native.documentExtendBackground(documentId, paramsJson)) as InfoResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  /** 内容识别填充：用选区外像素填充选区，异步执行，一次 checkpoint 可撤销。 */
  static async contentAwareFill(documentId: number, layerId: number, paramsJson: string = '{}'): Promise<ContentAwareFillOutcome> {
    const parsed = JSON.parse(await native.contentAwareFillWith(documentId, layerId, paramsJson)) as ContentAwareFillResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  /** 变形实时预览：返回 `[w u32][h u32][RGBA8]` 低分辨率预览字节，只读、不改文档。 */
  static async layerWarpPreview(documentId: number, layerId: number, paramsJson: string): Promise<ArrayBuffer> {
    return native.layerWarpPreview(documentId, layerId, paramsJson);
  }

  /** 网格变形：points 为 4×4 锚点（行主序，文档 px），异步执行，一次 checkpoint 可撤销。 */
  static async layerWarp(documentId: number, layerId: number, paramsJson: string): Promise<WarpOutcome> {
    const parsed = JSON.parse(await native.layerWarp(documentId, layerId, paramsJson)) as WarpResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  /** 多图钉变形：pins 为图钉的原始位置与目标位置，异步执行，一次 checkpoint 可撤销。 */
  static async layerPuppetWarp(documentId: number, layerId: number, paramsJson: string): Promise<WarpOutcome> {
    const parsed = JSON.parse(await native.layerPuppetWarp(documentId, layerId, paramsJson)) as WarpResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return parsed.data;
  }

  /**
   * 按目标尺寸与锚点调整画布；`anchor` ∈ 0..8（`row * 3 + col`，4 = 中心）。
   * 失败（非法尺寸/锚点、超出上限）抛错，成功返回当前 `DocumentInfo`。
   */
  static documentResizeCanvas(documentId: number, width: number, height: number, anchor: number): DocumentInfo {
    const parsed = JSON.parse(native.documentResizeCanvas(documentId, width, height, anchor)) as InfoResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeInfo(parsed.data);
  }

  /** 读取参考线与标尺原点（只读，不占撤销栈、不影响 revision）。 */
  static guidesGet(documentId: number): GuidesInfo {
    const parsed = JSON.parse(native.guidesGet(documentId)) as GuidesResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeGuides(parsed.data);
  }

  /**
   * 全量替换参考线与标尺原点。`paramsJson` 的 `horizontal` / `vertical` / `origin` 均可选，
   * 缺省键表示该轴不改；与当前状态完全一致时不写入、不占撤销栈。
   */
  static guidesSet(documentId: number, paramsJson: string): GuidesInfo {
    const parsed = JSON.parse(native.guidesSet(documentId, paramsJson)) as GuidesResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    return normalizeGuides(parsed.data);
  }

  /**
   * 图层自由变换（`C-XFORM-API@1`）：`paramsJson` 的 `scaleX` / `scaleY` / `angle` / `dx` / `dy`
   * 全部可选且**相对当前状态**（倍率 / 度数增量 / 像素增量）；一次调用一次撤销点。
   *
   * 失败（非法参数、图层不存在、类型不支持、输出过大）抛错；全默认值提交是空操作（引擎不写、
   * 不占撤销栈、仍返回 `ok=true`）。
   */
  static layerTransform(documentId: number, layerId: number, paramsJson: string): LayerTransformInfo {
    const parsed = JSON.parse(native.layerTransform(documentId, layerId, paramsJson)) as LayerTransformResponse;
    if (parsed.ok !== true) {
      throw new Error(parsed.error);
    }
    // Rust 侧 eprintln! 在鸿蒙设备上不进 hilog，性能数据只能由 ArkTS 侧转发。
    const perf = parsed.perf;
    if (perf !== undefined) {
      const readMs = perf.readMs !== undefined ? perf.readMs : 0;
      const fillMs = perf.fillMs !== undefined ? perf.fillMs : 0;
      const writeMs = perf.writeMs !== undefined ? perf.writeMs : 0;
      const pruneMs = perf.pruneMs !== undefined ? perf.pruneMs : 0;
      hilog.info(PERF_DOMAIN, PERF_TAG, '%{public}s',
        'transform ms=' + perf.totalMs.toFixed(1)
        + ' resampleMs=' + perf.resampleMs.toFixed(1)
        + ' px=' + perf.resamplePixels
        + ' calls=' + perf.resampleCalls
        + ' threads=' + perf.threads
        + ' readMs=' + readMs.toFixed(1)
        + ' fillMs=' + fillMs.toFixed(1)
        + ' writeMs=' + writeMs.toFixed(1)
        + ' pruneMs=' + pruneMs.toFixed(1));
    }
    return normalizeLayerTransform(parsed.data);
  }

}

export function flattenLayers(layers: LayerInfo[], depth: number): LayerInfo[] {
  const out: LayerInfo[] = [];
  for (const layer of layers) {
    out.push({
      id: layer.id,
      name: layer.name,
      kind: layer.kind,
      visible: layer.visible,
      opacity: layer.opacity,
      fillOpacity: layer.fillOpacity,
      blend: layer.blend,
      clipped: layer.clipped,
      depth: depth,
      isGroup: layer.isGroup,
      expanded: layer.expanded,
      children: layer.children
    });
    // 组折叠时保留该组行本身，但不再展开其子层（面板与 `Group.expanded` 一致）。
    if (layer.children.length > 0 && layer.expanded !== false) {
      out.push(...flattenLayers(layer.children, depth + 1));
    }
  }
  return out;
}
/**
 * PAN-PREFETCH@1：判断当前可见文档矩形是否越出已渲染的 detail tile。
 * 纯函数（无 UI/NAPI 依赖），供 Index.ets 的手势预判调用，也便于 hypium 回归测试。
 * 参数均为文档像素坐标；边界相等视为「未越出」（与 renderDetail 的命中判定一致）。
 */
export function visibleRectLeavesTile(
  visibleX0: number, visibleY0: number, visibleX1: number, visibleY1: number,
  tileX: number, tileY: number, tileW: number, tileH: number
): boolean {
  return visibleX0 < tileX || visibleY0 < tileY ||
    visibleX1 > tileX + tileW || visibleY1 > tileY + tileH;
}

/** 透视裁剪四角（TL,TR,BR,BL，文档 px）是否构成严格凸四边形，与 Rust convex_quad 同语义。 */
export function perspectiveQuadValid(points: number[]): boolean {
  if (points.length !== 8) {
    return false;
  }
  for (const value of points) {
    if (!Number.isFinite(value)) {
      return false;
    }
  }
  let area2: number = 0;
  for (let i = 0; i < 4; i++) {
    const ax: number = points[i * 2];
    const ay: number = points[i * 2 + 1];
    const j: number = ((i + 1) % 4) * 2;
    const k: number = ((i + 2) % 4) * 2;
    const e1x: number = points[j] - ax;
    const e1y: number = points[j + 1] - ay;
    const e2x: number = points[k] - points[j];
    const e2y: number = points[k + 1] - points[j + 1];
    const cross: number = e1x * e2y - e1y * e2x;
    const lengths: number = Math.sqrt(e1x * e1x + e1y * e1y) * Math.sqrt(e2x * e2x + e2y * e2y);
    if (cross <= 1e-3 * lengths) {
      return false;
    }
    area2 += ax * points[j + 1] - points[j] * ay;
  }
  return area2 >= 2.0;
}

/** 透视裁剪默认输出尺寸：上下边均值 × 左右边均值（与 Rust quad_size 一致）。 */
export function perspectiveQuadSize(points: number[]): number[] {
  const dist = (ax: number, ay: number, bx: number, by: number): number => Math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
  const w: number = (dist(points[0], points[1], points[2], points[3]) + dist(points[6], points[7], points[4], points[5])) / 2;
  const h: number = (dist(points[0], points[1], points[6], points[7]) + dist(points[2], points[3], points[4], points[5])) / 2;
  return [Math.max(1, Math.round(w)), Math.max(1, Math.round(h))];
}

export interface ExtendMargins {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

/** 由留白宽度与方向键生成四边留白，取值与原生 0..2048 校验一致。 */
export function extendBackgroundMargins(margin: number, sides: string): ExtendMargins {
  const m: number = Math.max(0, Math.min(2048, Math.round(margin)));
  const horizontal: boolean = sides === 'horizontal' || sides === 'all';
  const vertical: boolean = sides === 'vertical' || sides === 'all';
  return {
    left: horizontal || sides === 'left' ? m : 0,
    right: horizontal || sides === 'right' ? m : 0,
    top: vertical || sides === 'top' ? m : 0,
    bottom: vertical || sides === 'bottom' ? m : 0,
  };
}


