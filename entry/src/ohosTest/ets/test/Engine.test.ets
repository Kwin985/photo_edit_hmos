/*
 * Engine 层（entry/src/main/ets/engine/Engine.ets）无 UI 回归。
 *
 * 只覆盖不依赖 UI 会话状态的纯逻辑：错误分支、纯函数 flattenLayers、以及用
 * newDocument 在内存里建文档后验证 guides 读写与蒙版初始态。
 *
 * 手动运行步骤（命令行可用时）：
 *   1) 构建测试包（工程根）：
 *      hvigorw assembleHap --mode module -p module=entry@ohosTest -p buildMode=debug
 *   2) 安装测试 HAP 后执行：
 *      hdc -t 127.0.0.1:5555 shell aa test -b com.kwin.photocraft -m entry_test \
 *        -s unittest OpenHarmonyTestRunner -s class EngineTest
 *   3) 输出中出现 EngineTest 的用例结果即表示执行；若报 test runner 不存在，
 *      说明工程缺少 entry/src/ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets。
 */
import { describe, it, expect } from '@ohos/hypium';
import { Engine, flattenLayers, visibleRectLeavesTile, perspectiveQuadValid, perspectiveQuadSize, extendBackgroundMargins, LayerInfo } from '../../../main/ets/engine/Engine';
import { FILTERS, buildFilterArgs, wholeStepDomain, wholeStepValue, visibleFiltersInGroup, firstVisibleFilter, sanitizeHiddenFilterIds } from '../../../main/ets/engine/FilterCatalog';
import { GALLERY_PRESETS, buildGalleryArgs } from '../../../main/ets/engine/GalleryCatalog';

/** 执行动作并返回其抛出的错误信息；未抛错时返回空串。 */
function caughtMessage(action: () => void): string {
  try {
    action();
  } catch (error) {
    return error instanceof Error ? error.message : String(error);
  }
  return '';
}

/** 执行异步动作并返回其抛出的错误信息；未抛错时返回空串。 */
async function caughtMessageAsync(action: () => Promise<void>): Promise<string> {
  try {
    await action();
  } catch (error) {
    return error instanceof Error ? error.message : String(error);
  }
  return '';
}

interface CafStrokeTest {
  mode: string;
  size: number;
  points: number[][];
}

interface CafParamsTest {
  samplingStrokes: CafStrokeTest[];
}

interface GalleryEffectArgsTest {
  filter: string;
  seed?: number;
}

interface GalleryArgsTest {
  effects: GalleryEffectArgsTest[];
}

interface PuppetPinTest {
  src: number[];
  dst: number[];
}

interface PuppetParamsTest {
  pins: PuppetPinTest[];
  mode: string;
  density: string;
  expansion: number;
}

interface WarpPreviewPuppetTest {
  kind: string;
  pins: PuppetPinTest[];
  side: number;
}

interface HdrToningParamsTest {
  filter: string;
  radius: number;
  strength: number;
  gamma: number;
  exposure: number;
  detail: number;
  shadow: number;
  highlight: number;
  vibrance: number;
  saturation: number;
  curve: number[][];
}

/** 构造最简图层，供 flattenLayers 的结构化断言使用。 */
function makeLayer(id: number, isGroup: boolean, expanded: boolean, children: LayerInfo[]): LayerInfo {
  return {
    id: id,
    name: 'Layer' + id,
    kind: isGroup ? 'Group' : 'Raster',
    visible: true,
    opacity: 1,
    fillOpacity: 1,
    blend: 'Normal',
    clipped: false,
    depth: 0,
    isGroup: isGroup,
    expanded: expanded,
    children: children
  };
}

