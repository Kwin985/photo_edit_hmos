/*
 * 蒙版 / 选区 / 渲染 / 文字形状 / 图层效果 / 调整层的无 UI 回归。
 *
 * 与 Document.test.ets 同口径：内存文档 + finally close，不依赖设备 UI。
 */
import { describe, it, expect } from '@ohos/hypium';
import { image } from '@kit.ImageKit';
import {
  Engine, DocumentInfo, LayerInfo, LayerMaskInfo, SelectionInfo,
  LevelsAdjustmentInfo, CurvesAdjustmentInfo, CurvePointInfo, HueRangeInfo, defaultSelectiveAdjustments, BlendIfRangeInfo
} from '../../../main/ets/engine/Engine';

interface FilterParamsSpec {
  filter: string;
  radius?: number;
}

interface FilterLayerSpec {
  filter: FilterParamsSpec;
  blend: string;
  opacity: number;
  visible: boolean;
}

interface FilterLayerUpdate {
  filters: FilterLayerSpec[];
}

interface DecodedPng {
  width: number;
  height: number;
  stride: number;
  pixels: ArrayBuffer;
}

function messageOf(action: () => void): string {
  try {
    action();
  } catch (error) {
    return error instanceof Error ? error.message : String(error);
  }
  return '';
}

function withDocument(width: number, height: number, name: string, body: (id: number) => void): void {
  const created = Engine.newDocument(width, height, name);
  try {
    body(created.id);
  } finally {
    Engine.close(created.id);
  }
}

async function withDocumentAsync(width: number, height: number, name: string, body: (id: number) => Promise<void>): Promise<void> {
  const created = Engine.newDocument(width, height, name);
  try {
    await body(created.id);
  } finally {
    Engine.close(created.id);
  }
}

async function messageOfAsync(action: () => Promise<void>): Promise<string> {
  try {
    await action();
  } catch (error) {
    return error instanceof Error ? error.message : String(error);
  }
  return '';
}

async function delay(milliseconds: number): Promise<void> {
  await new Promise<void>((resolve) => {
    setTimeout(resolve, milliseconds);
  });
}

function findInLayers(layers: LayerInfo[], id: number): LayerInfo | null {
  for (const layer of layers) {
    if (layer.id === id) {
      return layer;
    }
    const hit: LayerInfo | null = findInLayers(layer.children, id);
    if (hit !== null) {
      return hit;
    }
  }
  return null;
}

function findLayer(info: DocumentInfo, id: number): LayerInfo | null {
  return findInLayers(info.layers, id);
}

function findAdjustmentLayerId(info: DocumentInfo): number {
  for (const layer of info.layers) {
    if (layer.kind === 'Adjustment') {
      return layer.id;
    }
  }
  return 0;
}

function pixelsEqual(left: ArrayBuffer, right: ArrayBuffer): boolean {
  const a = new Uint8Array(left);
  const b = new Uint8Array(right);
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) {
      return false;
    }
  }
  return true;
}

async function decodePng(bytes: ArrayBuffer): Promise<DecodedPng> {
  const source: image.ImageSource = await image.createImageSource(bytes);
  const map: image.PixelMap = await source.createPixelMap({
    desiredPixelFormat: image.PixelMapFormat.RGBA_8888
  });
  try {
    const info: image.ImageInfo = map.getImageInfoSync();
    const pixels: ArrayBuffer = new ArrayBuffer(map.getPixelBytesNumber());
    map.readAllPixelsToBufferSync(pixels);
    return { width: info.size.width, height: info.size.height, stride: info.stride, pixels };
  } finally {
    map.release();
    source.release();
  }
}

