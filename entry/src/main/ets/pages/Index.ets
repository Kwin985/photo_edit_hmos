import { image } from '@kit.ImageKit';
import { picker, fileIo, fileUri } from '@kit.CoreFileKit';
import { font, promptAction, router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { preferences, uniformTypeDescriptor as utd } from '@kit.ArkData';
import { bundleManager, common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { KeyCode } from '@kit.InputKit';
import { Engine, DocumentInfo, LayerInfo, AdjustmentInfo, HueRangeInfo, GradientStopInfo, LevelsAdjustmentInfo, LevelsChannelInfo, CurvesAdjustmentInfo, CurvePointInfo, SelectionInfo, HistogramInfo, ImageMetadataInfo, emptyAdjustment, flattenLayers, visibleRectLeavesTile, perspectiveQuadValid, perspectiveQuadSize, extendBackgroundMargins, LayerEffectInfo, LayerEffectsInfo, FxGradientInfo, FxGradientStop, LayerEditInfo, LayerMaskInfo, GuidesInfo, CutoutOutcome, identityLevelsChannel, identityCurve, defaultLevelsAdjustment, defaultCurvesAdjustment, normalizeCurvePoints, curveSamples } from '../engine/Engine';
import { FilterDef, FilterParamDef, FILTER_GROUPS, FILTERS, filtersInGroup, visibleFiltersInGroup, visibleFilterGroups, firstVisibleFilter, sanitizeHiddenFilterIds, findFilter, buildFilterArgs, wholeStepDomain, wholeStepValue } from '../engine/FilterCatalog';
import { GalleryParamDef, GalleryPresetDef, GALLERY_CATEGORIES, GALLERY_PRESETS, galleryPresetsInCategory, findGalleryPreset, buildGalleryArgs } from '../engine/GalleryCatalog';

const COLOR_ROOT: string = '#0a0b0d';
const COLOR_CANVAS: string = '#101216';
const COLOR_BAR: string = '#14161b';
const COLOR_TEXT: string = '#eceff4';
const COLOR_MUTED: string = '#8b95a4';

const COLOR_LAYER_CARD: string = '#18232f';
const COLOR_LAYER_ACCENT: string = '#4aa3ff';
const COLOR_ADJUST_CARD: string = '#221d30';
const COLOR_ADJUST_ACCENT: string = '#a98bfa';
const COLOR_EXPORT_CARD: string = '#17251e';
const COLOR_STICKER_CARD: string = '#2a1b26';
const COLOR_STICKER_ACCENT: string = '#ff77b0';
const COLOR_COLLAGE_CARD: string = '#16232b';
const COLOR_COLLAGE_ACCENT: string = '#5cc8ff';
const COLOR_BORDER_CARD: string = '#202b22';
const COLOR_BORDER_ACCENT: string = '#b8dc8f';
const COLOR_EXPORT_ACCENT: string = '#48c78e';

const COLOR_BRUSH_CARD: string = '#2a1d10';
const COLOR_BRUSH_ACCENT: string = '#f59e0b';
const COLOR_SELECT_CARD: string = '#0b2b28';
const COLOR_SELECT_ACCENT: string = '#2dd4bf';
const COLOR_FILTER_CARD: string = '#2b1220';
const COLOR_FILTER_ACCENT: string = '#ec4899';
const COLOR_SHAPE_CARD: string = '#181639';
const COLOR_SHAPE_ACCENT: string = '#6366f1';
const COLOR_TYPE_CARD: string = '#1b2a10';
const COLOR_TYPE_ACCENT: string = '#84cc16';
const BRUSH_COLORS: string[] = ['#ffffff', '#111827', '#e5484d', '#f5a524', '#30a46c', '#3b82f6', '#8b5cf6'];
// 裁剪比例预设（对标 GIMP / ImageToolbox 的宽高比锁定）：0 = 自由，其余为 宽/高。
const CROP_ASPECT_LABELS: string[] = ['自由', '1:1', '4:3', '3:4', '16:9', '9:16'];
const CROP_ASPECT_VALUES: number[] = [0, 1, 4 / 3, 3 / 4, 16 / 9, 9 / 16];
/** 最近取色最多保留 8 个（与固定色板同尺寸，避免面板换行）。 */
const RECENT_COLOR_LIMIT: number = 8;

// 首选项存储（R2）：单实例名 + 四个键，读写全部走同步 API 并静默失败。
// 品牌更名遗留：旧实例名 'artsphoto_prefs' → 新实例名 'artphoto_prefs'，
// 旧名保留为迁移源（见 migrateLegacyPrefs），避免用户升级后丢失标尺/网格/缩放等设置。
const PREFS_NAME: string = 'artphoto_prefs';
const PREFS_NAME_LEGACY: string = 'artsphoto_prefs';
const PREF_KEY_RULERS: string = 'rulers';
const PREF_KEY_GRID_SIZE: string = 'gridSize';
const PREF_KEY_GUIDES: string = 'guides';
const PREF_KEY_DEFAULT_ZOOM: string = 'defaultZoom';
const PREF_KEY_NEW_DOC_W: string = 'newDocWidth';
const PREF_KEY_NEW_DOC_H: string = 'newDocHeight';
const PREF_KEY_RECENT_FILES: string = 'recentFiles';
const PREF_KEY_FX_PRESETS: string = 'fxPresets';
const PREF_KEY_PALETTES: string = 'palettes';
const PREF_KEY_HIDDEN_FILTERS: string = 'hiddenFilters';
const PREF_KEY_FILTER_PRESETS: string = 'filterPresets';
/** 最多保存 12 个命名色板（与最近颜色 8 个色点/行同量级）。 */
const MAX_PALETTES: number = 12;


const PERF_DOMAIN: number = 0x0A01;
const PERF_TAG: string = 'PERF';
const MIN_ZOOM: number = 0.1;
const MAX_ZOOM: number = 16;
/** 钢笔工具按下后判定为拖拽控制柄的最小位移平方阈值（vp²），避免点击误判为拖拽。 */
const PEN_DRAG_THRESHOLD_SQ: number = 64; // 8vp 阈值
const DETAIL_DELAY_MS: number = 140;
const MAX_DETAIL_PIXELS: number = 8000000;
const DETAIL_MARGIN: number = 0.12;
// detail 渲染区域的网格对齐粒度（见 renderDetail）：区域边界对齐到该格后，
// 平移/缩放不足一格时缓存键保持不变，可直接命中已缓存的像素字节。
const DETAIL_TILE: number = 256;
// C-COMPARE-UI@1：对比快照尺寸上限（4000×4000，与引擎大图档一致）；超限文档禁用对比按钮。
const COMPARE_MAX_PIXELS: number = 16384000;
// 打开文档后延迟保存原始快照的间隔：避开打开首帧渲染与缩略图队列的竞争。
const COMPARE_SNAPSHOT_DELAY_MS: number = 500;
// 左上角悬浮缩放工具条（.position({ x: 12, y: 12 })）的命中矩形：
// 该区域内的触摸不交给画布，否则画笔工具下点「适应」「1:1」会误落一笔并让文档版本号递增。
const ZOOM_BAR_RIGHT: number = 330;
const ZOOM_BAR_BOTTOM: number = 72;
// 交互式裁剪手柄（C-CROPMODE-UI@1）：手柄视觉边长 / 命中区边长 / 框最小屏幕边长。
const CROP_HANDLE_VP: number = 12;
const CROP_HANDLE_HIT_VP: number = 24;
const CROP_MIN_VP: number = 32;
// 手柄中心相对框边界的内移量（P2 缺陷修复）：初始框贴文档 0 边界时，左边缘手柄中心
// 恰好落在系统侧滑返回手势区，触摸被系统吞掉。内移量取命中区边长 24vp，
// 使手柄中心 = 边界 + 24vp（以 2x 密度计约 48px），远离边缘手势触发点。
// 注意：只影响手柄的绘制位置与命中热区，框线/遮罩/尺寸标签仍按真实框计算。
const CROP_HANDLE_INSET_VP: number = 24;
// 框外遮罩与框体强调色（CROP_ACCENT 与 COLOR_LAYER_ACCENT 同值，视觉上归入「画布」分组）。
const CROP_MASK_COLOR: string = 'rgba(0, 0, 0, 0.45)';
const CROP_ACCENT: string = '#4aa3ff';
// 视图辅助（V2）：网格与参考线都是 1px 叠加层，只画视口可见区。
const GRID_LINE_COLOR: string = 'rgba(255, 255, 255, 0.18)';
// 网格屏幕间距下限：缩放较小时线会密到糊成一片且拖慢重绘，低于该值直接跳过绘制。
const GRID_MIN_SCREEN: number = 8;
const GUIDE_LINE_COLOR: string = '#22d3ee';
// 标尺刻度条：上/左两条尺带，Canvas 2D 绘制单位为 vp（与 viewportW/H 同一坐标系）。
const RULER_SIZE_VP: number = 20;
const RULER_BG: string = 'rgba(18, 20, 24, 0.92)';
const RULER_TICK: string = '#8b98a8';
const RULER_TEXT: string = '#a9b7c6';
// 主刻度屏幕间距下限：低于该值时相邻数字会挤在一起，需升到下一档步长。
const RULER_MIN_SPACING: number = 60;
// 设备形态断点（HarmonyOS 响应式标准：sm <600vp、md 600-840vp、lg >=840vp）。
// 阔直板是 phone 形态的宽屏直板机（长宽比约 1:1.69，竖屏约 440x744vp）。
// 旧阈值 820vp 只覆盖 lg 断点：阔直板横屏约 744vp 仍走上下布局，
// 画布高度被 330vp 底栏挤到不足 30vp；下调到 md 断点下沿后横屏自动左右分栏。
const WIDE_BREAKPOINT_VP: number = 600;
const LG_BREAKPOINT_VP: number = 840;
// 左右分栏时右侧面板宽度：md 断点收窄到 300vp，把宽度让给画布；lg 断点保持 350vp。
const PANEL_WIDTH_MD_VP: number = 300;
const PANEL_WIDTH_LG_VP: number = 350;

interface HslPayload {
  hue: number;
  saturation: number;
  lightness: number;
  colorize: boolean;
  ranges?: HueRangeInfo[];
}

/** CMP-193@3：滤镜面板局部撤销快照，记录滤镜 id 与整张参数表。 */
interface FilterHistoryEntry {
  kind: string;
  values: Map<string, number>;
}

interface StickerDef {
  id: string;
  label: string;
  glyph: string;
  color: number[];
}

interface CollageTemplate {
  id: string;
  label: string;
  cells: number[][];
}

interface BorderPreset {
  id: string;
  label: string;
  color: number[];
}

interface AdjustPatch {
  brightness?: number;
  contrast?: number;
  exposure?: number;
  offset?: number;
  gamma?: number;
  vibrance?: number;
  saturation?: number;
  hue?: number;
  lightness?: number;
  levels?: number;
  level?: number;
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
  levelsData?: LevelsAdjustmentInfo;
  curvesData?: CurvesAdjustmentInfo;
  hueRanges?: HueRangeInfo[];
}

// 图层二次编辑 apply 请求参数（C-EDIT-UI@1 §A）：键名与 C-EDIT-API@1 的 EditParams 逐字一致；
// 未出现的键不覆盖引擎原值。全部字段可选，因此"只改一项"的提交就是只带一个键。
interface EditPatch {
  text?: string;
  fontFamily?: string;
  size?: number;
  color?: number[];
  fillColor?: number[];
  strokeColor?: number[];
  strokeWidth?: number;
  dx?: number;
  dy?: number;
}

// 视图辅助（V2）请求参数：与 pc_guides_set 的请求键逐字一致，未出现的键不改引擎原值。
interface GuidesPatch {
  horizontal?: number[];
  vertical?: number[];
  origin?: number[];
}

// guidesGet / guidesSet 的返回结构：水平/竖直参考线是文档像素坐标，origin 是标尺原点。
// 注意：必须直接使用 Engine 导出的 GuidesInfo，不要另声明同构接口——ArkTS 禁止结构化类型
// （arkts-no-structural-typing），本地同构接口与引擎返回类型互不相容。

interface BrushPoint {
  x: number;
  y: number;
  pressure: number;
  time: number;
}

interface BrushParams {
  size: number;
  hardness: number;
  opacity: number;
  flow: number;
  spacing: number;
  pressureSize: boolean;
  erase: boolean;
  color: number[];
}

interface SelectParams {
  kind: string;
  x0: number;
  y0: number;
  x1: number;
  y1: number;
  mode: string;
  feather: number;
  points: number[][];
  x: number;
  y: number;
  tolerance: number;
  contiguous: boolean;
  size?: number;
  hardness?: number;
  opacity?: number;
}

interface ShapeParams {
  kind: string;
  x: number;
  y: number;
  w: number;
  h: number;
  fromX: number;
  fromY: number;
  toX: number;
  toY: number;
  weight: number;
  radius: number;
  fill: number[];
  stroke: number[];
  strokeWidth: number;
  name: string;
}

interface TextParams {
  text: string;
  fontFamily: string;
  size: number;
  x: number;
  y: number;
  color: number[];
  name: string;
}

interface BlendOption {
  label: string;
  value: string;
}

interface PhotoFitOption {
  label: string;
  value: string;
}

interface WarpStyleOption {
  label: string;
  value: string;
}

interface ExtendBgOption {
  label: string;
  value: string;
}

interface CafStroke {
  mode: string;
  size: number;
  points: number[];
}

interface PuppetPinState {
  src: number[];
  dst: number[];
}

interface PuppetParams {
  pins: PuppetPinState[];
  mode: string;
  density: string;
  expansion: number;
}

// 图层样式 apply 请求参数：显式接口，避免 ArkTS 严格模式下的无类型对象字面量与动态索引赋值。
// 键名与 C-EFFECTS-API@2 的 apply 请求表逐字一致；未出现在请求中的键不会覆盖引擎原值（R6.4）。
interface FxUpdateParams {
  op: string;
  kind?: string;
  index?: number;
  enabled?: boolean;
  blend?: string;
  opacity?: number;
  color?: number[];
  angle?: number;
  distance?: number;
  spread?: number;
  size?: number;
  position?: string;
  technique?: string;
  knocksOut?: boolean;
  antiAlias?: boolean;
  // 内发光源（edge/center）
  source?: string;
  // 渐变叠加：stops 必须整体提交（首尾改值、中间项原样保留）
  gradientStops?: FxGradientStop[];
  gradientStyle?: string;
  gradientScale?: number;
  reverse?: boolean;
  align?: boolean;
  dither?: boolean;
  // 斜面与浮雕
  bevelStyle?: string;
  bevelTechnique?: string;
  depth?: number;
  up?: boolean;
  soften?: number;
  altitude?: number;
  highlightColor?: number[];
  highlightOpacity?: number;
  shadowColor?: number[];
  shadowOpacity?: number;
}

// 图层样式预设：命名的 LayerEffectsInfo 组合，可保存/套用（G7）。
interface FxPreset {
  name: string;
  data: LayerEffectsInfo;
}

// Camera Raw 预设（CMP-CAMERA-RAW@1，对标 Compositor 2.2.1）：一组滤镜滑杆值的命名快照。
interface FilterPresetValue {
  key: string;
  value: number;
}

interface FilterPreset {
  name: string;
  values: FilterPresetValue[];
}

/** 命名调色板（GIMP/Krita 色板的最小可用形态）：名称 + 最多 8 个十六进制颜色。 */
interface SavedPalette {
  name: string;
  colors: string[];
}

const FX_CARD_BG: string = '#1b2836';
const FX_GROUP_BG: string = '#22303f';
const FX_GROUP_ACTIVE_BG: string = '#2a3d55';
const FX_TEXT: string = '#dcecff';
const FX_TEXT_MUTED: string = '#9fb3c8';
const FX_ENABLED: string = '#7ee787';
const FX_DISABLED: string = '#55606d';
// 新增四组的分组强调色（C-FX-UI@2 视觉值表）；既有三组色点（#6ea8ff/#5ad1c4/#f7b955）保持不变。
const FX_ACCENT_INNER_SHADOW: string = '#ff7a45';
const FX_ACCENT_INNER_GLOW: string = '#ff6ec7';
const FX_ACCENT_GRADIENT: string = '#b9a4ff';
const FX_ACCENT_BEVEL: string = '#d9e2ec';

// 图层蒙版（C-MASK-UI@1 §E）：黑/白通道语义的中性浅色系，只作 UI 主题色，
// 不参与任何图像像素写入（颜色通道仍为既有 BGR 直通）。
const COLOR_MASK_CARD: string = '#1c2027';
const COLOR_MASK_GROUP: string = '#262b33';
const COLOR_MASK_ACCENT: string = '#e2e8f0';
const COLOR_MASK_TEXT: string = '#f1f5f9';
const COLOR_MASK_MUTED: string = '#9aa4b2';
const COLOR_MASK_DANGER: string = '#ff8b8b';

const WARP_STYLE_OPTIONS: WarpStyleOption[] = [
  { label: '自定义', value: 'custom' },
  { label: '弧形', value: 'arc' },
  { label: '膨胀', value: 'bulge' },
  { label: '波浪', value: 'wave' },
  { label: '鱼眼', value: 'fisheye' },
  { label: '充气', value: 'inflate' },
  { label: '挤压', value: 'squeeze' },
  { label: '扭曲', value: 'twist' },
  { label: '旗帜', value: 'flag' }
];

const EXT_BG_SIDES: ExtendBgOption[] = [
  { label: '四周', value: 'all' },
  { label: '左右', value: 'horizontal' },
  { label: '上下', value: 'vertical' },
  { label: '左侧', value: 'left' },
  { label: '右侧', value: 'right' },
  { label: '顶部', value: 'top' },
  { label: '底部', value: 'bottom' }
];

const EXT_BG_MODES: ExtendBgOption[] = [
  { label: '镜像扩展', value: 'mirror' },
  { label: '内容识别', value: 'contentAware' }
];

const PHOTO_FIT_OPTIONS: PhotoFitOption[] = [
  { label: '适应', value: 'contain' },
  { label: '铺满', value: 'cover' },
  { label: '拉伸', value: 'stretch' }
];

const BLEND_OPTIONS: BlendOption[] = [
  { label: '正常', value: 'Normal' },
  { label: '正片叠底', value: 'Multiply' },
  { label: '滤色', value: 'Screen' },
  { label: '叠加', value: 'Overlay' },
  { label: '变暗', value: 'Darken' },
  { label: '变亮', value: 'Lighten' },
  { label: '颜色加深', value: 'ColorBurn' },
  { label: '颜色减淡', value: 'ColorDodge' },
  { label: '柔光', value: 'SoftLight' },
  { label: '强光', value: 'HardLight' },
  { label: '差值', value: 'Difference' },
  { label: '排除', value: 'Exclusion' },
  { label: '色相', value: 'Hue' },
  { label: '饱和度', value: 'Saturation' },
  { label: '颜色', value: 'Color' },
  { label: '明度', value: 'Luminosity' }
];

@Entry
@Component
struct Index {
  @StorageProp('quickAction') quickAction: string = '';
  @StorageProp('recentFiles') recentFiles: string[] = [];
  @State docId: number = 0;
  @State info: DocumentInfo | undefined = undefined;
  @State layers: LayerInfo[] = [];
  @State selectedLayerId: number = 0;
  @State pixelMap: image.PixelMap | undefined = undefined;
  // C-COMPARE-UI@1：对比态 UI 开关。compareActive 控制画布手势拦截与按钮高亮，
  // compareReady 表示原始快照已就绪（快照在文档装载完成 500ms 后异步生成，需要触发按钮态刷新），
  // compareFit 兼容「画布被裁剪/扩展后快照尺寸≠当前画布尺寸」的显示（Contain 保持原图比例）。
  @State compareActive: boolean = false;
  @State compareReady: boolean = false;
  @State compareFit: ImageFit = ImageFit.Fill;
  @State adjust: AdjustmentInfo = emptyAdjustment();
  // 对标醒图多通道 HSL：0=总通道，1..6=红/黄/绿/青/蓝/洋红。
  @State hslChannel: number = 0;
  @State levelsChannel: number = 0;
  @State curvesChannel: number = 0;
  @State curvesPointIndex: number = 0;
  @State zoom: number = 1;
  @State panX: number = 0;
  @State panY: number = 0;
  @State viewportW: number = 0;
  @State viewportH: number = 0;
  @State usingDetail: boolean = false;
  @State regionX: number = 0;
  @State regionY: number = 0;
  @State regionW: number = 0;
  @State regionH: number = 0;
  @State previewPixelW: number = 0;
  @State previewPixelH: number = 0;
  @State busy: boolean = false;
  @State activeFilterJobId: number = 0;
  @State filterProgress: number = -1;
  @State filterRunningLabel: string = '';
  @State filterCancelRequested: boolean = false;
  @State status: string = '打开一张图片开始编辑';
  @State isWide: boolean = false;
  @State screenWidth: number = 0;
  @State exportFormat: string = 'png';
  @State exportQuality: number = 90;
  // 0 = 原始尺寸；否则限制长边（与 Engine.exportImage 的 maxSide 一致）。
  @State exportMaxSide: number = 0;
  @State collageTemplate: string = 'grid4';
  @State borderStrokeWidth: number = 60;
  @State borderColorId: string = 'white';
  @State layerOpacity: number = 100;
  @State layerFillOpacity: number = 100;
  @State layerBlend: string = 'Normal';
  @State photoFit: string = 'cover';
  @State layerNameDraft: string = '';
  @State layerThumb: image.PixelMap | undefined = undefined;
  @State layerThumbVersion: number = 0;
  @State tool: string = 'pan';
  // A1 矢量绘图：钢笔工具状态（1.2.0）
  @State penPathSubpaths: number[] = [];        // 每个子路径的终止 flat index（钢笔按点构建）
  @State penPathKnots: number[] = [];         // [x, y, inX, inY, outX, outY, smooth(0/1)] 平展数组
  @State penActiveSubpath: number = -1;       // 当前正在绘制的 subpath 索引，-1 = 无
  @State penPendingKnot: number = -1;         // 待放置的下一个锚点（-1 = 无）
  @State penDraggingCtrl: boolean = false;    // 是否正在拖拽控制柄
  @State penCtrlKnotIndex: number = -1;       // 被拖拽控制柄的锚点索引
  @State penCtrlSide: string = 'out';         // 'in' | 'out'
  @State penPathLayerId: number = 0;          // 钢笔路径图层 id（由 vectorPathCreate 返回）
  private penDownX: number = 0;                 // 钢笔按下坐标（判定拖拽控制柄用，不驱动 UI）
  private penDownY: number = 0;
  @State brushSize: number = 24;
  @State brushHardness: number = 80;
  @State brushOpacity: number = 100;
  @State brushColor: string = '#e5484d';
  @State recentColors: string[] = [];
  // 直方图（GIMP/Krita/darktable 标配）：打开卡片或编辑后按 revision 异步刷新。
  @State histOpen: boolean = false;
  @State histBusy: boolean = false;
  @State histData: HistogramInfo | undefined = undefined;
  // 图像信息/EXIF（挂在直方图卡下）：sourceBytes/sourceFormat 由打开路径记录。
  @State infoOpen: boolean = false;
  @State metaData: ImageMetadataInfo | undefined = undefined;
  @State sourceBytes: number = 0;
  @State sourceFormat: string = '';
  // 命名调色板（GIMP/Krita 对标）：与最近颜色共用画笔色板，持久化到 preferences。
  @State palettes: SavedPalette[] = [];
  @State paletteOpen: boolean = false;
  @State paletteName: string = '';
  @State selectionKind: string = 'rect';
  @State selectionMode: string = 'replace';
  @State selectionFeather: number = 0;
  // CMP-SELECT@1：Expand/Contract/Border 共享 amount（对标 Compositor 1.6.4，默认 5px）。
  @State selectionMorphAmount: number = 5;
  @State wandTolerance: number = 24;
  @State cafBrushMode: boolean = false;
  @State cafStrokes: CafStroke[] = [];
  @State cafBrushAdd: boolean = true;
  @State cafBrushSize: number = 40;
  @State selectionActive: boolean = false;
  @State selX0: number = 0;
  @State selY0: number = 0;
  @State selX1: number = 0;
  @State selY1: number = 0;
  @State selectionShape: string = 'bounds';
  // 1.3.2 滤镜目录：61 种引擎滤镜按 6 组呈现，数值参数由 Map 状态驱动。
  @State filterKind: string = 'gaussianBlur';
  @State filterGroup: string = '模糊锐化';
  @State filterValues: Map<string, number> = new Map<string, number>();
  // CMP-FILTER-MENU@1（Compositor 2.0）：隐藏滤镜仅从列表移除，偏好持久化在 preferences。
  @State hiddenFilterIds: string[] = [];
  // CMP-CAMERA-RAW@1（Compositor 2.2.1）：Camera Raw 预设，名称 + 滑杆值，跨项目持久化。
  @State cameraRawPresets: FilterPreset[] = [];
  @State cameraRawPresetName: string = '';
  @State cameraRawPresetError: string = '';
  @State cameraRawPresetRenaming: string = '';
  @State filterManageMode: boolean = false;
  // CMP-193@2：滤镜中心十字定位；仅对目录里声明 centerX/centerY 的滤镜可用。
  @State filterPickCenter: boolean = false;
  @State filterCenterX: number = 0.5;
  @State filterCenterY: number = 0.5;
  // CMP-193@3：滤镜/色相饱和度面板各自维护一层参数历史，不污染文档撤销栈。
  private filterUndoStack: FilterHistoryEntry[] = [];
  private filterRedoStack: FilterHistoryEntry[] = [];
  private filterHistoryBase: FilterHistoryEntry | undefined = undefined;
  @State filterUndoCount: number = 0;
  @State filterRedoCount: number = 0;
  private hslUndoStack: HslPayload[] = [];
  private hslRedoStack: HslPayload[] = [];
  private hslHistoryBase: HslPayload | undefined = undefined;
  @State hslUndoCount: number = 0;
  @State hslRedoCount: number = 0;
  // 1.3.3 画廊子目录：47 种预设按 6 类呈现，参数与主滤镜分开存放。
  @State galleryCategory: string = '艺术效果';
  @State galleryKind: string = 'coloredPencil';
  @State galleryValues: Map<string, number> = new Map<string, number>();
  @State shapeKind: string = 'rect';
  @State shapeFillColor: string = '#e5484d';
  @State shapeFillOpacity: number = 100;
  @State shapeStrokeColor: string = '#ffffff';
  @State shapeStrokeWidth: number = 0;
  // 传统抠图（M7，基于 GIMP SIOX 简化版，纯离线）
  @State cutoutMode: boolean = false;
  @State cutoutTolerance: number = 32;
  @State cutoutFeather: number = 0;
  @State cutoutSeedX: number = 0;
  @State cutoutSeedY: number = 0;
  @State cutoutPreviewMap: image.PixelMap | undefined = undefined;
  private cutoutPreviewGeneration: number = 0;
  private cutoutPreviewTimer: number = 0;
  @State warpPreviewMap: image.PixelMap | undefined = undefined;
  private warpPreviewGeneration: number = 0;
  private warpPreviewTimer: number = 0;
  @State shapeRadius: number = 0;
  @State shapeLineWidth: number = 12;
  @State textContent: string = 'ArtPhoto';
  @State textSize: number = 48;
  @State textColor: string = '#ffffff';
  @State textFontFamily: string = 'Inter';
  @State textFontReady: boolean = false;
  @State textFontName: string = '';
  // 图层样式（FX）：数据直接由组件状态驱动，Builder 内一律读 this.fxInfo / this.fxKind，不靠参数刷新。
  @State fxInfo: LayerEffectsInfo = { enabled: true, items: [] };
  @State fxOpen: boolean = false;
  @State fxKind: string = 'dropShadow';
  private fxSliderDocId: number = 0;
  private fxSliderLayerId: number = 0;
  private fxSliderKind: string = '';
  private fxSliderIndex: number = -1;
  private fxSliderName: string = '';
  // 滑块草稿：拖动过程中只更新这些状态，End/Click 时才提交引擎。
  @State fxOpacity: number = 75;
  @State fxAngle: number = 120;
  @State fxDistance: number = 5;
  @State fxBlur: number = 5;
  @State fxSpread: number = 0;
  @State fxWidth: number = 3;
  @State fxPosition: string = 'outside';
  @State fxColor: string = '#111827';
  // 新增四组（内阴影 / 内发光 / 渐变叠加 / 斜面与浮雕）的草稿：全部为标量。
  // 读写一律走显式 if/else if 分支（fxSyncDraft / fxDraftValue / fxOnSlider / fxAssign），禁止动态索引赋值。
  @State fxGradStartColor: string = '#000000';
  @State fxGradEndColor: string = '#ffffff';
  @State fxGradStyle: string = 'linear';
  @State fxGradScale: number = 100;
  @State fxGradReverse: boolean = false;
  @State fxGradAlign: boolean = true;
  @State fxGradDither: boolean = false;
  @State fxGlowSource: string = 'edge';
  @State fxBevelStyle: string = 'innerBevel';
  @State fxBevelTechnique: string = 'smooth';
  @State fxBevelDepth: number = 100;
  @State fxBevelUp: boolean = true;
  @State fxBevelSoften: number = 0;
  @State fxBevelAltitude: number = 30;
  @State fxBevelHighlightColor: string = '#ffffff';
  @State fxBevelHighlightOpacity: number = 75;
  @State fxBevelShadowColor: string = '#000000';
  @State fxBevelShadowOpacity: number = 75;
  // 图层样式预设：保存/套用/删除组合样式（G7）。
  @State fxPresets: FxPreset[] = [];
  @State fxPresetOpen: boolean = false;
  @State fxPresetName: string = '';
  // 图层蒙版（C-MASK-UI@1 §B）：数据由 loadMask 回填，MaskCard 内一律直接读 this.*，不用形参传状态。
  @State maskInfo: LayerMaskInfo = { present: false, enabled: true, linked: true, density: 1, feather: 0 };
  @State maskOpen: boolean = true;
  @State maskDensity: number = 100;   // 0..100 草稿（提交时 /100）
  @State maskFeather: number = 0;     // 0..250 草稿（直接是像素）
  // 图层二次编辑（C-EDIT-UI@1 §A）：分组类型 '' | 'Type' | 'Shape'，由 loadEdit 从原生层读取后决定。
  // 这些状态只由 loadEdit / applyEdit 回填与分组内控件草稿写入；Builder 内一律直接读 this.*。
  @State editKind: string = '';
  @State editText: string = '';
  @State editSize: number = 48;
  @State editFontFamily: string = 'Inter';
  @State editColor: string = '#ffffff';
  @State editShapeKind: string = '';
  @State editFillColor: string = '#e5484d';
  @State editFillEditable: boolean = true;
  @State editStrokeColor: string = '#ffffff';
  @State editStrokeEditable: boolean = true;
  @State editStrokeWidth: number = 0;
  @State editPosX: number = 0;
  @State editPosY: number = 0;
  // 图层自由变换（C-XFORM-UI@1 §3.2）：折叠态 + 5 个滑块草稿（缩放按百分比显示，提交时 /100）。
  // 滑块 onChange 只写这些草稿，「应用」按钮统一提交一次（避免 5 个控件各触发一次 checkpoint）。
  @State trOpen: boolean = false;
  @State trScaleX: number = 100;
  @State trScaleY: number = 100;
  @State trAngle: number = 0;
  @State trDx: number = 0;
  @State trDy: number = 0;
  // 图层多选（S1）：multiSelectMode 是模式开关；multiSelected 保存被勾选的图层 id，
  // 保持点击顺序且去重（批量操作按该顺序执行，状态栏文案里的 N 也来自该列表）。
  @State multiSelectMode: boolean = false;
  @State multiSelected: number[] = [];
  // 画布分组（C-CANVAS-UI@1 §B）：折叠态、宽高草稿、9 宫格锚点（4 = 中心）。
  // 全部为 UI 私有状态：点击折叠行/宫格只改本地状态，不调用引擎、不 bump revision。
  @State canvasOpen: boolean = false;
  @State canvasW: string = '';
  @State canvasH: string = '';
  @State canvasAnchor: number = 4;
  // 视图辅助（V2）：网格/参考线全是叠加层，开关只改本地状态并重绘叠加层，零引擎调用；
  // guidesH/guidesV 是文档像素坐标，由 syncGuides / applyGuides 从 pc_guides_get 回填。
  @State viewOpen: boolean = true;
  @State showGrid: boolean = false;
  @State showGuides: boolean = true;
  @State showRulers: boolean = false;
  @State gridSize: number = 64;
  @State guidesH: number[] = [];
  @State guidesV: number[] = [];
  // 首选项（R2）：prefsOpen 只控制折叠；defaultZoom 是下次打开文档时的初始缩放模式
  // （'fit' 适应 / 'oneToOne' 1:1），改动只落盘、不立即改变当前视图。
  @State prefsOpen: boolean = false;
  @State defaultZoom: string = 'fit';
  // 新建文档草稿（file.new）：只存 UI 输入，点击「新建文档」才提交引擎。
  @State newDocW: string = '2400';
  @State newDocH: string = '1500';
  // 交互式裁剪手柄（C-CROPMODE-UI@1 §1）：cropMode 是裁剪态的唯一判定量；
  // 四个边界为文档坐标（浮点，x1/y1 独占语义，与 Document::crop_to 一致），
  // 必须是 @State：框尺寸标签与「应用」按钮启用态依赖它们重组。
  @State cropMode: boolean = false;
  // CMP-PERSPECTIVE@1：透视裁剪复用 cropMode 的生命周期，cropPerspective 区分矩形/四角模式。
  @State cropPerspective: boolean = false;
  @State cropCorners: number[] = [];
  @State cropWarp: boolean = false;
  @State warpPoints: number[] = [];
  @State warpStyle: string = 'custom';
  @State warpBend: number = 50;
  @State extBgMargin: number = 64;
  @State extBgSides: string = 'all';
  @State extBgMode: string = 'mirror';
  @State puppetMode: boolean = false;
  @State puppetPins: PuppetPinState[] = [];
  @State cropX0: number = 0;
  @State cropY0: number = 0;
  @State cropX1: number = 0;
  @State cropY1: number = 0;
  // 裁剪宽高比：0 = 自由；非 0 时拖拽按 宽/高 锁定（进入裁剪时重置为自由）。
  @State cropAspect: number = 0;
  // 画布变换手势（C-TRANSFORM-GESTURE@1 §1）：trMode 是变换态的唯一判定量；
  // 标签与入口按钮的启用态依赖它重组，其余拖拽态一律普通字段。
  @State trMode: boolean = false;
  // 历史记录面板（只读）：标签来自引擎侧 undo/redo 栈，最近一步在前。
  @State historyOpen: boolean = false;
  @State historyUndo: string[] = [];
  @State historyRedo: string[] = [];

  @State appVersion: string = '1.0.0';

  private brushSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private brushCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.brushSettings);
  private histSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private histCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.histSettings);
  private curveSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private curveCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.curveSettings);
  private histToken: number = 0;
  private histTimer: number = -1;
  private histDocId: number = 0;
  private histRevision: number = -1;
  private metaDocId: number = 0;
  private strokePoints: BrushPoint[] = [];
  private strokeStartMs: number = 0;
  private drawing: boolean = false;
  private previewDot: boolean = false;
  private lastScreenX: number = 0;
  private lastScreenY: number = 0;
  private selecting: boolean = false;
  private selectStartScreenX: number = 0;
  private selectStartScreenY: number = 0;
  private selectCurrentScreenX: number = 0;
  private selectCurrentScreenY: number = 0;
  private lassoPoints: number[][] = [];
  @State selectionBrushSize: number = 200;
  @State selectionBrushHardness: number = 100;
  @State selectionBrushOpacity: number = 100;
  private selectionPathDoc: number[][] = [];
  private selectionKey: string = '';
  private shaping: boolean = false;
  private shapeStartScreenX: number = 0;
  private shapeStartScreenY: number = 0;
  private shapeCurrentScreenX: number = 0;
  private shapeCurrentScreenY: number = 0;

  private renderTimer: number = -1;
  private renderToken: number = 0;
  private documentGeneration: number = 0;
  private documentClosed: boolean = false;
  private filterJobToken: number = 0;
  private filterProgressTimer: number = -1;
  // PAN-PREFETCH@1：手势中可见区越出当前 detail tile 时，提前以 0 延迟调度重渲染，
  // 避免「手势结束 + 140ms debounce + 异步 createPixelMap」期间露出空白底色（分块拖影）。
  // 该标志保证一次越界手势只提前调度一次，不违背 R7.3「每帧不触发引擎渲染」。
  private panTileMissScheduled: boolean = false;
  // 渲染调度与缓存度量：全部为普通字段（非 @State），避免计数变化触发 UI 重组。
  private docRevision: number = 0;
  private detailKey: string = '';
  private previewKey: string = '';
  private renderCalls: number = 0;
  private detailHits: number = 0;
  private previewCalls: number = 0;
  private previewHits: number = 0;
  private editCalls: number = 0;
  private gestureUpdates: number = 0;
  // 细节/预览像素缓存（独立所有权槽）。缓存的是“像素字节”而不是 PixelMap 对象（R8.1）：
  // image.createPixelMap(pixels, options) 与传入的 ArrayBuffer 是零拷贝共享关系，PixelMap 内部只记住裸指针；
  // 该 ArrayBuffer 由 napi_create_arraybuffer 分配、归 ArkTS 虚拟机 GC 管理（见 napi_init.cpp MakeArrayBuffer），
  // 一旦 ArkTS 侧不再引用它而被回收，已创建 PixelMap 的内容就会失效——实测表现为“缓存命中后整体变暗”。
  // 因此这里用普通字段长期强引用像素字节，命中时用同一份字节重建一张新的 PixelMap 再显示。
  // 内存代价：detail 最多 MAX_DETAIL_PIXELS * 4 B（8M 像素 ≈ 32MB），preview 最多约 16MB（2048² × 4 B）。
  private detailPixels: ArrayBuffer | undefined = undefined;
  private previewPixels: ArrayBuffer | undefined = undefined;
  // 当前显示 pixelMap 的像素源引用：保证“正在显示”的那张图背后的字节不被回收。
  // 它与上面两个缓存槽解耦，因此缓存失效（revision 变化）时可以先清缓存槽，
  // 仍能正确显示旧画面，直到新像素替换 pixelMap 为止。
  private displayPixels: ArrayBuffer | undefined = undefined;
  // 命中路径字节级自检开关：默认关闭。开启后命中时用 Engine.renderPixels 取一次真值做逐字节比对，
  // 用于区分“缓存内容错”与“绘制状态错”。该调用不参与 renderCalls 计数，也不创建 PixelMap。
  private debugCacheCheck: boolean = false;
  // 本次触摸手势是否起始于左上角悬浮缩放工具条。起始于工具条时整段手势不交给画布，
  // 否则画笔工具下点「适应」「1:1」会穿透画布落下一笔（文档 revision 随之 +1）。
  private gestureInToolbar: boolean = false;
  // 画布叠加层当前是否画有选区框。无选区时 redrawCanvas 直接返回，避免每次平移/缩放都做一次全屏 clearRect。
  private selectionFrameDrawn: boolean = false;
  // 选区/形状拖拽预览的上一帧脏矩形（屏幕 vp）：只清这一块，避免每次 Move 全屏 clearRect。
  private previewDirtyX: number = 0;
  private previewDirtyY: number = 0;
  private previewDirtyW: number = 0;
  private previewDirtyH: number = 0;
  private levelsEditDocId: number = 0;
  private levelsEditLayerId: number = 0;
  private curvesEditDocId: number = 0;
  private curvesEditLayerId: number = 0;
  // C-COMPARE-UI@1：原始合成快照（打开文档时的整画布 RGBA8）。快照与所有权模型同 detailPixels：
  // 字节由 originalPixels 长期强引用（PixelMap 零拷贝共享），PixelMap 对象按需创建、退出对比即释放。
  private originalPixels: ArrayBuffer | undefined = undefined;
  private originalW: number = 0;
  private originalH: number = 0;
  // 对比显示的临时像素槽（detail 模式裁剪输出）：PixelMap 显示期间必须持有，退出对比释放。
  private comparePixels: ArrayBuffer | undefined = undefined;
  private comparePixelMap: image.PixelMap | undefined = undefined;
  // 进入对比前的当前显示 PixelMap：退出时原样恢复，不释放（它仍是显示对象）。
  private savedPixelMap: image.PixelMap | undefined = undefined;
  // 进出竞态守卫：cmpEnter/cmpExit 各自 ++，createPixelMap 回调按序号丢弃过期提交。
  private compareSeq: number = 0;
  private compareTimer: number = -1;
  private thumbToken: number = 0;
  private thumbTimer: number = -1;
  private thumbQueueToken: number = 0;
  private thumbRequestTokens: Map<number, number> = new Map<number, number>();
  private layerThumbCache: Map<number, image.PixelMap> = new Map<number, image.PixelMap>();
  private thumbPending: Set<number> = new Set<number>();
  private pinchActive: boolean = false;
  private pinchStartZoom: number = 1;
  private pinchStartPanX: number = 0;
  private pinchStartPanY: number = 0;
  private pinchFocusX: number = 0;
  private pinchFocusY: number = 0;
  private panStartX: number = 0;
  private panStartY: number = 0;
  private textMultiTouch: boolean = false;
  private textTapX: number = 0;
  private textTapY: number = 0;
  // 移动工具（tool='move'）：全部为普通字段，拖动期间只写这些字段与 status，不触发任何渲染（R3.2 / R8.1）。
  private movingLayer: boolean = false;
  private moveStartDocX: number = 0;
  private moveStartDocY: number = 0;
  private moveStartScreenX: number = 0;
  private moveStartScreenY: number = 0;
  private moveCurrentScreenX: number = 0;
  private moveCurrentScreenY: number = 0;
  private moveDx: number = 0;
  private moveDy: number = 0;
  // 滑块"未改变"判定的基线值（从原生层读回的真实值，普通字段，不参与重组）：
  // 用于 R1.3 / §1.3 示例 1 —— 拖回原值松手时不写文档、并在状态栏提示"未改变"。
  private editSizeBase: number = 48;
  private editStrokeWidthBase: number = 0;
  // 交互式裁剪手柄的拖拽态与视图快照（C-CROPMODE-UI@1 §1）：全部为普通字段，严禁 @State，
  // 避免每帧拖拽触发 UI 重组；拖拽期间只写这些字段与 @State 框坐标。
  private cropDragging: boolean = false;
  private cropDragKind: string = '';
  private cropDragStartDocX: number = 0;
  private cropDragStartDocY: number = 0;
  private cropDragOriginX0: number = 0;
  private cropDragOriginY0: number = 0;
  private cropDragOriginX1: number = 0;
  private cropDragOriginY1: number = 0;
  private cropViewZoom: number = 1;
  private cropViewPanX: number = 0;
  private cropViewPanY: number = 0;
  private cropFrameCount: number = 0;
  private perspDragging: boolean = false;
  private perspCornerIndex: number = -1;
  private warpDragging: boolean = false;
  private warpIndex: number = -1;
  private cafPainting: boolean = false;
  private puppetDragging: number = -1;
  // 画布变换手势的拖拽态与预览值（C-TRANSFORM-GESTURE@1 §1）：拖拽态为普通字段，
  // trPreview* 为 @State（叠加层与实时标签需随拖拽每帧刷新），拖拽期间仍零引擎调用。
  // trPreview* 是相对图层当前状态的增量（与面板 5 个滑块同语义、同量纲：百分比 / 度 / 文档像素）。
  private trDragging: boolean = false;
  private trDragKind: string = '';
  private trStartDocX: number = 0;
  private trStartDocY: number = 0;
  private trOrigScaleX: number = 100;
  private trOrigScaleY: number = 100;
  private trOrigAngle: number = 0;
  private trOrigDx: number = 0;
  private trOrigDy: number = 0;
  @State private trPreviewScaleX: number = 100;
  @State private trPreviewScaleY: number = 100;
  @State private trPreviewAngle: number = 0;
  @State private trPreviewDx: number = 0;
  @State private trPreviewDy: number = 0;
  private trFrameCount: number = 0;

  // PERF 度量：固定 domain/tag，保证 `hdc shell hilog | findstr PERF` 可抓取（R11.4）。
  private perf(line: string): void {
    hilog.info(PERF_DOMAIN, PERF_TAG, '%{public}s', line);
  }

  // ===== 交互式裁剪手柄（C-CROPMODE-UI@1 §2，全部 private）=====
  // 红线：cropBeginDrag / cropUpdateDrag / cropEndDrag / drawCropOverlay 内零引擎调用、零 checkpoint（R2.4）；
  // 只有 cropApply 允许一次 documentCrop 写调用，只有 cropCancel 允许 refreshPreview/scheduleDetail（视图恢复）。

  // 启用条件：有文档且非忙（R1.2）。供 CanvasGroup 的「裁剪手柄」按钮使用。
  private cropEnabled(): boolean {
    return this.docId !== 0 && !this.busy;
  }

  // 进入裁剪模式（R1.1）：无文档/忙时直接 return（零副作用）。
  private cropEnter(): void {
    this.clearWarpPreview();
    const info = this.info;
    if (!this.cropEnabled() || info === undefined) {
      return;
    }
    // ① 记录视图快照：取消时逐字恢复（R6.3，浮点精确回写）。
    this.cropViewZoom = this.zoom;
    this.cropViewPanX = this.panX;
    this.cropViewPanY = this.panY;
    // ② 结束进行中的其它拖拽，避免叠加态（画笔/选区/形状/移动）。
    this.cancelStroke();
    this.cancelSelect();
    this.cancelShape();
    this.cancelMove();
    // ③ 框初始化为整幅画布（文档坐标；x1/y1 为独占语义）。
    this.cropX0 = 0;
    this.cropY0 = 0;
    this.cropX1 = info.width;
    this.cropY1 = info.height;
    this.cropDragging = false;
    this.cropDragKind = '';
    this.cropFrameCount = 0;
    // 宽高比每次进入裁剪都回到自由，避免上次比例悄悄改变拖拽行为。
    this.cropAspect = 0;
    // ④ 打开裁剪模式（唯一判定裁剪态的布尔量，不依赖 tool）。
    this.cropMode = true;
    this.cropPerspective = false;
    this.cropWarp = false;
    this.puppetMode = false;
    this.puppetDragging = -1;
    this.perspDragging = false;
    this.warpDragging = false;
    // ⑤ 状态栏提示。
    this.status = '裁剪：拖手柄调整，拖框内移动';
    // ⑥ 重绘叠加层。
    this.redrawCanvas();
  }

  // 退出并恢复视图（R1.4，用户点「取消」）：零引擎写调用。
  private cropCancel(): void {
    if (!this.cropMode) {
      return;
    }
    this.clearWarpPreview();
    // 恢复进入时的视图快照（R6.3，浮点精确回写，无容差累积）。
    this.zoom = this.cropViewZoom;
    this.panX = this.cropViewPanX;
    this.panY = this.cropViewPanY;
    this.cropMode = false;
    this.cropPerspective = false;
    this.cropWarp = false;
    this.puppetMode = false;
    this.puppetDragging = -1;
    this.perspDragging = false;
    this.warpDragging = false;
    this.cropDragging = false;
    this.cropDragKind = '';
    this.cropFrameCount = 0;
    // 退出后 redrawCanvas 走普通分支：必须先清掉叠加层，否则无选区时会早退、旧遮罩残留（R3.2）。
    this.clearBrushPreview();
    this.redrawCanvas();
    // 契约澄清 P1：恢复视图后按既有「适应」按钮同一路径刷新（只读渲染，不是引擎写接口）。
    // 目的：regionX/regionY 与 detail 像素仍停留在缩放/裁剪期间的状态，不刷新会显示过期画面。
    // 恢复状态栏（否则会停在「裁剪：拖手柄调整，拖框内移动」）。
    this.status = '已取消裁剪';
    // 刷新锚点日志：取消后若走「needsDetail 与 usingDetail 均为 false」的早退路径，
    // 不会产生 renderDetail/preview 行；靠这条 PERF 证明「取消确实触发过刷新路径」，便于验证取证。
    if (this.usingDetail) {
      this.perf('crop cancel refresh usingDetail=true');
      this.refreshPreview();
    } else {
      this.perf('crop cancel refresh usingDetail=false');
      this.scheduleDetail();
    }
  }

  // 退出但不恢复视图（R1.5：撤销/重做/重新打开文档）：保持操作后的 zoom/pan。
  private cropDiscard(): void {
    if (!this.cropMode) {
      return;
    }
    this.clearWarpPreview();
    this.cropMode = false;
    this.cropPerspective = false;
    this.cropWarp = false;
    this.puppetMode = false;
    this.puppetDragging = -1;
    this.perspDragging = false;
    this.warpDragging = false;
    this.cropDragging = false;
    this.cropDragKind = '';
    this.cropFrameCount = 0;
    // 同 cropCancel：走普通分支前先清叠加层，避免无选区时早退导致残留。
    this.clearBrushPreview();
    this.redrawCanvas();
  }

  // 应用（R4.1）：一次 checkpoint + 8 步刷新顺序。
  private async cropApply(): Promise<void> {
    if (this.docId === 0 || this.busy || !this.cropMode) {
      return;
    }
    if (this.cropPerspective) {
      await this.perspApply();
      return;
    }
    if (this.cropWarp) {
      await this.warpApply();
      return;
    }
    if (this.puppetMode) {
      await this.puppetApply();
      return;
    }
    // R4.5：框等于整幅画布 → 零引擎调用直接退出。
    if (this.cropIsFullCanvas()) {
      this.cropCancel();
      this.status = '框未变化 · 已退出裁剪';
      return;
    }
    // 取整：doc 层 x1/y1 独占；四舍五入后必须仍满足 x0<x1、y0<y1。
    const x0 = Math.round(this.cropX0);
    const y0 = Math.round(this.cropY0);
    const x1 = Math.round(this.cropX1);
    const y1 = Math.round(this.cropY1);
    if (x1 - x0 < 1 || y1 - y0 < 1) {
      this.status = '裁剪框太小，请拖大手柄';
      return; // 零引擎调用（R4.1 前置条件）
    }
    const before = this.info;
    this.busy = true;
    try {
      // 1. 调引擎：一次 checkpoint（既有 pc_document_crop 保证，本轮零改动）。
      const next = Engine.documentCrop(this.docId, x0, y0, x1, y1);
      // 2. changed 由 UI 比较宽高判定（与 canvasCropToSelection 一致）。
      const changed = before === undefined || next.width !== before.width || next.height !== before.height;
      // 3. 先退出裁剪模式并清叠加层：必须在 afterEdit 之前，否则刷新画面期间仍残留旧框
      //    （这是与 canvasCropToSelection 的唯一顺序差异）。
      this.cropMode = false;
      this.cropDragging = false;
      this.cropDragKind = '';
      this.cropFrameCount = 0;
      // 4. changed 时重置视图 + 显式清缩略图（缩略图缓存键不含 revision）。
      if (changed) {
        this.resetView();
        this.clearAllLayerThumbs();
      }
      // 5. 复用 afterEdit：比较 revision、拉 info、清 detailKey/detailPixels、重排图层、调度渲染。
      await this.afterEdit();
      // 6. 选区已被引擎裁到新画布：同步叠加层。
      this.syncSelection();
      // 7. 回填画布分组草稿。
      this.syncCanvasDraft();
      // 8. 状态栏。
      this.status = changed
        ? ('已裁剪 · ' + next.width + ' × ' + next.height)
        : '无需调整 · 尺寸未变化';
    } catch (err) {
      // R4.3：失败保持裁剪模式与框，只写状态栏（不 resetView、不清缓存、不改 docRevision）。
      this.status = '裁剪失败：' + this.messageOf(err as Object);
      this.cropMode = true;
    } finally {
      this.busy = false;
      // 退出路径必须先清叠加层（理由同 cropCancel）；失败时 cropMode=true 会重绘遮罩。
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  // 手柄命中（A5 优先级）：4 角 > 4 边中点 > 框内移动 > 框外空串。
  // 输入为 Stack 本地屏幕坐标（vp）；手柄中心统一取自 cropHandleCenters（与绘制同源，含内移），
  // 框内/框外判定仍用真实框边界（不含内移）。
  private cropHandleAt(screenX: number, screenY: number): string {
    const c = this.cropHandleCenters();
    const r = this.cropScreenRect();
    const half = this.cropTinyMode() ? Math.max(3, Math.min(CROP_HANDLE_HIT_VP / 2, Math.min(r[2], r[3]) / 8)) : CROP_HANDLE_HIT_VP / 2;
    const left = r[0];
    const top = r[1];
    const right = r[0] + r[2];
    const bottom = r[1] + r[3];
    // 1. 4 个角（先判，命中区重叠时角优先于边）。
    if (Math.abs(screenX - c[0]) <= half && Math.abs(screenY - c[1]) <= half) {
      return 'nw';
    }
    if (Math.abs(screenX - c[4]) <= half && Math.abs(screenY - c[5]) <= half) {
      return 'ne';
    }
    if (Math.abs(screenX - c[8]) <= half && Math.abs(screenY - c[9]) <= half) {
      return 'se';
    }
    if (Math.abs(screenX - c[12]) <= half && Math.abs(screenY - c[13]) <= half) {
      return 'sw';
    }
    // 2. 4 个边中点（tiny 框只保留角手柄，避免与角/中心重叠）。
    if (!this.cropTinyMode()) {
      if (Math.abs(screenX - c[2]) <= half && Math.abs(screenY - c[3]) <= half) {
        return 'n';
      }
      if (Math.abs(screenX - c[6]) <= half && Math.abs(screenY - c[7]) <= half) {
        return 'e';
      }
      if (Math.abs(screenX - c[10]) <= half && Math.abs(screenY - c[11]) <= half) {
        return 's';
      }
      if (Math.abs(screenX - c[14]) <= half && Math.abs(screenY - c[15]) <= half) {
        return 'w';
      }
    }
    // 3. 框内 → 整体移动；4. 框外 → 空串（onTouch 仍会消费该次触摸，R2.5）。
    // 内移后紧贴真实边界的最外侧窄带（0 ~ inset - 命中半宽 = 12vp）不再命中任何手柄，
    // 属预期：该带是系统侧滑返回手势区，用户拖手柄应落在中心（边界 + 24vp）附近。
    if (screenX > left && screenX < right && screenY > top && screenY < bottom) {
      return 'move';
    }
    return '';
  }

  // 开始拖拽（R2.1/R2.3）：kind 为空时不开始（cropDragging 保持 false）。
  private cropBeginDrag(screenX: number, screenY: number): void {
    if (!this.cropMode || this.info === undefined) {
      return;
    }
    // 幂等：上一次拖拽若丢了 Up，先复位再重新开始（R5.5）。
    if (this.cropDragging) {
      this.cropEndDrag();
    }
    const kind = this.cropHandleAt(screenX, screenY);
    this.cropDragKind = kind;
    this.cropFrameCount = 0;
    if (kind === '') {
      this.cropDragging = false;
      return;
    }
    this.cropDragging = true;
    // 起点与框原点快照：全部为文档坐标（screenToDocX/Y 内部已减 regionX/regionY）。
    this.cropDragStartDocX = this.screenToDocX(screenX);
    this.cropDragStartDocY = this.screenToDocY(screenY);
    this.cropDragOriginX0 = this.cropX0;
    this.cropDragOriginY0 = this.cropY0;
    this.cropDragOriginX1 = this.cropX1;
    this.cropDragOriginY1 = this.cropY1;
  }

  // 更新拖拽（R2.2/R2.4）：按 cropDragKind 重算框并 clamp，然后重绘叠加层；零引擎调用。
  private cropUpdateDrag(screenX: number, screenY: number): void {
    if (!this.cropMode || !this.cropDragging || this.cropDragKind === '' || this.info === undefined) {
      return;
    }
    const startedAt = Date.now();
    // dx/dy 为文档坐标增量：必须复用既有 screenToDocX/Y（内部折入 pan/zoom 与 regionX/regionY）。
    const dx = this.screenToDocX(screenX) - this.cropDragStartDocX;
    const dy = this.screenToDocY(screenY) - this.cropDragStartDocY;
    // 每帧都从拖拽起点快照重算，避免增量累积误差。
    this.cropX0 = this.cropDragOriginX0;
    this.cropY0 = this.cropDragOriginY0;
    this.cropX1 = this.cropDragOriginX1;
    this.cropY1 = this.cropDragOriginY1;
    // 边/角映射（契约第 2 段映射表逐行对应）：只改被拖动的那条边，对边保持快照值。
    const kind = this.cropDragKind;
    if (kind === 'nw') {
      this.cropX0 = this.cropDragOriginX0 + dx;
      this.cropY0 = this.cropDragOriginY0 + dy;
    } else if (kind === 'n') {
      this.cropY0 = this.cropDragOriginY0 + dy;
    } else if (kind === 'ne') {
      this.cropX1 = this.cropDragOriginX1 + dx;
      this.cropY0 = this.cropDragOriginY0 + dy;
    } else if (kind === 'e') {
      this.cropX1 = this.cropDragOriginX1 + dx;
    } else if (kind === 'se') {
      this.cropX1 = this.cropDragOriginX1 + dx;
      this.cropY1 = this.cropDragOriginY1 + dy;
    } else if (kind === 's') {
      this.cropY1 = this.cropDragOriginY1 + dy;
    } else if (kind === 'sw') {
      this.cropX0 = this.cropDragOriginX0 + dx;
      this.cropY1 = this.cropDragOriginY1 + dy;
    } else if (kind === 'w') {
      this.cropX0 = this.cropDragOriginX0 + dx;
    } else if (kind === 'move') {
      this.cropX0 = this.cropDragOriginX0 + dx;
      this.cropY0 = this.cropDragOriginY0 + dy;
      this.cropX1 = this.cropDragOriginX1 + dx;
      this.cropY1 = this.cropDragOriginY1 + dy;
    }
    if (this.cropAspect > 0) {
      // 比例锁定：角/边拖拽由比例约束独立处理边界与最小尺寸。
      this.cropClampAspect(kind);
    } else {
      this.cropClampRect();
    }
    // 拖拽期间只重绘叠加层：不调用任何引擎/渲染/缓存接口，不产生检查点（R2.4）。
    this.redrawCanvas();
    this.cropFrameCount++;
    this.perf('cropDrag n=' + this.cropFrameCount + ' ms=' + (Date.now() - startedAt));
  }

  // 结束拖拽（R2）：只复位拖拽态；不写文档、不产生检查点。
  private cropEndDrag(): void {
    if (!this.cropDragging && this.cropDragKind === '') {
      return;
    }
    this.cropDragging = false;
    this.cropDragKind = '';
    this.cropFrameCount = 0;
    this.redrawCanvas();
  }

  // 幂等兜底复位（R5.5）：仅当 cropDragging === true 时执行 cropEndDrag 语义。
  private cropDragFallbackEnd(): void {
    if (!this.cropDragging) {
      return;
    }
    this.cropEndDrag();
  }

  // 夹取与规范化（R2.2）：不翻转、不越界、不小于 max(1, CROP_MIN_VP/displayScale())，
  // 且只向内侧推被拖动的那条边（不移动对边，否则用户会看到"另一条边也在动"）。
  private cropClampRect(): void {
    const info = this.info;
    if (info === undefined) {
      return;
    }
    const scale = this.displayScale();
    if (scale <= 0) {
      return;
    }
    if (info.width <= 0 || info.height <= 0) {
      return;
    }
    // 最小框：屏幕 32vp 对应的文档像素数，但不少于 1 像素（A5）。
    const minX = Math.min(Math.max(1, CROP_MIN_VP / scale), info.width);
    const minY = Math.min(Math.max(1, CROP_MIN_VP / scale), info.height);
    const kind = this.cropDragKind;
    if (kind === 'move') {
      // 整体平移：宽高保持不变，越界时贴边停止（R2.3）。
      const w = Math.max(0, this.cropX1 - this.cropX0);
      const h = Math.max(0, this.cropY1 - this.cropY0);
      const nx0 = Math.max(0, Math.min(info.width - w, this.cropX0));
      const ny0 = Math.max(0, Math.min(info.height - h, this.cropY0));
      this.cropX0 = nx0;
      this.cropY0 = ny0;
      this.cropX1 = nx0 + w;
      this.cropY1 = ny0 + h;
      return;
    }
    // 手柄拖拽：对角线/边只推被拖动的边，用"对边 ± 最小尺寸"夹住，永不翻转。
    let x0 = this.cropX0;
    let x1 = this.cropX1;
    let y0 = this.cropY0;
    let y1 = this.cropY1;
    const movesX0 = kind === 'nw' || kind === 'w' || kind === 'sw';
    const movesX1 = kind === 'ne' || kind === 'e' || kind === 'se';
    const movesY0 = kind === 'nw' || kind === 'n' || kind === 'ne';
    const movesY1 = kind === 'sw' || kind === 's' || kind === 'se';
    if (movesX0) {
      x0 = Math.max(0, Math.min(x1 - minX, x0));
    } else if (movesX1) {
      x1 = Math.min(info.width, Math.max(x0 + minX, x1));
    } else {
      x0 = Math.max(0, Math.min(info.width, x0));
      x1 = Math.max(0, Math.min(info.width, x1));
    }
    if (movesY0) {
      y0 = Math.max(0, Math.min(y1 - minY, y0));
    } else if (movesY1) {
      y1 = Math.min(info.height, Math.max(y0 + minY, y1));
    } else {
      y0 = Math.max(0, Math.min(info.height, y0));
      y1 = Math.max(0, Math.min(info.height, y1));
    }
    // kind === ''（未拖拽）等防御路径：只保证不翻转，不足 1 像素时兜底并贴边。
    if (x1 - x0 < 1) {
      x1 = Math.min(info.width, x0 + 1);
      if (x1 - x0 < 1) {
        x0 = Math.max(0, x1 - 1);
      }
    }
    if (y1 - y0 < 1) {
      y1 = Math.min(info.height, y0 + 1);
      if (y1 - y0 < 1) {
        y0 = Math.max(0, y1 - 1);
      }
    }
    this.cropX0 = x0;
    this.cropY0 = y0;
    this.cropX1 = x1;
    this.cropY1 = y1;
  }

  // 比例锁定（对标 GIMP / ImageToolbox 的宽高比裁剪）：角拖拽锚定对角、边拖拽锚定对边，
  // 由本方法独立处理最小尺寸与画布边界（不依赖只推边的 cropClampRect，否则比例会被二次 clamp 破坏）。
  private cropClampAspect(kind: string): void {
    const info = this.info;
    if (info === undefined || this.cropAspect <= 0) {
      return;
    }
    const ratio = this.cropAspect;
    const scale = this.displayScale();
    if (scale <= 0 || info.width <= 0 || info.height <= 0) {
      return;
    }
    const minW = Math.min(Math.max(1, CROP_MIN_VP / scale), info.width);
    const minH = Math.min(Math.max(1, CROP_MIN_VP / scale), info.height);
    const w = Math.max(1, this.cropX1 - this.cropX0);
    const h = Math.max(1, this.cropY1 - this.cropY0);
    let tw = w;
    let th = h;
    if (kind === 'n' || kind === 's') {
      // 上下边：高度为主轴，宽度按比例。
      th = h;
      tw = h * ratio;
    } else if (kind === 'e' || kind === 'w') {
      // 左右边：宽度为主轴，高度按比例。
      tw = w;
      th = w / ratio;
    } else if (kind === 'nw' || kind === 'ne' || kind === 'se' || kind === 'sw') {
      // 角：由拖拽起点快照判断用户主要在拖哪个方向，保证跟手。
      const ow = Math.max(1, this.cropDragOriginX1 - this.cropDragOriginX0);
      const oh = Math.max(1, this.cropDragOriginY1 - this.cropDragOriginY0);
      const dw = Math.abs(w - ow);
      const dh = Math.abs(h - oh);
      if (dw >= dh * ratio) {
        tw = w;
        th = w / ratio;
      } else {
        th = h;
        tw = h * ratio;
      }
    } else if (kind === 'move') {
      // 平移不改宽高；进入比例时已校正，这里只兜底。
      if (w / h > ratio) {
        tw = h * ratio;
      } else {
        th = w / ratio;
      }
    } else {
      // 切换比例：内接于当前框，只缩不放，避免框突然跳大。
      if (w / h > ratio) {
        tw = h * ratio;
        th = h;
      } else {
        tw = w;
        th = w / ratio;
      }
    }
    // 最小尺寸（保持比例）与画布内接（保持比例）。
    if (tw < minW) {
      tw = minW;
      th = tw / ratio;
    }
    if (th < minH) {
      th = minH;
      tw = th * ratio;
    }
    const fit = Math.min(1, info.width / Math.max(tw, 1e-6), info.height / Math.max(th, 1e-6));
    tw *= fit;
    th *= fit;
    if (tw < 1 || th < 1) {
      return;
    }
    let x0 = this.cropX0;
    let y0 = this.cropY0;
    let x1 = this.cropX1;
    let y1 = this.cropY1;
    if (kind === 'nw') {
      x1 = this.cropX1;
      y1 = this.cropY1;
      x0 = x1 - tw;
      y0 = y1 - th;
    } else if (kind === 'ne') {
      x0 = this.cropX0;
      y1 = this.cropY1;
      x1 = x0 + tw;
      y0 = y1 - th;
    } else if (kind === 'se') {
      x0 = this.cropX0;
      y0 = this.cropY0;
      x1 = x0 + tw;
      y1 = y0 + th;
    } else if (kind === 'sw') {
      x1 = this.cropX1;
      y0 = this.cropY0;
      x0 = x1 - tw;
      y1 = y0 + th;
    } else if (kind === 'n') {
      y1 = this.cropY1;
      y0 = y1 - th;
      const cx = (this.cropX0 + this.cropX1) / 2;
      x0 = cx - tw / 2;
      x1 = cx + tw / 2;
    } else if (kind === 's') {
      y0 = this.cropY0;
      y1 = y0 + th;
      const cx = (this.cropX0 + this.cropX1) / 2;
      x0 = cx - tw / 2;
      x1 = cx + tw / 2;
    } else if (kind === 'e') {
      x0 = this.cropX0;
      x1 = x0 + tw;
      const cy = (this.cropY0 + this.cropY1) / 2;
      y0 = cy - th / 2;
      y1 = cy + th / 2;
    } else if (kind === 'w') {
      x1 = this.cropX1;
      x0 = x1 - tw;
      const cy = (this.cropY0 + this.cropY1) / 2;
      y0 = cy - th / 2;
      y1 = cy + th / 2;
    } else {
      const cx = (this.cropX0 + this.cropX1) / 2;
      const cy = (this.cropY0 + this.cropY1) / 2;
      x0 = cx - tw / 2;
      y0 = cy - th / 2;
      x1 = cx + tw / 2;
      y1 = cy + th / 2;
    }
    // 平移入画布（只移动不缩放，比例与尺寸保持不变）。
    const dx = x0 < 0 ? -x0 : (x1 > info.width ? info.width - x1 : 0);
    const dy = y0 < 0 ? -y0 : (y1 > info.height ? info.height - y1 : 0);
    this.cropX0 = x0 + dx;
    this.cropX1 = x1 + dx;
    this.cropY0 = y0 + dy;
    this.cropY1 = y1 + dy;
  }

  private setCropAspect(ratio: number): void {
    this.cropAspect = ratio;
    if (ratio > 0 && this.cropMode) {
      this.cropClampAspect('');
      this.redrawCanvas();
    }
    this.status = ratio > 0 ? ('裁剪比例：' + this.cropAspectLabel(ratio)) : '裁剪比例：自由';
  }

  private cropAspectLabel(ratio: number): string {
    for (let i = 0; i < CROP_ASPECT_VALUES.length; i++) {
      if (CROP_ASPECT_VALUES[i] === ratio) {
        return CROP_ASPECT_LABELS[i];
      }
    }
    return '自由';
  }

  // 屏幕投影：返回 [left, top, w, h]（vp），供命中判定、绘制与标签定位共用。
  private cropScreenRect(): number[] {
    const scale = this.displayScale();
    if (scale <= 0) {
      return [0, 0, 0, 0];
    }
    // 易错点：displayLeft()/displayTop() 内部已含 regionX/regionY * scale，
    // 因此文档→屏幕换算必须减 regionX/regionY（与 drawSelectionFrame 完全一致）；
    // usingDetail 时公式不变，不得特判。
    const left = this.displayLeft() + (this.cropX0 - this.regionX) * scale;
    const top = this.displayTop() + (this.cropY0 - this.regionY) * scale;
    return [left, top, (this.cropX1 - this.cropX0) * scale, (this.cropY1 - this.cropY0) * scale];
  }

  // 8 个手柄中心（屏幕 vp，含内移）：drawCropOverlay 与 cropHandleAt 共用本函数，
  // 保证"看到的手柄"与"能点的手柄"是同一套坐标，杜绝两份实现漂移（P2 修复）。
  // 返回顺序固定：nw, n, ne, e, se, s, sw, w（每项 x,y 连续存放）。
  // 角手柄 X/Y 两个方向都内移；边手柄只在法向（上/下/左/右）内移。
  // 框屏幕宽/高不足 2×内移量（<48vp）时进入 tiny 模式：角手柄 1/4 内缩，
// 边手柄隐藏且不可命中，避免 8 个手柄中心交叉重叠。
  private cropTinyMode(): boolean {
    const r = this.cropScreenRect();
    return r[2] < 2 * CROP_HANDLE_INSET_VP || r[3] < 2 * CROP_HANDLE_INSET_VP;
  }

  private cropHandleCenters(): number[] {
    const r = this.cropScreenRect();
    const insetX = Math.min(CROP_HANDLE_INSET_VP, Math.max(0, r[2]) / 4);
    const insetY = Math.min(CROP_HANDLE_INSET_VP, Math.max(0, r[3]) / 4);
    const left = r[0] + insetX;
    const right = r[0] + r[2] - insetX;
    const top = r[1] + insetY;
    const bottom = r[1] + r[3] - insetY;
    const cx = r[0] + r[2] / 2;
    const cy = r[1] + r[3] / 2;
    return [left, top, cx, top, right, top, right, cy, right, bottom, cx, bottom, left, bottom, left, cy];
  }

  // 叠加层绘制（R3.1）：调用方负责先 clearBrushPreview()，本方法只画不清理。
  private drawCropOverlay(): void {
    const r = this.cropScreenRect();
    const l = r[0];
    const t = r[1];
    const w = r[2];
    const h = r[3];
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx = this.brushCtx;
    const vw = this.viewportW;
    const vh = this.viewportH;
    ctx.save();
    // 4 块框外遮罩（宽或高 <= 0 的块跳过）。
    ctx.fillStyle = CROP_MASK_COLOR;
    if (vw > 0 && t > 0) {
      ctx.fillRect(0, 0, vw, t);
    }
    if (vw > 0 && vh - (t + h) > 0) {
      ctx.fillRect(0, t + h, vw, vh - (t + h));
    }
    if (l > 0 && h > 0) {
      ctx.fillRect(0, t, l, h);
    }
    if (vw - (l + w) > 0 && h > 0) {
      ctx.fillRect(l + w, t, vw - (l + w), h);
    }
    // 框内轻微提亮。
    ctx.fillStyle = 'rgba(255,255,255,0.06)';
    ctx.fillRect(l, t, w, h);
    // 实线框 + 内侧虚线。
    ctx.strokeStyle = CROP_ACCENT;
    ctx.lineWidth = 1.5;
    ctx.setLineDash([]);
    ctx.strokeRect(l, t, w, h);
    ctx.strokeStyle = 'rgba(255,255,255,0.55)';
    ctx.lineWidth = 1;
    ctx.setLineDash([5, 4]);
    ctx.strokeRect(l + 0.5, t + 0.5, Math.max(0, w - 1), Math.max(0, h - 1));
    ctx.setLineDash([]);
    // 8 个白色方块手柄（深色描边）：角 4 + 边中点 4。
    // 中心坐标统一取自 cropHandleCenters（与命中判定同源，含边界内移），手柄尺寸/颜色/形状不变。
    const c = this.cropHandleCenters();

    const tiny = this.cropTinyMode();
    const handle = tiny ? Math.max(4, Math.min(CROP_HANDLE_VP, Math.min(r[2], r[3]) / 3)) : CROP_HANDLE_VP;
    const half = handle / 2;
    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#0b1220';
    ctx.lineWidth = 1;
    for (let i = 0; i < 8; i++) {
      if (tiny && i % 2 === 1) {
        continue;
      }
      const hx = c[i * 2];
      const hy = c[i * 2 + 1];
      ctx.fillRect(hx - half, hy - half, handle, handle);
      ctx.strokeRect(hx - half, hy - half, handle, handle);
    }
    ctx.restore();
  }

  // 尺寸文案（R3.3）：整数文档像素。
  private cropSizeLabel(): string {
    return Math.round(this.cropX1 - this.cropX0) + ' × ' + Math.round(this.cropY1 - this.cropY0);
  }

  // ---- 透视裁剪（CMP-PERSPECTIVE@1）：四角拖拽，复用 cropMode 生命周期 ----

  private perspEnter(): void {
    this.clearWarpPreview();
    const info = this.info;
    if (!this.cropEnabled() || info === undefined) {
      return;
    }
    this.cropViewZoom = this.zoom;
    this.cropViewPanX = this.panX;
    this.cropViewPanY = this.panY;
    this.cancelStroke();
    this.cancelSelect();
    this.cancelShape();
    this.cancelMove();
    const inset: number = Math.max(8, Math.round(Math.min(info.width, info.height) * 0.08));
    this.cropCorners = [
      inset, inset,
      info.width - inset, inset,
      info.width - inset, info.height - inset,
      inset, info.height - inset
    ];
    this.cropDragging = false;
    this.perspDragging = false;
    this.puppetMode = false;
    this.puppetDragging = -1;
    this.cropPerspective = true;
    this.cropMode = true;
    this.status = '透视裁剪：拖四角对齐文档边界';
    this.redrawCanvas();
  }

  private perspScreenPoints(): number[] {
    const scale: number = this.displayScale();
    const out: number[] = [];
    for (let i = 0; i < 4; i++) {
      out.push(
        this.displayLeft() + (this.cropCorners[i * 2] - this.regionX) * scale,
        this.displayTop() + (this.cropCorners[i * 2 + 1] - this.regionY) * scale
      );
    }
    return out;
  }

  private perspBeginDrag(screenX: number, screenY: number): void {
    const pts = this.perspScreenPoints();
    let best: number = -1;
    let bestDist: number = Number.MAX_VALUE;
    for (let i = 0; i < 4; i++) {
      const d: number = Math.sqrt((pts[i * 2] - screenX) * (pts[i * 2] - screenX) + (pts[i * 2 + 1] - screenY) * (pts[i * 2 + 1] - screenY));
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    this.perspDragging = best >= 0 && bestDist <= CROP_HANDLE_HIT_VP / 2;
    this.perspCornerIndex = this.perspDragging ? best : -1;
  }

  private perspUpdateDrag(screenX: number, screenY: number): void {
    if (!this.perspDragging || this.perspCornerIndex < 0 || this.info === undefined) {
      return;
    }
    const scale: number = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const info = this.info;
    const docX: number = (screenX - this.displayLeft()) / scale + this.regionX;
    const docY: number = (screenY - this.displayTop()) / scale + this.regionY;
    const next: number[] = this.cropCorners.slice();
    next[this.perspCornerIndex * 2] = Math.max(0, Math.min(info.width, docX));
    next[this.perspCornerIndex * 2 + 1] = Math.max(0, Math.min(info.height, docY));
    this.cropCorners = next;
    this.redrawCanvas();
  }

  private perspEndDrag(): void {
    this.perspDragging = false;
    this.perspCornerIndex = -1;
  }

  private perspSizeLabel(): string {
    if (this.cropCorners.length !== 8) {
      return '透视：四角未就绪';
    }
    const size = perspectiveQuadSize(this.cropCorners);
    return '透视 ' + size[0] + ' × ' + size[1] + (perspectiveQuadValid(this.cropCorners) ? '' : ' · 四边形无效');
  }

  private drawPerspOverlay(): void {
    if (this.cropCorners.length !== 8) {
      return;
    }
    const pts = this.perspScreenPoints();
    const ctx = this.brushCtx;
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(pts[0], pts[1]);
    ctx.lineTo(pts[2], pts[3]);
    ctx.lineTo(pts[4], pts[5]);
    ctx.lineTo(pts[6], pts[7]);
    ctx.closePath();
    ctx.fillStyle = 'rgba(74,163,255,0.10)';
    ctx.fill();
    ctx.strokeStyle = CROP_ACCENT;
    ctx.lineWidth = 2;
    ctx.stroke();
    // 三分之一辅助线：便于把四角对齐文档/纸张边缘。
    ctx.strokeStyle = 'rgba(255,255,255,0.35)';
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 4]);
    for (let i = 1; i < 3; i++) {
      const u: number = i / 3;
      ctx.beginPath();
      ctx.moveTo(pts[0] + (pts[6] - pts[0]) * u, pts[1] + (pts[7] - pts[1]) * u);
      ctx.lineTo(pts[2] + (pts[4] - pts[2]) * u, pts[3] + (pts[5] - pts[3]) * u);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(pts[0] + (pts[2] - pts[0]) * u, pts[1] + (pts[3] - pts[1]) * u);
      ctx.lineTo(pts[6] + (pts[4] - pts[6]) * u, pts[7] + (pts[5] - pts[7]) * u);
      ctx.stroke();
    }
    ctx.setLineDash([]);
    const half: number = CROP_HANDLE_VP / 2;
    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#0b1220';
    ctx.lineWidth = 1;
    for (let i = 0; i < 4; i++) {
      ctx.fillRect(pts[i * 2] - half, pts[i * 2 + 1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
      ctx.strokeRect(pts[i * 2] - half, pts[i * 2 + 1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
    }
    ctx.restore();
  }

  private async perspApply(): Promise<void> {
    if (!this.cropPerspective || this.docId === 0 || this.busy || this.cropCorners.length !== 8) {
      return;
    }
    if (!perspectiveQuadValid(this.cropCorners)) {
      this.status = '透视裁剪：四角需构成凸四边形';
      return;
    }
    const size = perspectiveQuadSize(this.cropCorners);
    const params: string = JSON.stringify({
      corners: [
        [this.cropCorners[0], this.cropCorners[1]],
        [this.cropCorners[2], this.cropCorners[3]],
        [this.cropCorners[4], this.cropCorners[5]],
        [this.cropCorners[6], this.cropCorners[7]]
      ],
      width: size[0],
      height: size[1]
    });
    const before = this.info;
    this.busy = true;
    this.status = '正在透视裁剪…';
    try {
      const next = await Engine.documentPerspectiveCrop(this.docId, params);
      const changed: boolean = before === undefined || next.width !== before.width || next.height !== before.height;
      this.cropMode = false;
      this.cropPerspective = false;
      this.perspEndDrag();
      this.cropFrameCount = 0;
      if (changed) {
        this.resetView();
        this.clearAllLayerThumbs();
      }
      await this.afterEdit();
      this.syncSelection();
      this.syncCanvasDraft();
      this.status = '已透视裁剪 · ' + next.width + ' × ' + next.height;
    } catch (err) {
      this.status = '透视裁剪失败：' + this.messageOf(err as Object);
      this.cropMode = true;
    } finally {
      this.busy = false;
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  /** 扩展背景（CMP-EXTEND-BG@1）：按留白扩画布并在底层生成边缘像素层，可撤销。 */
  private async extendBackground(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    const m = extendBackgroundMargins(this.extBgMargin, this.extBgSides);
    if (m.left + m.top + m.right + m.bottom <= 0) {
      this.status = '扩展背景：请调大留白宽度';
      return;
    }
    const params: string = JSON.stringify({
      left: m.left,
      top: m.top,
      right: m.right,
      bottom: m.bottom,
      mode: this.extBgMode
    });
    const before = this.info;
    this.busy = true;
    this.status = '正在扩展背景…';
    try {
      const next = await Engine.documentExtendBackground(this.docId, params);
      const changed: boolean = before === undefined || next.width !== before.width || next.height !== before.height;
      if (changed) {
        this.resetView();
        this.clearAllLayerThumbs();
      }
      await this.afterEdit();
      this.syncSelection();
      this.syncCanvasDraft();
      this.status = '已扩展背景 · ' + next.width + ' × ' + next.height;
    } catch (err) {
      this.status = '扩展背景失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  // ---- 网格变形（CMP-WARP@1）：4×4 锚点，复用 cropMode 生命周期 ----

  private warpEnter(): void {
    this.clearWarpPreview();
    const info = this.info;
    if (!this.cropEnabled() || info === undefined || !this.canFilter()) {
      this.status = '网格变形：请先在图层列表选中像素图层';
      return;
    }
    this.cropViewZoom = this.zoom;
    this.cropViewPanX = this.panX;
    this.cropViewPanY = this.panY;
    this.cancelStroke();
    this.cancelSelect();
    this.cancelShape();
    this.cancelMove();
    const points: number[] = [];
    for (let j = 0; j <= 3; j++) {
      for (let i = 0; i <= 3; i++) {
        points.push(info.width * i / 3, info.height * j / 3);
      }
    }
    this.warpPoints = points;
    this.cropDragging = false;
    this.perspDragging = false;
    this.warpDragging = false;
    this.cropPerspective = false;
    this.puppetMode = false;
    this.puppetDragging = -1;
    this.cropWarp = true;
    this.cropMode = true;
    this.status = '网格变形：拖锚点弯曲图层';
    this.redrawCanvas();
  }

  private warpScreenPoints(): number[] {
    const scale: number = this.displayScale();
    const out: number[] = [];
    for (let i = 0; i < this.warpPoints.length / 2; i++) {
      out.push(
        this.displayLeft() + (this.warpPoints[i * 2] - this.regionX) * scale,
        this.displayTop() + (this.warpPoints[i * 2 + 1] - this.regionY) * scale
      );
    }
    return out;
  }

  private warpBeginDrag(screenX: number, screenY: number): void {
    if (this.warpStyle !== 'custom') {
      this.status = '预设模式：选「自定义」后可拖锚点';
      return;
    }
    const pts = this.warpScreenPoints();
    let best: number = -1;
    let bestDist: number = Number.MAX_VALUE;
    for (let i = 0; i < pts.length / 2; i++) {
      const d: number = Math.sqrt((pts[i * 2] - screenX) * (pts[i * 2] - screenX) + (pts[i * 2 + 1] - screenY) * (pts[i * 2 + 1] - screenY));
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    this.warpDragging = best >= 0 && bestDist <= CROP_HANDLE_HIT_VP / 2;
    this.warpIndex = this.warpDragging ? best : -1;
  }

  private warpUpdateDrag(screenX: number, screenY: number): void {
    if (!this.warpDragging || this.warpIndex < 0 || this.info === undefined) {
      return;
    }
    const scale: number = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const info = this.info;
    const next: number[] = this.warpPoints.slice();
    next[this.warpIndex * 2] = Math.max(0, Math.min(info.width, (screenX - this.displayLeft()) / scale + this.regionX));
    next[this.warpIndex * 2 + 1] = Math.max(0, Math.min(info.height, (screenY - this.displayTop()) / scale + this.regionY));
    this.warpPoints = next;
    this.scheduleWarpPreview();
    this.redrawCanvas();
  }

  private warpEndDrag(): void {
    this.warpDragging = false;
    this.warpIndex = -1;
  }

  private drawWarpOverlay(): void {
    if (this.warpPoints.length !== 32) {
      return;
    }
    const pts = this.warpScreenPoints();
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = CROP_ACCENT;
    ctx.lineWidth = 1.5;
    ctx.setLineDash([]);
    for (let j = 0; j <= 3; j++) {
      ctx.beginPath();
      for (let i = 0; i <= 3; i++) {
        const k = j * 4 + i;
        if (i === 0) {
          ctx.moveTo(pts[k * 2], pts[k * 2 + 1]);
        } else {
          ctx.lineTo(pts[k * 2], pts[k * 2 + 1]);
        }
      }
      ctx.stroke();
    }
    for (let i = 0; i <= 3; i++) {
      ctx.beginPath();
      for (let j = 0; j <= 3; j++) {
        const k = j * 4 + i;
        if (j === 0) {
          ctx.moveTo(pts[k * 2], pts[k * 2 + 1]);
        } else {
          ctx.lineTo(pts[k * 2], pts[k * 2 + 1]);
        }
      }
      ctx.stroke();
    }
    const half: number = CROP_HANDLE_VP / 2;
    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#0b1220';
    ctx.lineWidth = 1;
    for (let i = 0; i < 16; i++) {
      ctx.fillRect(pts[i * 2] - half, pts[i * 2 + 1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
      ctx.strokeRect(pts[i * 2] - half, pts[i * 2 + 1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
    }
    ctx.restore();
  }

  private async warpApply(): Promise<void> {
    this.clearWarpPreview();
    if (!this.cropWarp || this.busy || this.docId === 0 || !this.canFilter() || this.warpPoints.length !== 32) {
      return;
    }
    const corners: number[][] = [];
    for (let i = 0; i < 16; i++) {
      corners.push([this.warpPoints[i * 2], this.warpPoints[i * 2 + 1]]);
    }
    const params: string = this.warpStyle === 'custom'
      ? JSON.stringify({ cols: 3, rows: 3, points: corners })
      : JSON.stringify({ style: this.warpStyle, bend: this.warpBend });
    this.busy = true;
    this.status = '正在网格变形…';
    try {
      const outcome = await Engine.layerWarp(this.docId, this.selectedLayerId, params);
      this.cropMode = false;
      this.cropWarp = false;
      this.warpEndDrag();
      this.cropFrameCount = 0;
      this.clearLayerThumbCache(outcome.layerId);
      this.resetView();
      this.clearAllLayerThumbs();
      await this.afterEdit();
      this.loadLayerThumb(outcome.layerId);
      this.syncSelection();
      this.syncCanvasDraft();
      this.status = '已网格变形 · ' + Math.round(outcome.bounds[2] - outcome.bounds[0]) + ' × ' +
        Math.round(outcome.bounds[3] - outcome.bounds[1]);
    } catch (err) {
      this.status = '网格变形失败：' + this.messageOf(err as Object);
      this.cropMode = true;
    } finally {
      this.busy = false;
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  // ---- 多图钉变形（CMP-PUPPET@1）：点画布添加图钉，拖动图钉末端变形 ----

  private puppetEnter(): void {
    this.clearWarpPreview();
    const info = this.info;
    if (!this.cropEnabled() || info === undefined || !this.canFilter()) {
      this.status = '图钉变形：请先在图层列表选中像素图层';
      return;
    }
    this.cropViewZoom = this.zoom;
    this.cropViewPanX = this.panX;
    this.cropViewPanY = this.panY;
    this.cancelStroke();
    this.cancelSelect();
    this.cancelShape();
    this.cancelMove();
    this.puppetPins = [];
    this.puppetDragging = -1;
    this.cropDragging = false;
    this.perspDragging = false;
    this.warpDragging = false;
    this.cafPainting = false;
    this.cropPerspective = false;
    this.cropWarp = false;
    this.puppetMode = true;
    this.cropMode = true;
    this.status = '图钉变形：点画布添加图钉，再拖动图钉末端';
    this.redrawCanvas();
  }

  private puppetDocPoint(screenX: number, screenY: number): number[] {
    const scale: number = this.displayScale();
    const info = this.info;
    const maxW: number = info === undefined ? 1e6 : info.width;
    const maxH: number = info === undefined ? 1e6 : info.height;
    return [
      Math.max(0, Math.min(maxW, (screenX - this.displayLeft()) / scale + this.regionX)),
      Math.max(0, Math.min(maxH, (screenY - this.displayTop()) / scale + this.regionY))
    ];
  }

  private puppetScreenPoint(docX: number, docY: number): number[] {
    const scale: number = this.displayScale();
    return [this.displayLeft() + (docX - this.regionX) * scale, this.displayTop() + (docY - this.regionY) * scale];
  }

  private puppetBeginDrag(screenX: number, screenY: number): void {
    const point = this.puppetDocPoint(screenX, screenY);
    let best: number = -1;
    let bestDist: number = Number.MAX_VALUE;
    for (let i = 0; i < this.puppetPins.length; i++) {
      const sp = this.puppetScreenPoint(this.puppetPins[i].dst[0], this.puppetPins[i].dst[1]);
      const d: number = Math.sqrt((sp[0] - screenX) * (sp[0] - screenX) + (sp[1] - screenY) * (sp[1] - screenY));
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    if (best >= 0 && bestDist <= CROP_HANDLE_HIT_VP / 2) {
      this.puppetDragging = best;
    } else {
      if (this.puppetPins.length >= 100) {
        this.status = '图钉变形：最多支持 100 个图钉';
        return;
      }
      const next: PuppetPinState[] = this.puppetPins.slice();
      next.push({ src: point, dst: point });
      this.puppetPins = next;
      this.puppetDragging = next.length - 1;
      this.status = '已添加图钉 ' + next.length + '：拖到目标位置';
    }
    this.scheduleWarpPreview();
    this.redrawCanvas();
  }

  private puppetUpdateDrag(screenX: number, screenY: number): void {
    if (this.puppetDragging < 0 || this.puppetDragging >= this.puppetPins.length) {
      return;
    }
    const point = this.puppetDocPoint(screenX, screenY);
    const next: PuppetPinState[] = this.puppetPins.slice();
    const pin: PuppetPinState = next[this.puppetDragging];
    next[this.puppetDragging] = { src: pin.src, dst: point };
    this.puppetPins = next;
    this.scheduleWarpPreview();
    this.redrawCanvas();
  }

  private puppetEndDrag(): void {
    this.puppetDragging = -1;
  }

  private drawPuppetOverlay(): void {
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = CROP_ACCENT;
    ctx.lineWidth = 1.5;
    ctx.setLineDash([4, 3]);
    const half: number = CROP_HANDLE_VP / 2;
    for (const pin of this.puppetPins) {
      const src = this.puppetScreenPoint(pin.src[0], pin.src[1]);
      const dst = this.puppetScreenPoint(pin.dst[0], pin.dst[1]);
      ctx.beginPath();
      ctx.moveTo(src[0], src[1]);
      ctx.lineTo(dst[0], dst[1]);
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.fillStyle = '#4aa3ff';
      ctx.beginPath();
      ctx.arc(src[0], src[1], 3.5, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#ffffff';
      ctx.strokeStyle = '#0b1220';
      ctx.lineWidth = 1;
      ctx.fillRect(dst[0] - half, dst[1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
      ctx.strokeRect(dst[0] - half, dst[1] - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
      ctx.setLineDash([4, 3]);
    }
    ctx.setLineDash([]);
    ctx.restore();
  }

  private async puppetApply(): Promise<void> {
    this.clearWarpPreview();
    if (!this.puppetMode || this.busy || this.docId === 0 || !this.canFilter() || this.puppetPins.length === 0) {
      if (this.puppetPins.length === 0) {
        this.status = '图钉变形：请先点画布添加至少一个图钉';
      }
      return;
    }
    const params: PuppetParams = {
      pins: this.puppetPins.slice(),
      mode: 'normal',
      density: 'normal',
      expansion: 2
    };
    this.busy = true;
    this.status = '正在图钉变形…';
    try {
      const outcome = await Engine.layerPuppetWarp(this.docId, this.selectedLayerId, JSON.stringify(params));
      this.cropMode = false;
      this.puppetMode = false;
      this.puppetEndDrag();
      this.cropFrameCount = 0;
      this.clearLayerThumbCache(outcome.layerId);
      this.resetView();
      this.clearAllLayerThumbs();
      await this.afterEdit();
      this.loadLayerThumb(outcome.layerId);
      this.syncSelection();
      this.syncCanvasDraft();
      this.status = '已图钉变形 · ' + this.puppetPins.length + ' 个图钉';
    } catch (err) {
      this.status = '图钉变形失败：' + this.messageOf(err as Object);
      this.cropMode = true;
    } finally {
      this.busy = false;
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  // 框是否与整幅画布重合（R4.5）：四边差 < 0.5 视为重合。
  private cropIsFullCanvas(): boolean {
    const info = this.info;
    if (info === undefined) {
      return false;
    }
    return Math.abs(this.cropX0) < 0.5 && Math.abs(this.cropY0) < 0.5 &&
      Math.abs(this.cropX1 - info.width) < 0.5 && Math.abs(this.cropY1 - info.height) < 0.5;
  }

  // 标签横向位置：clamp(r[0], 4, max(4, viewportW - 96))。
  private cropLabelX(): number {
    const r = this.cropScreenRect();
    const maxX = Math.max(4, this.viewportW - 96);
    return Math.min(Math.max(r[0], 4), maxX);
  }

  // 标签纵向位置：框顶 >= 30vp 时放框上方 26vp，否则移到框内左上 +6vp。
  private cropLabelY(): number {
    const r = this.cropScreenRect();
    return r[1] >= 30 ? r[1] - 26 : r[1] + 6;
  }

  // ===== 画布变换手势（C-TRANSFORM-GESTURE@1）=====
  // 红线：trBeginDrag / trUpdateDrag / trEndDrag / drawTransformOverlay 内零引擎调用、零 checkpoint；
  // 只有 trApply 允许一次 layerTransform 写调用，只有 trCancel 允许 refreshPreview/scheduleDetail。
  // 变换框 = 图层内容包围盒：LayerInfo 现含 contentBounds（pc_info 经 layer_json 输出，
  // transform_content_bounds 口径：组取画板/子层并集，非组取 surface.content_bounds）。
  // 选中层有内容 bounds 时用作初始框（中心=内容中心）；无内容 bounds 回退文档 bounds。

  // 启用条件：有文档、非忙、选中图层类型支持变换（与面板 trSupported 同源门控）。
  private trEnabled(): boolean {
    return this.docId !== 0 && !this.busy && this.trSupported();
  }

  // 变换框（文档坐标，左/上/右/下）：选中层有内容 bounds 时用作初始框（中心=内容中心），
  // 无内容 bounds（空层/未栅格化）回退文档 bounds。
  private trRect(): number[] {
    const row = this.layerRowById(this.selectedLayerId);
    if (row !== undefined) {
      const b = row.contentBounds;
      if (b !== undefined && b.length >= 4 && b[2] > b[0] && b[3] > b[1]) {
        return [b[0], b[1], b[2], b[3]];
      }
    }
    const info = this.info;
    if (info === undefined) {
      return [0, 0, 0, 0];
    }
    return [0, 0, info.width, info.height];
  }

  // 预览是否偏离默认增量（1e-6 容差）；默认时投影走恒等路径，避免无谓抖动。
  private trPreviewActive(): boolean {
    const eps = 1e-6;
    return Math.abs(this.trPreviewScaleX - 100) > eps || Math.abs(this.trPreviewScaleY - 100) > eps ||
      Math.abs(this.trPreviewAngle) > eps || Math.abs(this.trPreviewDx) > eps || Math.abs(this.trPreviewDy) > eps;
  }

  // 文档点按预览增量做仿射映射：T(-c) → 缩放 → 旋转 → T(c) → 平移，与原生 pc_layer_transform 完全一致。
  private trMapDocPoint(docX: number, docY: number, rect: number[]): number[] {
    if (!this.trPreviewActive()) {
      return [docX, docY];
    }
    const cx = (rect[0] + rect[2]) / 2;
    const cy = (rect[1] + rect[3]) / 2;
    const u = (docX - cx) * (this.trPreviewScaleX / 100);
    const v = (docY - cy) * (this.trPreviewScaleY / 100);
    const rad = this.trPreviewAngle * Math.PI / 180;
    const c0 = Math.cos(rad);
    const s0 = Math.sin(rad);
    return [
      c0 * u - s0 * v + cx + this.trPreviewDx,
      s0 * u + c0 * v + cy + this.trPreviewDy
    ];
  }

  // 变换后四角的屏幕坐标（vp）：nw, ne, se, sw 各 2 个数，共 8 个；缩放不可用时全零。
  private trQuadScreen(): number[] {
    const rect = this.trRect();
    const scale = this.displayScale();
    if (scale <= 0) {
      return [0, 0, 0, 0, 0, 0, 0, 0];
    }
    // 易错点：displayLeft()/displayTop() 内部已含 regionX/regionY * scale，
    // 因此文档→屏幕换算必须减 regionX/regionY（与 trScreenRect 原实现完全一致）。
    const left = this.displayLeft();
    const top = this.displayTop();
    const docCorners: number[] = [rect[0], rect[1], rect[2], rect[1], rect[2], rect[3], rect[0], rect[3]];
    const out: number[] = [];
    for (let i = 0; i < 4; i++) {
      const p = this.trMapDocPoint(docCorners[i * 2], docCorners[i * 2 + 1], rect);
      out.push(left + (p[0] - this.regionX) * scale);
      out.push(top + (p[1] - this.regionY) * scale);
    }
    return out;
  }

  // 屏幕投影：变换后四角屏幕坐标的轴对齐包围盒 [left, top, w, h]（vp），
  // 供框内平移判定、绘制守卫与标签定位共用。
  private trScreenRect(): number[] {
    const q = this.trQuadScreen();
    const minX = Math.min(Math.min(q[0], q[2]), Math.min(q[4], q[6]));
    const maxX = Math.max(Math.max(q[0], q[2]), Math.max(q[4], q[6]));
    const minY = Math.min(Math.min(q[1], q[3]), Math.min(q[5], q[7]));
    const maxY = Math.max(Math.max(q[1], q[3]), Math.max(q[5], q[7]));
    return [minX, minY, maxX - minX, maxY - minY];
  }

  // 8 个手柄中心（屏幕 vp，含沿各边向中心的内移），顺序固定 nw, n, ne, e, se, s, sw, w。
  private trHandleCenters(): number[] {
    const q = this.trQuadScreen();
    const nwX = q[0];
    const nwY = q[1];
    const neX = q[2];
    const neY = q[3];
    const seX = q[4];
    const seY = q[5];
    const swX = q[6];
    const swY = q[7];
    // 内移量取 min(CROP_HANDLE_INSET_VP, 边长 / 4)，与轴对齐旧实现同式。
    const topLen = Math.sqrt((neX - nwX) * (neX - nwX) + (neY - nwY) * (neY - nwY));
    const rightLen = Math.sqrt((seX - neX) * (seX - neX) + (seY - neY) * (seY - neY));
    const bottomLen = Math.sqrt((swX - seX) * (swX - seX) + (swY - seY) * (swY - seY));
    const leftLen = Math.sqrt((nwX - swX) * (nwX - swX) + (nwY - swY) * (nwY - swY));
    const insetTop = Math.min(CROP_HANDLE_INSET_VP, topLen / 4);
    const insetRight = Math.min(CROP_HANDLE_INSET_VP, rightLen / 4);
    const insetBottom = Math.min(CROP_HANDLE_INSET_VP, bottomLen / 4);
    const insetLeft = Math.min(CROP_HANDLE_INSET_VP, leftLen / 4);
    // 四条边的单位方向（沿 nw→ne→se→sw 顺时针），旋转后仍按同一局部轴内移。
    const dTopX = topLen > 1e-6 ? (neX - nwX) / topLen : 0;
    const dTopY = topLen > 1e-6 ? (neY - nwY) / topLen : 0;
    const dRightX = rightLen > 1e-6 ? (seX - neX) / rightLen : 0;
    const dRightY = rightLen > 1e-6 ? (seY - neY) / rightLen : 0;
    const dBottomX = bottomLen > 1e-6 ? (swX - seX) / bottomLen : 0;
    const dBottomY = bottomLen > 1e-6 ? (swY - seY) / bottomLen : 0;
    const dLeftX = leftLen > 1e-6 ? (nwX - swX) / leftLen : 0;
    const dLeftY = leftLen > 1e-6 ? (nwY - swY) / leftLen : 0;
    // 角手柄两轴各内移；边中点取两相邻角手柄的中点（等效于单轴内移，轴对齐时与旧实现逐位相同）。
    const nwHX = nwX + dTopX * insetTop - dLeftX * insetLeft;
    const nwHY = nwY + dTopY * insetTop - dLeftY * insetLeft;
    const neHX = neX - dTopX * insetTop + dRightX * insetRight;
    const neHY = neY - dTopY * insetTop + dRightY * insetRight;
    const seHX = seX - dRightX * insetRight + dBottomX * insetBottom;
    const seHY = seY - dRightY * insetRight + dBottomY * insetBottom;
    const swHX = swX - dBottomX * insetBottom + dLeftX * insetLeft;
    const swHY = swY - dBottomY * insetBottom + dLeftY * insetLeft;
    return [
      nwHX, nwHY,
      (nwHX + neHX) / 2, (nwHY + neHY) / 2,
      neHX, neHY,
      (neHX + seHX) / 2, (neHY + seHY) / 2,
      seHX, seHY,
      (seHX + swHX) / 2, (seHY + swHY) / 2,
      swHX, swHY,
      (swHX + nwHX) / 2, (swHY + nwHY) / 2
    ];
  }

  // 旋转手柄中心：变换后顶边中点沿该边外法线方向 28vp（无旋转时即框顶中点上方 28vp）。
  private trRotateCenter(): number[] {
    const q = this.trQuadScreen();
    const mx = (q[0] + q[2]) / 2;
    const my = (q[1] + q[3]) / 2;
    const dx = q[2] - q[0];
    const dy = q[3] - q[1];
    const len = Math.sqrt(dx * dx + dy * dy);
    if (len <= 1e-6) {
      return [mx, my - 28];
    }
    // 顶边方向在屏幕坐标（y 向下）顺时针转 -90° 即外法线。
    return [mx + dy / len * 28, my - dx / len * 28];
  }

  // 手柄命中：旋转手柄 > 4 角 > 4 边中点 > 框内平移 > 框外空串。
  private trHandleAt(screenX: number, screenY: number): string {
    const c = this.trHandleCenters();
    const rot = this.trRotateCenter();
    const half = CROP_HANDLE_HIT_VP / 2;
    if (Math.abs(screenX - rot[0]) <= half && Math.abs(screenY - rot[1]) <= half) {
      return 'rot';
    }
    if (Math.abs(screenX - c[0]) <= half && Math.abs(screenY - c[1]) <= half) {
      return 'nw';
    }
    if (Math.abs(screenX - c[4]) <= half && Math.abs(screenY - c[5]) <= half) {
      return 'ne';
    }
    if (Math.abs(screenX - c[8]) <= half && Math.abs(screenY - c[9]) <= half) {
      return 'se';
    }
    if (Math.abs(screenX - c[12]) <= half && Math.abs(screenY - c[13]) <= half) {
      return 'sw';
    }
    if (Math.abs(screenX - c[2]) <= half && Math.abs(screenY - c[3]) <= half) {
      return 'n';
    }
    if (Math.abs(screenX - c[6]) <= half && Math.abs(screenY - c[7]) <= half) {
      return 'e';
    }
    if (Math.abs(screenX - c[10]) <= half && Math.abs(screenY - c[11]) <= half) {
      return 's';
    }
    if (Math.abs(screenX - c[14]) <= half && Math.abs(screenY - c[15]) <= half) {
      return 'w';
    }
    const r = this.trScreenRect();
    if (screenX > r[0] && screenX < r[0] + r[2] && screenY > r[1] && screenY < r[1] + r[3]) {
      return 'move';
    }
    return '';
  }

  // 进入变换模式：记录拖拽起点快照，结束进行中的其它拖拽，不调用任何引擎接口。
  private trEnter(): void {
    if (!this.trEnabled() || this.info === undefined) {
      if (this.docId !== 0 && !this.busy) {
        this.status = '该图层类型不支持变换';
      }
      return;
    }
    this.cancelStroke();
    this.cancelSelect();
    this.cancelShape();
    this.cancelMove();
    this.trDragging = false;
    this.trDragKind = '';
    this.trFrameCount = 0;
    this.trResetPreview();
    this.trMode = true;
    this.status = '变换：拖手柄缩放/旋转，拖框内平移';
    this.redrawCanvas();
  }

  // 退出并丢弃预览：恢复画布叠加层与画面（零引擎写调用）。
  private trCancel(): void {
    if (!this.trMode) {
      return;
    }
    this.trMode = false;
    this.trDragging = false;
    this.trDragKind = '';
    this.trFrameCount = 0;
    this.trResetPreview();
    // 退出后 redrawCanvas 走普通分支：必须先清掉叠加层，否则无选区时会早退、旧框残留。
    this.clearBrushPreview();
    this.redrawCanvas();
    this.status = '已取消变换';
    // 拖拽期间画布像素始终是变换前的状态，退出后按既有刷新路径主动对齐一次。
    if (this.usingDetail) {
      this.perf('tr cancel refresh usingDetail=true');
      this.refreshPreview();
    } else {
      this.perf('tr cancel refresh usingDetail=false');
      this.scheduleDetail();
    }
  }

  // 预览值归零（相对增量的默认值：100/100/0/0/0，与面板草稿同量纲）。
  private trResetPreview(): void {
    this.trPreviewScaleX = 100;
    this.trPreviewScaleY = 100;
    this.trPreviewAngle = 0;
    this.trPreviewDx = 0;
    this.trPreviewDy = 0;
  }

  // 应用：一次 layerTransform 提交（原生层一次 checkpoint）→ afterEdit 单路径刷新 → 退出并归零。
  // 失败只写状态栏并保持变换模式与预览，便于修正后重试。
  private async trApply(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0 || !this.trMode) {
      return;
    }
    if (!this.trSupported()) {
      this.status = '该图层类型不支持变换';
      return;
    }
    const layerId = this.selectedLayerId;
    this.busy = true;
    try {
      Engine.layerTransform(this.docId, layerId, JSON.stringify({
        scaleX: this.trPreviewScaleX / 100,
        scaleY: this.trPreviewScaleY / 100,
        angle: this.trPreviewAngle,
        dx: this.trPreviewDx,
        dy: this.trPreviewDy
      }));
      await this.afterEdit();
      this.trMode = false;
      this.trDragging = false;
      this.trDragKind = '';
      this.trFrameCount = 0;
      this.trResetPreview();
      this.status = '已应用变换';
    } catch (err) {
      this.status = '变换失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  // 开始拖拽：kind 为空时不开始（trDragging 保持 false）；幂等处理上一次丢失的 Up。
  private trBeginDrag(screenX: number, screenY: number): void {
    if (!this.trMode || this.info === undefined) {
      return;
    }
    if (this.trDragging) {
      this.trEndDrag();
    }
    const kind = this.trHandleAt(screenX, screenY);
    this.trDragKind = kind;
    this.trFrameCount = 0;
    if (kind === '') {
      this.trDragging = false;
      return;
    }
    this.trDragging = true;
    this.trStartDocX = this.screenToDocX(screenX);
    this.trStartDocY = this.screenToDocY(screenY);
    this.trOrigScaleX = this.trPreviewScaleX;
    this.trOrigScaleY = this.trPreviewScaleY;
    this.trOrigAngle = this.trPreviewAngle;
    this.trOrigDx = this.trPreviewDx;
    this.trOrigDy = this.trPreviewDy;
  }

  // 更新拖拽：每帧从起点快照重算（不累积误差），只写 trPreview* 并重绘叠加层；零引擎调用。
  // 缩放比例按「拖拽点相对框中心的距离」计算，旋转按「相对框中心的角度增量」计算。
  private trUpdateDrag(screenX: number, screenY: number): void {
    if (!this.trMode || !this.trDragging || this.trDragKind === '' || this.info === undefined) {
      return;
    }
    const startedAt = Date.now();
    const rect = this.trRect();
    const cx = (rect[0] + rect[2]) / 2;
    const cy = (rect[1] + rect[3]) / 2;
    const curDocX = this.screenToDocX(screenX);
    const curDocY = this.screenToDocY(screenY);
    const startX = this.trStartDocX - cx;
    const startY = this.trStartDocY - cy;
    const curX = curDocX - cx;
    const curY = curDocY - cy;
    // 起点几乎落在框中心（< 0.5 文档像素）时该方向比例不可用，保持原值。
    const minBase = 0.5;
    const hasX = Math.abs(startX) > minBase;
    const hasY = Math.abs(startY) > minBase;
    const ratioX = hasX ? Math.abs(curX) / Math.abs(startX) : 1;
    const ratioY = hasY ? Math.abs(curY) / Math.abs(startY) : 1;
    const kind = this.trDragKind;
    let scaleX = this.trOrigScaleX;
    let scaleY = this.trOrigScaleY;
    let angle = this.trOrigAngle;
    let dx = this.trOrigDx;
    let dy = this.trOrigDy;
    if (kind === 'nw' || kind === 'ne' || kind === 'se' || kind === 'sw') {
      // 角手柄等比：两轴都可用时取平均，否则用唯一可用轴。
      let ratio = 1;
      if (hasX && hasY) {
        ratio = (ratioX + ratioY) / 2;
      } else if (hasX) {
        ratio = ratioX;
      } else if (hasY) {
        ratio = ratioY;
      }
      scaleX = this.trOrigScaleX * ratio;
      scaleY = this.trOrigScaleY * ratio;
    } else if (kind === 'e' || kind === 'w') {
      scaleX = this.trOrigScaleX * (hasX ? ratioX : 1);
    } else if (kind === 'n' || kind === 's') {
      scaleY = this.trOrigScaleY * (hasY ? ratioY : 1);
    } else if (kind === 'rot') {
      const startLen = Math.sqrt(startX * startX + startY * startY);
      if (startLen > minBase) {
        const delta = Math.atan2(curY, curX) - Math.atan2(startY, startX);
        angle = this.trOrigAngle + delta * 180 / Math.PI;
        // 归一化到 (-180, 180]，避免越过 ±180 时角度突变。
        while (angle > 180) {
          angle -= 360;
        }
        while (angle <= -180) {
          angle += 360;
        }
      }
    } else if (kind === 'move') {
      dx = this.trOrigDx + (curDocX - this.trStartDocX);
      dy = this.trOrigDy + (curDocY - this.trStartDocY);
    }
    this.trPreviewScaleX = scaleX;
    this.trPreviewScaleY = scaleY;
    this.trPreviewAngle = angle;
    this.trPreviewDx = dx;
    this.trPreviewDy = dy;
    this.trClampPreview();
    // 拖拽期间只重绘叠加层：不调用任何引擎/渲染/缓存接口，不产生检查点。
    this.redrawCanvas();
    this.trFrameCount++;
    this.perf('trDrag n=' + this.trFrameCount + ' ms=' + (Date.now() - startedAt));
  }

  // 结束拖拽：只复位拖拽态；预览值保留供「应用」提交。
  private trEndDrag(): void {
    if (!this.trDragging && this.trDragKind === '') {
      return;
    }
    this.trDragging = false;
    this.trDragKind = '';
    this.trFrameCount = 0;
    this.redrawCanvas();
  }

  // 预览值夹取：范围与面板 5 个滑块完全一致（缩放 10~400%，旋转 -180~180°，偏移 ±200px）。
  private trClampPreview(): void {
    this.trPreviewScaleX = Math.min(400, Math.max(10, this.trPreviewScaleX));
    this.trPreviewScaleY = Math.min(400, Math.max(10, this.trPreviewScaleY));
    this.trPreviewAngle = Math.min(180, Math.max(-180, this.trPreviewAngle));
    this.trPreviewDx = Math.min(200, Math.max(-200, this.trPreviewDx));
    this.trPreviewDy = Math.min(200, Math.max(-200, this.trPreviewDy));
  }

  // 叠加层绘制：调用方负责先 clearBrushPreview()，本方法只画不清理。
  private drawTransformOverlay(): void {
    const r = this.trScreenRect();
    if (r[2] <= 0 || r[3] <= 0) {
      return;
    }
    const q = this.trQuadScreen();
    const ctx = this.brushCtx;
    ctx.save();
    // 框内轻微提亮，标出变换作用范围；不做框外遮罩，避免与画布内容抢注意力。
    ctx.beginPath();
    ctx.moveTo(q[0], q[1]);
    ctx.lineTo(q[2], q[3]);
    ctx.lineTo(q[4], q[5]);
    ctx.lineTo(q[6], q[7]);
    ctx.closePath();
    ctx.fillStyle = 'rgba(255,255,255,0.06)';
    ctx.fill();
    ctx.strokeStyle = CROP_ACCENT;
    ctx.lineWidth = 1.5;
    ctx.setLineDash([]);
    ctx.beginPath();
    ctx.moveTo(q[0], q[1]);
    ctx.lineTo(q[2], q[3]);
    ctx.lineTo(q[4], q[5]);
    ctx.lineTo(q[6], q[7]);
    ctx.closePath();
    ctx.stroke();
    // 旋转手柄：顶边中点沿外法线 28vp，短线连接框边以便识别归属。
    const rot = this.trRotateCenter();
    const topMidX = (q[0] + q[2]) / 2;
    const topMidY = (q[1] + q[3]) / 2;
    ctx.beginPath();
    ctx.moveTo(topMidX, topMidY);
    ctx.lineTo(rot[0], rot[1]);
    ctx.lineWidth = 1;
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(rot[0], rot[1], CROP_HANDLE_VP / 2 + 2, 0, Math.PI * 2);
    ctx.fillStyle = '#ffffff';
    ctx.fill();
    ctx.strokeStyle = '#0b1220';
    ctx.stroke();
    // 8 个白色方块手柄（与命中判定同源，含边界内移）。
    const c = this.trHandleCenters();
    const half = CROP_HANDLE_VP / 2;
    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#0b1220';
    ctx.lineWidth = 1;
    for (let i = 0; i < 8; i++) {
      const hx = c[i * 2];
      const hy = c[i * 2 + 1];
      ctx.fillRect(hx - half, hy - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
      ctx.strokeRect(hx - half, hy - half, CROP_HANDLE_VP, CROP_HANDLE_VP);
    }
    ctx.restore();
  }

  // 实时标签：缩放 / 旋转 / 偏移（偏移为相对当前状态的增量，单位文档像素）。
  private trLabelText(): string {
    return '缩放 ' + Math.round(this.trPreviewScaleX) + '%' +
      ' / 旋转 ' + Math.round(this.trPreviewAngle) + '°' +
      ' / 偏移 ' + Math.round(this.trPreviewDx) + ',' + Math.round(this.trPreviewDy);
  }

  // 标签横向位置：clamp(框左, 4, max(4, viewportW - 220))。
  private trLabelX(): number {
    const r = this.trScreenRect();
    const maxX = Math.max(4, this.viewportW - 220);
    return Math.min(Math.max(r[0], 4), maxX);
  }

  // 标签纵向位置：框顶 >= 56vp 时放框上方（避开旋转手柄），否则移到框内左上 +6vp。
  private trLabelY(): number {
    const r = this.trScreenRect();
    return r[1] >= 56 ? r[1] - 52 : r[1] + 6;
  }

  private resetRenderCache(): void {
    this.detailKey = '';
    this.previewKey = '';
    this.clearPixelCaches();
  }

  // 统一释放入口：release 失败只影响像素回收，不允许异常打断 UI 线程。
  private safeRelease(map: image.PixelMap): void {
    try {
      map.release();
    } catch (err) {
      // 已释放或渲染上下文已销毁：忽略即可，不因回收失败改写状态栏。
    }
  }

  // 释放像素缓存槽。displayPixels 独立持有“当前显示像素”的引用，
  // 因此这里置空 detailPixels / previewPixels 不会让仍在显示的 PixelMap 失去底层字节
  // （同一个 ArrayBuffer 的引用计数仍大于 0），只释放确实已经没人使用的缓存字节。
  private clearPixelCaches(): void {
    this.detailPixels = undefined;
    this.previewPixels = undefined;
  }

  // 命中字节级自检（仅 debugCacheCheck=true 时由 renderDetail 调用）。
  // 用引擎真值比对缓存字节：same=true 说明缓存像素本身正确，画面差异只可能来自绘制状态；
  // same=false 说明缓存槽内容错（字节被复用/改写/长度不符），需要在缓存层修。
  // 该路径只读返回值、不创建 PixelMap，也不计入 renderCalls，避免污染 PERF 语义。
  private runCacheCheck(cached: ArrayBuffer, x0: number, y0: number, regionW: number, regionH: number): void {
    try {
      const truth = Engine.renderPixels(this.docId, x0, y0, regionW, regionH);
      const got = new Uint8Array(cached);
      const want = new Uint8Array(truth);
      if (got.length !== want.length) {
        this.perf('cacheCheck same=false bytes=' + got.length + ' want=' + want.length);
        return;
      }
      let diff = 0;
      let first = -1;
      for (let i = 0; i < got.length; i++) {
        if (got[i] !== want[i]) {
          diff++;
          if (first < 0) {
            first = i;
          }
        }
      }
      if (diff === 0) {
        this.perf('cacheCheck same=true bytes=' + got.length);
        return;
      }
      const pixel = Math.floor(first / 4);
      this.perf('cacheCheck same=false diff=' + diff + ' bytes=' + got.length + ' first=' + first +
        ' xy=' + (pixel % regionW) + ':' + Math.floor(pixel / regionW) +
        ' got=' + got[first] + ' want=' + want[first]);
    } catch (err) {
      this.perf('cacheCheck error=true');
    }
  }

  private resetRenderStats(): void {
    this.renderCalls = 0;
    this.detailHits = 0;
    this.previewCalls = 0;
    this.previewHits = 0;
    this.editCalls = 0;
  }

  // 打开新文档后同步版本号；读取失败时降级为 0（缓存键随之失效，不阻塞渲染）。
  private syncDocRevision(): void {
    if (this.docId === 0) {
      this.docRevision = 0;
      return;
    }
    try {
      this.docRevision = Engine.revision(this.docId);
    } catch (err) {
      this.docRevision = 0;
    }
  }

  // 手势 update 只记度量，绝不触发引擎渲染（R7.3）：每次手势只在首次 update 记一行，避免日志刷屏。
  private noteGestureUpdate(name: string): void {
    this.gestureUpdates++;
    if (this.gestureUpdates === 1) {
      this.perf('gesture name=' + name + ' phase=update updates=' + this.gestureUpdates + ' renders=0 rev=' +
        this.docRevision + ' key=- hit=false calls=' + this.renderCalls + ' ms=0');
    }
  }

  private endGesture(name: string): void {
    this.perf('gesture name=' + name + ' phase=end updates=' + this.gestureUpdates + ' renders=0 rev=' +
      this.docRevision + ' key=- hit=false calls=' + this.renderCalls + ' ms=0');
    this.gestureUpdates = 0;
  }

  aboutToAppear(): void {
    this.documentClosed = false;
    this.busy = false;
    this.initTextFont();
    // 首选项在既有初始化之后读取：读不到时保持默认值，不影响字体/渲染初始化。
    this.loadPrefs();
    this.loadAppVersion();
    this.logComputeProfile();
    this.configureMemoryTier();
    this.handleQuickAction();
  }

  /**
   * 内存预算分档（打开任何文档前调用一次）：phone 256/96/128 MB，tablet/2in1 512/256/512 MB
   * （spill/fx/scratch）。失败只记 PERF 日志不阻断——引擎回落 crate 默认，功能不受影响。
   */
  private configureMemoryTier(): void {
    try {
      const big = deviceInfo.deviceType === 'tablet' || deviceInfo.deviceType === '2in1';
      const spillMB = big ? 512 : 256;
      const fxMB = big ? 256 : 96;
      const scratchMB = big ? 512 : 128;
      const dir = (getContext(this) as common.UIAbilityContext).cacheDir + '/scratch';
      const warnings = Engine.configureMemory(dir, spillMB, fxMB, scratchMB);
      this.perf('configureMemory device=' + deviceInfo.deviceType + ' spillMB=' + spillMB + ' fxMB=' + fxMB +
        ' scratchMB=' + scratchMB + ' warnings=' + warnings.length);
      for (const w of warnings) {
        this.perf('configureMemory warning: ' + w);
      }
    } catch (err) {
      this.perf('configureMemory failed: ' + String(err));
    }
  }

  /** 设备算力档案：有向量内核走加速路径，否则标量回落；PERF 日志用于真机取证。 */
  private logComputeProfile(): void {
    try {
      const p = Engine.computeProfile();
      this.perf('compute arch=' + p.arch + ' simd=' + p.simd + ' vectorKernel=' + p.vectorKernel +
        ' vulkan=' + p.vulkan + ' npu=' + p.npu);
    } catch (err) {
      this.perf('compute profile failed: ' + String(err));
    }
  }

  onPageShow(): void {
    this.loadAppVersion();
    this.handleQuickAction();
  }

  /** insightIntent 分发：EntryAbility 已将意图名映射为 quickAction 存入 AppStorage，此处消费并清除 */
  private handleQuickAction(): void {
    const action = this.quickAction;
    if (action.length === 0) {
      return;
    }
    if (action === 'newDocument') {
      this.newDocument();
    } else if (action === 'openSample') {
      this.openSample();
    } else if (action === 'openRecent') {
      // 任务 2.2 / 1.3.0：打开最近编辑 — 打开最近保存的最近文件
      this.openRecent();
    } else if (action === 'continueLast') {
      // 继续上次编辑 — 有持久化最近文档则打开，否则降级为新建文档
      if (this.recentFiles.length > 0) {
        this.openRecent();
      } else {
        this.newDocument();
      }
    }
    AppStorage.setOrCreate<string>('quickAction', '');
  }

  private async initTextFont(): Promise<void> {
    try {
      const names: string[] = font.getSystemFontList();
      let target = '';
      const preferred: string[] = ['HarmonyOS Sans SC', 'HarmonyOS Sans', 'Noto Sans CJK SC', 'Noto Sans SC', 'Source Han Sans SC'];
      for (const wanted of preferred) {
        for (const name of names) {
          if (name.indexOf(wanted) >= 0) {
            target = name;
            break;
          }
        }
        if (target !== '') {
          break;
        }
      }
      if (target === '') {
        // D4：真机无中文字体时注册内置 CJK 字体（rawfile/NotoSansCJKsc.otf），避免纹理文字缺字。
        // 模拟器有系统字体不会走此分支；正式版不因字体探测覆盖状态栏。
        try {
          const raw = getContext(this).resourceManager.getRawFileContentSync('NotoSansCJKsc.otf');
          const buf = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength) as ArrayBuffer;
          const families = Engine.fontRegister(buf);
          if (families.length > 0) {
            this.textFontFamily = families[0];
            this.textFontName = families[0];
            this.textFontReady = true;
          }
        } catch (e) {
          this.textFontName = '内置字体';
        }
        return;
      }
      const info = font.getFontByName(target);
      if (info.path.length === 0) {
        return;
      }
      const stat = fileIo.statSync(info.path);
      if (stat.size <= 0) {
        return;
      }
      const file = fileIo.openSync(info.path, fileIo.OpenMode.READ_ONLY);
      let buffer: ArrayBuffer;
      let read: number;
      try {
        buffer = new ArrayBuffer(stat.size);
        read = fileIo.readSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      if (read <= 0) {
        return;
      }
      const families = Engine.fontRegister(buffer.slice(0, read));
      if (families.length > 0) {
        this.textFontFamily = families[0];
        this.textFontName = families[0];
        this.textFontReady = true;
      }
    } catch (err) {
      // Keep the bundled font; the card shows which one is in use.
    }
  }

  aboutToDisappear(): void {
    this.documentClosed = true;
    this.documentGeneration++;
    this.renderToken++;
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
      this.renderTimer = -1;
    }
    if (this.thumbTimer !== -1) {
      clearTimeout(this.thumbTimer);
      this.thumbTimer = -1;
    }
    if (this.layerThumb !== undefined) {
      this.layerThumb = undefined;
    }
    this.clearAllLayerThumbs();
    this.closeDocument();
    // 离开页面：清空编辑草稿与变换草稿（不产生任何引擎调用）。
    this.editReset();
    this.trResetDraft();
    // 页面销毁等价于关闭文档：先清缓存槽（displayPixels 仍持有显示像素的字节，不会提前失效），
    // 再回收显示像素、清空显示像素源与版本号（R8.3）。
    this.resetRenderCache();
    this.resetRenderStats();
    this.docRevision = 0;
    if (this.pixelMap !== undefined) {
      this.safeRelease(this.pixelMap);
      this.pixelMap = undefined;
    }
    // 显示像素已回收：像素源引用一并释放，避免 ArrayBuffer 残留（≈32MB / ≈16MB）。
    this.displayPixels = undefined;
  }

  private imageSizeLabel(): string {
    const info = this.info;
    if (info === undefined) {
      return '';
    }
    return info.width + ' × ' + info.height;
  }

  private exportSideLimit(): number {
    // PSD/PSB 走文档保存，不支持缩放；与 pc_export_scaled 的拒绝口径一致。
    if (this.exportFormat === 'psd' || this.exportFormat === 'psb') {
      return 0;
    }
    return this.exportMaxSide;
  }

  private exportSizeLabel(): string {
    const limit = this.exportSideLimit();
    return limit === 0 ? '原始尺寸' : '长边 ' + limit;
  }

  private messageOf(err: Object): string {
    const message = (err as Error).message;
    return message !== undefined && message.length > 0 ? message : String(err);
  }

  private clearFilterProgressTimer(): void {
    if (this.filterProgressTimer !== -1) {
      clearInterval(this.filterProgressTimer);
      this.filterProgressTimer = -1;
    }
  }

  private stopActiveFilter(cancel: boolean): void {
    const job = this.activeFilterJobId;
    this.filterJobToken++;
    this.clearFilterProgressTimer();
    this.activeFilterJobId = 0;
    this.filterProgress = -1;
    this.filterRunningLabel = '';
    this.filterCancelRequested = false;
    if (job !== 0) {
      if (cancel) {
        Engine.cancelFilter(job);
      }
      this.busy = false;
    }
  }

  private pollFilterProgress(token: number, job: number): void {
    if (token !== this.filterJobToken || job !== this.activeFilterJobId || this.filterCancelRequested) {
      return;
    }
    const progress = Engine.filterProgress(job);
    if (progress < 0) {
      return;
    }
    this.filterProgress = progress;
    this.status = '正在应用滤镜：' + this.filterRunningLabel + ' ' + Math.round(progress * 100) + '%';
  }

  private cancelFilter(): void {
    if (this.activeFilterJobId === 0 || this.filterCancelRequested) {
      return;
    }
    if (Engine.cancelFilter(this.activeFilterJobId)) {
      this.filterCancelRequested = true;
      this.status = '正在取消滤镜…';
    }
  }

  // 文档切换/关闭：丢弃直方图结果与在途任务，避免旧文档的分布短暂显示在新文档卡片上。
  private resetHistogramState(): void {
    if (this.histTimer !== -1) {
      clearTimeout(this.histTimer);
      this.histTimer = -1;
    }
    this.histToken++;
    this.histBusy = false;
    this.histData = undefined;
    this.histDocId = 0;
    this.histRevision = -1;
  }

  // 图像信息与源文件标签：文档关闭/替换时清空，展开卡片时按 docId 重新读取。
  private resetMetadataState(): void {
    this.metaData = undefined;
    this.metaDocId = 0;
    this.sourceBytes = 0;
    this.sourceFormat = '';
  }

  /** 记录打开来源（文件名 + 字节数），信息卡显示「格式 · 大小」。新建文档传空名/0。 */
  private rememberSource(name: string, bytes: number): void {
    const dot = name.lastIndexOf('.');
    this.sourceFormat = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    this.sourceBytes = bytes;
    this.metaData = undefined;
    this.metaDocId = 0;
  }

  private toggleInfoCard(): void {
    this.infoOpen = !this.infoOpen;
    if (this.infoOpen && (this.metaData === undefined || this.metaDocId !== this.docId)) {
      this.refreshMetadata();
    }
  }

  private refreshMetadata(): void {
    if (this.docId === 0) {
      this.metaData = undefined;
      return;
    }
    try {
      this.metaData = Engine.metadata(this.docId);
      this.metaDocId = this.docId;
    } catch (err) {
      this.status = '图像信息读取失败：' + this.messageOf(err as Object);
    }
  }

  private metaFormatLabel(): string {
    return this.sourceFormat.length > 0 ? this.sourceFormat.toUpperCase() : '新建文档';
  }

  private metaBytesLabel(): string {
    const bytes = this.sourceBytes;
    if (bytes <= 0) {
      return '—';
    }
    if (bytes >= 1024 * 1024) {
      return (bytes / (1024 * 1024)).toFixed(2) + ' MB';
    }
    if (bytes >= 1024) {
      return Math.round(bytes / 1024).toString() + ' KB';
    }
    return bytes.toString() + ' B';
  }

  private metaInfoFallback(value: string): string {
    return value.length > 0 ? value : '—';
  }

  private exifCameraLabel(): string {
    const e = this.metaData?.exif;
    if (e === undefined) {
      return '—';
    }
    const parts: string[] = [];
    if (e.make.length > 0) {
      parts.push(e.make);
    }
    if (e.model.length > 0 && e.model !== e.make) {
      parts.push(e.model);
    }
    return parts.length > 0 ? parts.join(' ') : '—';
  }

  private exifLensLabel(): string {
    const e = this.metaData?.exif;
    return e !== undefined ? this.metaInfoFallback(e.lens) : '—';
  }

  private exifExposureLabel(): string {
    const e = this.metaData?.exif;
    if (e === undefined || !Number.isFinite(e.exposureTime) || e.exposureTime <= 0) {
      return '—';
    }
    return e.exposureTime >= 1
      ? e.exposureTime.toFixed(1) + ' s'
      : '1/' + Math.round(1 / e.exposureTime).toString() + ' s';
  }

  private exifApertureLabel(): string {
    const e = this.metaData?.exif;
    return e !== undefined && e.fNumber > 0 ? 'f/' + e.fNumber.toFixed(1) : '—';
  }

  private exifIsoLabel(): string {
    const e = this.metaData?.exif;
    return e !== undefined && e.iso > 0 ? 'ISO ' + Math.round(e.iso).toString() : 'ISO —';
  }

  private exifFocalLabel(): string {
    const e = this.metaData?.exif;
    if (e === undefined || !(e.focalLength > 0)) {
      return '焦距 —';
    }
    const base = Math.round(e.focalLength).toString() + ' mm';
    return e.focalLength35mm > 0 ? base + '（等效 ' + Math.round(e.focalLength35mm).toString() + ' mm）' : base;
  }

  private exifDateLabel(): string {
    const e = this.metaData?.exif;
    return e !== undefined ? this.metaInfoFallback(e.dateTaken) : '—';
  }

  private closeDocument(): void {
    this.stopActiveFilter(true);
    this.cmpReleaseState();
    this.renderToken++;
    this.thumbQueueToken++;
    this.thumbToken++;
    this.resetPenDraft();
    this.clearBrushPreview();
    this.resetHistogramState();
    this.resetMetadataState();
    if (this.docId !== 0) {
      Engine.close(this.docId);
      this.docId = 0;
    }
  }

  private beginDocumentReplacement(status: string): number {
    const generation = ++this.documentGeneration;
    this.closeDocument();
    this.resetPanelHistories();
    this.cancelFilterPickCenter();
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
      this.renderTimer = -1;
    }
    this.busy = true;
    this.status = status;
    return generation;
  }

  private isCurrentDocumentLoad(generation: number): boolean {
    return !this.documentClosed && generation === this.documentGeneration;
  }

  private finishDocumentLoad(generation: number): void {
    if (this.isCurrentDocumentLoad(generation)) {
      this.busy = false;
      // C-COMPARE-UI@1 §1：文档装载完成后延迟保存原始快照（打开/示例/新建三个入口共用）。
      this.cmpScheduleSnapshot();
    }
  }

  /**
   * 完整读取一个被系统选择器授予的 URI。
   *
   * 关键点：readSync 只保证「最多」写入 buffer 长度，可能只返回一部分字节
   * （媒体库 content:// 之类的 provider fd 尤其如此）。旧实现忽略返回值，
   * 尾部残留 0 字节，会把截断数据喂给解码器。这里循环读到 EOF，并只返回真正读到的字节。
   */
  private readPickedFile(uri: string): ArrayBuffer {
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    try {
      const stat = fileIo.statSync(file.fd);
      const size = stat.size > 0 ? stat.size : 0;
      if (size > 0) {
        const buffer = new ArrayBuffer(size);
        let offset = 0;
        while (offset < size) {
          const read = fileIo.readSync(file.fd, buffer, { offset: offset, length: size - offset });
          if (read <= 0) {
            // 提前 EOF：文件比 stat 报告的短，截断到已读长度。
            break;
          }
          offset += read;
        }
        return offset === size ? buffer : buffer.slice(0, offset);
      }
      // 长度未知（流式 URI）：按块读完后拼接。
      const chunkSize = 64 * 1024;
      const chunk = new ArrayBuffer(chunkSize);
      const chunks: ArrayBuffer[] = [];
      let total = 0;
      while (true) {
        const read = fileIo.readSync(file.fd, chunk);
        if (read <= 0) {
          break;
        }
        chunks.push(chunk.slice(0, read));
        total += read;
      }
      const out = new Uint8Array(total);
      let pos = 0;
      for (const part of chunks) {
        out.set(new Uint8Array(part), pos);
        pos += part.byteLength;
      }
      return out.buffer;
    } finally {
      fileIo.closeSync(file);
    }
  }

  private async openFile(): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    this.busy = true;
    this.status = '正在读取文件…';
    let generation = this.documentGeneration;
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      // HEIC/HEIF 打开：桥接层已启用纯 Rust heic-rs 解码，选择器同步放行 iPhone 照片后缀。
      options.fileSuffixFilters = ['图片|.png,.jpg,.jpeg,.webp,.bmp,.tif,.tiff,.psd,.psb,.heic,.heif'];
      const uris = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) {
        // 用户取消：恢复空闲状态提示，不要把「正在读取文件…」留在状态栏上。
        this.status = '已取消打开';
        return;
      }
      if (this.documentClosed) {
        return;
      }
      const uri = uris[0];
      const name = uri.substring(uri.lastIndexOf('/') + 1);
      // 先释放旧文档再读文件/导入：手机内存预算下，旧文档的预览缓存/图层缩略图还占着内存时
      // 读大图并解码会拿不到配额而卡住（openSample / newDocument 走的是同一顺序）。
      generation = this.beginDocumentReplacement('正在载入文档…');
      const data = this.readPickedFile(uri);
      const outcome = await Engine.open(name, data);
      if (!this.isCurrentDocumentLoad(generation)) {
        Engine.close(outcome.id);
        return;
      }
      this.docId = outcome.id;
      this.rememberSource(name, data.byteLength);
      this.info = outcome.info;
      // 文档被替换：丢弃裁剪框且不恢复视图快照（R1.5）。
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = 0;
      this.layerOpacity = 100;
      this.adjust = emptyAdjustment();
      this.fxReset();
      // 新文档：编辑分组草稿必须清空（防止上一张图的图层参数残留）。
      this.editReset();
      this.trResetDraft();
      this.cancelStroke();
      this.cancelShape();
      this.resetView();
      this.applyDefaultZoom();
      this.clearAllLayerThumbs();
      this.loadAllLayerThumbs();
      // 新文档：版本号对齐、缓存键与计数清零（R8.3 / R11.2）。
      this.resetRenderCache();
      this.resetRenderStats();
      this.syncDocRevision();
      // 打开文档：画布宽高草稿按新文档尺寸预填一次（C-CANVAS-UI@1 §B）。
      this.syncCanvasDraft();
      // 视图辅助（V2）：回填新文档的参考线（失败静默置空）。
      this.syncGuides();
      await this.refreshPreview();
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      const info = outcome.info;
      this.status = info.width + ' × ' + info.height + ' · ' + info.mode + ' · ' + info.depth;
      if (outcome.warnings.length > 0) {
        promptAction.showToast({ message: outcome.warnings.join('\n'), duration: 4000 });
      }
      this.saveRecentFile(uri);
    } catch (err) {
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = '打开失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '打开失败：' + this.messageOf(err as Object) });
    } finally {
      this.finishDocumentLoad(generation);
    }
  }

  /** 保存最近文档路径（L1 缓存，最多 5 项，按最近访问排序） */
  /** 提取文件名（不含扩展名），用于最近文档列表展示 */
  private getShortName(path: string): string {
    const idx = path.lastIndexOf('/');
    const name = idx >= 0 ? path.substring(idx + 1) : path;
    const extIdx = name.lastIndexOf('.');
    return extIdx > 0 ? name.substring(0, extIdx) : name;
  }

  private saveRecentFile(path: string): void {
    if (path.length === 0) { return; }
    const list = this.recentFiles;
    // 移除已存在的同名文件
    const filtered = list.filter(p => p !== path);
    filtered.unshift(path);
    // 限制最多 5 项
    const recent = filtered.slice(0, 5);
    AppStorage.setOrCreate<string[]>('recentFiles', recent);
    // 持久化到 preferences（服务卡片 onUpdateForm 读取，使 RecentDocsCard 可感知价值）
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_RECENT_FILES, recent);
      store.flush().catch(() => {});
    } catch (err) {}
  }

  /** 打开最近编辑的文档（不弹文件选择器，直接打开最近保存路径） */
  private async openRecent(): Promise<void> {
    if (this.recentFiles.length === 0) {
      this.status = '暂无最近文档';
      return;
    }
    const path = this.recentFiles[0];
    // 由于 HarmonyOS 文件选择器返回临时 URI，此处使用路径直接打开
    // （实际生产需通过系统分享/内容 URI 服务获取稳定访问路径）
    this.saveRecentFile(path);
    this.openFileFromPath(path);
  }

  private async openFileFromPath(path: string): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    this.busy = true;
    this.status = '正在读取最近文档…';
    let generation = this.documentGeneration;
    try {
      const name = path.substring(path.lastIndexOf('/') + 1);
      // 与 openFile 一致：先释放旧文档再读文件/导入，避免手机内存预算下旧文档占着配额导致导入卡住。
      generation = this.beginDocumentReplacement('正在载入最近文档…');
      const data = this.readPickedFile(path);
      const outcome = await Engine.open(name, data);
      if (!this.isCurrentDocumentLoad(generation)) {
        Engine.close(outcome.id);
        return;
      }
      this.docId = outcome.id;
      this.rememberSource(name, data.byteLength);
      this.info = outcome.info;
      if (this.cropMode) { this.cropDiscard(); }
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = 0;
      this.layerOpacity = 100;
      this.adjust = emptyAdjustment();
      this.fxReset();
      this.editReset();
      this.trResetDraft();
      this.cancelStroke();
      this.cancelShape();
      this.resetView();
      this.applyDefaultZoom();
      this.clearAllLayerThumbs();
      this.loadAllLayerThumbs();
      this.resetRenderCache();
      this.resetRenderStats();
      this.syncDocRevision();
      this.syncCanvasDraft();
      this.syncGuides();
      await this.refreshPreview();
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = this.info.width + ' × ' + this.info.height + ' · ' + this.info.mode + ' · ' + this.info.depth;
    } catch (err) {
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = '最近文档打开失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '最近文档打开失败：' + this.messageOf(err as Object) });
    } finally {
      this.finishDocumentLoad(generation);
    }
  }

  private async openSample(): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    const generation = this.beginDocumentReplacement('正在载入示例…');
    try {
      const raw = getContext(this).resourceManager.getRawFileContentSync('sample.jpg');
      const data = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength) as ArrayBuffer;
      const outcome = await Engine.open('sample.jpg', data);
      if (!this.isCurrentDocumentLoad(generation)) {
        Engine.close(outcome.id);
        return;
      }
      this.docId = outcome.id;
      this.rememberSource('sample.jpg', data.byteLength);
      this.info = outcome.info;
      // 文档被替换：丢弃裁剪框且不恢复视图快照（R1.5）。
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = 0;
      this.layerOpacity = 100;
      this.adjust = emptyAdjustment();
      this.fxReset();
      // 新文档：编辑分组草稿必须清空（防止上一张图的图层参数残留）。
      this.editReset();
      this.trResetDraft();
      this.cancelStroke();
      this.cancelShape();
      this.resetView();
      this.applyDefaultZoom();
      this.clearAllLayerThumbs();
      this.loadAllLayerThumbs();
      // 新文档：版本号对齐、缓存键与计数清零（R8.3 / R11.2）。
      this.resetRenderCache();
      this.resetRenderStats();
      this.syncDocRevision();
      // 打开文档：画布宽高草稿按新文档尺寸预填一次（C-CANVAS-UI@1 §B）。
      this.syncCanvasDraft();
      // 视图辅助（V2）：回填示例文档的参考线（失败静默置空）。
      this.syncGuides();
      await this.refreshPreview();
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      const info = outcome.info;
      this.status = info.width + ' × ' + info.height + ' · ' + info.mode + ' · ' + info.depth;
      this.saveRecentFile('sample.jpg');
    } catch (err) {
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = '示例载入失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '示例载入失败：' + this.messageOf(err as Object) });
    } finally {
      this.finishDocumentLoad(generation);
    }
  }

  // 新建空白文档（RGB / 8 位、白色 Background）：装载流程与 openSample 完全一致。
  private async newDocument(): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    const width = Math.round(Number(this.newDocW));
    const height = Math.round(Number(this.newDocH));
    if (width < 1 || height < 1 || width > 16384 || height > 16384) {
      this.status = '新建文档：宽高需在 1–16384 之间';
      return;
    }
    const generation = this.beginDocumentReplacement('正在新建文档…');
    try {
      const outcome = Engine.newDocument(width, height, '未命名');
      this.docId = outcome.id;
      this.persistNewDocSize(width, height);
      this.resetPanelHistories();
      this.rememberSource('', 0);
      this.info = outcome.info;
      // 文档被替换：丢弃裁剪框且不恢复视图快照（R1.5）。
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = 0;
      this.layerOpacity = 100;
      this.adjust = emptyAdjustment();
      this.fxReset();
      this.editReset();
      this.trResetDraft();
      this.cancelStroke();
      this.cancelShape();
      this.resetView();
      this.applyDefaultZoom();
      this.clearAllLayerThumbs();
      this.loadAllLayerThumbs();
      this.resetRenderCache();
      this.resetRenderStats();
      this.syncDocRevision();
      this.syncCanvasDraft();
      // 视图辅助（V2）：新文档参考线为空，仍走一次回填以清理上一张图的叠加层。
      this.syncGuides();
      await this.refreshPreview();
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = '已新建文档 · ' + outcome.info.width + ' × ' + outcome.info.height;
    } catch (err) {
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.status = '新建失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '新建失败：' + this.messageOf(err as Object) });
    } finally {
      this.finishDocumentLoad(generation);
    }
  }

  private resetView(): void {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
  }

  private fitScale(): number {
    const info = this.info;
    if (info === undefined || info.width <= 0 || info.height <= 0 || this.viewportW <= 0 || this.viewportH <= 0) {
      return 0;
    }
    return Math.min(this.viewportW / info.width, this.viewportH / info.height);
  }

  private displayScale(): number {
    const fit = this.fitScale();
    return fit > 0 ? fit * this.zoom : 0;
  }

  private displayLeft(): number {
    const info = this.info;
    if (info === undefined) {
      return 0;
    }
    const scale = this.displayScale();
    const base = (this.viewportW - info.width * scale) / 2 + this.panX;
    return base + this.regionX * scale;
  }

  private displayTop(): number {
    const info = this.info;
    if (info === undefined) {
      return 0;
    }
    const scale = this.displayScale();
    const base = (this.viewportH - info.height * scale) / 2 + this.panY;
    return base + this.regionY * scale;
  }

  private displayWidth(): number {
    const info = this.info;
    if (info === undefined) {
      return 0;
    }
    return (this.usingDetail ? this.regionW : info.width) * this.displayScale();
  }

  private displayHeight(): number {
    const info = this.info;
    if (info === undefined) {
      return 0;
    }
    return (this.usingDetail ? this.regionH : info.height) * this.displayScale();
  }

  private previewFactor(): number {
    const info = this.info;
    if (info === undefined || info.width <= 0 || info.height <= 0 || this.previewPixelW <= 0) {
      return 0;
    }
    return Math.max(this.previewPixelW / info.width, this.previewPixelH / info.height);
  }

  private needsDetail(): boolean {
    const factor = this.previewFactor();
    return factor > 0 && this.displayScale() > factor * 1.02;
  }

  private setZoom(target: number, focusX: number, focusY: number): void {
    const next = Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, target));
    const ratio = next / this.zoom;
    if (Math.abs(ratio - 1) < 0.0001) {
      return;
    }
    const centerX = this.viewportW / 2;
    const centerY = this.viewportH / 2;
    this.panX = (focusX - centerX) * (1 - ratio) + this.panX * ratio;
    this.panY = (focusY - centerY) * (1 - ratio) + this.panY * ratio;
    this.zoom = next;
    this.scheduleDetail();
    this.redrawCanvas();
  }

  private scheduleDetail(): void {
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
    }
    this.renderTimer = setTimeout(() => {
      this.renderTimer = -1;
      this.renderDetail();
    }, DETAIL_DELAY_MS);
  }

  /** PAN-PREFETCH@1：手势中检测可见区是否越出已渲染的 detail tile。 */
  private panLeavesDetailTile(): boolean {
    const info = this.info;
    if (!this.usingDetail || info === undefined || this.detailPixels === undefined || this.detailKey === '') {
      return false;
    }
    const scale = this.displayScale();
    if (scale <= 0) {
      return false;
    }
    const visibleW = this.viewportW / scale;
    const visibleH = this.viewportH / scale;
    const centerX = info.width / 2 - this.panX / scale;
    const centerY = info.height / 2 - this.panY / scale;
    return visibleRectLeavesTile(
      centerX - visibleW / 2, centerY - visibleH / 2,
      centerX + visibleW / 2, centerY + visibleH / 2,
      this.regionX, this.regionY, this.regionW, this.regionH);
  }

  /** PAN-PREFETCH@1：越界时立即调度一次重渲染（0 延迟），一次手势只触发一次。 */
  private prefetchDetailOnPan(): void {
    if (this.panTileMissScheduled || !this.panLeavesDetailTile()) {
      return;
    }
    this.panTileMissScheduled = true;
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
    }
    this.renderTimer = setTimeout(() => {
      this.renderTimer = -1;
      this.renderDetail();
    }, 0);
    this.perf('panPrefetch key=- hit=false calls=' + this.renderCalls + ' ms=0');
  }

  private onViewportChanged(width: number, height: number): void {
    if (Math.abs(this.viewportW - width) < 0.5 && Math.abs(this.viewportH - height) < 0.5) {
      return;
    }
    this.viewportW = width;
    this.viewportH = height;
    this.scheduleDetail();
    this.redrawCanvas();
  }

  private clampDocX(value: number, max: number): number {
    return Math.min(max, Math.max(0, value));
  }

  private renderDetail(): void {
    const info = this.info;
    if (this.docId === 0 || info === undefined || this.viewportW <= 0 || this.viewportH <= 0) {
      return;
    }
    // C-COMPARE-UI@1 §3：对比态挂起细节渲染，防止当前合成覆盖对比画面；退出对比时统一重调度。
    if (this.compareActive) {
      return;
    }
    if (!this.needsDetail()) {
      if (this.usingDetail) {
        this.refreshPreview();
      }
      return;
    }
    const scale = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const visibleW = this.viewportW / scale;
    const visibleH = this.viewportH / scale;
    const centerX = info.width / 2 - this.panX / scale;
    const centerY = info.height / 2 - this.panY / scale;
    // 平移复用（scroll reuse）：detail 区域自带 DETAIL_MARGIN 余量，且 displayLeft/displayTop 依赖
    // panX/panY，因此只要「当前可见区仍完全落在已渲染区域内」且文档版本未变，平移只需改显示偏移，
    // 不必重新渲染、也不必重建 PixelMap。这一步把「平移后必然重渲染一次」变成「余量内零渲染」。
    const visX0: number = centerX - visibleW / 2;
    const visY0: number = centerY - visibleH / 2;
    const visX1: number = centerX + visibleW / 2;
    const visY1: number = centerY + visibleH / 2;
    if (this.usingDetail && this.detailPixels !== undefined && this.detailKey !== '' &&
      this.detailKey.indexOf(this.docRevision + ':') === 0 &&
      visX0 >= this.regionX && visY0 >= this.regionY &&
      visX1 <= this.regionX + this.regionW && visY1 <= this.regionY + this.regionH) {
      this.detailHits++;
      this.perf('renderDetail reuse rev=' + this.docRevision + ' key=' + this.detailKey +
        ' hit=true calls=' + this.renderCalls + ' ms=0 w=' + this.regionW + ' h=' + this.regionH);
      return;
    }
    // 渲染区域按 DETAIL_TILE 网格对齐（R3）：原始区域先向外扩到网格边界，再 clamp 到文档范围，
    // 这样平移/缩放不足一格时区域边界不变，缓存键稳定从而命中既有字节缓存。
    // 顺序必须固定为「先按 tile 外扩 → 再 clamp」：若先 clamp 再对齐，文档边缘处的对齐结果会被裁歪，
    // 同一网格位置会算出不同区域，反而破坏命中。
    // 内存代价：对齐后每边最多多出 DETAIL_TILE-1 = 255 px（宽高各最多 +510 px），且结果必为 256 的整数倍。
    // 典型 1:1 视图可见区 1677×1247，含 DETAIL_MARGIN 后原始区域约 2080×1547（≈3.22M px / 12.3 MiB），
    // 对齐后典型 2304×1792（≈4.13M px / 15.8 MiB），最坏 2560×2048（≈5.24M px / 20.0 MiB），
    // 仍低于 MAX_DETAIL_PIXELS = 8M 上限。
    const baseX0: number = centerX - visibleW * (0.5 + DETAIL_MARGIN);
    const baseY0: number = centerY - visibleH * (0.5 + DETAIL_MARGIN);
    const baseX1: number = centerX + visibleW * (0.5 + DETAIL_MARGIN);
    const baseY1: number = centerY + visibleH * (0.5 + DETAIL_MARGIN);
    const ALIGNER: number = DETAIL_TILE;
    let x0: number = Math.floor(baseX0 / ALIGNER) * ALIGNER;
    let y0: number = Math.floor(baseY0 / ALIGNER) * ALIGNER;
    let x1: number = Math.ceil(baseX1 / ALIGNER) * ALIGNER;
    let y1: number = Math.ceil(baseY1 / ALIGNER) * ALIGNER;
    // 对齐结果可能越出文档边界（负值或超过 width/height），统一收敛回合法区间。
    x0 = this.clampDocX(x0, info.width);
    y0 = this.clampDocX(y0, info.height);
    x1 = this.clampDocX(x1, info.width);
    y1 = this.clampDocX(y1, info.height);
    const regionW: number = x1 - x0;
    const regionH: number = y1 - y0;
    if (regionW <= 0 || regionH <= 0 || regionW * regionH > MAX_DETAIL_PIXELS) {
      return;
    }
    // 缓存键：版本号 + 渲染区域（C-RENDER-API@1 约定）。
    const key = this.docRevision + ':' + x0 + ':' + y0 + ':' + regionW + ':' + regionH;
    const cachedPixels = this.detailPixels;
    // 命中条件：键一致 + 缓存字节仍被持有 + 字节长度与本次区域严格匹配（防御脏缓存）。
    // detailPixels === undefined 时条件自然不成立，直接退化为下面的 miss 重新渲染。
    if (key === this.detailKey && cachedPixels !== undefined && cachedPixels.byteLength === regionW * regionH * 4) {
      // 命中：版本与区域都没变，不再调用引擎（renderCalls 不增，R8.1 / R11.3③）；
      // 但必须用缓存字节重建一张新的 PixelMap——旧的 PixelMap 对象及其共享的字节可能已不可信。
      if (this.debugCacheCheck) {
        // 自检：比对缓存字节与引擎真值，判定差异来自缓存内容还是绘制状态（默认关闭）。
        this.runCacheCheck(cachedPixels, x0, y0, regionW, regionH);
      }
      this.rebuildDetail(key, cachedPixels, x0, y0, regionW, regionH);
      return;
    }
    const token = ++this.renderToken;
    const startedAt = Date.now();
    try {
      // 纯像素接口：返回裸 RGBA8，不再读取 8 字节尺寸头，也不做 slice(8) 拷贝（R10.1）。
      const pixels = Engine.renderPixels(this.docId, x0, y0, regionW, regionH);
      this.renderCalls++;
      const expected = regionW * regionH * 4;
      if (pixels.byteLength !== expected) {
        this.status = '细节渲染失败：像素长度 ' + pixels.byteLength + ' 与 ' + regionW + '×' + regionH + ' 不符';
        this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=false calls=' + this.renderCalls +
          ' ms=' + (Date.now() - startedAt) + ' w=' + regionW + ' h=' + regionH + ' bad=' + pixels.byteLength);
        return;
      }
      const options: image.InitializationOptions = {
        size: { width: regionW, height: regionH },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL
      };
      image.createPixelMap(pixels, options).then((map: image.PixelMap) => {
        if (token !== this.renderToken) {
          this.safeRelease(map);
          return;
        }
        const previous = this.pixelMap;
        // 缓存槽在 PixelMap 提交之前写入，并长期强引用这份字节：
        // PixelMap 与 pixels 零拷贝共享内存，只有 pixels 活着，PixelMap 的内容才可靠。
        this.detailPixels = pixels;
        this.detailKey = key;
        this.pixelMap = map;
        this.displayPixels = pixels;
        this.usingDetail = true;
        this.regionX = x0;
        this.regionY = y0;
        this.regionW = regionW;
        this.regionH = regionH;
        if (previous !== undefined && previous !== map) {
          // 旧显示像素（预览图或上一张细节图）只回收对象本身：其字节源仍由缓存槽或 displayPixels 持有。
          this.safeRelease(previous);
        }
        this.redrawCanvas();
        this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=false calls=' + this.renderCalls +
          ' ms=' + (Date.now() - startedAt) + ' w=' + regionW + ' h=' + regionH);
      });
    } catch (err) {
      this.status = '细节渲染失败：' + this.messageOf(err as Object);
      this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=false calls=' + this.renderCalls +
        ' ms=' + (Date.now() - startedAt) + ' error=true');
    }
  }

  // 命中缓存后只用缓存字节重建 PixelMap：不请求引擎（renderCalls 不增），画面与首次 miss 完全一致（R8.1 / R11.3③）。
  private rebuildDetail(key: string, source: ArrayBuffer, x0: number, y0: number, regionW: number, regionH: number): void {
    // PERF-OPT@1：当前显示的细节 PixelMap 若已属于同一键/同一区域（平移后回到原区域），
    // 直接复用对象，省掉一次异步 createPixelMap；不新增缓存槽，所有权链保持原样。
    if (this.usingDetail && this.pixelMap !== undefined && key === this.detailKey &&
        this.regionX === x0 && this.regionY === y0 && this.regionW === regionW && this.regionH === regionH) {
      this.detailHits++;
      this.displayPixels = source;
      this.redrawCanvas();
      this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.renderCalls +
        ' ms=0 hits=' + this.detailHits + ' w=' + regionW + ' h=' + regionH + ' bytes=' + source.byteLength +
        ' mapReuse=true');
      return;
    }
    const token = ++this.renderToken;
    const options: image.InitializationOptions = {
      size: { width: regionW, height: regionH },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL
    };
    image.createPixelMap(source, options).then((map: image.PixelMap) => {
      if (token !== this.renderToken || key !== this.detailKey) {
        // 期间有更新的渲染请求，或缓存已被失效（revision 变化）：本张作废，避免旧区域/旧内容盖住新画面。
        this.safeRelease(map);
        return;
      }
      const previous = this.pixelMap;
      this.pixelMap = map;
      // source 同时被局部强引用与 detailPixels 槽持有，重建出的 PixelMap 内容可靠。
      this.displayPixels = source;
      this.usingDetail = true;
      this.regionX = x0;
      this.regionY = y0;
      this.regionW = regionW;
      this.regionH = regionH;
      if (previous !== undefined && previous !== map) {
        // 旧显示像素（通常是预览图）只回收对象本身，其字节源仍由 previewPixels / displayPixels 持有。
        this.safeRelease(previous);
      }
      this.detailHits++;
      this.redrawCanvas();
      // 命中口径：引擎零调用，因此 ms=0（该字段度量引擎渲染耗时，不含 PixelMap 重建）。
      // bytes= 为附加诊断字段：确认命中时确实持有与区域等长的缓存字节。
      this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.renderCalls +
        ' ms=0 hits=' + this.detailHits + ' w=' + regionW + ' h=' + regionH + ' bytes=' + source.byteLength);
    }).catch((err: Error) => {
      if (token !== this.renderToken) {
        return;
      }
      // 缓存字节不可用：作废缓存（键 + 字节），下一次调度按 miss 重新渲染，避免反复失败。
      this.detailKey = '';
      this.detailPixels = undefined;
      this.status = '细节渲染失败：' + this.messageOf(err as Object);
      this.perf('renderDetail rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.renderCalls +
        ' ms=0 hits=' + this.detailHits + ' error=true');
    });
  }

  private async refreshPreview(): Promise<void> {
    if (this.docId === 0) {
      return;
    }
    // C-COMPARE-UI@1 §3：对比态挂起预览渲染（rebuildPreview 仅由本方法触达，同样被拦住）。
    if (this.compareActive) {
      return;
    }
    const side = this.isWide ? 2048 : 1280;
    // 缓存键：版本号 + 预览边长（C-RENDER-API@1 约定）。
    const key = this.docRevision + ':' + side;
    const cached = this.previewPixels;
    const cachedBytes = this.previewPixelW * this.previewPixelH * 4;
    // 命中条件：键一致 + 缓存字节仍被持有 + 字节长度与预览尺寸匹配（防御脏缓存）。
    if (key === this.previewKey && cached !== undefined && cachedBytes > 0 && cached.byteLength === cachedBytes) {
      if (this.pixelMap !== undefined && !this.usingDetail && this.displayPixels === cached) {
        // 当前显示的正是这份预览字节：无需任何重建，真正的零开销命中。
        this.previewHits++;
        this.perf('preview rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.previewCalls +
          ' ms=0 hits=' + this.previewHits);
        return;
      }
      // 缓存有效但当前显示的是细节图：同样不请求引擎，用缓存字节重建一张预览 PixelMap。
      await this.rebuildPreview(key, cached);
      return;
    }
    const token = ++this.renderToken;
    const startedAt = Date.now();
    try {
      const bytes = Engine.preview(this.docId, side);
      this.previewCalls++;
      const view = new DataView(bytes);
      const width = view.getUint32(0, true);
      const height = view.getUint32(4, true);
      if (width === 0 || height === 0) {
        return;
      }
      const options: image.InitializationOptions = {
        size: { width: width, height: height },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL
      };
      // slice(8) 跳过 8 字节尺寸头并产生一次独立拷贝：拷贝出的字节由 previewPixels 长期持有，
      // 保证 PixelMap 背后的预览内存不被 GC 回收（与 detail 路径同一所有权模型）。
      const pixels: ArrayBuffer = bytes.slice(8);
      const next = await image.createPixelMap(pixels, options);
      if (token !== this.renderToken) {
        this.safeRelease(next);
        return;
      }
      const previous = this.pixelMap;
      // 细节像素已由 detailPixels 槽持有，切回预览时只需回收旧的细节 PixelMap 对象本身，不再做转存。
      this.previewPixels = pixels;
      this.previewKey = key;
      this.pixelMap = next;
      this.displayPixels = pixels;
      this.usingDetail = false;
      this.regionX = 0;
      this.regionY = 0;
      this.regionW = width;
      this.regionH = height;
      this.previewPixelW = width;
      this.previewPixelH = height;
      if (previous !== undefined && previous !== next) {
        this.safeRelease(previous);
      }
      this.syncSelection();
      this.perf('preview rev=' + this.docRevision + ' key=' + key + ' hit=false calls=' + this.previewCalls +
        ' ms=' + (Date.now() - startedAt));
      // 仅在确实需要细节时调度，避免“预览 → 调度 → 不满足 → 再次预览”的循环（R7.2）。
      if (this.needsDetail()) {
        this.scheduleDetail();
      }
    } catch (err) {
      if (token !== this.renderToken) {
        return;
      }
      this.status = '预览渲染失败：' + this.messageOf(err as Object);
      this.perf('preview rev=' + this.docRevision + ' key=' + key + ' hit=false calls=' + this.previewCalls +
        ' ms=' + (Date.now() - startedAt) + ' error=true');
    }
  }

  // ============ 原图对比（C-COMPARE-UI@1） ============
  // §1 快照：文档装载完成 500ms 后保存一次「打开时的整画布合成」（renderPixels 只读，不改文档）。
  // §2 进入：按住「对比」按钮 → 显示几何（displayWidth/displayLeft/displayTop）不变，仅替换 Image 内容；
  //    detail 模式裁剪输出与当前可见区同尺寸（快照按文档原点对齐求交，交集外透明），preview 模式整图显示。
  // §3 挂起：compareActive 期间 renderDetail/refreshPreview 早退、renderToken 作废在途回调；
  //    退出时 scheduleDetail 统一恢复当前合成。
  // §4 释放：closeDocument / aboutToDisappear（经 beginDocumentReplacement → closeDocument）统一回收。

  private cmpScheduleSnapshot(): void {
    if (this.compareTimer !== -1) {
      clearTimeout(this.compareTimer);
    }
    this.compareTimer = setTimeout(() => {
      this.compareTimer = -1;
      this.cmpPrepareSnapshot();
    }, COMPARE_SNAPSHOT_DELAY_MS);
  }

  private cmpPrepareSnapshot(): void {
    const info = this.info;
    if (this.docId === 0 || info === undefined || this.documentClosed || this.compareActive) {
      return;
    }
    const startedAt = Date.now();
    const head = 'cmpSnapshot rev=' + this.docRevision + ' w=' + info.width + ' h=' + info.height;
    if (info.width * info.height > COMPARE_MAX_PIXELS) {
      this.originalPixels = undefined;
      this.originalW = 0;
      this.originalH = 0;
      this.compareReady = false;
      this.perf(head + ' ms=' + (Date.now() - startedAt) + ' ok=false big=true');
      return;
    }
    try {
      const pixels = Engine.renderPixels(this.docId, 0, 0, info.width, info.height);
      if (pixels.byteLength !== info.width * info.height * 4) {
        this.originalPixels = undefined;
        this.originalW = 0;
        this.originalH = 0;
        this.compareReady = false;
        this.perf(head + ' ms=' + (Date.now() - startedAt) + ' ok=false bad=' + pixels.byteLength);
        return;
      }
      this.originalPixels = pixels;
      this.originalW = info.width;
      this.originalH = info.height;
      this.compareReady = true;
      this.perf(head + ' ms=' + (Date.now() - startedAt) + ' ok=true bytes=' + pixels.byteLength);
    } catch (err) {
      this.originalPixels = undefined;
      this.originalW = 0;
      this.originalH = 0;
      this.compareReady = false;
      this.perf(head + ' ms=' + (Date.now() - startedAt) + ' ok=false error=true');
    }
  }

  private cmpEnter(): void {
    const info = this.info;
    if (this.docId === 0 || info === undefined || this.busy || this.compareActive ||
      this.originalPixels === undefined || this.originalW <= 0 || this.originalH <= 0) {
      return;
    }
    if (this.drawing || this.selecting || this.shaping || this.movingLayer) {
      return;
    }
    // 作废在途渲染：renderToken++ 让 pending 的 createPixelMap 回调自弃；清掉待触发的细节渲染。
    this.renderToken++;
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
      this.renderTimer = -1;
    }
    const seq = ++this.compareSeq;
    const startedAt = Date.now();
    const snap = this.originalPixels;
    const usingDetail = this.usingDetail;
    const outW = usingDetail ? this.regionW : this.originalW;
    const outH = usingDetail ? this.regionH : this.originalH;
    let out: ArrayBuffer;
    if (usingDetail) {
      if (outW <= 0 || outH <= 0) {
        return;
      }
      // 输出 = 当前可见区域（regionX/Y/W/H 文档坐标）。快照按文档原点 (0,0) 对齐求交，交集外保持透明。
      out = new ArrayBuffer(outW * outH * 4);
      const x0 = Math.max(0, this.regionX);
      const y0 = Math.max(0, this.regionY);
      const x1 = Math.min(this.originalW, this.regionX + outW);
      const y1 = Math.min(this.originalH, this.regionY + outH);
      if (x1 > x0 && y1 > y0) {
        const src = new Uint8Array(snap);
        const dst = new Uint8Array(out);
        const copyW = (x1 - x0) * 4;
        for (let row = y0; row < y1; row++) {
          const srcOff = (row * this.originalW + x0) * 4;
          const dstOff = ((row - this.regionY) * outW + (x0 - this.regionX)) * 4;
          dst.set(src.subarray(srcOff, srcOff + copyW), dstOff);
        }
      }
      this.comparePixels = out;
    } else {
      // preview 模式：零拷贝直接用快照字节建图（originalPixels 长期持有，无需独立槽）。
      this.comparePixels = undefined;
      out = snap;
    }
    const options: image.InitializationOptions = {
      size: { width: outW, height: outH },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL
    };
    this.savedPixelMap = this.pixelMap;
    this.compareActive = true;
    image.createPixelMap(out, options).then((map: image.PixelMap) => {
      if (seq !== this.compareSeq || !this.compareActive) {
        this.safeRelease(map);
        return;
      }
      this.comparePixelMap = map;
      this.compareFit = usingDetail ||
        (this.originalW === info.width && this.originalH === info.height) ? ImageFit.Fill : ImageFit.Contain;
      this.pixelMap = map;
      this.status = '对比中：显示打开时的原图（松开恢复）';
      this.perf('compare enter rev=' + this.docRevision + ' w=' + outW + ' h=' + outH +
        ' ms=' + (Date.now() - startedAt) + ' detail=' + (usingDetail ? 'true' : 'false'));
    }).catch((err: Error) => {
      if (seq !== this.compareSeq) {
        return;
      }
      this.compareActive = false;
      this.savedPixelMap = undefined;
      this.comparePixels = undefined;
      this.status = '对比失败：' + this.messageOf(err as Object);
      this.perf('compare enter rev=' + this.docRevision + ' w=' + outW + ' h=' + outH +
        ' ms=' + (Date.now() - startedAt) + ' error=true');
    });
  }

  private cmpExit(): void {
    if (!this.compareActive) {
      return;
    }
    this.compareSeq++;
    this.compareActive = false;
    const info = this.info;
    this.status = info !== undefined
      ? info.width + ' × ' + info.height + ' · ' + info.mode + ' · ' + info.depth
      : '';
    const saved = this.savedPixelMap;
    this.savedPixelMap = undefined;
    if (saved !== undefined && this.pixelMap !== saved) {
      const stale = this.pixelMap;
      this.pixelMap = saved;
      if (stale !== undefined && stale !== saved) {
        // 只回收对比 PixelMap 对象本身：其字节源由 comparePixels / originalPixels 持有。
        this.safeRelease(stale);
      }
    }
    this.comparePixelMap = undefined;
    this.comparePixels = undefined;
    this.compareFit = ImageFit.Fill;
    this.scheduleDetail();
    this.redrawCanvas();
    this.perf('compare exit rev=' + this.docRevision + ' ms=0');
  }

  private cmpReleaseState(): void {
    if (this.compareTimer !== -1) {
      clearTimeout(this.compareTimer);
      this.compareTimer = -1;
    }
    this.compareSeq++;
    this.compareActive = false;
    this.compareReady = false;
    this.compareFit = ImageFit.Fill;
    if (this.comparePixelMap !== undefined) {
      this.safeRelease(this.comparePixelMap);
      this.comparePixelMap = undefined;
    }
    this.savedPixelMap = undefined;
    this.comparePixels = undefined;
    this.originalPixels = undefined;
    this.originalW = 0;
    this.originalH = 0;
  }

  // 预览缓存命中但当前显示的是细节图时：用缓存字节重建预览 PixelMap（不请求引擎）。
  private async rebuildPreview(key: string, source: ArrayBuffer): Promise<void> {
    const width = this.previewPixelW;
    const height = this.previewPixelH;
    const token = ++this.renderToken;
    const options: image.InitializationOptions = {
      size: { width: width, height: height },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL
    };
    try {
      const map = await image.createPixelMap(source, options);
      if (token !== this.renderToken || key !== this.previewKey) {
        // 期间有更新的渲染请求，或预览缓存已被失效：本张作废，避免旧内容盖住新画面。
        this.safeRelease(map);
        return;
      }
      const previous = this.pixelMap;
      this.pixelMap = map;
      this.displayPixels = source;
      this.usingDetail = false;
      this.regionX = 0;
      this.regionY = 0;
      this.regionW = width;
      this.regionH = height;
      if (previous !== undefined && previous !== map) {
        // 旧的细节 PixelMap 对象回收；它的字节仍由 detailPixels 槽持有，下次 1:1 命中可继续重建。
        this.safeRelease(previous);
      }
      this.previewHits++;
      this.syncSelection();
      this.perf('preview rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.previewCalls +
        ' ms=0 hits=' + this.previewHits);
      if (this.needsDetail()) {
        this.scheduleDetail();
      }
    } catch (err) {
      if (token !== this.renderToken) {
        return;
      }
      // 缓存字节不可用：作废预览缓存，下一次按 miss 重新请求引擎。
      this.previewKey = '';
      this.previewPixels = undefined;
      this.status = '预览渲染失败：' + this.messageOf(err as Object);
      this.perf('preview rev=' + this.docRevision + ' key=' + key + ' hit=true calls=' + this.previewCalls +
        ' ms=0 hits=' + this.previewHits + ' error=true');
    }
  }

  private async afterEdit(): Promise<void> {
    if (this.docId === 0) {
      return;
    }
    this.editCalls++;
    let revision = this.docRevision;
    try {
      revision = Engine.revision(this.docId);
    } catch (err) {
      this.status = this.messageOf(err as Object);
      return;
    }
    if (revision === this.docRevision && this.info !== undefined) {
      // 版本号未变化（失败操作/重复提交）：跳过元数据拉取与渲染（R9.2）。
      this.perf('afterEdit rev=' + revision + ' key=- hit=true calls=' + this.editCalls + ' ms=0 skip=true');
      return;
    }
    try {
      const info = Engine.info(this.docId);
      // 元数据成功后才提交版本号，避免 info 失败时版本号与界面状态错位。
      this.docRevision = revision;
      // 版本变化后旧的细节字节不再匹配任何键：清键并释放细节缓存槽（R8.2）。
      // 预览缓存键自带 revision 前缀，天然失效，这里不动；正在显示的旧像素由 displayPixels 继续保活。
      this.detailKey = '';
      this.detailPixels = undefined;
      this.info = info;
      this.layers = flattenLayers(info.layers, 0);
    } catch (err) {
      this.status = this.messageOf(err as Object);
      return;
    }
    const startedAt = Date.now();
    const detailNeeded = this.needsDetail();
    if (detailNeeded) {
      // 单路径渲染：需要细节时只调度细节，不与预览叠加（R7.2）。
      this.scheduleDetail();
    } else {
      await this.refreshPreview();
    }
    this.perf('afterEdit rev=' + revision + ' key=- hit=false calls=' + this.editCalls +
      ' ms=' + (Date.now() - startedAt) + ' detail=' + detailNeeded);
    // 文档已刷新：按当前选中层回填蒙版状态（C-MASK-UI@1 §D.2，必须在 info/layers 更新之后）。
    if (this.selectedLayerId !== 0 && this.maskSupported()) {
      this.loadMask(this.selectedLayerId);
    }
    this.scheduleThumbRefresh();
    // 每次成功编辑后同步历史面板（只读标签，不额外触发渲染）。
    this.loadHistory();
    this.scheduleHistogram();
    // 信息卡展开时同步刷新（裁切/旋转会改变尺寸）；同步小 JSON，不阻塞。
    if (this.infoOpen) {
      this.refreshMetadata();
    }
  }

  // 直方图（GIMP/Krita/darktable 标配）：异步条带合成，打开卡片或编辑后 debounce 刷新。
  // 计算成本随画布面积增长，只读操作不产生 revision；文档/版本未变时直接复用上次结果。
  private scheduleHistogram(): void {
    if (!this.histOpen || this.docId === 0) {
      return;
    }
    if (this.histTimer !== -1) {
      clearTimeout(this.histTimer);
    }
    this.histTimer = setTimeout(() => {
      this.histTimer = -1;
      if (this.histOpen && this.docId !== 0) {
        this.refreshHistogram();
      }
    }, 500);
  }

  private async refreshHistogram(): Promise<void> {
    if (this.docId === 0) {
      this.histData = undefined;
      return;
    }
    const docId = this.docId;
    const revision = this.docRevision;
    if (this.histDocId === docId && this.histRevision === revision && this.histData !== undefined) {
      this.drawHistogram();
      return;
    }
    const token = ++this.histToken;
    this.histBusy = true;
    try {
      const data = await Engine.histogram(docId);
      if (token !== this.histToken || this.docId !== docId || revision !== this.docRevision) {
        return;
      }
      this.histData = data;
      this.histDocId = docId;
      this.histRevision = revision;
      this.drawHistogram();
    } catch (err) {
      if (token === this.histToken && this.docId === docId && revision === this.docRevision) {
        this.status = '直方图失败：' + this.messageOf(err as Object);
      }
    } finally {
      if (token === this.histToken) {
        this.histBusy = false;
      }
    }
  }

  private toggleHistogram(): void {
    this.histOpen = !this.histOpen;
    if (!this.histOpen) {
      return;
    }
    if (this.histData === undefined || this.histRevision !== this.docRevision || this.histDocId !== this.docId) {
      this.refreshHistogram();
    } else {
      this.drawHistogram();
    }
  }

  private drawHistogram(): void {
    const ctx = this.histCtx;
    const w = ctx.width > 0 ? ctx.width : 300;
    const h = ctx.height > 0 ? ctx.height : 92;
    ctx.globalAlpha = 1;
    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = '#0b0d12';
    ctx.fillRect(0, 0, w, h);
    ctx.strokeStyle = '#2a2f3a';
    ctx.lineWidth = 1;
    for (let i = 1; i < 4; i++) {
      const x = w * i / 4;
      ctx.beginPath();
      ctx.moveTo(x, 0);
      ctx.lineTo(x, h);
      ctx.stroke();
    }
    const data = this.histData;
    if (data === undefined || data.rgb.length < 3) {
      return;
    }
    let peak = 1;
    for (const channel of data.rgb) {
      for (const count of channel) {
        peak = Math.max(peak, count);
      }
    }
    const colors: string[] = ['#ff5c5c', '#5cff8c', '#5c9dff'];
    const logPeak = Math.log(1 + peak);
    for (let c = 0; c < 3; c++) {
      const channel = data.rgb[c];
      if (channel.length < 256) {
        continue;
      }
      ctx.beginPath();
      ctx.moveTo(0, h);
      for (let i = 0; i < 256; i++) {
        const value = Math.log(1 + channel[i]) / logPeak;
        const x = w * i / 255;
        const y = h - Math.max(0, Math.min(1, value)) * (h - 4);
        ctx.lineTo(x, y);
      }
      ctx.lineTo(w, h);
      ctx.closePath();
      ctx.globalAlpha = 0.24;
      ctx.fillStyle = colors[c];
      ctx.fill();
      ctx.globalAlpha = 0.9;
      ctx.strokeStyle = colors[c];
      ctx.lineWidth = 1;
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
  }

  // 历史记录只读刷新：失败静默（历史面板不是主流程，不能因它中断编辑反馈）。
  private loadHistory(): void {
    if (this.docId === 0) {
      this.historyUndo = [];
      this.historyRedo = [];
      return;
    }
    try {
      const labels = Engine.history(this.docId);
      this.historyUndo = labels.undo;
      this.historyRedo = labels.redo;
    } catch (err) {
      this.historyUndo = [];
      this.historyRedo = [];
    }
  }

  // 历史跳转：index 是列表中的序号（0 = 最近一步），实际跳转步数为 index + 1。
  // 复用 undo()/redo() 的文档替换流程：清缓存、重置选中/草稿、回填画布尺寸、刷新历史。
  private async jumpHistory(kind: string, index: number): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    this.stopActiveFilter(true);
    this.resetPanelHistories();
    this.cancelFilterPickCenter();
    const steps = index + 1;
    try {
      const jump = kind === 'undo'
        ? Engine.undoSteps(this.docId, steps)
        : Engine.redoSteps(this.docId, steps);
      this.syncDocRevision();
      this.resetRenderCache();
      this.info = jump.info;
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(jump.info.layers, 0);
      this.selectedLayerId = 0;
      this.adjust = emptyAdjustment();
      this.cancelToneEdit('levels');
      this.cancelToneEdit('curves');
      this.fxCancelSliderEdit();
      this.editReset();
      this.maskReset();
      await this.refreshPreview();
      this.syncSelection();
      this.syncCanvasDraft();
      this.loadHistory();
      this.scheduleHistogram();
      if (this.infoOpen) {
        this.refreshMetadata();
      }
      this.status = (kind === 'undo' ? '已撤销 ' : '已重做 ') + jump.steps + ' 步';
    } catch (err) {
      this.status = '历史跳转失败：' + this.messageOf(err as Object);
    }
  }

  /** CMP-SELECT@1：选区扩展/收缩/边界，复用共享 amount 与羽化值。 */
  private applySelectionMorph(op: 'expand' | 'contract' | 'border'): void {
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    try {
      const info = Engine.selectionInfo(this.docId);
      if (!info.active) {
        promptAction.showToast({ message: '请先创建一个选区' });
        return;
      }
      const result = Engine.selectionMorph(this.docId, op, this.selectionMorphAmount, this.selectionFeather);
      this.afterEdit();
      this.status = '选区' + (op === 'expand' ? '扩展' : op === 'contract' ? '收缩' : '边界') +
        ' ' + Math.round(this.selectionMorphAmount) + 'px → [' +
        Math.round(result.x0) + ',' + Math.round(result.y0) + ' · ' +
        Math.round(result.x1) + ',' + Math.round(result.y1) + ']';
    } catch (err) {
      this.status = '选区变换失败：' + this.messageOf(err as Object);
    }
  }

  private selectTool(tool: string): void {
    if (this.tool === 'pen' && tool !== 'pen') {
      this.penCancel();
    }
    // BUGFIX(TOOL-CLEAN@1)：文字草稿坐标未清理，若 Up 在没有新 Down 的情况下到达，
    // 会在旧坐标落字（幽灵文字）；切工具时统一复位。
    this.textMultiTouch = false;
    this.textTapX = 0;
    this.textTapY = 0;
    // CMP-193@2：十字定位属于临时画布态，切工具必须退出，避免后续落笔被吞。
    this.cancelFilterPickCenter();
    // 待执行的细节渲染定时器随工具切换取消，避免旧视图的渲染在新工具下落地。
    if (this.renderTimer !== -1) {
      clearTimeout(this.renderTimer);
      this.renderTimer = -1;
    }
    // 裁剪模式是画布态：切工具视为放弃裁剪（R1.6），退出后再按既有语义切换。
    if (this.cropMode) {
      this.cropCancel();
    }
    // 变换模式同为画布态：切工具视为放弃变换（丢弃预览、不写文档）。
    if (this.trMode) {
      this.trCancel();
    }
    this.cancelMove();
    this.tool = tool;
    if (tool === 'pan') {
      this.cancelStroke();
      this.cancelSelect();
      this.cancelShape();
      this.status = '移动工具：单指拖动平移，双指缩放';
    } else if (tool === 'brush') {
      this.cancelSelect();
      this.cancelShape();
      this.status = '画笔：单指在画布上绘制，双指缩放';
    } else if (tool === 'select') {
      this.cancelStroke();
      this.cancelShape();
      this.status = '选区：单指拖拽创建选区，双指缩放；画笔与滤镜受选区限制';
    } else if (tool === 'shape') {
      this.cancelStroke();
      this.cancelSelect();
      this.status = '形状：拖拽创建' + this.shapeLabel() + '，双指缩放';
    } else if (tool === 'text') {
      this.cancelStroke();
      this.cancelSelect();
      this.cancelShape();
      this.status = '文字：点击画布放置文字，双指缩放';
    } else if (tool === 'pen') {
      this.cancelStroke();
      this.cancelSelect();
      this.cancelShape();
      this.resetPenDraft();
      this.status = '钢笔：点击画布放锚点；按住拖拽出平滑控制柄；Esc 取消';
    } else if (tool === 'move') {
      // 移动工具：不落笔、不建选区、不建形状；提示当前是否具备可移动的选中图层（R3.3 / R3.4）。
      this.cancelStroke();
      this.cancelSelect();
      this.cancelShape();
      this.status = this.editMoverHint();
    } else if (tool === 'picker') {
      // 吸管不改文档：只取消进行中的笔画/选区/形状草稿，取色结果写入画笔颜色。
      this.cancelStroke();
      this.cancelSelect();
      this.cancelShape();
      this.cancelMove();
      this.status = '吸管：点击画布取色，写入画笔颜色';
    } else {
      this.cancelSelect();
      this.cancelShape();
      this.status = this.selectedLayerId === 0 ? '橡皮：请先在图层列表选中像素图层' : '橡皮：单指擦除，双指缩放';
    }
  }

  private hexToRgba(hex: string): number[] {
    const value = parseInt(hex.substring(1), 16);
    const r = ((value >> 16) & 255) / 255;
    const g = ((value >> 8) & 255) / 255;
    const b = (value & 255) / 255;
    // The engine's colour arrays reach the raster pipeline as BGR on HarmonyOS.
    return [b, g, r, 1];
  }

  // 吸管（GIMP/Krita/ImageToolbox 标配）：从合成结果取 1×1 像素，写入画笔色并记入最近颜色。
  // 1×1 渲染只合成该像素，点击频率低，不进入渲染调度链。
  private pickColorAt(screenX: number, screenY: number): void {
    const info = this.info;
    if (this.docId === 0 || info === undefined) {
      this.status = '吸管：请先打开图片';
      return;
    }
    const x = Math.floor(this.screenToDocX(screenX));
    const y = Math.floor(this.screenToDocY(screenY));
    if (x < 0 || y < 0 || x >= info.width || y >= info.height) {
      this.status = '吸管：取色点不在画布内';
      return;
    }
    try {
      const bytes = new Uint8Array(Engine.renderPixels(this.docId, x, y, 1, 1));
      if (bytes.length < 4) {
        this.status = '吸管：引擎未返回像素';
        return;
      }
      const hex = '#' + this.byteHex(bytes[0]) + this.byteHex(bytes[1]) + this.byteHex(bytes[2]);
      this.brushColor = hex;
      this.pushRecentColor(hex);
      const alpha = bytes[3];
      this.status = '吸管：' + hex.toUpperCase() + (alpha < 255 ? '（半透明 A=' + alpha + '）' : '');
    } catch (err) {
      this.status = '吸管失败：' + this.messageOf(err as Object);
    }
  }

  private byteHex(value: number): string {
    const clamped = Math.max(0, Math.min(255, Math.round(value)));
    return clamped < 16 ? '0' + clamped.toString(16) : clamped.toString(16);
  }

  private pushRecentColor(hex: string): void {
    const lower = hex.toLowerCase();
    const next: string[] = [lower];
    for (const color of this.recentColors) {
      if (color.toLowerCase() !== lower && next.length < RECENT_COLOR_LIMIT) {
        next.push(color);
      }
    }
    this.recentColors = next;
  }

  private clearBrushPreview(): void {
    try {
      this.brushCtx.clearRect(0, 0, this.viewportW, this.viewportH);
    } catch (err) {
      // The canvas may not be ready yet.
    }
    this.previewDot = false;
    this.previewDirtyW = 0;
    this.previewDirtyH = 0;
  }

  // ──────────────────────────────────────────────────────────────────────
  // A1 矢量绘图：钢笔工具方法（1.2.0）
  // ──────────────────────────────────────────────────────────────────────
  private resetPenDraft(): void {
    this.penPathSubpaths = [];
    this.penPathKnots = [];
    this.penActiveSubpath = -1;
    this.penPendingKnot = -1;
    this.penDraggingCtrl = false;
    this.penCtrlKnotIndex = -1;
    this.penCtrlSide = 'out';
    this.penPathLayerId = 0;
  }

  private penStart(documentId: number): void {
    if (documentId === 0) {
      this.status = '钢笔：请先打开一张图片';
      return;
    }
    try {
      const outcome = Engine.vectorPathCreate(documentId, JSON.stringify({}));
      this.penPathSubpaths = [0];
      this.penPathKnots = [];
      this.penActiveSubpath = 0;
      this.penPendingKnot = -1;
      this.penDraggingCtrl = false;
      this.penCtrlKnotIndex = -1;
      this.penCtrlSide = 'out';
      this.penPathLayerId = outcome.layerId;
      this.status = '钢笔：点击画布放锚点；按住拖拽出平滑控制柄；Esc 取消';
      // 栅格化空路径，生成一张透明底层
      Engine.vectorPathRasterize(documentId, JSON.stringify({ layerId: outcome.layerId }));
    } catch (err) {
      this.status = '钢笔创建失败：' + this.messageOf(err as Object);
    }
  }

  private penAddKnot(documentId: number, x: number, y: number, isSmooth: boolean): void {
    if (documentId === 0) { return; }
    // R-PEN-MULTI@1：上一笔已提交（penPathLayerId 已归零）时，直接为新一笔重建路径图层，
    // 避免带着 layerId 0 去调 vectorPathEdit（真机报「layer 0 not found」）。
    if (this.penPathLayerId === 0) {
      this.penStart(documentId);
    }
    // 若 knots 为空，先初始化 subpath 结构
    if (this.penPathSubpaths.length === 0 || this.penPathKnots.length === 0) {
      this.penActiveSubpath = 0;
      this.penPathSubpaths = [0];
    }
    const knots = this.penPathKnots;
    const newIdx = knots.length / 7;
    this.penPathSubpaths[this.penActiveSubpath] = newIdx;
    this.penPathKnots.push(x, y, x, y, x, y, isSmooth ? 1 : 0);
    const params = JSON.stringify({
      op: 'addAnchor',
      layerId: this.penPathLayerId,
      subpathIndex: this.penActiveSubpath,
      knotIndex: newIdx,
      anchor: [x, y]
    });
    try {
      Engine.vectorPathEdit(documentId, params);
      this.penPendingKnot = -1;
      this.redrawCanvas();
    } catch (err) {
      this.status = '钢笔添加锚点失败：' + this.messageOf(err as Object);
    }
  }

  private penSetCtrlKnot(documentId: number, knotIndex: number, side: string): void {
    if (documentId === 0 || !this.penDraggingCtrl) { return; }
    const knots = this.penPathKnots;
    const idx = knotIndex * 7 + (side === 'in' ? 2 : 4);
    if (idx + 2 >= knots.length) { return; }
    const x = knots[idx];
    const y = knots[idx + 1];
    const params = JSON.stringify({
      op: 'setCtrl',
      // R-PEN-MULTI@1：控制柄属于钢笔草稿图层，不是当前选中图层（此前误用
      // selectedLayerId，真机上会命中像素层报「layer is not a vector/shape layer」）。
      layerId: this.penPathLayerId,
      subpathIndex: 0,
      knotIndex,
      inCtrl: side === 'in' ? [x, y] : this.penPathKnots[knotIndex * 7],
      outCtrl: side === 'out' ? [x, y] : this.penPathKnots[knotIndex * 7 + 3]
    });
    try {
      Engine.vectorPathEdit(documentId, params);
      this.redrawCanvas();
    } catch (err) {
      this.status = '钢笔设置控制柄失败：' + this.messageOf(err as Object);
    }
  }

  private async penCommit(documentId: number): Promise<void> {
    if (documentId === 0 || this.penPathLayerId === 0) { return; }
    const knots = this.penPathKnots;
    if (knots.length === 0) { return; }
    // 路径数据已在每次 penAddKnot 时通过 vectorPathEdit 提交到引擎；
    // 这里只做一次最终栅格化，刷新预览并归零路径状态。
    try {
      Engine.vectorPathRasterize(documentId, JSON.stringify({ layerId: this.penPathLayerId }));
      const committedLayerId = this.penPathLayerId;
      this.resetPenDraft();
      await this.afterEdit();
      const row = this.layerRowById(committedLayerId);
      if (row !== undefined) {
        this.selectLayer(row);
      }
      this.status = '钢笔：路径已完成（已选中路径图层，可转选区）';
    } catch (err) {
      this.status = '钢笔提交失败：' + this.messageOf(err as Object);
    }
  }

  private async penCancel(): Promise<void> {
    const documentId = this.docId;
    const layerId = this.penPathLayerId;
    this.resetPenDraft();
    this.clearBrushPreview();
    if (documentId === 0 || layerId === 0) {
      this.status = '钢笔：已取消';
      return;
    }
    try {
      Engine.deleteLayer(documentId, layerId);
      await this.afterEdit();
      this.status = '钢笔：已取消';
    } catch (err) {
      this.status = '钢笔取消失败：' + this.messageOf(err as Object);
    }
  }

  // 把当前选中的矢量图层路径转成选区（D1，可继续用画笔/滤镜编辑）。
  private async penPathToSelection(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0 || this.selectedLayerKind() !== 'Shape') {
      return;
    }
    const layerId = this.selectedLayerId;
    try {
      const beforeRev = Engine.revision(this.docId);
      const sel = Engine.vectorPathToSelection(this.docId, layerId, 'replace', 0);
      await this.afterEdit();
      this.status = '路径已转选区：' + (sel.active ? '有效' : '空') +
        ' rev=' + beforeRev + '->' + Engine.revision(this.docId);
    } catch (err) {
      this.status = '路径转选区失败：' + this.messageOf(err as Object);
    }
  }

  private clearPreviewDirty(): void {
    if (this.previewDirtyW <= 0 || this.previewDirtyH <= 0) {
      return;
    }
    try {
      this.brushCtx.clearRect(
        this.previewDirtyX - 6,
        this.previewDirtyY - 6,
        this.previewDirtyW + 12,
        this.previewDirtyH + 12
      );
    } catch (err) {
      // The canvas may not be ready yet.
    }
    this.previewDirtyW = 0;
    this.previewDirtyH = 0;
  }

  private markPreviewDirty(x: number, y: number, w: number, h: number): void {
    this.previewDirtyX = x;
    this.previewDirtyY = y;
    this.previewDirtyW = Math.max(0, w);
    this.previewDirtyH = Math.max(0, h);
  }

  private beginStroke(x: number, y: number): void {
    if (this.docId === 0 || this.info === undefined || this.displayScale() <= 0) {
      return;
    }
    this.clearBrushPreview();
    this.strokePoints = [];
    this.strokeStartMs = Date.now();
    this.drawing = true;
    this.appendStroke(x, y);
  }

  private appendStroke(x: number, y: number): void {
    const info = this.info;
    const scale = this.displayScale();
    if (info === undefined || scale <= 0) {
      return;
    }
    const docX = (x - this.displayLeft()) / scale + this.regionX;
    const docY = (y - this.displayTop()) / scale + this.regionY;
    if (docX < 0 || docY < 0 || docX > info.width || docY > info.height) {
      return;
    }
    const points = this.strokePoints;
    if (points.length > 0) {
      const last = points[points.length - 1];
      const dx = docX - last.x;
      const dy = docY - last.y;
      if (dx * dx + dy * dy < 2.0) {
        return;
      }
    }
    points.push({ x: docX, y: docY, pressure: 1, time: Date.now() - this.strokeStartMs });
    this.drawBrushPreview(x, y);
  }

  private drawBrushPreview(x: number, y: number): void {
    const radius = Math.max(0.5, this.brushSize * this.displayScale() / 2);
    const color = this.tool === 'eraser' ? 'rgba(255, 120, 120, 0.45)' : this.brushColor;
    const ctx = this.brushCtx;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.lineWidth = radius * 2;
    ctx.strokeStyle = color;
    ctx.fillStyle = color;
    if (!this.previewDot) {
      ctx.beginPath();
      ctx.arc(x, y, radius, 0, Math.PI * 2);
      ctx.fill();
      this.previewDot = true;
    } else {
      ctx.beginPath();
      ctx.moveTo(this.lastScreenX, this.lastScreenY);
      ctx.lineTo(x, y);
      ctx.stroke();
    }
    this.lastScreenX = x;
    this.lastScreenY = y;
  }

  private cancelStroke(): void {
    this.drawing = false;
    this.strokePoints = [];
    this.clearBrushPreview();
  }

  private async endStroke(): Promise<void> {
    if (!this.drawing) {
      return;
    }
    this.drawing = false;
    const points = this.strokePoints;
    this.strokePoints = [];
    this.clearBrushPreview();
    if (points.length === 0 || this.docId === 0) {
      return;
    }
    if (this.tool === 'eraser' && this.selectedLayerId === 0) {
      this.status = '橡皮：请先在图层列表选中像素图层';
      return;
    }
    try {
      const params: BrushParams = {
        size: this.brushSize,
        hardness: this.brushHardness / 100,
        opacity: this.brushOpacity / 100,
        flow: 1,
        spacing: 0.1,
        pressureSize: false,
        erase: this.tool === 'eraser',
        color: this.hexToRgba(this.brushColor)
      };
      const layerId = Engine.paintStroke(this.docId, this.selectedLayerId, JSON.stringify(params), JSON.stringify(points));
      this.selectedLayerId = layerId;
      await this.afterEdit();
      this.status = this.tool === 'eraser' ? '已擦除一笔' : '已绘制一笔';
    } catch (err) {
      this.status = '绘制失败：' + this.messageOf(err as Object);
    }
  }

  private screenToDocX(x: number): number {
    return (x - this.displayLeft()) / this.displayScale() + this.regionX;
  }

  private screenToDocY(y: number): number {
    return (y - this.displayTop()) / this.displayScale() + this.regionY;
  }

  private redrawCanvas(): void {
    if (this.drawing || this.selecting || this.shaping || this.movingLayer) {
      return;
    }
    if (this.cafBrushMode) {
      this.clearBrushPreview();
      this.drawCafOverlay();
      this.selectionFrameDrawn = false;
      return;
    }
    // 裁剪模式：全屏清叠加层后绘制遮罩/框/手柄（R3.1/R3.2）。
    // 遮罩覆盖「视口 − 框」，框变化时新旧遮罩并集等于整个视口，脏矩形无收益（见计划 2.1 A3）。
    // 裁剪叠加层优先：同时把 selectionFrameDrawn 置 false，跳过选区绘制（R3.4）。
    if (this.cropMode) {
      this.clearBrushPreview();
      if (this.cropPerspective) {
        this.drawPerspOverlay();
      } else if (this.cropWarp) {
        this.drawWarpOverlay();
      } else if (this.puppetMode) {
        this.drawPuppetOverlay();
      } else {
        this.drawCropOverlay();
      }
      this.selectionFrameDrawn = false;
      return;
    }
    // 变换手势模式：全屏清叠加层后绘制变换框/手柄/旋转手柄，并跳过选区绘制。
    if (this.trMode) {
      this.clearBrushPreview();
      this.drawTransformOverlay();
      this.selectionFrameDrawn = false;
      return;
    }
    // 钢笔路径预览：pen 工具激活且有锚点时画路径/控制柄，不走下方早退。
    if (this.tool === 'pen' && this.penPathKnots.length > 0) {
      this.clearBrushPreview();
      this.drawPenPathPreview();
      return;
    }
    // CMP-193@2：滤镜中心十字定位预览，优先于常规叠加层。
    if (this.filterPickCenter) {
      this.clearBrushPreview();
      this.drawFilterCenterCrosshair();
      this.selectionFrameDrawn = false;
      return;
    }
    // 早退条件：无选区、上一帧也没画过选区框、网格关闭、没有可见参考线且标尺关闭时，没有任何叠加层可画（V2）。
    // 保留 selectionFrameDrawn 的判定：选区被清除时仍要靠这里清屏，否则旧选区框会残留在画布上。
    // 参考线为空时同样早退：showGuides 默认开启，无参考线的常见状态下不能为此每帧全屏清屏。
    const guidesVisible = this.showGuides && (this.guidesH.length > 0 || this.guidesV.length > 0);
    if (!this.selectionActive && !this.selectionFrameDrawn && !this.showGrid && !guidesVisible &&
      !this.showRulers) {
      return;
    }
    this.clearBrushPreview();
    // 叠加层自下而上：网格 → 参考线 → 选区框 → 标尺条（标尺始终覆盖在最上层）。
    if (this.showGrid) {
      this.drawGridOverlay();
    }
    if (this.showGuides) {
      this.drawGuideLines();
    }
    if (this.selectionActive) {
      this.drawSelectionFrame();
    }
    if (this.showRulers) {
      this.drawRulers();
    }
    this.selectionFrameDrawn = this.selectionActive;
  }

  // 钢笔路径预览：画锚点、控制柄线、路径段（文档坐标 → 屏幕坐标）。A1 矢量绘图交互反馈。
  private drawPenPathPreview(): void {
    const scale = this.displayScale();
    if (scale <= 0 || this.viewportW <= 0 || this.viewportH <= 0) {
      return;
    }
    const left = this.displayLeft();
    const top = this.displayTop();
    const knots = this.penPathKnots;
    if (knots.length === 0) {
      return;
    }
    const ctx = this.brushCtx;
    ctx.save();
    // 控制柄线：锚点 → inCtrl / outCtrl（虚线琥珀色）
    ctx.strokeStyle = '#f5a52b';
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 3]);
    ctx.beginPath();
    for (let i = 0; i < knots.length; i += 7) {
      const ax = left + (knots[i] - this.regionX) * scale;
      const ay = top + (knots[i + 1] - this.regionY) * scale;
      const ix = left + (knots[i + 2] - this.regionX) * scale;
      const iy = top + (knots[i + 3] - this.regionY) * scale;
      const ox = left + (knots[i + 4] - this.regionX) * scale;
      const oy = top + (knots[i + 5] - this.regionY) * scale;
      ctx.moveTo(ax, ay);
      ctx.lineTo(ix, iy);
      ctx.moveTo(ax, ay);
      ctx.lineTo(ox, oy);
    }
    ctx.stroke();
    // 路径段：相邻锚点用三次贝塞尔（前 outCtrl → 后 inCtrl），实线靛蓝
    ctx.strokeStyle = '#6366f1';
    ctx.lineWidth = 2;
    ctx.setLineDash([]);
    ctx.beginPath();
    const subpaths = this.penPathSubpaths;
    let start = 0;
    for (let s = 0; s < subpaths.length; s++) {
      const end = subpaths[s];
      if (end < start) { continue; }
      const base = start * 7;
      ctx.moveTo(left + (knots[base] - this.regionX) * scale, top + (knots[base + 1] - this.regionY) * scale);
      for (let k = start + 1; k <= end; k++) {
        const b = k * 7;
        ctx.bezierCurveTo(
          left + (knots[b - 3] - this.regionX) * scale, top + (knots[b - 2] - this.regionY) * scale,
          left + (knots[b + 2] - this.regionX) * scale, top + (knots[b + 3] - this.regionY) * scale,
          left + (knots[b] - this.regionX) * scale, top + (knots[b + 1] - this.regionY) * scale);
      }
      start = end + 1;
    }
    ctx.stroke();
    // 锚点：实心小圆
    ctx.fillStyle = '#6366f1';
    for (let i = 0; i < knots.length; i += 7) {
      const ax = left + (knots[i] - this.regionX) * scale;
      const ay = top + (knots[i + 1] - this.regionY) * scale;
      ctx.beginPath();
      ctx.arc(ax, ay, 3, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.restore();
  }

  // CMP-193@2：滤镜中心十字线。中心为归一化文档坐标，按当前缩放/平移换算到屏幕。
  private drawFilterCenterCrosshair(): void {
    const scale: number = this.displayScale();
    if (scale <= 0 || this.viewportW <= 0 || this.viewportH <= 0 || this.info === undefined) {
      return;
    }
    const x: number = this.displayLeft() +
      (this.filterCenterX * this.info.width - this.regionX) * scale;
    const y: number = this.displayTop() +
      (this.filterCenterY * this.info.height - this.regionY) * scale;
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = '#ff4fa3';
    ctx.lineWidth = 1;
    ctx.setLineDash([6, 4]);
    ctx.beginPath();
    ctx.moveTo(x, 0);
    ctx.lineTo(x, this.viewportH);
    ctx.moveTo(0, y);
    ctx.lineTo(this.viewportW, y);
    ctx.stroke();
    ctx.setLineDash([]);
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.arc(x, y, 9, 0, Math.PI * 2);
    ctx.stroke();
    ctx.fillStyle = '#ff4fa3';
    ctx.beginPath();
    ctx.arc(x, y, 3, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  // 网格叠加层：按 gridSize（文档像素）换算屏幕间距，只画视口可见区。
  // 屏幕间距小于 GRID_MIN_SCREEN 时跳过——缩放较小时线会密到糊成一片，既看不清也拖慢重绘。
  private drawGridOverlay(): void {
    const scale = this.displayScale();
    if (scale <= 0 || this.viewportW <= 0 || this.viewportH <= 0) {
      return;
    }
    const step = this.gridSize * scale;
    if (step < GRID_MIN_SCREEN) {
      return;
    }
    const left = this.displayLeft();
    const top = this.displayTop();
    const docX1 = this.screenToDocX(this.viewportW);
    const docY1 = this.screenToDocY(this.viewportH);
    // 起点对齐到文档坐标网格：屏幕上第一条线由视口左上角对应的文档坐标向上取整得到。
    let gx = Math.ceil(this.screenToDocX(0) / this.gridSize) * this.gridSize;
    let gy = Math.ceil(this.screenToDocY(0) / this.gridSize) * this.gridSize;
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = GRID_LINE_COLOR;
    ctx.lineWidth = 1;
    ctx.setLineDash([]);
    ctx.beginPath();
    while (gx <= docX1) {
      const sx = left + (gx - this.regionX) * scale;
      ctx.moveTo(sx, 0);
      ctx.lineTo(sx, this.viewportH);
      gx += this.gridSize;
    }
    while (gy <= docY1) {
      const sy = top + (gy - this.regionY) * scale;
      ctx.moveTo(0, sy);
      ctx.lineTo(this.viewportW, sy);
      gy += this.gridSize;
    }
    ctx.stroke();
    ctx.restore();
  }

  // 参考线叠加层：文档坐标 → 屏幕坐标与选区框换算完全一致（减 regionX/regionY），只画落在视口内的。
  private drawGuideLines(): void {
    const scale = this.displayScale();
    if (scale <= 0 || this.viewportW <= 0 || this.viewportH <= 0) {
      return;
    }
    const left = this.displayLeft();
    const top = this.displayTop();
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = GUIDE_LINE_COLOR;
    ctx.lineWidth = 1;
    ctx.setLineDash([]);
    ctx.beginPath();
    for (let i = 0; i < this.guidesH.length; i++) {
      const y = top + (this.guidesH[i] - this.regionY) * scale;
      if (y < 0 || y > this.viewportH) {
        continue;
      }
      ctx.moveTo(0, y);
      ctx.lineTo(this.viewportW, y);
    }
    for (let i = 0; i < this.guidesV.length; i++) {
      const x = left + (this.guidesV[i] - this.regionX) * scale;
      if (x < 0 || x > this.viewportW) {
        continue;
      }
      ctx.moveTo(x, 0);
      ctx.lineTo(x, this.viewportH);
    }
    ctx.stroke();
    ctx.restore();
  }

  // 标尺刻度条叠加层：上/左尺带 + 自适应步长刻度。刻度位置在文档坐标上取整到步长的整数倍，
  // 因此 pan/zoom 后刻度与画布内容一起移动、不会漂移；全程零引擎调用。
  private drawRulers(): void {
    const scale = this.displayScale();
    if (scale <= 0 || this.viewportW <= 0 || this.viewportH <= 0) {
      return;
    }
    // 步长自适应：按候选档位取第一个屏幕间距够宽的；极端缩小时全部不满足，退回最大档。
    // 档位扩展到 100000 覆盖极小缩放；仍不够时置 extreme，只画主刻度、跳过副刻度与数字。
    const steps: number[] = [10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000];
    let step = steps[steps.length - 1];
    for (let i = 0; i < steps.length; i++) {
      if (steps[i] * scale >= RULER_MIN_SPACING) {
        step = steps[i];
        break;
      }
    }
    const extreme = step * scale < RULER_MIN_SPACING;
    const minor = step / 5;
    const left = this.displayLeft();
    const top = this.displayTop();
    const startDocX = this.screenToDocX(0);
    const startDocY = this.screenToDocY(0);
    const endDocX = this.screenToDocX(this.viewportW);
    const endDocY = this.screenToDocY(this.viewportH);
    const ctx = this.brushCtx;
    ctx.save();
    // 先铺满背景：上尺带、左尺带。缩放工具条覆盖左上角（x<=ZOOM_BAR_RIGHT, y<=ZOOM_BAR_BOTTOM），
    // 尺带背景跳过该区域避免与悬浮工具条重叠；左上角方格在工具条区域内，不再单独填充。
    ctx.fillStyle = RULER_BG;
    const zoomRight = Math.min(ZOOM_BAR_RIGHT, this.viewportW);
    const zoomBottom = Math.min(ZOOM_BAR_BOTTOM, this.viewportH);
    if (zoomRight < this.viewportW) {
      ctx.fillRect(zoomRight, 0, this.viewportW - zoomRight, RULER_SIZE_VP);
    }
    if (zoomBottom < this.viewportH) {
      ctx.fillRect(0, zoomBottom, RULER_SIZE_VP, this.viewportH - zoomBottom);
    }
    ctx.strokeStyle = RULER_TICK;
    ctx.lineWidth = 1;
    ctx.setLineDash([]);
    // 副刻度：短线 4vp，跳过主刻度位置（副刻度的第 5 个就是主刻度）。极端缩小时跳过，避免密到糊成一片。
    if (!extreme) {
      ctx.beginPath();
      let mx = Math.ceil(startDocX / minor) * minor;
      while (mx <= endDocX) {
        if (mx % step !== 0) {
          const sx = left + (mx - this.regionX) * scale;
          if (sx >= zoomRight && sx <= this.viewportW) {
            ctx.moveTo(sx, RULER_SIZE_VP);
            ctx.lineTo(sx, RULER_SIZE_VP - 4);
          }
        }
        mx += minor;
      }
      let my = Math.ceil(startDocY / minor) * minor;
      while (my <= endDocY) {
        if (my % step !== 0) {
          const sy = top + (my - this.regionY) * scale;
          if (sy >= zoomBottom && sy <= this.viewportH) {
            ctx.moveTo(RULER_SIZE_VP, sy);
            ctx.lineTo(RULER_SIZE_VP - 4, sy);
          }
        }
        my += minor;
      }
      ctx.stroke();
    }
    // 主刻度：长线 8vp，与副刻度分两次 stroke 以便使用不同线宽。极端缩小时仍画主刻度（线不糊字）。
    ctx.beginPath();
    let gx = Math.ceil(startDocX / step) * step;
    while (gx <= endDocX) {
      const sx = left + (gx - this.regionX) * scale;
      if (sx >= zoomRight && sx <= this.viewportW) {
        ctx.moveTo(sx, RULER_SIZE_VP);
        ctx.lineTo(sx, RULER_SIZE_VP - 8);
      }
      gx += step;
    }
    let gy = Math.ceil(startDocY / step) * step;
    while (gy <= endDocY) {
      const sy = top + (gy - this.regionY) * scale;
      if (sy >= zoomBottom && sy <= this.viewportH) {
        ctx.moveTo(RULER_SIZE_VP, sy);
        ctx.lineTo(RULER_SIZE_VP - 8, sy);
      }
      gy += step;
    }
    ctx.stroke();
    // 数字最后画，避免被尺带背景或刻度线覆盖。极端缩小时跳过，避免文字重叠糊成一片。
    if (!extreme) {
      ctx.fillStyle = RULER_TEXT;
      ctx.font = '9vp sans-serif';
      let tx = Math.ceil(startDocX / step) * step;
      while (tx <= endDocX) {
        const sx = left + (tx - this.regionX) * scale;
        if (sx >= zoomRight && sx <= this.viewportW) {
          ctx.fillText(String(Math.round(tx)), sx + 3, 9);
        }
        tx += step;
      }
      let ty = Math.ceil(startDocY / step) * step;
      while (ty <= endDocY) {
        const sy = top + (ty - this.regionY) * scale;
        if (sy >= zoomBottom && sy <= this.viewportH) {
          ctx.fillText(String(Math.round(ty)), 3, sy + 10);
        }
        ty += step;
      }
    }
    ctx.restore();
  }

  private drawSelectionFrame(): void {
    if (!this.selectionActive) {
      return;
    }
    const scale = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const x0 = Math.min(this.selX0, this.selX1);
    const y0 = Math.min(this.selY0, this.selY1);
    const x1 = Math.max(this.selX0, this.selX1);
    const y1 = Math.max(this.selY0, this.selY1);
    const left = this.displayLeft() + (x0 - this.regionX) * scale;
    const top = this.displayTop() + (y0 - this.regionY) * scale;
    const w = (x1 - x0) * scale;
    const h = (y1 - y0) * scale;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx = this.brushCtx;
    ctx.save();
    ctx.strokeStyle = COLOR_SELECT_ACCENT;
    ctx.fillStyle = 'rgba(45, 212, 191, 0.12)';
    ctx.lineWidth = 1.5;
    ctx.setLineDash([6, 4]);
    if (this.selectionShape === 'ellipse' && this.selectionPathDoc.length >= 2) {
      const p0 = this.selectionPathDoc[0];
      const p1 = this.selectionPathDoc[1];
      const ex0 = Math.min(p0[0], p1[0]);
      const ey0 = Math.min(p0[1], p1[1]);
      const ex1 = Math.max(p0[0], p1[0]);
      const ey1 = Math.max(p0[1], p1[1]);
      const cx = this.displayLeft() + ((ex0 + ex1) / 2 - this.regionX) * scale;
      const cy = this.displayTop() + ((ey0 + ey1) / 2 - this.regionY) * scale;
      const rx = Math.max(0.5, (ex1 - ex0) * scale / 2);
      const ry = Math.max(0.5, (ey1 - ey0) * scale / 2);
      ctx.beginPath();
      ctx.ellipse(cx, cy, rx, ry, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
    } else if (this.selectionShape === 'lasso' && this.selectionPathDoc.length > 2) {
      ctx.beginPath();
      const first = this.selectionPathDoc[0];
      ctx.moveTo(this.displayLeft() + (first[0] - this.regionX) * scale, this.displayTop() + (first[1] - this.regionY) * scale);
      for (let i = 1; i < this.selectionPathDoc.length; i++) {
        const p = this.selectionPathDoc[i];
        ctx.lineTo(this.displayLeft() + (p[0] - this.regionX) * scale, this.displayTop() + (p[1] - this.regionY) * scale);
      }
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
    } else if (this.selectionShape === 'rect' || this.selectionShape === 'all') {
      ctx.fillRect(left, top, w, h);
      ctx.strokeRect(left, top, w, h);
    } else {
      ctx.strokeRect(left, top, w, h);
    }
    ctx.restore();
  }

  private drawSelectPreview(): void {
    const scale = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const ctx = this.brushCtx;
    let bx = 0;
    let by = 0;
    let bw = 0;
    let bh = 0;
    let hasBox = false;
    ctx.save();
    ctx.strokeStyle = COLOR_SELECT_ACCENT;
    ctx.lineWidth = 1.5;
    ctx.setLineDash([6, 4]);
    if (this.selectionKind === 'brush') {
      const pts = this.lassoPoints;
      if (pts.length > 0) {
        const r = Math.max(2, this.selectionBrushSize * scale / 2);
        ctx.lineWidth = r * 2;
        ctx.globalAlpha = 0.45;
        ctx.setLineDash([]);
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.beginPath();
        ctx.moveTo(pts[0][0], pts[0][1]);
        for (let i = 1; i < pts.length; i++) {
          ctx.lineTo(pts[i][0], pts[i][1]);
        }
        if (pts.length === 1) {
          ctx.lineTo(pts[0][0] + 0.1, pts[0][1] + 0.1);
        }
        ctx.stroke();
        let minX = pts[0][0];
        let maxX = pts[0][0];
        let minY = pts[0][1];
        let maxY = pts[0][1];
        for (const p of pts) {
          minX = Math.min(minX, p[0]);
          maxX = Math.max(maxX, p[0]);
          minY = Math.min(minY, p[1]);
          maxY = Math.max(maxY, p[1]);
        }
        bx = minX - r;
        by = minY - r;
        bw = maxX - minX + r * 2;
        bh = maxY - minY + r * 2;
        hasBox = true;
      }
    } else if (this.selectionKind === 'lasso') {
      const pts = this.lassoPoints;
      if (pts.length > 1) {
        let minX = pts[0][0];
        let maxX = pts[0][0];
        let minY = pts[0][1];
        let maxY = pts[0][1];
        ctx.beginPath();
        ctx.moveTo(pts[0][0], pts[0][1]);
        for (let i = 1; i < pts.length; i++) {
          ctx.lineTo(pts[i][0], pts[i][1]);
          minX = Math.min(minX, pts[i][0]);
          maxX = Math.max(maxX, pts[i][0]);
          minY = Math.min(minY, pts[i][1]);
          maxY = Math.max(maxY, pts[i][1]);
        }
        ctx.stroke();
        bx = minX;
        by = minY;
        bw = maxX - minX;
        bh = maxY - minY;
        hasBox = true;
      }
    } else if (this.selectionKind === 'ellipse') {
      const x0 = Math.min(this.selectStartScreenX, this.selectCurrentScreenX);
      const y0 = Math.min(this.selectStartScreenY, this.selectCurrentScreenY);
      const w = Math.abs(this.selectCurrentScreenX - this.selectStartScreenX);
      const h = Math.abs(this.selectCurrentScreenY - this.selectStartScreenY);
      ctx.beginPath();
      ctx.ellipse(x0 + w / 2, y0 + h / 2, Math.max(0.5, w / 2), Math.max(0.5, h / 2), 0, 0, Math.PI * 2);
      ctx.stroke();
      bx = x0;
      by = y0;
      bw = w;
      bh = h;
      hasBox = true;
    } else if (this.selectionKind !== 'wand') {
      const x0 = Math.min(this.selectStartScreenX, this.selectCurrentScreenX);
      const y0 = Math.min(this.selectStartScreenY, this.selectCurrentScreenY);
      const w = Math.abs(this.selectCurrentScreenX - this.selectStartScreenX);
      const h = Math.abs(this.selectCurrentScreenY - this.selectStartScreenY);
      ctx.strokeRect(x0, y0, w, h);
      bx = x0;
      by = y0;
      bw = w;
      bh = h;
      hasBox = true;
    }
    ctx.restore();
    if (hasBox) {
      this.markPreviewDirty(bx, by, bw, bh);
    }
  }

  private beginSelect(x: number, y: number): void {
    if (this.docId === 0 || this.info === undefined || this.displayScale() <= 0) {
      return;
    }
    this.cancelStroke();
    this.selecting = true;
    this.selectStartScreenX = x;
    this.selectStartScreenY = y;
    this.selectCurrentScreenX = x;
    this.selectCurrentScreenY = y;
    this.lassoPoints = [];
    if (this.selectionKind === 'lasso' || this.selectionKind === 'brush') {
      this.lassoPoints.push([x, y]);
    }
    this.clearBrushPreview();
  }

  private updateSelect(x: number, y: number): void {
    if (!this.selecting) {
      return;
    }
    this.selectCurrentScreenX = x;
    this.selectCurrentScreenY = y;
    if (this.selectionKind === 'lasso' || this.selectionKind === 'brush') {
      const pts = this.lassoPoints;
      const last = pts.length > 0 ? pts[pts.length - 1] : undefined;
      if (last === undefined || Math.abs(last[0] - x) + Math.abs(last[1] - y) > 2) {
        pts.push([x, y]);
      }
    }
    this.clearPreviewDirty();
    this.drawSelectPreview();
  }

  private cancelSelect(): void {
    this.selecting = false;
    this.lassoPoints = [];
    this.clearBrushPreview();
    this.drawSelectionFrame();
  }

  private shapeLabel(): string {
    if (this.shapeKind === 'ellipse') {
      return '椭圆';
    }
    if (this.shapeKind === 'line') {
      return '直线';
    }
    return '矩形';
  }

  private beginShape(x: number, y: number): void {
    if (this.docId === 0 || this.info === undefined || this.displayScale() <= 0) {
      return;
    }
    this.cancelStroke();
    this.cancelSelect();
    this.shaping = true;
    this.shapeStartScreenX = x;
    this.shapeStartScreenY = y;
    this.shapeCurrentScreenX = x;
    this.shapeCurrentScreenY = y;
    this.clearBrushPreview();
  }

  private updateShape(x: number, y: number): void {
    if (!this.shaping) {
      return;
    }
    this.shapeCurrentScreenX = x;
    this.shapeCurrentScreenY = y;
    this.clearPreviewDirty();
    this.drawShapePreview();
  }

  private cancelShape(): void {
    this.shaping = false;
    this.clearBrushPreview();
    this.drawSelectionFrame();
  }

  private drawShapePreview(): void {
    const scale = this.displayScale();
    if (scale <= 0) {
      return;
    }
    const ctx = this.brushCtx;
    let bx = 0;
    let by = 0;
    let bw = 0;
    let bh = 0;
    ctx.save();
    ctx.strokeStyle = COLOR_SHAPE_ACCENT;
    ctx.fillStyle = 'rgba(99, 102, 241, 0.18)';
    ctx.lineWidth = 1.5;
    if (this.shapeKind === 'line') {
      const lw = Math.max(1.5, this.shapeLineWidth * scale);
      ctx.lineWidth = lw;
      ctx.beginPath();
      ctx.moveTo(this.shapeStartScreenX, this.shapeStartScreenY);
      ctx.lineTo(this.shapeCurrentScreenX, this.shapeCurrentScreenY);
      ctx.stroke();
      const x0 = Math.min(this.shapeStartScreenX, this.shapeCurrentScreenX);
      const y0 = Math.min(this.shapeStartScreenY, this.shapeCurrentScreenY);
      bx = x0 - lw / 2;
      by = y0 - lw / 2;
      bw = Math.abs(this.shapeCurrentScreenX - this.shapeStartScreenX) + lw;
      bh = Math.abs(this.shapeCurrentScreenY - this.shapeStartScreenY) + lw;
    } else if (this.shapeKind === 'ellipse') {
      const x0 = Math.min(this.shapeStartScreenX, this.shapeCurrentScreenX);
      const y0 = Math.min(this.shapeStartScreenY, this.shapeCurrentScreenY);
      const w = Math.abs(this.shapeCurrentScreenX - this.shapeStartScreenX);
      const h = Math.abs(this.shapeCurrentScreenY - this.shapeStartScreenY);
      ctx.setLineDash([6, 4]);
      ctx.beginPath();
      ctx.ellipse(x0 + w / 2, y0 + h / 2, Math.max(0.5, w / 2), Math.max(0.5, h / 2), 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
      bx = x0;
      by = y0;
      bw = w;
      bh = h;
    } else {
      const x0 = Math.min(this.shapeStartScreenX, this.shapeCurrentScreenX);
      const y0 = Math.min(this.shapeStartScreenY, this.shapeCurrentScreenY);
      const w = Math.abs(this.shapeCurrentScreenX - this.shapeStartScreenX);
      const h = Math.abs(this.shapeCurrentScreenY - this.shapeStartScreenY);
      ctx.setLineDash([6, 4]);
      ctx.fillRect(x0, y0, w, h);
      ctx.strokeRect(x0, y0, w, h);
      bx = x0;
      by = y0;
      bw = w;
      bh = h;
    }
    ctx.restore();
    this.markPreviewDirty(bx, by, bw, bh);
  }

  private async commitShape(): Promise<void> {
    if (!this.shaping) {
      return;
    }
    this.shaping = false;
    const docId = this.docId;
    if (docId === 0 || this.info === undefined || this.displayScale() <= 0) {
      this.clearBrushPreview();
      this.drawSelectionFrame();
      return;
    }
    const moved = Math.abs(this.shapeCurrentScreenX - this.shapeStartScreenX) + Math.abs(this.shapeCurrentScreenY - this.shapeStartScreenY);
    if (moved < 4) {
      this.clearBrushPreview();
      this.drawSelectionFrame();
      return;
    }
    const startDocX = this.screenToDocX(this.shapeStartScreenX);
    const startDocY = this.screenToDocY(this.shapeStartScreenY);
    const endDocX = this.screenToDocX(this.shapeCurrentScreenX);
    const endDocY = this.screenToDocY(this.shapeCurrentScreenY);
    const fill = this.hexToRgba(this.shapeFillColor);
    fill[3] = this.shapeFillOpacity / 100;
    if (this.shapeKind === 'line' && fill[3] <= 0) {
      fill[3] = 1;
    }
    const stroke = this.hexToRgba(this.shapeStrokeColor);
    const params: ShapeParams = {
      kind: this.shapeKind,
      x: Math.min(startDocX, endDocX),
      y: Math.min(startDocY, endDocY),
      w: Math.abs(endDocX - startDocX),
      h: Math.abs(endDocY - startDocY),
      fromX: startDocX,
      fromY: startDocY,
      toX: endDocX,
      toY: endDocY,
      weight: this.shapeLineWidth,
      radius: this.shapeRadius,
      fill: fill,
      stroke: stroke,
      strokeWidth: this.shapeStrokeWidth,
      name: ''
    };
    const label = this.shapeLabel();
    try {
      const outcome = Engine.shapeCreate(docId, JSON.stringify(params));
      this.info = outcome.info;
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      // 形状创建改变了文档内容：先同步版本号，预览缓存键才会正确失效（R8.2）。
      this.syncDocRevision();
      await this.refreshPreview();
      this.status = '已创建形状：' + label;
    } catch (err) {
      this.clearBrushPreview();
      this.drawSelectionFrame();
      this.status = '形状失败：' + this.messageOf(err as Object);
    }
  }

  private async commitText(x: number, y: number): Promise<void> {
    if (this.docId === 0 || this.info === undefined) {
      return;
    }
    if (this.textContent.trim().length === 0) {
      this.status = '文字：请输入内容';
      return;
    }
    const params: TextParams = {
      text: this.textContent,
      fontFamily: this.textFontFamily,
      size: this.textSize,
      x: this.screenToDocX(x),
      y: this.screenToDocY(y),
      color: this.hexToRgba(this.textColor),
      name: ''
    };
    try {
      const outcome = Engine.textCreate(this.docId, JSON.stringify(params));
      this.info = outcome.info;
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      // 文字创建改变了文档内容：先同步版本号，预览缓存键才会正确失效（R8.2）。
      this.syncDocRevision();
      await this.refreshPreview();
      this.status = '已创建文字图层';
    } catch (err) {
      this.status = '文字失败：' + this.messageOf(err as Object);
    }
  }

  private async commitSelect(): Promise<void> {
    if (!this.selecting) {
      return;
    }
    this.selecting = false;
    const docId = this.docId;
    if (docId === 0 || this.info === undefined) {
      this.clearBrushPreview();
      return;
    }
    const kind = this.selectionKind;
    const scale = this.displayScale();
    if (scale <= 0) {
      this.clearBrushPreview();
      return;
    }
    let params: SelectParams;
    let shapePath: number[][] = [];
    if (kind === 'brush') {
      const pts = this.lassoPoints;
      if (pts.length < 1) {
        this.clearBrushPreview();
        return;
      }
      const docPts: number[][] = [];
      for (const p of pts) {
        docPts.push([this.screenToDocX(p[0]), this.screenToDocY(p[1])]);
      }
      const brushMode = this.selectionMode === 'subtract' ? 'subtract' : 'add';
      try {
        const info = Engine.selectBrush(docId, docPts, this.selectionBrushSize, this.selectionBrushHardness, this.selectionBrushOpacity, brushMode);
        this.applySelection(info, 'bounds', []);
        this.refreshInfoOnly();
        this.status = brushMode === 'subtract' ? '选区笔：已减去选区' : '选区笔：已添加选区';
      } catch (err) {
        this.clearBrushPreview();
        this.status = '选区笔失败：' + this.messageOf(err as Object);
      }
      return;
    }
    if (kind === 'wand') {
      params = {
        kind: kind,
        x0: 0, y0: 0, x1: 0, y1: 0,
        mode: this.selectionMode,
        feather: this.selectionFeather,
        points: [],
        x: Math.round(this.screenToDocX(this.selectStartScreenX)),
        y: Math.round(this.screenToDocY(this.selectStartScreenY)),
        tolerance: this.wandTolerance * 2.55,
        contiguous: true
      };
    } else if (kind === 'lasso') {
      const pts = this.lassoPoints;
      if (pts.length < 3) {
        this.clearBrushPreview();
        return;
      }
      const docPts: number[][] = [];
      for (const p of pts) {
        docPts.push([this.screenToDocX(p[0]), this.screenToDocY(p[1])]);
      }
      shapePath = docPts;
      params = {
        kind: kind,
        x0: 0, y0: 0, x1: 0, y1: 0,
        mode: this.selectionMode,
        feather: this.selectionFeather,
        points: docPts,
        x: 0, y: 0,
        tolerance: 0,
        contiguous: true
      };
    } else {
      const moved = Math.abs(this.selectCurrentScreenX - this.selectStartScreenX) + Math.abs(this.selectCurrentScreenY - this.selectStartScreenY);
      if (moved < 4) {
        this.clearBrushPreview();
        return;
      }
      const x0 = this.screenToDocX(Math.min(this.selectStartScreenX, this.selectCurrentScreenX));
      const y0 = this.screenToDocY(Math.min(this.selectStartScreenY, this.selectCurrentScreenY));
      const x1 = this.screenToDocX(Math.max(this.selectStartScreenX, this.selectCurrentScreenX));
      const y1 = this.screenToDocY(Math.max(this.selectStartScreenY, this.selectCurrentScreenY));
      shapePath = [[x0, y0], [x1, y1]];
      params = {
        kind: kind,
        x0: x0, y0: y0, x1: x1, y1: y1,
        mode: this.selectionMode,
        feather: this.selectionFeather,
        points: [],
        x: 0, y: 0,
        tolerance: 0,
        contiguous: true
      };
    }
    try {
      const info = Engine.select(docId, JSON.stringify(params));
      const displayShape = this.selectionMode === 'replace' ? kind : 'bounds';
      this.applySelection(info, displayShape, shapePath);
      this.refreshInfoOnly();
      const modeText = this.selectionMode === 'replace' ? '新建'
        : (this.selectionMode === 'add' ? '相加'
        : (this.selectionMode === 'subtract' ? '减去'
        : (this.selectionMode === 'intersect' ? '交集'
        : (this.selectionMode === 'xor' ? '异或' : '新建'))));
      this.status = '已创建选区（' + modeText + '）';
    } catch (err) {
      this.clearBrushPreview();
      this.status = '选区失败：' + this.messageOf(err as Object);
    }
  }

  private applySelection(info: SelectionInfo, shape: string, path: number[][]): void {
    this.selectionActive = info.active;
    this.selX0 = info.x0;
    this.selY0 = info.y0;
    this.selX1 = info.x1;
    this.selY1 = info.y1;
    this.selectionShape = info.active ? shape : 'bounds';
    this.selectionPathDoc = path;
    this.selectionKey = info.x0 + ',' + info.y0 + ',' + info.x1 + ',' + info.y1;
    this.redrawCanvas();
  }

  private syncSelection(): void {
    if (this.docId === 0) {
      this.selectionActive = false;
      this.redrawCanvas();
      return;
    }
    try {
      const info = Engine.selectionInfo(this.docId);
      const key = info.x0 + ',' + info.y0 + ',' + info.x1 + ',' + info.y1;
      if (info.active && key === this.selectionKey) {
        this.applySelection(info, this.selectionShape, this.selectionPathDoc);
      } else {
        this.applySelection(info, 'bounds', []);
      }
    } catch (err) {
      this.selectionActive = false;
      this.redrawCanvas();
    }
  }

  private refreshInfoOnly(): void {
    if (this.docId === 0) {
      return;
    }
    try {
      this.info = Engine.info(this.docId);
    } catch (err) {
      // The status line keeps the previous error.
    }
  }

  private async runSelect(kind: string): Promise<void> {
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    try {
      const params: SelectParams = {
        kind: kind,
        x0: 0, y0: 0, x1: 0, y1: 0,
        mode: 'replace',
        feather: 0,
        points: [],
        x: 0, y: 0,
        tolerance: 0,
        contiguous: true
      };
      const info = Engine.select(this.docId, JSON.stringify(params));
      this.applySelection(info, 'bounds', []);
      this.refreshInfoOnly();
      if (kind === 'all') {
        this.status = '已全选';
      } else if (kind === 'none') {
        this.status = '已取消选区';
      } else {
        this.status = '已反选';
      }
    } catch (err) {
      this.status = '选区操作失败：' + this.messageOf(err as Object);
    }
  }

  private currentFilterDef(): FilterDef {
    return findFilter(this.filterKind);
  }

  private currentGalleryPreset(): GalleryPresetDef {
    return findGalleryPreset(this.galleryKind);
  }

  private filterLabel(): string {
    if (this.filterKind === 'filterGallery') {
      return '画廊 · ' + this.currentGalleryPreset().label;
    }
    return this.currentFilterDef().label;
  }

  private currentFilterArgs(): string {
    if (this.filterKind === 'filterGallery') {
      return buildGalleryArgs(this.currentGalleryPreset(), this.galleryValues);
    }
    return buildFilterArgs(this.currentFilterDef(), this.filterValues);
  }

  private canFilter(): boolean {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return false;
    }
    for (const layer of this.layers) {
      if (layer.id === this.selectedLayerId) {
        return layer.kind === 'Pixel';
      }
    }
    return false;
  }

  private async applyFilter(): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    if (!this.canFilter()) {
      this.status = '滤镜：请先在图层列表选择一个像素图层';
      return;
    }
    const docId = this.docId;
    const layerId = this.selectedLayerId;
    const generation = this.documentGeneration;
    const label = this.filterLabel();
    const args = this.currentFilterArgs();
    const token = ++this.filterJobToken;
    this.clearFilterProgressTimer();
    this.cancelFilterPickCenter();
    this.filterUndoStack = [];
    this.filterRedoStack = [];
    this.syncPanelHistoryCounts();
    this.busy = true;
    this.filterRunningLabel = label;
    this.filterProgress = 0;
    this.filterCancelRequested = false;
    this.status = '正在应用滤镜：' + label;
    try {
      await Engine.filterApply(docId, layerId, args, (jobId: number) => {
        if (token !== this.filterJobToken || this.documentClosed ||
          generation !== this.documentGeneration || docId !== this.docId) {
          Engine.cancelFilter(jobId);
          return;
        }
        this.activeFilterJobId = jobId;
        this.filterProgressTimer = setInterval(() => {
          this.pollFilterProgress(token, jobId);
        }, 120);
      });
      if (token !== this.filterJobToken || this.documentClosed ||
        generation !== this.documentGeneration || docId !== this.docId) {
        return;
      }
      this.clearFilterProgressTimer();
      this.activeFilterJobId = 0;
      this.filterProgress = 1;
      await this.afterEdit();
      if (token === this.filterJobToken && !this.documentClosed && docId === this.docId) {
        this.status = '已应用滤镜：' + label;
      }
    } catch (err) {
      if (token !== this.filterJobToken || this.documentClosed ||
        generation !== this.documentGeneration || docId !== this.docId) {
        return;
      }
      const message = this.messageOf(err as Object);
      this.status = message.indexOf('filter cancelled') >= 0 ?
        '已取消滤镜，文档未改变' : '滤镜失败：' + message;
    } finally {
      if (token === this.filterJobToken) {
        this.clearFilterProgressTimer();
        this.activeFilterJobId = 0;
        this.filterProgress = -1;
        this.filterRunningLabel = '';
        this.filterCancelRequested = false;
        this.busy = false;
      }
    }
  }

  private filterParamValue(param: FilterParamDef): number {
    const stored: number | undefined = this.filterValues.get(param.key);
    return stored === undefined ? param.value : stored;
  }

  private setFilterParam(param: FilterParamDef, value: number): void {
    // 换一个 Map 实例，保证 @State 观察到变化并刷新滑杆读数。
    const next: Map<string, number> = new Map<string, number>(this.filterValues);
    next.set(param.key, value);
    this.filterValues = next;
  }

  private filterParamByKey(key: string): FilterParamDef | undefined {
    const params: FilterParamDef[] = this.currentFilterDef().params;
    for (let i = 0; i < params.length; i++) {
      if (params[i].key === key) {
        return params[i];
      }
    }
    return undefined;
  }

  private cloneFilterValues(source: Map<string, number>): Map<string, number> {
    const out: Map<string, number> = new Map<string, number>();
    source.forEach((value: number, key: string) => {
      out.set(key, value);
    });
    return out;
  }

  private currentFilterHistory(): FilterHistoryEntry {
    return { kind: this.filterKind, values: this.cloneFilterValues(this.filterValues) };
  }

  private sameFilterHistory(a: FilterHistoryEntry, b: FilterHistoryEntry): boolean {
    if (a.kind !== b.kind || a.values.size !== b.values.size) {
      return false;
    }
    let same: boolean = true;
    a.values.forEach((value: number, key: string) => {
      if (b.values.get(key) !== value) {
        same = false;
      }
    });
    return same;
  }

  private syncPanelHistoryCounts(): void {
    this.filterUndoCount = this.filterUndoStack.length;
    this.filterRedoCount = this.filterRedoStack.length;
    this.hslUndoCount = this.hslUndoStack.length;
    this.hslRedoCount = this.hslRedoStack.length;
  }

  private pushFilterHistory(entry: FilterHistoryEntry): void {
    this.filterUndoStack.push(entry);
    if (this.filterUndoStack.length > 32) {
      this.filterUndoStack.shift();
    }
    this.filterRedoStack = [];
    this.syncPanelHistoryCounts();
  }

  private filterBeginHistory(mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin ||
      (mode === SliderChangeMode.Click && this.filterHistoryBase === undefined)) {
      this.filterHistoryBase = this.currentFilterHistory();
    }
  }

  private filterEndHistory(mode: SliderChangeMode): void {
    if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) {
      return;
    }
    if (this.filterHistoryBase === undefined) {
      return;
    }
    if (!this.sameFilterHistory(this.filterHistoryBase, this.currentFilterHistory())) {
      this.pushFilterHistory(this.filterHistoryBase);
    }
    this.filterHistoryBase = undefined;
  }

  private applyFilterHistory(entry: FilterHistoryEntry, verb: string): void {
    this.filterKind = entry.kind;
    this.filterValues = this.cloneFilterValues(entry.values);
    this.filterPickCenter = false;
    this.status = '滤镜参数：已' + verb;
    this.redrawCanvas();
  }

  private filterUndo(): void {
    const entry: FilterHistoryEntry | undefined = this.filterUndoStack.pop();
    if (entry === undefined) {
      return;
    }
    this.filterRedoStack.push(this.currentFilterHistory());
    this.applyFilterHistory(entry, '撤销');
    this.syncPanelHistoryCounts();
  }

  private filterRedo(): void {
    const entry: FilterHistoryEntry | undefined = this.filterRedoStack.pop();
    if (entry === undefined) {
      return;
    }
    this.filterUndoStack.push(this.currentFilterHistory());
    this.applyFilterHistory(entry, '重做');
    this.syncPanelHistoryCounts();
  }

  private stepFilterParam(param: FilterParamDef, direction: number): void {
    const domain = wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param));
    let view: number = domain.viewValue + direction;
    if (view < domain.viewMin) {
      view = domain.viewMin;
    }
    if (view > domain.viewMax) {
      view = domain.viewMax;
    }
    const next: number = wholeStepValue(view, domain.scale);
    if (next === this.filterParamValue(param)) {
      return;
    }
    const before: FilterHistoryEntry = this.currentFilterHistory();
    this.setFilterParam(param, next);
    this.pushFilterHistory(before);
  }

  private filterSupportsCenter(): boolean {
    return this.filterParamByKey('centerX') !== undefined &&
      this.filterParamByKey('centerY') !== undefined;
  }

  private toggleFilterPickCenter(): void {
    if (!this.filterSupportsCenter()) {
      this.status = '当前滤镜没有可定位的中心点';
      return;
    }
    if (this.filterPickCenter) {
      this.cancelFilterPickCenter();
      return;
    }
    const px: FilterParamDef | undefined = this.filterParamByKey('centerX');
    const py: FilterParamDef | undefined = this.filterParamByKey('centerY');
    this.filterCenterX = px === undefined ? 0.5 : this.filterParamValue(px);
    this.filterCenterY = py === undefined ? 0.5 : this.filterParamValue(py);
    this.filterPickCenter = true;
    this.status = '十字定位：点击画布放置滤镜中心';
    this.redrawCanvas();
  }

  private cancelFilterPickCenter(): void {
    if (!this.filterPickCenter) {
      return;
    }
    this.filterPickCenter = false;
    this.status = '已退出十字定位';
    this.redrawCanvas();
  }

  private placeFilterCenter(screenX: number, screenY: number): void {
    if (this.info === undefined || this.info.width <= 0 || this.info.height <= 0) {
      this.cancelFilterPickCenter();
      return;
    }
    const px: FilterParamDef | undefined = this.filterParamByKey('centerX');
    const py: FilterParamDef | undefined = this.filterParamByKey('centerY');
    if (px === undefined || py === undefined) {
      this.cancelFilterPickCenter();
      return;
    }
    const u: number = Math.min(1, Math.max(0, this.screenToDocX(screenX) / this.info.width));
    const v: number = Math.min(1, Math.max(0, this.screenToDocY(screenY) / this.info.height));
    const before: FilterHistoryEntry = this.currentFilterHistory();
    this.setFilterParam(px, Math.round(u * 100) / 100);
    this.setFilterParam(py, Math.round(v * 100) / 100);
    this.pushFilterHistory(before);
    this.filterCenterX = u;
    this.filterCenterY = v;
    this.filterPickCenter = false;
    this.status = '已设置滤镜中心：' + Math.round(u * 100) + '%, ' + Math.round(v * 100) + '%';
    this.redrawCanvas();
  }

  private resetPanelHistories(): void {
    this.filterUndoStack = [];
    this.filterRedoStack = [];
    this.filterHistoryBase = undefined;
    this.hslUndoStack = [];
    this.hslRedoStack = [];
    this.hslHistoryBase = undefined;
    this.syncPanelHistoryCounts();
  }

  private isFilterHidden(id: string): boolean {
    return this.hiddenFilterIds.indexOf(id) >= 0;
  }

  private visibleFilterCount(): number {
    return FILTERS.length - this.hiddenFilterIds.length;
  }

  private filterGroupFilters(group: string): FilterDef[] {
    if (this.filterManageMode) {
      return filtersInGroup(group);
    }
    return visibleFiltersInGroup(group, this.hiddenFilterIds);
  }

  private filterGroupList(): string[] {
    if (this.filterManageMode) {
      return FILTER_GROUPS;
    }
    return visibleFilterGroups(this.hiddenFilterIds);
  }

  private ensureVisibleFilterSelection(): void {
    if (this.isFilterHidden(this.filterKind)) {
      const first: FilterDef | undefined = firstVisibleFilter(this.hiddenFilterIds);
      if (first !== undefined) {
        this.filterKind = first.id;
        this.filterGroup = first.group;
      }
    }
  }

  private toggleFilterManageMode(): void {
    this.filterManageMode = !this.filterManageMode;
    if (!this.filterManageMode) {
      this.ensureVisibleFilterSelection();
    }
  }

  private persistHiddenFilters(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_HIDDEN_FILTERS, this.hiddenFilterIds);
      store.flush().catch(() => {
        // 落盘失败：内存态已生效，下次启动回落到旧值即可。
      });
    } catch (err) {
      // 写入失败静默。
    }
  }

  private toggleFilterHidden(id: string): void {
    const hidden: boolean = this.isFilterHidden(id);
    if (!hidden && this.hiddenFilterIds.length >= FILTERS.length - 1) {
      this.status = '至少保留一个可见滤镜';
      return;
    }
    const next: string[] = [];
    if (hidden) {
      for (const item of this.hiddenFilterIds) {
        if (item !== id) {
          next.push(item);
        }
      }
    } else {
      for (const item of this.hiddenFilterIds) {
        next.push(item);
      }
      next.push(id);
    }
    this.hiddenFilterIds = next;
    this.persistHiddenFilters();
    const def: FilterDef = findFilter(id);
    this.status = (hidden ? '已显示滤镜：' : '已隐藏滤镜：') + def.label;
    if (!this.filterManageMode) {
      this.ensureVisibleFilterSelection();
    }
  }

  private resetHiddenFilters(): void {
    if (this.hiddenFilterIds.length === 0) {
      return;
    }
    this.hiddenFilterIds = [];
    this.persistHiddenFilters();
    this.ensureVisibleFilterSelection();
    this.status = '已恢复显示全部滤镜';
  }

  private selectFilterGroup(group: string): void {
    this.filterGroup = group;
    const list: FilterDef[] = this.filterGroupFilters(group);
    if (list.length === 0) {
      this.status = '该分组暂无可见滤镜，可在「管理」中恢复';
      return;
    }
    if (findFilter(this.filterKind).group !== group) {
      this.filterKind = list[0].id;
    }
  }

  private galleryParamValue(param: GalleryParamDef): number {
    const stored: number | undefined = this.galleryValues.get(param.key);
    return stored === undefined ? param.value : stored;
  }

  private setGalleryParam(param: GalleryParamDef, value: number): void {
    const next: Map<string, number> = new Map<string, number>(this.galleryValues);
    next.set(param.key, value);
    this.galleryValues = next;
  }

  private stepGalleryParam(param: GalleryParamDef, direction: number): void {
    const domain = wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param));
    let view: number = domain.viewValue + direction;
    if (view < domain.viewMin) {
      view = domain.viewMin;
    }
    if (view > domain.viewMax) {
      view = domain.viewMax;
    }
    this.setGalleryParam(param, wholeStepValue(view, domain.scale));
  }

  private selectGalleryCategory(category: string): void {
    this.galleryCategory = category;
    const list: GalleryPresetDef[] = galleryPresetsInCategory(category);
    if (list.length > 0 && findGalleryPreset(this.galleryKind).category !== category) {
      this.galleryKind = list[0].id;
    }
  }

  private galleryParamText(param: GalleryParamDef): string {
    const value: number = this.galleryParamValue(param);
    if (param.choices.length > 0) {
      const index: number = Math.min(param.choices.length - 1, Math.max(0, Math.round(value)));
      return param.choices[index];
    }
    return (Math.round(value * 10) / 10).toString();
  }

  private scheduleThumbRefresh(): void {
    if (this.selectedLayerId === 0) {
      return;
    }
    if (this.thumbTimer !== -1) {
      clearTimeout(this.thumbTimer);
    }
    this.thumbTimer = setTimeout(() => {
      this.thumbTimer = -1;
      if (this.selectedLayerId !== 0) {
        this.clearLayerThumbCache(this.selectedLayerId);
        this.loadLayerThumb(this.selectedLayerId);
      }
    }, 400);
  }

  private clearLayerThumbCache(layerId: number): void {
    this.thumbRequestTokens.set(layerId, (this.thumbRequestTokens.get(layerId) ?? 0) + 1);
    this.thumbPending.delete(layerId);
    const cached = this.layerThumbCache.get(layerId);
    if (cached === undefined) {
      return;
    }
    this.layerThumbCache.delete(layerId);
    if (this.layerThumb === cached) {
      this.layerThumb = undefined;
    }
    this.layerThumbVersion++;
    this.safeRelease(cached);
  }

  private clearAllLayerThumbs(): void {
    const cached: image.PixelMap[] = [];
    for (const thumb of this.layerThumbCache.values()) {
      cached.push(thumb);
    }
    this.thumbQueueToken++;
    this.thumbRequestTokens.clear();
    this.thumbPending.clear();
    this.layerThumbCache.clear();
    this.layerThumb = undefined;
    this.layerThumbVersion++;
    for (const thumb of cached) {
      this.safeRelease(thumb);
    }
  }

  private async ensureLayerThumb(layerId: number): Promise<boolean> {
    if (this.docId === 0) {
      return false;
    }
    if (this.layerThumbCache.has(layerId) || this.thumbPending.has(layerId)) {
      return false;
    }
    const docId = this.docId;
    const generation = this.documentGeneration;
    const queueToken = this.thumbQueueToken;
    const requestToken = (this.thumbRequestTokens.get(layerId) ?? 0) + 1;
    this.thumbRequestTokens.set(layerId, requestToken);
    this.thumbPending.add(layerId);
    try {
      const revision = Engine.revision(docId);
      const bytes = Engine.layerThumbnail(docId, layerId, 96);
      const view = new DataView(bytes);
      const width = view.getUint32(0, true);
      const height = view.getUint32(4, true);
      if (width === 0 || height === 0) {
        return false;
      }
      const options: image.InitializationOptions = {
        size: { width: width, height: height },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL
      };
      const next = await image.createPixelMap(bytes.slice(8), options);
      if (this.docId !== docId || generation !== this.documentGeneration ||
        queueToken !== this.thumbQueueToken || revision !== Engine.revision(docId) ||
        requestToken !== this.thumbRequestTokens.get(layerId) || this.layerThumbCache.has(layerId)) {
        this.safeRelease(next);
        return false;
      }
      this.layerThumbCache.set(layerId, next);
      return true;
    } catch (err) {
      // Group / adjustment / empty layers legitimately have no thumbnail.
      return false;
    } finally {
      if (requestToken === this.thumbRequestTokens.get(layerId)) {
        this.thumbRequestTokens.delete(layerId);
        this.thumbPending.delete(layerId);
      }
    }
  }

  private async loadLayerThumb(layerId: number): Promise<void> {
    const token = ++this.thumbToken;
    const created = await this.ensureLayerThumb(layerId);
    if (token !== this.thumbToken) {
      return;
    }
    const cached = this.layerThumbCache.get(layerId);
    if (cached !== undefined) {
      this.layerThumb = cached;
      if (created) {
        this.layerThumbVersion++;
      }
    }
  }

  private async loadAllLayerThumbs(): Promise<void> {
    if (this.docId === 0) {
      return;
    }
    const token = ++this.thumbQueueToken;
    const docId = this.docId;
    const pending: LayerInfo[] = [];
    for (const layer of this.layers) {
      if (pending.length >= 12) {
        break;
      }
      if (layer.kind === 'Pixel' || layer.kind === 'Shape' || layer.kind === 'Type') {
        pending.push(layer);
      }
    }
    const step = async (index: number): Promise<void> => {
      if (token !== this.thumbQueueToken || this.docId !== docId || index >= pending.length) {
        return;
      }
      const created = await this.ensureLayerThumb(pending[index].id);
      if (token !== this.thumbQueueToken || this.docId !== docId) {
        return;
      }
      if (created) {
        this.layerThumbVersion++;
      }
      setTimeout(() => {
        step(index + 1);
      }, 16);
    };
    setTimeout(() => {
      step(0);
    }, 0);
  }

  private selectLayer(layer: LayerInfo): void {
    this.selectedLayerId = layer.id;
    this.resetPanelHistories();
    this.cancelFilterPickCenter();
    this.layerOpacity = Math.round(layer.opacity * 100);
    this.layerFillOpacity = Math.round((layer.fillOpacity ?? layer.opacity) * 100);
    this.layerBlend = layer.blend ?? 'Normal';
    this.layerNameDraft = layer.name;
    this.loadLayerThumb(layer.id);
    if (layer.kind === 'Adjustment') {
      try {
        this.adjust = Engine.adjustment(this.docId, layer.id);
      } catch (err) {
        this.adjust = emptyAdjustment();
      }
    } else {
      this.adjust = emptyAdjustment();
    }
    this.levelsChannel = this.adjust.levelsData?.space === 'lab' ? 1 : 0;
    this.curvesChannel = this.adjust.curvesData?.space === 'lab' ? 1 : 0;
    this.curvesPointIndex = 0;
    this.levelsEditDocId = 0;
    this.levelsEditLayerId = 0;
    this.curvesEditDocId = 0;
    this.curvesEditLayerId = 0;
    // 切换图层时同步加载该层的效果：失败只写状态栏，不抛到 UI 线程。
    this.loadFx(layer.id);
    // 同一时刻按新图层类型回填编辑分组（非文字/形状图层会自动清空分组，R5.4）。
    this.loadEdit(layer.id);
    // 切换图层时同步回填蒙版状态（C-MASK-UI@1 §D.1）。
    this.loadMask(layer.id);
    // 切层：上一层的变换草稿不能延续到新层（C-XFORM-UI@1 §3.5）。
    this.trResetDraft();
  }

  private async toggleVisible(layer: LayerInfo): Promise<void> {
    try {
      Engine.setLayerVisible(this.docId, layer.id, !layer.visible);
      await this.afterEdit();
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private blendSuffix(mode: string): string {
    if (mode === '' || mode === 'Normal' || mode === 'PassThrough') {
      return '';
    }
    for (const option of BLEND_OPTIONS) {
      if (option.value === mode) {
        return ' · ' + option.label;
      }
    }
    return ' · ' + mode;
  }

  private async renameSelectedLayer(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    const name = this.layerNameDraft.trim();
    if (name.length === 0) {
      this.status = '图层名称不能为空';
      return;
    }
    try {
      Engine.renameLayer(this.docId, this.selectedLayerId, name);
      await this.afterEdit();
      this.status = '已重命名为：' + name;
    } catch (err) {
      this.status = '重命名失败：' + this.messageOf(err as Object);
    }
  }

  private async moveSelectedLayer(delta: number): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      Engine.moveLayer(this.docId, this.selectedLayerId, delta);
      await this.afterEdit();
      this.status = delta > 1 ? '图层已置顶' : (delta === 1 ? '图层已上移' : (delta < -1 ? '图层已置底' : '图层已下移'));
    } catch (err) {
      const message = this.messageOf(err as Object);
      // 已在边界时引擎返回 fail（零副作用）；把英文原文翻译成操作提示。
      if (message.indexOf('already at the edge') >= 0) {
        this.status = delta > 0 ? '图层已在顶部' : '图层已在底部';
      } else {
        this.status = '排序失败：' + message;
      }
    }
  }

  private async duplicateSelectedLayer(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      const outcome = Engine.duplicateLayer(this.docId, this.selectedLayerId);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      for (const layer of flattenLayers(outcome.info.layers, 0)) {
        if (layer.id === outcome.layerId) {
          this.layerNameDraft = layer.name;
          this.layerOpacity = Math.round(layer.opacity * 100);
          this.layerFillOpacity = Math.round((layer.fillOpacity ?? layer.opacity) * 100);
          this.layerBlend = layer.blend ?? 'Normal';
          break;
        }
      }
      await this.afterEdit();
      this.status = '已复制图层';
    } catch (err) {
      this.status = '复制失败：' + this.messageOf(err as Object);
    }
  }

  private async mergeSelectedLayer(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      const outcome = Engine.mergeLayer(this.docId, this.selectedLayerId);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      for (const layer of flattenLayers(outcome.info.layers, 0)) {
        if (layer.id === outcome.layerId) {
          this.layerNameDraft = layer.name;
          this.layerOpacity = Math.round(layer.opacity * 100);
          this.layerFillOpacity = Math.round((layer.fillOpacity ?? layer.opacity) * 100);
          this.layerBlend = layer.blend ?? 'Normal';
          break;
        }
      }
      await this.afterEdit();
      this.status = '已向下合并图层';
    } catch (err) {
      this.status = '合并失败：' + this.messageOf(err as Object);
    }
  }

  private async copyVisibleLayer(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    try {
      this.busy = true;
      const outcome = await Engine.copyVisible(this.docId);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      for (const layer of flattenLayers(outcome.info.layers, 0)) {
        if (layer.id === outcome.layerId) {
          this.layerNameDraft = layer.name;
          this.layerOpacity = Math.round(layer.opacity * 100);
          this.layerFillOpacity = Math.round((layer.fillOpacity ?? layer.opacity) * 100);
          this.layerBlend = layer.blend ?? 'Normal';
          break;
        }
      }
      await this.afterEdit();
      this.status = '已复制可见图层';
    } catch (err) {
      this.status = '复制可见失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async setLayerBlendMode(mode: string): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    this.layerBlend = mode;
    try {
      Engine.setLayerBlend(this.docId, this.selectedLayerId, mode);
      await this.afterEdit();
      this.status = '已切换混合模式';
    } catch (err) {
      this.status = '混合模式失败：' + this.messageOf(err as Object);
    }
  }

  // ===== 剪贴蒙版（C2）=====
  // 当前选中层的剪贴状态：按 id 在扁平列表查行，查不到（无选中 / 已折叠）返回 false。
  // 只读 this.layers，不缓存副本，保证 afterEdit 刷新列表后 chip 与图层行标记同步更新。
  private selectedLayerClipped(): boolean {
    const row = this.layerRowById(this.selectedLayerId);
    return row !== undefined && row.clipped;
  }

  // 切换剪贴蒙版：原生层负责一次 checkpoint，UI 侧成功后只走一次 afterEdit；
  // 失败仅写状态栏（不乐观更新本地草稿，避免面板与实际文档不一致）。
  private async toggleLayerClipped(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    const row = this.layerRowById(this.selectedLayerId);
    if (row === undefined) {
      return;
    }
    const next = !row.clipped;
    try {
      // 以原生返回的实际状态为准（同值空操作时也一致），文案不依赖请求值。
      const applied = Engine.layerClipped(this.docId, row.id, next);
      await this.afterEdit();
      this.status = applied ? '已启用剪贴蒙版' : '已取消剪贴蒙版';
    } catch (err) {
      this.status = '剪贴蒙版失败：' + this.messageOf(err as Object);
    }
  }

  private async commitLayerFillOpacity(value: number): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      Engine.setLayerFillOpacity(this.docId, this.selectedLayerId, value / 100);
      await this.afterEdit();
      this.status = '填充不透明度：' + Math.round(value) + '%';
    } catch (err) {
      this.status = '填充不透明度失败：' + this.messageOf(err as Object);
    }
  }

  private async commitOpacity(value: number): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      Engine.setLayerOpacity(this.docId, this.selectedLayerId, value / 100);
      await this.afterEdit();
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private async removeSelected(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      const removed = this.selectedLayerId;
      Engine.deleteLayer(this.docId, removed);
      this.clearLayerThumbCache(removed);
      this.selectedLayerId = 0;
      this.adjust = emptyAdjustment();
      // 图层已删除：清空 FX 子面板数据与折叠状态。
      this.fxReset();
      // 已删除图层的可编辑参数不能残留（R4.5）。
      this.editReset();
      this.trResetDraft();
      await this.afterEdit();
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  // ===== 图层组（G2）=====
  // 数据流：建组 / 解组 → Engine.layerGroup / layerUngroup（原生层 checkpoint）→ afterEdit 重读并渲染；
  // 折叠开关 → Engine.layerExpanded（不 checkpoint，docRevision 不变）→ refreshLayersOnly 只重读图层列表。

  // 折叠 / 展开组：expanded 由原生层持有，UI 不维护本地镜像；调用后重读文档元数据，
  // 由 flattenLayers 依据新的 expanded 决定是否展开子层（G1 契约）。
  private async toggleGroupExpanded(layer: LayerInfo): Promise<void> {
    if (this.docId === 0 || !layer.isGroup) {
      return;
    }
    const expanded = !layer.expanded;
    try {
      Engine.layerExpanded(this.docId, layer.id, expanded);
      // layerExpanded 不 checkpoint：docRevision 不变，afterEdit 会命中「rev 未变化 → skip」分支而
      // 不刷新 this.layers，所以这里走 refreshLayersOnly（Engine.info + flattenLayers，与 afterEdit 内同一路径）。
      if (!this.refreshLayersOnly()) {
        return;
      }
      // 折叠后若选中层被藏进组内（已不在扁平列表），把选中切到该组本身：避免选中状态与列表脱节，
      // 也保证下一次「建组」能在 this.layers 里找到选中层的 depth。
      if (!expanded && this.layerRowById(this.selectedLayerId) === undefined) {
        const groupRow = this.layerRowById(layer.id);
        if (groupRow !== undefined) {
          this.selectLayer(groupRow);
        }
      }
      this.status = expanded ? '已展开组「' + layer.name + '」' : '已折叠组「' + layer.name + '」';
    } catch (err) {
      this.status = '折叠切换失败：' + this.messageOf(err as Object);
    }
  }

  // 只重读文档元数据并重建扁平图层列表：不渲染、不改渲染缓存（折叠不改变任何像素）。
  // 返回是否成功：调用方据此决定是否覆盖状态栏，避免刷新失败被后续成功文案掩盖。
  private refreshLayersOnly(): boolean {
    if (this.docId === 0) {
      return false;
    }
    try {
      const info = Engine.info(this.docId);
      this.info = info;
      this.layers = flattenLayers(info.layers, 0);
      return true;
    } catch (err) {
      this.status = '刷新图层列表失败：' + this.messageOf(err as Object);
      return false;
    }
  }

  // 按 id 在扁平列表找层；找不到返回 undefined（用于折叠后校验选中层是否仍可见）。
  private layerRowById(layerId: number): LayerInfo | undefined {
    if (layerId === 0) {
      return undefined;
    }
    for (const row of this.layers) {
      if (row.id === layerId) {
        return row;
      }
    }
    return undefined;
  }

  // 建组目标 id 列表（G2 §2）：selectedLayerId + 其「下方」所有同级层（depth 相同且位于其后）。
  // 扁平列表下标 0 为顶层，所以「下方」= 下标递增方向：
  // - 遇到 depth < baseDepth：已跳出当前父容器（父级的下一个兄弟），立即停止，禁止跨容器成组；
  // - depth > baseDepth：选中层（或已收集到的同级组的）子层，随父层整体进入新组，不单独列出；
  // - depth === baseDepth：同级层，收集（选中层本身固定排第一位）。
  private groupCandidateIds(): number[] {
    const ids: number[] = [];
    if (this.selectedLayerId === 0) {
      return ids;
    }
    let start = -1;
    for (let i = 0; i < this.layers.length; i++) {
      if (this.layers[i].id === this.selectedLayerId) {
        start = i;
        break;
      }
    }
    if (start < 0) {
      return ids;
    }
    const baseDepth = this.layers[start].depth;
    ids.push(this.layers[start].id);
    for (let i = start + 1; i < this.layers.length; i++) {
      const row = this.layers[i];
      if (row.depth < baseDepth) {
        break;
      }
      if (row.depth === baseDepth) {
        ids.push(row.id);
      }
    }
    return ids;
  }

  // 新组名：'组 N'，N 从「当前顶层组数 + 1」起；若同名已存在则继续递增，避免重名。
  private nextGroupName(): string {
    let index = this.topGroupCount() + 1;
    let name = '组 ' + index;
    while (this.layerNameExists(name)) {
      index++;
      name = '组 ' + index;
    }
    return name;
  }

  private topGroupCount(): number {
    let count = 0;
    for (const row of this.layers) {
      if (row.isGroup && row.depth === 0) {
        count++;
      }
    }
    return count;
  }

  private layerNameExists(name: string): boolean {
    for (const row of this.layers) {
      if (row.name === name) {
        return true;
      }
    }
    return false;
  }

  // 建组：一次 layerGroup = 一次 checkpoint，成功后只调用一次 afterEdit 刷新图层与画布。
  // 新建空白像素图层（layer.new.layer 的鸿蒙子集）：插到当前选中层之上，未选中则置顶。
  // 新层是空 Raster，选中它并重置文字/形状编辑与蒙版面板，避免沿用上一层的草稿。
  private async createLayer(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    try {
      const outcome = Engine.createLayer(this.docId, this.selectedLayerId, '');
      this.selectedLayerId = outcome.layerId;
      this.editReset();
      this.maskReset();
      await this.afterEdit();
      this.status = '已新建图层';
    } catch (err) {
      this.status = '新建图层失败：' + this.messageOf(err as Object);
    }
  }

  /** 把系统选择器里的照片填入当前选中的像素图层：一次 checkpoint，可撤销。 */
  private async fillSelectedLayerFromPhoto(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0 || this.busy || this.documentClosed) {
      return;
    }
    let isPixelLayer: boolean = false;
    for (const row of this.layers) {
      if (row.id === this.selectedLayerId) {
        isPixelLayer = row.kind === 'Pixel';
        break;
      }
    }
    if (!isPixelLayer) {
      this.status = '填入照片：请先在图层列表选中像素图层';
      return;
    }
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['图片|.png,.jpg,.jpeg,.webp,.bmp,.tif,.tiff,.psd,.psb,.heic,.heif'];
    let uris: string[];
    try {
      uris = await new picker.DocumentViewPicker(getContext(this)).select(options);
    } catch (err) {
      this.status = '选择照片失败：' + this.messageOf(err as Object);
      return;
    }
    if (uris.length === 0) {
      this.status = '已取消填入照片';
      return;
    }
    const generation = this.documentGeneration;
    const uri = uris[0];
    const name = uri.substring(uri.lastIndexOf('/') + 1);
    this.busy = true;
    this.status = '正在填入照片…';
    try {
      const data = this.readPickedFile(uri);
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      const outcome = await Engine.fillLayerFromPhoto(this.docId, this.selectedLayerId, name, this.photoFit, data);
      if (!this.isCurrentDocumentLoad(generation)) {
        return;
      }
      this.clearLayerThumbCache(outcome.layerId);
      await this.afterEdit();
      this.loadLayerThumb(outcome.layerId);
      this.status = '已填入照片：' + name + '（' + outcome.photoWidth + '×' + outcome.photoHeight + '）';
    } catch (err) {
      this.status = '填入照片失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async createLayerGroup(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      this.status = '建组：请先在图层列表选中图层';
      return;
    }
    const ids = this.groupCandidateIds();
    if (ids.length === 0) {
      return;
    }
    try {
      const outcome = Engine.layerGroup(this.docId, ids, this.nextGroupName());
      this.selectedLayerId = outcome.groupId;
      this.editReset();
      this.maskReset();
      await this.afterEdit();
      this.status = '已创建组（' + ids.length + ' 个图层）';
    } catch (err) {
      this.status = '建组失败：' + this.messageOf(err as Object);
    }
  }

  // 解组：仅选中的层是组时可用；子层数量必须在 afterEdit 前取（刷新后该组已不存在）。
  private async ungroupSelected(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      this.status = '解组：请先在图层列表选中一个组';
      return;
    }
    const groupRow = this.layerRowById(this.selectedLayerId);
    if (groupRow === undefined || !groupRow.isGroup) {
      this.status = '解组：当前选中的图层不是组';
      return;
    }
    const childCount = groupRow.children.length;
    try {
      Engine.layerUngroup(this.docId, groupRow.id);
      // 组图层已被删除，原 selectedLayerId 失效：清空选中并重置编辑/蒙版状态，
      // 否则面板会残留一个已不存在的图层名（曾观察到解组后仍显示「组 1」）。
      this.selectedLayerId = 0;
      this.editReset();
      this.maskReset();
      await this.afterEdit();
      this.status = '已解散组（' + childCount + ' 个图层）';
    } catch (err) {
      this.status = '解组失败：' + this.messageOf(err as Object);
    }
  }

  // 建组可用条件：已打开文档 + 选中了图层 + 列表中确实有图层（G2 §4）。
  private groupEnabled(): boolean {
    return this.docId !== 0 && this.selectedLayerId !== 0 && this.layers.length > 0;
  }

  // 解组可用条件：在「建组可用」之上，选中层 isGroup 为 true（G2 §3）。
  private ungroupEnabled(): boolean {
    if (!this.groupEnabled()) {
      return false;
    }
    const row = this.layerRowById(this.selectedLayerId);
    return row !== undefined && row.isGroup;
  }

  // ===== 图层多选与批量操作（S1）=====
  // 数据流：入口按钮切换 multiSelectMode → 点击图层行切换 multiSelected（不调 selectLayer）
  // → 批量按钮调用既有 Engine.deleteLayer / duplicateLayer / layerGroup → 成功后只调一次 afterEdit。

  private isMultiSelected(layerId: number): boolean {
    return this.multiSelected.indexOf(layerId) >= 0;
  }

  // 行内选中态（背景 / 左边条 / 名称色共用）：多选模式以勾选为准，不再显示单选高亮，
  // 避免同一行里出现两种截然不同的选中态造成混淆。
  private layerRowSelected(layerId: number): boolean {
    if (this.multiSelectMode) {
      return this.isMultiSelected(layerId);
    }
    return layerId === this.selectedLayerId;
  }

  // 行背景：多选选中用 #33445c（区别于单选 #2a3d55），未选中与既有底色一致。
  private layerRowBackground(layerId: number): string {
    if (this.multiSelectMode) {
      return this.isMultiSelected(layerId) ? '#33445c' : '#1d2834';
    }
    return layerId === this.selectedLayerId ? '#2a3d55' : '#1d2834';
  }

  // 行左边条宽度：选中行 3、未选中 0；颜色始终是 COLOR_LAYER_ACCENT。
  private layerRowAccentWidth(layerId: number): number {
    return this.layerRowSelected(layerId) ? 3 : 0;
  }

  // 进入 / 退出多选：两种切换都清空已选，避免沿用上一轮选择造成误删。
  // 退出后 selectedLayerId 保持不变，单选面板与图层行高亮自然恢复。
  private toggleMultiSelectMode(): void {
    this.multiSelectMode = !this.multiSelectMode;
    this.multiSelected = [];
    this.status = this.multiSelectMode ? '多选模式：点击图层行勾选，可批量删除/复制/建组' : '已退出多选';
  }

  // 勾选 / 取消勾选单行：数组整体重新赋值，确保 @State 观测到变化并让 ForEach 重建该行。
  private toggleMultiSelected(layerId: number): void {
    const next: number[] = [];
    let removed = false;
    for (const id of this.multiSelected) {
      if (id === layerId) {
        removed = true;
      } else {
        next.push(id);
      }
    }
    if (!removed) {
      next.push(layerId);
    }
    this.multiSelected = next;
  }

  private multiAllSelected(): boolean {
    if (this.layers.length === 0) {
      return false;
    }
    for (const row of this.layers) {
      if (!this.isMultiSelected(row.id)) {
        return false;
      }
    }
    return true;
  }

  // 全选当前扁平列表里的行 / 清空已选。折叠组的子层不在扁平列表内，因此不参与全选。
  private toggleMultiSelectAll(): void {
    if (this.multiAllSelected()) {
      this.multiSelected = [];
      return;
    }
    const ids: number[] = [];
    for (const row of this.layers) {
      ids.push(row.id);
    }
    this.multiSelected = ids;
  }

  // 批量成功后的统一收尾：退出多选并清空已选（退出后恢复单选，selectedLayerId 不变）。
  private exitMultiSelect(): void {
    this.multiSelectMode = false;
    this.multiSelected = [];
  }

  // 复制 id 列表：批量操作遍历的是快照，避免执行过程中状态变化影响循环范围。
  private copyIds(ids: number[]): number[] {
    const out: number[] = [];
    for (const id of ids) {
      out.push(id);
    }
    return out;
  }

  // 判断某层是否有「也被选中的祖先」：批量删除父组时子层随父组一并消失，
  // 再单独删该子层必然报错，所以删除前先剔除这类后代，只对选中集里的根层调用 deleteLayer。
  private hasSelectedAncestor(layerId: number): boolean {
    const info = this.info;
    if (info === undefined) {
      return false;
    }
    return this.findSelectedAncestor(info.layers, layerId, false);
  }

  private findSelectedAncestor(nodes: LayerInfo[], layerId: number, ancestorSelected: boolean): boolean {
    for (const node of nodes) {
      if (node.id === layerId) {
        return ancestorSelected;
      }
      if (this.findSelectedAncestor(node.children, layerId, ancestorSelected || this.isMultiSelected(node.id))) {
        return true;
      }
    }
    return false;
  }

  // 批量删除（D2）：一次 layerDeleteMany = 一次 checkpoint，撤销可整批恢复；
  // 不再逐个 deleteLayer（旧实现每层一次 checkpoint，撤销一次只能恢复一层）。
  // 提交前仍沿用既有「剔除被勾选祖先的后代」逻辑，只把选中集里的根层交给原生，
  // 与原生内部的后代剔除互为兜底；deleted 为原生返回的真实删除数，不再自行重复计数。
  // deleted === 0 时不刷新、不清空多选，状态栏给出原因，便于用户保留选择重试。
  private async deleteMultiSelected(): Promise<void> {
    if (this.docId === 0 || this.multiSelected.length === 0) {
      return;
    }
    const targets: number[] = [];
    for (const id of this.copyIds(this.multiSelected)) {
      if (!this.hasSelectedAncestor(id)) {
        targets.push(id);
      }
    }
    if (targets.length === 0) {
      // 防御分支：每次勾选至少有一个根层，正常不会出现；避免把空数组交给原生。
      this.status = '批量删除失败：没有可删除的图层';
      return;
    }
    // 单选层是否也在本次勾选内：删除前记录，避免刷新后按列表反查不到而误判（折叠组内的层不在扁平列表）。
    const selectedWillBeRemoved = this.selectedLayerId !== 0 && this.isMultiSelected(this.selectedLayerId);
    try {
      const deleted: number = Engine.layerDeleteMany(this.docId, targets);
      if (deleted === 0) {
        // 一层都没删掉：文档未变，不调 afterEdit，也不清空多选。
        this.status = '批量删除失败：没有可删除的图层';
        return;
      }
      for (const layerId of targets) {
        this.clearLayerThumbCache(layerId);
      }
      // 单选层也在本次删除内：先清空单选再刷新，避免 afterEdit 按已不存在的图层回填蒙版/缩略图。
      // 选中面板以 selectedLayerId === 0 整体不渲染，因此不需要额外清理 FX / 编辑 / 蒙版草稿
      // （下一次 selectLayer 会按新图层重新载入），也就不触碰这些既有子系统的逻辑。
      if (selectedWillBeRemoved) {
        this.selectedLayerId = 0;
        this.adjust = emptyAdjustment();
      }
      await this.afterEdit();
      this.exitMultiSelect();
      this.status = '已删除 ' + deleted + ' 个图层';
    } catch (err) {
      this.status = '批量删除失败：' + this.messageOf(err as Object);
    }
  }

  // 批量复制：一次 duplicateLayerMany = 一次 checkpoint；失败保留多选。
  private async duplicateMultiSelected(): Promise<void> {
    if (this.docId === 0 || this.multiSelected.length === 0) {
      return;
    }
    try {
      const ids = this.copyIds(this.multiSelected);
      const outcome = Engine.duplicateLayerMany(this.docId, JSON.stringify(ids));
      for (const id of outcome.layerIds) {
        // 新副本的缩略图缓存键从空开始，清一次防止复用旧图。
        this.clearLayerThumbCache(id);
      }
      await this.afterEdit();
      this.exitMultiSelect();
      // 新副本没有缩略图缓存：走既有分帧队列补齐（已缓存层会被跳过，不重复生成）。
      this.loadAllLayerThumbs();
      this.status = '已复制 ' + outcome.layerIds.length + ' 个图层';
    } catch (err) {
      this.status = '批量复制失败：' + this.messageOf(err as Object);
    }
  }

  // 批量建组：一次 layerGroup = 一次 checkpoint；成功后只调用一次 afterEdit。
  // 失败保留多选（不清空、不退出），便于用户调整选择后重试。
  private async groupMultiSelected(): Promise<void> {
    if (this.docId === 0 || this.multiSelected.length === 0) {
      return;
    }
    const ids = this.copyIds(this.multiSelected);
    try {
      Engine.layerGroup(this.docId, ids, this.nextGroupName());
      await this.afterEdit();
      this.exitMultiSelect();
      this.status = '已创建组（' + ids.length + ' 个图层）';
    } catch (err) {
      this.status = '批量建组失败：' + this.messageOf(err as Object);
    }
  }

  // ===== 图层二次编辑（文字 / 形状）=====
  // 数据流：loadEdit 从原生层读 LayerEditInfo → @State 草稿 → 分组控件 → applyEdit 单次提交 → afterEdit。
  // 拖动期间（beginMove / updateMove）只写普通字段与 status，严禁 afterEdit / renderPixels / preview / scheduleDetail。

  // 清空编辑草稿与进行中的移动状态：文档切换、删除图层、撤销/重做、离开页面时调用。
  private editReset(): void {
    this.editKind = '';
    this.editText = '';
    this.editSize = 48;
    this.editSizeBase = 48;
    this.editFontFamily = 'Inter';
    this.editColor = '#ffffff';
    this.editShapeKind = '';
    this.editFillColor = '#e5484d';
    this.editFillEditable = true;
    this.editStrokeColor = '#ffffff';
    this.editStrokeEditable = true;
    this.editStrokeWidth = 0;
    this.editStrokeWidthBase = 0;
    this.editPosX = 0;
    this.editPosY = 0;
    this.cancelMove();
  }

  // 按 id 查图层 kind；查不到返回 ''（用于类型门控，避免"切换图层后旧分组还在"的错配）。
  private layerKindById(layerId: number): string {
    for (const layer of this.layers) {
      if (layer.id === layerId) {
        return layer.kind;
      }
    }
    return '';
  }

  private selectedLayerKind(): string {
    if (this.selectedLayerId === 0) {
      return '';
    }
    return this.layerKindById(this.selectedLayerId);
  }

  // 读取单层可编辑参数并回填草稿。
  // 非 Type/Shape 图层不发引擎调用（R5.5 / R9.4）：避免选中像素/组图层时出现"读取失败"噪声。
  private loadEdit(layerId: number): void {
    if (this.docId === 0 || layerId === 0) {
      this.editReset();
      return;
    }
    const kind = this.layerKindById(layerId);
    if (kind !== 'Type' && kind !== 'Shape') {
      this.editReset();
      return;
    }
    try {
      this.fillEditDraft(Engine.layerEditGet(this.docId, layerId));
    } catch (err) {
      this.editReset();
      this.status = '读取图层参数失败：' + this.messageOf(err as Object);
    }
  }

  // 用引擎返回的 LayerEditInfo 回填全部草稿（纯赋值，不抛异常）。
  // 颜色字段是 [b,g,r,a]，一律经 rgbaToHex 转回 '#rrggbb'，不做通道交换（R7.1）。
  private fillEditDraft(edit: LayerEditInfo): void {
    this.editKind = edit.kind;
    this.editText = edit.text;
    this.editSize = edit.size;
    this.editSizeBase = edit.size;
    this.editFontFamily = edit.fontFamily === '' ? 'Inter' : edit.fontFamily;
    this.editColor = this.rgbaToHex(edit.color);
    this.editShapeKind = edit.shapeKind;
    this.editFillColor = this.rgbaToHex(edit.fillColor);
    this.editFillEditable = edit.fillEditable;
    this.editStrokeColor = this.rgbaToHex(edit.strokeColor);
    this.editStrokeEditable = edit.strokeEditable;
    this.editStrokeWidth = edit.strokeWidth;
    this.editStrokeWidthBase = edit.strokeWidth;
    this.editPosX = edit.x;
    this.editPosY = edit.y;
  }

  // 0..1 浮点分量 → 两位十六进制；NaN/Infinity/越界一律钳到 [0,1]，保证往返误差 ≤1/255。
  private channelHex(value: number): string {
    const finite = Number.isFinite(value) ? value : 0;
    const clamped = Math.min(1, Math.max(0, finite));
    const hex = Math.round(clamped * 255).toString(16);
    return hex.length < 2 ? '0' + hex : hex;
  }

  // [b, g, r, a]（引擎 BGR 顺序）→ '#rrggbb'；与 hexToRgba 互为逆运算，禁止任何通道交换（R7.1）。
  private rgbaToHex(color: number[]): string {
    const b = color.length > 0 ? color[0] : 0;
    const g = color.length > 1 ? color[1] : 0;
    const r = color.length > 2 ? color[2] : 0;
    return '#' + this.channelHex(r) + this.channelHex(g) + this.channelHex(b);
  }

  // 字体候选：内置 Inter + 已注册的系统字体族（可为空）。
  private editFontOptions(): string[] {
    const options: string[] = ['Inter'];
    if (this.textFontReady && this.textFontName !== '' && this.textFontName !== 'Inter') {
      options.push(this.textFontName);
    }
    return options;
  }

  // 分组可见性：必须"有选中层 + editKind 是 Type/Shape + editKind 与选中层真实 kind 一致"（R5.1 / R5.4）。
  private editGroupVisible(): boolean {
    if (this.selectedLayerId === 0 || (this.editKind !== 'Type' && this.editKind !== 'Shape')) {
      return false;
    }
    return this.editKind === this.selectedLayerKind();
  }

  // 切换工具时的入口提示；文案与 C-EDIT-UI@1 §F 一致。
  private editMoverHint(): string {
    if (this.selectedLayerId === 0) {
      return '移动：请先在图层列表选中文字或形状图层';
    }
    const kind = this.selectedLayerKind();
    if (kind !== 'Type' && kind !== 'Shape') {
      return '移动：当前选中的是 ' + kind + '，仅支持文字/形状图层';
    }
    return '移动：拖动后松手提交';
  }

  // 视觉（R5.3）：文字用青柠系、形状用靛蓝系，风格与 FX 子面板一致但配色可区分。
  private editAccent(): string {
    return this.editKind === 'Type' ? COLOR_TYPE_ACCENT : COLOR_SHAPE_ACCENT;
  }

  private editCardBg(): string {
    return this.editKind === 'Type' ? COLOR_TYPE_CARD : COLOR_SHAPE_CARD;
  }

  private editTitle(): string {
    return this.editKind === 'Type' ? '文字编辑' : '形状编辑';
  }

  private editTitleColor(): string {
    return this.editKind === 'Type' ? '#d9f99d' : '#c7d2fe';
  }

  private editMutedColor(): string {
    return this.editKind === 'Type' ? '#8fae63' : '#8a86c8';
  }

  // target 只接受常量 'text' / 'fill' / 'stroke'；选中态一律从这里读 this.* 状态（不传状态值给 Builder）。
  private editDotSelected(target: string, color: string): boolean {
    if (target === 'text') {
      return this.editColor === color;
    }
    if (target === 'fill') {
      return this.editFillColor === color;
    }
    if (target === 'stroke') {
      return this.editStrokeColor === color;
    }
    return false;
  }

  private editPickColor(target: string, color: string): void {
    if (target === 'text') {
      this.commitEditTextColor(color);
    } else if (target === 'fill') {
      this.commitEditFill(color);
    } else if (target === 'stroke') {
      this.commitEditStroke(color);
    }
  }

  // 色盘可用性：非纯色填充/描边置灰（R2.6）。
  private editPaletteEnabled(target: string): boolean {
    if (target === 'fill') {
      return this.editFillEditable;
    }
    if (target === 'stroke') {
      return this.editStrokeEditable;
    }
    return true;
  }

  // 统一提交：一次 apply = 一次 checkpoint（引擎侧保证）；成功后只调用一次 afterEdit（R8.2）。
  // 失败：引擎侧零副作用、画面不变；这里回读真实值并展示原生错误文本（R4.2 / R6.2）。
  private async applyEdit(patch: EditPatch, okText: string): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      this.status = '编辑：请先在图层列表选中文字或形状图层';
      return;
    }
    const layerId = this.selectedLayerId;
    try {
      // 诊断：记录提交补丁与 revision 变化，用于区分「重复提交同一值（无变化）」与
      // 「引擎已写回但渲染结果相同（如框文本溢出被裁切）」这两种都表现为画面不动的情形。
      const beforeRev = Engine.revision(this.docId);
      const payload = JSON.stringify(patch);
      const applied: LayerEditInfo = Engine.layerEditApply(this.docId, layerId, payload);
      const afterRev = Engine.revision(this.docId);
      this.perf('edit apply rev=' + beforeRev + '->' + afterRev + ' payload=' + payload);
      this.fillEditDraft(applied);
      await this.afterEdit();
      this.status = okText;
    } catch (err) {
      this.status = '编辑失败：' + this.messageOf(err as Object);
      this.loadEdit(layerId);
    }
  }

  // 文字内容只在点「应用」时提交，避免每敲一个字都 checkpoint（R1.2 / R1.6）。
  private async commitEditText(): Promise<void> {
    if (this.editText.trim() === '') {
      this.status = '文字内容不能为空';
      return;
    }
    await this.applyEdit({ text: this.editText }, '已更新文字内容');
  }

  // 字号/描边宽度滑块：与基线完全相同视为无变化（R4.3、§1.3 示例 1），不写文档。
  private async commitEditSize(value: number): Promise<void> {
    if (Math.abs(value - this.editSizeBase) < 0.01) {
      this.status = '字号未改变';
      return;
    }
    await this.applyEdit({ size: value }, '已更新字号 ' + Math.round(value) + 'pt');
  }

  private async commitEditTextColor(hex: string): Promise<void> {
    this.editColor = hex;
    await this.applyEdit({ color: this.hexToRgba(hex) }, '已更新文字颜色');
  }

  private async commitEditFont(family: string): Promise<void> {
    this.editFontFamily = family;
    await this.applyEdit({ fontFamily: family }, '已更新字体：' + family);
  }

  private async commitEditFill(hex: string): Promise<void> {
    if (!this.editFillEditable) {
      this.status = '渐变/图案填充暂不支持在此编辑';
      return;
    }
    this.editFillColor = hex;
    await this.applyEdit({ fillColor: this.hexToRgba(hex) }, '已更新形状填充');
  }

  private async commitEditStroke(hex: string): Promise<void> {
    if (!this.editStrokeEditable) {
      this.status = '该图层没有可编辑的描边';
      return;
    }
    // 当前无描边（宽度 0）时点击颜色默认给 1px，避免"点了没反应"（C-EDIT-UI@1 §B）。
    const width = this.editStrokeWidth > 0 ? this.editStrokeWidth : 1;
    this.editStrokeColor = hex;
    this.editStrokeWidth = width;
    await this.applyEdit({ strokeColor: this.hexToRgba(hex), strokeWidth: width }, '已更新描边颜色');
  }

  private async commitEditStrokeWidth(value: number): Promise<void> {
    if (Math.abs(value - this.editStrokeWidthBase) < 0.01) {
      this.status = '描边宽度未改变';
      return;
    }
    const okText = value <= 0 ? '已移除描边' : '已更新描边宽度 ' + Math.round(value) + 'px';
    await this.applyEdit({ strokeWidth: value, strokeColor: this.hexToRgba(this.editStrokeColor) }, okText);
  }

  // ----- 移动工具（C-EDIT-UI@1 §D）：Down 只记录起点，Move 只更新位移与状态栏，Up 单次提交 -----

  private beginMove(x: number, y: number): void {
    if (this.docId === 0 || this.info === undefined || this.displayScale() <= 0) {
      return;
    }
    if (this.selectedLayerId === 0) {
      this.status = '移动：请先在图层列表选中文字或形状图层';
      return;
    }
    const kind = this.selectedLayerKind();
    if (kind !== 'Type' && kind !== 'Shape') {
      this.status = '移动：当前选中的是 ' + kind + '，仅支持文字/形状图层';
      return;
    }
    this.moveStartScreenX = x;
    this.moveStartScreenY = y;
    this.moveCurrentScreenX = x;
    this.moveCurrentScreenY = y;
    this.moveStartDocX = this.screenToDocX(x);
    this.moveStartDocY = this.screenToDocY(y);
    this.moveDx = 0;
    this.moveDy = 0;
    this.movingLayer = true;
    this.status = '移动：拖动后松手提交';
  }

  // 只在拖动过程中更新位移与状态栏；不请求引擎渲染、不递增 revision（R3.2 / R8.1）。
  private updateMove(x: number, y: number): void {
    if (!this.movingLayer) {
      return;
    }
    this.moveCurrentScreenX = x;
    this.moveCurrentScreenY = y;
    this.moveDx = this.screenToDocX(x) - this.moveStartDocX;
    this.moveDy = this.screenToDocY(y) - this.moveStartDocY;
    this.status = '移动中 dx=' + Math.round(this.moveDx) + ' dy=' + Math.round(this.moveDy);
  }

  // 松手提交：屏幕累计位移 < 2px 或文档位移可忽略则丢弃（R3.5）。
  // 位移在提交前清零，提交失败也不残留"半提交"状态。
  private async commitMove(): Promise<void> {
    if (!this.movingLayer) {
      return;
    }
    this.movingLayer = false;
    const screenDistance = Math.abs(this.moveCurrentScreenX - this.moveStartScreenX) +
      Math.abs(this.moveCurrentScreenY - this.moveStartScreenY);
    const dx = this.moveDx;
    const dy = this.moveDy;
    this.moveDx = 0;
    this.moveDy = 0;
    if (screenDistance < 2 || (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01)) {
      this.status = '移动：位移太小，未提交';
      return;
    }
    await this.applyEdit({ dx: dx, dy: dy }, '已移动图层');
  }

  private cancelMove(): void {
    this.movingLayer = false;
    this.moveDx = 0;
    this.moveDy = 0;
  }

  // ===== 图层蒙版（C-MASK-UI@1）=====
  // 数据流：loadMask 从 Engine 读取 LayerMaskInfo → @State 草稿 → MaskCard 控件 → maskCommit 单次提交 → afterEdit。
  // 约束：所有成功路径只经 maskCommit 调用一次 afterEdit；滑块拖动期间只写 maskDensity / maskFeather 草稿。

  // 可挂蒙版的图层类型：像素 / 形状 / 文字 / 调整（组 / 填充 / 智能对象不出现蒙版分组）。
  private maskSupported(): boolean {
    if (this.selectedLayerId === 0) {
      return false;
    }
    const kind = this.selectedLayerKind();
    return kind === 'Pixel' || kind === 'Shape' || kind === 'Type' || kind === 'Adjustment';
  }

  // D2 智能抠图仅支持像素图层（Rust 侧同约束，UI 先置灰避免无效调用）。
  private maskRasterSupported(): boolean {
    return this.selectedLayerId !== 0 && this.selectedLayerKind() === 'Pixel';
  }

  // 智能抠图：调用离线 Select Subject + 边缘细化生成非破坏性蒙版，成功后统一走 afterEdit。
  private async smartCutout(): Promise<void> {
    if (!this.maskRasterSupported() || this.docId === 0 || this.busy) {
      return;
    }
    const layerId = this.selectedLayerId;
    try {
      this.busy = true;
      const startedAt = Date.now();
      const beforeRev = Engine.revision(this.docId);
      const out: CutoutOutcome = await Engine.cutoutRemoveBackground(this.docId, layerId, true);
      const afterRev = Engine.revision(this.docId);
      this.perf('cutout rev=' + beforeRev + '->' + afterRev +
        ' calls=1 ms=' + (Date.now() - startedAt) +
        ' bounds=' + out.bounds.join(','));
      await this.afterEdit();
      this.loadMask(layerId);
      this.status = '已抠出主体（非破坏性蒙版，可撤销）';
    } catch (err) {
      this.status = '智能抠图失败：' + this.messageOf(err as Object);
      this.loadMask(layerId);
    } finally {
      this.busy = false;
    }
  }

  // 回落空状态：切层 / 撤销 / 重做 / 读取失败时调用（不写文档）。
  private maskReset(): void {
    this.maskInfo = { present: false, enabled: true, linked: true, density: 1, feather: 0 };
    this.maskDensity = 100;
    this.maskFeather = 0;
    this.maskOpen = true;
  }

  // 读取单层蒙版状态并回填草稿；失败静默回落（切层时的读取噪声不覆盖状态栏）。
  private loadMask(layerId: number): void {
    if (this.docId === 0 || layerId === 0) {
      this.maskReset();
      return;
    }
    try {
      const info = Engine.layerMaskGet(this.docId, layerId);
      this.maskInfo = info;
      this.maskDensity = Math.round(info.density * 100);
      this.maskFeather = Math.round(info.feather);
    } catch (err) {
      this.maskReset();
    }
  }

  // 唯一提交入口（C-MASK-UI@1 §C）：调用原生写操作 → afterEdit 单路径 → 回填 → 状态栏。
  // 失败时不调 afterEdit，只写错误前缀文案并按当前文档状态回填。
  private async maskCommit(op: () => LayerMaskInfo, okText: string): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      this.status = '蒙版：请先在图层列表选中图层';
      return;
    }
    const layerId = this.selectedLayerId;
    try {
      const startedAt = Date.now();
      const beforeRev = Engine.revision(this.docId);
      const next = op();
      const afterRev = Engine.revision(this.docId);
      this.maskInfo = next;
      this.maskDensity = Math.round(next.density * 100);
      this.maskFeather = Math.round(next.feather);
      this.perf('mask apply rev=' + beforeRev + '->' + afterRev +
        ' key=- hit=false calls=1 ms=' + (Date.now() - startedAt));
      await this.afterEdit();
      this.loadMask(layerId);
      this.status = okText;
    } catch (err) {
      this.status = '蒙版操作失败：' + this.messageOf(err as Object);
      this.loadMask(layerId);
    }
  }

  private async addMaskReveal(): Promise<void> {
    await this.maskCommit(() => Engine.layerMaskAdd(this.docId, this.selectedLayerId, 'reveal'),
      '已添加蒙版（显示全部）');
  }

  private async addMaskHide(): Promise<void> {
    await this.maskCommit(() => Engine.layerMaskAdd(this.docId, this.selectedLayerId, 'hide'),
      '已添加蒙版（隐藏全部）');
  }

  // 用当前选区生成蒙版；无选区时 UI 已禁用，这里再守一层（不发原生调用）。
  private async fillMaskReveal(): Promise<void> {
    if (!this.selectionActive) {
      this.status = '未选择区域：请先用选区工具框选';
      return;
    }
    await this.maskCommit(() => Engine.layerMaskFillFromSelection(this.docId, this.selectedLayerId, 'reveal'),
      '已用选区生成蒙版（选区内显示）');
  }

  private async fillMaskHide(): Promise<void> {
    if (!this.selectionActive) {
      this.status = '未选择区域：请先用选区工具框选';
      return;
    }
    await this.maskCommit(() => Engine.layerMaskFillFromSelection(this.docId, this.selectedLayerId, 'hide'),
      '已用选区生成蒙版（选区内隐藏）');
  }

  // 启用/停用只切 enabled；原生层对“无变化”不写文档（R3.4）。
  private async toggleMaskEnabled(): Promise<void> {
    const nextEnabled = !this.maskInfo.enabled;
    await this.maskCommit(
      () => Engine.layerMaskSet(this.docId, this.selectedLayerId, '{"enabled":' + (nextEnabled ? 'true' : 'false') + '}'),
      nextEnabled ? '已启用蒙版' : '已停用蒙版');
  }

  // 密度：草稿 0..100，提交前与回读值比较；相同则提示“密度未改变”且不发原生调用（R4.5）。
  private async commitMaskDensity(value: number): Promise<void> {
    const current = Math.round(this.maskInfo.density * 100);
    if (Math.abs(value - current) < 0.5) {
      this.status = '密度未改变';
      return;
    }
    await this.maskCommit(
      () => Engine.layerMaskSet(this.docId, this.selectedLayerId, '{"density":' + (value / 100) + '}'),
      '已更新蒙版密度');
  }

  private async commitMaskFeather(value: number): Promise<void> {
    const current = this.maskInfo.feather;
    if (Math.abs(value - current) < 0.5) {
      this.status = '羽化未改变';
      return;
    }
    await this.maskCommit(
      () => Engine.layerMaskSet(this.docId, this.selectedLayerId, '{"feather":' + value + '}'),
      '已更新蒙版羽化');
  }

  // 应用蒙版：把生效值（含密度/羽化）烘焙进像素并移除蒙版，仅像素层可用（R5）。
  private async applyMask(): Promise<void> {
    const kind = this.selectedLayerKind();
    if (kind === 'Adjustment') {
      this.status = '调整图层不可应用蒙版';
      return;
    }
    if (kind !== 'Pixel') {
      this.status = '形状 / 文字图层需先栅格化（本轮不提供）';
      return;
    }
    await this.maskCommit(() => Engine.layerMaskApply(this.docId, this.selectedLayerId), '已应用蒙版');
  }

  private async removeMask(): Promise<void> {
    await this.maskCommit(() => Engine.layerMaskRemove(this.docId, this.selectedLayerId), '已删除蒙版');
  }

  // ===== 图层自由变换（C-XFORM-UI@1）=====
  // 数据流：滑块只写 5 个草稿 → 「应用」单次 Engine.layerTransform（原生层一次 checkpoint）
  // → afterEdit 单路径刷新 → 草稿归零 → 状态栏。失败只写状态栏且保留草稿，便于修正后重试。

  // 类型门控（§3.4）：Adjustment / Fill 不支持变换，分组整体显示为禁用。
  private trSupported(): boolean {
    if (this.selectedLayerId === 0) {
      return false;
    }
    const kind = this.selectedLayerKind();
    return kind !== 'Adjustment' && kind !== 'Fill';
  }

  // 草稿是否偏离默认值（100/100/0/0/0）：默认态「应用」禁用，点击也不调引擎（§3.4）。
  private trDirty(): boolean {
    return this.trScaleX !== 100 || this.trScaleY !== 100 || this.trAngle !== 0 ||
      this.trDx !== 0 || this.trDy !== 0;
  }

  // 只把 5 个滑块归零，绝不写文档（§3.3「重置草稿」）；切层/删除/撤销/重做/换文档/离开页面复用。
  private trResetDraft(): void {
    this.trScaleX = 100;
    this.trScaleY = 100;
    this.trAngle = 0;
    this.trDx = 0;
    this.trDy = 0;
  }

  // 内容包围盒摘要（§3.3）：LayerInfo 现含 contentBounds（pc_info 经 layer_json 输出，
  // transform_content_bounds 口径：组取画板/子层并集，非组取 surface.content_bounds）。
  // 有真实尺寸时显示 W × H；空层/未栅格化回退「内容 —」。
  private trBoundsLabel(): string {
    const row = this.layerRowById(this.selectedLayerId);
    if (row === undefined) {
      return '内容 —';
    }
    const b = row.contentBounds;
    if (b === undefined || b.length < 4) {
      return '内容 —';
    }
    const w = Math.round(b[2] - b[0]);
    const h = Math.round(b[3] - b[1]);
    if (w <= 0 || h <= 0) {
      return '内容 —';
    }
    return w + ' × ' + h;
  }

  // 唯一提交入口（§3.4）：相对当前状态提交一次；成功后草稿归零，失败保留草稿。
  private async applyTransform(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      this.status = '变换：请先在图层列表选中图层';
      return;
    }
    if (!this.trSupported()) {
      this.status = '该图层类型不支持变换';
      return;
    }
    if (!this.trDirty()) {
      return;
    }
    const layerId = this.selectedLayerId;
    try {
      Engine.layerTransform(this.docId, layerId, JSON.stringify({
        scaleX: this.trScaleX / 100,
        scaleY: this.trScaleY / 100,
        angle: this.trAngle,
        dx: this.trDx,
        dy: this.trDy
      }));
      await this.afterEdit();
      this.trResetDraft();
      this.status = '已应用变换';
    } catch (err) {
      this.status = '变换失败：' + this.messageOf(err as Object);
    }
  }

  // ===== 图层样式（FX）=====

  // 清空 FX 状态：打开新文档、删除图层时使用。
  private fxReset(): void {
    this.fxCancelSliderEdit();
    this.fxInfo = { enabled: true, items: [] };
    this.fxOpen = false;
    this.fxKind = 'dropShadow';
    this.fxSyncDraft();
  }

  // 从引擎读取指定图层的效果；失败时回落为空状态并写状态栏。
  private loadFx(layerId: number): void {
    this.fxCancelSliderEdit();
    if (this.docId === 0 || layerId === 0) {
      this.fxReset();
      return;
    }
    try {
      this.fxInfo = Engine.layerEffects(this.docId, layerId);
    } catch (err) {
      this.fxInfo = { enabled: true, items: [] };
      this.status = '读取图层样式失败：' + this.messageOf(err as Object);
    }
    this.fxSyncDraft();
  }

  // 返回同类实例中 index 最小的一个；没有则 undefined。
  private fxItem(kind: string): LayerEffectInfo | undefined {
    let found: LayerEffectInfo | undefined = undefined;
    for (const item of this.fxInfo.items) {
      if (item.kind !== kind) {
        continue;
      }
      if (found === undefined || item.index < found.index) {
        found = item;
      }
    }
    return found;
  }

  private fxCount(kind: string): number {
    let count = 0;
    for (const item of this.fxInfo.items) {
      if (item.kind === kind) {
        count = count + 1;
      }
    }
    return count;
  }

  // 引擎数值字段可能缺失（未支持类型只保证 index/kind/label/enabled），这里做防御式取值。
  private fxNumber(value: number, fallback: number): number {
    const raw: number | undefined = value;
    if (raw === undefined || Number.isNaN(raw)) {
      return fallback;
    }
    return raw;
  }

  private fxEnabledOf(kind: string): boolean {
    const item = this.fxItem(kind);
    return item !== undefined && item.enabled;
  }

  private fxKindLabel(kind: string): string {
    if (kind === 'dropShadow') {
      return '投影';
    }
    if (kind === 'stroke') {
      return '描边';
    }
    if (kind === 'outerGlow') {
      return '发光';
    }
    if (kind === 'innerShadow') {
      return '内阴影';
    }
    if (kind === 'innerGlow') {
      return '内发光';
    }
    if (kind === 'gradientOverlay') {
      return '渐变叠加';
    }
    if (kind === 'bevelEmboss') {
      return '斜面与浮雕';
    }
    return '样式';
  }

  // 分组标题：多实例时显示数量，例如「投影 ×2」。
  private fxGroupTitle(label: string, kind: string): string {
    const count = this.fxCount(kind);
    return count > 1 ? label + ' ×' + count : label;
  }

  // 七组各用一个强调色点 + 3px 左边条做区分（分组卡片底色仍按契约保持 #22303f / #2a3d55）。
  // 既有三组色值冻结不变，新增四组取 C-FX-UI@2 视觉值表。
  private fxGroupAccent(kind: string): string {
    if (kind === 'dropShadow') {
      return '#6ea8ff';
    }
    if (kind === 'stroke') {
      return '#5ad1c4';
    }
    if (kind === 'outerGlow') {
      return '#f7b955';
    }
    if (kind === 'innerShadow') {
      return FX_ACCENT_INNER_SHADOW;
    }
    if (kind === 'innerGlow') {
      return FX_ACCENT_INNER_GLOW;
    }
    if (kind === 'gradientOverlay') {
      return FX_ACCENT_GRADIENT;
    }
    return FX_ACCENT_BEVEL;
  }

  private fxDefaultOpacity(kind: string): number {
    return kind === 'stroke' ? 100 : 75;
  }

  private fxDefaultColor(kind: string): string {
    return kind === 'outerGlow' ? '#ffffff' : '#111827';
  }

  private fxDefaultBlur(kind: string): number {
    return kind === 'stroke' ? 3 : 5;
  }

  private fxHex2(value: number): string {
    const clamped = value < 0 ? 0 : (value > 255 ? 255 : value);
    const text = clamped.toString(16);
    return text.length === 1 ? '0' + text : text;
  }

  // 引擎颜色数组为 BGR（hexToRgba 的输出）；此处仅用于色板选中反演，提交时仍由 hexToRgba 产出 BGR。
  private fxHexFromColor(color: number[], fallback: string): string {
    const raw: number[] | undefined = color;
    if (raw === undefined || raw.length < 3) {
      return fallback;
    }
    const b = Math.round(this.fxNumber(raw[0], 0) * 255);
    const g = Math.round(this.fxNumber(raw[1], 0) * 255);
    const r = Math.round(this.fxNumber(raw[2], 0) * 255);
    return '#' + this.fxHex2(r) + this.fxHex2(g) + this.fxHex2(b);
  }

  private fxPositionOf(item: LayerEffectInfo): string {
    const value: string | undefined = item.position;
    if (value === undefined || value.length === 0) {
      return 'outside';
    }
    return value;
  }

  // 以 fxInfo 为准刷新草稿：无实例时回到该类型的默认值。
  // 新增四组的 18 个标量同样由这里回填（切换图层 loadFx → fxSyncDraft 即可全量恢复）。
  private fxSyncDraft(): void {
    const item = this.fxItem(this.fxKind);
    if (item === undefined) {
      this.fxOpacity = this.fxDefaultOpacity(this.fxKind);
      this.fxAngle = 120;
      this.fxDistance = 5;
      this.fxBlur = this.fxDefaultBlur(this.fxKind);
      this.fxSpread = 0;
      this.fxWidth = 3;
      this.fxPosition = 'outside';
      this.fxColor = this.fxDefaultColor(this.fxKind);
    } else {
      this.fxOpacity = Math.round(this.fxNumber(item.opacity, 0.75) * 100);
      this.fxAngle = Math.round(this.fxNumber(item.angle, 120));
      if (this.fxKind === 'gradientOverlay' && item.gradient !== undefined) {
        // 渐变的角度在响应里位于 gradient.angle（顶层 angle 不含），必须据此回填。
        this.fxAngle = Math.round(this.fxOptionalNumber(item.gradient.angle, 90));
      }
      this.fxDistance = Math.round(this.fxNumber(item.distance, 5));
      if (this.fxKind === 'stroke') {
        this.fxWidth = Math.round(this.fxNumber(item.size, 3));
        this.fxBlur = 5;
      } else {
        this.fxBlur = Math.round(this.fxNumber(item.size, 5));
        this.fxWidth = 3;
      }
      this.fxSpread = Math.round(this.fxNumber(item.spread, 0) * 100);
      this.fxPosition = this.fxPositionOf(item);
      this.fxColor = this.fxHexFromColor(item.color, this.fxDefaultColor(this.fxKind));
    }
    this.fxSyncGradientDraft(item);
    this.fxSyncGlowDraft(item);
    this.fxSyncBevelDraft(item);
  }

  // 渐变草稿回填：只编辑首尾色标颜色，位置（p）与中间色标一律原样保留（R3.4）。
  private fxSyncGradientDraft(item: LayerEffectInfo | undefined): void {
    if (item === undefined) {
      this.fxGradStartColor = '#000000';
      this.fxGradEndColor = '#ffffff';
      this.fxGradStyle = 'linear';
      this.fxGradScale = 100;
      this.fxGradReverse = false;
      this.fxGradAlign = true;
      this.fxGradDither = false;
      return;
    }
    const gradient: FxGradientInfo | undefined = item.gradient;
    const stops: FxGradientStop[] = gradient === undefined ? [] : gradient.stops;
    if (stops.length >= 2) {
      const last = stops.length - 1;
      this.fxGradStartColor = this.fxHexFromColor(stops[0].color, '#000000');
      this.fxGradEndColor = this.fxHexFromColor(stops[last].color, '#ffffff');
    } else {
      this.fxGradStartColor = '#000000';
      this.fxGradEndColor = '#ffffff';
    }
    this.fxGradStyle = gradient === undefined ? 'linear' : this.fxOptionalText(gradient.style, 'linear');
    this.fxGradScale = Math.round(this.fxOptionalNumber(gradient === undefined ? undefined : gradient.scale, 1) * 100);
    this.fxGradReverse = this.fxOptionalBool(gradient === undefined ? undefined : gradient.reverse, false);
    this.fxGradAlign = this.fxOptionalBool(gradient === undefined ? undefined : gradient.align, true);
    this.fxGradDither = this.fxOptionalBool(item.dither, false);
  }

  private fxSyncGlowDraft(item: LayerEffectInfo | undefined): void {
    this.fxGlowSource = item === undefined ? 'edge' : this.fxOptionalText(item.source, 'edge');
  }

  private fxSyncBevelDraft(item: LayerEffectInfo | undefined): void {
    this.fxBevelStyle = item === undefined ? 'innerBevel' : this.fxOptionalText(item.style, 'innerBevel');
    this.fxBevelTechnique = item === undefined ? 'smooth' : this.fxOptionalText(item.bevelTechnique, 'smooth');
    this.fxBevelDepth = Math.round(this.fxOptionalNumber(item === undefined ? undefined : item.depth, 1) * 100);
    this.fxBevelUp = item === undefined ? true : this.fxOptionalBool(item.up, true);
    this.fxBevelSoften = Math.round(this.fxOptionalNumber(item === undefined ? undefined : item.soften, 0));
    this.fxBevelAltitude = Math.round(this.fxOptionalNumber(item === undefined ? undefined : item.altitude, 30));
    const highlight: number[] | undefined = item === undefined ? undefined : item.highlightColor;
    this.fxBevelHighlightColor = highlight === undefined ? '#ffffff' : this.fxHexFromColor(highlight, '#ffffff');
    this.fxBevelHighlightOpacity = Math.round(this.fxOptionalNumber(item === undefined ? undefined : item.highlightOpacity, 0.75) * 100);
    const shadow: number[] | undefined = item === undefined ? undefined : item.shadowColor;
    this.fxBevelShadowColor = shadow === undefined ? '#000000' : this.fxHexFromColor(shadow, '#000000');
    this.fxBevelShadowOpacity = Math.round(this.fxOptionalNumber(item === undefined ? undefined : item.shadowOpacity, 0.75) * 100);
  }

  // 可选数值/布尔/文本字段的缺省取值（C-EFFECTS-API@2 的新字段在旧引擎响应中可能整体缺失）。
  private fxOptionalNumber(value: number | undefined, fallback: number): number {
    if (value === undefined) {
      return fallback;
    }
    return this.fxNumber(value, fallback);
  }

  private fxOptionalBool(value: boolean | undefined, fallback: boolean): boolean {
    return value === undefined ? fallback : value;
  }

  private fxOptionalText(value: string | undefined, fallback: string): string {
    if (value === undefined || value.length === 0) {
      return fallback;
    }
    return value;
  }

  private fxDraftValue(name: string): number {
    if (name === 'opacity') {
      return this.fxOpacity;
    }
    if (name === 'angle') {
      return this.fxAngle;
    }
    if (name === 'distance') {
      return this.fxDistance;
    }
    if (name === 'blur') {
      return this.fxBlur;
    }
    if (name === 'spread') {
      return this.fxSpread;
    }
    if (name === 'width') {
      return this.fxWidth;
    }
    if (name === 'gradScale') {
      return this.fxGradScale;
    }
    if (name === 'bevelDepth') {
      return this.fxBevelDepth;
    }
    if (name === 'bevelSoften') {
      return this.fxBevelSoften;
    }
    if (name === 'bevelAltitude') {
      return this.fxBevelAltitude;
    }
    if (name === 'highlightOpacity') {
      return this.fxBevelHighlightOpacity;
    }
    if (name === 'shadowOpacity') {
      return this.fxBevelShadowOpacity;
    }
    return 0;
  }

  private fxFormatValue(name: string, unit: string): string {
    const value = Math.round(this.fxDraftValue(name));
    if (unit === '%') {
      return value + '%';
    }
    if (unit === 'px') {
      return value + 'px';
    }
    if (unit === '°') {
      return value + '°';
    }
    return value.toString();
  }

  // 滑块拖动时只更新草稿；End/Click 才提交，避免拖动期间反复渲染。
  private fxCancelSliderEdit(): void {
    this.fxSliderDocId = 0;
    this.fxSliderLayerId = 0;
    this.fxSliderKind = '';
    this.fxSliderIndex = -1;
    this.fxSliderName = '';
  }

  private fxSliderContextCurrent(): boolean {
    if (this.fxSliderDocId === 0 || this.fxSliderDocId !== this.docId ||
      this.fxSliderLayerId === 0 || this.fxSliderLayerId !== this.selectedLayerId ||
      this.fxSliderKind !== this.fxKind) {
      return false;
    }
    const item = this.fxItem(this.fxSliderKind);
    const index = item === undefined ? -1 : item.index;
    return index === this.fxSliderIndex;
  }

  private fxBeginSliderEdit(name: string): void {
    this.fxCancelSliderEdit();
    this.fxSliderDocId = this.docId;
    this.fxSliderLayerId = this.selectedLayerId;
    this.fxSliderKind = this.fxKind;
    const item = this.fxItem(this.fxKind);
    this.fxSliderIndex = item === undefined ? -1 : item.index;
    this.fxSliderName = name;
  }

  private fxOnSlider(name: string, value: number, mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin ||
      (mode === SliderChangeMode.Click && this.fxSliderDocId === 0)) {
      this.fxBeginSliderEdit(name);
    }
    if (this.fxSliderDocId === 0 || this.fxSliderName !== name) {
      return;
    }
    if (!this.fxSliderContextCurrent()) {
      this.fxCancelSliderEdit();
      return;
    }
    const rounded = Math.round(value);
    if (name === 'opacity') {
      this.fxOpacity = rounded;
    } else if (name === 'angle') {
      this.fxAngle = rounded;
    } else if (name === 'distance') {
      this.fxDistance = rounded;
    } else if (name === 'blur') {
      this.fxBlur = rounded;
    } else if (name === 'spread') {
      this.fxSpread = rounded;
    } else if (name === 'width') {
      this.fxWidth = rounded;
    } else if (name === 'gradScale') {
      this.fxGradScale = rounded;
    } else if (name === 'bevelDepth') {
      this.fxBevelDepth = rounded;
    } else if (name === 'bevelSoften') {
      this.fxBevelSoften = rounded;
    } else if (name === 'bevelAltitude') {
      this.fxBevelAltitude = rounded;
    } else if (name === 'highlightOpacity') {
      this.fxBevelHighlightOpacity = rounded;
    } else if (name === 'shadowOpacity') {
      this.fxBevelShadowOpacity = rounded;
    }
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.fxCommit(name, rounded);
    }
  }

  // 显式分支赋值：ArkTS 严格模式禁止按参数名做动态索引赋值。
  private fxAssign(params: FxUpdateParams, name: string, value: number): void {
    if (name === 'opacity') {
      params.opacity = value / 100;
    } else if (name === 'angle') {
      params.angle = value;
    } else if (name === 'distance') {
      params.distance = value;
    } else if (name === 'blur') {
      params.size = value;
    } else if (name === 'spread') {
      params.spread = value / 100;
    } else if (name === 'width') {
      params.size = value;
    } else if (name === 'gradScale') {
      // 显示值 10–150 %，引擎侧 1.0 = 100 %。
      params.gradientScale = value / 100;
    } else if (name === 'bevelDepth') {
      // 显示值 0–1000 %，引擎深度原生值域 0..=10（1.0 = 100 %）。
      params.depth = value / 100;
    } else if (name === 'bevelSoften') {
      params.soften = value;
    } else if (name === 'bevelAltitude') {
      params.altitude = value;
    } else if (name === 'highlightOpacity') {
      params.highlightOpacity = value / 100;
    } else if (name === 'shadowOpacity') {
      params.shadowOpacity = value / 100;
    }
  }

  private async fxCommit(name: string, value: number): Promise<void> {
    if (!this.fxSliderContextCurrent()) {
      this.fxCancelSliderEdit();
      return;
    }
    const docId = this.fxSliderDocId;
    const layerId = this.fxSliderLayerId;
    const kind = this.fxSliderKind;
    const index = this.fxSliderIndex;
    this.fxCancelSliderEdit();
    let params: FxUpdateParams;
    if (index < 0) {
      params = { op: 'add', kind: kind };
    } else {
      params = { op: 'update', index: index };
    }
    this.fxAssign(params, name, value);
    // 渐变叠加的任何参数提交都必须附带完整 stops：首尾用当前草稿，中间色标原样保留（R3.4）。
    if (kind === 'gradientOverlay') {
      params.gradientStops = this.fxStopsDraft();
    }
    await this.fxApply(params, layerId, docId);
  }

  // 唯一的引擎写入口：成功用返回值刷新 fxInfo 与草稿，再通过 afterEdit 统一刷新元数据与画面。
  private async fxApply(params: FxUpdateParams, targetLayerId?: number, targetDocId?: number): Promise<boolean> {
    this.fxCancelSliderEdit();
    const docId = targetDocId ?? this.docId;
    const layerId = targetLayerId ?? this.selectedLayerId;
    if (docId === 0 || layerId === 0) {
      return false;
    }
    try {
      this.fxInfo = Engine.updateLayerEffect(docId, layerId, JSON.stringify(params));
      this.fxSyncDraft();
      await this.afterEdit();
      return true;
    } catch (err) {
      this.status = '图层样式失败：' + this.messageOf(err as Object);
      return false;
    }
  }

  private async fxAdd(kind: string): Promise<void> {
    const params: FxUpdateParams = { op: 'add', kind: kind };
    if (kind === 'gradientOverlay') {
      // 渐变类提交一律附带完整 stops；新建时取工厂默认（黑→白，位置 0/1）。
      const first: FxGradientStop = { p: 0, color: this.hexToRgba('#000000') };
      const last: FxGradientStop = { p: 1, color: this.hexToRgba('#ffffff') };
      const stops: FxGradientStop[] = [first, last];
      params.gradientStops = stops;
    }
    const ok = await this.fxApply(params);
    if (ok) {
      this.fxKind = kind;
      this.fxOpen = true;
      this.fxSyncDraft();
      this.status = '已添加' + this.fxKindLabel(kind);
    }
  }

  private async fxToggle(kind: string): Promise<void> {
    const item = this.fxItem(kind);
    if (item === undefined) {
      await this.fxAdd(kind);
      return;
    }
    const wasEnabled = item.enabled;
    const params: FxUpdateParams = { op: 'enable', index: item.index, enabled: !wasEnabled };
    const ok = await this.fxApply(params);
    if (ok) {
      this.status = this.fxKindLabel(kind) + (wasEnabled ? '已停用' : '已启用');
    }
  }

  private async fxRemove(kind: string): Promise<void> {
    const item = this.fxItem(kind);
    if (item === undefined) {
      return;
    }
    const params: FxUpdateParams = { op: 'remove', index: item.index };
    const ok = await this.fxApply(params);
    if (ok) {
      this.status = '已删除' + this.fxKindLabel(kind);
    }
  }

  private async fxMaster(enabled: boolean): Promise<void> {
    const params: FxUpdateParams = { op: 'master', enabled: enabled };
    const ok = await this.fxApply(params);
    if (ok) {
      this.status = '图层样式总开关：' + (enabled ? '开' : '关');
    }
  }

  private async fxClear(): Promise<void> {
    const params: FxUpdateParams = { op: 'clear' };
    const ok = await this.fxApply(params);
    if (ok) {
      this.status = '已清除全部图层样式';
    }
  }

  // ===== Camera Raw 预设（CMP-CAMERA-RAW@1，对标 Compositor 2.2.1）=====
  private cameraRawPresetsLoad(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      const raw = store.getSync(PREF_KEY_FILTER_PRESETS, '[]') as string;
      this.cameraRawPresets = this.sanitizeFilterPresets(JSON.parse(raw) as FilterPreset[]);
    } catch (err) {
      this.cameraRawPresets = [];
    }
  }

  /** 过滤损坏/重复条目：名称 1–64 字符、大小写不敏感去重、仅保留有限数值，按名称排序。 */
  private sanitizeFilterPresets(list: FilterPreset[]): FilterPreset[] {
    const out: FilterPreset[] = [];
    if (!Array.isArray(list)) {
      return out;
    }
    for (const item of list) {
      if (item === null || item === undefined || typeof item.name !== 'string' || !Array.isArray(item.values)) {
        continue;
      }
      const name: string = item.name.trim();
      if (name.length === 0 || name.length > 64) {
        continue;
      }
      let duplicate: boolean = false;
      for (const kept of out) {
        if (kept.name.toLowerCase() === name.toLowerCase()) {
          duplicate = true;
        }
      }
      if (duplicate) {
        continue;
      }
      const values: FilterPresetValue[] = [];
      for (const v of item.values) {
        if (v !== null && v !== undefined && typeof v.key === 'string' && typeof v.value === 'number' && isFinite(v.value)) {
          values.push({ key: v.key, value: v.value });
        }
      }
      out.push({ name: name, values: values });
    }
    out.sort((a: FilterPreset, b: FilterPreset) =>
      a.name.toLowerCase() < b.name.toLowerCase() ? -1 : (a.name.toLowerCase() > b.name.toLowerCase() ? 1 : 0));
    return out;
  }

  private cameraRawPresetsPersist(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_FILTER_PRESETS, JSON.stringify(this.cameraRawPresets));
      store.flush().catch(() => {});
    } catch (err) {}
  }

  private filterPresetNameError(name: string, ignore: string): string {
    const trimmed: string = name.trim();
    if (trimmed.length === 0 || trimmed.length > 64) {
      return '预设名称需为 1–64 个字符';
    }
    for (const preset of this.cameraRawPresets) {
      if (preset.name === ignore) {
        continue;
      }
      if (preset.name.toLowerCase() === trimmed.toLowerCase()) {
        return '预设名称已存在';
      }
    }
    return '';
  }

  private cameraRawSavePreset(): void {
    const renaming: string = this.cameraRawPresetRenaming;
    const error: string = this.filterPresetNameError(this.cameraRawPresetName, renaming);
    if (error.length > 0) {
      this.cameraRawPresetError = error;
      return;
    }
    const name: string = this.cameraRawPresetName.trim();
    const def: FilterDef = findFilter('cameraRaw');
    const values: FilterPresetValue[] = [];
    for (const param of def.params) {
      values.push({ key: param.key, value: this.filterParamValue(param) });
    }
    const next: FilterPreset[] = this.cameraRawPresets.slice();
    if (renaming.length > 0) {
      let found: boolean = false;
      for (let i = 0; i < next.length; i++) {
        if (next[i].name === renaming) {
          next[i] = { name: name, values: next[i].values };
          found = true;
          break;
        }
      }
      if (!found) {
        next.push({ name: name, values: values });
      }
      this.status = '已重命名预设：' + name;
    } else {
      next.push({ name: name, values: values });
      this.status = '已保存预设：' + name;
    }
    next.sort((a: FilterPreset, b: FilterPreset) =>
      a.name.toLowerCase() < b.name.toLowerCase() ? -1 : (a.name.toLowerCase() > b.name.toLowerCase() ? 1 : 0));
    this.cameraRawPresets = next;
    this.cameraRawPresetName = '';
    this.cameraRawPresetRenaming = '';
    this.cameraRawPresetError = '';
    this.cameraRawPresetsPersist();
  }

  private cameraRawRenameStart(name: string): void {
    this.cameraRawPresetRenaming = name;
    this.cameraRawPresetName = name;
    this.cameraRawPresetError = '';
  }

  private cameraRawRenameCancel(): void {
    this.cameraRawPresetRenaming = '';
    this.cameraRawPresetName = '';
    this.cameraRawPresetError = '';
  }

  private cameraRawDeletePreset(name: string): void {
    this.cameraRawPresets = this.cameraRawPresets.filter((preset: FilterPreset) => preset.name !== name);
    if (this.cameraRawPresetRenaming === name) {
      this.cameraRawRenameCancel();
    }
    this.cameraRawPresetsPersist();
    this.status = '已删除预设：' + name;
  }

  /** 点按预设即载入滑杆并套用滤镜：一次 checkpoint，单次撤销即可回到套用前。 */
  private async cameraRawApplyPreset(preset: FilterPreset): Promise<void> {
    if (this.filterKind !== 'cameraRaw') {
      return;
    }
    const def: FilterDef = findFilter('cameraRaw');
    const next: Map<string, number> = new Map<string, number>();
    for (const param of def.params) {
      next.set(param.key, param.value);
    }
    for (const item of preset.values) {
      for (const param of def.params) {
        if (param.key === item.key) {
          next.set(param.key, Math.min(param.max, Math.max(param.min, item.value)));
        }
      }
    }
    this.filterValues = next;
    if (this.busy) {
      this.status = '已载入预设：' + preset.name + '（当前忙碌，稍后点应用滤镜）';
      return;
    }
    await this.applyFilter();
    if (this.status === '已应用滤镜：Camera Raw') {
      this.status = '已套用预设：' + preset.name;
    }
  }

  // ===== 图层样式预设（G7）=====
  private fxLoadPresets(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      const raw = store.getSync(PREF_KEY_FX_PRESETS, '[]') as string;
      this.fxPresets = JSON.parse(raw) as FxPreset[];
    } catch (err) {
      this.fxPresets = [];
    }
  }

  private fxPersistPresets(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_FX_PRESETS, JSON.stringify(this.fxPresets));
      store.flush().catch(() => {});
    } catch (err) {}
  }

  // ===== 命名调色板（GIMP/Krita 色板对标）=====
  private loadPalettes(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      const raw = store.getSync(PREF_KEY_PALETTES, '[]') as string;
      this.palettes = JSON.parse(raw) as SavedPalette[];
    } catch (err) {
      this.palettes = [];
    }
  }

  private persistPalettes(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_PALETTES, JSON.stringify(this.palettes));
      store.flush().catch(() => {});
    } catch (err) {}
  }

  private savePalette(): void {
    const name = this.paletteName.trim();
    if (name.length === 0) {
      this.status = '请先输入色板名称';
      return;
    }
    const colors: string[] = [this.brushColor];
    const source = this.recentColors.length > 0 ? this.recentColors : BRUSH_COLORS;
    for (const color of source) {
      if (color.toLowerCase() !== this.brushColor.toLowerCase() && colors.length < RECENT_COLOR_LIMIT) {
        colors.push(color);
      }
    }
    const existing = this.palettes.findIndex(p => p.name === name);
    const next = this.palettes.slice();
    if (existing >= 0) {
      next[existing] = { name: name, colors: colors };
    } else {
      if (next.length >= MAX_PALETTES) {
        this.status = '最多保存 ' + MAX_PALETTES + ' 个色板';
        return;
      }
      next.push({ name: name, colors: colors });
    }
    this.palettes = next;
    this.paletteName = '';
    this.persistPalettes();
    this.status = '已保存色板 ' + name;
  }

  private applyPalette(name: string): void {
    const palette = this.palettes.find(p => p.name === name);
    if (palette === undefined) {
      return;
    }
    this.recentColors = palette.colors.slice(0, RECENT_COLOR_LIMIT);
    if (palette.colors.length > 0) {
      this.brushColor = palette.colors[0];
    }
    this.status = '已套用色板 ' + name;
  }

  private deletePalette(name: string): void {
    this.palettes = this.palettes.filter(p => p.name !== name);
    this.persistPalettes();
    this.status = '已删除色板 ' + name;
  }

  private fxSavePreset(): void {
    const name = this.fxPresetName.trim();
    if (name.length === 0) {
      this.status = '请输入预设名称';
      return;
    }
    const preset: FxPreset = { name: name, data: this.fxInfo };
    const existing = this.fxPresets.findIndex(p => p.name === name);
    const updated = this.fxPresets.slice();
    if (existing >= 0) {
      updated[existing] = preset;
    } else {
      updated.push(preset);
    }
    this.fxPresets = updated;
    this.fxPresetName = '';
    this.fxPersistPresets();
    this.status = '已保存预设：' + name;
  }

  private fxPresetItemToParams(item: LayerEffectInfo): FxUpdateParams {
    const params: FxUpdateParams = { op: 'add', kind: item.kind, enabled: item.enabled };
    if (item.kind === 'bevelEmboss') {
      params.bevelStyle = item.style;
      params.bevelTechnique = item.bevelTechnique;
      params.depth = item.depth;
      params.up = item.up;
      params.size = item.size;
      params.soften = item.soften;
      params.angle = item.angle;
      params.altitude = item.altitude;
      params.highlightColor = item.highlightColor;
      params.highlightOpacity = item.highlightOpacity;
      params.shadowColor = item.shadowColor;
      params.shadowOpacity = item.shadowOpacity;
      params.antiAlias = item.antiAlias;
      return params;
    }
    params.blend = item.blend;
    params.opacity = item.opacity;
    if (item.kind === 'gradientOverlay') {
      const gradient = item.gradient;
      if (gradient === undefined) {
        return params;
      }
      if (gradient.stops.length >= 2) {
        params.gradientStops = gradient.stops;
      }
      params.gradientStyle = gradient.style;
      params.angle = gradient.angle;
      params.gradientScale = gradient.scale;
      params.reverse = gradient.reverse;
      params.align = gradient.align;
      params.dither = item.dither;
      return params;
    }
    if (item.color.length >= 3) {
      params.color = item.color;
    }
    if (item.kind === 'dropShadow') {
      params.angle = item.angle;
      params.distance = item.distance;
      params.spread = item.spread;
      params.size = item.size;
      params.knocksOut = item.knocksOut;
      params.antiAlias = item.antiAlias;
    } else if (item.kind === 'stroke') {
      params.size = item.size;
      params.position = item.position;
    } else if (item.kind === 'outerGlow' || item.kind === 'innerGlow') {
      params.spread = item.spread;
      params.size = item.size;
      params.technique = item.technique;
      params.antiAlias = item.antiAlias;
      if (item.kind === 'innerGlow') {
        params.source = item.source;
      }
    } else if (item.kind === 'innerShadow') {
      params.angle = item.angle;
      params.distance = item.distance;
      params.spread = item.spread;
      params.size = item.size;
      params.antiAlias = item.antiAlias;
    }
    return params;
  }

  private async fxApplyPreset(name: string): Promise<void> {
    if (this.busy || this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    const preset = this.fxPresets.find(p => p.name === name);
    if (preset === undefined) {
      return;
    }
    const docId = this.docId;
    const layerId = this.selectedLayerId;
    const operations: FxUpdateParams[] = [
      { op: 'clear' },
      { op: 'master', enabled: preset.data.enabled }
    ];
    for (const item of preset.data.items) {
      operations.push(this.fxPresetItemToParams(item));
    }
    this.busy = true;
    try {
      const changed = await this.fxApplyBatch(operations, layerId);
      if (!changed) {
        return;
      }
      if (this.docId === docId && this.selectedLayerId === layerId) {
        this.status = '已套用预设：' + name;
      }
    } finally {
      this.busy = false;
    }
  }

  private async fxApplyBatch(operations: FxUpdateParams[], targetLayerId: number): Promise<boolean> {
    this.fxCancelSliderEdit();
    const docId = this.docId;
    try {
      this.fxInfo = Engine.updateLayerEffectsBatch(docId, targetLayerId, JSON.stringify(operations));
      this.fxSyncDraft();
      await this.afterEdit();
      return true;
    } catch (err) {
      this.status = '图层样式失败：' + this.messageOf(err as Object);
      return false;
    }
  }

  private fxDeletePreset(name: string): void {
    this.fxPresets = this.fxPresets.filter(p => p.name !== name);
    this.fxPersistPresets();
    this.status = '已删除预设：' + name;
  }

  // 颜色直接经 hexToRgba 原样传入 color 字段，任何一层都不交换通道。
  private async fxSetColor(kind: string, hex: string): Promise<void> {
    this.fxColor = hex;
    const item = this.fxItem(kind);
    let params: FxUpdateParams;
    if (item === undefined) {
      params = { op: 'add', kind: kind, color: this.hexToRgba(hex) };
    } else {
      params = { op: 'update', index: item.index, color: this.hexToRgba(hex) };
    }
    await this.fxApply(params);
  }

  // 五个颜色槽的写入（slot: color | gradStart | gradEnd | highlight | shadow）。
  // 颜色一律由 hexToRgba 原样提交（BGR 直通），任何一层都不交换通道。
  private async fxSetColorSlot(slot: string, hex: string): Promise<void> {
    if (slot === 'color') {
      this.fxColor = hex;
    } else if (slot === 'gradStart') {
      this.fxGradStartColor = hex;
    } else if (slot === 'gradEnd') {
      this.fxGradEndColor = hex;
    } else if (slot === 'highlight') {
      this.fxBevelHighlightColor = hex;
    } else if (slot === 'shadow') {
      this.fxBevelShadowColor = hex;
    }
    const item = this.fxItem(this.fxKind);
    let params: FxUpdateParams;
    if (item === undefined) {
      params = { op: 'add', kind: this.fxKind };
    } else {
      params = { op: 'update', index: item.index };
    }
    if (slot === 'color') {
      params.color = this.hexToRgba(hex);
    } else if (slot === 'gradStart' || slot === 'gradEnd') {
      params.gradientStops = this.fxStopsDraft();
    } else if (slot === 'highlight') {
      params.highlightColor = this.hexToRgba(hex);
    } else if (slot === 'shadow') {
      params.shadowColor = this.hexToRgba(hex);
    }
    await this.fxApply(params);
  }

  // 指定颜色槽的当前值：@Builder 内通过本方法读 this.*，不通过 Builder 形参传状态。
  private fxSlotColor(slot: string): string {
    if (slot === 'color') {
      return this.fxColor;
    }
    if (slot === 'gradStart') {
      return this.fxGradStartColor;
    }
    if (slot === 'gradEnd') {
      return this.fxGradEndColor;
    }
    if (slot === 'highlight') {
      return this.fxBevelHighlightColor;
    }
    if (slot === 'shadow') {
      return this.fxBevelShadowColor;
    }
    return '#000000';
  }

  // 完整色标草稿：首项 = {原首项 p, 草稿起始色}，末项 = {原末项 p, 草稿结束色}，中间项原样保留。
  // 原 stops 不足 2 项时回落黑→白。只在提交时调用，Builder 重绘期间不调用。
  private fxStopsDraft(): FxGradientStop[] {
    const item = this.fxItem('gradientOverlay');
    const stops: FxGradientStop[] = [];
    const startColor: number[] = this.hexToRgba(this.fxGradStartColor);
    const endColor: number[] = this.hexToRgba(this.fxGradEndColor);
    const origin: FxGradientStop[] = (item === undefined || item.gradient === undefined) ? [] : item.gradient.stops;
    if (origin.length < 2) {
      const first: FxGradientStop = { p: 0, color: startColor };
      const last: FxGradientStop = { p: 1, color: endColor };
      stops.push(first);
      stops.push(last);
      return stops;
    }
    for (let i = 0; i < origin.length; i++) {
      const source = origin[i];
      let color: number[] = source.color;
      if (i === 0) {
        color = startColor;
      } else if (i === origin.length - 1) {
        color = endColor;
      }
      const stop: FxGradientStop = { p: source.p, color: color };
      stops.push(stop);
    }
    return stops;
  }

  // 字符串类 chip（渐变类型/斜面样式/斜面技术/内发光源/内发光技术）：点击即提交 1 次。
  private async fxSetChip(name: string, value: string): Promise<void> {
    if (name === 'gradientStyle') {
      this.fxGradStyle = value;
    } else if (name === 'bevelStyle') {
      this.fxBevelStyle = value;
    } else if (name === 'bevelTechnique') {
      this.fxBevelTechnique = value;
    } else if (name === 'glowSource') {
      this.fxGlowSource = value;
    }
    const item = this.fxItem(this.fxKind);
    let params: FxUpdateParams;
    if (item === undefined) {
      params = { op: 'add', kind: this.fxKind };
    } else {
      params = { op: 'update', index: item.index };
    }
    if (name === 'gradientStyle') {
      params.gradientStyle = value;
    } else if (name === 'bevelStyle') {
      params.bevelStyle = value;
    } else if (name === 'bevelTechnique') {
      params.bevelTechnique = value;
    } else if (name === 'glowSource') {
      params.source = value;
    } else if (name === 'technique') {
      params.technique = value;
    }
    if (this.fxKind === 'gradientOverlay') {
      params.gradientStops = this.fxStopsDraft();
    }
    await this.fxApply(params);
  }

  // 布尔类 chip（反向/对齐/抖动/方向上:下/抗锯齿）：点击即提交 1 次。
  private async fxSetToggle(name: string, value: boolean): Promise<void> {
    if (name === 'reverse') {
      this.fxGradReverse = value;
    } else if (name === 'align') {
      this.fxGradAlign = value;
    } else if (name === 'dither') {
      this.fxGradDither = value;
    } else if (name === 'bevelUp') {
      this.fxBevelUp = value;
    }
    const item = this.fxItem(this.fxKind);
    let params: FxUpdateParams;
    if (item === undefined) {
      params = { op: 'add', kind: this.fxKind };
    } else {
      params = { op: 'update', index: item.index };
    }
    if (name === 'reverse') {
      params.reverse = value;
    } else if (name === 'align') {
      params.align = value;
    } else if (name === 'dither') {
      params.dither = value;
    } else if (name === 'bevelUp') {
      params.up = value;
    } else if (name === 'antiAlias') {
      params.antiAlias = value;
    }
    if (this.fxKind === 'gradientOverlay') {
      params.gradientStops = this.fxStopsDraft();
    }
    await this.fxApply(params);
  }

  // chip 点击总入口：方向 chip 用字符串 up/down 表达布尔，其余转交 fxSetChip。
  private async fxSelectChip(name: string, value: string): Promise<void> {
    if (name === 'bevelUp') {
      await this.fxSetToggle('bevelUp', value === 'up');
      return;
    }
    await this.fxSetChip(name, value);
  }

  // chip 选中态：全部直接读 this.*（在 @Builder 内经由方法读取，避免形参传状态不刷新）。
  private fxChipSelected(name: string, value: string): boolean {
    if (name === 'gradientStyle') {
      return this.fxGradStyle === value;
    }
    if (name === 'bevelStyle') {
      return this.fxBevelStyle === value;
    }
    if (name === 'bevelTechnique') {
      return this.fxBevelTechnique === value;
    }
    if (name === 'glowSource') {
      return this.fxGlowSource === value;
    }
    if (name === 'bevelUp') {
      return this.fxBevelUp === (value === 'up');
    }
    if (name === 'technique') {
      return this.fxTechniqueOf(this.fxKind) === value;
    }
    return false;
  }

  private fxToggleValue(name: string): boolean {
    if (name === 'reverse') {
      return this.fxGradReverse;
    }
    if (name === 'align') {
      return this.fxGradAlign;
    }
    if (name === 'dither') {
      return this.fxGradDither;
    }
    if (name === 'bevelUp') {
      return this.fxBevelUp;
    }
    if (name === 'antiAlias') {
      return this.fxAntiAliasOf(this.fxKind);
    }
    return false;
  }

  // 内发光的技术/抗锯齿没有独立草稿：直接由 fxInfo 派生，避免引入第 19 个冗余状态。
  private fxTechniqueOf(kind: string): string {
    const item = this.fxItem(kind);
    if (item === undefined) {
      return 'softer';
    }
    return this.fxOptionalText(item.technique, 'softer');
  }

  private fxAntiAliasOf(kind: string): boolean {
    const item = this.fxItem(kind);
    if (item === undefined) {
      return false;
    }
    return this.fxOptionalBool(item.antiAlias, false);
  }

  private fxGradientStyleLabel(style: string): string {
    if (style === 'radial') {
      return '径向';
    }
    if (style === 'angle') {
      return '角度';
    }
    if (style === 'reflected') {
      return '对称';
    }
    if (style === 'diamond') {
      return '菱形';
    }
    return '线性';
  }

  private fxBevelStyleLabel(style: string): string {
    if (style === 'outerBevel') {
      return '外斜面';
    }
    if (style === 'emboss') {
      return '浮雕';
    }
    if (style === 'pillowEmboss') {
      return '枕状浮雕';
    }
    if (style === 'strokeEmboss') {
      return '描边浮雕';
    }
    return '内斜面';
  }

  private fxBevelTechniqueLabel(technique: string): string {
    if (technique === 'chiselHard') {
      return '硬性雕刻';
    }
    if (technique === 'chiselSoft') {
      return '软性雕刻';
    }
    return '平滑';
  }

  private fxGlowSourceLabel(source: string): string {
    return source === 'center' ? '中心' : '边缘';
  }

  private async fxSetPosition(position: string): Promise<void> {
    this.fxPosition = position;
    const item = this.fxItem(this.fxKind);
    let params: FxUpdateParams;
    if (item === undefined) {
      params = { op: 'add', kind: this.fxKind, position: position };
    } else {
      params = { op: 'update', index: item.index, position: position };
    }
    await this.fxApply(params);
  }

  private fxPositionLabel(position: string): string {
    if (position === 'inside') {
      return '内';
    }
    if (position === 'center') {
      return '中';
    }
    return '外';
  }

  // 非当前编辑分组的参数摘要：保持"有实例时显示其参数"的可读性，同时不引入第二份草稿。
  private fxSummaryLine(kind: string): string {
    const item = this.fxItem(kind);
    if (item === undefined) {
      return '';
    }
    const opacity = Math.round(this.fxNumber(item.opacity, 0.75) * 100);
    if (kind === 'dropShadow') {
      const angle = Math.round(this.fxNumber(item.angle, 120));
      const distance = Math.round(this.fxNumber(item.distance, 5));
      const blur = Math.round(this.fxNumber(item.size, 5));
      return '不透明度 ' + opacity + '% · 角度 ' + angle + '° · 距离 ' + distance + 'px · 模糊 ' + blur + 'px';
    }
    if (kind === 'stroke') {
      const width = Math.round(this.fxNumber(item.size, 3));
      return '宽度 ' + width + 'px · 位置 ' + this.fxPositionLabel(this.fxPositionOf(item)) + ' · 不透明度 ' + opacity + '%';
    }
    if (kind === 'innerShadow') {
      const shadowAngle = Math.round(this.fxNumber(item.angle, 120));
      const shadowDistance = Math.round(this.fxNumber(item.distance, 5));
      const shadowBlur = Math.round(this.fxNumber(item.size, 5));
      const shadowSpread = Math.round(this.fxNumber(item.spread, 0) * 100);
      return '不透明度 ' + opacity + '% · 角度 ' + shadowAngle + '° · 距离 ' + shadowDistance + 'px · 模糊 ' + shadowBlur + 'px · 扩展 ' + shadowSpread + '%';
    }
    if (kind === 'innerGlow') {
      const innerBlur = Math.round(this.fxNumber(item.size, 5));
      const innerSpread = Math.round(this.fxNumber(item.spread, 0) * 100);
      const source = this.fxOptionalText(item.source, 'edge');
      return '不透明度 ' + opacity + '% · 模糊 ' + innerBlur + 'px · 扩展 ' + innerSpread + '% · 源 ' + this.fxGlowSourceLabel(source);
    }
    if (kind === 'gradientOverlay') {
      const gradient: FxGradientInfo | undefined = item.gradient;
      const style = gradient === undefined ? 'linear' : this.fxOptionalText(gradient.style, 'linear');
      const angle = Math.round(this.fxOptionalNumber(gradient === undefined ? undefined : gradient.angle, 90));
      const scale = Math.round(this.fxOptionalNumber(gradient === undefined ? undefined : gradient.scale, 1) * 100);
      return '不透明度 ' + opacity + '% · ' + this.fxGradientStyleLabel(style) + ' · 角度 ' + angle + '° · 缩放 ' + scale + '%';
    }
    if (kind === 'bevelEmboss') {
      const style = this.fxOptionalText(item.style, 'innerBevel');
      const technique = this.fxOptionalText(item.bevelTechnique, 'smooth');
      const depth = Math.round(this.fxOptionalNumber(item.depth, 1) * 100);
      const size = Math.round(this.fxNumber(item.size, 5));
      const up = this.fxOptionalBool(item.up, true);
      return this.fxBevelStyleLabel(style) + ' · ' + this.fxBevelTechniqueLabel(technique) + ' · 深度 ' + depth + '% · 方向 ' + (up ? '上' : '下') + ' · 大小 ' + size + 'px';
    }
    const glowBlur = Math.round(this.fxNumber(item.size, 5));
    const spread = Math.round(this.fxNumber(item.spread, 0) * 100);
    return '不透明度 ' + opacity + '% · 模糊 ' + glowBlur + 'px · 扩展 ' + spread + '%';
  }

  private fxSelectKind(kind: string): void {
    if (this.fxKind === kind) {
      return;
    }
    this.fxCancelSliderEdit();
    this.fxKind = kind;
    this.fxSyncDraft();
  }

  // 未支持类型：只展示标签与说明，不提供参数编辑。
  private fxUnsupported(): LayerEffectInfo[] {
    const result: LayerEffectInfo[] = [];
    for (const item of this.fxInfo.items) {
      if (item.kind === 'unsupported') {
        result.push(item);
      }
    }
    return result;
  }

  private fxItemsSummary(): string {
    const parts: string[] = [];
    const shadow = this.fxCount('dropShadow');
    const stroke = this.fxCount('stroke');
    const glow = this.fxCount('outerGlow');
    const innerShadow = this.fxCount('innerShadow');
    const innerGlow = this.fxCount('innerGlow');
    const gradient = this.fxCount('gradientOverlay');
    const bevel = this.fxCount('bevelEmboss');
    if (shadow > 0) {
      parts.push(shadow > 1 ? '投影 ×' + shadow : '投影');
    }
    if (stroke > 0) {
      parts.push(stroke > 1 ? '描边 ×' + stroke : '描边');
    }
    if (glow > 0) {
      parts.push(glow > 1 ? '发光 ×' + glow : '发光');
    }
    if (innerShadow > 0) {
      parts.push(innerShadow > 1 ? '内阴影 ×' + innerShadow : '内阴影');
    }
    if (innerGlow > 0) {
      parts.push(innerGlow > 1 ? '内发光 ×' + innerGlow : '内发光');
    }
    if (gradient > 0) {
      parts.push(gradient > 1 ? '渐变叠加 ×' + gradient : '渐变叠加');
    }
    if (bevel > 0) {
      parts.push(bevel > 1 ? '斜面与浮雕 ×' + bevel : '斜面与浮雕');
    }
    return parts.length > 0 ? parts.join(' · ') : '无样式';
  }

  private defaultParams(kind: string): string {
    switch (kind) {
      case 'brightnessContrast':
        return '{"brightness":0,"contrast":0}';
      case 'levels':
        return JSON.stringify(defaultLevelsAdjustment());
      case 'curves':
        return JSON.stringify(defaultCurvesAdjustment());
      case 'exposure':
        return '{"exposure":0,"offset":0,"gamma":1}';
      case 'vibrance':
        return '{"vibrance":0,"saturation":0}';
      case 'hueSaturation':
        return '{"hue":0,"saturation":0,"lightness":0,"colorize":false}';
      case 'posterize':
        return '{"levels":4}';
      case 'threshold':
        return '{"level":0.5}';
      case 'whiteBalance':
        return '{"temperature":0,"tint":0}';
      case 'colorBalance':
        return '{"shadows":[0,0,0],"midtones":[0,0,0],"highlights":[0,0,0],"preserveLuminosity":true}';
      case 'channelMixer':
        return '{"matrix":[[100,0,0,0],[0,100,0,0],[0,0,100,0]],"monochrome":false}';
      case 'photoFilter':
        return '{"color":[1.0,0.83,0.28],"density":25,"preserveLuminosity":true}';
      case 'blackWhite':
        return '{"weights":[40,60,40,60,20,80],"tinted":false,"tintColor":[0.882,0.827,0.702]}';
      case 'gradientMap':
        return '{"stops":[{"location":0,"color":[0,0,0]},{"location":1,"color":[1,1,1]}],"reverse":false,"dither":false}';
      case 'colorLookup':
        return '{"lut":"warm","lookupTetrahedral":false,"dither":false}';
      default:
        return '{}';
    }
  }

  private stickerCatalog(): StickerDef[] {
    return [
      { id: 'star', label: '星', glyph: '★', color: [0.10, 0.82, 1.0, 1.0] },
      { id: 'heart', label: '心', glyph: '♥', color: [0.55, 0.35, 1.0, 1.0] },
      { id: 'arrow', label: '箭头', glyph: '➜', color: [1.0, 0.62, 0.22, 1.0] },
      { id: 'bubble', label: '气泡', glyph: '▢', color: [0.96, 0.96, 0.96, 1.0] },
      { id: 'sparkle', label: '闪光', glyph: '✦', color: [0.20, 0.85, 1.0, 1.0] },
      { id: 'flower', label: '花', glyph: '✿', color: [0.75, 0.45, 1.0, 1.0] },
      { id: 'sun', label: '太阳', glyph: '☀', color: [0.15, 0.72, 1.0, 1.0] },
      { id: 'check', label: '对勾', glyph: '✓', color: [0.45, 0.85, 0.30, 1.0] }
    ];
  }

  /** 归一化 0..1 的闭合多边形；贴纸是矢量层，缩放不糊。 */
  private stickerPoints(kind: string): number[][] {
    const pts: number[][] = [];
    if (kind === 'star' || kind === 'sparkle' || kind === 'sun') {
      const count = kind === 'sun' ? 16 : kind === 'star' ? 10 : 8;
      const inner = kind === 'sun' ? 0.34 : 0.16;
      for (let i = 0; i < count; i++) {
        const angle = -Math.PI / 2 + i * (Math.PI * 2 / count);
        const r = i % 2 === 0 ? 0.5 : inner;
        pts.push([0.5 + Math.cos(angle) * r, 0.5 + Math.sin(angle) * r]);
      }
      return pts;
    }
    if (kind === 'heart') {
      const raw: number[][] = [];
      let minX = 1e9;
      let minY = 1e9;
      let maxX = -1e9;
      let maxY = -1e9;
      for (let i = 0; i < 24; i++) {
        const t = Math.PI * 2 * i / 24;
        const x = 16 * Math.pow(Math.sin(t), 3);
        const y = -(13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t));
        raw.push([x, y]);
        minX = Math.min(minX, x);
        maxX = Math.max(maxX, x);
        minY = Math.min(minY, y);
        maxY = Math.max(maxY, y);
      }
      const spanX = Math.max(maxX - minX, 1e-6);
      const spanY = Math.max(maxY - minY, 1e-6);
      for (let i = 0; i < raw.length; i++) {
        pts.push([(raw[i][0] - minX) / spanX, (raw[i][1] - minY) / spanY]);
      }
      return pts;
    }
    if (kind === 'flower') {
      for (let i = 0; i < 24; i++) {
        const t = Math.PI * 2 * i / 24;
        const r = 0.34 + 0.14 * Math.cos(6 * t);
        pts.push([0.5 + Math.cos(t) * r, 0.5 + Math.sin(t) * r]);
      }
      return pts;
    }
    if (kind === 'arrow') {
      return [[0.08, 0.42], [0.54, 0.42], [0.54, 0.18], [0.94, 0.5], [0.54, 0.82], [0.54, 0.58], [0.08, 0.58]];
    }
    if (kind === 'bubble') {
      return [[0.07, 0.10], [0.93, 0.10], [0.93, 0.66], [0.42, 0.66], [0.30, 0.88], [0.30, 0.66], [0.07, 0.66]];
    }
    if (kind === 'check') {
      return [[0.08, 0.52], [0.22, 0.38], [0.40, 0.56], [0.78, 0.16], [0.92, 0.30], [0.40, 0.82]];
    }
    return [[0.1, 0.1], [0.9, 0.1], [0.9, 0.9], [0.1, 0.9]];
  }

  private async addSticker(kind: string): Promise<void> {
    if (this.docId === 0 || this.info === undefined) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    const def = this.stickerCatalog().find((item: StickerDef) => item.id === kind);
    if (def === undefined) {
      return;
    }
    const info = this.info;
    const size = Math.min(info.width, info.height) * 0.42;
    const originX = (info.width - size) / 2;
    const originY = (info.height - size) / 2;
    const source = this.stickerPoints(kind);
    const points: number[][] = [];
    for (let i = 0; i < source.length; i++) {
      points.push([originX + source[i][0] * size, originY + source[i][1] * size]);
    }
    try {
      const outcome = Engine.vectorPathCreate(this.docId, JSON.stringify({
        name: '贴纸 · ' + def.label,
        fill: def.color,
        points: points,
        closed: true
      }));
      this.info = outcome.info;
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      this.syncDocRevision();
      await this.refreshPreview();
      this.status = '已添加贴纸：' + def.label + '（可用「变换」调整位置/大小/角度）';
    } catch (err) {
      this.status = '贴纸失败：' + this.messageOf(err as Object);
    }
  }

  private collageTemplates(): CollageTemplate[] {
    return [
      { id: 'row2', label: '横排', cells: [[0, 0, 1, 0.5], [0, 0.5, 1, 0.5]] },
      { id: 'col2', label: '竖排', cells: [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] },
      { id: 'three', label: '三格', cells: [[0, 0, 0.62, 1], [0.62, 0, 0.38, 0.5], [0.62, 0.5, 0.38, 0.5]] },
      { id: 'grid4', label: '四宫格', cells: [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]] },
      { id: 'grid6', label: '六宫格', cells: [[0, 0, 1 / 3, 0.5], [1 / 3, 0, 1 / 3, 0.5], [2 / 3, 0, 1 / 3, 0.5], [0, 0.5, 1 / 3, 0.5], [1 / 3, 0.5, 1 / 3, 0.5], [2 / 3, 0.5, 1 / 3, 0.5]] }
    ];
  }

  private collageTemplateDef(): CollageTemplate {
    const found = this.collageTemplates().find((item: CollageTemplate) => item.id === this.collageTemplate);
    return found === undefined ? this.collageTemplates()[3] : found;
  }

  /** 选图 → 离屏画布按模板 cover 裁切 → PNG → 作为新文档载入。 */
  private async createCollage(): Promise<void> {
    if (this.busy || this.documentClosed) {
      return;
    }
    const tpl = this.collageTemplateDef();
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = tpl.cells.length;
      options.fileSuffixFilters = ['图片|.png,.jpg,.jpeg,.webp,.bmp,.tif,.tiff,.heic,.heif'];
      const uris = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) {
        this.status = '已取消拼图';
        return;
      }
      const generation = this.beginDocumentReplacement('正在合成拼图…');
      try {
        const size = 2048;
        const gap = 14;
        const canvas = new OffscreenCanvas(size, size);
        const ctx = canvas.getContext('2d');
        ctx.fillStyle = '#ffffff';
        ctx.fillRect(0, 0, size, size);
        const count = Math.min(uris.length, tpl.cells.length);
        for (let i = 0; i < count; i++) {
          const data = this.readPickedFile(uris[i]);
          const source = image.createImageSource(data);
          const pm = await source.createPixelMap();
          const meta = await pm.getImageInfo();
          const iw = meta.size.width;
          const ih = meta.size.height;
          const cell = tpl.cells[i];
          const dx = cell[0] * size + gap / 2;
          const dy = cell[1] * size + gap / 2;
          const dw = cell[2] * size - gap;
          const dh = cell[3] * size - gap;
          const srcRatio = iw / ih;
          const dstRatio = dw / dh;
          let sx = 0;
          let sy = 0;
          let sw = iw;
          let sh = ih;
          if (srcRatio > dstRatio) {
            sw = ih * dstRatio;
            sx = (iw - sw) / 2;
          } else {
            sh = iw / dstRatio;
            sy = (ih - sh) / 2;
          }
          ctx.drawImage(pm, sx, sy, sw, sh, dx, dy, dw, dh);
          pm.release();
          source.release();
        }
        const pixels = ctx.getImageData(0, 0, size, size);
        const init: image.InitializationOptions = {
          size: { width: size, height: size },
          pixelFormat: image.PixelMapFormat.RGBA_8888,
          editable: false
        };
        const composed = await image.createPixelMap(pixels.data.buffer as ArrayBuffer, init);
        const packer = image.createImagePacker();
        const png = await packer.packing(composed, { format: 'image/png', quality: 100 });
        composed.release();
        packer.release();
        const outcome = await Engine.open('拼图.png', png);
        if (!this.isCurrentDocumentLoad(generation)) {
          Engine.close(outcome.id);
          return;
        }
        this.docId = outcome.id;
        this.rememberSource('拼图.png', png.byteLength);
        this.info = outcome.info;
        if (this.cropMode) {
          this.cropDiscard();
        }
        this.layers = flattenLayers(outcome.info.layers, 0);
        this.selectedLayerId = 0;
        this.layerOpacity = 100;
        this.adjust = emptyAdjustment();
        this.fxReset();
        this.editReset();
        this.trResetDraft();
        this.cancelStroke();
        this.cancelShape();
        this.resetView();
        this.applyDefaultZoom();
        this.clearAllLayerThumbs();
        this.loadAllLayerThumbs();
        this.resetRenderCache();
        this.resetRenderStats();
        this.syncDocRevision();
        this.syncCanvasDraft();
        this.syncGuides();
        await this.refreshPreview();
        this.status = '拼图完成 · ' + size + ' × ' + size + ' · ' + count + ' 图';
      } finally {
        this.finishDocumentLoad(generation);
      }
    } catch (err) {
      this.status = '拼图失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '拼图失败：' + this.messageOf(err as Object) });
    }
  }

  private borderPresets(): BorderPreset[] {
    return [
      { id: 'white', label: '白', color: [1.0, 1.0, 1.0, 1.0] },
      { id: 'black', label: '黑', color: [0.0, 0.0, 0.0, 1.0] },
      { id: 'film', label: '胶片', color: [0.08, 0.08, 0.08, 1.0] },
      { id: 'mint', label: '薄荷', color: [0.62, 0.85, 0.42, 1.0] }
    ];
  }

  /** 沿画布边缘画一条闭合描边矩形：路径内缩半个描边宽度，保证边框完整落在画布内。 */
  private addBorder(): void {
    if (this.docId === 0 || this.info === undefined) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    const preset = this.borderPresets().find((item: BorderPreset) => item.id === this.borderColorId);
    if (preset === undefined) {
      return;
    }
    const width = this.borderStrokeWidth;
    const inset = width / 2;
    const w = this.info.width;
    const h = this.info.height;
    const points: number[][] = [[inset, inset], [w - inset, inset], [w - inset, h - inset], [inset, h - inset]];
    try {
      const outcome = Engine.vectorPathCreate(this.docId, JSON.stringify({
        name: '边框 · ' + preset.label,
        stroke: preset.color,
        strokeWidth: width,
        points: points,
        closed: true
      }));
      this.info = outcome.info;
      this.layers = flattenLayers(outcome.info.layers, 0);
      this.selectedLayerId = outcome.layerId;
      this.clearLayerThumbCache(outcome.layerId);
      this.loadLayerThumb(outcome.layerId);
      this.syncDocRevision();
      this.refreshPreview();
      this.status = '已添加边框：' + preset.label + ' · ' + width + ' px';
    } catch (err) {
      this.status = '边框失败：' + this.messageOf(err as Object);
    }
  }

  private async addAdjustment(kind: string, params?: string): Promise<void> {
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    try {
      const hadSelection = this.selectionActive;
      Engine.addAdjustment(this.docId, kind, params === undefined ? this.defaultParams(kind) : params);
      await this.afterEdit();
      let newest = 0;
      for (const layer of this.layers) {
        if (layer.kind === 'Adjustment' && layer.id > newest) {
          newest = layer.id;
        }
      }
      for (const layer of this.layers) {
        if (layer.id === newest) {
          this.selectLayer(layer);
          break;
        }
      }
      this.status = hadSelection ? '已添加调整图层（选区已生成蒙版）' : '已添加调整图层';
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private adjustWith(patch: AdjustPatch): AdjustmentInfo {
    const a = this.adjust;
    return {
      type: a.type,
      brightness: patch.brightness !== undefined ? patch.brightness : a.brightness,
      contrast: patch.contrast !== undefined ? patch.contrast : a.contrast,
      exposure: patch.exposure !== undefined ? patch.exposure : a.exposure,
      offset: patch.offset !== undefined ? patch.offset : a.offset,
      gamma: patch.gamma !== undefined ? patch.gamma : a.gamma,
      vibrance: patch.vibrance !== undefined ? patch.vibrance : a.vibrance,
      saturation: patch.saturation !== undefined ? patch.saturation : a.saturation,
      hue: patch.hue !== undefined ? patch.hue : a.hue,
      lightness: patch.lightness !== undefined ? patch.lightness : a.lightness,
      levels: patch.levels !== undefined ? patch.levels : a.levels,
      level: patch.level !== undefined ? patch.level : a.level,
      levelsData: patch.levelsData !== undefined ? patch.levelsData : a.levelsData,
      curvesData: patch.curvesData !== undefined ? patch.curvesData : a.curvesData,
      temperature: patch.temperature !== undefined ? patch.temperature : a.temperature,
      tint: patch.tint !== undefined ? patch.tint : a.tint,
      shadows: patch.shadows !== undefined ? patch.shadows : a.shadows,
      midtones: patch.midtones !== undefined ? patch.midtones : a.midtones,
      highlights: patch.highlights !== undefined ? patch.highlights : a.highlights,
      preserveLuminosity: patch.preserveLuminosity !== undefined ? patch.preserveLuminosity : a.preserveLuminosity,
      matrix: patch.matrix !== undefined ? patch.matrix : a.matrix,
      monochrome: patch.monochrome !== undefined ? patch.monochrome : a.monochrome,
      color: patch.color !== undefined ? patch.color : a.color,
      density: patch.density !== undefined ? patch.density : a.density,
      amount: patch.amount !== undefined ? patch.amount : a.amount,
      midpoint: patch.midpoint !== undefined ? patch.midpoint : a.midpoint,
      roundness: patch.roundness !== undefined ? patch.roundness : a.roundness,
      feather: patch.feather !== undefined ? patch.feather : a.feather,
      weights: patch.weights !== undefined ? patch.weights : a.weights,
      tinted: patch.tinted !== undefined ? patch.tinted : a.tinted,
      tintColor: patch.tintColor !== undefined ? patch.tintColor : a.tintColor,
      gradientStops: patch.gradientStops !== undefined ? patch.gradientStops : a.gradientStops,
      reverse: patch.reverse !== undefined ? patch.reverse : a.reverse,
      dither: patch.dither !== undefined ? patch.dither : a.dither,
      lookupName: patch.lookupName !== undefined ? patch.lookupName : a.lookupName,
      lut: patch.lut !== undefined ? patch.lut : a.lut,
      lookupSize: patch.lookupSize !== undefined ? patch.lookupSize : a.lookupSize,
      lookupTetrahedral: patch.lookupTetrahedral !== undefined ? patch.lookupTetrahedral : a.lookupTetrahedral,
      hueRanges: patch.hueRanges !== undefined ? patch.hueRanges : a.hueRanges,
      colorize: a.colorize
    };
  }

  private levelsInfo(): LevelsAdjustmentInfo {
    return this.adjust.levelsData ?? defaultLevelsAdjustment();
  }

  private curvesInfo(): CurvesAdjustmentInfo {
    return this.adjust.curvesData ?? defaultCurvesAdjustment();
  }

  private levelsSelectedChannel(): LevelsChannelInfo {
    const data = this.levelsInfo();
    if (this.levelsChannel === 4) {
      return data.black;
    }
    return this.levelsChannel === 0 ? data.master : data.perChannel[this.levelsChannel - 1];
  }

  private curvesSelectedPoints(): CurvePointInfo[] {
    const data = this.curvesInfo();
    if (this.curvesChannel === 4) {
      return data.black;
    }
    return this.curvesChannel === 0 ? data.master : data.perChannel[this.curvesChannel - 1];
  }

  private curvesSelectedPoint(): CurvePointInfo | undefined {
    const points = this.curvesSelectedPoints();
    return points.length > 0 ? points[Math.max(0, Math.min(points.length - 1, this.curvesPointIndex))] : undefined;
  }

  private setLevelsChannel(channel: number): void {
    if (this.toneChannelAvailable('levels', channel)) {
      this.levelsChannel = channel;
    }
  }

  private setCurvesChannel(channel: number): void {
    if (this.toneChannelAvailable('curves', channel)) {
      this.curvesChannel = channel;
      this.curvesPointIndex = 0;
      this.drawCurveGraph();
    }
  }

  private updateLevelsChannel(channel: LevelsChannelInfo): void {
    const data = this.levelsInfo();
    const perChannel: [LevelsChannelInfo, LevelsChannelInfo, LevelsChannelInfo] = [
      data.perChannel[0], data.perChannel[1], data.perChannel[2]
    ];
    if (this.levelsChannel === 0) {
      data.master = channel;
    } else if (this.levelsChannel === 4) {
      data.black = channel;
    } else {
      perChannel[this.levelsChannel - 1] = channel;
    }
    data.perChannel = perChannel;
    this.adjust = this.adjustWith({ levelsData: data });
  }

  private setLevelsValue(field: string, value: number): void {
    // 当前选中层就是提交目标；切换选中层后由 commitAdjustment 的引擎校验兜底。
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    const channel = this.levelsSelectedChannel();
    const next: LevelsChannelInfo = {
      inBlack: channel.inBlack,
      inWhite: channel.inWhite,
      gamma: channel.gamma,
      outBlack: channel.outBlack,
      outWhite: channel.outWhite
    };
    switch (field) {
      case 'inBlack':
        next.inBlack = Math.max(0, Math.min(1, value));
        if (next.inBlack >= next.inWhite) {
          return;
        }
        break;
      case 'inWhite':
        next.inWhite = Math.max(0, Math.min(1, value));
        if (next.inWhite <= next.inBlack) {
          return;
        }
        break;
      case 'gamma':
        next.gamma = Math.max(0.01, Math.min(100, value));
        break;
      case 'outBlack':
        next.outBlack = Math.max(0, Math.min(value, next.outWhite));
        break;
      case 'outWhite':
        next.outWhite = Math.min(1, Math.max(value, next.outBlack));
        break;
      default:
        return;
    }
    this.updateLevelsChannel(next);
  }

  private resetLevelsChannel(): void {
    this.updateLevelsChannel(identityLevelsChannel());
    this.commitLevels();
  }

  private resetLevels(): void {
    const data = defaultLevelsAdjustment();
    data.space = this.levelsInfo().space;
    this.adjust = this.adjustWith({ levelsData: data });
    this.commitLevels();
  }

  private setLevelsSpace(space: string): void {
    const data = this.levelsInfo();
    data.space = space;
    this.adjust = this.adjustWith({ levelsData: data });
    this.levelsChannel = this.toneChannelAvailable('levels', this.levelsChannel) ? this.levelsChannel : (space === 'lab' ? 1 : 0);
    this.commitLevels();
  }

  private updateCurve(points: CurvePointInfo[], selectedIndex: number = this.curvesPointIndex): void {
    const data = this.curvesInfo();
    const perChannel: [CurvePointInfo[], CurvePointInfo[], CurvePointInfo[]] = [
      data.perChannel[0], data.perChannel[1], data.perChannel[2]
    ];
    if (this.curvesChannel === 0) {
      data.master = points;
    } else if (this.curvesChannel === 4) {
      data.black = points;
    } else {
      perChannel[this.curvesChannel - 1] = points;
    }
    data.perChannel = perChannel;
    this.curvesPointIndex = Math.max(0, Math.min(points.length - 1, selectedIndex));
    this.adjust = this.adjustWith({ curvesData: data });
    this.drawCurveGraph();
  }

  private selectCurvePoint(index: number): void {
    const points = this.curvesSelectedPoints();
    if (index >= 0 && index < points.length) {
      this.curvesPointIndex = index;
      this.drawCurveGraph();
    }
  }

  private setCurveCoordinate(field: string, value: number): void {
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    const points = this.curvesSelectedPoints();
    const index = Math.max(0, Math.min(points.length - 1, this.curvesPointIndex));
    if (points.length < 2) {
      return;
    }
    const next = points.map((point: CurvePointInfo): CurvePointInfo => ({ input: point.input, output: point.output }));
    if (field === 'input') {
      const lower = index === 0 ? 0 : (next[index - 1].input + next[index].input) / 2;
      const upper = index === next.length - 1 ? 1 : (next[index].input + next[index + 1].input) / 2;
      const input = Math.max(lower, Math.min(upper, value));
      if ((index > 0 && input <= next[index - 1].input) ||
        (index < next.length - 1 && input >= next[index + 1].input)) {
        return;
      }
      next[index].input = input;
    } else if (field === 'output') {
      next[index].output = Math.max(0, Math.min(1, value));
    } else {
      return;
    }
    this.updateCurve(next, index);
  }

  private addCurvePoint(input: number, output: number): void {
    const points = this.curvesSelectedPoints();
    if (points.length >= 32) {
      this.status = '触屏曲线最多保留 32 个控制点';
      return;
    }
    let best = 0;
    let width = -1;
    for (let i = 0; i < points.length - 1; i++) {
      const span = points[i + 1].input - points[i].input;
      if (span > width) {
        width = span;
        best = i;
      }
    }
    const lower = points[best].input + 0.005;
    const upper = points[best + 1].input - 0.005;
    if (upper < lower) {
      return;
    }
    const x = Math.max(lower, Math.min(upper, input));
    const next = points.map((point: CurvePointInfo): CurvePointInfo => ({ input: point.input, output: point.output }));
    const added: CurvePointInfo = { input: x, output: Math.max(0, Math.min(1, output)) };
    next.splice(best + 1, 0, added);
    this.updateCurve(next, best + 1);
    this.commitCurves();
  }

  private removeCurvePoint(): void {
    const points = this.curvesSelectedPoints();
    if (points.length <= 2) {
      return;
    }
    const index = Math.max(0, Math.min(points.length - 1, this.curvesPointIndex));
    const next = points.map((point: CurvePointInfo): CurvePointInfo => ({ input: point.input, output: point.output }));
    next.splice(index, 1);
    this.updateCurve(next, index > 0 ? index - 1 : 0);
    this.commitCurves();
  }

  private resetCurveChannel(): void {
    this.updateCurve(identityCurve(), 0);
    this.commitCurves();
  }

  private resetCurves(): void {
    const data = defaultCurvesAdjustment();
    data.space = this.curvesInfo().space;
    data.pencil = this.curvesInfo().pencil;
    this.adjust = this.adjustWith({ curvesData: data });
    this.curvesPointIndex = 0;
    this.commitCurves();
    this.drawCurveGraph();
  }

  private applyCurvePreset(preset: string): void {
    let points: CurvePointInfo[];
    switch (preset) {
      case 'lighten':
        points = [{ input: 0, output: 0.12 }, { input: 0.5, output: 0.58 }, { input: 1, output: 1 }];
        break;
      case 'darken':
        points = [{ input: 0, output: 0 }, { input: 0.5, output: 0.42 }, { input: 1, output: 0.88 }];
        break;
      case 'contrast':
        points = [{ input: 0, output: 0 }, { input: 0.25, output: 0.16 }, { input: 0.75, output: 0.84 }, { input: 1, output: 1 }];
        break;
      case 'fade':
        points = [{ input: 0, output: 0.12 }, { input: 0.5, output: 0.52 }, { input: 1, output: 0.88 }];
        break;
      default:
        points = identityCurve();
        break;
    }
    this.updateCurve(normalizeCurvePoints(points), 0);
    this.commitCurves();
  }

  private setCurvesSpace(space: string): void {
    const data = this.curvesInfo();
    data.space = space;
    this.adjust = this.adjustWith({ curvesData: data });
    this.curvesChannel = this.toneChannelAvailable('curves', this.curvesChannel) ? this.curvesChannel : (space === 'lab' ? 1 : 0);
    this.curvesPointIndex = 0;
    this.commitCurves();
    this.drawCurveGraph();
  }

  private setCurvesPencil(pencil: boolean): void {
    const data = this.curvesInfo();
    data.pencil = pencil;
    this.adjust = this.adjustWith({ curvesData: data });
    this.commitCurves();
    this.drawCurveGraph();
  }

  private toneSpaceSelected(kind: string): string {
    return kind === 'levels' ? this.levelsInfo().space : this.curvesInfo().space;
  }

  private toneChannelAvailable(kind: string, index: number): boolean {
    const space = this.toneSpaceSelected(kind);
    return space === 'lab' ? index >= 1 && index <= 3 : space === 'cmyk' || index !== 4;
  }

  private toneChannelLabel(kind: string, index: number): string {
    const space = this.toneSpaceSelected(kind);
    if (space === 'lab') {
      return index === 1 ? '明度' : index === 2 ? 'a 色轴' : 'b 色轴';
    }
    if (space === 'cmyk') {
      return index === 1 ? '青' : index === 2 ? '洋红' : index === 3 ? '黄' : index === 4 ? '黑色' : '主通道';
    }
    return index === 1 ? '红' : index === 2 ? '绿' : index === 3 ? '蓝' : '主通道';
  }

  private toneChannelColor(kind: string, index: number): string {
    if (index === 1) {
      return this.toneSpaceSelected(kind) === 'lab' ? '#f5d76e' : '#ff6b6b';
    }
    if (index === 2) {
      return '#51cf66';
    }
    if (index === 3) {
      return '#748ffc';
    }
    return index === 4 ? '#a9b7c6' : '#e7dbff';
  }

  private toneChannelSelected(kind: string, index: number): boolean {
    return (kind === 'levels' ? this.levelsChannel : this.curvesChannel) === index;
  }

  private curveGraphTap(x: number, y: number): void {
    const input = Math.max(0, Math.min(1, (x - 8) / 224));
    const output = 1 - Math.max(0, Math.min(1, (y - 8) / 224));
    const points = this.curvesSelectedPoints();
    let nearest = -1;
    let distance = 18;
    for (let i = 0; i < points.length; i++) {
      const dx = 8 + points[i].input * 224 - x;
      const dy = 8 + (1 - points[i].output) * 224 - y;
      const candidate = Math.sqrt(dx * dx + dy * dy);
      if (candidate < distance) {
        distance = candidate;
        nearest = i;
      }
    }
    if (nearest >= 0) {
      this.selectCurvePoint(nearest);
    } else {
      this.addCurvePoint(input, output);
    }
  }

  private curvePath(points: CurvePointInfo[], pencil: boolean): string {
    const samples = curveSamples(points, pencil);
    let commands = '';
    for (let i = 0; i < samples.length; i++) {
      const x = 8 + i / (samples.length - 1) * 224;
      const y = 8 + (1 - samples[i]) * 224;
      commands += (i === 0 ? 'M' : 'L') + x.toFixed(2) + ' ' + y.toFixed(2) + ' ';
    }
    return commands;
  }

  private curveChannelColor(): string {
    return this.toneChannelColor('curves', this.curvesChannel);
  }

  // 曲线画布固定 240 vp：tap 映射 8..232 与 curveGraphTap 的坐标口径一致。
  private drawCurveGraph(): void {
    try {
      const ctx = this.curveCtx;
      const size = 240;
      ctx.clearRect(0, 0, size, size);
      ctx.fillStyle = '#0b0d12';
      ctx.fillRect(0, 0, size, size);
      ctx.strokeStyle = '#2a2f3a';
      ctx.lineWidth = 1;
      for (let i = 1; i < 4; i++) {
        const p = 8 + 224 * i / 4;
        ctx.beginPath();
        ctx.moveTo(p, 8);
        ctx.lineTo(p, 232);
        ctx.stroke();
        ctx.beginPath();
        ctx.moveTo(8, p);
        ctx.lineTo(232, p);
        ctx.stroke();
      }
      ctx.strokeStyle = '#3a3550';
      ctx.beginPath();
      ctx.moveTo(8, 232);
      ctx.lineTo(232, 8);
      ctx.stroke();
      const points = this.curvesSelectedPoints();
      if (points.length >= 2) {
        const samples = curveSamples(points, this.curvesInfo().pencil);
        ctx.strokeStyle = this.curveChannelColor();
        ctx.lineWidth = 2;
        ctx.beginPath();
        for (let i = 0; i < samples.length; i++) {
          const x = 8 + i / (samples.length - 1) * 224;
          const y = 8 + (1 - samples[i]) * 224;
          if (i === 0) {
            ctx.moveTo(x, y);
          } else {
            ctx.lineTo(x, y);
          }
        }
        ctx.stroke();
        for (let i = 0; i < points.length; i++) {
          const x = 8 + points[i].input * 224;
          const y = 8 + (1 - points[i].output) * 224;
          ctx.fillStyle = i === this.curvesPointIndex ? '#ffffff' : this.curveChannelColor();
          ctx.beginPath();
          ctx.arc(x, y, i === this.curvesPointIndex ? 5 : 4, 0, Math.PI * 2);
          ctx.fill();
        }
      }
    } catch (err) {
      // Canvas 尚未挂载：onReady 时还会再画一次。
    }
  }

  private commitLevels(): void {
    this.commitAdjustment(JSON.stringify(this.levelsInfo()));
  }

  private commitCurves(): void {
    this.commitAdjustment(JSON.stringify(this.curvesInfo()));
  }

  private beginToneEdit(kind: string): void {
    if (kind === 'levels') {
      this.levelsEditDocId = this.docId;
      this.levelsEditLayerId = this.selectedLayerId;
    } else {
      this.curvesEditDocId = this.docId;
      this.curvesEditLayerId = this.selectedLayerId;
    }
  }

  private cancelToneEdit(kind: string): void {
    if (kind === 'levels') {
      this.levelsEditDocId = 0;
      this.levelsEditLayerId = 0;
    } else {
      this.curvesEditDocId = 0;
      this.curvesEditLayerId = 0;
    }
  }

  private commitToneEdit(kind: string, params: string): void {
    const docId = kind === 'levels' ? this.levelsEditDocId : this.curvesEditDocId;
    const layerId = kind === 'levels' ? this.levelsEditLayerId : this.curvesEditLayerId;
    this.cancelToneEdit(kind);
    if (docId === 0 || layerId === 0 || docId !== this.docId || layerId !== this.selectedLayerId) {
      return;
    }
    try {
      Engine.updateAdjustment(docId, layerId, params);
      this.afterEdit();
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private commitBrightnessContrast(): void {
    this.commitAdjustment(JSON.stringify({ brightness: this.adjust.brightness, contrast: this.adjust.contrast }));
  }

  private commitExposure(): void {
    this.commitAdjustment(JSON.stringify({ exposure: this.adjust.exposure, offset: this.adjust.offset, gamma: this.adjust.gamma }));
  }

  private commitVibrance(): void {
    this.commitAdjustment(JSON.stringify({ vibrance: this.adjust.vibrance, saturation: this.adjust.saturation }));
  }

  /** 六个颜色通道，缺省范围与引擎 HueRange::neutral 一致（红/黄/绿/青/蓝/洋红）。 */
  private hslRanges(): HueRangeInfo[] {
    const existing: HueRangeInfo[] | undefined = this.adjust.hueRanges;
    if (existing !== undefined && existing.length === 6) {
      return existing;
    }
    const defaults: HueRangeInfo[] = [];
    for (let i = 0; i < 6; i++) {
      const c = 60 * i;
      const neutral: HueRangeInfo = { hue: 0, saturation: 0, lightness: 0, bounds: [c - 45, c - 15, c + 15, c + 45] };
      defaults.push(neutral);
    }
    return defaults;
  }

  private hslFieldValue(field: string): number {
    if (this.hslChannel === 0) {
      if (field === 'hue') { return this.adjust.hue; }
      if (field === 'saturation') { return this.adjust.saturation; }
      return this.adjust.lightness;
    }
    const range: HueRangeInfo = this.hslRanges()[this.hslChannel - 1];
    if (field === 'hue') { return range.hue; }
    if (field === 'saturation') { return range.saturation; }
    return range.lightness;
  }

  private setHslField(field: string, value: number): void {
    if (this.hslChannel === 0) {
      this.adjust = this.adjustWith({
        hue: field === 'hue' ? value : this.adjust.hue,
        saturation: field === 'saturation' ? value : this.adjust.saturation,
        lightness: field === 'lightness' ? value : this.adjust.lightness
      });
      return;
    }
    const source: HueRangeInfo[] = this.hslRanges();
    const target: number = this.hslChannel - 1;
    const next: HueRangeInfo[] = [];
    for (let i = 0; i < source.length; i++) {
      const r: HueRangeInfo = source[i];
      const updated: HueRangeInfo = {
        hue: i === target && field === 'hue' ? value : r.hue,
        saturation: i === target && field === 'saturation' ? value : r.saturation,
        lightness: i === target && field === 'lightness' ? value : r.lightness,
        bounds: r.bounds
      };
      next.push(updated);
    }
    this.adjust = this.adjustWith({ hueRanges: next });
  }

  private cloneHueRanges(source: HueRangeInfo[]): HueRangeInfo[] {
    const out: HueRangeInfo[] = [];
    for (let i = 0; i < source.length; i++) {
      const r: HueRangeInfo = source[i];
      out.push({
        hue: r.hue,
        saturation: r.saturation,
        lightness: r.lightness,
        bounds: [r.bounds[0], r.bounds[1], r.bounds[2], r.bounds[3]]
      });
    }
    return out;
  }

  private currentHslPayload(): HslPayload {
    return {
      hue: this.adjust.hue,
      saturation: this.adjust.saturation,
      lightness: this.adjust.lightness,
      colorize: this.adjust.colorize,
      ranges: this.cloneHueRanges(this.hslRanges())
    };
  }

  private pushHslHistory(entry: HslPayload): void {
    this.hslUndoStack.push(entry);
    if (this.hslUndoStack.length > 32) {
      this.hslUndoStack.shift();
    }
    this.hslRedoStack = [];
    this.syncPanelHistoryCounts();
  }

  private hslBeginHistory(mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin ||
      (mode === SliderChangeMode.Click && this.hslHistoryBase === undefined)) {
      this.hslHistoryBase = this.currentHslPayload();
    }
  }

  private hslEndHistory(mode: SliderChangeMode): void {
    if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) {
      return;
    }
    if (this.hslHistoryBase === undefined) {
      return;
    }
    this.pushHslHistory(this.hslHistoryBase);
    this.hslHistoryBase = undefined;
  }

  private applyHslHistory(entry: HslPayload, verb: string): void {
    this.adjust = this.adjustWith({
      hue: entry.hue,
      saturation: entry.saturation,
      lightness: entry.lightness,
      hueRanges: entry.ranges ?? this.hslRanges()
    });
    this.commitHueSaturation();
    this.status = '色相/饱和度：已' + verb;
  }

  private hslUndo(): void {
    const entry: HslPayload | undefined = this.hslUndoStack.pop();
    if (entry === undefined) {
      return;
    }
    this.hslRedoStack.push(this.currentHslPayload());
    this.applyHslHistory(entry, '撤销');
    this.syncPanelHistoryCounts();
  }

  private hslRedo(): void {
    const entry: HslPayload | undefined = this.hslRedoStack.pop();
    if (entry === undefined) {
      return;
    }
    this.hslUndoStack.push(this.currentHslPayload());
    this.applyHslHistory(entry, '重做');
    this.syncPanelHistoryCounts();
  }

  private stepHslField(field: string, direction: number, min: number, max: number): void {
    let next: number = Math.round(this.hslFieldValue(field)) + direction;
    if (next < min) {
      next = min;
    }
    if (next > max) {
      next = max;
    }
    if (next === this.hslFieldValue(field)) {
      return;
    }
    const before: HslPayload = this.currentHslPayload();
    this.setHslField(field, next);
    this.pushHslHistory(before);
    this.commitHueSaturation();
  }

  private commitHueSaturation(): void {
    const payload: HslPayload = {
      hue: this.adjust.hue,
      saturation: this.adjust.saturation,
      lightness: this.adjust.lightness,
      colorize: this.adjust.colorize
    };
    if (this.hslChannel > 0) {
      payload.ranges = this.hslRanges();
    }
    this.commitAdjustment(JSON.stringify(payload));
  }

  private commitPosterize(): void {
    this.commitAdjustment(JSON.stringify({ levels: this.adjust.levels }));
  }

  private commitThreshold(): void {
    this.commitAdjustment(JSON.stringify({ level: this.adjust.level }));
  }

  private commitWhiteBalance(): void {
    this.commitAdjustment(JSON.stringify({ temperature: this.adjust.temperature ?? 0, tint: this.adjust.tint ?? 0 }));
  }

  private commitColorBalance(): void {
    this.commitAdjustment(JSON.stringify({ shadows: this.axisOf('shadows'), midtones: this.axisOf('midtones'), highlights: this.axisOf('highlights'), preserveLuminosity: true }));
  }

  private commitVignette(): void {
    this.commitAdjustment(JSON.stringify({
      amount: this.adjust.amount ?? 0,
      midpoint: this.adjust.midpoint ?? 50,
      roundness: this.adjust.roundness ?? 0,
      feather: this.adjust.feather ?? 50
    }));
  }

  private commitChannelMixer(): void {
    this.commitAdjustment(JSON.stringify({ matrix: this.adjust.matrix ?? [[100, 0, 0, 0], [0, 100, 0, 0], [0, 0, 100, 0]], monochrome: false }));
  }

  private commitPhotoFilter(): void {
    this.commitAdjustment(JSON.stringify({ color: this.adjust.color ?? [1.0, 0.83, 0.28], density: this.adjust.density ?? 25, preserveLuminosity: true }));
  }

  private commitBlackWhite(): void {
    this.commitAdjustment(JSON.stringify({
      weights: this.adjust.weights ?? [40, 60, 40, 60, 20, 80],
      tinted: this.adjust.tinted ?? false,
      tintColor: this.adjust.tintColor ?? [0.882, 0.827, 0.702]
    }));
  }

  private commitGradientMap(): void {
    this.commitAdjustment(JSON.stringify({
      stops: this.adjust.gradientStops ?? [{ location: 0, color: [0, 0, 0] }, { location: 1, color: [1, 1, 1] }],
      reverse: this.adjust.reverse ?? false,
      dither: this.adjust.dither ?? false
    }));
  }

  private commitColorLookup(): void {
    this.commitAdjustment(JSON.stringify({
      lut: this.adjust.lut ?? 'warm',
      lookupTetrahedral: this.adjust.lookupTetrahedral ?? false,
      dither: this.adjust.dither ?? false
    }));
  }

  private blackWhiteWeight(index: number): number {
    return (this.adjust.weights ?? [40, 60, 40, 60, 20, 80])[index];
  }

  private blackWhiteWeightsWith(index: number, value: number): number[] {
    const next: number[] = (this.adjust.weights ?? [40, 60, 40, 60, 20, 80]).slice();
    next[index] = value;
    return next;
  }

  private tintColorCell(index: number): number {
    return (this.adjust.tintColor ?? [0.882, 0.827, 0.702])[index];
  }

  private tintColorWith(index: number, value: number): number[] {
    const next: number[] = (this.adjust.tintColor ?? [0.882, 0.827, 0.702]).slice();
    next[index] = value;
    return next;
  }

  private gradientStops(): GradientStopInfo[] {
    return this.adjust.gradientStops ?? [{ location: 0, color: [0, 0, 0] }, { location: 1, color: [1, 1, 1] }];
  }

  private async applyGradientPreset(id: string): Promise<void> {
    let stops: GradientStopInfo[] = [{ location: 0, color: [0, 0, 0] }, { location: 1, color: [1, 1, 1] }];
    if (id === 'sepia') {
      stops = [{ location: 0, color: [0.08, 0.04, 0.01] }, { location: 0.55, color: [0.72, 0.48, 0.22] }, { location: 1, color: [1.0, 0.94, 0.78] }];
    } else if (id === 'cool') {
      stops = [{ location: 0, color: [0.02, 0.05, 0.16] }, { location: 0.55, color: [0.18, 0.55, 0.78] }, { location: 1, color: [0.9, 0.98, 1.0] }];
    } else if (id === 'warm') {
      stops = [{ location: 0, color: [0.12, 0.03, 0.02] }, { location: 0.55, color: [0.9, 0.38, 0.12] }, { location: 1, color: [1.0, 0.94, 0.7] }];
    } else if (id === 'infrared') {
      stops = [{ location: 0, color: [0.08, 0.0, 0.12] }, { location: 0.5, color: [0.55, 0.08, 0.42] }, { location: 1, color: [1.0, 0.86, 0.62] }];
    }
    const params = JSON.stringify({ stops: stops, reverse: this.adjust.reverse ?? false, dither: this.adjust.dither ?? false });
    if (this.adjust.type === 'gradientMap') {
      this.adjust = this.adjustWith({ gradientStops: stops });
      this.commitGradientMap();
    } else {
      await this.addAdjustment('gradientMap', params);
    }
  }

  private async applyLookup(id: string): Promise<void> {
    const params = JSON.stringify({ lut: id, lookupTetrahedral: this.adjust.lookupTetrahedral ?? false, dither: this.adjust.dither ?? false });
    if (this.adjust.type === 'colorLookup') {
      this.adjust = this.adjustWith({ lut: id });
      this.commitColorLookup();
    } else {
      await this.addAdjustment('colorLookup', params);
    }
  }

  private axisOf(key: string): number[] {
    if (key === 'shadows') {
      return this.adjust.shadows ?? [0, 0, 0];
    }
    if (key === 'midtones') {
      return this.adjust.midtones ?? [0, 0, 0];
    }
    return this.adjust.highlights ?? [0, 0, 0];
  }

  private colorBalanceWith(key: string, index: number, value: number): number[] {
    const old: number[] = this.axisOf(key);
    const next: number[] = [old[0], old[1], old[2]];
    next[index] = value;
    return next;
  }

  private matrixCell(r: number, c: number): number {
    const m: number[][] = this.adjust.matrix ?? [[100, 0, 0, 0], [0, 100, 0, 0], [0, 0, 100, 0]];
    return m[r][c];
  }

  private matrixWith(r: number, c: number, value: number): number[][] {
    const m: number[][] = this.adjust.matrix ?? [[100, 0, 0, 0], [0, 100, 0, 0], [0, 0, 100, 0]];
    const r0: number[] = [m[0][0], m[0][1], m[0][2], m[0][3]];
    const r1: number[] = [m[1][0], m[1][1], m[1][2], m[1][3]];
    const r2: number[] = [m[2][0], m[2][1], m[2][2], m[2][3]];
    if (r === 0) {
      r0[c] = value;
    } else if (r === 1) {
      r1[c] = value;
    } else {
      r2[c] = value;
    }
    return [r0, r1, r2];
  }

  private photoColorCell(index: number): number {
    const c: number[] = this.adjust.color ?? [1.0, 0.83, 0.28];
    return c[index];
  }

  private photoColorWith(index: number, value: number): number[] {
    const old: number[] = this.adjust.color ?? [1.0, 0.83, 0.28];
    const next: number[] = [old[0], old[1], old[2]];
    next[index] = value;
    return next;
  }

  // 自动色阶（借鉴 Pinta/Photopea 的 Auto Enhance）：按 0.1% 截断的直方图分位数逐通道
  // 计算 inBlack/inWhite，生成一个非破坏性 Levels 调整层；灰度系数不动。
  private async autoLevels(): Promise<void> {
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    try {
      const h = await Engine.histogram(this.docId);
      const rgb: number[][] = h.rgb;
      if (rgb.length < 3 || rgb[0].length === 0) {
        this.status = '直方图数据不足，无法自动色阶';
        return;
      }
      const clip = Math.max(1, Math.round(h.samples * 0.001));
      const data = defaultLevelsAdjustment();
      for (let ch = 0; ch < 3; ch++) {
        const bins: number[] = rgb[ch];
        const span = bins.length;
        let lo = 0;
        let hi = span - 1;
        let acc = 0;
        for (let i = 0; i < span; i++) {
          acc += bins[i];
          if (acc >= clip) {
            lo = i;
            break;
          }
        }
        acc = 0;
        for (let i = span - 1; i >= 0; i--) {
          acc += bins[i];
          if (acc >= clip) {
            hi = i;
            break;
          }
        }
        if (hi > lo) {
          const c = data.perChannel[ch];
          c.inBlack = lo / span;
          c.inWhite = (hi + 1) / span;
        }
      }
      await this.addAdjustment('levels', JSON.stringify(data));
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  @Builder
  ColorBalanceSlider(label: string, axis: string, index: number) {
    Row({ space: 8 }) {
      Text(label).fontSize(11).fontColor('#b9a9e0').width(52)
      Slider({ value: this.axisOf(axis)[index], min: -100, max: 100, step: 1 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          if (axis === 'shadows') {
            this.adjust = this.adjustWith({ shadows: this.colorBalanceWith('shadows', index, value) });
          } else if (axis === 'midtones') {
            this.adjust = this.adjustWith({ midtones: this.colorBalanceWith('midtones', index, value) });
          } else {
            this.adjust = this.adjustWith({ highlights: this.colorBalanceWith('highlights', index, value) });
          }
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitColorBalance();
          }
        })
      Text(Math.round(this.axisOf(axis)[index]).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
    }.width('100%')
  }

  @Builder
  ChannelMixerSlider(label: string, input: number, output: number) {
    Row({ space: 8 }) {
      Text(label).fontSize(11).fontColor('#b9a9e0').width(52)
      Slider({ value: this.matrixCell(output, input), min: -100, max: 100, step: 1 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.adjust = this.adjustWith({ matrix: this.matrixWith(output, input, value) });
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitChannelMixer();
          }
        })
      Text(Math.round(this.matrixCell(output, input)).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
    }.width('100%')
  }

  @Builder
  PhotoFilterColorSlider(label: string, index: number) {
    Row({ space: 8 }) {
      Text(label).fontSize(11).fontColor('#b9a9e0').width(52)
      Slider({ value: this.photoColorCell(index), min: 0, max: 1, step: 0.01 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.adjust = this.adjustWith({ color: this.photoColorWith(index, value) });
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitPhotoFilter();
          }
        })
      Text(this.photoColorCell(index).toFixed(2)).fontSize(11).fontColor('#b9a9e0').width(34)
    }.width('100%')
  }

  @Builder
  BlackWhiteSlider(label: string, index: number) {
    Row({ space: 8 }) {
      Text(label).fontSize(11).fontColor('#b9a9e0').width(52)
      Slider({ value: this.blackWhiteWeight(index), min: -200, max: 300, step: 1 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.adjust = this.adjustWith({ weights: this.blackWhiteWeightsWith(index, value) });
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitBlackWhite();
          }
        })
      Text(Math.round(this.blackWhiteWeight(index)).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
    }.width('100%')
  }

  @Builder
  TintColorSlider(label: string, index: number) {
    Row({ space: 8 }) {
      Text(label).fontSize(11).fontColor('#b9a9e0').width(52)
      Slider({ value: this.tintColorCell(index), min: 0, max: 1, step: 0.01 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.adjust = this.adjustWith({ tintColor: this.tintColorWith(index, value) });
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitBlackWhite();
          }
        })
      Text(this.tintColorCell(index).toFixed(2)).fontSize(11).fontColor('#b9a9e0').width(34)
    }.width('100%')
  }

  @Builder
  LookupButton(id: string, label: string) {
    Button(label)
      .fontSize(11)
      .height(30)
      .fontColor('#ffe9c4')
      .backgroundColor('#50401e')
      .borderRadius(8)
      .margin({ right: 6, bottom: 6 })
      .padding({ left: 10, right: 10 })
      .onClick(() => {
        this.applyLookup(id);
      })
  }

  private commitAdjustment(params: string): void {
    this.cancelToneEdit('levels');
    this.cancelToneEdit('curves');
    if (this.docId === 0 || this.selectedLayerId === 0) {
      return;
    }
    try {
      Engine.updateAdjustment(this.docId, this.selectedLayerId, params);
      this.afterEdit();
    } catch (err) {
      const message = this.messageOf(err as Object);
      // 选中层切走后调整滑块仍可拖动：引擎对该层返回 fail（零副作用），给出可操作的提示。
      if (message.indexOf('not an adjustment layer') >= 0) {
        this.status = '请先在图层列表选中调整图层';
      } else {
        this.status = message;
      }
    }
  }

  private async undo(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    this.stopActiveFilter(true);
    this.resetPanelHistories();
    this.cancelFilterPickCenter();
    try {
      const info = Engine.undo(this.docId);
      // 撤销换了文档内容：版本号变化即缓存失效（R8.2）。
      this.syncDocRevision();
      this.resetRenderCache();
      this.info = info;
      // 文档被替换：裁剪框坐标对应旧画布尺寸，必须丢弃且不恢复视图快照（R1.5）。
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(info.layers, 0);
      this.selectedLayerId = 0;
      this.adjust = emptyAdjustment();
      this.cancelToneEdit('levels');
      this.cancelToneEdit('curves');
      this.fxCancelSliderEdit();
      // 撤销后选中层已归零：清草稿与进行中的移动状态（R4.4）。
      this.editReset();
      this.maskReset();
      // 撤销后文档已变：变换草稿同样归零（C-XFORM-UI@1 §3.5）。
      this.trResetDraft();
      await this.refreshPreview();
      this.syncSelection();
      // 撤销可能改变画布尺寸（裁剪/画布尺寸调整）：回填宽高草稿，
      // 否则输入框仍显示撤销前的尺寸，用户直接点「应用」会把画布又改回去。
      this.syncCanvasDraft();
      // 视图辅助（V2）：参考线同样可撤销，撤销后重新回填。
      this.syncGuides();
      this.loadHistory();
      this.scheduleHistogram();
      if (this.infoOpen) {
        this.refreshMetadata();
      }
      this.status = '已撤销';
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private async redo(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    this.stopActiveFilter(true);
    this.resetPanelHistories();
    this.cancelFilterPickCenter();
    try {
      const info = Engine.redo(this.docId);
      // 重做换了文档内容：版本号变化即缓存失效（R8.2）。
      this.syncDocRevision();
      this.resetRenderCache();
      this.info = info;
      // 文档被替换：丢弃裁剪框且不恢复视图快照（R1.5）。
      if (this.cropMode) {
        this.cropDiscard();
      }
      this.layers = flattenLayers(info.layers, 0);
      this.selectedLayerId = 0;
      this.adjust = emptyAdjustment();
      this.cancelToneEdit('levels');
      this.cancelToneEdit('curves');
      this.fxCancelSliderEdit();
      // 重做后选中层已归零：清草稿与进行中的移动状态（R4.4）。
      this.editReset();
      this.maskReset();
      // 重做后文档已变：变换草稿同样归零（C-XFORM-UI@1 §3.5）。
      this.trResetDraft();
      await this.refreshPreview();
      this.syncSelection();
      // 重做同样可能改变画布尺寸，回填宽高草稿（理由见 undo）。
      this.syncCanvasDraft();
      // 视图辅助（V2）：重做后重新回填参考线。
      this.syncGuides();
      this.loadHistory();
      this.scheduleHistogram();
      if (this.infoOpen) {
        this.refreshMetadata();
      }
      this.status = '已重做';
    } catch (err) {
      this.status = this.messageOf(err as Object);
    }
  }

  private async exportImage(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    const docId = this.docId;
    const format = this.exportFormat;
    const quality = this.exportQuality;
    try {
      this.busy = true;
      const bytes = await Engine.exportImage(docId, format, quality, this.exportSideLimit());
      const options = new picker.DocumentSaveOptions();
      // CMP-EXPORT-NAME@1（对标 Compositor 1.6.6）：导出名沿用文档名而非固定时间戳，
      // 仅替换文件系统非法字符；空名回落 artsphoto。
      const base = (this.info?.name ?? '').replace(/[\\/:*?"<>|]/g, '_').trim() || 'artsphoto';
      options.newFileNames = [base + '.' + format];
      const uris = await new picker.DocumentViewPicker(getContext(this)).save(options);
      if (uris.length === 0) {
        return;
      }
      const file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      // 写盘失败也要关 fd，否则导出异常后文件描述符泄漏（异步导出引入后的真实错误路径）。
      try {
        fileIo.writeSync(file.fd, bytes);
      } finally {
        fileIo.closeSync(file);
      }
      this.status = '已导出 ' + format.toUpperCase();
      promptAction.showToast({ message: '导出成功' });
    } catch (err) {
      this.status = '导出失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: '导出失败：' + this.messageOf(err as Object) });
    } finally {
      this.busy = false;
    }
  }

  private formatLabel(format: string): string {
    return format.toUpperCase();
  }

  // D3 近场文件流转（经系统分享面板，含 Huawei Share 近场设备；不经公网、零权限）。
  // 导出当前文档到应用沙箱临时文件，再把文件 URI 交给系统分享面板；本应用不访问网络。
  private async nearFieldShare(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.docId === 0) {
      promptAction.showToast({ message: '请先打开一张图片' });
      return;
    }
    try {
      this.busy = true;
      const format = (this.exportFormat === 'psd' || this.exportFormat === 'psb') ? 'png' : this.exportFormat;
      const quality = this.exportQuality;
      const bytes = await Engine.exportImage(this.docId, format, quality, this.exportSideLimit());
      const ctx = getContext(this) as common.UIAbilityContext;
      const dir = ctx.filesDir + '/share';
      try {
        fileIo.mkdirSync(dir);
      } catch (_) {
        // 目录已存在：忽略。
      }
      // CMP-EXPORT-NAME@1：分享文件同样沿用文档名（沙箱临时文件重名无碍，保持可辨识）。
      const shareBase = (this.info?.name ?? '').replace(/[\\/:*?"<>|]/g, '_').trim() || 'artsphoto';
      const path = dir + '/' + shareBase + '-' + Date.now() + '.' + format;
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, bytes);
      } finally {
        fileIo.closeSync(file);
      }

      const utdType = format === 'png' ? utd.UniformDataType.PNG :
        (format === 'jpeg' || format === 'jpg') ? utd.UniformDataType.JPEG : utd.UniformDataType.FILE;
      const data = new systemShare.SharedData({ utd: utdType, uri: fileUri.getUriFromPath(path) });
      const controller = new systemShare.ShareController(data);
      controller.on('dismiss', () => {
        try {
          fileIo.unlinkSync(path);
        } catch (_) {
          // 已删除或不可删：忽略。
        }
      });
      const uiContext: UIContext = this.getUIContext();
      const abilityContext = uiContext.getHostContext() as common.UIAbilityContext;
      await controller.show(abilityContext, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      this.status = '已打开系统分享（近场传输由系统完成，不经公网）';
    } catch (err) {
      this.status = '近场分享失败：' + this.messageOf(err as Object);
      promptAction.showToast({ message: this.status });
    } finally {
      this.busy = false;
    }
  }

  private barEnabled(kind: string): boolean {
    if (kind === 'open') {
      return !this.busy && !this.documentClosed;
    }
    if (kind === 'undo') {
      return !this.busy && this.info?.canUndo === true;
    }
    if (kind === 'redo') {
      return !this.busy && this.info?.canRedo === true;
    }
    // C-COMPARE-UI@1：对比按钮只在快照就绪且未处于对比态时可用。
    if (kind === 'cmp') {
      return this.docId !== 0 && !this.busy && this.compareReady && !this.compareActive;
    }
    return this.docId !== 0 && !this.busy;
  }

  @Builder
  BarButton(label: string, kind: string, action: () => void) {
    Button(label)
      .fontSize(13)
      .fontColor(this.barEnabled(kind) ? COLOR_TEXT : '#4d5663')
      .backgroundColor('#22262e')
      .height(32)
      .constraintSize({ minWidth: 48 })
      .flexShrink(0)
      // 窄屏（<600vp）内边距 12→10，为顶栏 5 个按钮常显腾出空间。
      .padding({ left: this.screenWidth < WIDE_BREAKPOINT_VP ? 10 : 12, right: this.screenWidth < WIDE_BREAKPOINT_VP ? 10 : 12 })
      .borderRadius(8)
      .enabled(this.barEnabled(kind))
      .onClick(() => {
        action();
      })
  }

  /** 对比按钮（C-COMPARE-UI@1）：按住显示打开时的原图，松开恢复；视觉与 BarButton 一致，按住态高亮。 */
  @Builder
  CmpButton() {
    Button('对比')
      .fontSize(13)
      .fontColor(this.barEnabled('cmp') ? COLOR_TEXT : '#4d5663')
      .backgroundColor(this.compareActive ? '#2b6cf6' : '#22262e')
      .height(32)
      .constraintSize({ minWidth: 48 })
      .flexShrink(0)
      .padding({ left: this.screenWidth < WIDE_BREAKPOINT_VP ? 10 : 12, right: this.screenWidth < WIDE_BREAKPOINT_VP ? 10 : 12 })
      .borderRadius(8)
      .enabled(this.barEnabled('cmp'))
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.cmpEnter();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.cmpExit();
        }
      })
  }

  /** 导出格式芯片（FMT-EXPORT@1）：六种格式共用同一套视觉与点击链路。 */
  @Builder
  ExportChip(format: string) {
    Text(this.formatLabel(format))
      .fontSize(11)
      .fontColor(this.exportFormat === format ? '#0d1a14' : '#9fd8bb')
      .height(28)
      .padding({ left: 10, right: 10 })
      .backgroundColor(this.exportFormat === format ? COLOR_EXPORT_ACCENT : '#22352b')
      .borderRadius(7)
      .enabled(!this.busy)
      .onClick(() => {
        if (!this.busy) {
          this.exportFormat = format;
          if (format === 'psd' || format === 'psb') {
            this.exportMaxSide = 0;
          }
        }
      })
  }

  /** 导出尺寸芯片：0 = 原始，其余为长边像素；PSD/PSB 固定原尺寸。 */
  @Builder
  ExportSizeChip(label: string, side: number) {
    Text(label)
      .fontSize(10)
      .fontColor(this.exportSideLimit() === side ? '#0d1a14' : '#9fd8bb')
      .height(26)
      .padding({ left: 9, right: 9 })
      .backgroundColor(this.exportSideLimit() === side ? COLOR_EXPORT_ACCENT : '#22352b')
      .borderRadius(7)
      .enabled(!this.busy && this.exportFormat !== 'psd' && this.exportFormat !== 'psb')
      .opacity(this.exportFormat === 'psd' || this.exportFormat === 'psb' ? 0.45 : 1)
      .margin({ right: 6, top: 6 })
      .onClick(() => {
        if (!this.busy && this.exportFormat !== 'psd' && this.exportFormat !== 'psb') {
          this.exportMaxSide = side;
        }
      })
  }

  @Builder
  TopBar() {
    Row() {
      Column({ space: 2 }) {
        Text('ArtPhoto')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
          .onClick(() => {
            this.openLegal();
          })
        // 阔直板/手机竖屏（<600vp）顶栏空间不足：隐私副标题收短，保证 5 个按钮全部常显。
        Text(this.screenWidth < WIDE_BREAKPOINT_VP ? '零权限 · 纯本地' : '零权限 · 纯本地处理 · 不收集信息')
          .fontSize(10)
          .fontColor(COLOR_MUTED)
          .maxLines(1)
      }
      Text(this.info?.name ?? '图像编辑器')
        .fontSize(11)
        .fontColor(COLOR_MUTED)
        .margin({ left: 10 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      // 真机（360vp 宽）验证发现 5 个按钮总宽超出行宽，「近场分享」被推出屏外不可达；
      // 改为横向 Scroll 兜底：空间不足时可左右滑动触达全部按钮（R-BAR-SCROLL@1）。
      Scroll() {
        // 窄屏（<600vp）按钮间距 8→6，配合收窄的内边距让 5 个按钮全部常显。
        Row({ space: this.screenWidth < WIDE_BREAKPOINT_VP ? 6 : 8 }) {
          this.BarButton('打开', 'open', () => {
            this.openFile();
          })
          this.BarButton('撤销', 'undo', () => {
            this.undo();
          })
          this.BarButton('重做', 'redo', () => {
            this.redo();
          })
          this.CmpButton()
          this.BarButton('导出', 'export', () => {
            this.exportImage();
          })
          this.BarButton('近场分享', 'share', () => {
            this.nearFieldShare();
          })
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .edgeEffect(EdgeEffect.None)
      .scrollBar(BarState.Off)
      .constraintSize({ minWidth: 0 })
      .flexShrink(1)
    }
    .width('100%')
    .height(54)
    .padding({ left: 16, right: 16 })
    .backgroundColor(COLOR_BAR)
    .border({ width: { bottom: 1 }, color: '#232830' })
  }

  @Builder
  CanvasPane() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(COLOR_CANVAS)
      if (this.pixelMap !== undefined && this.displayWidth() > 0 && this.displayHeight() > 0) {
        Image(this.pixelMap as image.PixelMap)
          .objectFit(this.compareActive ? this.compareFit : ImageFit.Fill)
          .interpolation(ImageInterpolation.Medium)
          .width(this.displayWidth())
          .height(this.displayHeight())
          .position({ x: this.displayLeft(), y: this.displayTop() })
        // 抠图实时预览：与底图同尺寸同位置叠加，不拦截画布手势。
        if (this.cutoutMode && this.cutoutPreviewMap !== undefined) {
          Image(this.cutoutPreviewMap as image.PixelMap)
            .objectFit(ImageFit.Fill)
            .interpolation(ImageInterpolation.Medium)
            .width(this.displayWidth())
            .height(this.displayHeight())
            .position({ x: this.displayLeft(), y: this.displayTop() })
            .hitTestBehavior(HitTestMode.None)
        }
        // Warp / 图钉实时低分辨率预览：与底图同尺寸同位置叠加，不拦截画布手势。
        if (this.cropMode && (this.cropWarp || this.puppetMode) && this.warpPreviewMap !== undefined) {
          Image(this.warpPreviewMap as image.PixelMap)
            .objectFit(ImageFit.Fill)
            .interpolation(ImageInterpolation.Medium)
            .width(this.displayWidth())
            .height(this.displayHeight())
            .position({ x: this.displayLeft(), y: this.displayTop() })
            .hitTestBehavior(HitTestMode.None)
        }
      } else if (this.info === undefined) {
        Column({ space: 10 }) {
          Text('还没有打开图片')
            .fontSize(16)
            .fontColor(COLOR_MUTED)
          Text('支持 PNG · JPEG · WebP · TIFF · PSD / PSB · HEIC / HEIF')
            .fontSize(12)
            .fontColor('#5d6673')
          Button('打开图片')
            .fontSize(14)
            .height(38)
            .backgroundColor('#2b6cf6')
            .borderRadius(10)
            .onClick(() => {
              this.openFile();
            })
          Button('打开示例图')
            .fontSize(13)
            .height(34)
            .backgroundColor('#243040')
            .fontColor('#9fc4ff')
            .borderRadius(10)
            .onClick(() => {
              this.openSample();
            })
          Text('隐私政策 · 用户协议')
            .fontSize(11)
            .fontColor('#6f8aa6')
            .padding({ top: 2, bottom: 2 })
            .onClick(() => {
              this.openLegal();
            })
          // 新建空白文档（file.new）：宽高只写草稿，点击按钮才提交引擎。
          Row({ space: 8 }) {
            TextInput({ placeholder: '宽度', text: this.newDocW })
              .type(InputType.Number)
              .fontSize(13)
              .fontColor('#e6f0fa')
              .placeholderColor('#6f8aa6')
              .backgroundColor('#1b2430')
              .borderRadius(8)
              .height(34)
              .width(88)
              .enabled(!this.busy)
              .onChange((value: string) => {
                this.newDocW = value;
              })
            Text('×')
              .fontSize(13)
              .fontColor('#5d6673')
            TextInput({ placeholder: '高度', text: this.newDocH })
              .type(InputType.Number)
              .fontSize(13)
              .fontColor('#e6f0fa')
              .placeholderColor('#6f8aa6')
              .backgroundColor('#1b2430')
              .borderRadius(8)
              .height(34)
              .width(88)
              .enabled(!this.busy)
              .onChange((value: string) => {
                this.newDocH = value;
              })
            Button('新建文档')
              .fontSize(13)
              .height(34)
              .backgroundColor('#1f6f4a')
              .fontColor('#d7ffe9')
              .borderRadius(10)
              .enabled(!this.busy)
              .onClick(() => {
                this.newDocument();
              })
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
      Canvas(this.brushCtx)
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      // 裁剪框尺寸标签（C-CROPMODE-UI@1 §5）：ArkUI Text 而非 ctx.fillText，
      // 保证 uitest dumpLayout 可读到 "w × h"（T4 取证依赖）。
      if (this.cropMode) {
        Text(this.cropSizeLabel())
          .id('cropSizeTag')
          .fontSize(11)
          .fontColor('#ffffff')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor('rgba(0,0,0,0.65)')
          .borderRadius(5)
          .hitTestBehavior(HitTestMode.None)
          .position({ x: this.cropLabelX(), y: this.cropLabelY() })
      }
      // 变换实时标签（C-TRANSFORM-GESTURE@1 §5）：缩放 / 旋转 / 偏移，位置跟随框。
      // 内容用内联表达式直接引用 5 个 @State，保证拖拽时 ArkUI 依赖收集成立、逐帧刷新。
      if (this.trMode) {
        Text('缩放 ' + Math.round(this.trPreviewScaleX) + '%' +
          ' / 旋转 ' + Math.round(this.trPreviewAngle) + '°' +
          ' / 偏移 ' + Math.round(this.trPreviewDx) + ',' + Math.round(this.trPreviewDy))
          .id('trSizeTag')
          .fontSize(11)
          .fontColor('#ffffff')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor('rgba(0,0,0,0.65)')
          .borderRadius(5)
          .hitTestBehavior(HitTestMode.None)
          .position({ x: this.trLabelX(), y: this.trLabelY() })
      }
      Row({ space: 8 }) {
        Text('−')
          .fontSize(18)
          .fontColor(COLOR_TEXT)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .backgroundColor('#1c2026')
          .borderRadius(8)
          .onClick(() => {
            this.setZoom(this.zoom / 1.25, this.viewportW / 2, this.viewportH / 2);
          })
        Text(this.displayScale() > 0 ? Math.round(this.displayScale() * 100) + '%' : '100%')
          .fontSize(12)
          .fontColor(COLOR_TEXT)
          .width(54)
          .textAlign(TextAlign.Center)
        Text('+')
          .fontSize(18)
          .fontColor(COLOR_TEXT)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .backgroundColor('#1c2026')
          .borderRadius(8)
          .onClick(() => {
            this.setZoom(this.zoom * 1.25, this.viewportW / 2, this.viewportH / 2);
          })
        Text('适应')
          .fontSize(12)
          .fontColor(COLOR_TEXT)
          .height(32)
          .padding({ left: 10, right: 10 })
          .backgroundColor('#1c2026')
          .borderRadius(8)
          .onClick(() => {
            this.resetView();
            if (this.usingDetail) {
              this.refreshPreview();
            } else {
              this.scheduleDetail();
            }
          })
        Text('1:1')
          .fontSize(12)
          .fontColor(COLOR_TEXT)
          .height(32)
          .padding({ left: 10, right: 10 })
          .backgroundColor('#1c2026')
          .borderRadius(8)
          .onClick(() => {
            const fit = this.fitScale();
            if (fit > 0) {
              this.setZoom(1 / fit, this.viewportW / 2, this.viewportH / 2);
            }
          })
      }
      .padding(6)
      .backgroundColor('#161a20')
      .borderRadius(10)
      .position({ x: 12, y: 12 })
      .onClick(() => {
        // 工具条自身消费点击：避免空白区域（padding/间距）的点击穿透到下层画布，
        // 否则画笔工具下点「适应」「1:1」会额外落下一笔并让文档版本号 +1。
      })
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      this.onViewportChanged(Number(newValue.width), Number(newValue.height));
      this.redrawCanvas();
    })
    .onTouch((event: TouchEvent) => {
      // 悬浮缩放工具条覆盖的左上角区域：整段手势都不交给画布。
      // 仅给工具条加 onClick 不能阻断父容器 onTouch 分发，必须在画布 onTouch 入口拦掉。
      if (event.type === TouchType.Down) {
        const startTouch = event.touches.length > 0 ? event.touches[0] : undefined;
        this.gestureInToolbar = startTouch !== undefined &&
          startTouch.x <= ZOOM_BAR_RIGHT && startTouch.y <= ZOOM_BAR_BOTTOM;
      }
      if (this.gestureInToolbar) {
        if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.gestureInToolbar = false;
        }
        return;
      }
      // C-COMPARE-UI@1 §3：对比态画布手势全部忽略，防止编辑动作破坏「按住看原图」语义。
      if (this.compareActive) {
        return;
      }
      // CMP-193@2：滤镜中心十字定位：整段手势只用于放置中心，不落笔/不选区。
      if (this.filterPickCenter) {
        if (event.type === TouchType.Down && event.touches.length === 1) {
          const touch = event.touches[0];
          this.placeFilterCenter(touch.x, touch.y);
        } else if (event.type === TouchType.Cancel) {
          this.cancelFilterPickCenter();
        }
        return;
      }
      // 传统抠图种子点选择（M7）：处于抠图模式时，单点落下即设置种子点，不执行其他手势。
      if (this.cutoutMode && event.type === TouchType.Down) {
        const seedTouch = event.touches.length > 0 ? event.touches[0] : undefined;
        if (seedTouch !== undefined && event.touches.length === 1) {
          const docX = (seedTouch.x - this.displayLeft()) / this.displayScale();
          const docY = (seedTouch.y - this.displayTop()) / this.displayScale();
          this.setCutoutSeed(docX, docY);
        }
        return;
      }
      // 交互式裁剪手柄（C-CROPMODE-UI@1 §3.1）：最先于所有工具分支消费触摸。
      // 位置约束：必须在工具条区域守卫之后（保留 R5.3 的工具条拦截），
      // 必须在 tool==='pan' 与 move/select/shape/text/brush 分支之前（R5.1）。
      if (this.cafBrushMode) {
        const brushTouch = event.touches.length > 0 ? event.touches[0] : undefined;
        if (event.type === TouchType.Down) {
          if (brushTouch !== undefined && event.touches.length === 1) {
            this.cafBeginStroke(brushTouch.x, brushTouch.y);
          }
        } else if (event.type === TouchType.Move) {
          if (brushTouch !== undefined) {
            this.cafUpdateStroke(brushTouch.x, brushTouch.y);
          }
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.cafEndStroke();
        }
        return;
      }
      if (this.cropMode) {
        const cropTouch = event.touches.length > 0 ? event.touches[0] : undefined;
        if (this.puppetMode) {
          if (event.type === TouchType.Down) {
            if (cropTouch === undefined || event.touches.length > 1) {
              this.puppetEndDrag();
            } else {
              this.puppetBeginDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Move) {
            if (cropTouch !== undefined) {
              this.puppetUpdateDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.puppetEndDrag();
          }
          return;
        }
        if (this.cropWarp) {
          if (event.type === TouchType.Down) {
            if (cropTouch === undefined || event.touches.length > 1) {
              this.warpEndDrag();
            } else {
              this.warpBeginDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Move) {
            if (cropTouch !== undefined) {
              this.warpUpdateDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.warpEndDrag();
          }
          return;
        }
        if (this.cropPerspective) {
          if (event.type === TouchType.Down) {
            if (cropTouch === undefined || event.touches.length > 1) {
              this.perspEndDrag();
            } else {
              this.perspBeginDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Move) {
            if (cropTouch !== undefined) {
              this.perspUpdateDrag(cropTouch.x, cropTouch.y);
            }
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.perspEndDrag();
          }
          return;
        }
        if (event.type === TouchType.Down) {
          if (cropTouch === undefined || event.touches.length > 1) {
            // 裁剪模式不支持双指缩放/拖拽：多指落下即放弃本次拖拽（不改变视图）。
            this.cropDragFallbackEnd();
            return;
          }
          this.cropBeginDrag(cropTouch.x, cropTouch.y);
        } else if (event.type === TouchType.Move) {
          if (cropTouch !== undefined && this.cropDragging) {
            this.cropUpdateDrag(cropTouch.x, cropTouch.y);
          }
        } else if (event.type === TouchType.Up) {
          this.cropEndDrag();
        } else if (event.type === TouchType.Cancel) {
          this.cropDragFallbackEnd();
        }
        return;
      }
      // 画布变换手势（C-TRANSFORM-GESTURE@1 §3）：与裁剪同构，整段手势在变换模式内消费。
      if (this.trMode) {
        const trTouch = event.touches.length > 0 ? event.touches[0] : undefined;
        if (event.type === TouchType.Down) {
          if (trTouch === undefined || event.touches.length > 1) {
            // 变换模式不支持双指缩放/拖拽：多指落下即放弃本次拖拽（不改变预览）。
            this.trEndDrag();
            return;
          }
          this.trBeginDrag(trTouch.x, trTouch.y);
        } else if (event.type === TouchType.Move) {
          if (trTouch !== undefined && this.trDragging) {
            this.trUpdateDrag(trTouch.x, trTouch.y);
          }
        } else if (event.type === TouchType.Up) {
          this.trEndDrag();
        } else if (event.type === TouchType.Cancel) {
          this.trEndDrag();
        }
        return;
      }
      if (this.tool === 'pan') {
        return;
      }
      // 吸管：单指点击取色；多指交给 PinchGesture（缩放保持可用），整段手势在工具内消费。
      if (this.tool === 'picker') {
        if (event.touches.length > 1) {
          return;
        }
        if (event.type === TouchType.Down) {
          const touch = event.touches[0];
          this.pickColorAt(touch.x, touch.y);
        }
        return;
      }
      // 移动工具：多指落下即取消（交给 PinchGesture，缩放保持可用）；
      // Move 阶段只算位移，绝不调用 afterEdit / renderPixels / preview / scheduleDetail（R3.2 / R8.1）。
      if (this.tool === 'move') {
        if (event.touches.length > 1) {
          this.cancelMove();
          return;
        }
        if (event.type === TouchType.Down) {
          const touch = event.touches[0];
          this.beginMove(touch.x, touch.y);
        } else if (event.type === TouchType.Move) {
          if (this.movingLayer) {
            const touch = event.touches[0];
            this.updateMove(touch.x, touch.y);
          }
        } else if (event.type === TouchType.Up) {
          this.commitMove();
        } else if (event.type === TouchType.Cancel) {
          this.cancelMove();
        }
        return;
      }
      if (this.tool === 'select') {
        if (event.touches.length > 1) {
          this.cancelSelect();
          return;
        }
        if (event.type === TouchType.Down) {
          const touch = event.touches[0];
          this.beginSelect(touch.x, touch.y);
        } else if (event.type === TouchType.Move) {
          if (this.selecting) {
            const touch = event.touches[0];
            this.updateSelect(touch.x, touch.y);
          }
        } else if (event.type === TouchType.Up) {
          this.commitSelect();
        } else if (event.type === TouchType.Cancel) {
          this.cancelSelect();
        }
        return;
      }
      if (this.tool === 'shape') {
        if (event.touches.length > 1) {
          this.cancelShape();
          return;
        }
        if (event.type === TouchType.Down) {
          const touch = event.touches[0];
          this.beginShape(touch.x, touch.y);
        } else if (event.type === TouchType.Move) {
          if (this.shaping) {
            const touch = event.touches[0];
            this.updateShape(touch.x, touch.y);
          }
        } else if (event.type === TouchType.Up) {
          this.commitShape();
        } else if (event.type === TouchType.Cancel) {
          this.cancelShape();
        }
        return;
      }
      if (this.tool === 'text') {
        if (event.type === TouchType.Down) {
          this.textMultiTouch = event.touches.length > 1;
          if (event.touches.length > 0) {
            this.textTapX = event.touches[0].x;
            this.textTapY = event.touches[0].y;
          }
        } else if (event.type === TouchType.Up) {
          // 注意：Up 事件的 event.touches 在注入式触摸或多指残留时可能非空，
          // 不能据此判断是否落字（否则文字工具永远无法创建图层）。
          // 只要本次手势不是多点触摸，就用 Down 时记录的坐标提交一次。
          if (!this.textMultiTouch) {
            this.commitText(this.textTapX, this.textTapY);
          }
          this.textMultiTouch = false;
        } else if (event.type === TouchType.Cancel) {
          this.textMultiTouch = false;
        }
        return;
      }
      if (this.tool === 'pen') {
        if (event.touches.length > 1) {
          this.cancelStroke();
          return;
        }
        if (event.type === TouchType.Down) {
          const touch = event.touches[0];
          this.penDownX = touch.x;
          this.penDownY = touch.y;
          if (this.docId !== 0) {
            this.penAddKnot(this.docId, this.screenToDocX(touch.x), this.screenToDocY(touch.y), false);
            this.penPendingKnot = this.penPathKnots.length / 7 - 1;
          }
        } else if (event.type === TouchType.Move) {
          if (this.penDraggingCtrl) {
            // 拖拽控制柄：更新控制柄位置（第一帧会重置 drag 状态，C 端由 setCtrl 调用处理）
            const touch = event.touches[0];
            const knotIdx = this.penCtrlKnotIndex;
            if (knotIdx >= 0 && this.penPathKnots.length > knotIdx * 7) {
              this.penPathKnots[knotIdx * 7 + (this.penCtrlSide === 'in' ? 2 : 4)] = this.screenToDocX(touch.x);
              this.penPathKnots[knotIdx * 7 + (this.penCtrlSide === 'out' ? 3 : 5)] = this.screenToDocY(touch.y);
              this.penSetCtrlKnot(this.docId, knotIdx, this.penCtrlSide);
            }
          } else if (this.penPendingKnot >= 0) {
            // 首次移动超过阈值：把刚放的锚点转为控制柄拖拽（out 侧），符合「点击放锚点、按住拖出控制柄」。
            const touch = event.touches[0];
            const dx = touch.x - this.penDownX;
            const dy = touch.y - this.penDownY;
            if (dx * dx + dy * dy >= PEN_DRAG_THRESHOLD_SQ) {
              this.penDraggingCtrl = true;
              this.penCtrlKnotIndex = this.penPendingKnot;
              this.penCtrlSide = 'out';
              this.penPendingKnot = -1;
              this.penPathKnots[this.penCtrlKnotIndex * 7 + 4] = this.screenToDocX(touch.x);
              this.penPathKnots[this.penCtrlKnotIndex * 7 + 5] = this.screenToDocY(touch.y);
              this.penSetCtrlKnot(this.docId, this.penCtrlKnotIndex, 'out');
            }
          }
          // 未超阈值的移动：视为点击的抖动，不加点、不拖拽（等 Up 确认锚点）。
        } else if (event.type === TouchType.Up) {
          // R-PEN-MULTI@1：抬手不再自动提交/取消——钢笔为多次点击累积锚点的交互，
          // 提交走 PenCard 的「路径」按钮（penCommit），取消走「取消」按钮或切换工具。
          // 旧逻辑在每次 Up 都 commit 并把 penPathLayerId 归零，导致第二个锚点必报
          // 「layer 0 not found」（真机 1.2.0 验证发现）。
          this.penPendingKnot = -1;
        } else if (event.type === TouchType.Cancel) {
          this.penCancel();
        }

        return;
      }
      if (event.type === TouchType.Down) {

        if (event.touches.length > 1) {
          this.cancelStroke();
          return;
        }
        const touch = event.touches[0];
        this.beginStroke(touch.x, touch.y);
      } else if (event.type === TouchType.Move) {
        if (this.drawing && event.touches.length === 1) {
          const touch = event.touches[0];
          this.appendStroke(touch.x, touch.y);
        }
      } else if (event.type === TouchType.Up) {
        this.endStroke();
      } else if (event.type === TouchType.Cancel) {
        this.cancelStroke();
      }
    })
    .gesture(
      GestureGroup(GestureMode.Parallel,
        PanGesture({ fingers: 1, distance: 1 })
          .onActionStart((event: GestureEvent) => {
            if (this.trMode) { return; }
            if (this.cropMode) { return; }
            // 裁剪模式下 Pan 不写视图（R5.2）；首行守卫必须位于既有 tool 判定之前。
            if (this.tool !== 'pan' || this.pinchActive) {
              return;
            }
            this.panStartX = this.panX;
            this.panStartY = this.panY;
            this.gestureUpdates = 0;
            this.panTileMissScheduled = false;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.trMode) { return; }
            if (this.cropMode) { return; }
            // 裁剪模式下 Pan 不修改 panX/panY（R5.2）。
            if (this.tool !== 'pan' || this.pinchActive || this.info === undefined) {
              return;
            }
            // 手势进行中只移动视图与重绘叠加层，绝不逐帧触发引擎渲染（R7.3）；
            // 仅在首次越出 detail tile 时提前调度一次重渲染（PAN-PREFETCH@1），消除分块拖影。
            this.panX = this.panStartX + event.offsetX;
            this.panY = this.panStartY + event.offsetY;
            this.noteGestureUpdate('pan');
            this.prefetchDetailOnPan();
            this.redrawCanvas();
          })
          .onActionEnd(() => {
            if (this.trMode) { return; }
            if (this.cropMode) { this.cropDragFallbackEnd(); return; }
            // Up 丢失时的幂等兜底：复位裁剪拖拽态（R5.5）。
            if (this.tool !== 'pan') {
              return;
            }
            this.endGesture('pan');
            this.scheduleDetail();
            this.redrawCanvas();
          })
          .onActionCancel(() => {
            if (this.trMode) { return; }
            if (this.cropMode) { this.cropDragFallbackEnd(); return; }
            // Cancel 同样幂等复位裁剪拖拽态（R5.5）。
            if (this.tool !== 'pan') {
              return;
            }
            this.endGesture('pan');
            this.scheduleDetail();
            this.redrawCanvas();
          }),
        PinchGesture({ fingers: 2 })
          .onActionStart((event: GestureEvent) => {
            if (this.trMode) { return; }
            if (this.cropMode) { return; }
            // 首行最关键：阻止 cropMode 下 pinchActive=true 与 cancelStroke/cancelSelect/cancelShape 副作用（R5.2）。
            this.cancelStroke();
            this.cancelSelect();
            this.cancelShape();
            this.textMultiTouch = true;
            this.pinchActive = true;
            this.pinchStartZoom = this.zoom;
            this.pinchStartPanX = this.panX;
            this.pinchStartPanY = this.panY;
            this.pinchFocusX = event.pinchCenterX;
            this.pinchFocusY = event.pinchCenterY;
            this.gestureUpdates = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.trMode) { return; }
            if (this.cropMode) { return; }
            // 裁剪模式下双指不修改 zoom/panX/panY（R5.2）。
            if (this.info === undefined || this.viewportW <= 0 || this.viewportH <= 0) {
              return;
            }
            const next = Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, this.pinchStartZoom * event.scale));
            const ratio = next / this.pinchStartZoom;
            const centerX = this.viewportW / 2;
            const centerY = this.viewportH / 2;
            // 手势进行中只调整缩放/平移并重绘叠加层，绝不触发引擎渲染（R7.3）。
            this.panX = (event.pinchCenterX - centerX) - (this.pinchFocusX - centerX - this.pinchStartPanX) * ratio;
            this.panY = (event.pinchCenterY - centerY) - (this.pinchFocusY - centerY - this.pinchStartPanY) * ratio;
            this.zoom = next;
            this.noteGestureUpdate('pinch');
            this.redrawCanvas();
          })
          .onActionEnd(() => {
            if (this.trMode) { return; }
            if (this.cropMode) { this.cropDragFallbackEnd(); return; }
            // 裁剪模式退出路径：保持 pinchActive=false 并幂等复位裁剪拖拽态（R5.5）。
            this.pinchActive = false;
            this.endGesture('pinch');
            this.scheduleDetail();
            this.redrawCanvas();
          })
          .onActionCancel(() => {
            if (this.trMode) { return; }
            if (this.cropMode) { this.cropDragFallbackEnd(); return; }
            // 同上（R5.5）。
            this.pinchActive = false;
            this.endGesture('pinch');
            this.scheduleDetail();
            this.redrawCanvas();
          })
      )
    )
  }

  @Builder
  BlendChip(label: string, value: string) {
    Text(label)
      .fontSize(10)
      .fontColor(this.layerBlend === value ? '#0b1220' : '#9fc4ff')
      .height(24)
      .padding({ left: 9, right: 9 })
      .backgroundColor(this.layerBlend === value ? COLOR_LAYER_ACCENT : '#22303f')
      .borderRadius(6)
      .onClick(() => {
        this.setLayerBlendMode(value);
      })
  }

  // 剪贴蒙版开关 chip（C2 §1）：无参 Builder，选中态与文案全部读 this.*，不把 @State 作为形参传入。
  // 视觉与 BlendChip 同构（高 24 / 左右内边距 9 / 圆角 6）：启用 COLOR_LAYER_ACCENT 亮蓝底 + 深色字，
  // 未启用 #22303f 静默底 + #55606d 灰字。
  @Builder
  ClipChip() {
    Text(this.selectedLayerClipped() ? '● 剪贴' : '○ 剪贴')
      .fontSize(10)
      .fontColor(this.selectedLayerClipped() ? '#0b1220' : '#55606d')
      .height(24)
      .padding({ left: 9, right: 9 })
      .backgroundColor(this.selectedLayerClipped() ? COLOR_LAYER_ACCENT : '#22303f')
      .borderRadius(6)
      .onClick(() => {
        this.toggleLayerClipped();
      })
  }

  // ===== 图层二次编辑分组（文字 / 形状）=====
  // 约束（C-EDIT-UI@1 §C，本项目已验证的 ArkUI 坑）：
  // 1) EditCard / TextEditGroup / ShapeEditGroup / EditGroupDot 一律无参，内部直接读 this.*；
  // 2) EditColorDot(color, target) / EditFontChip(family) / EditPaletteRow(label, target) 只接收
  //    字面常量或 ForEach 项值，选中态与提交值全部由 this.* 提供，绝不把 @State 值作为形参传入。

  // 编辑卡片骨架：左侧彩色边条 + 标题（'文字编辑'/'形状编辑'）+ 图层号与位置；正文按 editKind 二选一。
  @Builder
  EditCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(16)
          .backgroundColor(this.editAccent())
          .borderRadius(2)
        Text(this.editTitle())
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.editTitleColor())
        Text('图层 #' + this.selectedLayerId + ' · 位置 ' + Math.round(this.editPosX) + ', ' +
          Math.round(this.editPosY))
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (this.editKind === 'Type') {
        this.TextEditGroup()
      } else {
        this.ShapeEditGroup()
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.editCardBg())
    .borderRadius(10)
    .border({ width: { left: 4 }, color: this.editAccent() })
    .margin({ top: 10 })
  }

  // 分组色点（6×6，区分参数组）：颜色跟随当前分组类型，与 FX 的圆点写法一致。
  @Builder
  EditGroupDot() {
    Column()
      .width(6)
      .height(6)
      .backgroundColor(this.editAccent())
      .borderRadius(3)
  }

  // 文字编辑分组（控件顺序固定：内容/应用 → 字号 → 字体 → 颜色）。
  @Builder
  TextEditGroup() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        this.EditGroupDot()
        TextInput({ placeholder: '文字内容', text: this.editText })
          .fontSize(11)
          .fontColor('#eaffc9')
          .height(30)
          .layoutWeight(1)
          .backgroundColor('#233313')
          .borderRadius(6)
          .onChange((value: string) => {
            // 只写草稿：内容必须点「应用」才提交（R1.2）。
            this.editText = value;
          })
        Button('应用')
          .fontSize(10)
          .height(28)
          .padding({ left: 10, right: 10 })
          .backgroundColor(COLOR_TYPE_ACCENT)
          .fontColor('#1b2a10')
          .borderRadius(6)
          .onClick(() => {
            this.commitEditText();
          })
      }
      .width('100%')
      .margin({ top: 8 })

      Row({ space: 6 }) {
        this.EditGroupDot()
        Text('字号')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .width(34)
        Slider({ value: this.editSize, min: 8, max: 400, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, mode: SliderChangeMode) => {
            // 拖动中只更新草稿；End/Click 才提交一次（R1.3）。
            this.editSize = value;
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.commitEditSize(value);
            }
          })
        Text(Math.round(this.editSize) + 'pt')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .width(38)
          .textAlign(TextAlign.End)
      }
      .width('100%')

      Row({ space: 6 }) {
        this.EditGroupDot()
        Text('字体')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .width(34)
        ForEach(this.editFontOptions(), (family: string) => {
          this.EditFontChip(family)
        }, (family: string) => 'edit-font-' + family)
      }
      .width('100%')

      this.EditPaletteRow('颜色', 'text')
    }
    .width('100%')
    .margin({ top: 8 })
  }

  // 形状编辑分组（控件顺序固定：填充 → 描边 → 线宽 → 位置只读提示）。
  @Builder
  ShapeEditGroup() {
    Column({ space: 6 }) {
      if (this.editFillEditable) {
        this.EditPaletteRow('填充', 'fill')
      } else {
        Text('渐变/图案填充暂不支持在此编辑')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .margin({ top: 8 })
      }

      if (this.editStrokeEditable) {
        this.EditPaletteRow('描边', 'stroke')
      } else {
        Text('该图层没有可编辑的描边')
          .fontSize(9)
          .fontColor(this.editMutedColor())
      }

      Row({ space: 6 }) {
        this.EditGroupDot()
        Text('线宽')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .width(34)
        Slider({ value: this.editStrokeWidth, min: 0, max: 50, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, mode: SliderChangeMode) => {
            this.editStrokeWidth = value;
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.commitEditStrokeWidth(value);
            }
          })
        Text(Math.round(this.editStrokeWidth) + 'px')
          .fontSize(9)
          .fontColor(this.editMutedColor())
          .width(38)
          .textAlign(TextAlign.End)
      }
      .width('100%')

      // 位置只读提示：拖动提交后由 applyEdit 回填刷新。
      Text('位置 ' + Math.round(this.editPosX) + ', ' + Math.round(this.editPosY))
        .fontSize(9)
        .fontColor(this.editMutedColor())
    }
    .width('100%')
    .margin({ top: 8 })
  }

  // 一行色盘：label 与 target 都是字面常量；选中态与提交值全部读 this.*（不传状态值）。
  @Builder
  EditPaletteRow(label: string, target: string) {
    Row({ space: 6 }) {
      this.EditGroupDot()
      Text(label)
        .fontSize(9)
        .fontColor(this.editMutedColor())
        .width(34)
      ForEach(BRUSH_COLORS, (color: string) => {
        this.EditColorDot(color, target)
      }, (color: string) => 'edit-' + target + '-' + color)
    }
    .width('100%')
    .enabled(this.editPaletteEnabled(target))
  }

  // 颜色圆点：color 是 ForEach 项常量、target 是字面常量（'text'|'fill'|'stroke'）。
  @Builder
  EditColorDot(color: string, target: string) {
    Column()
      .width(18)
      .height(18)
      .backgroundColor(color)
      .borderRadius(9)
      .border({ width: this.editDotSelected(target, color) ? 2 : 0, color: '#ffffff' })
      .onClick(() => {
        this.editPickColor(target, color);
      })
  }

  // 字体 chip：family 是 ForEach 项常量；选中态读 this.editFontFamily。
  @Builder
  EditFontChip(family: string) {
    Text(family)
      .fontSize(9)
      .fontColor(this.editFontFamily === family ? '#1b2a10' : '#c7f08c')
      .height(20)
      .padding({ left: 8, right: 8 })
      .backgroundColor(this.editFontFamily === family ? COLOR_TYPE_ACCENT : '#233313')
      .borderRadius(5)
      .onClick(() => {
        this.commitEditFont(family);
      })
  }

  // ===== 画布分组（C-CANVAS-UI@1）=====
  // 放置：LayersCard() 标题行之后、图层滚动列表之前；不新增顶层卡片，不改 Panel() 卡片顺序。
  // 刷新顺序（契约 §「成功后刷新顺序」）：成功且 changed 时
  // resetView → clearAllLayerThumbs → afterEdit → syncSelection → syncCanvasDraft → 状态栏；
  // changed=false 时不重置视图、不清缓存，只提示「无需调整」；失败时只写 status（R6.4）。

  // 宽高草稿回填：从 this.info 取当前文档尺寸（打开/切换文档、展开分组、画布操作成功后调用）。
  // 只写本地草稿，不提交、不调用引擎 —— 保证折叠行/宫格点击零引擎调用。
  private syncCanvasDraft(): void {
    const info = this.info;
    if (info === undefined) {
      this.canvasW = '';
      this.canvasH = '';
      return;
    }
    this.canvasW = info.width.toString();
    this.canvasH = info.height.toString();
  }

  // 宽/高草稿解析：仅接受 >= 1 的整数；空串、非数字、小数一律返回 0（按钮启用条件用它）。
  private canvasDimension(text: string): number {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      return 0;
    }
    const value = Number(trimmed);
    if (!Number.isFinite(value) || Math.floor(value) !== value || value < 1) {
      return 0;
    }
    return value;
  }

  // 「裁剪到选区」启用条件（契约 §控件表）：有选区 + 非忙 + 有文档。
  private canvasCropEnabled(): boolean {
    return this.docId !== 0 && !this.busy && this.selectionActive;
  }

  // 「应用」启用条件：宽高均可解析为 >= 1 的整数且非忙（有文档由外层分组保证）。
  private canvasApplyEnabled(): boolean {
    if (this.docId === 0 || this.busy) {
      return false;
    }
    return this.canvasDimension(this.canvasW) >= 1 && this.canvasDimension(this.canvasH) >= 1;
  }

  // 折叠行摘要：始终读 this.info，裁剪/撤销后无需手动同步即可显示真实尺寸。
  private canvasSizeLabel(): string {
    const info = this.info;
    if (info === undefined) {
      return '未打开';
    }
    return info.width + ' × ' + info.height;
  }

  // 9 宫格锚点标签：索引 = row * 3 + col（行 上/中/下，列 左/中/右）。
  private canvasAnchorLabel(): string {
    if (this.canvasAnchor === 0) {
      return '左上';
    } else if (this.canvasAnchor === 1) {
      return '上';
    } else if (this.canvasAnchor === 2) {
      return '右上';
    } else if (this.canvasAnchor === 3) {
      return '左';
    } else if (this.canvasAnchor === 5) {
      return '右';
    } else if (this.canvasAnchor === 6) {
      return '左下';
    } else if (this.canvasAnchor === 7) {
      return '下';
    } else if (this.canvasAnchor === 8) {
      return '右下';
    }
    // 4（默认）与越界值都显示中心，与 canvasAnchor 初值一致。
    return '中心';
  }

  // 9 宫格点击：只改本地状态，不触发引擎调用（契约 §控件表）。
  private canvasPickAnchor(index: number): void {
    if (index < 0 || index > 8) {
      return;
    }
    this.canvasAnchor = index;
  }

  // ===== 视图辅助（V2 网格 / 参考线）=====
  // 网格与参考线都由 redrawCanvas 的叠加层绘制，绘制路径零引擎调用（R4.4）。
  // 开关/间距只改 @State 后重绘；参考线增删清与原点复位是文档写操作（调 guidesSet），
  // 但不改变像素，因此成功后不走 afterEdit（它按 revision 调度渲染），只重绘叠加层并写状态栏（R5）。

  // 参考线回填：打开/新建文档与撤销/重做后调用；失败静默置空（叠加层不是主流程）。
  private syncGuides(): void {
    if (this.docId === 0) {
      this.guidesH = [];
      this.guidesV = [];
    } else {
      try {
        const guides: GuidesInfo = Engine.guidesGet(this.docId);
        this.guidesH = guides.horizontal.slice();
        this.guidesV = guides.vertical.slice();
      } catch (err) {
        this.guidesH = [];
        this.guidesV = [];
      }
    }
    // 文档切换后可能带着另一份参考线：先清掉上一帧叠加层，再按新状态重绘。
    this.clearBrushPreview();
    this.redrawCanvas();
  }

  private viewGuideCountLabel(): string {
    return '水平 ' + this.guidesH.length + ' · 竖直 ' + this.guidesV.length;
  }

  private viewSummaryLabel(): string {
    return (this.showGrid ? '网格 ' + this.gridSize : '网格关') + ' · ' + this.viewGuideCountLabel();
  }

  private viewToggleGrid(): void {
    this.showGrid = !this.showGrid;
    // 关闭时先清掉上一层残留的网格线，再由 redrawCanvas 按新状态重绘（可能只剩参考线）。
    if (!this.showGrid) {
      this.clearBrushPreview();
    }
    this.redrawCanvas();
  }

  private viewPickGridSize(size: number): void {
    if (size < 1) {
      return;
    }
    this.gridSize = size;
    this.redrawCanvas();
  }

  private viewToggleGuides(): void {
    this.showGuides = !this.showGuides;
    if (!this.showGuides) {
      this.clearBrushPreview();
    }
    this.redrawCanvas();
  }

  private viewToggleRulers(): void {
    this.showRulers = !this.showRulers;
    // 关闭时先清掉上一帧的尺带残留，再由 redrawCanvas 按新状态重绘其余叠加层。
    if (!this.showRulers) {
      this.clearBrushPreview();
    }
    this.redrawCanvas();
  }

  private prefsSummaryLabel(): string {
    const zoom = this.defaultZoom === 'oneToOne' ? '1:1' : '适应';
    return '标尺' + (this.showRulers ? '开' : '关') + ' · 网格 ' + this.gridSize + ' · ' + zoom;
  }


  private loadAppVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
    } catch (err) {
      // 读取失败保留默认版本号，不影响主流程。
    }
  }


  private openLegal(): void {
    router.pushUrl({ url: 'pages/LegalPage' }).catch(() => {
    });
  }

  // 首选项读取（R2）：先全部读进局部变量，四项都成功后才落到 @State，
  // 任何一步失败都保持默认值——首选项不是主流程，不能因读不到而崩或半更新。
  private loadPrefs(): void {
    try {
      this.migrateLegacyPrefs();
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      const storedRulers = store.getSync(PREF_KEY_RULERS, false) as boolean;
      const storedGridSize = store.getSync(PREF_KEY_GRID_SIZE, 64) as number;
      const storedGuides = store.getSync(PREF_KEY_GUIDES, true) as boolean;
      const zoomValue = store.getSync(PREF_KEY_DEFAULT_ZOOM, 'fit') as string;
      const storedZoom = zoomValue === 'oneToOne' ? 'oneToOne' : 'fit';
      // CMP-1.6.10：新建画布记住上次尺寸（离线 preferences，不引入权限/网络）。
      const storedNewW = store.getSync(PREF_KEY_NEW_DOC_W, 2400) as number;
      const storedNewH = store.getSync(PREF_KEY_NEW_DOC_H, 1500) as number;
      const rawHidden = store.getSync(PREF_KEY_HIDDEN_FILTERS, []) as string[];
      const storedHidden: string[] = Array.isArray(rawHidden) ? sanitizeHiddenFilterIds(rawHidden) : [];
      this.showRulers = storedRulers;
      this.gridSize = storedGridSize;
      this.showGuides = storedGuides;
      this.defaultZoom = storedZoom;
      this.hiddenFilterIds = storedHidden;
      if (storedNewW >= 1 && storedNewW <= 16384) {
        this.newDocW = Math.round(storedNewW).toString();
      }
      if (storedNewH >= 1 && storedNewH <= 16384) {
        this.newDocH = Math.round(storedNewH).toString();
      }
      this.ensureVisibleFilterSelection();
      const storedRecent = store.getSync(PREF_KEY_RECENT_FILES, []) as string[];
      AppStorage.setOrCreate<string[]>('recentFiles', storedRecent);
      this.redrawCanvas();
      this.fxLoadPresets();
      this.loadPalettes();
      this.cameraRawPresetsLoad();
    } catch (err) {
      // 读取失败：全部保持默认值，不改变任何 @State。
    }
  }

  // 品牌更名的一次性迁移：旧实例名 'artsphoto_prefs' 里的键整体搬到新实例名。
  // 新实例名一个键都没有（= 从未写过）且旧实例名有内容时才搬，避免覆盖用户新设置。
  private migrateLegacyPrefs(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      const keys: string[] = [PREF_KEY_RULERS, PREF_KEY_GRID_SIZE, PREF_KEY_GUIDES,
        PREF_KEY_DEFAULT_ZOOM, PREF_KEY_NEW_DOC_W, PREF_KEY_NEW_DOC_H,
        PREF_KEY_RECENT_FILES, PREF_KEY_FX_PRESETS, PREF_KEY_PALETTES, PREF_KEY_HIDDEN_FILTERS, PREF_KEY_FILTER_PRESETS];
      const touched: string[] = [];
      for (const key of keys) {
        if (store.hasSync(key)) {
          return;
        }
        touched.push(key);
      }
      const legacy = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME_LEGACY });
      let copied = 0;
      for (const key of touched) {
        if (!legacy.hasSync(key)) {
          continue;
        }
        const value = legacy.getSync(key, '') as Object;
        store.putSync(key, value);
        copied++;
      }
      if (copied > 0) {
        store.flush().catch(() => {});
      }
    } catch (err) {
      // 迁移失败：沿用默认值即可，不阻断启动。
    }
  }

  // 首选项写入（R2）：putSync + flush 异步落盘；失败静默，当前会话状态不受影响。
  private savePrefs(): void {
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_RULERS, this.showRulers);
      store.putSync(PREF_KEY_GRID_SIZE, this.gridSize);
      store.putSync(PREF_KEY_GUIDES, this.showGuides);
      store.putSync(PREF_KEY_DEFAULT_ZOOM, this.defaultZoom);
      store.flush().catch(() => {
        // 落盘失败：内存态已生效，下次启动回落到旧值即可。
      });
    } catch (err) {
      // 写入失败静默。
    }
  }

  /** CMP-1.6.10：新建成功后记住本次宽高，下次启动直接回填新建草稿。 */
  private persistNewDocSize(width: number, height: number): void {
    this.newDocW = width.toString();
    this.newDocH = height.toString();
    try {
      const store = preferences.getPreferencesSync(getContext(this), { name: PREFS_NAME });
      store.putSync(PREF_KEY_NEW_DOC_W, width);
      store.putSync(PREF_KEY_NEW_DOC_H, height);
      store.flush().catch(() => {});
    } catch (err) {
      // 落盘失败不影响当前会话。
    }
  }

  // 打开文档后的初始缩放（R2）：'oneToOne' 走与「1:1」按钮相同的 setZoom 路径，
  // 其余模式沿用调用方已执行的 resetView（适应）。视图尺寸未就绪（fit=0）时不做处理。
  private applyDefaultZoom(): void {
    if (this.defaultZoom !== 'oneToOne') {
      return;
    }
    const fit = this.fitScale();
    if (fit > 0) {
      this.setZoom(1 / fit, this.viewportW / 2, this.viewportH / 2);
    }
  }

  // 参考线全量提交：成功后以引擎返回值回填，再只重绘叠加层（不调 afterEdit）。
  private applyGuides(patch: GuidesPatch, done: string): void {
    if (this.docId === 0) {
      return;
    }
    try {
      const guides = Engine.guidesSet(this.docId, JSON.stringify(patch));
      this.guidesH = guides.horizontal.slice();
      this.guidesV = guides.vertical.slice();
      // 参考线可能被删减（含全部清除）：先清掉上一帧的叠加层，再按新状态重绘。
      this.clearBrushPreview();
      this.redrawCanvas();
      // 参考线是文档写操作（引擎侧已 checkpoint），但不走 afterEdit（不改像素）。
      // 必须单独刷新 info 与历史，否则顶栏「撤销」仍按旧的 canUndo=false 保持禁用，
      // 用户无法撤销任何参考线操作（运行时验证 G7 实测的缺陷）。
      this.refreshInfoOnly();
      this.loadHistory();
      this.status = done;
    } catch (err) {
      this.status = '参考线更新失败：' + this.messageOf(err as Object);
    }
  }

  // 新增参考线取当前视图中心对应的文档坐标（与拖拽工具同一套 screenToDoc 换算）。
  private addHorizontalGuide(): void {
    if (this.docId === 0 || this.busy) {
      return;
    }
    const y = Math.round(this.screenToDocY(this.viewportH / 2));
    const horizontal = this.guidesH.slice();
    horizontal.push(y);
    this.applyGuides({ horizontal: horizontal, vertical: this.guidesV.slice() }, '已添加水平参考线 · y=' + y);
  }

  private addVerticalGuide(): void {
    if (this.docId === 0 || this.busy) {
      return;
    }
    const x = Math.round(this.screenToDocX(this.viewportW / 2));
    const vertical = this.guidesV.slice();
    vertical.push(x);
    this.applyGuides({ horizontal: this.guidesH.slice(), vertical: vertical }, '已添加竖直参考线 · x=' + x);
  }

  private clearGuides(): void {
    if (this.docId === 0 || this.busy) {
      return;
    }
    this.applyGuides({ horizontal: [], vertical: [] }, '已清除参考线');
  }

  // 标尺原点复位：只重置 origin，不动参考线。
  private resetGuideOrigin(): void {
    if (this.docId === 0 || this.busy) {
      return;
    }
    this.applyGuides({ origin: [0, 0] }, '标尺原点已复位');
  }

  // 「裁剪到选区」：矩形选区取精确边界，椭圆/套索/魔棒取其覆盖面包围盒（均由 Engine.selectionInfo 给出）。
  private async canvasCropToSelection(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    // 1) 以引擎实时选区为准：无选区时只给原因，不调用引擎（R1.4）。
    let selection: SelectionInfo | undefined = undefined;
    try {
      selection = Engine.selectionInfo(this.docId);
    } catch (err) {
      this.status = this.messageOf(err as Object);
      return;
    }
    if (selection === undefined) {
      return;
    }
    const box = selection;
    if (!box.active || box.x1 <= box.x0 || box.y1 <= box.y0) {
      this.status = '请先用选区工具创建选区';
      return;
    }
    const before = this.info;
    this.busy = true;
    try {
      // 2) 调引擎：失败抛异常 → catch 只写 status（不 resetView、不清缓存、不改 docRevision）。
      const next = Engine.documentCrop(this.docId, box.x0, box.y0, box.x1, box.y1);
      // 3) changed 由 UI 比较宽高判定（Engine 只返回 DocumentInfo，不维护第二份真相）。
      const changed = before === undefined || next.width !== before.width || next.height !== before.height;
      if (changed) {
        // 4) 重置视图 + 显式清图层缩略图（缩略图缓存键只有 layerId，不随 revision 失效）。
        this.resetView();
        this.clearAllLayerThumbs();
      }
      // 5) 复用 afterEdit：比较 revision → 拉 info、清 detailKey/detailPixels、重排图层并调度 detail/preview。
      await this.afterEdit();
      // 6) 选区已被引擎裁剪/平移到新画布：同步选区叠加层（不清空，R1.5）。
      this.syncSelection();
      // 7) 回填草稿：afterEdit 已把 this.info 换成新尺寸，因此这里读到的就是新宽高。
      this.syncCanvasDraft();
      // 8) 状态栏。
      if (changed) {
        this.status = '已裁剪到选区 · ' + next.width + ' × ' + next.height;
      } else {
        this.status = '无需调整 · 尺寸未变化';
      }
    } catch (err) {
      this.status = '裁剪失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private toggleCafBrush(): void {
    if (!this.selectionActive || !this.canFilter()) {
      this.status = '采样笔刷：请先选中像素图层并创建选区';
      return;
    }
    this.cafBrushMode = !this.cafBrushMode;
    this.cafPainting = false;
    this.status = this.cafBrushMode ? '采样笔刷：在画布上涂抹可采样区域' : '已退出采样笔刷';
    if (!this.cafBrushMode) {
      this.clearBrushPreview();
      this.redrawCanvas();
    }
  }

  private clearCafStrokes(): void {
    this.cafStrokes = [];
    this.cafPainting = false;
    this.status = '已清除采样笔迹';
    this.clearBrushPreview();
    this.redrawCanvas();
  }

  private cafDocPoint(screenX: number, screenY: number): number[] {
    const scale: number = this.displayScale();
    return [
      (screenX - this.displayLeft()) / scale + this.regionX,
      (screenY - this.displayTop()) / scale + this.regionY
    ];
  }

  private cafBeginStroke(screenX: number, screenY: number): void {
    const stroke: CafStroke = {
      mode: this.cafBrushAdd ? 'add' : 'subtract',
      size: this.cafBrushSize,
      points: this.cafDocPoint(screenX, screenY)
    };
    const next: CafStroke[] = this.cafStrokes.slice();
    next.push(stroke);
    this.cafStrokes = next;
    this.cafPainting = true;
    this.redrawCanvas();
  }

  private cafUpdateStroke(screenX: number, screenY: number): void {
    if (!this.cafPainting || this.cafStrokes.length === 0) {
      return;
    }
    const last: CafStroke = this.cafStrokes[this.cafStrokes.length - 1];
    if (last.points.length >= 4000) {
      return;
    }
    const points: number[] = last.points.concat(this.cafDocPoint(screenX, screenY));
    const next: CafStroke[] = this.cafStrokes.slice();
    next[next.length - 1] = { mode: last.mode, size: last.size, points: points };
    this.cafStrokes = next;
    this.redrawCanvas();
  }

  private cafEndStroke(): void {
    this.cafPainting = false;
  }

  private drawCafOverlay(): void {
    const ctx = this.brushCtx;
    const scale: number = this.displayScale();
    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const stroke of this.cafStrokes) {
      if (stroke.points.length < 2) {
        continue;
      }
      ctx.strokeStyle = stroke.mode === 'add' ? 'rgba(80,200,150,0.55)' : 'rgba(255,100,100,0.55)';
      ctx.lineWidth = Math.max(2, stroke.size * scale);
      ctx.beginPath();
      for (let i = 0; i < stroke.points.length / 2; i++) {
        const sx: number = this.displayLeft() + (stroke.points[i * 2] - this.regionX) * scale;
        const sy: number = this.displayTop() + (stroke.points[i * 2 + 1] - this.regionY) * scale;
        if (i === 0) {
          ctx.moveTo(sx, sy);
        } else {
          ctx.lineTo(sx, sy);
        }
      }
      ctx.stroke();
    }
    ctx.restore();
  }

  /** 内容识别填充（对标 Compositor Content-Aware Fill）：用选区外像素填充当前像素图层。 */
  private async contentAwareFill(): Promise<void> {
    if (this.docId === 0 || this.busy || !this.selectionActive || !this.canFilter()) {
      this.status = '内容识别填充：请先选中像素图层并创建选区';
      return;
    }
    const layerId: number = this.selectedLayerId;
    this.busy = true;
    this.status = '正在内容识别填充…';
    try {
      const strokes: CafStroke[] = [];
      for (const stroke of this.cafStrokes) {
        strokes.push(stroke);
      }
      const params: string = JSON.stringify({ samplingStrokes: strokes });
      const outcome = await Engine.contentAwareFill(this.docId, layerId, params);
      this.clearLayerThumbCache(outcome.layerId);
      await this.afterEdit();
      this.loadLayerThumb(outcome.layerId);
      this.syncSelection();
      this.status = '已内容识别填充 · ' + outcome.filled + ' px';
    } catch (err) {
      this.status = '内容识别填充失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  // 「应用」画布尺寸：宽高 + 9 宫格锚点提交一次；成功后刷新顺序与裁剪完全一致。
  // 画布旋转/翻转（Image Rotation）：像素层完整支持；含文字/形状/智能对象时引擎明确拒绝。
  // 与裁剪互斥：进入前先丢弃裁剪框，避免旧框坐标对应旧画布尺寸。
  private async turnDocument(turn: number): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    try {
      this.busy = true;
      if (this.cropMode) {
        this.cropDiscard();
      }
      Engine.documentTurn(this.docId, turn);
      await this.afterEdit();
      this.syncSelection();
      this.syncCanvasDraft();
      this.status = turn === 0 ? '已水平翻转'
        : (turn === 1 ? '已垂直翻转'
        : (turn === 2 ? '已旋转 180°'
        : (turn === 3 ? '已顺时针旋转 90°' : '已逆时针旋转 90°')));
    } catch (err) {
      this.status = '旋转/翻转失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async canvasResizeApply(): Promise<void> {
    if (this.docId === 0 || this.busy) {
      return;
    }
    const width = this.canvasDimension(this.canvasW);
    const height = this.canvasDimension(this.canvasH);
    if (width < 1 || height < 1) {
      // 非法输入：不调用引擎（零副作用），只给原因（R6.1）。
      this.status = '请输入大于 0 的整数宽高';
      return;
    }
    const anchor = this.canvasAnchor;
    const before = this.info;
    this.busy = true;
    try {
      const next = Engine.documentResizeCanvas(this.docId, width, height, anchor);
      const changed = before === undefined || next.width !== before.width || next.height !== before.height;
      if (changed) {
        this.resetView();
        this.clearAllLayerThumbs();
      }
      await this.afterEdit();
      this.syncSelection();
      this.syncCanvasDraft();
      if (changed) {
        this.status = '画布已调整为 ' + next.width + ' × ' + next.height;
      } else {
        this.status = '无需调整 · 尺寸未变化';
      }
    } catch (err) {
      this.status = '画布调整失败：' + this.messageOf(err as Object);
    } finally {
      this.busy = false;
    }
  }

  // 9 宫格单元格：index 由字面常量传入（0..8），选中态读 this.canvasAnchor（不把状态作为形参传）。
  @Builder
  CanvasAnchorCell(index: number) {
    Text(this.canvasAnchor === index ? '●' : '○')
      .fontSize(12)
      .fontColor(this.canvasAnchor === index ? '#0b1220' : FX_TEXT_MUTED)
      .width(26)
      .height(24)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.canvasAnchor === index ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
      .borderRadius(5)
      // 启用条件（契约 §控件表）：有文档才可选锚点。
      .enabled(this.docId !== 0)
      .onClick(() => {
        this.canvasPickAnchor(index);
      })
  }

  // 历史记录面板（只读）：标题行 + 展开后的标签列表。
  // 撤销栈在上（最近一步高亮），重做栈在下；不提供点击跳转，避免多次 undo 触发多轮渲染。
  @Builder
  HistoryGroup() {
    Column() {
      Row({ space: 6 }) {
        Text(this.historyOpen ? '▾ 历史' : '▸ 历史')
          .fontSize(11)
          .fontColor(FX_TEXT)
        Text((this.historyUndo.length + this.historyRedo.length) + ' 步')
          .fontSize(10)
          .fontColor(FX_TEXT_MUTED)
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .height(24)
      .onClick(() => {
        // 展开前拉取一次：覆盖打开/新建文档等未走 afterEdit 的路径。
        if (!this.historyOpen) {
          this.loadHistory();
        }
        this.historyOpen = !this.historyOpen;
      })

      if (this.historyOpen) {
        Column({ space: 2 }) {
          if (this.historyUndo.length === 0 && this.historyRedo.length === 0) {
            Text('暂无操作记录')
              .fontSize(10)
              .fontColor(FX_TEXT_MUTED)
          }
          ForEach(this.historyUndo.slice(0, 12), (label: string, index: number) => {
            Row({ space: 6 }) {
              Text('●')
                .fontSize(8)
                .fontColor(index === 0 ? COLOR_LAYER_ACCENT : FX_TEXT_MUTED)
              Text(label)
                .fontSize(10)
                .fontColor(index === 0 ? FX_TEXT : FX_TEXT_MUTED)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .height(18)
            .enabled(!this.busy)
            .onClick(() => {
              this.jumpHistory('undo', index);
            })
          }, (label: string, index: number) => 'h-' + index + '-' + label)
          ForEach(this.historyRedo, (label: string, index: number) => {
            Row({ space: 6 }) {
              Text('○')
                .fontSize(8)
                .fontColor(FX_TEXT_MUTED)
              Text(label)
                .fontSize(10)
                .fontColor(FX_TEXT_MUTED)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .height(18)
            .enabled(!this.busy)
            .onClick(() => {
              this.jumpHistory('redo', index);
            })
          }, (label: string, index: number) => 'r-' + index + '-' + label)
        }
        .width('100%')
        .padding({ top: 4 })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .backgroundColor(FX_GROUP_BG)
    .borderRadius(8)
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: 6 })
  }

  // 画布分组：标题行（▸/▾ 画布 + 当前尺寸摘要）+ 展开后的裁剪/尺寸控件。
  // 视觉与「图层蒙版」「FX 图层样式」同构：卡底 FX_CARD_BG、组底 FX_GROUP_BG、左边条 4。
  @Builder
  CanvasGroup() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor(COLOR_LAYER_ACCENT)
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.canvasOpen ? '▾ 画布' : '▸ 画布')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(FX_TEXT)
          Text(this.canvasSizeLabel())
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .onClick(() => {
          // 只改本地状态：不调用引擎、不 bump revision。
          this.canvasOpen = !this.canvasOpen;
          if (this.canvasOpen) {
            // 展开时按当前文档尺寸预填草稿（只读 this.info）。
            this.syncCanvasDraft();
          }
        })
      }
      .width('100%')

      if (this.canvasOpen) {
        Column({ space: 6 }) {
          // 裁剪到选区行：无选区时按钮禁用并逐字显示原因（R1.4，不存在点击无反馈的控件）。
          Row({ space: 8 }) {
            Button('裁剪到选区')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor(this.canvasCropEnabled() ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor(this.canvasCropEnabled() ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.canvasCropEnabled())
              .onClick(() => {
                this.canvasCropToSelection();
              })
            Text(this.canvasCropEnabled() ? '裁剪为选区包围盒' : '请先用选区工具创建选区')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 交互式裁剪手柄入口（C-CROPMODE-UI@1 §6）：裁剪模式是画布态，不新增卡片、不新增 Builder。
          Row({ space: 8 }) {
            Button(this.cropMode && !this.cropPerspective ? '裁剪中…' : '裁剪手柄')
              .id('cropEnterBtn')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor((this.cropEnabled() && !this.cropMode) ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor((this.cropEnabled() && !this.cropMode) ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.cropEnabled() && !this.cropMode)
              .onClick(() => {
                this.cropEnter();
              })
            Button('透视裁剪')
              .id('cropPerspectiveBtn')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor((this.cropEnabled() && !this.cropMode) ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor((this.cropEnabled() && !this.cropMode) ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.cropEnabled() && !this.cropMode)
              .onClick(() => {
                this.perspEnter();
              })
            Button('网格变形')
              .id('cropWarpBtn')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor((this.cropEnabled() && !this.cropMode && this.canFilter()) ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor((this.cropEnabled() && !this.cropMode && this.canFilter()) ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.cropEnabled() && !this.cropMode && this.canFilter())
              .onClick(() => {
                this.warpEnter();
              })
            Button('图钉变形')
              .id('cropPuppetBtn')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor((this.cropEnabled() && !this.cropMode && this.canFilter()) ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor((this.cropEnabled() && !this.cropMode && this.canFilter()) ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.cropEnabled() && !this.cropMode && this.canFilter())
              .onClick(() => {
                this.puppetEnter();
              })
            if (this.cropMode) {
              Button('应用')
                .id('cropApplyBtn')
                .fontSize(10)
                .height(28)
                .padding({ left: 12, right: 12 })
                .backgroundColor(COLOR_LAYER_ACCENT)
                .fontColor('#0b1220')
                .borderRadius(6)
                .enabled(!this.busy)
                .onClick(() => {
                  this.cropApply();
                })
              Button('取消')
                .id('cropCancelBtn')
                .fontSize(10)
                .height(28)
                .padding({ left: 12, right: 12 })
                .backgroundColor(FX_GROUP_BG)
                .fontColor(FX_TEXT)
                .borderRadius(6)
                .onClick(() => {
                  this.cropCancel();
                })
            }
            Text(this.puppetMode ? ('图钉变形 · ' + this.puppetPins.length + ' 个图钉')
              : (this.cropWarp ? '网格变形：拖 16 个锚点'
                : (this.cropPerspective ? this.perspSizeLabel()
                  : (this.cropMode ? this.cropSizeLabel()
                    : (this.cropEnabled() ? '拖出裁剪框 / 透视 / 变形' : (this.docId === 0 ? '请先打开图片' : '正在处理'))))))
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 扩展背景（对标 Compositor 1.9.4 快速背景扩展）。
          Row({ space: 6 }) {
            Text('扩展背景').fontSize(9).fontColor(FX_TEXT_MUTED).width(48)
            Slider({ value: this.extBgMargin, min: 8, max: 256, step: 8 })
              .layoutWeight(1)
              .onChange((value: number, mode: SliderChangeMode) => {
                this.extBgMargin = Math.round(value);
              })
            Text(this.extBgMargin + ' px').fontSize(9).fontColor(FX_TEXT_MUTED).width(44)
          }
          .width('100%')
          .margin({ top: 6 })

          Row({ space: 4 }) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(EXT_BG_SIDES, (option: ExtendBgOption) => {
                Text(option.label)
                  .fontSize(9)
                  .fontColor(this.extBgSides === option.value ? '#0b1220' : FX_TEXT)
                  .height(22)
                  .padding({ left: 6, right: 6 })
                  .backgroundColor(this.extBgSides === option.value ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
                  .borderRadius(5)
                  .onClick(() => {
                    this.extBgSides = option.value;
                  })
              }, (option: ExtendBgOption) => option.value)
            }
            .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 4 }) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(EXT_BG_MODES, (option: ExtendBgOption) => {
                Text(option.label)
                  .fontSize(9)
                  .fontColor(this.extBgMode === option.value ? '#0b1220' : FX_TEXT)
                  .height(22)
                  .padding({ left: 6, right: 6 })
                  .backgroundColor(this.extBgMode === option.value ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
                  .borderRadius(5)
                  .onClick(() => {
                    this.extBgMode = option.value;
                  })
              }, (option: ExtendBgOption) => option.value)
            }
            .layoutWeight(1)
            Button('扩展背景')
              .id('extendBackgroundBtn')
              .fontSize(10)
              .height(26)
              .padding({ left: 10, right: 10 })
              .backgroundColor(this.docId !== 0 && !this.busy ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor(this.docId !== 0 && !this.busy ? '#0b1220' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.extendBackground();
              })
          }
          .width('100%')
          .margin({ bottom: 6 })

          // Warp 预设样式与弯曲强度（对标 Compositor 1.9.4/5）。
          if (this.cropWarp) {
            Column({ space: 6 }) {
              Text('变形样式').fontSize(9).fontColor(FX_TEXT_MUTED)
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(WARP_STYLE_OPTIONS, (option: WarpStyleOption) => {
                  Text(option.label)
                    .fontSize(9)
                    .fontColor(this.warpStyle === option.value ? '#0b1220' : FX_TEXT)
                    .height(24)
                    .padding({ left: 7, right: 7 })
                    .backgroundColor(this.warpStyle === option.value ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
                    .borderRadius(5)
                    .onClick(() => {
                      this.warpStyle = option.value;
                      if (option.value !== 'custom') {
                        this.scheduleWarpPreview();
                      } else {
                        this.clearWarpPreview();
                      }
                    })
                }, (option: WarpStyleOption) => option.value)
              }
              .width('100%')
              Row({ space: 8 }) {
                Text('弯曲').fontSize(9).fontColor(FX_TEXT_MUTED).width(30)
                Slider({ value: this.warpBend, min: -100, max: 100, step: 1 })
                  .layoutWeight(1)
                  .onChange((value: number) => {
                    this.warpBend = value;
                    if (this.warpStyle !== 'custom') {
                      this.scheduleWarpPreview();
                    }
                  })
                Text(Math.round(this.warpBend).toString()).fontSize(9).fontColor(FX_TEXT_MUTED).width(30)
              }
              .width('100%')
            }
            .width('100%')
            .margin({ top: 6 })
          }

          // 宽高比锁定（对标 GIMP / ImageToolbox）：选择后拖拽保持比例。
          if (this.cropMode) {
            Row({ space: 6 }) {
              ForEach(CROP_ASPECT_LABELS, (label: string, index: number) => {
                Text(label)
                  .fontSize(9)
                  .fontColor(this.cropAspect === CROP_ASPECT_VALUES[index] ? '#0b1220' : FX_TEXT)
                  .height(24)
                  .padding({ left: 8, right: 8 })
                  .backgroundColor(this.cropAspect === CROP_ASPECT_VALUES[index] ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
                  .borderRadius(6)
                  .onClick(() => {
                    this.setCropAspect(CROP_ASPECT_VALUES[index]);
                  })
              }, (label: string) => label)
            }
            .width('100%')
          }

          // 画布旋转/翻转（Image Rotation）：像素层完整支持；含文字/形状/智能对象时引擎明确拒绝。
          Row({ space: 6 }) {
            Button('水平翻转')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.turnDocument(0);
              })
            Button('垂直翻转')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.turnDocument(1);
              })
          }
          .width('100%')
          Row({ space: 6 }) {
            Button('逆时针 90°')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.turnDocument(4);
              })
            Button('顺时针 90°')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.turnDocument(3);
              })
            Button('180°')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.turnDocument(2);
              })
          }
          .width('100%')

          // 宽 / 高：onChange 只写草稿，绝不提交引擎（提交只在「应用」）。
          Row({ space: 6 }) {
            Text('宽')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(16)
            TextInput({ placeholder: '宽度', text: this.canvasW })
              .type(InputType.Number)
              .fontSize(11)
              .fontColor('#e6f0fa')
              .placeholderColor('#6f8aa6')
              .backgroundColor(FX_GROUP_BG)
              .borderRadius(6)
              .height(30)
              .layoutWeight(1)
              .enabled(this.docId !== 0)
              .onChange((value: string) => {
                this.canvasW = value;
              })
            Text('高')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(16)
            TextInput({ placeholder: '高度', text: this.canvasH })
              .type(InputType.Number)
              .fontSize(11)
              .fontColor('#e6f0fa')
              .placeholderColor('#6f8aa6')
              .backgroundColor(FX_GROUP_BG)
              .borderRadius(6)
              .height(30)
              .layoutWeight(1)
              .enabled(this.docId !== 0)
              .onChange((value: string) => {
                this.canvasH = value;
              })
          }
          .width('100%')

          // 锚点 9 宫格 + 应用：静态 9 个按钮（不用 ForEach，避免 key 缺状态导致选中态不刷新）。
          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Row({ space: 4 }) {
                this.CanvasAnchorCell(0)
                this.CanvasAnchorCell(1)
                this.CanvasAnchorCell(2)
              }

              Row({ space: 4 }) {
                this.CanvasAnchorCell(3)
                this.CanvasAnchorCell(4)
                this.CanvasAnchorCell(5)
              }

              Row({ space: 4 }) {
                this.CanvasAnchorCell(6)
                this.CanvasAnchorCell(7)
                this.CanvasAnchorCell(8)
              }
            }

            Column({ space: 4 }) {
              Button('应用')
                .fontSize(10)
                .height(28)
                .width('100%')
                .padding({ left: 10, right: 10 })
                .backgroundColor(this.canvasApplyEnabled() ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
                .fontColor(this.canvasApplyEnabled() ? '#0b1220' : FX_DISABLED)
                .borderRadius(6)
                .enabled(this.canvasApplyEnabled())
                .onClick(() => {
                  this.canvasResizeApply();
                })
              Text('锚点：' + this.canvasAnchorLabel())
                .fontSize(9)
                .fontColor(FX_TEXT_MUTED)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
        .margin({ top: 8 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(FX_CARD_BG)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
    .margin({ top: 10 })
  }

  // 视图辅助分组（V2）：网格开关/间距、参考线开关与增删清、标尺原点复位。
  // 与「画布」分组同构（卡底 FX_CARD_BG、左边条 4、组底 FX_GROUP_BG），无参 Builder：
  // 标题、摘要与选中态一律直接读 this.*，不把 @State 作为形参传入（避免重组不刷新）。
  @Builder
  ViewGroup() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor(COLOR_LAYER_ACCENT)
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.viewOpen ? '▾ 视图' : '▸ 视图')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(FX_TEXT)
          Text(this.viewSummaryLabel())
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .onClick(() => {
          // 只改本地状态：不调用引擎、不 bump revision。
          this.viewOpen = !this.viewOpen;
        })
      }
      .width('100%')

      if (this.viewOpen) {
        Column({ space: 6 }) {
          // 网格开关 + 间距单选：两者都只改本地状态后重绘叠加层（零引擎调用）。
          Row({ space: 6 }) {
            Text(this.showGrid ? '● 网格' : '○ 网格')
              .fontSize(10)
              .fontColor(this.showGrid ? '#0b1220' : '#9fc4ff')
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.showGrid ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewToggleGrid();
              })
            Text('间距')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
            Text('32')
              .fontSize(10)
              .fontColor(this.gridSize === 32 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 32 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(32);
              })
            Text('64')
              .fontSize(10)
              .fontColor(this.gridSize === 64 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 64 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(64);
              })
            Text('128')
              .fontSize(10)
              .fontColor(this.gridSize === 128 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 128 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(128);
              })
          }
          .width('100%')

          // 参考线开关 + 条数摘要：开关同样只重绘叠加层。
          Row({ space: 6 }) {
            Text(this.showGuides ? '● 参考线' : '○ 参考线')
              .fontSize(10)
              .fontColor(this.showGuides ? '#0b1220' : '#9fc4ff')
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.showGuides ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewToggleGuides();
              })
            Text(this.viewGuideCountLabel())
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 标尺开关：只改本地状态并重绘叠加层，零引擎调用、零 afterEdit。
          Row({ space: 6 }) {
            Text(this.showRulers ? '● 标尺' : '○ 标尺')
              .fontSize(10)
              .fontColor(this.showRulers ? '#0b1220' : '#9fc4ff')
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.showRulers ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewToggleRulers();
              })
            Text('上 / 左刻度条 · 文档像素')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 增删清与原点复位是文档写操作：成功后只重绘叠加层，不调 afterEdit。
          Row({ space: 6 }) {
            Button('添加水平线')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.addHorizontalGuide();
              })
            Button('添加竖线')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.addVerticalGuide();
              })
          }
          .width('100%')
          Row({ space: 6 }) {
            Button('清除参考线')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.clearGuides();
              })
            Button('原点复位')
              .fontSize(10)
              .height(28)
              .backgroundColor(FX_GROUP_BG)
              .fontColor(FX_TEXT)
              .borderRadius(6)
              .layoutWeight(1)
              .enabled(this.docId !== 0 && !this.busy)
              .onClick(() => {
                this.resetGuideOrigin();
              })
          }
          .width('100%')
        }
        .width('100%')
        .margin({ top: 8 })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(FX_CARD_BG)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
    .margin({ top: 10 })
  }

  // 首选项分组（R2）：与「视图」分组同构的折叠卡片，插在视图分组之后、历史之前。
  // 标尺/网格间距/参考线三项切换后立即重绘叠加层并落盘；「打开时缩放」只落盘、不改当前视图。
  @Builder
  PreferencesGroup() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor(COLOR_LAYER_ACCENT)
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.prefsOpen ? '▾ 首选项' : '▸ 首选项')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(FX_TEXT)
          Text(this.prefsSummaryLabel())
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .onClick(() => {
          // 只改本地折叠态：不调用引擎、不 bump revision。
          this.prefsOpen = !this.prefsOpen;
        })
      }
      .width('100%')

      if (this.prefsOpen) {
        Column({ space: 6 }) {
          // 标尺显示：复用视图分组的同一开关路径（内部已 redrawCanvas），再落盘。
          Row({ space: 6 }) {
            Text(this.showRulers ? '● 标尺' : '○ 标尺')
              .fontSize(10)
              .fontColor(this.showRulers ? '#0b1220' : '#9fc4ff')
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.showRulers ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewToggleRulers();
                this.savePrefs();
              })
            Text('启动时恢复标尺')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 网格默认间距：三档单选，改动立即重绘叠加层并落盘。
          Row({ space: 6 }) {
            Text('网格间距')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
            Text('32')
              .fontSize(10)
              .fontColor(this.gridSize === 32 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 32 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(32);
                this.savePrefs();
              })
            Text('64')
              .fontSize(10)
              .fontColor(this.gridSize === 64 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 64 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(64);
                this.savePrefs();
              })
            Text('128')
              .fontSize(10)
              .fontColor(this.gridSize === 128 ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.gridSize === 128 ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewPickGridSize(128);
                this.savePrefs();
              })
          }
          .width('100%')

          // 参考线默认显示：同标尺，先走现有开关路径再落盘。
          Row({ space: 6 }) {
            Text(this.showGuides ? '● 参考线' : '○ 参考线')
              .fontSize(10)
              .fontColor(this.showGuides ? '#0b1220' : '#9fc4ff')
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.showGuides ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.viewToggleGuides();
                this.savePrefs();
              })
            Text('启动时恢复参考线')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          // 打开文档时的初始缩放：只改首选项，当前视图保持不变。
          Row({ space: 6 }) {
            Text('打开时缩放')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
            Text('适应')
              .fontSize(10)
              .fontColor(this.defaultZoom === 'fit' ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.defaultZoom === 'fit' ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.defaultZoom = 'fit';
                this.savePrefs();
              })
            Text('1:1')
              .fontSize(10)
              .fontColor(this.defaultZoom === 'oneToOne' ? '#0b1220' : FX_TEXT_MUTED)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(this.defaultZoom === 'oneToOne' ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .borderRadius(6)
              .onClick(() => {
                this.defaultZoom = 'oneToOne';
                this.savePrefs();
              })
          }
          .width('100%')

          Text('首选项会在下次启动时保持')
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .width('100%')
        }
        .width('100%')
        .margin({ top: 8 })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(FX_CARD_BG)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
    .margin({ top: 10 })
  }

  @Builder
  LayersCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_LAYER_ACCENT)
          .borderRadius(2)
        Text('图层')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#dcecff')
        Text(this.layers.length + ' 个图层')
          .fontSize(10)
          .fontColor('#6f8aa6')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      // 画布分组（C-CANVAS-UI@1 §A）：插在图层卡片标题行之后、图层滚动列表之前；
      // 不新增顶层卡片，不改变 Panel() 的 8 个卡片调用顺序。
      this.CanvasGroup()
      // 视图辅助分组（V2）：紧随「画布」分组，同属图层卡片内的折叠区块。
      this.ViewGroup()
      // 首选项分组（R2）：紧随「视图」分组，同属图层卡片内的折叠区块。
      this.PreferencesGroup()
      // 历史记录：紧随画布分组，同属图层卡片内的折叠区块。
      this.HistoryGroup()

      Scroll() {
        Column({ space: 4 }) {
          ForEach(this.layers, (layer: LayerInfo) => {
            Row({ space: 8 }) {
              // 多选勾选标记（S1 §3）：位于行最左侧（折叠符号之前），仅多选模式出现。
              // 不绑定 onClick：整行点击统一由行容器接管，避免行内再出现一个点击热区。
              if (this.multiSelectMode) {
                Text(this.isMultiSelected(layer.id) ? '☑' : '☐')
                  .fontSize(13)
                  .fontColor(this.isMultiSelected(layer.id) ? COLOR_LAYER_ACCENT : '#55606d')
                  .width(18)
                  .textAlign(TextAlign.Center)
              }
              // 组折叠开关（G2 §1）：仅组行出现，位于缩略图左侧；点击只切换折叠，不改变选中。
              if (layer.isGroup) {
                Text(layer.expanded ? '▾' : '▸')
                  .fontSize(13)
                  .fontColor(COLOR_LAYER_ACCENT)
                  .width(18)
                  .textAlign(TextAlign.Center)
                  .onClick(() => {
                    this.toggleGroupExpanded(layer);
                  })
              } else {
                // 非组行占位：宽度与折叠符号一致，保证所有行缩略图左边缘对齐。
                Column()
                  .width(18)
              }
              if (this.layerThumbVersion >= 0 && this.layerThumbCache.has(layer.id)) {
                Image(this.layerThumbCache.get(layer.id) as image.PixelMap)
                  .width(44)
                  .height(44)
                  .borderRadius(3)
                  .backgroundColor('#0f1720')
                  .border({ width: 1, color: '#2a3d55' })
                  .objectFit(ImageFit.Contain)
              } else {
                Column()
                  .width(44)
                  .height(44)
                  .borderRadius(3)
                  .backgroundColor('#1a2530')
                  .border({ width: 1, color: '#2a3d55' })
              }
              Text(layer.visible ? '●' : '○')
                .fontSize(15)
                .fontColor(layer.visible ? '#7ee787' : '#55606d')
                .width(26)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  this.toggleVisible(layer);
                })
              Column({ space: 2 }) {
                // 名称行（C2 §2）：剪贴层在名称前加 ↳ 标记（10 号 / #9fb3c8）。
                // 标记固定在名称之前，名称用 layoutWeight(1) 占满剩余宽度并保持 ellipsis；
                // 标记字号小于名称字号，行高仍由 13 号名称决定，52 的行高不变。
                Row({ space: 4 }) {
                  if (layer.clipped) {
                    Text('↳')
                      .fontSize(10)
                      .fontColor('#9fb3c8')
                  }
                  Text(layer.name)
                    .fontSize(13)
                    .fontColor(this.layerRowSelected(layer.id) ? '#ffffff' : '#c6d4e4')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                Text(layer.kind + this.blendSuffix(layer.blend))
                  .fontSize(9)
                  .fontColor(layer.kind === 'Adjustment' ? '#a98bfa' : '#66798f')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              if (layer.opacity < 0.999) {
                Text(Math.round(layer.opacity * 100) + '%')
                  .fontSize(10)
                  .fontColor('#7f8b9a')
              }
            }
            .width('100%')
            .height(52)
            .padding({ left: 6 + layer.depth * 14, right: 10 })
            .backgroundColor(this.layerRowBackground(layer.id))
            .borderRadius(8)
            .border({ width: { left: this.layerRowAccentWidth(layer.id) }, color: COLOR_LAYER_ACCENT })
            .onClick(() => {
              // 多选模式下整行点击只切换勾选，不改变单选（S1 §3）；
              // 退出多选后恢复原有单选行为。
              if (this.multiSelectMode) {
                this.toggleMultiSelected(layer.id);
              } else {
                this.selectLayer(layer);
              }
            })
          }, (layer: LayerInfo) => layer.id.toString() +
            (layer.visible ? ':v' : ':h') + (layer.expanded ? ':e' : ':c') +
            (layer.clipped ? ':k' : ':n') +
            ':' + layer.name + ':' + layer.blend +
            (this.multiSelected.indexOf(layer.id) >= 0 ? ':s' : ':u'))
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: this.isWide ? 300 : 190 })
      .scrollBar(BarState.Auto)
      // 传统抠图控制面板（M7，基于 GIMP SIOX 简化版，纯离线）
      if (this.docId !== 0 && this.selectedLayerId !== 0) {
        Row({ space: 6 }) {
          Button(this.cutoutMode ? '取消抠图' : '智能抠图')
            .fontSize(11)
            .height(28)
            .backgroundColor(this.cutoutMode ? '#4a1d2e' : '#22303f')
            .fontColor(this.cutoutMode ? '#ff9aa2' : '#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .enabled(!this.busy)
            .onClick(() => {
              if (this.cutoutMode) {
                this.cancelCutout();
              } else {
                this.cutoutMode = true;
                this.status = '请在画布上点击前景区域';
              }
            })
        }
        // 抠图参数面板（cutoutMode 为 true 时显示）
        if (this.cutoutMode) {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Text('容差')
                .fontSize(10)
                .fontColor('#6f8aa6')
                .width(40)
              Text(this.cutoutTolerance.toString())
                .fontSize(10)
                .fontColor('#dcecff')
                .width(30)
              Slider({
                value: this.cutoutTolerance,
                min: 0,
                max: 100,
                step: 1
              })
              .layoutWeight(1)
              .onChange((val: number) => {
                this.cutoutTolerance = val;
                this.scheduleCutoutPreview();
              })
            }
            Row({ space: 8 }) {
              Text('羽化')
                .fontSize(10)
                .fontColor('#6f8aa6')
                .width(40)
              Text(this.cutoutFeather.toString())
                .fontSize(10)
                .fontColor('#dcecff')
                .width(30)
              Slider({
                value: this.cutoutFeather,
                min: 0,
                max: 50,
                step: 1
              })
              .layoutWeight(1)
              .onChange((val: number) => {
                this.cutoutFeather = val;
                this.scheduleCutoutPreview();
              })
            }
            Text('拖动滑杆实时预览 · 点画布可换种子点')
              .fontSize(9)
              .fontColor('#6f8aa6')
              .margin({ top: 2 })

            Row({ space: 6 }) {
              Button('应用抠图')
                .fontSize(11)
                .height(28)
                .backgroundColor('#22303f')
                .fontColor('#48c78e')
                .borderRadius(6)
                .layoutWeight(1)
                .enabled(!this.busy)
                .onClick(() => {
                  this.cutoutApply();
                })
              Button('取消')
                .fontSize(11)
                .height(28)
                .backgroundColor('#22303f')
                .fontColor('#9fc4ff')
                .borderRadius(6)
                .layoutWeight(1)
                .enabled(!this.busy)
                .onClick(() => {
                  this.cancelCutout();
                })
            }
          }
          .padding({ top: 6 })
          .backgroundColor('#141923')
          .borderRadius(6)
          .border({ width: 1, color: '#2a3d55' })
        }
      }

      // 图层组操作（G2 §2 / §3 / §4）：位于图层列表下方，与「上移 / 下移 / 复制 / 合并 / 删除」
      // 同属图层按钮区域；始终渲染，仅按「是否有文档 + 是否选中层 + 是否有图层 + 选中层是否组」切换可用态。
      Row({ space: 6 }) {
        if (!this.multiSelectMode) {
          Button('新建')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor(this.docId !== 0 && !this.busy ? '#9fc4ff' : '#55606d')
            .borderRadius(6)
            .layoutWeight(1)
            .enabled(this.docId !== 0 && !this.busy)
            .onClick(() => {
              this.createLayer();
            })
          Button('建组')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor(this.groupEnabled() ? '#9fc4ff' : '#55606d')
            .borderRadius(6)
            .layoutWeight(1)
            .enabled(this.groupEnabled())
            .onClick(() => {
              this.createLayerGroup();
            })
          Button('解组')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor(this.ungroupEnabled() ? '#9fc4ff' : '#55606d')
            .borderRadius(6)
            .layoutWeight(1)
            .enabled(this.ungroupEnabled())
            .onClick(() => {
              this.ungroupSelected();
            })
        } else {
          // 多选模式：单层「建组 / 解组」让位给全选入口，避免与下方批量「建组 N」语义混淆。
          Button(this.multiAllSelected() ? '清空' : '全选')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.toggleMultiSelectAll();
            })
        }
        Button(this.multiSelectMode ? '完成' : '多选')
          .fontSize(11)
          .height(28)
          .backgroundColor(this.multiSelectMode ? '#2b6cf6' : '#22303f')
          .fontColor(this.multiSelectMode ? '#ffffff' : '#9fc4ff')
          .borderRadius(6)
          .layoutWeight(1)
          .onClick(() => {
            this.toggleMultiSelectMode();
          })
      }
      .width('100%')
      .margin({ top: 8, bottom: 6 })

      // 外部照片填入选中像素图层：适应 / 铺满 / 拉伸三种放置方式。
      Row({ space: 6 }) {
        Text('照片')
          .fontSize(11)
          .fontColor('#9fb3c8')
          .width(34)
        Button('填入照片')
          .fontSize(11)
          .height(28)
          .backgroundColor('#22303f')
          .fontColor(this.docId !== 0 && this.selectedLayerId !== 0 && !this.busy ? '#9fc4ff' : '#55606d')
          .borderRadius(6)
          .layoutWeight(1)
          .enabled(this.docId !== 0 && this.selectedLayerId !== 0 && !this.busy)
          .onClick(() => {
            this.fillSelectedLayerFromPhoto();
          })
        ForEach(PHOTO_FIT_OPTIONS, (option: PhotoFitOption) => {
          Button(option.label)
            .fontSize(11)
            .height(28)
            .width(44)
            .backgroundColor(this.photoFit === option.value ? '#2b6cf6' : '#22303f')
            .fontColor(this.photoFit === option.value ? '#ffffff' : '#9fc4ff')
            .borderRadius(6)
            .onClick(() => {
              this.photoFit = option.value;
            })
        }, (option: PhotoFitOption) => option.value)
      }
      .width('100%')
      .margin({ bottom: 6 })

      // 批量操作（S1 §4）：仅多选模式且已勾选时渲染；未进入多选或未勾选时整行不出现（不做禁用占位）。
      if (this.multiSelectMode && this.multiSelected.length > 0) {
        Row({ space: 6 }) {
          Button('删除 ' + this.multiSelected.length)
            .fontSize(11)
            .height(28)
            .backgroundColor('#3a2026')
            .fontColor('#ff8b8b')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.deleteMultiSelected();
            })
          Button('复制 ' + this.multiSelected.length)
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.duplicateMultiSelected();
            })
          Button('建组 ' + this.multiSelected.length)
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.groupMultiSelected();
            })
        }
        .width('100%')
        .margin({ bottom: 6 })
      }

      if (this.selectedLayerId !== 0) {
        Row({ space: 6 }) {
          if (this.layerThumb !== undefined) {
            Image(this.layerThumb as image.PixelMap)
              .width(88)
              .height(88)
              .borderRadius(4)
              .backgroundColor('#0f1720')
              .border({ width: 1, color: COLOR_LAYER_ACCENT })
              .objectFit(ImageFit.Contain)
          } else {
            Column()
              .width(88)
              .height(88)
              .borderRadius(4)
              .backgroundColor('#1a2530')
              .border({ width: 1, color: COLOR_LAYER_ACCENT })
          }
          TextInput({ placeholder: '图层名称', text: this.layerNameDraft })
            .fontSize(11)
            .fontColor('#e6f0fa')
            .placeholderColor('#6f8aa6')
            .backgroundColor('#22303f')
            .borderRadius(6)
            .height(30)
            .layoutWeight(1)
            .onChange((value: string) => {
              this.layerNameDraft = value;
            })
          Button('重命名')
            .fontSize(11)
            .height(30)
            .backgroundColor('#2b6cf6')
            .fontColor('#ffffff')
            .borderRadius(6)
            .onClick(() => {
              this.renameSelectedLayer();
            })
        }
        .width('100%')
        .margin({ bottom: 6 })

        Row({ space: 6 }) {
          Button('置顶')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.moveSelectedLayer(9999);
            })
          Button('上移')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.moveSelectedLayer(1);
            })
          Button('下移')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.moveSelectedLayer(-1);
            })
          Button('置底')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.moveSelectedLayer(-9999);
            })
          Button('复制')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.duplicateSelectedLayer();
            })
          Button('合并')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .onClick(() => {
              this.mergeSelectedLayer();
            })
          Button('复制可见')
            .fontSize(11)
            .height(28)
            .backgroundColor('#22303f')
            .fontColor('#9fc4ff')
            .borderRadius(6)
            .layoutWeight(1)
            .enabled(!this.busy)
            .onClick(() => {
              this.copyVisibleLayer();
            })
        }
        .width('100%')
        .margin({ bottom: 6 })

        Scroll() {
          Row({ space: 6 }) {
            ForEach(BLEND_OPTIONS, (option: BlendOption) => {
              this.BlendChip(option.label, option.value)
            }, (option: BlendOption) => option.value)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ bottom: 6 })

        // 剪贴蒙版开关（C2 §1）：紧接混合模式 chip 行，仅作用于当前选中层。
        Row({ space: 6 }) {
          Text('剪贴蒙版')
            .fontSize(11)
            .fontColor('#9fb3c8')
            .width(58)
          this.ClipChip()
        }
        .width('100%')
        .margin({ bottom: 6 })

        Row({ space: 8 }) {
          Text('填充')
            .fontSize(11)
            .fontColor('#9fb3c8')
            .width(58)
          Slider({ value: this.layerFillOpacity, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.layerFillOpacity = value;
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitLayerFillOpacity(value);
              }
            })
          Text(this.layerFillOpacity + '%')
            .fontSize(11)
            .fontColor('#9fb3c8')
            .width(38)
        }
        .width('100%')
        .margin({ bottom: 4 })

        Row({ space: 8 }) {
          Text('不透明度')
            .fontSize(11)
            .fontColor('#9fb3c8')
            .width(58)
          Slider({ value: this.layerOpacity, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.layerOpacity = value;
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitOpacity(value);
              }
            })
          Text(this.layerOpacity + '%')
            .fontSize(11)
            .fontColor('#9fb3c8')
            .width(38)
          Button('删除')
            .fontSize(11)
            .height(26)
            .backgroundColor('#3a2026')
            .fontColor('#ff8b8b')
            .borderRadius(6)
            .onClick(() => {
              this.removeSelected();
            })
        }
        .width('100%')
        .margin({ top: 10 })

        // 编辑分组挂在图层卡片的选中分支内：不新增顶层卡片（R5.2）；
        // 位置固定在不透明度行之后、FX 子面板之前（C-EDIT-UI@1 §C）。
        if (this.selectedLayerId !== 0 && this.editGroupVisible()) {
          this.EditCard()
        }

        // 自由变换子分组：固定在「图层二次编辑」之后、「图层蒙版」之前（C-XFORM-UI@1 §3.1）。
        // 只要处于选中层分支就渲染；Adjustment / Fill 由分组内部置为禁用并给文案（§3.4）。
        this.TransformGroup()

        // 蒙版子分组：像素/形状/文字/调整图层出现，固定位于「图层二次编辑」分组之后、「FX 图层样式」分组之前。
        if (this.maskSupported()) {
          this.MaskCard()
        }

        this.FxCard()
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_LAYER_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
  }

  // 图层蒙版子分组（C-MASK-UI@1 §E）：无参 Builder，正文直接读 this.*；
  // 外层样式与 FX 卡片同构（宽 100% / 内边距 10 / 圆角 10 / 左边条 4 / 上外边距 10）。
  @Builder
  MaskSelectionRow() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Button('选区内显示')
          .fontSize(10)
          .height(28)
          .padding({ left: 10, right: 10 })
          .backgroundColor(COLOR_MASK_GROUP)
          .fontColor(this.selectionActive ? '#e2e8f0' : '#55606d')
          .borderRadius(6)
          .enabled(this.selectionActive)
          .onClick(() => {
            this.fillMaskReveal();
          })
        Button('选区内隐藏')
          .fontSize(10)
          .height(28)
          .padding({ left: 10, right: 10 })
          .backgroundColor(COLOR_MASK_GROUP)
          .fontColor(this.selectionActive ? '#e2e8f0' : '#55606d')
          .borderRadius(6)
          .enabled(this.selectionActive)
          .onClick(() => {
            this.fillMaskHide();
          })
      }
      .width('100%')
      if (!this.selectionActive) {
        // 无选区提示（C-MASK-UI@1 §F，逐字）：按钮禁用期间显示，避免用户误以为按钮无响应。
        Text('未选择区域：请先用选区工具框选')
          .fontSize(9)
          .fontColor(COLOR_MASK_MUTED)
          .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  MaskCard() {
    Column() {
      // 标题行：8×16 边条 + 折叠标题 + 状态摘要 + 右侧启用指示（只读指示，开关在状态行）。
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor(COLOR_MASK_ACCENT)
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.maskOpen ? '▾ 图层蒙版' : '▸ 图层蒙版')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_MASK_TEXT)
          Text(!this.maskInfo.present ? '未添加' :
            (this.maskInfo.enabled ?
              '已启用 · 密度 ' + this.maskDensity + '%' +
                (this.maskFeather > 0 ? ' · 羽化 ' + this.maskFeather : '') : '已停用'))
            .fontSize(9)
            .fontColor(COLOR_MASK_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: 48 })
        .onClick(() => {
          this.maskOpen = !this.maskOpen;
        })
        if (this.maskInfo.present) {
          Text(this.maskInfo.enabled ? '●' : '○')
            .fontSize(13)
            .fontColor(this.maskInfo.enabled ? '#7ee787' : '#55606d')
            .width(22)
            .textAlign(TextAlign.Center)
        }
      }
      .width('100%')

      if (this.maskOpen) {
        Column({ space: 6 }) {
          // D2 智能抠图仅像素图层可用；调整层只显示通用蒙版操作。
          if (this.maskRasterSupported()) {
            Row({ space: 8 }) {
              Text('智能抠图')
                .fontSize(10)
                .fontColor('#b7c9dd')
                .width(52)
              Button('抠出主体')
                .fontSize(10)
                .height(28)
                .layoutWeight(1)
                .backgroundColor('#234a5e')
                .fontColor('#d8f2ff')
                .enabled(this.docId !== 0 && this.selectedLayerId !== 0 && !this.busy)
                .onClick(() => {
                  this.smartCutout();
                })
            }
            .width('100%')
          }

          // D3：选区行按契约置于状态/添加行之前（恒显示，C-MASK-UI@1 §E/§G）。
          this.MaskSelectionRow()

          if (!this.maskInfo.present) {
            // 添加行：显示全部 / 隐藏全部（底 COLOR_MASK_GROUP，字 #e2e8f0）。
            Row({ space: 8 }) {
              Button('显示全部')
                .fontSize(10)
                .height(28)
                .padding({ left: 10, right: 10 })
                .backgroundColor(COLOR_MASK_GROUP)
                .fontColor('#e2e8f0')
                .borderRadius(6)
                .onClick(() => {
                  this.addMaskReveal();
                })
              Button('隐藏全部')
                .fontSize(10)
                .height(28)
                .padding({ left: 10, right: 10 })
                .backgroundColor(COLOR_MASK_GROUP)
                .fontColor('#e2e8f0')
                .borderRadius(6)
                .onClick(() => {
                  this.addMaskHide();
                })
            }
            .width('100%')

          } else {
            // 状态行：启用/停用开关 + 删除蒙版。
            Row({ space: 8 }) {
              Text(this.maskInfo.enabled ? '启用 ●' : '停用 ○')
                .fontSize(10)
                .fontColor(this.maskInfo.enabled ? '#7ee787' : '#55606d')
                .height(28)
                .padding({ left: 9, right: 9 })
                .backgroundColor(COLOR_MASK_GROUP)
                .borderRadius(5)
                .onClick(() => {
                  this.toggleMaskEnabled();
                })
              Text('删除蒙版')
                .fontSize(10)
                .fontColor(COLOR_MASK_DANGER)
                .height(28)
                .padding({ left: 9, right: 9 })
                .backgroundColor('#3a2026')
                .borderRadius(5)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  this.removeMask();
                })
            }
            .width('100%')

            // 链接行：只读状态指示（本轮 linked 恒为 true，不可切换）。
            Row({ space: 8 }) {
              Text('链接')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .width(34)
              Text(this.maskInfo.linked ? '已锁定 · 随图层移动' : '未链接')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .layoutWeight(1)
              Text(this.maskInfo.linked ? '🔗' : '⛓')
                .fontSize(11)
                .width(22)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .constraintSize({ minHeight: 48 })

            // 密度行：拖动只写草稿；End/Click 才提交一次（R4.4）。
            Row({ space: 8 }) {
              Text('密度')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .width(34)
              Slider({ value: this.maskDensity, min: 0, max: 100, step: 1 })
                .layoutWeight(1)
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.maskDensity = value;
                  if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    this.commitMaskDensity(value);
                  }
                })
              Text(this.maskDensity + '%')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .width(38)
                .textAlign(TextAlign.End)
            }
            .width('100%')

            // 羽化行：同理只在 End/Click 提交。
            Row({ space: 8 }) {
              Text('羽化')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .width(34)
              Slider({ value: this.maskFeather, min: 0, max: 250, step: 1 })
                .layoutWeight(1)
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.maskFeather = value;
                  if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    this.commitMaskFeather(value);
                  }
                })
              Text(Math.round(this.maskFeather) + ' px')
                .fontSize(9)
                .fontColor(COLOR_MASK_MUTED)
                .width(38)
                .textAlign(TextAlign.End)
            }
            .width('100%')

            // 应用行：调整层不可烘焙；形状/文字禁用并显示栅格化提示。
            if (this.selectedLayerKind() !== 'Adjustment') {
              Row({ space: 6 }) {
                Button('应用蒙版')
                  .fontSize(10)
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .backgroundColor(COLOR_MASK_GROUP)
                  .fontColor(this.selectedLayerKind() === 'Pixel' ? '#e2e8f0' : '#55606d')
                  .borderRadius(6)
                  .enabled(this.selectedLayerKind() === 'Pixel')
                  .onClick(() => {
                    this.applyMask();
                  })
                if (this.selectedLayerKind() !== 'Pixel') {
                  Text('形状 / 文字图层需先栅格化（本轮不提供）')
                    .fontSize(9)
                    .fontColor(COLOR_MASK_MUTED)
                    .layoutWeight(1)
                    .maxLines(2)
                }
              }
              .width('100%')
            }
          }

        }
        .width('100%')
        .margin({ top: 8 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(COLOR_MASK_CARD)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: COLOR_MASK_ACCENT })
    .margin({ top: 10 })
  }

  // 自由变换子分组（C-XFORM-UI@1 §3）：无参 Builder，正文直接读 this.*。
  // 滑块 onChange 只写草稿，唯一提交入口是「应用」（§3.4）；收起时只渲染标题行。
  @Builder
  TransformGroup() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(16)
          .backgroundColor(this.trSupported() ? COLOR_LAYER_ACCENT : FX_DISABLED)
          .borderRadius(2)
        Row({ space: 6 }) {
          Text(this.trOpen ? '▾ 变换' : '▸ 变换')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.trSupported() ? FX_TEXT : FX_DISABLED)
          Text(this.trSupported() ? (this.trDirty() ? '草稿未应用' : '未修改') : '不支持')
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .onClick(() => {
          this.trOpen = !this.trOpen;
        })
      }
      .width('100%')

      if (this.trOpen) {
        Column({ space: 6 }) {
          if (!this.trSupported()) {
            Text('该图层类型不支持变换')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width('100%')
          }

          Row({ space: 6 }) {
            Text('缩放 X')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(40)
            Slider({ value: this.trScaleX, min: 10, max: 400, step: 1 })
              .layoutWeight(1)
              .enabled(this.trSupported())
              .onChange((value: number, mode: SliderChangeMode) => {
                // 只写草稿：End/Click 也不提交，统一由「应用」提交一次（§3.4）。
                this.trScaleX = value;
              })
            Text(Math.round(this.trScaleX) + '%')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')

          Row({ space: 6 }) {
            Text('缩放 Y')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(40)
            Slider({ value: this.trScaleY, min: 10, max: 400, step: 1 })
              .layoutWeight(1)
              .enabled(this.trSupported())
              .onChange((value: number, mode: SliderChangeMode) => {
                this.trScaleY = value;
              })
            Text(Math.round(this.trScaleY) + '%')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')

          Row({ space: 6 }) {
            Text('旋转')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(40)
            Slider({ value: this.trAngle, min: -180, max: 180, step: 1 })
              .layoutWeight(1)
              .enabled(this.trSupported())
              .onChange((value: number, mode: SliderChangeMode) => {
                this.trAngle = value;
              })
            Text(Math.round(this.trAngle) + '°')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')

          Row({ space: 6 }) {
            Text('偏移 X')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(40)
            Slider({ value: this.trDx, min: -200, max: 200, step: 1 })
              .layoutWeight(1)
              .enabled(this.trSupported())
              .onChange((value: number, mode: SliderChangeMode) => {
                this.trDx = value;
              })
            Text(Math.round(this.trDx) + ' px')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')

          Row({ space: 6 }) {
            Text('偏移 Y')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(40)
            Slider({ value: this.trDy, min: -200, max: 200, step: 1 })
              .layoutWeight(1)
              .enabled(this.trSupported())
              .onChange((value: number, mode: SliderChangeMode) => {
                this.trDy = value;
              })
            Text(Math.round(this.trDy) + ' px')
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')

          // 变换模式专用行：应用 / 取消（不替换既有滑块「应用」按钮的语义）。
          if (this.trMode) {
            Row({ space: 6 }) {
              Button('应用变换')
                .fontSize(10)
                .height(28)
                .padding({ left: 10, right: 10 })
                .backgroundColor(COLOR_LAYER_ACCENT)
                .fontColor('#1b2a10')
                .borderRadius(6)
                .enabled(!this.busy)
                .onClick(() => {
                  this.trApply();
                })
              Button('取消变换')
                .fontSize(10)
                .height(28)
                .padding({ left: 10, right: 10 })
                .backgroundColor(FX_GROUP_BG)
                .fontColor(FX_TEXT)
                .borderRadius(6)
                .onClick(() => {
                  this.trCancel();
                })
              Text('拖框内平移 · 拖手柄缩放/旋转')
                .fontSize(9)
                .fontColor(FX_TEXT_MUTED)
                .layoutWeight(1)
                .textAlign(TextAlign.End)
            }
            .width('100%')
          }

          Row({ space: 6 }) {
            Button('画布变换')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor((this.trEnabled() && !this.trMode) ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor((this.trEnabled() && !this.trMode) ? '#1b2a10' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.trEnabled() && !this.trMode)
              .onClick(() => {
                this.trEnter();
              })
            Button('应用')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor(this.trSupported() && this.trDirty() ? COLOR_LAYER_ACCENT : FX_GROUP_BG)
              .fontColor(this.trSupported() && this.trDirty() ? '#1b2a10' : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.trSupported() && this.trDirty())
              .onClick(() => {
                this.applyTransform();
              })
            Button('重置草稿')
              .fontSize(10)
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor(FX_GROUP_BG)
              .fontColor(this.trDirty() ? FX_TEXT : FX_DISABLED)
              .borderRadius(6)
              .enabled(this.trSupported())
              .onClick(() => {
                this.trResetDraft();
              })
            Text(this.trBoundsLabel())
              .fontSize(9)
              .fontColor(FX_TEXT_MUTED)
              .layoutWeight(1)
              .textAlign(TextAlign.End)
          }
          .width('100%')
          .margin({ top: 4 })
        }
        .width('100%')
        .margin({ top: 8 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(FX_CARD_BG)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: this.trSupported() ? COLOR_LAYER_ACCENT : FX_DISABLED })
    .margin({ top: 10 })
  }

  // FX 子面板标题行：左侧蓝色边条 + 「FX 图层样式」+ 实例摘要 + 总开关；收起时只渲染标题行。
  @Builder
  FxCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(16)
          .backgroundColor(COLOR_LAYER_ACCENT)
          .borderRadius(2)
        Row({ space: 6 }) {
          Text(this.fxOpen ? '▾ FX 图层样式' : '▸ FX 图层样式')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(FX_TEXT)
          Text(this.fxItemsSummary())
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .onClick(() => {
          this.fxOpen = !this.fxOpen;
        })
        Text(this.fxInfo.enabled ? '总开关 ●' : '总开关 ○')
          .fontSize(9)
          .fontColor(this.fxInfo.enabled ? FX_ENABLED : FX_DISABLED)
          .height(20)
          .padding({ left: 8, right: 8 })
          .backgroundColor(FX_GROUP_BG)
          .borderRadius(5)
          .onClick(() => {
            this.fxMaster(!this.fxInfo.enabled);
          })
      }
      .width('100%')

      if (this.fxOpen) {
        Column({ space: 6 }) {
          Text('当前编辑：' + this.fxKindLabel(this.fxKind) + ' · 点击分组标题切换')
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          // 七组固定顺序：投影 / 描边 / 发光 / 内阴影 / 内发光 / 渐变叠加 / 斜面与浮雕。
          this.FxGroup('投影', 'dropShadow')
          this.FxGroup('描边', 'stroke')
          this.FxGroup('发光', 'outerGlow')
          this.FxGroup('内阴影', 'innerShadow')
          this.FxGroup('内发光', 'innerGlow')
          this.FxGroup('渐变叠加', 'gradientOverlay')
          this.FxGroup('斜面与浮雕', 'bevelEmboss')

          // 图层样式预设（G7）：保存当前组合 / 套用 / 删除
          Row({ space: 6 }) {
            Column()
              .width(6)
              .height(6)
              .backgroundColor('#b9a4ff')
              .borderRadius(3)
            Text('预设')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(FX_TEXT)
              .layoutWeight(1)
              .onClick(() => {
                this.fxPresetOpen = !this.fxPresetOpen;
              })
            Text(this.fxPresetOpen ? '▾' : '▸')
              .fontSize(11)
              .fontColor(FX_TEXT_MUTED)
              .onClick(() => {
                this.fxPresetOpen = !this.fxPresetOpen;
              })
          }
          .width('100%')

          if (this.fxPresetOpen) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                TextInput({ placeholder: '预设名称', text: this.fxPresetName })
                  .fontSize(10)
                  .height(28)
                  .layoutWeight(1)
                  .onChange((value: string) => {
                    this.fxPresetName = value;
                  })
                Text('保存')
                  .fontSize(10)
                  .fontColor('#0b1220')
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .backgroundColor(FX_ENABLED)
                  .borderRadius(5)
                  .onClick(() => {
                    this.fxSavePreset();
                  })
              }
              .width('100%')

              if (this.fxPresets.length === 0) {
                Text('暂无预设')
                  .fontSize(9)
                  .fontColor(FX_TEXT_MUTED)
              } else {
                ForEach(this.fxPresets, (preset: FxPreset) => {
                  Row({ space: 6 }) {
                    Text(preset.name)
                      .fontSize(10)
                      .fontColor(FX_TEXT)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('套用')
                      .fontSize(9)
                      .fontColor('#0b1220')
                      .height(20)
                      .padding({ left: 8, right: 8 })
                      .backgroundColor(FX_ENABLED)
                      .borderRadius(5)
                      .onClick(() => {
                        this.fxApplyPreset(preset.name);
                      })
                    Text('删除')
                      .fontSize(9)
                      .fontColor('#ff8b8b')
                      .height(20)
                      .padding({ left: 8, right: 8 })
                      .backgroundColor('#3a2026')
                      .borderRadius(5)
                      .onClick(() => {
                        this.fxDeletePreset(preset.name);
                      })
                  }
                  .width('100%')
                }, (preset: FxPreset) => 'fx-preset-' + preset.name)
              }
            }
            .width('100%')
          }

          if (this.fxUnsupported().length > 0) {
            Column({ space: 4 }) {
              ForEach(this.fxUnsupported(), (item: LayerEffectInfo) => {
                Row({ space: 6 }) {
                  Text(item.label)
                    .fontSize(10)
                    .fontColor(FX_TEXT)
                  Text('暂不支持编辑')
                    .fontSize(9)
                    .fontColor(FX_TEXT_MUTED)
                }
                .width('100%')
              }, (item: LayerEffectInfo) => 'fx-unsupported-' + item.index)
            }
            .width('100%')
            .padding(8)
            .backgroundColor(FX_GROUP_BG)
            .borderRadius(8)
          }

          Text('清除 FX')
            .fontSize(9)
            .fontColor('#ff8b8b')
            .height(22)
            .padding({ left: 10, right: 10 })
            .backgroundColor('#3a2026')
            .borderRadius(5)
            .onClick(() => {
              this.fxClear();
            })
        }
        .width('100%')
        .margin({ top: 8 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(FX_CARD_BG)
    .borderRadius(10)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
    .margin({ top: 10 })
  }

  // 单个效果分组：标题（含实例数）、启用/删除或添加；当前编辑分组才展开参数控件。
  @Builder
  FxGroup(label: string, kind: string) {
    Column() {
      Row({ space: 6 }) {
        Column()
          .width(6)
          .height(6)
          .backgroundColor(this.fxGroupAccent(kind))
          .borderRadius(3)
        Text(this.fxGroupTitle(label, kind))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(FX_TEXT)
          .layoutWeight(1)
          .onClick(() => {
            this.fxSelectKind(kind);
          })
        if (this.fxCount(kind) > 0) {
          Text(this.fxEnabledOf(kind) ? '●' : '○')
            .fontSize(13)
            .fontColor(this.fxEnabledOf(kind) ? FX_ENABLED : FX_DISABLED)
            .width(22)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.fxToggle(kind);
            })
          Text('删除')
            .fontSize(9)
            .fontColor('#ff8b8b')
            .height(20)
            .padding({ left: 8, right: 8 })
            .backgroundColor('#3a2026')
            .borderRadius(5)
            .onClick(() => {
              this.fxRemove(kind);
            })
        } else {
          Text('添加')
            .fontSize(9)
            .fontColor('#0b1220')
            .height(20)
            .padding({ left: 9, right: 9 })
            .backgroundColor(FX_ENABLED)
            .borderRadius(5)
            .onClick(() => {
              this.fxAdd(kind);
            })
        }
      }
      .width('100%')

      if (this.fxKind === kind) {
        if (this.fxCount(kind) > 0) {
          Column({ space: 4 }) {
            if (kind === 'dropShadow' || kind === 'stroke' || kind === 'outerGlow') {
              // 既有三组：控件顺序与 C-FX-UI@1 完全一致（不改）。
              this.FxColorRow()
              this.FxSliderRow('不透明度', 'opacity', 0, 100, '%')
              if (kind === 'dropShadow') {
                this.FxSliderRow('角度', 'angle', -180, 180, '°')
                this.FxSliderRow('距离', 'distance', 0, 100, 'px')
                this.FxSliderRow('模糊', 'blur', 0, 250, 'px')
                this.FxSliderRow('扩展', 'spread', 0, 100, '%')
              } else if (kind === 'stroke') {
                this.FxSliderRow('宽度', 'width', 1, 100, 'px')
                this.FxPositionRow()
              } else {
                this.FxSliderRow('模糊', 'blur', 0, 250, 'px')
                this.FxSliderRow('扩展', 'spread', 0, 100, '%')
              }
            } else if (kind === 'innerShadow') {
              this.FxColorSlotRow('颜色', 'color')
              this.FxSliderRow('不透明度', 'opacity', 0, 100, '%')
              this.FxSliderRow('角度', 'angle', -180, 180, '°')
              this.FxSliderRow('距离', 'distance', 0, 100, 'px')
              this.FxSliderRow('扩展', 'spread', 0, 100, '%')
              this.FxSliderRow('模糊', 'blur', 0, 250, 'px')
              this.FxToggleRow('抗锯齿', 'antiAlias')
            } else if (kind === 'innerGlow') {
              this.FxColorSlotRow('颜色', 'color')
              this.FxSliderRow('不透明度', 'opacity', 0, 100, '%')
              this.FxSliderRow('扩展', 'spread', 0, 100, '%')
              this.FxSliderRow('模糊', 'blur', 0, 250, 'px')
              this.FxGlowTechniqueRow()
              this.FxGlowSourceRow()
              this.FxToggleRow('抗锯齿', 'antiAlias')
            } else if (kind === 'gradientOverlay') {
              this.FxColorSlotRow('起始色', 'gradStart')
              this.FxColorSlotRow('结束色', 'gradEnd')
              this.FxGradientStyleRow()
              this.FxSliderRow('角度', 'angle', 0, 360, '°')
              this.FxSliderRow('缩放', 'gradScale', 10, 150, '%')
              this.FxToggleRow('反向', 'reverse')
              this.FxToggleRow('对齐', 'align')
              this.FxToggleRow('抖动', 'dither')
              this.FxSliderRow('不透明度', 'opacity', 0, 100, '%')
            } else if (kind === 'bevelEmboss') {
              this.FxBevelStyleRow()
              this.FxBevelTechniqueRow()
              this.FxSliderRow('深度', 'bevelDepth', 0, 1000, '%')
              this.FxBevelDirectionRow()
              this.FxSliderRow('大小', 'blur', 0, 250, 'px')
              this.FxSliderRow('柔化', 'bevelSoften', 0, 100, 'px')
              this.FxSliderRow('角度', 'angle', -180, 180, '°')
              this.FxSliderRow('高度角', 'bevelAltitude', 0, 90, '°')
              this.FxColorSlotRow('高光色', 'highlight')
              this.FxSliderRow('高光', 'highlightOpacity', 0, 100, '%')
              this.FxColorSlotRow('阴影色', 'shadow')
              this.FxSliderRow('阴影', 'shadowOpacity', 0, 100, '%')
              this.FxToggleRow('抗锯齿', 'antiAlias')
            }
          }
          .width('100%')
          .margin({ top: 6 })
        } else {
          Text('尚无' + label + '效果，点击「添加」')
            .fontSize(9)
            .fontColor(FX_TEXT_MUTED)
            .margin({ top: 4 })
        }
      } else if (this.fxCount(kind) > 0) {
        Text(this.fxSummaryLine(kind))
          .fontSize(9)
          .fontColor(FX_TEXT_MUTED)
          .margin({ top: 4 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => {
            this.fxSelectKind(kind);
          })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor(this.fxKind === kind ? FX_GROUP_ACTIVE_BG : FX_GROUP_BG)
    .borderRadius(8)
    // 3px 同色左边条：七组统一，既有三组只增加此边条，色点/背景/控件顺序不变。
    .border({ width: { left: 3 }, color: this.fxGroupAccent(kind) })
  }

  // 参数行：数值不走 Builder 参数，直接读组件状态，保证拖动/提交后都能刷新。
  @Builder
  FxSliderRow(label: string, name: string, min: number, max: number, unit: string) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(44)
      Slider({ value: this.fxDraftValue(name), min: min, max: max, step: 1 })
        .layoutWeight(1)
        .focusable(true)
        .onKeyEvent((event: KeyEvent) => {
          if (event.type !== KeyType.Down) {
            return false;
          }
          let delta: number = 0;
          if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
            delta = -1;
          } else if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
            delta = 1;
          }
          if (delta === 0) {
            return false;
          }
          let next: number = Math.round(this.fxDraftValue(name)) + delta;
          if (next < min) {
            next = min;
          }
          if (next > max) {
            next = max;
          }
          this.fxOnSlider(name, next, SliderChangeMode.Click);
          return true;
        })
        .onChange((value: number, mode: SliderChangeMode) => {
          this.fxOnSlider(name, value, mode);
        })
      Text(this.fxFormatValue(name, unit))
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(40)
        .textAlign(TextAlign.End)
    }
    .width('100%')
  }

  // 颜色色板复用 BRUSH_COLORS，选中色以边框高亮。
  @Builder
  FxColorRow() {
    Row({ space: 6 }) {
      Text('颜色')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      ForEach(BRUSH_COLORS, (color: string) => {
        Column()
          .width(18)
          .height(18)
          .backgroundColor(color)
          .borderRadius(9)
          .border({ width: this.fxColor === color ? 2 : 0, color: FX_TEXT })
          .onClick(() => {
            this.fxSetColor(this.fxKind, color);
          })
      }, (color: string) => 'fx-color-' + color)
    }
    .width('100%')
  }

  @Builder
  FxPositionRow() {
    Row({ space: 6 }) {
      Text('位置')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxPositionChip('外', 'outside')
      this.FxPositionChip('中', 'center')
      this.FxPositionChip('内', 'inside')
    }
    .width('100%')
  }

  @Builder
  FxPositionChip(label: string, value: string) {
    Text(label)
      .fontSize(9)
      .fontColor(this.fxPosition === value ? '#0b1220' : '#9fc4ff')
      .height(20)
      .padding({ left: 9, right: 9 })
      .backgroundColor(this.fxPosition === value ? COLOR_LAYER_ACCENT : FX_GROUP_ACTIVE_BG)
      .borderRadius(5)
      .onClick(() => {
        this.fxSetPosition(value);
      })
  }

  // 指定颜色槽的颜色行：label + slot 仅为标识常量，选中态与提交值都直接读 this.*（不传状态值）。
  @Builder
  FxColorSlotRow(label: string, slot: string) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(52)
      ForEach(BRUSH_COLORS, (color: string) => {
        Column()
          .width(18)
          .height(18)
          .backgroundColor(color)
          .borderRadius(9)
          .border({ width: this.fxSlotColor(slot) === color ? 2 : 0, color: FX_TEXT })
          .onClick(() => {
            this.fxSetColorSlot(slot, color);
          })
      }, (color: string) => 'fx-slot-' + slot + '-' + color)
    }
    .width('100%')
  }

  // 通用 chip：name/value 是标识常量；选中态由 fxChipSelected 内部读 this.* 状态。
  @Builder
  FxChip(label: string, name: string, value: string) {
    Text(label)
      .fontSize(9)
      .fontColor(this.fxChipSelected(name, value) ? '#0b1220' : '#9fc4ff')
      .height(20)
      .padding({ left: 6, right: 6 })
      .backgroundColor(this.fxChipSelected(name, value) ? COLOR_LAYER_ACCENT : FX_GROUP_ACTIVE_BG)
      .borderRadius(5)
      .onClick(() => {
        this.fxSelectChip(name, value);
      })
  }

  // 渐变类型：5 选（linear / radial / angle / reflected / diamond）。
  @Builder
  FxGradientStyleRow() {
    Row({ space: 4 }) {
      Text('类型')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('线性', 'gradientStyle', 'linear')
      this.FxChip('径向', 'gradientStyle', 'radial')
      this.FxChip('角度', 'gradientStyle', 'angle')
      this.FxChip('对称', 'gradientStyle', 'reflected')
      this.FxChip('菱形', 'gradientStyle', 'diamond')
    }
    .width('100%')
  }

  // 斜面样式：5 选。
  @Builder
  FxBevelStyleRow() {
    Row({ space: 4 }) {
      Text('样式')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('外斜面', 'bevelStyle', 'outerBevel')
      this.FxChip('内斜面', 'bevelStyle', 'innerBevel')
      this.FxChip('浮雕', 'bevelStyle', 'emboss')
      this.FxChip('枕状浮雕', 'bevelStyle', 'pillowEmboss')
      this.FxChip('描边浮雕', 'bevelStyle', 'strokeEmboss')
    }
    .width('100%')
  }

  // 斜面技术：3 选。
  @Builder
  FxBevelTechniqueRow() {
    Row({ space: 4 }) {
      Text('技术')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('平滑', 'bevelTechnique', 'smooth')
      this.FxChip('硬性雕刻', 'bevelTechnique', 'chiselHard')
      this.FxChip('软性雕刻', 'bevelTechnique', 'chiselSoft')
    }
    .width('100%')
  }

  // 内发光技术：柔和 / 精确（选中态读 fxInfo 派生值）。
  @Builder
  FxGlowTechniqueRow() {
    Row({ space: 4 }) {
      Text('技术')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('柔和', 'technique', 'softer')
      this.FxChip('精确', 'technique', 'precise')
    }
    .width('100%')
  }

  // 内发光源：边缘 / 中心。
  @Builder
  FxGlowSourceRow() {
    Row({ space: 4 }) {
      Text('源')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('边缘', 'glowSource', 'edge')
      this.FxChip('中心', 'glowSource', 'center')
    }
    .width('100%')
  }

  // 斜面方向：上 / 下（互换高光与阴影位置）。
  @Builder
  FxBevelDirectionRow() {
    Row({ space: 4 }) {
      Text('方向')
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(34)
      this.FxChip('上', 'bevelUp', 'up')
      this.FxChip('下', 'bevelUp', 'down')
    }
    .width('100%')
  }

  // 开/关 chip：name 为标识常量，当前态由 fxToggleValue 内部读 this.* 状态。
  @Builder
  FxToggleRow(label: string, name: string) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(9)
        .fontColor(FX_TEXT_MUTED)
        .width(52)
      Text(this.fxToggleValue(name) ? '开' : '关')
        .fontSize(9)
        .fontColor(this.fxToggleValue(name) ? '#0b1220' : '#9fc4ff')
        .height(20)
        .padding({ left: 10, right: 10 })
        .backgroundColor(this.fxToggleValue(name) ? COLOR_LAYER_ACCENT : FX_GROUP_ACTIVE_BG)
        .borderRadius(5)
        .onClick(() => {
          this.fxSetToggle(name, !this.fxToggleValue(name));
        })
    }
    .width('100%')
  }

  @Builder
  ToolChip(label: string, value: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.tool === value ? '#1a1206' : '#f3c98b')
      .height(28)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.tool === value ? COLOR_BRUSH_ACCENT : '#3d2a15')
      .borderRadius(7)
      .onClick(() => {
        this.selectTool(value);
      })
  }

  @Builder
  BrushCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_BRUSH_ACCENT)
          .borderRadius(2)
        Text('画笔')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ffe9c7')
        Text(this.tool === 'pan' ? '移动与缩放' : (this.tool === 'move' ? '移动图层' :
          (this.tool === 'eraser' ? '橡皮擦' : (this.tool === 'picker' ? '吸管取色' : '绘制'))))
          .fontSize(10)
          .fontColor('#b08a55')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      // 工具切换：4 个 chip 在窄面板下会超出宽度，用横向 Scroll 承接（不放宽既有 chip 尺寸）。
      Scroll() {
        Row({ space: 6 }) {
          this.ToolChip('移动', 'pan')
          this.ToolChip('移动图层', 'move')
          this.ToolChip('画笔', 'brush')
          this.ToolChip('橡皮', 'eraser')
          this.ToolChip('吸管', 'picker')
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // 移动工具不落笔：不显示画笔参数，避免误导（画笔/橡皮仍走各自分支）。
      if (this.tool !== 'pan' && this.tool !== 'move') {
        Row({ space: 8 }) {
          Text('大小')
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(40)
          Slider({ value: this.brushSize, min: 1, max: 200, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.brushSize = value;
            })
          Text(Math.round(this.brushSize).toString())
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(34)
        }
        .width('100%')
        .margin({ top: 8 })

        Row({ space: 8 }) {
          Text('不透明')
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(46)
          Slider({ value: this.brushOpacity, min: 1, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.brushOpacity = value;
            })
          Text(Math.round(this.brushOpacity) + '%')
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(38)
        }
        .width('100%')

        Row({ space: 8 }) {
          Text('硬度')
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(40)
          Slider({ value: this.brushHardness, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.brushHardness = value;
            })
          Text(Math.round(this.brushHardness) + '%')
            .fontSize(11)
            .fontColor('#e8c48f')
            .width(38)
        }
        .width('100%')

        if (this.tool === 'brush') {
          Row({ space: 8 }) {
            Text('颜色')
              .fontSize(11)
              .fontColor('#e8c48f')
              .width(40)
            ForEach(BRUSH_COLORS, (color: string) => {
              Column()
                .width(24)
                .height(24)
                .backgroundColor(color)
                .borderRadius(12)
                .border({ width: this.brushColor === color ? 2 : 0, color: '#f8d9a0' })
                .onClick(() => {
                  this.brushColor = color;
                })
            }, (color: string) => color)
          }
          .width('100%')
          .margin({ top: 4 })

          // 最近取色（GIMP/Krita 色板的最小可用子集）：吸管取过的颜色排在最前，去重且上限 8 个。
          if (this.recentColors.length > 0) {
            Row({ space: 8 }) {
              Text('最近')
                .fontSize(11)
                .fontColor('#e8c48f')
                .width(40)
              ForEach(this.recentColors, (color: string) => {
                Column()
                  .width(24)
                  .height(24)
                  .backgroundColor(color)
                  .borderRadius(12)
                  .border({ width: this.brushColor === color ? 2 : 0, color: '#f8d9a0' })
                  .onClick(() => {
                    this.brushColor = color;
                  })
              }, (color: string) => color)
            }
            .width('100%')
            .margin({ top: 4 })
          }

          // 命名调色板（GIMP/Krita 对标）：保存当前色 + 最近颜色/固定色板，可命名/套用/删除。
          Row({ space: 6 }) {
            Text(this.paletteOpen ? '▾ 调色板' : '▸ 调色板')
              .fontSize(11)
              .fontColor('#e8c48f')
            Text(this.palettes.length.toString() + ' 个')
              .fontSize(9)
              .fontColor('#b08a55')
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 6 })
          .onClick(() => {
            this.paletteOpen = !this.paletteOpen;
          })

          if (this.paletteOpen) {
            Row({ space: 6 }) {
              TextInput({ placeholder: '色板名称', text: this.paletteName })
                .fontSize(10)
                .height(28)
                .layoutWeight(1)
                .backgroundColor('#3a2a18')
                .fontColor('#ffe9c7')
                .placeholderColor('#8a6a45')
                .onChange((value: string) => {
                  this.paletteName = value;
                })
              Button('保存当前')
                .fontSize(10)
                .height(28)
                .padding({ left: 10, right: 10 })
                .backgroundColor(COLOR_BRUSH_ACCENT)
                .fontColor('#1a1206')
                .borderRadius(6)
                .onClick(() => {
                  this.savePalette();
                })
            }
            .width('100%')
            .margin({ top: 4 })

            if (this.palettes.length === 0) {
              Text('暂无保存的色板：输入名称后点「保存当前」')
                .fontSize(9)
                .fontColor('#8a6a45')
                .margin({ top: 4 })
            } else {
              Column({ space: 4 }) {
                ForEach(this.palettes, (palette: SavedPalette) => {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(palette.name)
                        .fontSize(10)
                        .fontColor('#ffe9c7')
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text('套用')
                        .fontSize(9)
                        .fontColor('#1a1206')
                        .height(20)
                        .padding({ left: 8, right: 8 })
                        .backgroundColor(COLOR_BRUSH_ACCENT)
                        .borderRadius(5)
                        .onClick(() => {
                          this.applyPalette(palette.name);
                        })
                      Text('删除')
                        .fontSize(9)
                        .fontColor('#ff8b8b')
                        .height(20)
                        .padding({ left: 8, right: 8 })
                        .backgroundColor('#3a2026')
                        .borderRadius(5)
                        .onClick(() => {
                          this.deletePalette(palette.name);
                        })
                    }
                    .width('100%')
                    Row({ space: 4 }) {
                      ForEach(palette.colors, (color: string) => {
                        Column()
                          .width(18)
                          .height(18)
                          .backgroundColor(color)
                          .borderRadius(9)
                          .border({ width: this.brushColor === color ? 2 : 0, color: '#f8d9a0' })
                          .onClick(() => {
                            this.brushColor = color;
                          })
                      }, (color: string) => palette.name + '-' + color)
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(6)
                  .backgroundColor('#3a2a18')
                  .borderRadius(8)
                }, (palette: SavedPalette) => 'palette-' + palette.name)
              }
              .width('100%')
              .margin({ top: 4 })
            }
          }
        }
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_BRUSH_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_BRUSH_ACCENT })
  }

  @Builder
  SelectChip(label: string, kind: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.tool === 'select' && this.selectionKind === kind ? '#062a26' : '#8ee9df')
      .height(28)
      .padding({ left: 10, right: 10 })
      .backgroundColor(this.tool === 'select' && this.selectionKind === kind ? COLOR_SELECT_ACCENT : '#15443f')
      .borderRadius(7)
      .onClick(() => {
        this.selectionKind = kind;
        this.selectTool('select');
      })
  }

  @Builder
  SelectModeChip(label: string, mode: string) {
    Text(label)
      .fontSize(10)
      .fontColor(this.selectionMode === mode ? '#062a26' : '#8ee9df')
      .height(24)
      .padding({ left: 10, right: 10 })
      .backgroundColor(this.selectionMode === mode ? COLOR_SELECT_ACCENT : '#103a36')
      .borderRadius(6)
      .onClick(() => {
        this.selectionMode = mode;
      })
  }

  @Builder
  SelectAction(label: string, kind: string) {
    Text(label)
      .fontSize(11)
      .fontColor('#bff5ee')
      .height(28)
      .padding({ left: 12, right: 12 })
      .backgroundColor('#15443f')
      .borderRadius(7)
      .onClick(() => {
        this.runSelect(kind);
      })
  }

  @Builder
  SelectCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_SELECT_ACCENT)
          .borderRadius(2)
        Text('选区')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#d9fff9')
        Text(this.tool === 'select' ? '拖拽创建选区' : '选择工具后拖拽')
          .fontSize(10)
          .fontColor('#6fb8ae')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      Row({ space: 6 }) {
        this.SelectChip('矩形', 'rect')
        this.SelectChip('椭圆', 'ellipse')
        this.SelectChip('套索', 'lasso')
        this.SelectChip('魔棒', 'wand')
        this.SelectChip('选区笔', 'brush')
      }
      .width('100%')

      Row({ space: 6 }) {
        this.SelectModeChip('新建', 'replace')
        this.SelectModeChip('相加', 'add')
        this.SelectModeChip('减去', 'subtract')
        this.SelectModeChip('交集', 'intersect')
        this.SelectModeChip('异或', 'xor')
      }
      .width('100%')
      .margin({ top: 6 })

      Row({ space: 8 }) {
        Text('羽化')
          .fontSize(11)
          .fontColor('#8ee9df')
          .width(40)
        Slider({ value: this.selectionFeather, min: 0, max: 100, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.selectionFeather = value;
          })
        Text(Math.round(this.selectionFeather) + 'px')
          .fontSize(11)
          .fontColor('#8ee9df')
          .width(38)
      }
      .width('100%')
      .margin({ top: 6 })

      // 选区笔（对标上游 Selection Brush）：直径 / 硬度 / 不透明度；配合「相加/减去」使用。
      if (this.selectionKind === 'brush') {
        Row({ space: 8 }) {
          Text('笔径')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(40)
          Slider({ value: this.selectionBrushSize, min: 1, max: 500, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.selectionBrushSize = value;
            })
          Text(Math.round(this.selectionBrushSize) + 'px')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(38)
        }
        .width('100%')
        .margin({ top: 6 })

        Row({ space: 8 }) {
          Text('硬度')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(40)
          Slider({ value: this.selectionBrushHardness, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.selectionBrushHardness = value;
            })
          Text(Math.round(this.selectionBrushHardness) + '%')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(38)
        }
        .width('100%')
        .margin({ top: 6 })

        Row({ space: 8 }) {
          Text('不透明')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(52)
          Slider({ value: this.selectionBrushOpacity, min: 1, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.selectionBrushOpacity = value;
            })
          Text(Math.round(this.selectionBrushOpacity) + '%')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(38)
        }
        .width('100%')
        .margin({ top: 6 })
      }

      // CMP-SELECT@1：Expand/Contract/Border 共享 amount（对标 Compositor 1.6.4）。
      Row({ space: 8 }) {
        Text('数量')
          .fontSize(11)
          .fontColor('#8ee9df')
          .width(40)
        Slider({ value: this.selectionMorphAmount, min: 1, max: 100, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.selectionMorphAmount = value;
          })
        Text(Math.round(this.selectionMorphAmount) + 'px')
          .fontSize(11)
          .fontColor('#8ee9df')
          .width(38)
      }
      .width('100%')
      .margin({ top: 6 })

      Row({ space: 8 }) {
        Button('扩展')
          .fontSize(11)
          .height(28)
          .layoutWeight(1)
          .backgroundColor('#1e6b62')
          .fontColor('#e2fff9')
          .borderRadius(7)
          .onClick(() => { this.applySelectionMorph('expand'); })
        Button('收缩')
          .fontSize(11)
          .height(28)
          .layoutWeight(1)
          .backgroundColor('#1e6b62')
          .fontColor('#e2fff9')
          .borderRadius(7)
          .onClick(() => { this.applySelectionMorph('contract'); })
        Button('边界')
          .fontSize(11)
          .height(28)
          .layoutWeight(1)
          .backgroundColor('#1e6b62')
          .fontColor('#e2fff9')
          .borderRadius(7)
          .onClick(() => { this.applySelectionMorph('border'); })
      }
      .width('100%')
      .margin({ top: 6 })

      if (this.selectionKind === 'wand' && this.tool === 'select') {
        Row({ space: 8 }) {
          Text('容差')
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(40)
          Slider({ value: this.wandTolerance, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.wandTolerance = value;
            })
          Text(Math.round(this.wandTolerance).toString())
            .fontSize(11)
            .fontColor('#8ee9df')
            .width(34)
        }
        .width('100%')
        .margin({ top: 6 })
      }

      Row({ space: 6 }) {
        this.SelectAction('全选', 'all')
        this.SelectAction('取消', 'none')
        this.SelectAction('反选', 'invert')
        Button('内容识别填充')
          .fontSize(10)
          .height(28)
          .padding({ left: 8, right: 8 })
          .backgroundColor(this.selectionActive && this.canFilter() ? COLOR_SELECT_ACCENT : FX_GROUP_BG)
          .fontColor(this.selectionActive && this.canFilter() ? '#0b1220' : FX_DISABLED)
          .borderRadius(6)
          .enabled(this.selectionActive && this.canFilter() && !this.busy)
          .onClick(() => {
            this.contentAwareFill();
          })
      }
      .width('100%')
      .margin({ top: 8 })
      Row({ space: 6 }) {
        Button(this.cafBrushMode ? '退出笔刷' : '采样笔刷')
          .fontSize(10)
          .height(28)
          .padding({ left: 8, right: 8 })
          .backgroundColor(this.cafBrushMode ? COLOR_SELECT_ACCENT : FX_GROUP_BG)
          .fontColor(this.cafBrushMode ? '#0b1220' : FX_DISABLED)
          .borderRadius(6)
          .enabled(this.selectionActive && this.canFilter() && !this.busy)
          .onClick(() => {
            this.toggleCafBrush();
          })
        Button(this.cafBrushAdd ? '加采样' : '减采样')
          .fontSize(10)
          .height(28)
          .padding({ left: 8, right: 8 })
          .backgroundColor(FX_GROUP_BG)
          .fontColor(this.cafBrushMode ? FX_TEXT : FX_DISABLED)
          .borderRadius(6)
          .enabled(this.cafBrushMode)
          .onClick(() => {
            this.cafBrushAdd = !this.cafBrushAdd;
          })
        Button('清除采样')
          .fontSize(10)
          .height(28)
          .padding({ left: 8, right: 8 })
          .backgroundColor(FX_GROUP_BG)
          .fontColor(this.cafStrokes.length > 0 ? FX_TEXT : FX_DISABLED)
          .borderRadius(6)
          .enabled(this.cafStrokes.length > 0)
          .onClick(() => {
            this.clearCafStrokes();
          })
      }
      .width('100%')
      if (this.cafBrushMode) {
        Row({ space: 8 }) {
          Text('笔刷').fontSize(9).fontColor(FX_TEXT_MUTED).width(30)
          Slider({ value: this.cafBrushSize, min: 4, max: 300, step: 1 })
            .layoutWeight(1)
            .onChange((value: number) => {
              this.cafBrushSize = value;
            })
          Text(Math.round(this.cafBrushSize).toString()).fontSize(9).fontColor(FX_TEXT_MUTED).width(34)
        }
        .width('100%')
      }

      Text(this.selectionActive ? '选区 ' + Math.abs(this.selX1 - this.selX0) + ' × ' + Math.abs(this.selY1 - this.selY0) + ' px · 画笔与滤镜仅作用于选区内' : '未选择区域：效果作用于整幅图像')
        .fontSize(10)
        .fontColor('#6fb8ae')
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_SELECT_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_SELECT_ACCENT })
  }

  @Builder
  FilterGroupChip(group: string) {
    Text(group)
      .fontSize(10)
      .fontColor(this.filterGroup === group ? '#2a0b18' : '#f7b7d2')
      .height(26)
      .padding({ left: 7, right: 7 })
      .backgroundColor(this.filterGroup === group ? COLOR_FILTER_ACCENT : '#4a1a30')
      .borderRadius(6)
      .onClick(() => {
        this.selectFilterGroup(group);
      })
  }

  @Builder
  FilterChip(def: FilterDef) {
    Text((this.filterManageMode && this.isFilterHidden(def.id) ? '隐藏·' : '') + def.label)
      .fontSize(10)
      .fontColor(this.filterManageMode
        ? (this.isFilterHidden(def.id) ? '#9d6b80' : '#f7b7d2')
        : (this.filterKind === def.id ? '#2a0b18' : '#f7b7d2'))
      .height(26)
      .padding({ left: 8, right: 8 })
      .backgroundColor(this.filterManageMode
        ? (this.isFilterHidden(def.id) ? '#2a1a22' : '#4a1a30')
        : (this.filterKind === def.id ? COLOR_FILTER_ACCENT : '#4a1a30'))
      .borderRadius(6)
      .onClick(() => {
        if (this.filterManageMode) {
          this.toggleFilterHidden(def.id);
        } else {
          this.filterKind = def.id;
        }
      })
  }

  @Builder
  FilterParam(param: FilterParamDef) {
    Row({ space: 8 }) {
      Text(param.label)
        .fontSize(10)
        .fontColor('#f0a8c6')
        .width(52)
      Slider({
        value: wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param)).viewValue,
        min: wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param)).viewMin,
        max: wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param)).viewMax,
        step: 1
      })
        .layoutWeight(1)
        .focusable(true)
        .onKeyEvent((event: KeyEvent) => {
          if (event.type !== KeyType.Down) {
            return false;
          }
          if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
            this.stepFilterParam(param, -1);
            return true;
          }
          if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
            this.stepFilterParam(param, 1);
            return true;
          }
          return false;
        })
        .onChange((value: number, mode: SliderChangeMode) => {
          this.filterBeginHistory(mode);
          this.setFilterParam(param, wholeStepValue(value,
            wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param)).scale));
          this.filterEndHistory(mode);
        })
      Text(wholeStepDomain(param.min, param.max, param.step, this.filterParamValue(param)).text)
        .fontSize(10)
        .fontColor('#f0a8c6')
        .width(46)
    }
    .width('100%')
    .margin({ top: 6 })
  }

  @Builder
  GalleryCategoryChip(category: string) {
    Text(category)
      .fontSize(10)
      .fontColor(this.galleryCategory === category ? '#2a0b18' : '#f7b7d2')
      .height(26)
      .padding({ left: 7, right: 7 })
      .backgroundColor(this.galleryCategory === category ? COLOR_FILTER_ACCENT : '#4a1a30')
      .borderRadius(6)
      .onClick(() => {
        this.selectGalleryCategory(category);
      })
  }

  @Builder
  GalleryPresetChip(preset: GalleryPresetDef) {
    Text(preset.label)
      .fontSize(10)
      .fontColor(this.galleryKind === preset.id ? '#2a0b18' : '#f7b7d2')
      .height(26)
      .padding({ left: 8, right: 8 })
      .backgroundColor(this.galleryKind === preset.id ? COLOR_FILTER_ACCENT : '#4a1a30')
      .borderRadius(6)
      .onClick(() => {
        this.galleryKind = preset.id;
      })
  }

  @Builder
  GalleryParam(param: GalleryParamDef) {
    Row({ space: 8 }) {
      Text(param.label)
        .fontSize(10)
        .fontColor('#f0a8c6')
        .width(52)
      Slider({
        value: wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param)).viewValue,
        min: wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param)).viewMin,
        max: wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param)).viewMax,
        step: 1
      })
        .layoutWeight(1)
        .focusable(true)
        .onKeyEvent((event: KeyEvent) => {
          if (event.type !== KeyType.Down) {
            return false;
          }
          if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
            this.stepGalleryParam(param, -1);
            return true;
          }
          if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
            this.stepGalleryParam(param, 1);
            return true;
          }
          return false;
        })
        .onChange((value: number, _mode: SliderChangeMode) => {
          this.setGalleryParam(param, wholeStepValue(value,
            wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param)).scale));
        })
      Text(param.choices.length > 0 ? this.galleryParamText(param) :
        wholeStepDomain(param.min, param.max, param.step, this.galleryParamValue(param)).text)
        .fontSize(10)
        .fontColor('#f0a8c6')
        .width(46)
    }
    .width('100%')
    .margin({ top: 6 })
  }

  @Builder
  FilterCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_FILTER_ACCENT)
          .borderRadius(2)
        Text('滤镜')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ffe4f0')
        Text((this.filterKind === 'filterGallery' ? '画廊 47 预设 · ' : (this.visibleFilterCount() + ' 种 · ')) + this.filterLabel())
          .fontSize(10)
          .fontColor('#c98aa8')
          .layoutWeight(1)
        Button(this.filterManageMode ? '完成' : '管理')
          .fontSize(10)
          .height(24)
          .padding({ left: 10, right: 10 })
          .backgroundColor(this.filterManageMode ? COLOR_FILTER_ACCENT : '#4a1a30')
          .fontColor(this.filterManageMode ? '#2a0b18' : '#f7b7d2')
          .borderRadius(6)
          .onClick(() => {
            this.toggleFilterManageMode();
          })
      }
      .width('100%')
      .margin({ bottom: 10 })

      if (this.filterManageMode) {
        Row({ space: 8 }) {
          Text('点按滤镜隐藏或恢复；隐藏后不在列表展示')
            .fontSize(9)
            .fontColor('#c98aa8')
            .layoutWeight(1)
          Button('全部显示')
            .fontSize(10)
            .height(24)
            .padding({ left: 8, right: 8 })
            .backgroundColor('#4a1a30')
            .fontColor(this.hiddenFilterIds.length > 0 ? '#ffe4f0' : '#9d6b80')
            .borderRadius(6)
            .enabled(this.hiddenFilterIds.length > 0)
            .onClick(() => {
              this.resetHiddenFilters();
            })
        }
        .width('100%')
        .margin({ bottom: 6 })
      }

      // 1.3.2：六组分类，组内滤镜芯片可滚动，避免旧版固定 10 个按钮的天花板。
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.filterGroupList(), (group: string) => {
          this.FilterGroupChip(group)
        }, (group: string) => group)
      }
      .width('100%')

      Scroll() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.filterGroupFilters(this.filterGroup), (def: FilterDef) => {
            this.FilterChip(def)
          }, (def: FilterDef) => def.id)
        }
        .width('100%')
      }
      .height(96)
      .margin({ top: 6 })
      .scrollBar(BarState.Off)

      ForEach(this.currentFilterDef().params, (param: FilterParamDef) => {
        this.FilterParam(param)
      }, (param: FilterParamDef) => param.key + '|' + this.filterParamValue(param))

      // CMP-CAMERA-RAW@1（Compositor 2.2.1）：Camera Raw 预设，保存当前滑杆值并可一键套用。
      if (this.filterKind === 'cameraRaw') {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text('预设')
              .fontSize(11)
              .fontColor('#ffe4f0')
              .fontWeight(FontWeight.Medium)
            if (this.cameraRawPresetRenaming.length > 0) {
              Text('正在重命名：' + this.cameraRawPresetRenaming)
                .fontSize(9)
                .fontColor('#f0a8c6')
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('取消')
                .fontSize(9)
                .fontColor('#ff8b8b')
                .height(20)
                .padding({ left: 8, right: 8 })
                .backgroundColor('#3a2026')
                .borderRadius(5)
                .onClick(() => { this.cameraRawRenameCancel(); })
            } else {
              Text('保存当前显影参数，跨项目复用')
                .fontSize(9)
                .fontColor('#c98aa8')
                .layoutWeight(1)
            }
          }
          .width('100%')

          Row({ space: 6 }) {
            TextInput({ placeholder: '预设名称（1–64 字符）', text: this.cameraRawPresetName })
              .fontSize(10)
              .height(28)
              .layoutWeight(1)
              .onChange((value: string) => {
                this.cameraRawPresetName = value;
                this.cameraRawPresetError = '';
              })
            Text(this.cameraRawPresetRenaming.length > 0 ? '改名' : '保存')
              .fontSize(10)
              .fontColor('#2a0b18')
              .height(28)
              .padding({ left: 10, right: 10 })
              .backgroundColor(COLOR_FILTER_ACCENT)
              .borderRadius(5)
              .onClick(() => { this.cameraRawSavePreset(); })
          }
          .width('100%')

          if (this.cameraRawPresetError.length > 0) {
            Text(this.cameraRawPresetError)
              .fontSize(9)
              .fontColor('#ff8b8b')
              .width('100%')
          }

          if (this.cameraRawPresets.length === 0) {
            Text('暂无预设：调好参数后点保存')
              .fontSize(9)
              .fontColor('#a97189')
              .width('100%')
          } else {
            ForEach(this.cameraRawPresets, (preset: FilterPreset) => {
              Row({ space: 6 }) {
                Text(preset.name)
                  .fontSize(10)
                  .fontColor('#ffe4f0')
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text('套用')
                  .fontSize(9)
                  .fontColor('#2a0b18')
                  .height(20)
                  .padding({ left: 8, right: 8 })
                  .backgroundColor(COLOR_FILTER_ACCENT)
                  .borderRadius(5)
                  .onClick(() => { this.cameraRawApplyPreset(preset); })
                Text('改名')
                  .fontSize(9)
                  .fontColor('#f0a8c6')
                  .height(20)
                  .padding({ left: 8, right: 8 })
                  .backgroundColor('#4a1a30')
                  .borderRadius(5)
                  .onClick(() => { this.cameraRawRenameStart(preset.name); })
                Text('删除')
                  .fontSize(9)
                  .fontColor('#ff8b8b')
                  .height(20)
                  .padding({ left: 8, right: 8 })
                  .backgroundColor('#3a2026')
                  .borderRadius(5)
                  .onClick(() => { this.cameraRawDeletePreset(preset.name); })
              }
              .width('100%')
            }, (preset: FilterPreset) => 'camera-raw-preset-' + preset.name)
          }
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#3a1628')
        .borderRadius(8)
        .margin({ top: 8 })
      }

      // CMP-193@2/@3：中心十字定位 + 面板局部撤销/重做（对标 Compositor 1.9.3）。
      Row({ space: 8 }) {
        if (this.filterSupportsCenter()) {
          Button(this.filterPickCenter ? '取消十字定位' : '十字定位中心')
            .fontSize(10)
            .height(26)
            .layoutWeight(1)
            .backgroundColor(this.filterPickCenter ? COLOR_FILTER_ACCENT : '#4a1a30')
            .fontColor(this.filterPickCenter ? '#2a0b18' : '#f0a8c6')
            .borderRadius(6)
            .onClick(() => { this.toggleFilterPickCenter(); })
        }
        Button('↶ 撤销参数')
          .fontSize(10)
          .height(26)
          .layoutWeight(1)
          .backgroundColor('#4a1a30')
          .fontColor(this.filterUndoCount > 0 ? '#ffe4f0' : '#9d6b80')
          .borderRadius(6)
          .enabled(this.filterUndoCount > 0)
          .onClick(() => { this.filterUndo(); })
        Button('↷ 重做参数')
          .fontSize(10)
          .height(26)
          .layoutWeight(1)
          .backgroundColor('#4a1a30')
          .fontColor(this.filterRedoCount > 0 ? '#ffe4f0' : '#9d6b80')
          .borderRadius(6)
          .enabled(this.filterRedoCount > 0)
          .onClick(() => { this.filterRedo(); })
      }
      .width('100%')
      .margin({ top: 8 })

      if (this.filterKind === 'filterGallery') {
        // 47 种 Filter Gallery 预设：两层芯片（分类 → 预设）+ 预设自己的参数滑杆。
        Column() {
          Text('画廊分类').fontSize(10).fontColor('#f0a8c6').margin({ top: 6 })
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(GALLERY_CATEGORIES, (category: string) => {
              this.GalleryCategoryChip(category)
            }, (category: string) => category)
          }
          .width('100%')

          Scroll() {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(galleryPresetsInCategory(this.galleryCategory), (preset: GalleryPresetDef) => {
                this.GalleryPresetChip(preset)
              }, (preset: GalleryPresetDef) => preset.id)
            }
            .width('100%')
          }
          .height(96)
          .margin({ top: 6 })
          .scrollBar(BarState.Off)

          ForEach(this.currentGalleryPreset().params, (param: GalleryParamDef) => {
            this.GalleryParam(param)
          }, (param: GalleryParamDef) => param.key + '|' + this.galleryParamValue(param))

          Text('共 47 种画廊预设 · 当前：' + this.currentGalleryPreset().label)
            .fontSize(10)
            .fontColor('#a97189')
            .margin({ top: 8 })
        }
        .width('100%')
      } else if (this.currentFilterDef().params.length === 0) {
        Text('该滤镜使用经过验证的默认参数，直接应用即可')
          .fontSize(10)
          .fontColor('#a97189')
          .margin({ top: 8 })
      }

      if (this.activeFilterJobId !== 0) {
        Column() {
          Row() {
            Text(this.filterRunningLabel)
              .fontSize(12)
              .fontColor(COLOR_FILTER_ACCENT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Button(this.filterCancelRequested ? '取消中…' : '取消滤镜')
              .fontSize(11)
              .height(32)
              .width(88)
              .padding(0)
              .backgroundColor('#4a1a30')
              .fontColor('#f0a8c6')
              .borderRadius(8)
              .enabled(!this.filterCancelRequested)
              .onClick(() => {
                this.cancelFilter();
              })
          }
          .width('100%')

          Text(this.filterProgress < 0 ? '正在准备…' :
            '进度 ' + Math.round(this.filterProgress * 100) + '% · 取消不会写入历史')
            .fontSize(10)
            .fontColor('#c98aa8')
            .margin({ top: 6 })
        }
        .width('100%')
        .margin({ top: 10 })
      } else {
        Button('应用滤镜')
          .fontSize(13)
          .height(34)
          .width('100%')
          .backgroundColor(this.canFilter() ? COLOR_FILTER_ACCENT : '#4a1a30')
          .fontColor(this.canFilter() ? '#2a0b18' : '#9d6b80')
          .borderRadius(9)
          .enabled(this.canFilter() && !this.busy)
          .margin({ top: 10 })
          .onClick(() => {
            this.applyFilter();
          })
      }

      Text(this.selectedLayerId === 0 ? '请先在图层列表选择一个像素图层' : '破坏性滤镜，可用撤销恢复；有选区时只作用于选区内')
        .fontSize(10)
        .fontColor('#c98aa8')
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_FILTER_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_FILTER_ACCENT })
  }

  @Builder
  ShapeChip(label: string, kind: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.tool === 'shape' && this.shapeKind === kind ? '#eef0ff' : '#b8bcff')
      .height(28)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.tool === 'shape' && this.shapeKind === kind ? COLOR_SHAPE_ACCENT : '#2a2a5c')
      .borderRadius(7)
      .onClick(() => {
        this.shapeKind = kind;
        this.selectTool('shape');
      })
  }

  @Builder
  ShapeColorDot(color: string, target: string) {
    Column()
      .width(22)
      .height(22)
      .backgroundColor(color)
      .borderRadius(11)
      .border({
        width: (target === 'fill' ? this.shapeFillColor : this.shapeStrokeColor) === color ? 2 : 0,
        color: '#c7d2fe'
      })
      .onClick(() => {
        if (target === 'fill') {
          this.shapeFillColor = color;
        } else {
          this.shapeStrokeColor = color;
        }
      })
  }

  @Builder
  ShapeCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_SHAPE_ACCENT)
          .borderRadius(2)
        Text('形状')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#eef0ff')
        Text(this.shapeLabel())
          .fontSize(10)
          .fontColor('#9da4e8')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      Row({ space: 6 }) {
        this.ShapeChip('矩形', 'rect')
        this.ShapeChip('椭圆', 'ellipse')
        this.ShapeChip('直线', 'line')
        Text('钢笔')
          .fontSize(11)
          .fontColor(this.tool === 'pen' ? '#0d1a14' : '#94a3b8')
          .height(28)
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.tool === 'pen' ? COLOR_SHAPE_ACCENT : '#22352b')
          .borderRadius(7)
          .onClick(() => {
            // BUGFIX(PEN-BUILD@1)：与「按点构建」统一走 selectTool，取消其他工具草稿。
            this.selectTool('pen');
            this.penStart(this.docId);
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('填充')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(40)
        ForEach(BRUSH_COLORS, (color: string) => {
          this.ShapeColorDot(color, 'fill')
        }, (color: string) => 'fill-' + color)
      }
      .width('100%')
      .margin({ top: 8 })

      Row({ space: 8 }) {
        Text('透明度')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(46)
        Slider({ value: this.shapeFillOpacity, min: 0, max: 100, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.shapeFillOpacity = value;
          })
        Text(Math.round(this.shapeFillOpacity) + '%')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(38)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('描边')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(40)
        ForEach(BRUSH_COLORS, (color: string) => {
          this.ShapeColorDot(color, 'stroke')
        }, (color: string) => 'stroke-' + color)
      }
      .width('100%')
      .margin({ top: 4 })

      Row({ space: 8 }) {
        Text('描边宽')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(46)
        Slider({ value: this.shapeStrokeWidth, min: 0, max: 50, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.shapeStrokeWidth = value;
          })
        Text(Math.round(this.shapeStrokeWidth) + 'px')
          .fontSize(11)
          .fontColor('#b8bcff')
          .width(38)
      }
      .width('100%')

      if (this.shapeKind === 'rect') {
        Row({ space: 8 }) {
          Text('圆角')
            .fontSize(11)
            .fontColor('#b8bcff')
            .width(40)
          Slider({ value: this.shapeRadius, min: 0, max: 200, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.shapeRadius = value;
            })
          Text(Math.round(this.shapeRadius) + 'px')
            .fontSize(11)
            .fontColor('#b8bcff')
            .width(38)
        }
        .width('100%')
      }

      if (this.shapeKind === 'line') {
        Row({ space: 8 }) {
          Text('线宽')
            .fontSize(11)
            .fontColor('#b8bcff')
            .width(40)
          Slider({ value: this.shapeLineWidth, min: 1, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.shapeLineWidth = value;
            })
          Text(Math.round(this.shapeLineWidth) + 'px')
            .fontSize(11)
            .fontColor('#b8bcff')
            .width(38)
        }
        .width('100%')
      }

      Text(this.tool === 'shape' ? '在画布拖拽即可创建形状图层' : '选择上方形状后，在画布拖拽创建')
        .fontSize(10)
        .fontColor('#8f97dd')
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_SHAPE_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_SHAPE_ACCENT })
  }

  @Builder
  TypeCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_TYPE_ACCENT)
          .borderRadius(2)
        Text('文字')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#efffe0')
        Text(this.textFontReady ? '系统字体' : '内置字体')
          .fontSize(10)
          .fontColor('#a9c98a')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      TextInput({ placeholder: '输入文字', text: this.textContent })
        .fontSize(13)
        .fontColor('#f4ffe8')
        .placeholderColor('#7e9a63')
        .backgroundColor('#243318')
        .borderRadius(8)
        .height(38)
        .onChange((value: string) => {
          this.textContent = value;
        })

      Row({ space: 8 }) {
        Text('字号')
          .fontSize(11)
          .fontColor('#c6e3a3')
          .width(40)
        Slider({ value: this.textSize, min: 8, max: 400, step: 1 })
          .layoutWeight(1)
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.textSize = value;
          })
        Text(Math.round(this.textSize) + 'pt')
          .fontSize(11)
          .fontColor('#c6e3a3')
          .width(40)
      }
      .width('100%')
      .margin({ top: 8 })

      Row({ space: 8 }) {
        Text('颜色')
          .fontSize(11)
          .fontColor('#c6e3a3')
          .width(40)
        ForEach(BRUSH_COLORS, (color: string) => {
          Column()
            .width(22)
            .height(22)
            .backgroundColor(color)
            .borderRadius(11)
            .border({ width: this.textColor === color ? 2 : 0, color: '#d9f99d' })
            .onClick(() => {
              this.textColor = color;
            })
        }, (color: string) => 'text-' + color)
      }
      .width('100%')
      .margin({ top: 4 })

      Text(this.tool === 'text' ? '点击画布放置文字（点击点为基线起点）' : '点击下方按钮启用文字工具')
        .fontSize(10)
        .fontColor('#8fb26b')
        .margin({ top: 8 })

      Button('文字工具')
        .fontSize(13)
        .height(34)
        .width('100%')
        .backgroundColor(this.tool === 'text' ? COLOR_TYPE_ACCENT : '#2f3d12')
        .fontColor(this.tool === 'text' ? '#121a08' : '#a9c98a')
        .borderRadius(9)
        .margin({ top: 8 })
        .onClick(() => {
          this.selectTool('text');
        })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_TYPE_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_TYPE_ACCENT })
  }

  @Builder
  StickerChip(def: StickerDef) {
    Column({ space: 2 }) {
      Text(def.glyph)
        .fontSize(20)
        .fontColor('#ffd1e6')
      Text(def.label)
        .fontSize(9)
        .fontColor('#e7b8cc')
    }
    .width(52)
    .height(48)
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#3b2433')
    .borderRadius(9)
    .margin({ right: 6, bottom: 6 })
    .onClick(() => {
      this.addSticker(def.id);
    })
  }

  @Builder
  StickerCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_STICKER_ACCENT)
          .borderRadius(2)
        Text('贴纸')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ffe4ef')
        Text('矢量 · 缩放不糊')
          .fontSize(10)
          .fontColor('#c98fa8')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 8 })

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.stickerCatalog(), (def: StickerDef) => {
          this.StickerChip(def)
        }, (def: StickerDef) => def.id)
      }
      .width('100%')

      Text('点击添加为矢量图层，再用「变换」调整位置/大小/角度')
        .fontSize(9)
        .fontColor('#b07d93')
        .margin({ top: 2 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_STICKER_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_STICKER_ACCENT })
  }

  @Builder
  CollageTemplateChip(def: CollageTemplate) {
    Text(def.label)
      .fontSize(10)
      .fontColor(this.collageTemplate === def.id ? '#061a24' : '#9fd8ef')
      .height(26)
      .padding({ left: 9, right: 9 })
      .backgroundColor(this.collageTemplate === def.id ? COLOR_COLLAGE_ACCENT : '#223641')
      .borderRadius(7)
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        if (!this.busy) {
          this.collageTemplate = def.id;
        }
      })
  }

  @Builder
  CollageCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_COLLAGE_ACCENT)
          .borderRadius(2)
        Text('拼图')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#dcf6ff')
        Text(this.collageTemplateDef().label + ' · 2048²')
          .fontSize(10)
          .fontColor('#7fb8cc')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 8 })

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.collageTemplates(), (def: CollageTemplate) => {
          this.CollageTemplateChip(def)
        }, (def: CollageTemplate) => def.id)
      }
      .width('100%')

      Button(this.busy ? '处理中…' : '选择图片并拼图')
        .fontSize(12)
        .height(32)
        .width('100%')
        .backgroundColor(COLOR_COLLAGE_ACCENT)
        .fontColor('#061a24')
        .borderRadius(8)
        .enabled(!this.busy)
        .margin({ top: 2 })
        .onClick(() => {
          this.createCollage();
        })

      Text('按模板自动裁切填满，白底留缝 · 全程本地')
        .fontSize(9)
        .fontColor('#72a4b8')
        .margin({ top: 6 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_COLLAGE_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_COLLAGE_ACCENT })
  }

  @Builder
  BorderChip(def: BorderPreset) {
    Text(def.label)
      .fontSize(10)
      .fontColor(this.borderColorId === def.id ? '#16220d' : '#b7d69a')
      .height(26)
      .padding({ left: 11, right: 11 })
      .backgroundColor(this.borderColorId === def.id ? COLOR_BORDER_ACCENT : '#2b3a2c')
      .borderRadius(7)
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        this.borderColorId = def.id;
      })
  }

  @Builder
  BorderCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_BORDER_ACCENT)
          .borderRadius(2)
        Text('边框')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#eaffd6')
        Text('矢量描边 · 不损画质')
          .fontSize(10)
          .fontColor('#9fbd8a')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 8 })

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.borderPresets(), (def: BorderPreset) => {
          this.BorderChip(def)
        }, (def: BorderPreset) => def.id)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('宽度').fontSize(11).fontColor('#b7d69a').width(34)
        Slider({ value: this.borderStrokeWidth, min: 8, max: 240, step: 2 })
          .layoutWeight(1)
          .onChange((value: number) => {
            this.borderStrokeWidth = value;
          })
        Text(Math.round(this.borderStrokeWidth).toString()).fontSize(10).fontColor('#b7d69a').width(28)
      }
      .width('100%')
      .margin({ top: 4 })

      Button('添加边框')
        .fontSize(12)
        .height(30)
        .width('100%')
        .backgroundColor(COLOR_BORDER_ACCENT)
        .fontColor('#16220d')
        .borderRadius(8)
        .margin({ top: 6 })
        .onClick(() => {
          this.addBorder();
        })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_BORDER_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_BORDER_ACCENT })
  }

  @Builder
  AdjustmentCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_ADJUST_ACCENT)
          .borderRadius(2)
        Text('调整')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#eee6ff')
        Text(this.adjust.type.length > 0 ? '当前图层' : '新建调整图层')
          .fontSize(10)
          .fontColor('#8d7bb5')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      if (this.adjust.type === 'levels') {
        this.LevelsEditor()
      } else if (this.adjust.type === 'curves') {
        this.CurvesEditor()
      } else if (this.adjust.type === 'brightnessContrast') {
        Row({ space: 8 }) {
          Text('亮度').fontSize(11).fontColor('#b9a9e0').width(52)
          // 引擎 modern_brightness 有效范围 [-150, 150]（tone.rs:144），原 -100..100 偏小。
          Slider({ value: this.adjust.brightness, min: -150, max: 150, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ brightness: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitBrightnessContrast();
              }
            })
          Text(Math.round(this.adjust.brightness).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('对比度').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.contrast, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ contrast: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitBrightnessContrast();
              }
            })
          Text(Math.round(this.adjust.contrast).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'exposure') {
        Row({ space: 8 }) {
          Text('曝光').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.exposure, min: -5, max: 5, step: 0.1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ exposure: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitExposure();
              }
            })
          Text(this.adjust.exposure.toFixed(1)).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('偏移').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.offset, min: -0.5, max: 0.5, step: 0.01 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ offset: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitExposure();
              }
            })
          Text(this.adjust.offset.toFixed(2)).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('伽马').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.gamma, min: 0.2, max: 3, step: 0.01 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ gamma: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitExposure();
              }
            })
          Text(this.adjust.gamma.toFixed(2)).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'vibrance') {
        Row({ space: 8 }) {
          Text('自然饱和').fontSize(11).fontColor('#b9a9e0').width(58)
          Slider({ value: this.adjust.vibrance, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ vibrance: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitVibrance();
              }
            })
          Text(Math.round(this.adjust.vibrance).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('饱和度').fontSize(11).fontColor('#b9a9e0').width(58)
          Slider({ value: this.adjust.saturation, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ saturation: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitVibrance();
              }
            })
          Text(Math.round(this.adjust.saturation).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'hueSaturation') {
        // 对标醒图多通道 HSL：总通道 + 红/黄/绿/青/蓝/洋红，通道参数与引擎 HueRange 对齐。
        Text('作用通道').fontSize(10).fontColor('#b9a9e0').margin({ bottom: 4 })
        Flex({ wrap: FlexWrap.Wrap }) {
          this.HslChannelChip('全部', 0)
          this.HslChannelChip('红', 1)
          this.HslChannelChip('黄', 2)
          this.HslChannelChip('绿', 3)
          this.HslChannelChip('青', 4)
          this.HslChannelChip('蓝', 5)
          this.HslChannelChip('洋红', 6)
        }
        .width('100%')
        Row({ space: 8 }) {
          Text('色相').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.hslFieldValue('hue'), min: -180, max: 180, step: 1 })
            .layoutWeight(1)
            .focusable(true)
            .onKeyEvent((event: KeyEvent) => {
              if (event.type !== KeyType.Down) { return false; }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
                this.stepHslField('hue', -1, -180, 180);
                return true;
              }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
                this.stepHslField('hue', 1, -180, 180);
                return true;
              }
              return false;
            })
            .onChange((value: number, mode: SliderChangeMode) => {
              this.hslBeginHistory(mode);
              this.setHslField('hue', value);
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitHueSaturation();
              }
              this.hslEndHistory(mode);
            })
          Text(Math.round(this.hslFieldValue('hue')).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%').margin({ top: 6 })
        Row({ space: 8 }) {
          Text('饱和度').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.hslFieldValue('saturation'), min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .focusable(true)
            .onKeyEvent((event: KeyEvent) => {
              if (event.type !== KeyType.Down) { return false; }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
                this.stepHslField('saturation', -1, -100, 100);
                return true;
              }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
                this.stepHslField('saturation', 1, -100, 100);
                return true;
              }
              return false;
            })
            .onChange((value: number, mode: SliderChangeMode) => {
              this.hslBeginHistory(mode);
              this.setHslField('saturation', value);
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitHueSaturation();
              }
              this.hslEndHistory(mode);
            })
          Text(Math.round(this.hslFieldValue('saturation')).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('明度').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.hslFieldValue('lightness'), min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .focusable(true)
            .onKeyEvent((event: KeyEvent) => {
              if (event.type !== KeyType.Down) { return false; }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
                this.stepHslField('lightness', -1, -100, 100);
                return true;
              }
              if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT || event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
                this.stepHslField('lightness', 1, -100, 100);
                return true;
              }
              return false;
            })
            .onChange((value: number, mode: SliderChangeMode) => {
              this.hslBeginHistory(mode);
              this.setHslField('lightness', value);
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitHueSaturation();
              }
              this.hslEndHistory(mode);
            })
          Text(Math.round(this.hslFieldValue('lightness')).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Button('↶ 撤销参数')
            .fontSize(10)
            .height(26)
            .layoutWeight(1)
            .backgroundColor('#332a4a')
            .fontColor(this.hslUndoCount > 0 ? '#d7c8ff' : '#6f6488')
            .borderRadius(6)
            .enabled(this.hslUndoCount > 0)
            .onClick(() => { this.hslUndo(); })
          Button('↷ 重做参数')
            .fontSize(10)
            .height(26)
            .layoutWeight(1)
            .backgroundColor('#332a4a')
            .fontColor(this.hslRedoCount > 0 ? '#d7c8ff' : '#6f6488')
            .borderRadius(6)
            .enabled(this.hslRedoCount > 0)
            .onClick(() => { this.hslRedo(); })
        }.width('100%').margin({ top: 8 })
      } else if (this.adjust.type === 'posterize') {
        Row({ space: 8 }) {
          Text('色阶').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.levels, min: 2, max: 64, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ levels: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitPosterize();
              }
            })
          Text(Math.round(this.adjust.levels).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'threshold') {
        Row({ space: 8 }) {
          Text('阈值').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.level, min: 0, max: 1, step: 0.01 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ level: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitThreshold();
              }
            })
          Text(this.adjust.level.toFixed(2)).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'whiteBalance') {
        Row({ space: 8 }) {
          Text('色温').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.temperature ?? 0, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ temperature: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitWhiteBalance();
              }
            })
          Text(Math.round(this.adjust.temperature ?? 0).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('色调').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.tint ?? 0, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ tint: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitWhiteBalance();
              }
            })
          Text(Math.round(this.adjust.tint ?? 0).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'colorBalance') {
        Text('各区间三轴 −100…100，保留明度').fontSize(10).fontColor('#8d7bb5').margin({ bottom: 4 })
        this.ColorBalanceSlider('暗青红', 'shadows', 0)
        this.ColorBalanceSlider('暗洋绿', 'shadows', 1)
        this.ColorBalanceSlider('暗黄蓝', 'shadows', 2)
        this.ColorBalanceSlider('中青红', 'midtones', 0)
        this.ColorBalanceSlider('中洋绿', 'midtones', 1)
        this.ColorBalanceSlider('中黄蓝', 'midtones', 2)
        this.ColorBalanceSlider('亮青红', 'highlights', 0)
        this.ColorBalanceSlider('亮洋绿', 'highlights', 1)
        this.ColorBalanceSlider('亮黄蓝', 'highlights', 2)
      } else if (this.adjust.type === 'vignette') {
        Text('正数压暗边缘，负数提亮；中点越大暗角越向内')
          .fontSize(10).fontColor('#8d7bb5').margin({ bottom: 4 })
        Row({ space: 8 }) {
          Text('数量').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.amount ?? 0, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ amount: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.commitVignette(); }
            })
          Text(Math.round(this.adjust.amount ?? 0).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('中点').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.midpoint ?? 50, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ midpoint: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.commitVignette(); }
            })
          Text(Math.round(this.adjust.midpoint ?? 50).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('圆度').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.roundness ?? 0, min: -100, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ roundness: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.commitVignette(); }
            })
          Text(Math.round(this.adjust.roundness ?? 0).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
        Row({ space: 8 }) {
          Text('羽化').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.feather ?? 50, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ feather: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.commitVignette(); }
            })
          Text(Math.round(this.adjust.feather ?? 50).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'channelMixer') {
        Text('行为输出通道，列为输入贡献，−100…100').fontSize(10).fontColor('#8d7bb5').margin({ bottom: 4 })
        this.ChannelMixerSlider('R→R', 0, 0)
        this.ChannelMixerSlider('G→R', 1, 0)
        this.ChannelMixerSlider('B→R', 2, 0)
        this.ChannelMixerSlider('R→G', 0, 1)
        this.ChannelMixerSlider('G→G', 1, 1)
        this.ChannelMixerSlider('B→G', 2, 1)
        this.ChannelMixerSlider('R→B', 0, 2)
        this.ChannelMixerSlider('G→B', 1, 2)
        this.ChannelMixerSlider('B→B', 2, 2)
      } else if (this.adjust.type === 'photoFilter') {
        this.PhotoFilterColorSlider('色R', 0)
        this.PhotoFilterColorSlider('色G', 1)
        this.PhotoFilterColorSlider('色B', 2)
        Row({ space: 8 }) {
          Text('密度').fontSize(11).fontColor('#b9a9e0').width(52)
          Slider({ value: this.adjust.density ?? 25, min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, mode: SliderChangeMode) => {
              this.adjust = this.adjustWith({ density: value });
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.commitPhotoFilter();
              }
            })
          Text(Math.round(this.adjust.density ?? 25).toString()).fontSize(11).fontColor('#b9a9e0').width(34)
        }.width('100%')
      } else if (this.adjust.type === 'blackWhite') {
        Text('六色相权重 −200…300；染色为灰度重新着色').fontSize(10).fontColor('#8d7bb5').margin({ bottom: 4 })
        this.BlackWhiteSlider('红色', 0)
        this.BlackWhiteSlider('黄色', 1)
        this.BlackWhiteSlider('绿色', 2)
        this.BlackWhiteSlider('青色', 3)
        this.BlackWhiteSlider('蓝色', 4)
        this.BlackWhiteSlider('洋红', 5)
        Row({ space: 8 }) {
          Button(this.adjust.tinted ? '染色：开' : '染色：关')
            .fontSize(11)
            .height(30)
            .fontColor('#ffe9c4')
            .backgroundColor(this.adjust.tinted ? '#6b4da0' : '#3a3348')
            .borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ tinted: !(this.adjust.tinted ?? false) });
              this.commitBlackWhite();
            })
          Button('恢复默认')
            .fontSize(11)
            .height(30)
            .fontColor('#ffe9c4')
            .backgroundColor('#3a3348')
            .borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ weights: [40, 60, 40, 60, 20, 80], tinted: false, tintColor: [0.882, 0.827, 0.702] });
              this.commitBlackWhite();
            })
        }.margin({ top: 4, bottom: 4 })
        if (this.adjust.tinted ?? false) {
          this.TintColorSlider('染色R', 0)
          this.TintColorSlider('染色G', 1)
          this.TintColorSlider('染色B', 2)
        }
      } else if (this.adjust.type === 'gradientMap') {
        Text('按亮度映射为渐变色；预设会替换当前色标').fontSize(10).fontColor('#8d7bb5').margin({ bottom: 4 })
        Flex({ wrap: FlexWrap.Wrap }) {
          Button('黑白').fontSize(11).height(30).borderRadius(8).margin({ right: 6, bottom: 6 }).onClick(() => { this.applyGradientPreset('mono'); })
          Button('棕褐').fontSize(11).height(30).borderRadius(8).margin({ right: 6, bottom: 6 }).onClick(() => { this.applyGradientPreset('sepia'); })
          Button('冷调').fontSize(11).height(30).borderRadius(8).margin({ right: 6, bottom: 6 }).onClick(() => { this.applyGradientPreset('cool'); })
          Button('暖调').fontSize(11).height(30).borderRadius(8).margin({ right: 6, bottom: 6 }).onClick(() => { this.applyGradientPreset('warm'); })
          Button('红外').fontSize(11).height(30).borderRadius(8).margin({ right: 6, bottom: 6 }).onClick(() => { this.applyGradientPreset('infrared'); })
        }
        Row({ space: 8 }) {
          Button(this.adjust.reverse ? '反向：开' : '反向：关')
            .fontSize(11).height(30).borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ reverse: !(this.adjust.reverse ?? false) });
              this.commitGradientMap();
            })
          Button(this.adjust.dither ? '抖动：开' : '抖动：关')
            .fontSize(11).height(30).borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ dither: !(this.adjust.dither ?? false) });
              this.commitGradientMap();
            })
        }
        Text('色标 ' + this.gradientStops().length + ' 个').fontSize(10).fontColor('#8d7bb5').margin({ top: 4 })
      } else if (this.adjust.type === 'colorLookup') {
        Text((this.adjust.lookupName ?? 'Color Lookup') + ' · ' + (this.adjust.lookupSize ?? 0) + '³').fontSize(11).fontColor('#b9a9e0').margin({ bottom: 4 })
        Flex({ wrap: FlexWrap.Wrap }) {
          this.LookupButton('warm', '暖色')
          this.LookupButton('cool', '冷色')
          this.LookupButton('tealOrange', '青橙')
          this.LookupButton('bleachBypass', '漂白')
          this.LookupButton('fadedFilm', '褪色胶片')
          this.LookupButton('dayForNight', '昼转夜')
          this.LookupButton('monoContrast', '高反差黑白')
          this.LookupButton('crossProcess', '交叉冲印')
        }
        Row({ space: 8 }) {
          Button(this.adjust.lookupTetrahedral ? '插值：四面体' : '插值：三线性')
            .fontSize(11).height(30).borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ lookupTetrahedral: !(this.adjust.lookupTetrahedral ?? false) });
              this.commitColorLookup();
            })
          Button(this.adjust.dither ? '抖动：开' : '抖动：关')
            .fontSize(11).height(30).borderRadius(8)
            .onClick(() => {
              this.adjust = this.adjustWith({ dither: !(this.adjust.dither ?? false) });
              this.commitColorLookup();
            })
        }
      } else if (this.adjust.type === 'invert') {
        Text('该调整已应用，无需额外参数')
          .fontSize(11)
          .fontColor('#8d7bb5')
          .margin({ top: 2, bottom: 6 })
      } else {
        Text('选择下方按钮新建调整图层，或在上方图层列表选中一个调整图层')
          .fontSize(11)
          .fontColor('#8d7bb5')
          .margin({ bottom: 8 })
      }

      Flex({ wrap: FlexWrap.Wrap }) {
        this.AdjustButton('亮度/对比', 'brightnessContrast')
        this.AdjustButton('色阶', 'levels')
        Button('自动色阶')
          .fontSize(11)
          .height(30)
          .fontColor('#ffe9c4')
          .backgroundColor('#50401e')
          .borderRadius(8)
          .margin({ right: 6, bottom: 6 })
          .padding({ left: 10, right: 10 })
          .onClick(() => {
            this.autoLevels();
          })
        this.AdjustButton('曲线', 'curves')
        this.AdjustButton('曝光', 'exposure')
        this.AdjustButton('自然饱和', 'vibrance')
        this.AdjustButton('色相/饱和', 'hueSaturation')
        this.AdjustButton('白平衡', 'whiteBalance')
        this.AdjustButton('色彩平衡', 'colorBalance')
        this.AdjustButton('暗角', 'vignette')
        this.AdjustButton('通道混合器', 'channelMixer')
        this.AdjustButton('照片滤镜', 'photoFilter')
        this.AdjustButton('黑白', 'blackWhite')
        this.AdjustButton('渐变映射', 'gradientMap')
        this.AdjustButton('颜色查找', 'colorLookup')
        this.AdjustButton('反相', 'invert')
        this.AdjustButton('色调分离', 'posterize')
        this.AdjustButton('阈值', 'threshold')
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_ADJUST_CARD)
    .borderRadius(14)
.border({ width: { left: 4 }, color: COLOR_ADJUST_ACCENT })
  }

  // 色阶编辑器（对标 GIMP / Krita）：输入/输出色阶 + 灰度系数，按通道/空间独立保存。
  private levelsFieldValue(field: string): number {
    const c = this.levelsSelectedChannel();
    if (field === 'inBlack') {
      return c.inBlack;
    }
    if (field === 'inWhite') {
      return c.inWhite;
    }
    if (field === 'gamma') {
      return c.gamma;
    }
    if (field === 'outBlack') {
      return c.outBlack;
    }
    return c.outWhite;
  }

  private levelsFieldLabel(field: string): string {
    const c = this.levelsSelectedChannel();
    if (field === 'gamma') {
      return c.gamma.toFixed(2);
    }
    if (field === 'inBlack') {
      return Math.round(c.inBlack * 255).toString();
    }
    if (field === 'inWhite') {
      return Math.round(c.inWhite * 255).toString();
    }
    if (field === 'outBlack') {
      return Math.round(c.outBlack * 255).toString();
    }
    return Math.round(c.outWhite * 255).toString();
  }

  private curveFieldValue(field: string): number {
    const p = this.curvesSelectedPoint();
    if (p === undefined) {
      return 0;
    }
    return field === 'input' ? p.input : p.output;
  }

  private curveFieldLabel(field: string): string {
    const p = this.curvesSelectedPoint();
    if (p === undefined) {
      return '—';
    }
    return Math.round((field === 'input' ? p.input : p.output) * 255).toString();
  }

  @Builder
  LevelsEditor() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        this.ToneSpaceChip('levels', 'RGB', 'rgb')
        this.ToneSpaceChip('levels', 'LAB', 'lab')
        this.ToneSpaceChip('levels', 'CMYK', 'cmyk')
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        if (this.toneChannelAvailable('levels', 0)) {
          this.ToneChannelChip('levels', 0)
        }
        if (this.toneChannelAvailable('levels', 1)) {
          this.ToneChannelChip('levels', 1)
        }
        if (this.toneChannelAvailable('levels', 2)) {
          this.ToneChannelChip('levels', 2)
        }
        if (this.toneChannelAvailable('levels', 3)) {
          this.ToneChannelChip('levels', 3)
        }
        if (this.toneChannelAvailable('levels', 4)) {
          this.ToneChannelChip('levels', 4)
        }
      }
      .width('100%')

      this.LevelsSlider('输入黑', 'inBlack', 0, 1, 0.01)
      this.LevelsSlider('输入白', 'inWhite', 0, 1, 0.01)
      this.LevelsSlider('灰度', 'gamma', 0.1, 10, 0.01)
      this.LevelsSlider('输出黑', 'outBlack', 0, 1, 0.01)
      this.LevelsSlider('输出白', 'outWhite', 0, 1, 0.01)

      Row({ space: 8 }) {
        Button('重置通道')
          .fontSize(10)
          .height(26)
          .padding({ left: 10, right: 10 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .onClick(() => {
            this.resetLevelsChannel();
          })
        Button('全部重置')
          .fontSize(10)
          .height(26)
          .padding({ left: 10, right: 10 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .onClick(() => {
            this.resetLevels();
          })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  LevelsSlider(label: string, field: string, min: number, max: number, step: number) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(10)
        .fontColor('#b9a9e0')
        .width(48)
      Slider({ value: this.levelsFieldValue(field), min: min, max: max, step: step })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.setLevelsValue(field, value);
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitLevels();
          }
        })
      Text(this.levelsFieldLabel(field))
        .fontSize(10)
        .fontColor('#b9a9e0')
        .width(42)
    }
    .width('100%')
  }

  // 曲线编辑器（对标 GIMP / Krita）：240vp 画布点选/加点，选中点用滑块精调。
  @Builder
  CurvesEditor() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        this.ToneSpaceChip('curves', 'RGB', 'rgb')
        this.ToneSpaceChip('curves', 'LAB', 'lab')
        this.ToneSpaceChip('curves', 'CMYK', 'cmyk')
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        if (this.toneChannelAvailable('curves', 0)) {
          this.ToneChannelChip('curves', 0)
        }
        if (this.toneChannelAvailable('curves', 1)) {
          this.ToneChannelChip('curves', 1)
        }
        if (this.toneChannelAvailable('curves', 2)) {
          this.ToneChannelChip('curves', 2)
        }
        if (this.toneChannelAvailable('curves', 3)) {
          this.ToneChannelChip('curves', 3)
        }
        if (this.toneChannelAvailable('curves', 4)) {
          this.ToneChannelChip('curves', 4)
        }
      }
      .width('100%')

      Row() {
        Canvas(this.curveCtx)
          .width(240)
          .height(240)
          .borderRadius(8)
          .onReady(() => {
            this.drawCurveGraph();
          })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down && event.touches.length > 0) {
              this.curveGraphTap(event.touches[0].x, event.touches[0].y);
              this.drawCurveGraph();
            }
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)

      Row({ space: 6 }) {
        Text('点 ' + (this.curvesPointIndex + 1) + '/' + this.curvesSelectedPoints().length)
          .fontSize(10)
          .fontColor('#b9a9e0')
          .width(60)
        Button('+ 点')
          .fontSize(10)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .onClick(() => {
            this.addCurvePoint(0.5, 0.5);
          })
        Button('删除点')
          .fontSize(10)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .enabled(this.curvesSelectedPoints().length > 2)
          .onClick(() => {
            this.removeCurvePoint();
          })
        Button(this.curvesInfo().pencil ? '铅笔 开' : '铅笔 关')
          .fontSize(10)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor(this.curvesInfo().pencil ? '#5b4a86' : '#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .onClick(() => {
            this.setCurvesPencil(!this.curvesInfo().pencil);
          })
      }
      .width('100%')

      this.CurveSlider('输入', 'input')
      this.CurveSlider('输出', 'output')

      Flex({ wrap: FlexWrap.Wrap }) {
        this.CurvePresetButton('增强对比', 'contrast')
        this.CurvePresetButton('提亮', 'lighten')
        this.CurvePresetButton('压暗', 'darken')
        this.CurvePresetButton('褪色', 'fade')
        Button('重置通道')
          .fontSize(10)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .margin({ right: 6, bottom: 6 })
          .onClick(() => {
            this.resetCurveChannel();
          })
        Button('全部重置')
          .fontSize(10)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor('#3a3050')
          .fontColor('#e4d9ff')
          .borderRadius(6)
          .margin({ right: 6, bottom: 6 })
          .onClick(() => {
            this.resetCurves();
          })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  CurveSlider(label: string, field: string) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(10)
        .fontColor('#b9a9e0')
        .width(36)
      Slider({ value: this.curveFieldValue(field), min: 0, max: 1, step: 0.01 })
        .layoutWeight(1)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.setCurveCoordinate(field, value);
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commitCurves();
          }
        })
      Text(this.curveFieldLabel(field))
        .fontSize(10)
        .fontColor('#b9a9e0')
        .width(40)
    }
    .width('100%')
  }

  @Builder
  ToneSpaceChip(kind: string, label: string, space: string) {
    Text(label)
      .fontSize(10)
      .height(24)
      .padding({ left: 8, right: 8 })
      .fontColor(this.toneSpaceSelected(kind) === space ? '#0b1220' : '#b9a9e0')
      .backgroundColor(this.toneSpaceSelected(kind) === space ? '#9f7aea' : '#2b2440')
      .borderRadius(6)
      .onClick(() => {
        if (kind === 'levels') {
          this.setLevelsSpace(space);
        } else {
          this.setCurvesSpace(space);
        }
      })
  }

  @Builder
  ToneChannelChip(kind: string, index: number) {
    Text(this.toneChannelLabel(kind, index))
      .fontSize(10)
      .height(24)
      .padding({ left: 8, right: 8 })
      .fontColor(this.toneChannelSelected(kind, index) ? '#0b1220' : '#b9a9e0')
      .backgroundColor(this.toneChannelSelected(kind, index) ? this.toneChannelColor(kind, index) : '#2b2440')
      .borderRadius(6)
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        if (kind === 'levels') {
          this.setLevelsChannel(index);
        } else {
          this.setCurvesChannel(index);
        }
      })
  }

  @Builder
  CurvePresetButton(label: string, preset: string) {
    Text(label)
      .fontSize(10)
      .height(24)
      .padding({ left: 8, right: 8 })
      .fontColor('#e4d9ff')
      .backgroundColor('#3a3050')
      .borderRadius(6)
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        this.applyCurvePreset(preset);
      })
  }

  @Builder
  HslChannelChip(label: string, index: number) {
    Text(label)
      .fontSize(10)
      .fontColor(this.hslChannel === index ? '#eee6ff' : '#8d7bb5')
      .height(26)
      .padding({ left: 8, right: 8 })
      .backgroundColor(this.hslChannel === index ? '#6b4da0' : '#3a3050')
      .borderRadius(6)
      .margin({ right: 5, bottom: 5 })
      .onClick(() => {
        this.hslChannel = index;
      })
  }

  // 调整图层快捷按钮
  @Builder
  AdjustButton(label: string, kind: string) {
    Button(label)
      .fontSize(11)
      .height(30)
      .fontColor('#e4d9ff')
      .backgroundColor('#3a3050')
      .borderRadius(8)
      .margin({ right: 6, bottom: 6 })
      .padding({ left: 10, right: 10 })
      .onClick(() => {
        this.addAdjustment(kind);
      })
  }

  @Builder
  PenCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor('#6366f1')
          .borderRadius(2)
        Text('钢笔')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#cbd5e1')
        Text('路径/线段')
          .fontSize(10)
          .fontColor('#94a3b8')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })
      Row({ space: 8 }) {
        Text('按点构建')
          .fontSize(11)
          .fontColor(this.tool === 'pan' ? '#64748b' : '#334155')
          .margin({ right: 4 })
          .onClick(() => {
            // BUGFIX(PEN-BUILD@1)：此前只 penStart 未切 tool，导致画布点击不落锚点、
            // 「路径」提交按钮（要求 tool==='pen'）永远无效。走 selectTool 取消其他草稿。
            if (this.docId !== 0) {
              this.selectTool('pen');
              this.penStart(this.docId);
            }
          })
        Text('路径')
          .fontSize(11)
          .fontColor(this.tool === 'pen' ? '#0d1a14' : '#94a3b8')
          .margin({ right: 4 })
          .onClick(() => {
            if (this.docId !== 0 && this.tool === 'pen') { this.penCommit(this.docId); }
          })
        Button('取消')
          .fontSize(11)
          .height(28)
          .backgroundColor('#475569')
          .fontColor('#e2e8f0')
          .borderRadius(7)
          .onClick(() => {
            this.penCancel();
          })
      }
      .width('100%')
      .margin({ top: 6, bottom: 4 })
      if (this.tool === 'pen') {
        Column({ space: 4 }) {
          Text('点击画布放锚点；拖拽出控制柄；Esc 取消')
            .fontSize(10)
            .fontColor('#64748b')
          Text('当前点数：' + this.penPathKnots.length / 7)
            .fontSize(10)
            .fontColor('#64748b')
        }
        .width('100%')
        .padding({ top: 4, bottom: 4 })
      }
      // D1：路径转选区（对当前选中的矢量图层）。
      Row({ space: 8 }) {
        Button('路径转选区')
          .fontSize(11)
          .height(28)
          .layoutWeight(1)
          .backgroundColor('#3730a3')
          .fontColor('#e0e7ff')
          .enabled(this.docId !== 0 && this.selectedLayerKind() === 'Shape')
          .onClick(() => {
            this.penPathToSelection();
          })
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_LAYER_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_LAYER_ACCENT })
  }

  @Builder
  RecentDocsList() {
    Column({ space: 6 }) {
      // 最近编辑的文档列表（按最近访问排序，最多 5 项）
      ForEach(this.recentFiles, (path: string, index: number) => {
        Row({ space: 8 }) {
          Text('#' + (index + 1))
            .fontSize(11)
            .fontColor('#6f8aa6')
            .width(20)
          Text(this.getShortName(path))
            .fontSize(11)
            .fontColor('#e6f0fa')
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('打开→')
            .fontSize(10)
            .fontColor('#48c78e')
            .onClick(() => {
              // 每项打开自己的路径（此前误调 openRecent，永远只打开第一项）。
              this.saveRecentFile(path);
              this.openFileFromPath(path);
            })
        }
      })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(COLOR_ADJUST_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_ADJUST_ACCENT })
  }

  @Builder
  ExportCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(4)
          .height(18)
          .backgroundColor(COLOR_EXPORT_ACCENT)
          .borderRadius(2)
        Text('导出')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#d8ffe9')
        Text(this.imageSizeLabel())
          .fontSize(10)
          .fontColor('#6f9e86')
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 10 })

      // FMT-EXPORT@1：两行排布六种格式，360vp 宽度下不与「导出文件」按钮挤在一起。
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          ForEach(['png', 'jpeg', 'webp', 'psd'], (format: string) => {
            this.ExportChip(format)
          }, (format: string) => format)
          Blank()
        }
        .width('100%')

        Row({ space: 8 }) {
          ForEach(['tiff', 'psb'], (format: string) => {
            this.ExportChip(format)
          }, (format: string) => format)
          Blank()
          Button('导出文件')
            .fontSize(12)
            .height(30)
            .backgroundColor(COLOR_EXPORT_ACCENT)
            .fontColor('#0d1a14')
            .borderRadius(8)
            .enabled(this.docId !== 0 && !this.busy)
            .onClick(() => {
              this.exportImage();
            })
        }
        .width('100%')
      }

      if (this.exportFormat === 'jpeg' || this.exportFormat === 'webp') {
        Row({ space: 8 }) {
          Text('质量').fontSize(11).fontColor('#9fd8bb').width(40)
          Slider({ value: this.exportQuality, min: 1, max: 100, step: 1 })
            .layoutWeight(1)
            .onChange((value: number, _mode: SliderChangeMode) => {
              this.exportQuality = value;
            })
          Text(this.exportQuality.toString()).fontSize(11).fontColor('#9fd8bb').width(30)
        }
        .width('100%')
        .margin({ top: 8 })
      }

      Row({ space: 4 }) {
        Text('尺寸')
          .fontSize(11)
          .fontColor('#9fd8bb')
          .width(34)
        Flex({ wrap: FlexWrap.Wrap }) {
          this.ExportSizeChip('原始', 0)
          this.ExportSizeChip('2048', 2048)
          this.ExportSizeChip('1080', 1080)
          this.ExportSizeChip('720', 720)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 8 })

      Text(this.exportFormat === 'psd' || this.exportFormat === 'psb' ? 'PSD/PSB 保存文档，仅原尺寸' : this.exportSizeLabel())
        .fontSize(9)
        .fontColor('#6f9e86')
        .margin({ top: 4 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_EXPORT_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_EXPORT_ACCENT })
  }

  @Builder
  HistogramCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor(COLOR_ADJUST_ACCENT)
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.histOpen ? '▾ 直方图' : '▸ 直方图')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#eee6ff')
          Text(this.histData !== undefined ? ('RGB · ' + this.histData.samples + ' px') : 'RGB')
            .fontSize(9)
            .fontColor('#8d7bb5')
        }
        .layoutWeight(1)
        .onClick(() => {
          this.toggleHistogram();
        })
        if (this.histBusy) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color('#9f7aea')
        } else {
          Button('刷新')
            .fontSize(9)
            .height(24)
            .padding({ left: 8, right: 8 })
            .backgroundColor(FX_GROUP_BG)
            .fontColor('#b9a9e0')
            .borderRadius(6)
            .enabled(this.docId !== 0)
            .onClick(() => {
              this.refreshHistogram();
            })
        }
      }
      .width('100%')

      if (this.histOpen) {
        Canvas(this.histCtx)
          .width('100%')
          .height(92)
          .borderRadius(8)
          .margin({ top: 8 })
          .onReady(() => {
            this.drawHistogram();
          })
        Row({ space: 10 }) {
          Text('R').fontSize(9).fontColor('#ff5c5c')
          Text('G').fontSize(9).fontColor('#5cff8c')
          Text('B').fontSize(9).fontColor('#5c9dff')
          if (this.histData !== undefined) {
            Text('暗部 ' + this.histData.shadows.reduce((a: number, b: number) => a + b, 0))
              .fontSize(9)
              .fontColor('#8d7bb5')
            Text('亮部 ' + this.histData.highlights.reduce((a: number, b: number) => a + b, 0))
              .fontSize(9)
              .fontColor('#8d7bb5')
            Text(this.histData.ms + ' ms')
              .fontSize(9)
              .fontColor('#5b6472')
          } else {
            Text(this.histBusy ? '计算中…' : '打开后点「刷新」计算')
              .fontSize(9)
              .fontColor('#5b6472')
          }
        }
        .width('100%')
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_ADJUST_CARD)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: COLOR_ADJUST_ACCENT })
  }

  // 图像信息卡片（GIMP 图像属性 / ImageToolbox 元数据对标）：挂在直方图下。
  @Builder
  InfoRow(label: string, value: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(10)
        .fontColor('#8ba7c4')
        .width(64)
      Text(value)
        .fontSize(10)
        .fontColor('#dcecff')
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .margin({ top: 3 })
  }

  @Builder
  InfoCard() {
    Column() {
      Row({ space: 8 }) {
        Column()
          .width(8)
          .height(16)
          .backgroundColor('#4aa3ff')
          .borderRadius(4)
        Row({ space: 6 }) {
          Text(this.infoOpen ? '▾ 图像信息' : '▸ 图像信息')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#dcecff')
          Text(this.metaData !== undefined
            ? (this.metaData.width + ' × ' + this.metaData.height)
            : '文件 / EXIF')
            .fontSize(9)
            .fontColor('#8ba7c4')
        }
        .layoutWeight(1)
        .onClick(() => {
          this.toggleInfoCard();
        })
        Button('刷新')
          .fontSize(9)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor('#22303f')
          .fontColor('#dcecff')
          .borderRadius(6)
          .enabled(this.docId !== 0)
          .onClick(() => {
            this.refreshMetadata();
          })
      }
      .width('100%')

      if (this.infoOpen) {
        if (this.metaData === undefined) {
          Text(this.docId === 0 ? '打开图片后显示图像信息' : '读取中…')
            .fontSize(9)
            .fontColor('#5b6472')
            .margin({ top: 6 })
        } else {
          Column({ space: 0 }) {
            this.InfoRow('尺寸', this.metaData.width + ' × ' + this.metaData.height + ' px')
            this.InfoRow('色彩模式', this.metaData.mode)
            this.InfoRow('位深', this.metaData.depth)
            this.InfoRow('分辨率', Math.round(this.metaData.resolution).toString() + ' ppi')
            this.InfoRow('图层', this.metaData.layers.toString() + ' 个')
            this.InfoRow('选区', this.metaData.selection ? '有' : '无')
            this.InfoRow('ICC / XMP', (this.metaData.iccBytes > 0
              ? ((this.metaData.iccName.length > 0 ? this.metaData.iccName : 'ICC ' + this.metaData.iccBytes + ' B') +
                (this.metaData.iccManaged ? ' · sRGB 预览' : ' · 原样预览'))
              : 'ICC 无') + ' · ' + (this.metaData.xmp ? 'XMP 有' : 'XMP 无'))
            this.InfoRow('文件', this.metaFormatLabel() + ' · ' + this.metaBytesLabel())
          }
          .width('100%')
          .margin({ top: 6 })

          Text('EXIF 拍摄参数')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor('#8ba7c4')
            .margin({ top: 8 })
          if (this.metaData.exif === undefined) {
            Text('该图片不含 EXIF 拍摄参数')
              .fontSize(9)
              .fontColor('#5b6472')
              .margin({ top: 2 })
          } else {
            Column({ space: 0 }) {
              this.InfoRow('相机', this.exifCameraLabel())
              this.InfoRow('镜头', this.exifLensLabel())
              this.InfoRow('曝光', this.exifExposureLabel() + ' · ' + this.exifApertureLabel())
              this.InfoRow('ISO / 焦距', this.exifIsoLabel() + ' · ' + this.exifFocalLabel())
              this.InfoRow('拍摄时间', this.exifDateLabel())
            }
            .width('100%')
            .margin({ top: 2 })
          }
        }
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor('#182430')
    .borderRadius(14)
    .border({ width: { left: 4 }, color: '#4aa3ff' })
  }

  @Builder
  Panel() {
    Scroll() {
      Column({ space: 12 }) {
        this.LayersCard()
        this.BrushCard()
        this.SelectCard()
        this.FilterCard()
        this.ShapeCard()
        this.PenCard()
        this.TypeCard()
        this.StickerCard()
        this.CollageCard()
        this.BorderCard()
        this.AdjustmentCard()
        this.HistogramCard()
        this.InfoCard()
        if (this.recentFiles.length > 0) {
          this.RecentDocsList()
        }
        this.ExportCard()
        Row() {
          Text('关于 ArtPhoto · v' + this.appVersion + ' · 隐私政策与用户协议')
            .fontSize(11)
            .fontColor('#6f8aa6')
        }
        .width('100%')
        .height(36)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.openLegal();
        })
        // 任务 1.2：App 内隐私状态可视化 — 网络权限：无 / 数据：仅本地内存 / 权限申请：0 项
        Row({ space: 6 }) {
          Text('网络权限：无')
            .fontSize(10)
            .fontColor('#48c78e')
          Text('|')
            .fontSize(10)
            .fontColor('#6f8aa6')
          Text('数据：仅本地内存')
            .fontSize(10)
            .fontColor('#48c78e')
          Text('|')
            .fontSize(10)
            .fontColor('#6f8aa6')
          Text('权限申请：0 项')
            .fontSize(10)
            .fontColor('#48c78e')
        }
        .width('100%')
        .height(24)
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
    .backgroundColor('#111318')
  }


  @Builder
  StatusBar() {
    Row() {
      // 窄屏（<600vp）顶栏文件名被压缩成省略号，这里补显完整文件名；宽屏顶栏已显示，不重复。
      if (this.screenWidth < WIDE_BREAKPOINT_VP && this.info !== undefined) {
        Text(this.info.name)
          .fontSize(11)
          .fontColor(COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '45%' })
          .margin({ right: 10 })
      }
      Text(this.status)
        .fontSize(11)
        .fontColor(COLOR_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.activeFilterJobId !== 0) {
        Text(this.filterProgress < 0 ? '滤镜' : Math.round(this.filterProgress * 100) + '%')
          .fontSize(10)
          .fontColor('#4aa3ff')
          .margin({ right: 4 })
        Button(this.filterCancelRequested ? '取消中' : '取消')
          .fontSize(10)
          .height(22)
          .width(48)
          .padding(0)
          .backgroundColor('#24364b')
          .fontColor('#9bc9ff')
          .borderRadius(6)
          .enabled(!this.filterCancelRequested)
          .onClick(() => {
            this.cancelFilter();
          })
      } else if (this.busy) {
        LoadingProgress()
          .width(16)
          .height(16)
          .color('#4aa3ff')
      }
    }
    .width('100%')
    .height(28)
    .padding({ left: 16, right: 16 })
    .backgroundColor(COLOR_BAR)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        this.TopBar()
        if (this.isWide) {
          Row() {
            Column() {
              this.CanvasPane()
            }
            .layoutWeight(1)
            .height('100%')
            Column() {
              this.Panel()
            }
            .width(this.screenWidth >= LG_BREAKPOINT_VP ? PANEL_WIDTH_LG_VP : PANEL_WIDTH_MD_VP)
            .height('100%')
            .border({ width: { left: 1 }, color: '#232830' })
          }
          .width('100%')
          .layoutWeight(1)
        } else {
          Column() {
            this.CanvasPane()
          }
          .width('100%')
          .layoutWeight(1)
          Column() {
            this.Panel()
          }
          .width('100%')
          .height(330)
          .border({ width: { top: 1 }, color: '#232830' })
        }
        this.StatusBar()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COLOR_ROOT)
      .onAreaChange((oldValue: Area, newValue: Area) => {
        const width = Number(newValue.width);
        this.screenWidth = width;
        this.isWide = width > WIDE_BREAKPOINT_VP;
      })

    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_ROOT)
  }
  private clearWarpPreview(): void {
    this.warpPreviewGeneration++;
    if (this.warpPreviewTimer !== 0) {
      clearTimeout(this.warpPreviewTimer);
      this.warpPreviewTimer = 0;
    }
    const old = this.warpPreviewMap;
    this.warpPreviewMap = undefined;
    if (old !== undefined) {
      this.safeRelease(old);
    }
  }

  /** 拖拽锚点/图钉或调预设时防抖，最后一次参数胜出。 */
  private scheduleWarpPreview(): void {
    if (this.docId === 0 || this.selectedLayerId === 0 || !this.cropMode ||
      (!this.cropWarp && !this.puppetMode)) {
      return;
    }
    if (this.warpPreviewTimer !== 0) {
      clearTimeout(this.warpPreviewTimer);
    }
    this.warpPreviewTimer = setTimeout(() => {
      this.warpPreviewTimer = 0;
      this.refreshWarpPreview();
    }, 120);
  }

  /** 实时变形预览走只读 ABI：在合成缩略图上施加同等变形，不改文档、不进撤销栈。 */
  private async refreshWarpPreview(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0 || !this.cropMode ||
      (!this.cropWarp && !this.puppetMode)) {
      return;
    }
    let params: string = '';
    if (this.cropWarp) {
      if (this.warpStyle !== 'custom') {
        params = JSON.stringify({ kind: 'warp', style: this.warpStyle, bend: this.warpBend, side: 320 });
      } else if (this.warpPoints.length === 32) {
        const corners: number[][] = [];
        for (let i = 0; i < 16; i++) {
          corners.push([this.warpPoints[i * 2], this.warpPoints[i * 2 + 1]]);
        }
        params = JSON.stringify({ kind: 'warp', cols: 3, rows: 3, points: corners, side: 320 });
      }
    } else if (this.puppetPins.length > 0) {
      params = JSON.stringify({
        kind: 'puppet', pins: this.puppetPins, mode: 'normal', density: 'normal', expansion: 2, side: 320
      });
    } else {
      this.clearWarpPreview();
      return;
    }
    if (params.length === 0) {
      return;
    }
    const token = ++this.warpPreviewGeneration;
    try {
      const bytes = await Engine.layerWarpPreview(this.docId, this.selectedLayerId, params);
      if (token !== this.warpPreviewGeneration || !this.cropMode ||
        (!this.cropWarp && !this.puppetMode)) {
        return;
      }
      const view = new DataView(bytes);
      const width = view.getUint32(0, true);
      const height = view.getUint32(4, true);
      if (width === 0 || height === 0) {
        return;
      }
      const options: image.InitializationOptions = {
        size: { width: width, height: height },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL
      };
      const next = await image.createPixelMap(bytes.slice(8), options);
      if (token !== this.warpPreviewGeneration || !this.cropMode ||
        (!this.cropWarp && !this.puppetMode)) {
        this.safeRelease(next);
        return;
      }
      const old = this.warpPreviewMap;
      this.warpPreviewMap = next;
      if (old !== undefined) {
        this.safeRelease(old);
      }
    } catch (err) {
      // 预览失败不打断编辑；提交时由原生 ABI 给出准确错误。
    }
  }

  private clearCutoutPreview(): void {
    this.cutoutPreviewGeneration++;
    if (this.cutoutPreviewTimer !== 0) {
      clearTimeout(this.cutoutPreviewTimer);
      this.cutoutPreviewTimer = 0;
    }
    const old = this.cutoutPreviewMap;
    this.cutoutPreviewMap = undefined;
    if (old !== undefined) {
      old.release();
    }
  }

  /** 滑杆连续拖动时防抖，最后一次参数胜出。 */
  private scheduleCutoutPreview(): void {
    if (this.docId === 0 || this.selectedLayerId === 0 || !this.cutoutMode) {
      return;
    }
    if (this.cutoutPreviewTimer !== 0) {
      clearTimeout(this.cutoutPreviewTimer);
    }
    this.cutoutPreviewTimer = setTimeout(() => {
      this.cutoutPreviewTimer = 0;
      this.refreshCutoutPreview();
    }, 120);
  }

  /** 实时预览走独立 ABI：在文档副本上算蒙版，不改原文档、不进撤销栈。 */
  private async refreshCutoutPreview(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0 || !this.cutoutMode) {
      return;
    }
    const token = ++this.cutoutPreviewGeneration;
    try {
      const png = await Engine.previewCutout(
        this.docId, this.selectedLayerId, this.cutoutSeedX, this.cutoutSeedY,
        this.cutoutTolerance, this.cutoutFeather
      );
      if (token !== this.cutoutPreviewGeneration || !this.cutoutMode) {
        return;
      }
      const source = image.createImageSource(png);
      const next = await source.createPixelMap();
      source.release();
      const old = this.cutoutPreviewMap;
      this.cutoutPreviewMap = next;
      if (old !== undefined) {
        old.release();
      }
      this.status = '抠图预览已更新 · 容差 ' + Math.round(this.cutoutTolerance) + ' / 羽化 ' + Math.round(this.cutoutFeather);
    } catch (err) {
      if (token === this.cutoutPreviewGeneration) {
        this.status = '抠图预览失败：' + this.messageOf(err as Object);
      }
    }
  }

  // 传统抠图处理（M7）
  private async cutoutApply(): Promise<void> {
    if (this.docId === 0 || this.selectedLayerId === 0) return;
    this.clearCutoutPreview();
    this.busy = true;
    this.status = '抠图处理中…';
    try {
      const ok = await Engine.cutout(
        this.docId,
        this.selectedLayerId,
        this.cutoutSeedX,
        this.cutoutSeedY,
        this.cutoutTolerance,
        this.cutoutFeather
      );
      if (ok) {
        this.status = '抠图完成';
        this.cutoutMode = false;
        this.afterEdit();
      } else {
        this.status = '抠图未产生可见掩码';
      }
    } catch (err) {
      this.status = '抠图失败：' + (err as Error).message;
    } finally {
      this.busy = false;
    }
  }

  // 设置抠图种子点（画布点击调用）
  private setCutoutSeed(x: number, y: number): void {
    this.cutoutSeedX = x;
    this.cutoutSeedY = y;
    this.status = '种子点 (' + Math.round(x) + ', ' + Math.round(y) + ') 已设置';
    this.scheduleCutoutPreview();
  }

  // 取消抠图模式
  private cancelCutout(): void {
    this.cutoutMode = false;
    this.clearCutoutPreview();
    this.status = '已取消抠图';
  }

}
