import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../core/utils/hard_edge_mask_exporter.dart';
import '../widgets/image_editor/core/editor_state.dart';
import '../widgets/image_editor/core/history_manager.dart';
import '../widgets/image_editor/layers/layer.dart';
import '../widgets/image_editor/layers/model3d_layer_data.dart';

class _ToolsLayerSnapshot {
  _ToolsLayerSnapshot(Layer layer)
    : data = layer.toData(),
      image = layer.baseImage?.clone(),
      bytes = layer.baseImageBytes,
      offset = layer.baseImageOffset,
      model = layer.model3d;
  final LayerData data;
  final ui.Image? image;
  final Uint8List? bytes;
  final ui.Offset offset;
  final Model3dLayerData? model;
  void dispose() => image?.dispose();
}

/// Menu operations retain raster pixels and 3D scene data as well as strokes.
class ToolsEditorLayerAction extends EditorAction {
  ToolsEditorLayerAction(this.change, {required this.description});
  final void Function(EditorState) change;
  @override
  final String description;
  List<_ToolsLayerSnapshot>? _before;
  List<_ToolsLayerSnapshot>? _after;
  String? _activeBefore;
  String? _activeAfter;
  @override
  void execute(EditorState state) {
    final after = _after;
    if (after != null) {
      _restore(state, after, _activeAfter);
      return;
    }
    _before = state.layerManager.layers.map(_ToolsLayerSnapshot.new).toList();
    _activeBefore = state.layerManager.activeLayerId;
    change(state);
    _after = state.layerManager.layers.map(_ToolsLayerSnapshot.new).toList();
    _activeAfter = state.layerManager.activeLayerId;
    state.requestUiUpdate();
  }

  @override
  void undo(EditorState state) {
    final layers = _before;
    if (layers == null) return;
    _restore(state, layers, _activeBefore);
  }

  void _restore(
    EditorState state,
    List<_ToolsLayerSnapshot> layers,
    String? active,
  ) {
    state.layerManager.runBatch(() {
      state.layerManager.clear();
      for (var i = 0; i < layers.length; i++) {
        final saved = layers[i];
        final layer = state.layerManager.insertLayerFromData(saved.data, i);
        if (saved.image != null) {
          layer.setBaseImageSync(saved.image!.clone(), saved.bytes);
          layer.setBaseImageOffset(saved.offset);
        }
        layer.model3d = saved.model;
      }
      if (active != null) state.layerManager.setActiveLayer(active);
      state.layerManager.notifyRasterChange();
    });
    state.requestUiUpdate();
  }

  @override
  void dispose() {
    for (final layer in [...?_before, ...?_after]) {
      layer.dispose();
    }
  }
}

void toolsDuplicateLayer(EditorState state, Layer layer) {
  final copy = state.layerManager.duplicateLayer(layer.id);
  if (copy == null) return;
  if (layer.baseImage != null) {
    copy.setBaseImageSync(layer.baseImage!.clone(), layer.baseImageBytes);
    copy.setBaseImageOffset(layer.baseImageOffset);
  }
  copy.model3d = layer.model3d;
  state.layerManager.notifyRasterChange();
}

bool toolsMergeLayers(EditorState state, Layer top, Layer bottom) {
  final isMaskMerge = top.inpaintMask || bottom.inpaintMask;
  if (isMaskMerge && top.inpaintMask != bottom.inpaintMask) {
    return false;
  }
  final size = state.canvasSize;
  final width = size.width.round();
  final height = size.height.round();
  if (width <= 0 || height <= 0) {
    return false;
  }

  Uint8List? mergedMaskBytes;
  if (isMaskMerge) {
    if ((bottom.baseImage != null && bottom.toHardEdgeBaseMask() == null) ||
        (top.baseImage != null && top.toHardEdgeBaseMask() == null)) {
      return false;
    }
    final raster = HardEdgeMaskExporter.exportRaster(
      HardEdgeMaskExportInput(
        width: width,
        height: height,
        strokes: const [],
        baseMasks: const [],
        additionalRects: const [],
        orderedOperations: [
          HardEdgeMaskLayerOperation(
            operations: bottom.toHardEdgeMaskOperations(),
          ),
          HardEdgeMaskLayerOperation(
            operations: top.toHardEdgeMaskOperations(),
          ),
        ],
      ),
    );
    final overlay = img.Image(width: width, height: height, numChannels: 4);
    var idx = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (raster.mask[idx++] == 1) {
          overlay.setPixelRgba(x, y, 96, 170, 255, 255);
        } else {
          overlay.setPixelRgba(x, y, 0, 0, 0, 0);
        }
      }
    }
    mergedMaskBytes = Uint8List.fromList(img.encodePng(overlay, level: 1));
  }

  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final bottomVisible = bottom.visible;
  final topVisible = top.visible;
  try {
    bottom.visible = true;
    top.visible = true;
    bottom.render(canvas, size, filterQuality: ui.FilterQuality.none);
    top.render(canvas, size, filterQuality: ui.FilterQuality.none);
  } finally {
    bottom.visible = bottomVisible;
    top.visible = topVisible;
  }
  final picture = recorder.endRecording();
  final merged = picture.toImageSync(width, height);
  picture.dispose();
  bottom.clearStrokes();
  bottom.setBaseImageSync(merged, mergedMaskBytes);
  bottom.setBaseImageOffset(ui.Offset.zero);
  bottom.opacity = 1.0;
  bottom.blendMode = LayerBlendMode.normal;
  bottom.model3d = null;
  state.layerManager.removeLayer(top.id);
  state.layerManager.setActiveLayer(bottom.id);
  state.layerManager.notifyRasterChange();
  return true;
}