export default function advancedTest() {
  describe('MaskTest', () => {
    it('maskAddRevealThenRemove', 0, () => {
      withDocument(60, 40, 'mask', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const added: LayerMaskInfo = Engine.layerMaskAdd(id, backgroundId, 'reveal');
        expect(added.present).assertTrue();
        expect(added.enabled).assertTrue();
        expect(added.linked).assertTrue();
        expect(added.density).assertEqual(1);
        expect(added.feather).assertEqual(0);

        const removed: LayerMaskInfo = Engine.layerMaskRemove(id, backgroundId);
        expect(removed.present).assertFalse();
      });
    });

    it('maskAddInvalidFillThrows', 0, () => {
      withDocument(60, 40, 'mask-fill-bad', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const before: number = Engine.revision(id);
        const message = messageOf(() => {
          Engine.layerMaskAdd(id, backgroundId, 'gray');
        });
        expect(message.indexOf('fill must be reveal or hide') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(before);
      });
    });

    it('maskAddTwiceThrows', 0, () => {
      withDocument(60, 40, 'mask-twice', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.layerMaskAdd(id, backgroundId, 'hide');
        const message = messageOf(() => {
          Engine.layerMaskAdd(id, backgroundId, 'reveal');
        });
        expect(message.indexOf('layer already has a mask') >= 0).assertTrue();
      });
    });

    it('maskSetDensityFeatherRoundTrip', 0, () => {
      withDocument(60, 40, 'mask-set', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.layerMaskAdd(id, backgroundId, 'reveal');
        const updated: LayerMaskInfo = Engine.layerMaskSet(id, backgroundId, '{"enabled":false,"density":0.4,"feather":3.5}');
        expect(updated.enabled).assertFalse();
        // 引擎内部是 f32，回读 0.4 会有 float 误差。
        expect(Math.abs(updated.density - 0.4) < 0.001).assertTrue();
        expect(Math.abs(updated.feather - 3.5) < 0.001).assertTrue();

        const readBack: LayerMaskInfo = Engine.layerMaskGet(id, backgroundId);
        expect(readBack.enabled).assertFalse();
        expect(readBack.feather).assertEqual(3.5);
      });
    });

    it('maskSetSameValuesKeepsRevision', 0, () => {
      withDocument(60, 40, 'mask-idempotent', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.layerMaskAdd(id, backgroundId, 'reveal');
        const before: number = Engine.revision(id);
        Engine.layerMaskSet(id, backgroundId, '{"enabled":true,"density":1,"feather":0}');
        expect(Engine.revision(id)).assertEqual(before);
      });
    });

    it('maskFillFromSelectionBuildsMask', 0, () => {
      withDocument(60, 40, 'mask-selection', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.select(id, '{"kind":"all"}');
        const mask: LayerMaskInfo = Engine.layerMaskFillFromSelection(id, backgroundId, 'reveal');
        expect(mask.present).assertTrue();

        // 一次撤销应回到无蒙版状态。
        Engine.undo(id);
        expect(Engine.layerMaskGet(id, backgroundId).present).assertFalse();
      });
    });

    it('maskFillWithoutSelectionThrows', 0, () => {
      withDocument(60, 40, 'mask-no-selection', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const message = messageOf(() => {
          Engine.layerMaskFillFromSelection(id, backgroundId, 'reveal');
        });
        expect(message.indexOf('no selection') >= 0).assertTrue();
      });
    });
  });

  describe('SelectionTest', () => {
    it('selectRectReportsBounds', 0, () => {
      withDocument(100, 80, 'select-rect', (id: number) => {
        const selection: SelectionInfo = Engine.select(id, '{"kind":"rect","x0":10,"y0":10,"x1":60,"y1":50}');
        expect(selection.active).assertTrue();
        expect(selection.x0).assertEqual(10);
        expect(selection.y0).assertEqual(10);
        expect(selection.x1).assertEqual(60);
        expect(selection.y1).assertEqual(50);
        const readBack: SelectionInfo = Engine.selectionInfo(id);
        expect(readBack.active).assertTrue();
      });
    });

    it('selectNoneClearsSelection', 0, () => {
      withDocument(100, 80, 'select-none', (id: number) => {
        Engine.select(id, '{"kind":"rect","x0":10,"y0":10,"x1":60,"y1":50}');
        const cleared: SelectionInfo = Engine.select(id, '{"kind":"none"}');
        expect(cleared.active).assertFalse();
        expect(Engine.selectionInfo(id).active).assertFalse();
      });
    });

    it('selectUnsupportedKindThrows', 0, () => {
      withDocument(100, 80, 'select-bad', (id: number) => {
        const message = messageOf(() => {
          Engine.select(id, '{"kind":"star"}');
        });
        expect(message.indexOf('unsupported selection kind: star') >= 0).assertTrue();
      });
    });

    it('selectAllThenInvertClears', 0, () => {
      withDocument(100, 80, 'select-invert', (id: number) => {
        const all: SelectionInfo = Engine.select(id, '{"kind":"all"}');
        expect(all.active).assertTrue();
        const inverted: SelectionInfo = Engine.select(id, '{"kind":"invert"}');
        expect(inverted.active).assertFalse();
      });
    });
  });

  describe('RenderTest', () => {
    it('renderPixelsLengthMatchesRoi', 0, () => {
      withDocument(64, 48, 'render-roi', (id: number) => {
        const bytes = new Uint8Array(Engine.renderPixels(id, 0, 0, 32, 24));
        expect(bytes.length).assertEqual(32 * 24 * 4);
      });
    });

    it('renderPixelsRejectsZeroSize', 0, () => {
      withDocument(64, 48, 'render-zero', (id: number) => {
        const message = messageOf(() => {
          Engine.renderPixels(id, 0, 0, 0, 10);
        });
        expect(message.indexOf('invalid render rectangle') >= 0).assertTrue();
      });
    });

    it('paintStrokeLandsOpaquePixel', 0, () => {
      withDocument(100, 80, 'paint', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const brush = '{"size":20,"hardness":1,"opacity":1,"flow":1,"spacing":0.1,"pressureSize":false,"erase":false,"color":[0,0,1,1]}';
        // 单点采样在部分笔刷实现里不产生 stamp，用一条水平短线覆盖中心。
        const points = '[{"x":30,"y":40},{"x":70,"y":40}]';
        const paintedId: number = Engine.paintStroke(id, backgroundId, brush, points);
        expect(paintedId).assertEqual(backgroundId);

        const pixel = new Uint8Array(Engine.renderPixels(id, 50, 40, 1, 1));
        expect(pixel.length).assertEqual(4);
        // 不透明覆盖：白底被笔刷颜色替换。
        expect(pixel[3]).assertEqual(255);
        expect(pixel[0] + pixel[1] + pixel[2] > 0).assertTrue();
      });
    });

    it('brushAndShapeShareColorOrder', 0, () => {
      // 同一份 `[0,0,1,1]` 分别走画笔与形状：两者最终像素应一致。
      // 不一致说明画笔颜色数组的通道约定与形状不同（红蓝互换类缺陷）。
      let brushPixel: number[] = [0, 0, 0, 0];
      let shapePixel: number[] = [0, 0, 0, 0];

      withDocument(60, 40, 'paint-order', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const brush = '{"size":20,"hardness":1,"opacity":1,"flow":1,"spacing":0.1,"pressureSize":false,"erase":false,"color":[0,0,1,1]}';
        Engine.paintStroke(id, backgroundId, brush, '[{"x":10,"y":20},{"x":50,"y":20}]');
        const brushBytes = new Uint8Array(Engine.renderPixels(id, 30, 20, 1, 1));
        brushPixel = [brushBytes[0], brushBytes[1], brushBytes[2], brushBytes[3]];
      });

      withDocument(60, 40, 'shape-order', (id: number) => {
        Engine.shapeCreate(id, '{"kind":"rect","x":10,"y":10,"w":40,"h":20,"fill":[0,0,1,1]}');
        const shapeBytes = new Uint8Array(Engine.renderPixels(id, 30, 20, 1, 1));
        shapePixel = [shapeBytes[0], shapeBytes[1], shapeBytes[2], shapeBytes[3]];
      });

      expect(brushPixel.length).assertEqual(4);
      expect(shapePixel.length).assertEqual(4);
      expect(brushPixel[0]).assertEqual(shapePixel[0]);
      expect(brushPixel[1]).assertEqual(shapePixel[1]);
      expect(brushPixel[2]).assertEqual(shapePixel[2]);
      expect(brushPixel[3]).assertEqual(shapePixel[3]);
    });

    it('previewReturnsBytes', 0, () => {
      withDocument(100, 80, 'preview', (id: number) => {
        const preview: ArrayBuffer = Engine.preview(id, 32);
        expect(preview.byteLength > 0).assertTrue();
      });
    });

    it('asyncRenderMatchesSyncAndDropsSupersededRequests', 0, async () => {
      await withDocumentAsync(160, 120, 'async-render', async (id: number) => {
        const syncPreview = Engine.preview(id, 64);
        const preview = await Engine.previewAsync(id, 64);
        expect(pixelsEqual(preview, syncPreview)).assertTrue();

        const syncPixels = Engine.renderPixels(id, 8, 12, 40, 36);
        const pixels = await Engine.renderPixelsAsync(id, 8, 12, 40, 36);
        expect(pixelsEqual(pixels, syncPixels)).assertTrue();

        const stalePreview = Engine.previewAsync(id, 32);
        const latestPreview = Engine.previewAsync(id, 64);
        expect((await stalePreview).byteLength).assertEqual(0);
        expect(pixelsEqual(await latestPreview, syncPreview)).assertTrue();

        const stalePixels = Engine.renderPixelsAsync(id, 0, 0, 20, 20);
        const latestPixels = Engine.renderPixelsAsync(id, 8, 12, 40, 36);
        expect((await stalePixels).byteLength).assertEqual(0);
        expect(pixelsEqual(await latestPixels, syncPixels)).assertTrue();
      });
    });

    it('asyncRenderCancellationIsScopedToDocumentAndChannel', 0, async () => {
      await withDocumentAsync(160, 120, 'async-render-a', async (a: number) => {
        const createdB = Engine.newDocument(160, 120, 'async-render-b');
        try {
          const b = createdB.id;
          const syncA = Engine.preview(a, 64);
          const syncB = Engine.preview(b, 64);
          const staleA = Engine.previewAsync(a, 32);
          const latestB = Engine.previewAsync(b, 64);
          const latestA = Engine.previewAsync(a, 64);
          expect((await staleA).byteLength).assertEqual(0);
          expect(pixelsEqual(await latestA, syncA)).assertTrue();
          expect(pixelsEqual(await latestB, syncB)).assertTrue();

          const concurrentPreview = Engine.previewAsync(a, 64);
          const concurrentPixels = Engine.renderPixelsAsync(a, 8, 12, 40, 36);
          expect(pixelsEqual(await concurrentPreview, syncA)).assertTrue();
          expect((await concurrentPixels).byteLength).assertEqual(40 * 36 * 4);

          const pixelsB = Engine.renderPixels(b, 4, 6, 40, 36);
          const pixelsA = Engine.renderPixels(a, 0, 0, 20, 20);
          const pixelsFromA = Engine.renderPixelsAsync(a, 0, 0, 20, 20);
          const latestPixelsB = Engine.renderPixelsAsync(b, 4, 6, 40, 36);
          expect(pixelsEqual(await pixelsFromA, pixelsA)).assertTrue();
          expect(pixelsEqual(await latestPixelsB, pixelsB)).assertTrue();

          const pending = Engine.renderPixelsAsync(a, 8, 12, 40, 36);
          const invalid = await messageOfAsync(async () => {
            await Engine.renderPixelsAsync(a, 0, 0, 0, 20);
          });
          expect(invalid.indexOf('invalid or oversized render rectangle') >= 0).assertTrue();
          expect((await pending).byteLength).assertEqual(40 * 36 * 4);
        } finally {
          Engine.close(createdB.id);
        }
      });
    });

    it('closeCancelsPendingAsyncRenders', 0, async () => {
      const created = Engine.newDocument(256, 256, 'async-render-close');
      const preview = Engine.previewAsync(created.id, 256);
      const pixels = Engine.renderPixelsAsync(created.id, 0, 0, 128, 128);
      Engine.close(created.id);
      expect((await preview).byteLength).assertEqual(0);
      expect((await pixels).byteLength).assertEqual(0);
    });

    it('exportPngReturnsBytes', 0, async () => {
      await withDocumentAsync(40, 30, 'export', async (id: number) => {
        const png: ArrayBuffer = await Engine.exportImage(id, 'png', 90);
        expect(png.byteLength > 0).assertTrue();
        // PNG 魔数：89 50 4E 47。
        const head = new Uint8Array(png);
        expect(head[0]).assertEqual(0x89);
        expect(head[1]).assertEqual(0x50);
        expect(head[2]).assertEqual(0x4e);
        expect(head[3]).assertEqual(0x47);
      });
    });

    it('exportUnsupportedFormatThrows', 0, async () => {
      await withDocumentAsync(40, 30, 'export-bad', async (id: number) => {
        const message = await messageOfAsync(async () => {
          await Engine.exportImage(id, 'bmp', 90);
        });
        expect(message.indexOf('unsupported export format: bmp') >= 0).assertTrue();
      });
    });

    it('revisionIncrementsPerCheckpoint', 0, () => {
      withDocument(40, 30, 'revision', (id: number) => {
        const before: number = Engine.revision(id);
        Engine.createLayer(id, 0, 'A');
        expect(Engine.revision(id)).assertEqual(before + 1);
        Engine.undo(id);
        expect(Engine.revision(id)).assertEqual(before + 2);
      });
    });
  });

  describe('BlendIfTest', () => {
    it('blendIfRoundTripPixelsValidationNoopAndHistory', 0, () => {
      withDocument(32, 24, 'blend-if-api', (id: number) => {
        const layerId: number = Engine.info(id).layers[0].id;
        const initial = Engine.layerBlendIfGet(id, layerId);
        expect(initial.supported).assertTrue();
        expect(initial.channels.join(',')).assertEqual('Gray,Red,Green,Blue');
        expect(initial.ranges[0].thisLayer.join(',')).assertEqual('0,0,255,255');
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 32, 24);

        const ranges: BlendIfRangeInfo[] = initial.ranges.map((range: BlendIfRangeInfo) => {
          const copy: BlendIfRangeInfo = {
            thisLayer: range.thisLayer.slice(),
            underlying: range.underlying.slice()
          };
          return copy;
        });
        ranges[0].thisLayer = [0, 0, 254, 254];
        ranges[1].underlying = [16, 32, 220, 240];
        Engine.setLayerBlendIf(id, layerId, JSON.stringify({ ranges }));
        const edited = Engine.layerBlendIfGet(id, layerId);
        expect(edited.ranges[0].thisLayer.join(',')).assertEqual('0,0,254,254');
        expect(edited.ranges[1].underlying.join(',')).assertEqual('16,32,220,240');
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 32, 24), before)).assertFalse();

        const revision: number = Engine.revision(id);
        Engine.setLayerBlendIf(id, layerId, JSON.stringify({ ranges }));
        expect(Engine.revision(id)).assertEqual(revision);
        const invalid = messageOf(() => {
          Engine.setLayerBlendIf(id, layerId, '{"ranges":[{"thisLayer":[80,40,200,220],"underlying":[0,0,255,255]}]}');
        });
        expect(invalid.indexOf('blackLow') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(revision);

        Engine.undo(id);
        expect(Engine.layerBlendIfGet(id, layerId).ranges[0].thisLayer.join(',')).assertEqual('0,0,255,255');
        Engine.redo(id);
        expect(Engine.layerBlendIfGet(id, layerId).ranges[0].thisLayer.join(',')).assertEqual('0,0,254,254');
        Engine.setLayerBlendIf(id, layerId, JSON.stringify({ ranges: [] }));
        expect(Engine.layerBlendIfGet(id, layerId).ranges[0].thisLayer.join(',')).assertEqual('0,0,255,255');
      });
    });
  });

  describe('FilterLayerExportTest', () => {
    it('filterLayerCreateEditUndoAndInvalidEdit', 0, () => {
      withDocument(64, 48, 'filter-layer-api', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.paintStroke(id, backgroundId,
          '{"size":12,"hardness":1,"opacity":1,"flow":1,"spacing":0.1,"pressureSize":false,"erase":false,"color":[0,0,0,1]}',
          '[{"x":16,"y":24},{"x":48,"y":24}]');
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 64, 48);
        const created = Engine.filterLayerCreate(id, backgroundId,
          '{"filter":{"filter":"gaussianBlur","radius":2},"blend":"Normal","opacity":1}');
        const layerId: number = created.layerId;
        const initial = Engine.filterLayerGet(id, layerId);
        expect(initial.filters.length).assertEqual(1);
        expect(initial.filters[0].blend).assertEqual('Normal');
        expect(initial.opacity).assertEqual(1);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 64, 48), before)).assertFalse();

        const update: FilterLayerUpdate = {
          filters: [
            { filter: { filter: 'gaussianBlur', radius: 3 }, blend: 'Screen', opacity: 0.5, visible: true },
            { filter: { filter: 'invert' }, blend: 'Normal', opacity: 0.25, visible: false }
          ]
        };
        Engine.filterLayerSet(id, layerId, JSON.stringify(update));
        const edited = Engine.filterLayerGet(id, layerId);
        expect(edited.filters.length).assertEqual(2);
        expect(edited.filters[0].blend).assertEqual('Screen');
        expect(edited.filters[0].opacity).assertEqual(0.5);
        expect(edited.filters[1].visible).assertFalse();

        const revision: number = Engine.revision(id);
        const message = messageOf(() => {
          Engine.filterLayerSet(id, layerId, '{"filters":[]}');
        });
        expect(message.indexOf('at least one filter') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(revision);
        expect(Engine.filterLayerGet(id, layerId).filters.length).assertEqual(2);

        Engine.undo(id);
        expect(Engine.info(id).layers.length).assertEqual(2);
        expect(Engine.filterLayerGet(id, layerId).filters.length).assertEqual(1);
        Engine.undo(id);
        expect(Engine.info(id).layers.length).assertEqual(1);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 64, 48), before)).assertTrue();
        Engine.redo(id);
        expect(Engine.info(id).layers.length).assertEqual(2);
      });
    });

    it('scaledPngHonorsMaxSideWithoutUpscaling', 0, async () => {
      await withDocumentAsync(80, 40, 'scaled-export', async (id: number) => {
        const scaled: ArrayBuffer = await Engine.exportImage(id, 'png', 90, 20);
        const head = new Uint8Array(scaled);
        expect(head[0]).assertEqual(0x89);
        expect(head[1]).assertEqual(0x50);
        const width: number = (head[16] << 24) | (head[17] << 16) | (head[18] << 8) | head[19];
        const height: number = (head[20] << 24) | (head[21] << 16) | (head[22] << 8) | head[23];
        expect(width).assertEqual(20);
        expect(height).assertEqual(10);
        const noUpscale: DecodedPng = await decodePng(await Engine.exportImage(id, 'png', 90, 1000));
        const full: DecodedPng = await decodePng(await Engine.exportImage(id, 'png', 90));
        expect(noUpscale.width).assertEqual(80);
        expect(noUpscale.height).assertEqual(40);
        expect(noUpscale.width).assertEqual(full.width);
        expect(noUpscale.height).assertEqual(full.height);
        expect(noUpscale.stride).assertEqual(full.stride);
        expect(pixelsEqual(noUpscale.pixels, full.pixels)).assertTrue();
      });
    });

    it('scaledPsdExportIsRejected', 0, async () => {
      await withDocumentAsync(40, 30, 'scaled-psd', async (id: number) => {
        const message = await messageOfAsync(async () => {
          await Engine.exportImage(id, 'psd', 90, 20);
        });
        expect(message.indexOf('does not support scaled output') >= 0).assertTrue();
      });
    });
  });

  describe('FilterJobTest', () => {
    it('filterCancelLeavesPixelsRevisionAndHistoryUnchanged', 0, async () => {
      await withDocumentAsync(64, 48, 'filter-cancel', async (id: number) => {
        const layerId: number = Engine.info(id).layers[0].id;
        const revision: number = Engine.revision(id);
        const history: string = JSON.stringify(Engine.history(id));
        const pixels: ArrayBuffer = Engine.renderPixels(id, 0, 0, 64, 48);
        let jobId: number = 0;
        let accepted: boolean = false;
        const message = await messageOfAsync(async () => {
          await Engine.filterApply(id, layerId, '{"filter":"gaussianBlur","radius":8}', (started: number) => {
            jobId = started;
            accepted = Engine.cancelFilter(started);
          });
        });
        expect(jobId > 0).assertTrue();
        expect(accepted).assertTrue();
        expect(message.indexOf('filter cancelled') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(revision);
        expect(JSON.stringify(Engine.history(id))).assertEqual(history);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 64, 48), pixels)).assertTrue();
        expect(Engine.cancelFilter(jobId)).assertFalse();
        expect(Engine.filterProgress(jobId)).assertEqual(-1);
      });
    });

    it('filterInFlightCancelReportsProgressAndLeavesDocumentUnchanged', 0, async () => {
      await withDocumentAsync(2048, 2048, 'filter-cancel-running', async (id: number) => {
        const layerId: number = Engine.info(id).layers[0].id;
        const revision: number = Engine.revision(id);
        const history: string = JSON.stringify(Engine.history(id));
        const pixels: ArrayBuffer = Engine.renderPixels(id, 0, 0, 2048, 2048);
        let jobId: number = 0;
        const pending: Promise<DocumentInfo> = Engine.filterApply(id, layerId, '{"filter":"gaussianBlur","radius":64}', (started: number) => {
          jobId = started;
        });
        let progress: number = 0;
        for (let attempt: number = 0; attempt < 200 && progress <= 0; attempt++) {
          await delay(5);
          progress = Engine.filterProgress(jobId);
        }
        const accepted: boolean = Engine.cancelFilter(jobId);
        const message: string = await messageOfAsync(async () => {
          await pending;
        });
        expect(jobId > 0).assertTrue();
        expect(progress > 0 && progress < 1).assertTrue();
        expect(accepted).assertTrue();
        expect(message.indexOf('filter cancelled') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(revision);
        expect(JSON.stringify(Engine.history(id))).assertEqual(history);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 2048, 2048), pixels)).assertTrue();
        expect(Engine.cancelFilter(jobId)).assertFalse();
        expect(Engine.filterProgress(jobId)).assertEqual(-1);
      });
    });

    it('filterStartCallbackFailureRetiresJobWithoutEditing', 0, async () => {
      await withDocumentAsync(32, 24, 'filter-callback-fail', async (id: number) => {
        const layerId: number = Engine.info(id).layers[0].id;
        const revision: number = Engine.revision(id);
        let jobId: number = 0;
        const message = await messageOfAsync(async () => {
          await Engine.filterApply(id, layerId, '{"filter":"invert"}', (started: number) => {
            jobId = started;
            throw new Error('callback failed');
          });
        });
        expect(message.indexOf('callback failed') >= 0).assertTrue();
        expect(jobId > 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(revision);
        expect(Engine.cancelFilter(jobId)).assertFalse();
        expect(Engine.filterProgress(jobId)).assertEqual(-1);
      });
    });

    it('filterSuccessCreatesOneUndoAndRetiresJob', 0, async () => {
      await withDocumentAsync(32, 24, 'filter-success', async (id: number) => {
        const layerId: number = Engine.info(id).layers[0].id;
        const revision: number = Engine.revision(id);
        const pixels: ArrayBuffer = Engine.renderPixels(id, 0, 0, 32, 24);
        let jobId: number = 0;
        let initialProgress: number = -2;
        await Engine.filterApply(id, layerId, '{"filter":"invert"}', (started: number) => {
          jobId = started;
          initialProgress = Engine.filterProgress(started);
        });
        expect(jobId > 0).assertTrue();
        expect(initialProgress).assertEqual(0);
        expect(Engine.revision(id)).assertEqual(revision + 1);
        expect(Engine.history(id).undo[0]).assertEqual('滤镜');
        expect(Engine.cancelFilter(jobId)).assertFalse();
        expect(Engine.filterProgress(jobId)).assertEqual(-1);
        Engine.undo(id);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 32, 24), pixels)).assertTrue();
      });
    });
  });

  describe('TextShapeTest', () => {
    it('shapeCreateRectAddsShapeLayer', 0, () => {
      withDocument(100, 80, 'shape', (id: number) => {
        const outcome = Engine.shapeCreate(id, '{"kind":"rect","x":10,"y":10,"w":40,"h":30,"name":"Box"}');
        expect(outcome.info.layers.length).assertEqual(2);
        const layer = findLayer(outcome.info, outcome.layerId) as LayerInfo;
        expect(layer.kind).assertEqual('Shape');
        expect(layer.name).assertEqual('Box');
      });
    });

    it('shapeCreateUnsupportedKindThrows', 0, () => {
      withDocument(100, 80, 'shape-bad', (id: number) => {
        const message = messageOf(() => {
          Engine.shapeCreate(id, '{"kind":"star"}');
        });
        expect(message.indexOf('unsupported shape kind: star') >= 0).assertTrue();
        expect(Engine.info(id).layers.length).assertEqual(1);
      });
    });

    it('textCreateEmptyThrows', 0, () => {
      withDocument(100, 80, 'text-empty', (id: number) => {
        const message = messageOf(() => {
          Engine.textCreate(id, '{"text":"   "}');
        });
        expect(message.indexOf('text is empty') >= 0).assertTrue();
      });
    });

    it('textCreateAddsTypeLayer', 0, () => {
      withDocument(100, 80, 'text', (id: number) => {
        const outcome = Engine.textCreate(id, '{"text":"Hi","x":10,"y":20}');
        expect(outcome.info.layers.length).assertEqual(2);
        const layer = findLayer(outcome.info, outcome.layerId) as LayerInfo;
        expect(layer.kind).assertEqual('Type');
      });
    });

    it('layerEditGetReturnsText', 0, () => {
      withDocument(100, 80, 'text-get', (id: number) => {
        const outcome = Engine.textCreate(id, '{"text":"Hi","x":10,"y":20}');
        const edit = Engine.layerEditGet(id, outcome.layerId);
        expect(edit.kind).assertEqual('Type');
        expect(edit.text).assertEqual('Hi');
        expect(edit.x).assertEqual(10);
        expect(edit.y).assertEqual(20);
      });
    });

    it('layerEditApplyChangesText', 0, () => {
      withDocument(100, 80, 'text-edit', (id: number) => {
        const outcome = Engine.textCreate(id, '{"text":"Hi","x":10,"y":20}');
        const before: number = Engine.revision(id);
        const updated = Engine.layerEditApply(id, outcome.layerId, '{"text":"Hello"}');
        expect(updated.text).assertEqual('Hello');
        expect(Engine.revision(id)).assertEqual(before + 1);
        expect(Engine.layerEditGet(id, outcome.layerId).text).assertEqual('Hello');
      });
    });

    it('layerEditApplySameValueKeepsRevision', 0, () => {
      withDocument(100, 80, 'text-noop', (id: number) => {
        const outcome = Engine.textCreate(id, '{"text":"Hi","x":10,"y":20}');
        const before: number = Engine.revision(id);
        const updated = Engine.layerEditApply(id, outcome.layerId, '{"text":"Hi"}');
        expect(updated.text).assertEqual('Hi');
        expect(Engine.revision(id)).assertEqual(before);
      });
    });
  });

  describe('EffectsTest', () => {
    it('effectsStartEmptyAndEnabled', 0, () => {
      withDocument(60, 40, 'fx-empty', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const effects = Engine.layerEffects(id, backgroundId);
        expect(effects.enabled).assertTrue();
        expect(effects.items.length).assertEqual(0);
      });
    });

    it('effectsAddDropShadow', 0, () => {
      withDocument(60, 40, 'fx-add', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const effects = Engine.updateLayerEffect(id, backgroundId, '{"op":"add","kind":"dropShadow"}');
        expect(effects.items.length).assertEqual(1);
        expect(effects.items[0].kind).assertEqual('dropShadow');
        expect(effects.items[0].label).assertEqual('Drop Shadow');
        expect(effects.items[0].enabled).assertTrue();
        expect(effects.items[0].blend).assertEqual('Multiply');
      });
    });

    it('effectsBatchAtomicAndSingleUndo', 0, () => {
      withDocument(60, 40, 'fx-batch', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const revision = Engine.revision(id);
        const effects = Engine.updateLayerEffectsBatch(id, backgroundId, JSON.stringify([
          { op: 'clear' },
          { op: 'add', kind: 'dropShadow' },
          { op: 'add', kind: 'stroke', enabled: false }
        ]));
        expect(effects.items.length).assertEqual(2);
        expect(effects.items[1].enabled).assertFalse();
        expect(Engine.revision(id)).assertEqual(revision + 1);
        Engine.undo(id);
        expect(Engine.layerEffects(id, backgroundId).items.length).assertEqual(0);

        const stable = Engine.revision(id);
        const message = messageOf(() => {
          Engine.updateLayerEffectsBatch(id, backgroundId, JSON.stringify([
            { op: 'add', kind: 'innerGlow' },
            { op: 'remove', index: 99 }
          ]));
        });
        expect(message.indexOf('effect index out of range') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(stable);
        expect(Engine.layerEffects(id, backgroundId).items.length).assertEqual(0);
      });
    });

    it('effectsBatchRestoresPresetKinds', 0, () => {
      withDocument(60, 40, 'fx-preset-batch', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const revision = Engine.revision(id);
        const effects = Engine.updateLayerEffectsBatch(id, backgroundId,
          '[{"op":"clear"},' +
          '{"op":"master","enabled":false},' +
          '{"op":"add","kind":"dropShadow","color":[0.1,0.2,0.3,1],"angle":45,"enabled":false},' +
          '{"op":"add","kind":"stroke","color":[0.2,0.3,0.4,1],"position":"center"},' +
          '{"op":"add","kind":"outerGlow","color":[0.3,0.4,0.5,1],"technique":"precise"},' +
          '{"op":"add","kind":"innerShadow","color":[0.4,0.5,0.6,1],"angle":60},' +
          '{"op":"add","kind":"innerGlow","color":[0.5,0.6,0.7,1],"source":"center"},' +
          '{"op":"add","kind":"gradientOverlay","angle":37,"gradientStyle":"radial","gradientStops":[{"p":0,"color":[0,0,0,1]},{"p":1,"color":[1,1,1,1]}]},' +
          '{"op":"add","kind":"bevelEmboss","bevelStyle":"emboss","bevelTechnique":"chiselHard","highlightColor":[0.6,0.7,0.8,1]}]');
        expect(effects.enabled).assertFalse();
        expect(effects.items.length).assertEqual(7);
        expect(effects.items[0].enabled).assertFalse();
        expect(effects.items[0].angle).assertEqual(45);
        expect(effects.items[1].position).assertEqual('center');
        expect(effects.items[2].technique).assertEqual('precise');
        expect(effects.items[4].source).assertEqual('center');
        const gradient = effects.items[5].gradient;
        expect(gradient !== undefined).assertTrue();
        if (gradient !== undefined) {
          expect(gradient.angle).assertEqual(37);
          expect(gradient.style).assertEqual('radial');
        }
        expect(effects.items[6].bevelTechnique).assertEqual('chiselHard');
        expect(Engine.revision(id)).assertEqual(revision + 1);
      });
    });

    it('effectsUnsupportedOpThrows', 0, () => {
      withDocument(60, 40, 'fx-bad', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        const message = messageOf(() => {
          Engine.updateLayerEffect(id, backgroundId, '{"op":"explode"}');
        });
        expect(message.indexOf('unsupported op') >= 0).assertTrue();
      });
    });

    it('effectsClearRemovesAll', 0, () => {
      withDocument(60, 40, 'fx-clear', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.updateLayerEffect(id, backgroundId, '{"op":"add","kind":"dropShadow"}');
        Engine.updateLayerEffect(id, backgroundId, '{"op":"add","kind":"stroke"}');
        const cleared = Engine.updateLayerEffect(id, backgroundId, '{"op":"clear"}');
        expect(cleared.items.length).assertEqual(0);
      });
    });
  });

  describe('AdjustmentTest', () => {
    it('adjustmentAddBrightnessContrast', 0, () => {
      withDocument(60, 40, 'adj', (id: number) => {
        Engine.addAdjustment(id, 'brightnessContrast', '{"brightness":0.25}');
        const info: DocumentInfo = Engine.info(id);
        expect(info.layers.length).assertEqual(2);
        expect(info.layers[0].kind).assertEqual('Adjustment');
      });
    });

    it('adjustmentUsesSelectionAsEditableMask', 0, () => {
      withDocument(60, 40, 'adj-local-mask', (id: number) => {
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        Engine.select(id, '{"kind":"rect","x0":10,"y0":10,"x1":30,"y1":30}');
        Engine.addAdjustment(id, 'invert', '{}');
        const layerId: number = findAdjustmentLayerId(Engine.info(id));
        const mask: LayerMaskInfo = Engine.layerMaskGet(id, layerId);
        expect(mask.present).assertTrue();
        expect(Engine.selectionInfo(id).active).assertFalse();

        const pixel = (pixels: ArrayBuffer, x: number, y: number): number => {
          return new Uint8Array(pixels)[(y * 60 + x) * 4];
        };
        const local: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        expect(pixel(before, 20, 20)).assertEqual(255);
        expect(pixel(local, 20, 20)).assertEqual(0);
        expect(pixel(local, 40, 20)).assertEqual(255);

        const zeroMask: LayerMaskInfo = Engine.layerMaskSet(id, layerId, '{"density":0}');
        expect(zeroMask.present).assertTrue();
        expect(zeroMask.enabled).assertTrue();
        expect(zeroMask.density).assertEqual(0);
        const zeroPixels: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        const zeroBytes: Uint8Array = new Uint8Array(zeroPixels);
        let zeroMismatch: number = 0;
        for (let i: number = 0; i < zeroBytes.length; i++) {
          const expected: number = i % 4 === 3 ? 255 : 0;
          if (zeroBytes[i] !== expected) {
            zeroMismatch++;
          }
        }
        expect(zeroMismatch).assertEqual(0);

        const fullMask: LayerMaskInfo = Engine.layerMaskSet(id, layerId, '{"density":1}');
        expect(fullMask.density).assertEqual(1);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 60, 40), local)).assertTrue();

        const halfMask: LayerMaskInfo = Engine.layerMaskSet(id, layerId, '{"density":0.5}');
        expect(halfMask.density).assertEqual(0.5);
        const halfMaskRead: LayerMaskInfo = Engine.layerMaskGet(id, layerId);
        expect(halfMaskRead.present).assertTrue();
        expect(halfMaskRead.enabled).assertTrue();
        expect(halfMaskRead.density).assertEqual(0.5);
        const half: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        expect(pixel(half, 20, 20)).assertEqual(0);
        expect(Math.abs(pixel(half, 40, 20) - 127) <= 2).assertTrue();
        Engine.undo(id);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 60, 40), local)).assertTrue();

        const stableRevision: number = Engine.revision(id);
        const message = messageOf(() => {
          Engine.layerMaskApply(id, layerId);
        });
        expect(message.indexOf('apply layer mask supports pixel layers only') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(stableRevision);
        Engine.layerMaskRemove(id, layerId);
        const unmasked: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        expect(pixel(unmasked, 20, 20)).assertEqual(0);
        expect(pixel(unmasked, 40, 20)).assertEqual(0);
      });
    });

    it('adjustmentRoundTrip', 0, () => {
      withDocument(60, 40, 'adj-read', (id: number) => {
        Engine.addAdjustment(id, 'brightnessContrast', '{"brightness":0.25,"contrast":-0.5}');
        const layerId: number = Engine.info(id).layers[0].id;
        const adjustment = Engine.adjustment(id, layerId);
        expect(adjustment.type).assertEqual('brightnessContrast');
        expect(adjustment.brightness).assertEqual(0.25);
        expect(adjustment.contrast).assertEqual(-0.5);
      });
    });

    it('adjustmentUnsupportedKindThrows', 0, () => {
      withDocument(60, 40, 'adj-bad', (id: number) => {
        const message = messageOf(() => {
          Engine.addAdjustment(id, 'glow', '{}');
        });
        expect(message.indexOf('unsupported adjustment: glow') >= 0).assertTrue();
        expect(Engine.info(id).layers.length).assertEqual(1);
      });
    });

    it('whiteBalanceRoundTripEditAndRenders', 0, () => {
      withDocument(60, 40, 'wb', (id: number) => {
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        Engine.addAdjustment(id, 'whiteBalance', '{"temperature":80,"tint":-15}');
        const layerId: number = Engine.info(id).layers[0].id;
        const adjustment = Engine.adjustment(id, layerId);
        expect(adjustment.type).assertEqual('whiteBalance');
        expect(adjustment.temperature).assertEqual(80);
        expect(adjustment.tint).assertEqual(-15);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 60, 40), before)).assertFalse();
        Engine.updateAdjustment(id, layerId, '{"temperature":-60,"tint":30}');
        const updated = Engine.adjustment(id, layerId);
        expect(updated.temperature).assertEqual(-60);
        expect(updated.tint).assertEqual(30);
      });
    });

    it('colorBalanceChannelMixerAndPhotoFilterRoundTrip', 0, () => {
      withDocument(60, 40, 'adj-more', (id: number) => {
        Engine.addAdjustment(id, 'colorBalance', '{"shadows":[10,0,-5],"midtones":[0,20,0],"highlights":[-30,0,15],"preserveLuminosity":true}');
        const balance = Engine.adjustment(id, Engine.info(id).layers[0].id);
        expect(balance.type).assertEqual('colorBalance');
        expect(balance.midtones ? balance.midtones[1] : 0).assertEqual(20);
        Engine.addAdjustment(id, 'channelMixer', '{"matrix":[[80,20,0,0],[0,100,0,0],[0,0,100,0]],"monochrome":false}');
        const mixer = Engine.adjustment(id, Engine.info(id).layers[0].id);
        expect(mixer.type).assertEqual('channelMixer');
        expect(mixer.matrix ? mixer.matrix[0][1] : 0).assertEqual(20);
        Engine.addAdjustment(id, 'photoFilter', '{"color":[1.0,0.83,0.28],"density":40,"preserveLuminosity":true}');
        const filter = Engine.adjustment(id, Engine.info(id).layers[0].id);
        expect(filter.type).assertEqual('photoFilter');
        expect(filter.density).assertEqual(40);
        expect(Engine.info(id).layers.length).assertEqual(4);
      });
    });

    it('stickerVectorPathCreatesShape', 0, () => {
      withDocument(120, 90, 'sticker-path', (id: number) => {
        const points: number[][] = [];
        for (let i = 0; i < 10; i++) {
          const angle = -Math.PI / 2 + i * Math.PI / 5;
          const r = i % 2 === 0 ? 40 : 16;
          points.push([60 + Math.cos(angle) * r, 45 + Math.sin(angle) * r]);
        }
        const out = Engine.vectorPathCreate(id, JSON.stringify({
          name: '贴纸 · 星', fill: [0.1, 0.82, 1.0, 1.0], points: points, closed: true
        }));
        expect(out.layerId > 0).assertTrue();
        expect(Engine.info(id).layers.length).assertEqual(2);
        let kind: string = '';
        for (const layer of Engine.info(id).layers) {
          if (layer.id === out.layerId) {
            kind = layer.kind;
          }
        }
        expect(kind).assertEqual('Shape');
      });
    });

    it('borderVectorPathRendersStroke', 0, () => {
      withDocument(80, 60, 'border-path', (id: number) => {
        const points: number[][] = [[4, 4], [76, 4], [76, 56], [4, 56]];
        const out = Engine.vectorPathCreate(id, JSON.stringify({
          name: '边框 · 黑', stroke: [0, 0, 0, 1], strokeWidth: 8, points: points, closed: true
        }));
        expect(out.layerId > 0).assertTrue();
        const pixels = Engine.renderPixels(id, 0, 0, 80, 60);
        const raw = new Uint8Array(pixels);
        expect(raw[0] < 40).assertTrue();
        expect(raw[1] < 40).assertTrue();
        expect(raw[2] < 40).assertTrue();
      });
    });

    it('offscreenCanvasPacksPng', 0, async () => {
      const canvas = new OffscreenCanvas(32, 32);
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = '#ff0000';
      ctx.fillRect(0, 0, 32, 32);
      const pixels = ctx.getImageData(0, 0, 32, 32);
      expect(pixels.data[0]).assertEqual(255);
      const init: image.InitializationOptions = {
        size: { width: 32, height: 32 },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: false
      };
      const composed = await image.createPixelMap(pixels.data.buffer as ArrayBuffer, init);
      const packer = image.createImagePacker();
      const png = await packer.packing(composed, { format: 'image/png', quality: 100 });
      const head = new Uint8Array(png);
      expect(head[0]).assertEqual(0x89);
      expect(head[1]).assertEqual(0x50);
      composed.release();
      packer.release();
    });

    it('vignetteRoundTrip', 0, () => {
      withDocument(60, 40, 'adj-vignette', (id: number) => {
        Engine.addAdjustment(id, 'vignette', '{"amount":60,"midpoint":40,"roundness":80,"feather":30}');
        const v = Engine.adjustment(id, Engine.info(id).layers[0].id);
        expect(v.type).assertEqual('vignette');
        expect(v.amount).assertEqual(60);
        expect(v.midpoint).assertEqual(40);
        expect(v.roundness).assertEqual(80);
        expect(v.feather).assertEqual(30);
      });
    });

    it('blackWhiteGradientMapAndColorLookupRoundTrip', 0, () => {
      withDocument(60, 40, 'adj-color', (id: number) => {
        const backgroundId: number = Engine.info(id).layers[0].id;
        Engine.paintStroke(id, backgroundId,
          '{"size":12,"hardness":1,"opacity":1,"flow":1,"spacing":0.1,"pressureSize":false,"erase":false,"color":[0.8,0.4,0.2,1]}',
          '[{"x":10,"y":20},{"x":50,"y":20}]');
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        Engine.addAdjustment(id, 'blackWhite', '{"weights":[70,20,50,-10,90,130],"tinted":true,"tintColor":[0.9,0.7,0.5]}');
        const blackWhite = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(blackWhite.type).assertEqual('blackWhite');
        expect(blackWhite.weights ? blackWhite.weights[0] : 0).assertEqual(70);
        expect(blackWhite.tinted).assertTrue();
        expect(Math.abs((blackWhite.tintColor ? blackWhite.tintColor[1] : 0) - 0.7) < 0.001).assertTrue();
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 60, 40), before)).assertFalse();
        Engine.updateAdjustment(id, findAdjustmentLayerId(Engine.info(id)), '{"weights":[40,60,40,60,20,80],"tinted":false,"tintColor":[0.882,0.827,0.702]}');
        expect(Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id))).tinted).assertFalse();

        Engine.addAdjustment(id, 'gradientMap', '{"stops":[{"location":0,"color":[0.1,0.2,0.3]},{"location":1,"color":[0.8,0.7,0.6]}],"reverse":true,"dither":true}');
        const gradient = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(gradient.type).assertEqual('gradientMap');
        expect(gradient.gradientStops ? gradient.gradientStops.length : 0).assertEqual(2);
        expect(gradient.reverse).assertTrue();
        expect(gradient.dither).assertTrue();

        Engine.addAdjustment(id, 'colorLookup', '{"lut":"dayForNight","lookupTetrahedral":true,"dither":true}');
        const lookup = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(lookup.type).assertEqual('colorLookup');
        expect(lookup.lut).assertEqual('dayForNight');
        expect(lookup.lookupSize).assertEqual(33);
        expect(lookup.lookupTetrahedral).assertTrue();
        expect(lookup.dither).assertTrue();
        Engine.updateAdjustment(id, findAdjustmentLayerId(Engine.info(id)), '{"lut":"warm","lookupTetrahedral":false,"dither":false}');
        const updated = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(updated.lut).assertEqual('warm');
        expect(updated.lookupTetrahedral).assertFalse();
        expect(Engine.info(id).layers.length).assertEqual(4);
      });
    });

    it('hueRangesAndSelectiveColorRoundTrip', 0, () => {
      withDocument(60, 40, 'adj-selective', (id: number) => {
        const before: ArrayBuffer = Engine.renderPixels(id, 0, 0, 60, 40);
        const ranges: HueRangeInfo[] = [
          { hue: 20, saturation: 35, lightness: -10, bounds: [-30, 0, 30, 60] },
          { hue: -15, saturation: 25, lightness: 5, bounds: [15, 45, 75, 105] },
          { hue: 0, saturation: 0, lightness: 0, bounds: [75, 105, 135, 165] },
          { hue: 0, saturation: 0, lightness: 0, bounds: [135, 165, 195, 225] },
          { hue: 0, saturation: 0, lightness: 0, bounds: [195, 225, 255, 285] },
          { hue: 0, saturation: 0, lightness: 0, bounds: [255, 285, 315, 345] }
        ];
        Engine.addAdjustment(id, 'hueSaturation', JSON.stringify({
          hue: 0, saturation: 0, lightness: 0, colorize: false, ranges
        }));
        const hue = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(hue.hueRanges?.length).assertEqual(6);
        expect(hue.hueRanges ? hue.hueRanges[0].hue : 0).assertEqual(20);
        expect(hue.hueRanges ? hue.hueRanges[1].saturation : 0).assertEqual(25);
        expect(hue.hueRanges ? hue.hueRanges[0].bounds[0] : 0).assertEqual(-30);

        const adjustments: number[][] = defaultSelectiveAdjustments();
        adjustments[0] = [15, -20, 35, -5];
        adjustments[6] = [-10, 5, -15, 20];
        adjustments[8] = [40, 25, -30, 10];
        Engine.addAdjustment(id, 'selectiveColor', JSON.stringify({ relative: false, adjustments }));
        const selective = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(selective.type).assertEqual('selectiveColor');
        expect(selective.selectiveRelative).assertFalse();
        expect(selective.selectiveAdjustments?.length).assertEqual(9);
        expect(selective.selectiveAdjustments ? selective.selectiveAdjustments[0][1] : 0).assertEqual(-20);
        expect(selective.selectiveAdjustments ? selective.selectiveAdjustments[8][2] : 0).assertEqual(-30);
        expect(pixelsEqual(Engine.renderPixels(id, 0, 0, 60, 40), before)).assertFalse();

        adjustments[6] = [5, -10, 20, -30];
        Engine.updateAdjustment(id, findAdjustmentLayerId(Engine.info(id)),
          JSON.stringify({ method: 'absolute', whites: adjustments[6] }));
        const updated = Engine.adjustment(id, findAdjustmentLayerId(Engine.info(id)));
        expect(updated.selectiveRelative).assertFalse();
        expect(updated.selectiveAdjustments ? updated.selectiveAdjustments[6][3] : 0).assertEqual(-30);
        expect(updated.selectiveAdjustments ? updated.selectiveAdjustments[0][0] : 0).assertEqual(15);
        expect(Engine.info(id).layers.length).assertEqual(3);
      });
    });

    it('levelsRoundTripRenderAndUndo', 0, () => {
      withDocument(40, 30, 'levels', (id: number) => {
        const params: LevelsAdjustmentInfo = {
          type: 'levels',
          master: { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0.25, outWhite: 0.5 },
          perChannel: [
            { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0, outWhite: 1 },
            { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0, outWhite: 1 },
            { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0, outWhite: 1 }
          ],
          space: 'rgb',
          black: { inBlack: 0, inWhite: 1, gamma: 1, outBlack: 0, outWhite: 1 }
        };
        Engine.addAdjustment(id, 'levels', JSON.stringify(params));
        const layerId: number = findAdjustmentLayerId(Engine.info(id));
        const levels = Engine.adjustment(id, layerId).levelsData;
        expect(levels !== undefined).assertTrue();
        if (levels !== undefined) {
          expect(levels.master.outBlack).assertEqual(0.25);
          expect(levels.perChannel.length).assertEqual(3);
          expect(levels.space).assertEqual('rgb');
        }
        const pixel = new Uint8Array(Engine.renderPixels(id, 20, 15, 1, 1));
        expect(Math.abs(pixel[0] - 128) <= 1).assertTrue();
        expect(Math.abs(pixel[1] - 128) <= 1).assertTrue();
        expect(Math.abs(pixel[2] - 128) <= 1).assertTrue();

        const update: LevelsAdjustmentInfo = {
          type: 'levels',
          master: { inBlack: 0, inWhite: 1, gamma: 2, outBlack: 0, outWhite: 1 },
          perChannel: params.perChannel,
          space: 'lab',
          black: params.black
        };
        Engine.updateAdjustment(id, layerId, JSON.stringify(update));
        expect(Engine.adjustment(id, layerId).levelsData?.master.gamma).assertEqual(2);
        expect(Engine.adjustment(id, layerId).levelsData?.space).assertEqual('lab');
        Engine.undo(id);
        expect(Engine.adjustment(id, layerId).levelsData?.master.gamma).assertEqual(1);
        Engine.redo(id);
        expect(Engine.adjustment(id, layerId).levelsData?.space).assertEqual('lab');
      });
    });

    it('levelsRejectsInvalidChannelWithoutRevision', 0, () => {
      withDocument(40, 30, 'levels-invalid', (id: number) => {
        Engine.addAdjustment(id, 'levels', '{}');
        const layerId: number = Engine.info(id).layers[0].id;
        const before: number = Engine.revision(id);
        const message = messageOf(() => {
          Engine.updateAdjustment(id, layerId, '{"master":{"inBlack":0.8,"inWhite":0.2}}');
        });
        expect(message.indexOf('inBlack must be less than inWhite') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(before);
      });
    });

    it('curvesChannelOrderAndPencilRoundTrip', 0, () => {
      withDocument(40, 30, 'curves', (id: number) => {
        const identity: CurvePointInfo[] = [{ input: 0, output: 0 }, { input: 1, output: 1 }];
        const params: CurvesAdjustmentInfo = {
          type: 'curves',
          master: identity,
          perChannel: [
            [{ input: 0, output: 0 }, { input: 1, output: 0 }],
            identity,
            identity
          ],
          space: 'rgb',
          black: identity,
          pencil: false
        };
        Engine.addAdjustment(id, 'curves', JSON.stringify(params));
        const layerId: number = findAdjustmentLayerId(Engine.info(id));
        const curves = Engine.adjustment(id, layerId).curvesData;
        expect(curves !== undefined).assertTrue();
        if (curves !== undefined) {
          expect(curves.master.length).assertEqual(2);
          expect(curves.perChannel[0][1].output).assertEqual(0);
        }
        const pixel = new Uint8Array(Engine.renderPixels(id, 20, 15, 1, 1));
        // 8-bit 量化允许 1 的舍入误差（曲线输出 0 命中 0/1 边界）。
        expect(pixel[0] <= 1).assertTrue();
        expect(pixel[1]).assertEqual(255);
        expect(pixel[2]).assertEqual(255);

        const channelProbe: CurvePointInfo[] = [{ input: 0, output: 0.2 }, { input: 1, output: 0.2 }];
        const update: CurvesAdjustmentInfo = {
          type: 'curves',
          master: [
            { input: 0, output: 0 },
            { input: 0.25, output: 0.95 },
            { input: 0.75, output: 0.05 },
            { input: 1, output: 1 }
          ],
          perChannel: [channelProbe, identity, identity],
          space: params.space,
          black: params.black,
          pencil: false
        };
        Engine.updateAdjustment(id, layerId, JSON.stringify(update));
        const smooth = new Uint8Array(Engine.renderPixels(id, 20, 15, 1, 1));
        expect(Math.abs(smooth[0] - 220) <= 2).assertTrue();
        const pencilUpdate: CurvesAdjustmentInfo = {
          type: 'curves',
          master: update.master,
          perChannel: update.perChannel,
          space: update.space,
          black: update.black,
          pencil: true
        };
        Engine.updateAdjustment(id, layerId, JSON.stringify(pencilUpdate));
        const pencil = new Uint8Array(Engine.renderPixels(id, 20, 15, 1, 1));
        expect(Math.abs(pencil[0] - 194) <= 2).assertTrue();

        const cmykUpdate: CurvesAdjustmentInfo = {
          type: 'curves',
          master: pencilUpdate.master,
          perChannel: pencilUpdate.perChannel,
          space: 'cmyk',
          black: pencilUpdate.black,
          pencil: true
        };
        Engine.updateAdjustment(id, layerId, JSON.stringify(cmykUpdate));
        const updated = Engine.adjustment(id, layerId).curvesData;
        expect(updated?.pencil).assertTrue();
        expect(updated?.space).assertEqual('cmyk');
        Engine.undo(id);
        expect(Engine.adjustment(id, layerId).curvesData?.pencil).assertTrue();
        expect(Engine.adjustment(id, layerId).curvesData?.space).assertEqual('rgb');
        Engine.redo(id);
        expect(Engine.adjustment(id, layerId).curvesData?.pencil).assertTrue();
        expect(Engine.adjustment(id, layerId).curvesData?.space).assertEqual('cmyk');
      });
    });

    it('curvesRejectDuplicateInputAndWrongChannelCount', 0, () => {
      withDocument(40, 30, 'curves-invalid', (id: number) => {
        const before: number = Engine.revision(id);
        const duplicate = messageOf(() => {
          Engine.addAdjustment(id, 'curves', '{"master":[{"input":0.5,"output":0},{"input":0.5,"output":1}]}');
        });
        expect(duplicate.indexOf('strictly increasing') >= 0).assertTrue();
        const roundedDuplicate = messageOf(() => {
          Engine.addAdjustment(id, 'curves', '{"master":[{"input":0.5,"output":0},{"input":0.5000000001,"output":1}]}');
        });
        expect(roundedDuplicate.indexOf('strictly increasing') >= 0).assertTrue();
        const channels = messageOf(() => {
          Engine.addAdjustment(id, 'curves', '{"perChannel":[{},{}]}');
        });
        expect(channels.indexOf('three channels') >= 0).assertTrue();
        expect(Engine.revision(id)).assertEqual(before);
        expect(Engine.info(id).layers.length).assertEqual(1);
      });
    });
  });

  describe('HistogramTest', () => {
    it('histogramCountsCompositedBinsAndStaysReadOnly', 0, async () => {
      const created = Engine.newDocument(64, 64, 'histogram');
      try {
        Engine.shapeCreate(created.id, '{"kind":"rect","x":16,"y":16,"w":16,"h":16,"fill":[1,0,0,1],"strokeWidth":0}');
        const before: number = Engine.revision(created.id);
        const hist = await Engine.histogram(created.id);
        expect(hist.width).assertEqual(64);
        expect(hist.height).assertEqual(64);
        expect(hist.rgb.length).assertEqual(3);
        expect(hist.rgb[0].length).assertEqual(256);
        expect(hist.samples).assertEqual(4096);
        expect(hist.rgb[0][255] >= 256).assertTrue();
        expect(hist.rgb[1][0]).assertEqual(256);
        expect(hist.rgb[2][0]).assertEqual(256);
        expect(Engine.revision(created.id)).assertEqual(before);
        await Engine.histogram(created.id);
        expect(Engine.revision(created.id)).assertEqual(before);
      } finally {
        Engine.close(created.id);
      }
    });
  });

  describe('MetadataTest', () => {
    it('metadataReportsDocumentBasicsAndMissingExif', 0, () => {
      const created = Engine.newDocument(64, 48, 'metadata');
      try {
        const meta = Engine.metadata(created.id);
        expect(meta.width).assertEqual(64);
        expect(meta.height).assertEqual(48);
        expect(meta.layers).assertEqual(1);
        expect(meta.mode.length > 0).assertTrue();
        expect(meta.depth.length > 0).assertTrue();
        expect(meta.selection).assertFalse();
        expect(meta.iccBytes).assertEqual(0);
        expect(meta.iccName).assertEqual('');
        expect(meta.iccColorSpace).assertEqual('');
        expect(meta.iccManaged).assertFalse();
        expect(meta.xmp).assertFalse();
        expect(meta.exif === undefined).assertTrue();
      } finally {
        Engine.close(created.id);
      }
    });
  });

  // C-COMPARE-UI@1 §1：对比快照的引擎侧性质——全画布 renderPixels 只读幂等（快照源路径）。
  describe('CompareSnapshotTest', () => {
    it('renderPixelsFullCanvasIdempotentAndReadOnly', 0, () => {
      withDocument(64, 48, 'cmp', (id: number) => {
        const before: number = Engine.revision(id);
        const first = new Uint8Array(Engine.renderPixels(id, 0, 0, 64, 48));
        const second = new Uint8Array(Engine.renderPixels(id, 0, 0, 64, 48));
        expect(Engine.revision(id)).assertEqual(before);
        expect(first.length).assertEqual(64 * 48 * 4);
        expect(second.length).assertEqual(first.length);
        let same: boolean = true;
        for (let i = 0; i < first.length; i++) {
          if (first[i] !== second[i]) {
            same = false;
            break;
          }
        }
        expect(same).assertTrue();
      });
    });
  });
}