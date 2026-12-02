import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/light_controller.dart';

/// 液体玻璃清单卡片：
/// - 默认纯黑（带微弱径向渐变），可设置封面图
/// - 高光随陀螺仪/触摸光照移动（液体玻璃质感）
/// - 展示名称、分类、待办进度
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.list,
    required this.light,
    required this.categoryName,
  });

  final CheckList list;
  final LightController light;
  final String? categoryName;

  @override
  Widget build(BuildContext context) {
    final done = list.items.where((e) => e.done).length;
    final total = list.items.length;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildBase(),
          // 玻璃层：高光与边缘随光照移动
          AnimatedBuilder(
            animation: light,
            builder: (context, _) =>
                CustomPaint(painter: _LiquidGlassPainter(light.light)),
          ),
          // 内容层
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        list.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (categoryName != null) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Text(
                          categoryName!,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const Spacer(),
                Text(
                  '$done/$total 已完成',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    height: 3,
                    child: Stack(
                      children: [
                        Container(color: Colors.white.withValues(alpha: 0.12)),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor:
                              total == 0 ? 0 : (done / total).clamp(0.0, 1.0),
                          child: Container(
                              color: Colors.white.withValues(alpha: 0.75)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBase() {
    final cover = list.coverPath;
    if (cover != null && cover.isNotEmpty) {
      return Image.file(
        File(cover),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _defaultBackground(),
      );
    }
    return _defaultBackground();
  }

  Widget _defaultBackground() => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.3, -0.55),
            radius: 1.5,
            colors: [Color(0xFF15151C), Color(0xFF000000)],
          ),
        ),
      );
}

/// 玻璃质感画笔：主高光、对角弱高光、顶部反光、边缘 rim light
class _LiquidGlassPainter extends CustomPainter {
  _LiquidGlassPainter(this.light);

  final Offset light;

  @override
  void paint(Canvas canvas, Size size) {
    final lx = light.dx.clamp(-1.0, 1.0);
    final ly = light.dy.clamp(-1.0, 1.0);

    // 主高光：随光照移动
    final c1 = Offset(
      size.width * (0.5 + lx * 0.32),
      size.height * (0.5 + ly * 0.32) - size.height * 0.14,
    );
    _radial(canvas, size, c1, size.width * 0.85, 0.17);
    // 对角弱高光，增强"液态"层次
    final c2 = Offset(
      size.width - c1.dx,
      size.height - c1.dy + size.height * 0.1,
    );
    _radial(canvas, size, c2, size.width * 0.5, 0.06);
    // 整面光照：受光面整片提亮、背光面整片压暗（覆盖全卡面，立体感）
    final face = Paint()
      ..shader = LinearGradient(
        begin: Alignment(lx * 0.7, ly * 0.7),
        end: Alignment(-lx * 0.7, -ly * 0.7),
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.02),
          Colors.black.withValues(alpha: 0.20),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, face);
    // 顶部固定反光
    final top = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: const Alignment(0, 0.6),
        colors: [
          Colors.white.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.5));
    canvas.drawRect(Offset.zero & size, top);
    // 边缘 rim light：光照一侧更亮
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = LinearGradient(
        begin: Alignment(lx, ly),
        end: Alignment(-lx, -ly),
        colors: [
          Colors.white.withValues(alpha: 0.40),
          Colors.white.withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0.05),
          Colors.white.withValues(alpha: 0.22),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(26),
      ),
      rim,
    );
  }

  void _radial(Canvas canvas, Size size, Offset c, double r, double alpha) {
    final p = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: alpha),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawRect(Offset.zero & size, p);
  }

  @override
  bool shouldRepaint(_LiquidGlassPainter old) => old.light != light;
}
