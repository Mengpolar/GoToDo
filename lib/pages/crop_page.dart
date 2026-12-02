import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/repository.dart';

/// 图片裁剪页：
/// - 裁剪框锁定卡面比例（1.5625，与首页卡片一致），框内即最终展示内容
/// - 拖动框内移动裁剪区域，拖四角手柄等比调整大小
/// - 框外覆盖半透明黑色幕布，直观展示选中区域
/// - 确认后裁剪并保存 PNG 到应用目录，返回文件路径（pop 参数）
class CropPage extends StatefulWidget {
  const CropPage({super.key, required this.imagePath, this.aspectRatio = 1.5625});

  final String imagePath;

  /// 裁剪框宽高比（宽/高），默认为首页卡片比例
  final double aspectRatio;

  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  ui.Image? _image;
  Rect _imgRect = Rect.zero; // 图片在屏幕上的显示区域
  Rect _rect = Rect.zero; // 裁剪框（屏幕坐标）
  bool _initialized = false;
  bool _moving = false;
  int? _handleIdx;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _image = frame.image);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('图片读取失败')));
        Navigator.pop(context);
      }
    }
  }

  void _layout(Size body) {
    if (_image == null) return;
    const pad = EdgeInsets.symmetric(horizontal: 16, vertical: 24);
    final availW = body.width - pad.horizontal;
    final availH = body.height - pad.vertical;
    final imgAspect = _image!.width / _image!.height;
    double w = availW, h = w / imgAspect;
    if (h > availH) {
      h = availH;
      w = h * imgAspect;
    }
    _imgRect = Rect.fromLTWH(
      pad.left + (availW - w) / 2,
      pad.top + (availH - h) / 2,
      w,
      h,
    );
    if (!_initialized) {
      _initialized = true;
      // 初始裁剪框：卡面比例、82% 宽度、居中
      final r = widget.aspectRatio;
      double fw = _imgRect.width * 0.82;
      double fh = fw / r;
      if (fh > _imgRect.height * 0.92) {
        fh = _imgRect.height * 0.92;
        fw = fh * r;
      }
      _rect = Rect.fromCenter(center: _imgRect.center, width: fw, height: fh);
    }
  }

  // ---------- 手势 ----------

  int? _hitHandle(Offset p) {
    const r = 34.0;
    final corners = [
      _rect.topLeft, // 0
      _rect.topRight, // 1
      _rect.bottomLeft, // 2
      _rect.bottomRight, // 3
    ];
    for (int i = 0; i < 4; i++) {
      if ((corners[i] - p).distance < r) return i;
    }
    return null;
  }

  void _onPanStart(DragStartDetails d) {
    final p = d.localPosition;
    _handleIdx = _hitHandle(p);
    _moving = _handleIdx == null && _rect.contains(p);
    setState(() {});
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (_handleIdx != null) {
      _resize(d.delta);
    } else if (_moving) {
      _moveRect(d.delta);
    }
    setState(() {});
  }

  void _onPanEnd(DragEndDetails d) {
    _handleIdx = null;
    _moving = false;
    setState(() {});
  }

  void _moveRect(Offset delta) {
    final l = (_rect.left + delta.dx)
        .clamp(_imgRect.left, _imgRect.right - _rect.width);
    final t = (_rect.top + delta.dy)
        .clamp(_imgRect.top, _imgRect.bottom - _rect.height);
    _rect = Rect.fromLTWH(l, t, _rect.width, _rect.height);
  }

  /// 等比调整：宽度由主导轴拖动增量决定，高度按卡面比例锁定，锚定对角
  void _resize(Offset delta) {
    const minW = 90.0;
    final r = widget.aspectRatio;
    final imgL = _imgRect.left, imgT = _imgRect.top;
    final imgR = _imgRect.right, imgB = _imgRect.bottom;

    // 横向拖动直接改宽；纵向拖动按比例换算成宽（拖得多的轴说了算）
    double intended(double dxPart, double dyPart) =>
        delta.dx.abs() >= (delta.dy * r).abs() ? dxPart : dyPart;

    double w;
    switch (_handleIdx!) {
      case 0: // 左上，锚点右下
        w = intended(_rect.width - delta.dx, _rect.width - delta.dy * r)
            .clamp(minW, math.min(_rect.right - imgL, (_rect.bottom - imgT) * r));
        _rect = Rect.fromLTRB(
            _rect.right - w, _rect.bottom - w / r, _rect.right, _rect.bottom);
      case 1: // 右上，锚点左下
        w = intended(_rect.width + delta.dx, _rect.width - delta.dy * r)
            .clamp(minW, math.min(imgR - _rect.left, (_rect.bottom - imgT) * r));
        _rect = Rect.fromLTRB(
            _rect.left, _rect.bottom - w / r, _rect.left + w, _rect.bottom);
      case 2: // 左下，锚点右上
        w = intended(_rect.width - delta.dx, _rect.width + delta.dy * r)
            .clamp(minW, math.min(_rect.right - imgL, (imgB - _rect.top) * r));
        _rect = Rect.fromLTRB(
            _rect.right - w, _rect.top, _rect.right, _rect.top + w / r);
      default: // 右下，锚点左上
        w = intended(_rect.width + delta.dx, _rect.width + delta.dy * r)
            .clamp(minW, math.min(imgR - _rect.left, (imgB - _rect.top) * r));
        _rect = Rect.fromLTRB(
            _rect.left, _rect.top, _rect.left + w, _rect.top + w / r);
    }
  }

  // ---------- 裁剪保存 ----------

  Future<void> _confirm() async {
    if (_image == null || _saving) return;
    setState(() => _saving = true);
    try {
      final scale = _image!.width / _imgRect.width;
      final src = Rect.fromLTWH(
        (_rect.left - _imgRect.left) * scale,
        (_rect.top - _imgRect.top) * scale,
        _rect.width * scale,
        _rect.height * scale,
      );
      // 大图限制输出宽度，控制存储体积
      double outW = src.width, outH = src.height;
      const maxW = 1440.0;
      if (outW > maxW) {
        outH = outH * maxW / outW;
        outW = maxW;
      }
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawImageRect(
        _image!,
        src,
        Rect.fromLTWH(0, 0, outW, outH),
        Paint(),
      );
      final pic = rec.endRecording();
      final img = await pic.toImage(outW.round(), outH.round());
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getApplicationSupportDirectory();
      final covers = Directory('${dir.path}${Platform.pathSeparator}covers');
      if (!await covers.exists()) {
        await covers.create(recursive: true);
      }
      final f =
          File('${covers.path}${Platform.pathSeparator}${newId()}.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      if (mounted) Navigator.pop(context, f.path);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('裁剪失败')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      body: SafeArea(
        child: Column(
          children: [
            // 顶栏
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 22),
                    color: Colors.white70,
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _image == null ? null : _confirm,
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            '确认',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ],
              ),
            ),
            // 裁剪画布
            Expanded(
              child: _image == null
                  ? const Center(
                      child: CircularProgressIndicator(
                          color: Colors.white24, strokeWidth: 2),
                    )
                  : LayoutBuilder(
                      builder: (context, c) {
                        _layout(Size(c.maxWidth, c.maxHeight));
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: _onPanStart,
                          onPanUpdate: _onPanUpdate,
                          onPanEnd: _onPanEnd,
                          child: CustomPaint(
                            size: Size(c.maxWidth, c.maxHeight),
                            painter: _CropPainter(_image!, _imgRect, _rect),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                '拖动框移动位置 · 拖四角等比调整大小',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.4),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.imgRect, this.rect);

  final ui.Image image;
  final Rect imgRect;
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    // 图片
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(
          0, 0, image.width.toDouble(), image.height.toDouble()),
      imgRect,
      Paint(),
    );
    // 框外压暗：半透明黑幕布，直观框出选中区域
    final dark = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(rect);
    canvas.drawPath(dark, Paint()..color = Colors.black.withValues(alpha: 0.68));
    // 三分线
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (int i = 1; i < 3; i++) {
      final x = rect.left + rect.width * i / 3;
      final y = rect.top + rect.height * i / 3;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
    }
    // 边框
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
    // 四角手柄
    for (final c in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      canvas.drawCircle(c, 6, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.rect != rect || old.imgRect != imgRect || old.image != image;
}