export default function engineTest() {
  describe('EngineTest', () => {
    it('infoUnknownDocumentThrows', 0, () => {
      // Engine.ets:627-633 -> pc_info 对未打开文档返回 fail("document N is not open")，故 ArkTS 抛错。
      const message: string = caughtMessage(() => {
        Engine.info(0);
      });
      expect(message.length > 0).assertTrue();
    });

    it('guidesGetUnknownDocumentThrows', 0, () => {
      // Engine.ets:1010-1016 -> pc_guides_get 的 s.entry(id) 失败即 fail，不返回默认结构。
      const message: string = caughtMessage(() => {
        Engine.guidesGet(0);
      });
      expect(message.length > 0).assertTrue();
    });

    it('layerTransformInvalidScaleThrows', 0, () => {
      // 参数校验先于文档查找（native lib.rs:4931-4937），scaleX=0 不在 0.01..100 内。
      const message: string = caughtMessage(() => {
        Engine.layerTransform(0, 1, '{"scaleX":0}');
      });
      expect(message.length > 0).assertTrue();
      expect(message.indexOf('invalid transform') >= 0).assertTrue();
    });

    it('layerTransformMalformedJsonThrows', 0, () => {
      // JSON 解析失败与数值越界共用同一文案（native lib.rs:4919-4922）。
      const message: string = caughtMessage(() => {
        Engine.layerTransform(0, 1, 'not-json');
      });
      expect(message.length > 0).assertTrue();
      expect(message.indexOf('invalid transform') >= 0).assertTrue();
    });

    it('layerMaskGetUnknownDocumentThrows', 0, () => {
      // Engine.ets:895-901 -> pc_layer_mask_get 先查文档（lib.rs:2111-2114），文档不存在直接 fail。
      const message: string = caughtMessage(() => {
        Engine.layerMaskGet(0, 1);
      });
      expect(message.length > 0).assertTrue();
      expect(message.indexOf('document 0 is not open') >= 0).assertTrue();
    });

    it('configureMemoryZeroRestoresDefaults', 0, () => {
      // 全 0 + 空目录 = 恢复 crate 默认（回退点）：不抛错、无 warning，进程级预算回到默认档。
      const warnings: string[] = Engine.configureMemory('', 0, 0, 0);
      expect(warnings.length).assertEqual(0);
    });

    it('memoryAvailableReportsUsableRamOnDevice', 0, () => {
      // 真机回归：HarmonyOS 的 memory cgroup 挂在 /dev/memcg 且应用不可读，必须回退 host
      // MemAvailable；若报 0，PSD/PSB 与大 PNG 流式导入会被 0 字节预算全部拒绝。
      const m = Engine.memoryAvailable();
      expect(m.constraintUnreadable).assertFalse();
      expect(m.availableRam !== null).assertTrue();
      expect((m.availableRam ?? 0) > 256 * 1024 * 1024).assertTrue();
    });

    it('flattenLayersEmptyStaysEmpty', 0, () => {
      expect(flattenLayers([], 0).length).assertEqual(0);
    });

    it('flattenLayersNestedDepthAndCollapse', 0, () => {
      const leafA: LayerInfo = makeLayer(2, false, true, []);
      const leafB: LayerInfo = makeLayer(3, false, true, []);
      const openGroup: LayerInfo = makeLayer(1, true, true, [leafA, leafB]);

      // 展开的组：组行 + 两个子行，子行深度 = 父深度 + 1（Engine.ets:1046-1068）。
      const openRows: LayerInfo[] = flattenLayers([openGroup], 0);
      expect(openRows.length).assertEqual(3);
      expect(openRows[0].id).assertEqual(1);
      expect(openRows[0].depth).assertEqual(0);
      expect(openRows[1].depth).assertEqual(1);
      expect(openRows[2].depth).assertEqual(1);

      // 折叠的组：保留组行但不展开子层（Engine.ets:1064）。
      const collapsedGroup: LayerInfo = makeLayer(1, true, false, [leafA, leafB]);
      const collapsedRows: LayerInfo[] = flattenLayers([collapsedGroup], 0);
      expect(collapsedRows.length).assertEqual(1);
      expect(collapsedRows[0].id).assertEqual(1);
    });

    it('guidesRoundTripOnNewDocument', 0, () => {
      // newDocument 在 native 内存里建文档，不依赖 UI 会话；结束必须 close 防泄漏。
      const created = Engine.newDocument(64, 48, 'guides-test');
      const docId: number = created.id;
      try {
        const initial = Engine.guidesGet(docId);
        expect(initial.origin.length).assertEqual(2);

        const updated = Engine.guidesSet(docId, '{"horizontal":[20,10],"origin":[5,6]}');
        expect(updated.horizontal.length).assertEqual(2);
        // native 对参考线做排序去重（lib.rs 的 sorted_unique）。
        expect(updated.horizontal[0]).assertEqual(10);
        expect(updated.horizontal[1]).assertEqual(20);
        expect(updated.origin[0]).assertEqual(5);
        expect(updated.origin[1]).assertEqual(6);

        const readBack = Engine.guidesGet(docId);
        expect(readBack.horizontal.length).assertEqual(2);
        expect(readBack.horizontal[1]).assertEqual(20);
        expect(readBack.origin[0]).assertEqual(5);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerMaskInitialStateOnNewDocument', 0, () => {
      // 新建文档默认只有 Background 层；任何存在图层都可读蒙版，无蒙版时返回缺省值
      // （Engine.ets:544-552 的 normalizeLayerMask）。
      const created = Engine.newDocument(64, 48, 'mask-test');
      const docId: number = created.id;
      try {
        const info = Engine.info(docId);
        expect(info.layers.length).assertEqual(1);
        const layerId: number = info.layers[0].id;

        const mask = Engine.layerMaskGet(docId, layerId);
        expect(mask.present).assertFalse();
        expect(mask.enabled).assertTrue();
        expect(mask.linked).assertTrue();
        expect(mask.density).assertEqual(1);
        expect(mask.feather).assertEqual(0);
      } finally {
        Engine.close(docId);
      }
    });

    it('guidesUndoRedoChainStepsIndividually', 0, () => {
      // 多条参考线撤销链逐项验（B5）：每次 guidesSet 占一个 checkpoint（lib.rs:4699），
      // undo 必须逐项回退、redo 逐项恢复；同值是空操作（lib.rs:4695），故每次值不同。
      const created = Engine.newDocument(64, 48, 'guides-undo-chain');
      const docId: number = created.id;
      try {
        // 三次全量替换 → 三个独立 checkpoint。
        Engine.guidesSet(docId, '{"horizontal":[10]}');
        Engine.guidesSet(docId, '{"horizontal":[10,20]}');
        Engine.guidesSet(docId, '{"horizontal":[10,20,30]}');
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(3);

        // undo 逐项回退：30 → 20 → 10 → 空。
        Engine.undo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(2);
        Engine.undo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(1);
        Engine.undo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(0);

        // redo 逐项恢复：空 → 10 → 20 → 30。
        Engine.redo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(1);
        Engine.redo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(2);
        Engine.redo(docId);
        expect(Engine.guidesGet(docId).horizontal.length).assertEqual(3);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformScaleBoundary10', 0, () => {
      // B7：UI 缩放滑块下限 10% → 引擎 scaleX=0.1，在 0.01..100 内应成功（lib.rs:5098）。
      const created = Engine.newDocument(64, 48, 'transform-scale-10');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"scaleX":0.1}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.scaleX).assertEqual(0.1);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformScaleBoundary400', 0, () => {
      // B7：UI 缩放滑块上限 400% → 引擎 scaleX=4.0，在 0.01..100 内应成功（lib.rs:5098）。
      const created = Engine.newDocument(64, 48, 'transform-scale-400');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"scaleX":4.0}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.scaleX).assertEqual(4.0);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformScaleBelowMinThrows', 0, () => {
      // B7：scaleX=0.009 < 0.01 下限，应抛 "invalid transform"（lib.rs:5098-5104）。
      const created = Engine.newDocument(64, 48, 'transform-scale-below-min');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const message: string = caughtMessage(() => {
          Engine.layerTransform(docId, layerId, '{"scaleX":0.009}');
        });
        expect(message.indexOf('invalid transform') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformAngleBoundary180', 0, () => {
      // B7：UI 角度滑块上限 180°，在 -3600..3600 内应成功（lib.rs:5100）。
      const created = Engine.newDocument(64, 48, 'transform-angle-180');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"angle":180}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.angle).assertEqual(180);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformAngleBoundary200', 0, () => {
      // B7：angle=200° 超出 UI 滑块范围但在引擎 -3600..3600 内，应成功（lib.rs:5100）。
      const created = Engine.newDocument(64, 48, 'transform-angle-200');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"angle":200}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.angle).assertEqual(200);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformAngleBoundaryNeg180', 0, () => {
      // B7：UI 角度滑块下限 -180°，应成功。
      const created = Engine.newDocument(64, 48, 'transform-angle-neg180');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"angle":-180}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.angle).assertEqual(-180);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerTransformAngleBoundaryNeg200', 0, () => {
      // angle=-200° 超出 UI 滑块范围但在引擎范围内，应成功。
      const created = Engine.newDocument(64, 48, 'transform-angle-neg200');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const result = Engine.layerTransform(docId, layerId, '{"angle":-200}');
        expect(result.bounds.length).assertEqual(4);
        expect(result.angle).assertEqual(-200);
      } finally {
        Engine.close(docId);
      }
    });

    // ──────────────────────────────────────────────────────────────────────
    // A1 矢量绘图（1.0.2）：vectorPathCreate/Edit/Rasterize/ToSelection
    // ──────────────────────────────────────────────────────────────────────

    it('vectorPathCreateOnNewDocument', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-create');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        expect(out.layerId > 0).assertTrue();
        expect(out.info.layers.length >= 1).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathEditAddAnchor', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-add-anchor');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const info = Engine.vectorPathEdit(docId,
          '{"op":"addAnchor","layerId":' + out.layerId + ',"subpathIndex":0,"knotIndex":0,"anchor":[10,20]}');
        expect(info.layers.length >= 1).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathEditUnsupportedOpThrows', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-bad-op');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const message: string = caughtMessage(() => {
          Engine.vectorPathEdit(docId, '{"op":"bogus","layerId":' + out.layerId + '}');
        });
        expect(message.indexOf('unsupported vector path op') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathEditNonShapeLayerThrows', 0, () => {
      // Background 层 kind=Pixel，vectorPathEdit 应报「not a vector/shape layer」。
      const created = Engine.newDocument(64, 48, 'vp-non-shape');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const message: string = caughtMessage(() => {
          Engine.vectorPathEdit(docId,
            '{"op":"addAnchor","layerId":' + layerId + ',"subpathIndex":0,"knotIndex":0,"anchor":[1,2]}');
        });
        expect(message.indexOf('not a vector/shape layer') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathRasterizeOnCreatedPath', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-rasterize');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const info = Engine.vectorPathRasterize(docId, '{"layerId":' + out.layerId + '}');
        expect(info.layers.length >= 1).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathToSelectionOnClosedPath', 0, () => {
      // 闭合三角形路径转选区，填充面积非零 → active=true。
      const created = Engine.newDocument(64, 48, 'vp-to-sel');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const layerId: number = out.layerId;
        Engine.vectorPathEdit(docId,
          '{"op":"addAnchor","layerId":' + layerId + ',"subpathIndex":0,"knotIndex":0,"anchor":[10,10]}');
        Engine.vectorPathEdit(docId,
          '{"op":"addAnchor","layerId":' + layerId + ',"subpathIndex":0,"knotIndex":1,"anchor":[50,10]}');
        Engine.vectorPathEdit(docId,
          '{"op":"addAnchor","layerId":' + layerId + ',"subpathIndex":0,"knotIndex":2,"anchor":[30,50]}');
        Engine.vectorPathEdit(docId,
          '{"op":"setClosed","layerId":' + layerId + ',"subpathIndex":0,"closed":true}');
        const sel = Engine.vectorPathToSelection(docId, layerId, 'replace', 0);
        expect(sel.active).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathToSelectionInvalidModeThrows', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-bad-mode');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const message: string = caughtMessage(() => {
          Engine.vectorPathToSelection(docId, out.layerId, 'bogus', 0);
        });
        expect(message.indexOf('mode must be') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('vectorPathCreateOnClosedDocumentThrows', 0, () => {
      const created = Engine.newDocument(64, 48, 'vp-closed');
      const docId: number = created.id;
      Engine.close(docId);
      const message: string = caughtMessage(() => {
        Engine.vectorPathCreate(docId, '{}');
      });
      expect(message.length > 0).assertTrue();
    });

    // ──────────────────────────────────────────────────────────────────────
    // D2 智能抠图（1.0.2）：cutoutRemoveBackground 错误分支
    // ──────────────────────────────────────────────────────────────────────

    it('cutoutRejectsNonRasterLayer', 0, async () => {
      // 矢量层调抠图报「仅支持像素图层」。
      const created = Engine.newDocument(64, 48, 'cutout-shape');
      const docId: number = created.id;
      try {
        const out = Engine.vectorPathCreate(docId, '{}');
        const message: string = await caughtMessageAsync(async () => {
          await Engine.cutoutRemoveBackground(docId, out.layerId, true);
        });
        expect(message.indexOf('像素图层') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('previewCutoutReturnsPngWithoutMutation', 0, async () => {
      const created = Engine.newDocument(64, 48, 'cutout-preview');
      const docId: number = created.id;
      const layerId: number = created.info.layers[0].id;
      try {
        const before = Engine.history(docId);
        const png: ArrayBuffer = await Engine.previewCutout(docId, layerId, 0, 0, 32, 0);
        const head = new Uint8Array(png);
        expect(head[0]).assertEqual(0x89);
        expect(head[1]).assertEqual(0x50);
        const after = Engine.history(docId);
        expect(after.undo.length).assertEqual(before.undo.length);
        expect(after.redo.length).assertEqual(before.redo.length);
      } finally {
        Engine.close(docId);
      }
    });

    it('cutoutUnknownDocumentThrows', 0, async () => {
      const created = Engine.newDocument(64, 48, 'cutout-closed');
      const docId: number = created.id;
      Engine.close(docId);
      const message: string = await caughtMessageAsync(async () => {
        await Engine.cutoutRemoveBackground(docId, 1, true);
      });
      expect(message.length > 0).assertTrue();
    });

    // ──────────────────────────────────────────────────────────────────────
    // G1 PSD 导出验证（1.1.0）：证明 PSD 导出链路通（签名检查）
    // ──────────────────────────────────────────────────────────────────────

    it('exportImagePsdSignature', 0, async () => {
      // PSD 文件以 '8BPS' 签名开头；验证 pc_export 的 psd 分支产出合法 PSD 字节。
      const created = Engine.newDocument(64, 48, 'export-psd');
      const docId: number = created.id;
      try {
        const bytes = await Engine.exportImage(docId, 'psd', 90);
        expect(bytes.byteLength > 0).assertTrue();
        const view = new Uint8Array(bytes);
        expect(view[0]).assertEqual(0x38); // '8'
        expect(view[1]).assertEqual(0x42); // 'B'
        expect(view[2]).assertEqual(0x50); // 'P'
        expect(view[3]).assertEqual(0x53); // 'S'
      } finally {
        Engine.close(docId);
      }
    });

    it('psdExportKeepsEditableLayerEffects', 0, async () => {
      // #16946/#25941：PSD 导出写 lfx2 与 0x20 效果标志；重新打开后投影仍是可编辑样式。
      const created = Engine.newDocument(48, 36, 'psd-fx');
      const docId: number = created.id;
      try {
        const layerId: number = Engine.createLayer(docId, 0, 'styled').layerId;
        const fx = Engine.updateLayerEffect(docId, layerId, JSON.stringify({ op: 'add', kind: 'dropShadow' }));
        expect(fx.items.length).assertEqual(1);
        expect(fx.items[0].kind).assertEqual('dropShadow');
        const bytes = await Engine.exportImage(docId, 'psd', 90);
        const opened = await Engine.open('psd-fx.psd', bytes);
        try {
          const styled = opened.info.layers.find((l) => l.name === 'styled');
          expect(styled !== undefined).assertTrue();
          const back = Engine.layerEffects(opened.id, styled!.id);
          expect(back.items.length).assertEqual(1);
          expect(back.items[0].kind).assertEqual('dropShadow');
          expect(Math.abs(back.items[0].distance - fx.items[0].distance) < 1e-3).assertTrue();
        } finally {
          Engine.close(opened.id);
        }
      } finally {
        Engine.close(docId);
      }
    });

    it('exportImagePngNonEmpty', 0, async () => {
      const created = Engine.newDocument(64, 48, 'export-png');
      const docId: number = created.id;
      try {
        const bytes = await Engine.exportImage(docId, 'png', 90);
        expect(bytes.byteLength > 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('webpExportRespectsQuality', 0, async () => {
      const created = Engine.newDocument(64, 48, 'export-webp-q');
      const docId: number = created.id;
      try {
        // 纯色白底的有损编码在高低质量下可能同尺寸，加两个色块制造纹理。
        Engine.shapeCreate(docId, '{"kind":"rect","x":4,"y":4,"w":24,"h":18,"fill":[1,0,0,1]}');
        Engine.shapeCreate(docId, '{"kind":"rect","x":30,"y":20,"w":28,"h":22,"fill":[0,0,1,1]}');
        const low = new Uint8Array(await Engine.exportImage(docId, 'webp', 20));
        const high = new Uint8Array(await Engine.exportImage(docId, 'webp', 90));
        const hasChunk = (b: Uint8Array, tag: string): boolean => {
          for (let i = 0; i + 4 <= b.length; i++) {
            if (b[i] === tag.charCodeAt(0) && b[i + 1] === tag.charCodeAt(1)
              && b[i + 2] === tag.charCodeAt(2) && b[i + 3] === tag.charCodeAt(3)) {
              return true;
            }
          }
          return false;
        };
        expect(hasChunk(low, 'VP8 ')).assertTrue();
        expect(hasChunk(low, 'VP8L')).assertFalse();
        expect(hasChunk(high, 'VP8 ')).assertTrue();
        expect(low.length !== high.length).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    // ──────────────────────────────────────────────────────────────────────
    // G2 复制可见验证（1.1.0）：pc_copy_visible 链路
    // ──────────────────────────────────────────────────────────────────────

    it('copyVisibleCreatesNewLayer', 0, async () => {
      // 新建文档默认 1 个可见 Background 层；copyVisible 合成可见内容到新图层。
      const created = Engine.newDocument(64, 48, 'copy-visible');
      const docId: number = created.id;
      try {
        const before = Engine.info(docId);
        expect(before.layers.length).assertEqual(1);
        const result = await Engine.copyVisible(docId);
        expect(result.layerId > 0).assertTrue();
        expect(result.info.layers.length >= 2).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    // ──────────────────────────────────────────────────────────────────────
    // PAN-PREFETCH@1：平移越界判定纯函数（hypium 无需 UI driver）
    // ──────────────────────────────────────────────────────────────────────

    it('visibleRectInsideTileDoesNotLeave', 0, () => {
      // 可见区完全落在 tile 内，含边界相等：不应触发提前重渲染。
      expect(visibleRectLeavesTile(100, 200, 500, 600, 100, 200, 500, 600)).assertFalse();
      expect(visibleRectLeavesTile(150, 250, 450, 550, 100, 200, 500, 600)).assertFalse();
    });

    it('visibleRectOutsideTileLeavesOnEveryEdge', 0, () => {
      // 四条边分别越出，任一越界即返回 true。
      expect(visibleRectLeavesTile(99, 200, 500, 600, 100, 200, 500, 600)).assertTrue();
      expect(visibleRectLeavesTile(100, 199, 500, 600, 100, 200, 500, 600)).assertTrue();
      // tile 范围 x∈[100,600]、y∈[200,800]，右/下越界需超过该上界。
      expect(visibleRectLeavesTile(100, 200, 601, 600, 100, 200, 500, 600)).assertTrue();
      expect(visibleRectLeavesTile(100, 200, 500, 801, 100, 200, 500, 600)).assertTrue();
    });

    it('visibleRectPartiallyOverlappingTileLeaves', 0, () => {
      // 部分重叠仍视为越界（露白区的根因）。
      expect(visibleRectLeavesTile(50, 250, 400, 550, 100, 200, 500, 600)).assertTrue();
    });

    it('copyVisibleOnClosedDocumentThrows', 0, async () => {
      const created = Engine.newDocument(64, 48, 'copy-visible-closed');
      const docId: number = created.id;
      Engine.close(docId);
      const message: string = await caughtMessageAsync(async () => {
        await Engine.copyVisible(docId);
      });
      expect(message.length > 0).assertTrue();
    });

    // ──────────────────────────────────────────────────────────────────────
    // C 异步 NAPI：重操作 Promise 契约
    // ──────────────────────────────────────────────────────────────────────

    it('exportAsyncResolvesArrayBuffer', 0, async () => {
      const created = Engine.newDocument(16, 16, 'export-async');
      const docId: number = created.id;
      try {
        const bytes = await Engine.exportImage(docId, 'png', 90);
        expect(bytes.byteLength > 0).assertTrue();
        const head = new Uint8Array(bytes);
        expect(head[0]).assertEqual(0x89);
        expect(head[1]).assertEqual(0x50);
      } finally {
        Engine.close(docId);
      }
    });

    it('openAsyncRoundTrip', 0, async () => {
      // 导出 PNG 字节再经 openImage 打开：异步 open 链路尺寸往返一致。
      const created = Engine.newDocument(32, 24, 'open-roundtrip-src');
      const docId: number = created.id;
      try {
        const png = await Engine.exportImage(docId, 'png', 90);
        const opened = await Engine.open('roundtrip.png', png);
        try {
          expect(opened.info.width).assertEqual(32);
          expect(opened.info.height).assertEqual(24);
        } finally {
          Engine.close(opened.id);
        }
      } finally {
        Engine.close(docId);
      }
    });

    it('concurrentExportsResolve', 0, async () => {
      // 同 doc 双导出并发（Promise.all）：Session 读锁并发不得死锁或丢结果。
      const created = Engine.newDocument(24, 24, 'export-concurrent');
      const docId: number = created.id;
      try {
        const results = await Promise.all([
          Engine.exportImage(docId, 'png', 90),
          Engine.exportImage(docId, 'jpeg', 80)
        ]);
        expect(results.length).assertEqual(2);
        expect(results[0].byteLength > 0).assertTrue();
        expect(results[1].byteLength > 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('allFilterCatalogEntriesApply', 0, async () => {
      // 1.3.2 滤镜目录契约：63 个 serde tag 的默认值必须全部能在真机通过 pc_filter_apply，
      // 防止 UI 出现"点了报错"的假按钮。
      const created = Engine.newDocument(64, 48, 'filter-catalog');
      const docId: number = created.id;
      const failures: string[] = [];
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        for (const def of FILTERS) {
          const args: string = buildFilterArgs(def, new Map<string, number>());
          const message: string = await caughtMessageAsync(async () => {
            await Engine.filterApply(docId, layerId, args);
          });
          if (message.length > 0) {
            failures.push(def.id + ': ' + message);
          }
        }
        expect(failures.join(' | ')).assertEqual('');
      } finally {
        Engine.close(docId);
      }
    });

    it('cameraRawFilterDevelopsAndRejectsInvalidCurve', 0, async () => {
      // CMP-CAMERA-RAW@1（Compositor 2.2.1）：Camera Raw 滤镜改像素且只记一次撤销；非法点曲线 reject。
      const docId: number = Engine.newDocument(48, 40, 'camera-raw').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const before: ArrayBuffer = Engine.renderPixels(docId, 0, 0, 48, 40);
        const rev0: number = Engine.revision(docId);
        await Engine.filterApply(docId, layerId, JSON.stringify({
          filter: 'cameraRaw', exposure: -0.8, contrast: 25, clarity: 20, dehaze: 15, vibrance: 25, vignetteAmount: -40
        }));
        expect(Engine.revision(docId) > rev0).assertTrue();
        const after: ArrayBuffer = Engine.renderPixels(docId, 0, 0, 48, 40);
        const a = new Uint8Array(before);
        const b = new Uint8Array(after);
        let diff: number = 0;
        for (let i = 0; i < a.length; i++) {
          if (a[i] !== b[i]) {
            diff++;
          }
        }
        expect(diff > 0).assertTrue();
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.filterApply(docId, layerId, JSON.stringify({ filter: 'cameraRaw', pointCurve: [[10, 10]] }));
        });
        expect(bad.indexOf('pointCurve') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('hdrToningFilterAppliesAndUndoes', 0, async () => {
      // 收编 HDR 色调（Local Adaptation）：中灰像素被拉伸、revision 递增，撤销逐像素还原。
      const docId: number = Engine.newDocument(32, 32, 'hdr-toning').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const brush: string = '{"size":40,"hardness":1,"opacity":1,"flow":1,"spacing":0.1,' +
          '"pressureSize":false,"erase":false,"color":[0.5,0.5,0.5,1]}';
        Engine.paintStroke(docId, layerId, brush, '[{"x":4,"y":16},{"x":28,"y":16}]');
        const before: ArrayBuffer = Engine.renderPixels(docId, 0, 0, 32, 32);
        const rev0: number = Engine.revision(docId);
        const params: HdrToningParamsTest = {
          filter: 'hdrToning', radius: 30, strength: 0.5, gamma: 1, exposure: 0, detail: 30,
          shadow: 0, highlight: 0, vibrance: 0, saturation: 20, curve: []
        };
        await Engine.filterApply(docId, layerId, JSON.stringify(params));
        expect(Engine.revision(docId) > rev0).assertTrue();
        const after: ArrayBuffer = Engine.renderPixels(docId, 0, 0, 32, 32);
        const a = new Uint8Array(before);
        const b = new Uint8Array(after);
        let diff: number = 0;
        for (let i = 0; i < a.length; i++) {
          if (a[i] !== b[i]) {
            diff++;
          }
        }
        expect(diff > 0).assertTrue();
        Engine.undo(docId);
        const restored: ArrayBuffer = Engine.renderPixels(docId, 0, 0, 32, 32);
        const r = new Uint8Array(restored);
        let same: boolean = true;
        for (let i = 0; i < a.length; i++) {
          if (a[i] !== r[i]) {
            same = false;
          }
        }
        expect(same).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('wholeStepDomainUsesIntegerTicksForFractionalParams', 0, () => {
      // CMP-193@1：0.1 步长的滤镜参数映射到 1..1000 整数刻度。
      const d = wholeStepDomain(0.1, 100, 0.1, 4);
      expect(d.viewMin).assertEqual(1);
      expect(d.viewMax).assertEqual(1000);
      expect(d.viewValue).assertEqual(40);
      expect(d.scale).assertEqual(0.1);
      expect(d.text).assertEqual('4.0');
      expect(wholeStepValue(403, 0.1)).assertEqual(40.3);
    });

    it('wholeStepDomainUsesPercentTicksForNormalizedParams', 0, () => {
      // CMP-193@1：0..1 的中心点参数显示为 0..100 整数百分比。
      const d = wholeStepDomain(0, 1, 0.01, 0.5);
      expect(d.viewMin).assertEqual(0);
      expect(d.viewMax).assertEqual(100);
      expect(d.viewValue).assertEqual(50);
      expect(d.scale).assertEqual(0.01);
      expect(d.text).assertEqual('0.50');
      expect(wholeStepValue(37, 1)).assertEqual(37);
    });

    it('hiddenFiltersAreSanitizedAndExcludedFromLists', 0, () => {
      // CMP-FILTER-MENU@1：脏数据去重/剔除；隐藏项从分组列表移除；选中项被隐藏时回退到首个可见项。
      const clean: string[] = sanitizeHiddenFilterIds(['gaussianBlur', 'notARealFilter', 'gaussianBlur']);
      expect(clean.length).assertEqual(1);
      expect(clean[0]).assertEqual('gaussianBlur');
      const visible = visibleFiltersInGroup('模糊锐化', clean);
      let hasHidden: boolean = false;
      for (const def of visible) {
        if (def.id === 'gaussianBlur') {
          hasHidden = true;
        }
      }
      expect(hasHidden).assertFalse();
      const first = firstVisibleFilter(clean);
      expect(first === undefined ? '' : first.id).assertEqual('boxBlur');
      const allIds: string[] = [];
      for (const def of FILTERS) {
        allIds.push(def.id);
      }
      expect(firstVisibleFilter(allIds) === undefined).assertTrue();
    });

    it('perspectiveQuadHelpersAndCropRoundTrip', 0, async () => {
      // CMP-PERSPECTIVE@1：UI 凸判定/尺寸估算与 Rust 同语义；ABI 四角映射后画布缩小且可拒绝非法四边形。
      const quad: number[] = [10, 10, 90, 6, 86, 70, 8, 66];
      expect(perspectiveQuadValid(quad)).assertTrue();
      const size: number[] = perspectiveQuadSize(quad);
      expect(size[0] > 0 && size[1] > 0).assertTrue();
      expect(perspectiveQuadValid([0, 0, 100, 100, 0, 100, 100, 0])).assertFalse();

      const docId: number = Engine.newDocument(100, 80, 'perspective').id;
      try {
        const before = Engine.info(docId);
        const state = await Engine.documentPerspectiveCrop(docId, JSON.stringify({
          corners: [[10, 10], [90, 6], [86, 70], [8, 66]],
          width: 80,
          height: 60
        }));
        expect(state.width).assertEqual(80);
        expect(state.height).assertEqual(60);
        expect(before.layers.length).assertEqual(state.layers.length);
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.documentPerspectiveCrop(docId, JSON.stringify({
            corners: [[0, 0], [100, 100], [0, 100], [100, 0]]
          }));
        });
        expect(bad.indexOf('convex quadrilateral') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('layerWarpRequiresSixteenPointsAndApplies', 0, async () => {
      // CMP-WARP@1：4×4 锚点提交后返回变形包围盒；控制点数量错误走 reject。
      const docId: number = Engine.newDocument(60, 60, 'warp').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.layerWarp(docId, layerId, JSON.stringify({ cols: 3, rows: 3, points: [[0, 0]] }));
        });
        expect(bad.indexOf('expects 16 control points') >= 0).assertTrue();
        const points: number[][] = [];
        for (let j = 0; j <= 3; j++) {
          for (let i = 0; i <= 3; i++) {
            points.push([i * 20, j * 20]);
          }
        }
        points[5][0] += 8;
        points[5][1] += 6;
        const outcome = await Engine.layerWarp(docId, layerId, JSON.stringify({ cols: 3, rows: 3, points: points }));
        expect(outcome.layerId).assertEqual(layerId);
        expect(outcome.bounds.length).assertEqual(4);
        const preset = await Engine.layerWarp(docId, layerId, JSON.stringify({ style: 'bulge', bend: 60 }));
        expect(preset.bounds.length).assertEqual(4);
        const badStyle: string = await caughtMessageAsync(async () => {
          await Engine.layerWarp(docId, layerId, JSON.stringify({ style: 'notAStyle', bend: 60 }));
        });
        expect(badStyle.indexOf('invalid warp style') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('contentAwareFillRequiresSelectionAndReturnsBounds', 0, async () => {
      // CMP-CAF@1：无选区 reject；有选区时异步填充返回采样窗口与填充像素数。
      const docId: number = Engine.newDocument(64, 64, 'caf').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const noSelection: string = await caughtMessageAsync(async () => {
          await Engine.contentAwareFill(docId, layerId);
        });
        expect(noSelection.indexOf('no active selection') >= 0).assertTrue();
        Engine.select(docId, '{"kind":"rect","x0":0,"y0":0,"x1":32,"y1":64}');
        const stroke: CafStrokeTest = { mode: 'add', size: 20, points: [[40, 10], [55, 40]] };
        const cafParams: CafParamsTest = { samplingStrokes: [stroke] };
        const outcome = await Engine.contentAwareFill(docId, layerId, JSON.stringify(cafParams));
        expect(outcome.layerId).assertEqual(layerId);
        expect(outcome.filled > 0).assertTrue();
        expect(outcome.bounds.length).assertEqual(4);
        const badCafStroke: CafStrokeTest = { mode: 'bad', size: 20, points: [[1, 1]] };
        const badCafParams: CafParamsTest = { samplingStrokes: [badCafStroke] };
        const badStroke: string = await caughtMessageAsync(async () => {
          await Engine.contentAwareFill(docId, layerId, JSON.stringify(badCafParams));
        });
        expect(badStroke.indexOf('invalid sampling stroke mode') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('selectionBrushPaintsSubtractsAndUndoes', 0, async () => {
      // 选区笔（上游 Selection Brush）：单笔添加/减去、封闭填充与撤销。
      const docId: number = Engine.newDocument(64, 64, 'sel-brush').id;
      try {
        const stroke: number[][] = [[20, 32], [44, 32]];
        const added = Engine.selectBrush(docId, stroke, 20, 100, 100, 'add');
        expect(added.active).assertTrue();
        expect(added.x0 <= 10 && added.x1 >= 54 && added.y0 <= 22 && added.y1 >= 42).assertTrue();
        const rev1: number = Engine.revision(docId);
        const removed = Engine.selectBrush(docId, stroke, 20, 100, 100, 'subtract');
        expect(removed.active).assertFalse();
        expect(Engine.revision(docId) > rev1).assertTrue();
        Engine.undo(docId);
        expect(Engine.selectionInfo(docId).active).assertTrue();
        const closed = Engine.selectBrush(docId, [[16, 16], [48, 16], [48, 48], [16, 48], [17, 16]], 6, 100, 100, 'add');
        expect(closed.active).assertTrue();
        expect(closed.x0 <= 13 && closed.x1 >= 51 && closed.y0 <= 13 && closed.y1 >= 51).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('fillLayerFromPhotoPaintsBlankLayer', 0, async () => {
      // PHOTO-FILL@1：外部照片填入空白像素层须返回解码尺寸、改层名；非法 fit 走 reject 且无副作用。
      const source: number = Engine.newDocument(8, 8, 'photo-source').id;
      const target: number = Engine.newDocument(16, 12, 'photo-target').id;
      try {
        const bytes: ArrayBuffer = await Engine.exportImage(source, 'png', 90);
        const layerId: number = Engine.createLayer(target, 0, '').layerId;
        const outcome = await Engine.fillLayerFromPhoto(target, layerId, 'fill.png', 'cover', bytes);
        expect(outcome.layerId).assertEqual(layerId);
        expect(outcome.fit).assertEqual('cover');
        expect(outcome.photoWidth).assertEqual(8);
        expect(outcome.photoHeight).assertEqual(8);
        const rows = Engine.info(target).layers;
        const name: string = rows[0].name;
        expect(name).assertEqual('fill.png');
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.fillLayerFromPhoto(target, layerId, 'x.png', 'oops', bytes);
        });
        expect(bad.indexOf('invalid fit mode') >= 0).assertTrue();
        expect(Engine.info(target).layers[0].name).assertEqual('fill.png');
      } finally {
        Engine.close(source);
        Engine.close(target);
      }
    });

    it('layerPuppetWarpAppliesAndRejectsIdentity', 0, async () => {
      // CMP-PUPPET@1：多图钉变形返回包围盒；无位移图钉走 reject。
      const docId: number = Engine.newDocument(64, 64, 'puppet').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const pin: PuppetPinTest = { src: [20, 20], dst: [32, 28] };
        const params: PuppetParamsTest = { pins: [pin], mode: 'normal', density: 'normal', expansion: 2 };
        const outcome = await Engine.layerPuppetWarp(docId, layerId, JSON.stringify(params));
        expect(outcome.layerId).assertEqual(layerId);
        expect(outcome.bounds.length).assertEqual(4);
        const identityPin: PuppetPinTest = { src: [20, 20], dst: [20, 20] };
        const identity: PuppetParamsTest = { pins: [identityPin], mode: 'normal', density: 'normal', expansion: 2 };
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.layerPuppetWarp(docId, layerId, JSON.stringify(identity));
        });
        expect(bad.indexOf('at least one moved pin') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('extendBackgroundMarginsAndAbiRoundTrip', 0, async () => {
      // CMP-EXTEND-BG@1：纯函数按方向生成四边留白；ABI 扩画布并新增边缘层，非法模式 reject。
      const all = extendBackgroundMargins(64, 'all');
      expect(all.left).assertEqual(64);
      expect(all.top).assertEqual(64);
      expect(all.right).assertEqual(64);
      expect(all.bottom).assertEqual(64);
      const horizontal = extendBackgroundMargins(3000, 'horizontal');
      expect(horizontal.left).assertEqual(2048);
      expect(horizontal.right).assertEqual(2048);
      expect(horizontal.top).assertEqual(0);
      expect(horizontal.bottom).assertEqual(0);
      const left = extendBackgroundMargins(12, 'left');
      expect(left.left).assertEqual(12);
      expect(left.right).assertEqual(0);

      const docId: number = Engine.newDocument(64, 48, 'extend-bg').id;
      try {
        const before = Engine.info(docId);
        const state = await Engine.documentExtendBackground(docId, JSON.stringify({
          left: 8, top: 4, right: 6, bottom: 2, mode: 'mirror'
        }));
        expect(state.width).assertEqual(78);
        expect(state.height).assertEqual(54);
        expect(state.layers.length).assertEqual(before.layers.length + 1);
        const bad: string = await caughtMessageAsync(async () => {
          await Engine.documentExtendBackground(docId, JSON.stringify({
            left: 4, top: 0, right: 0, bottom: 0, mode: 'unknown'
          }));
        });
        expect(bad.indexOf('invalid extend background mode') >= 0).assertTrue();
        expect(Engine.info(docId).width).assertEqual(78);
        const caf = await Engine.documentExtendBackground(docId, JSON.stringify({
          left: 4, top: 4, right: 4, bottom: 4, mode: 'contentAware'
        }));
        expect(caf.width).assertEqual(86);
        expect(caf.height).assertEqual(62);
      } finally {
        Engine.close(docId);
      }
    });

    it('layerWarpPreviewIsReadonlyAndBounded', 0, async () => {
      // CMP-WARP-PREVIEW@1：低分辨率预览返回带 [w u32][h u32] 头的 RGBA8，且不改文档 revision。
      const docId: number = Engine.newDocument(64, 48, 'warp-preview').id;
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        const rev0: number = Engine.revision(docId);
        const warpParams: string = JSON.stringify({ kind: 'warp', style: 'bulge', bend: 60, side: 128 });
        const bytes: ArrayBuffer = await Engine.layerWarpPreview(docId, layerId, warpParams);
        const view = new DataView(bytes);
        const w: number = view.getUint32(0, true);
        const h: number = view.getUint32(4, true);
        expect(w > 0 && w <= 128 && h > 0 && h <= 128).assertTrue();
        expect(bytes.byteLength).assertEqual(8 + w * h * 4);
        expect(Engine.revision(docId)).assertEqual(rev0);

        const pin: PuppetPinTest = { src: [10, 10], dst: [20, 20] };
        const puppet: WarpPreviewPuppetTest = { kind: 'puppet', pins: [pin], side: 64 };
        const puppetParams: string = JSON.stringify(puppet);
        const bytes2: ArrayBuffer = await Engine.layerWarpPreview(docId, layerId, puppetParams);
        const view2 = new DataView(bytes2);
        const w2: number = view2.getUint32(0, true);
        const h2: number = view2.getUint32(4, true);
        expect(w2 > 0 && w2 <= 64 && h2 > 0 && h2 <= 64).assertTrue();
        expect(bytes2.byteLength).assertEqual(8 + w2 * h2 * 4);
        expect(Engine.revision(docId)).assertEqual(rev0);

        const bad: string = await caughtMessageAsync(async () => {
          await Engine.layerWarpPreview(docId, layerId, JSON.stringify({ kind: 'unknown' }));
        });
        expect(bad.indexOf('invalid warp preview kind') >= 0).assertTrue();
      } finally {
        Engine.close(docId);
      }
    });

    it('allGalleryPresetsApply', 0, async () => {
      // 1.3.3 画廊契约：47 种 Filter Gallery 预设用生成目录的默认值逐个应用，须零报错。
      const created = Engine.newDocument(64, 48, 'gallery-catalog');
      const docId: number = created.id;
      const failures: string[] = [];
      try {
        const layerId: number = Engine.info(docId).layers[0].id;
        for (const preset of GALLERY_PRESETS) {
          const args: string = buildGalleryArgs(preset, new Map<string, number>());
          const message: string = await caughtMessageAsync(async () => {
            await Engine.filterApply(docId, layerId, args);
          });
          if (message.length > 0) {
            failures.push(preset.id + ': ' + message);
          }
        }
        expect(failures.join(' | ')).assertEqual('');
      } finally {
        Engine.close(docId);
      }
    });

    it('galleryRandomPatternSeedControls', 0, async () => {
      // 11 个 Sketch/Texture 滤镜每次运行带随机 seed；显式 seed（含 0）原样透传；其他滤镜不带 seed。
      const patternIds: string[] = [];
      for (const preset of GALLERY_PRESETS) {
        if (preset.drawsNewPattern) {
          patternIds.push(preset.id);
        }
        const fresh: GalleryArgsTest = JSON.parse(buildGalleryArgs(preset, new Map<string, number>())) as GalleryArgsTest;
        const effect: GalleryEffectArgsTest = fresh.effects[0];
        expect(effect.filter).assertEqual(preset.id);
        if (preset.drawsNewPattern) {
          const seed: number = effect.seed === undefined ? 0 : effect.seed;
          expect(seed > 0 && seed <= 4294967295).assertTrue();
          const fixed: GalleryArgsTest = JSON.parse(buildGalleryArgs(preset, new Map<string, number>(), 12345)) as GalleryArgsTest;
          expect(fixed.effects[0].seed).assertEqual(12345);
          const legacy: GalleryArgsTest = JSON.parse(buildGalleryArgs(preset, new Map<string, number>(), 0)) as GalleryArgsTest;
          expect(legacy.effects[0].seed).assertEqual(0);
        } else {
          expect(effect.seed === undefined).assertTrue();
        }
      }
      expect(patternIds.length).assertEqual(11);
      expect(patternIds.indexOf('chalkCharcoal') >= 0).assertTrue();
      expect(patternIds.indexOf('grain') >= 0).assertTrue();
      expect(patternIds.indexOf('stainedGlass') >= 0).assertTrue();
      expect(patternIds.indexOf('sponge') < 0).assertTrue();
    });
  });
}

