export interface OpenResult {
  ok: boolean;
  data: {
    id: number;
    warnings: string[];
    info: DocumentInfo;
  };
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

export interface LayerInfo {
  id: number;
  name: string;
  kind: string;
  visible: boolean;
  opacity: number;
  clipped: boolean;
  depth: number;
  isGroup: boolean;
  /** 组取 `Group.expanded`，非组恒为 true */
  expanded: boolean;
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

/**
 * 单个文字/形状图层的可编辑参数（`C-EDIT-API@1 §B`）。
 *
 * 扁平、全字段必填，避免 ArkTS 严格模式下的联合类型收窄问题；不适用的字段返回零值。
 * 颜色数组一律是 BGR + a 顺序 `[b, g, r, a]`，与 `hexToRgba` 同序。
 */
export interface LayerEditInfo {
  /** "Type" | "Shape" */
  kind: string;
  /** Type：当前文本；Shape："" */
  text: string;
  /** Type：当前字体族；Shape："" */
  fontFamily: string;
  /** Type：`size_pt`；Shape：0 */
  size: number;
  /** Type：`[b, g, r, a]`；Shape：`[0, 0, 0, 0]` */
  color: number[];
  /** Type：`transform.m[4]`；Shape：几何包围盒左上角 x */
  x: number;
  /** Type：`transform.m[5]`；Shape：几何包围盒左上角 y */
  y: number;
  /** Type：0；Shape：包围盒宽 */
  w: number;
  /** Type：0；Shape：包围盒高 */
  h: number;
  /** Type：""；Shape："rect" | "ellipse" | "polygon" | "line" | "arrowLine" | "path" */
  shapeKind: string;
  /** Shape 且 live 为 Line/ArrowLine 时有效，否则 0 */
  fromX: number;
  fromY: number;
  toX: number;
  toY: number;
  /** Line/ArrowLine 的绘制粗细，否则 0 */
  weight: number;
  /** Shape 且 live 为 Rect 时取 `radii[0]`，否则 0 */
  radius: number;
  /** 纯色填充 `[b, g, r, a]`；无填充或非纯色 → `[0, 0, 0, 0]` */
  fillColor: number[];
  /** `None` 或 `Some(Fill::Solid(_))` → true；Gradient/Pattern → false */
  fillEditable: boolean;
  /** 纯色描边 `[b, g, r, a]`；无描边或非纯色 → `[0, 0, 0, 0]` */
  strokeColor: number[];
  strokeEditable: boolean;
  /** 无描边 → 0 */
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

declare const native: {
  openImage(name: string, data: ArrayBuffer): Promise<string>;
  /** 新建空白文档（RGB/8 位、白色 Background）；返回与 openImage 同形的 JSON 字符串。 */
  newDocument(width: number, height: number, name: string): string;
  /** 画布旋转/翻转：turn 0=水平翻转、1=垂直翻转、2=180°、3=顺时针 90°、4=逆时针 90°。 */
  documentTurn(documentId: number, turn: number): string;
  /** 历史记录：返回 `{undo:string[],redo:string[]}`（最近一步在前）。 */
  history(documentId: number): string;
  /** 一次跳转多步撤销；返回 `{steps:number, info:DocumentInfo}`。 */
  undoSteps(documentId: number, steps: number): string;
  /** 一次跳转多步重做；返回 `{steps:number, info:DocumentInfo}`。 */
  redoSteps(documentId: number, steps: number): string;
  close(documentId: number): void;
  info(documentId: number): string;
  preview(documentId: number, maxSide: number): ArrayBuffer;
  previewAsync(documentId: number, maxSide: number): Promise<ArrayBuffer>;
  layerThumbnail(documentId: number, layerId: number, side: number): ArrayBuffer;
  render(documentId: number, x: number, y: number, w: number, h: number): ArrayBuffer;
  paintStroke(documentId: number, layerId: number, paramsJson: string, pointsJson: string): string;
  select(documentId: number, paramsJson: string): string;
  selectionInfo(documentId: number): string;
  /** 应用像素滤镜；onJobId 在任务入队前同步回调，可用于查询进度或取消。 */
  filterApply(documentId: number, layerId: number, paramsJson: string, onJobId?: (jobId: number) => void): Promise<string>;
  /** 取消活动滤镜作业；jobId 未知或作业已结束时返回 false。 */
  filterCancel(jobId: number): boolean;
  /** 活动滤镜进度 0..1；jobId 未知或作业已结束时返回 -1。 */
  filterProgress(jobId: number): number;
  shapeCreate(documentId: number, paramsJson: string): string;
  fontRegister(data: ArrayBuffer): string;
  textCreate(documentId: number, paramsJson: string): string;
  layerEditGet(documentId: number, layerId: number): string;
  layerEditApply(documentId: number, layerId: number, paramsJson: string): string;
  filterLayerCreate(documentId: number, aboveLayerId: number, paramsJson: string): string;
  filterLayerGet(documentId: number, layerId: number): string;
  filterLayerSet(documentId: number, layerId: number, paramsJson: string): void;
  setLayerVisible(documentId: number, layerId: number, visible: boolean): void;
  setLayerOpacity(documentId: number, layerId: number, opacity: number): void;
  setLayerFillOpacity(documentId: number, layerId: number, opacity: number): void;
  setLayerBlend(documentId: number, layerId: number, mode: string): void;
  layerBlendIfGet(documentId: number, layerId: number): string;
  layerBlendIfSet(documentId: number, layerId: number, paramsJson: string): void;
  /** 新建空白像素图层；aboveLayerId=0 表示插到最顶层之上。name 为空则自动命名。返回 JSON 字符串。 */
  createLayer(documentId: number, aboveLayerId: number, name: string): string;
  /** 把外部照片解码后填入指定像素图层。fit 取 contain / cover / stretch；返回 JSON 字符串的 Promise。 */
  fillLayerFromPhoto(documentId: number, layerId: number, name: string, fit: string, data: ArrayBuffer): Promise<string>;
  renameLayer(documentId: number, layerId: number, name: string): void;
  moveLayer(documentId: number, layerId: number, delta: number): string;
  duplicateLayer(documentId: number, layerId: number): string;
  duplicateLayerMany(documentId: number, idsJson: string): string;
  mergeLayer(documentId: number, layerId: number): string;
  deleteLayer(documentId: number, layerId: number): void;
  /** 批量删除：idsJson 是 JSON 数组字符串；整批共享一次撤销点，返回 `{"ok":true,"data":{"deleted":N}}` */
  layerDeleteMany(documentId: number, idsJson: string): string;
  /** 复制可见：把所有可见图层合成到新图层，返回 `{layerId, info}`。 */
  copyVisible(documentId: number): Promise<string>;
  /** 合成结果 RGB 直方图（每通道 256 桶）：返回 `{width,height,samples,transparent,invalid,shadows,highlights,rgb,ms}`。 */
  histogram(documentId: number): Promise<string>;
  /** 图像信息：尺寸/模式/位深/DPI/图层数/选区/ICC/XMP/EXIF（无 EXIF 时 exif=null）。 */
  metadata(documentId: number): string;
  addAdjustment(documentId: number, kind: string, paramsJson: string): string;
  updateAdjustment(documentId: number, layerId: number, paramsJson: string): void;
  getAdjustment(documentId: number, layerId: number): string;
  undo(documentId: number): string;
  redo(documentId: number): string;
  exportImage(documentId: number, format: string, quality: number, maxSide?: number): Promise<ArrayBuffer>;
  layerEffects(documentId: number, layerId: number): string;
  updateLayerEffect(documentId: number, layerId: number, paramsJson: string): string;
  updateLayerEffectsBatch(documentId: number, layerId: number, paramsJson: string): string;
  renderPixels(documentId: number, x: number, y: number, w: number, h: number): ArrayBuffer;
  renderPixelsAsync(documentId: number, x: number, y: number, w: number, h: number): Promise<ArrayBuffer>;
  revision(documentId: number): string;
  /** 设备算力档案：`{"ok":true,"data":{"arch","simd","vectorKernel","vulkan","npu"}}` JSON 字符串。 */
  computeProfile(): string;
  /** 进程级内存预算（MB，0 = 恢复 crate 默认；dir 空 = 关闭溢写）。返回 `{"ok":true,"data":{"warnings":[..]}}`。 */
  configureMemory(dir: string, spillMB: number, fxMB: number, scratchMB: number): string;
  /** 共享内存探测器读数：`{"ok":true,"data":{"availableRam","swapFree","constraintUnreadable"}}`。 */
  memoryAvailable(): string;
  layerMaskGet(documentId: number, layerId: number): string;
  layerMaskAdd(documentId: number, layerId: number, fill: string): string;
  layerMaskSet(documentId: number, layerId: number, paramsJson: string): string;
  layerMaskFillFromSelection(documentId: number, layerId: number, mode: string): string;
  layerMaskApply(documentId: number, layerId: number): string;
  layerMaskRemove(documentId: number, layerId: number): string;
  layerGroup(documentId: number, idsJson: string, name: string): string;
  layerUngroup(documentId: number, layerId: number): string;
  layerExpanded(documentId: number, layerId: number, expanded: boolean): string;
  layerClipped(documentId: number, layerId: number, clipped: boolean): string;
  /** 裁剪到文档坐标矩形 x0,y0,x1,y1（x1/y1 独占）。返回 {"ok":..,"data"|"error"} 的 JSON 字符串。 */
  documentCrop(documentId: number, x0: number, y0: number, x1: number, y1: number): string;
  /** 透视裁剪：paramsJson = {"corners":[[x,y]x4],"width"?,"height"?,"interpolation"?}；返回 Promise<DocumentInfo JSON>。 */
  documentPerspectiveCrop(documentId: number, paramsJson: string): Promise<string>;
  documentExtendBackground(documentId: number, paramsJson: string): Promise<string>;
  /** 内容识别填充：用选区外像素填充当前像素图层，返回 Promise<{"layerId","bounds","filled","info"}>。 */
  contentAwareFill(documentId: number, layerId: number): Promise<string>;
  /** 带采样笔刷的内容识别填充；paramsJson = {"samplingStrokes":[{mode:"add|subtract",size,points:[[x,y]]}]}。 */
  contentAwareFillWith(documentId: number, layerId: number, paramsJson: string): Promise<string>;
  /** 网格变形：paramsJson = {"cols":3,"rows":3,"points":[[x,y]×16]}；返回 Promise<{"layerId","bounds","info"}>。 */
  layerWarp(documentId: number, layerId: number, paramsJson: string): Promise<string>;
  layerWarpPreview(documentId: number, layerId: number, paramsJson: string): Promise<ArrayBuffer>;
  /** 多图钉变形：paramsJson = {"pins":[{"src":[x,y],"dst":[x,y]}],"mode":"normal","density":"normal","expansion":2}。 */
  layerPuppetWarp(documentId: number, layerId: number, paramsJson: string): Promise<string>;
  /** 画布尺寸调整；anchor ∈ 0..8（row*3+col，行=上/中/下，列=左/中/右），默认 4=中心。 */
  documentResizeCanvas(documentId: number, width: number, height: number, anchor: number): string;
  /** 读取参考线与标尺原点：`{horizontal:number[], vertical:number[], origin:[x,y]}`（只读）。 */
  guidesGet(documentId: number): string;
  /** 全量替换参考线与标尺原点；三个键均可选（缺省键表示不改该轴），同值不写入、不占撤销栈。 */
  guidesSet(documentId: number, paramsJson: string): string;
  /** 图层自由变换（`C-XFORM-API@1`）：参数相对当前状态；返回 `{bounds:[x0,y0,x1,y1],scaleX,scaleY,angle}`。 */
  layerTransform(documentId: number, layerId: number, paramsJson: string): string;
  /** A1 矢量绘图（1.2.0）：新建带空路径的矢量图层，返回 `{layerId, info}`。 */
  vectorPathCreate(documentId: number, paramsJson: string): string;
  /** A1 矢量绘图（1.2.0）：编辑矢量路径（addAnchor/moveAnchor/setCtrl/setSmooth/setClosed/setFill/setStroke）。 */
  vectorPathEdit(documentId: number, paramsJson: string): string;
  /** A1 矢量绘图（1.2.0）：将矢量路径栅格化为像素缓存，更新图层 cache。 */
  vectorPathRasterize(documentId: number, paramsJson: string): string;
  /** A1 矢量绘图（1.2.0）：矢量图层路径转选区。paramsJson: {layer, feather?, antiAlias?, mode?}。 */
  vectorPathToSelection(documentId: number, paramsJson: string): string;
  /** D2 智能抠图（1.2.0，传统算法纯离线）：Select Subject + 边缘细化 → 非破坏性图层蒙版。paramsJson: {layer:number, refine?:boolean}。 */
  cutoutRemoveBackground(documentId: number, paramsJson: string): Promise<string>;
  /** 种子点容差抠图：生成非破坏性图层蒙版。paramsJson: {layer_id, seed_x, seed_y, tolerance?, feather?}。 */
  cutout(documentId: number, paramsJson: string): Promise<string>;
  previewCutout(documentId: number, layerId: number, seedX: number, seedY: number, tolerance: number, feather: number): Promise<ArrayBuffer>;
  /** P1-3 局部对比度（同步，OpCache）：返回 {hit,width,height,cache}。 */
  clarity(documentId: number, layerId: number, strength: number, radius: number): string;
  /** P1-3 去雾（同步，OpCache）：返回 {hit,width,height,cache}。 */
  dehaze(documentId: number, layerId: number, strength: number, radius: number): string;
  /** P1-3 分区调色（同步，OpCache）：三组 RGB 增益，返回 {hit,width,height,cache}。 */
  colorZones(documentId: number, layerId: number,
    shadowR: number, shadowG: number, shadowB: number,
    midR: number, midG: number, midB: number,
    highlightR: number, highlightG: number, highlightB: number): string;
};

export default native;