import 'dart:io';

import 'package:flutter/material.dart';

class AlertDetailPage extends StatelessWidget {
  const AlertDetailPage({
    super.key,
    required this.alert,
    required this.formatPrice,
  });

  final Map<String, dynamic> alert;
  final String Function(num?) formatPrice;

  static const _background = Color(0xFF101722);
  static const _surface = Color(0xFF1A222E);
  static const _accent = Color(0xFF39C6A5);

  @override
  Widget build(BuildContext context) {
    final symbol = (alert['symbol'] as String?) ?? '—';
    final source = (alert['source'] as String?) ?? '—';
    final title = (alert['title'] as String?)?.trim() ?? '';
    final description = (alert['description'] as String?)?.trim() ?? '';
    final imagePath = (alert['imagePath'] as String?) ?? '';
    final soundPath = (alert['soundPath'] as String?) ?? '';
    final enabled = alert['enabled'] as bool? ?? false;
    final vibration = alert['vibrationEnabled'] as bool? ?? true;
    final direction = alert['direction'] as String? ?? 'cross_up';
    final repeatCount = (alert['repeatCount'] as num?)?.toInt() ?? 1;
    final volume = (alert['volumePercent'] as num?)?.toInt() ?? 100;
    final hasImage = imagePath.isNotEmpty && File(imagePath).existsSync();
    final hasSound = soundPath.isNotEmpty;
    final soundName = hasSound ? File(soundPath).uri.pathSegments.last : 'صدای پیش‌فرض گوشی';

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('جزئیات هشدار'),
        backgroundColor: _background,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _section(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.isEmpty ? 'هشدار $symbol' : title,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _tag(symbol),
                    _tag(source),
                    _tag(enabled ? 'هشدار روشن' : 'هشدار خاموش',
                        color: enabled ? _accent : Colors.white54),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  enabled
                      ? 'وضعیت: فعال؛ در انتظار عبور بعدی'
                      : 'وضعیت: غیرفعال',
                  style: TextStyle(
                    color: enabled ? _accent : Colors.white60,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (hasImage) ...[
            const SizedBox(height: 14),
            _section(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('تصویر هشدار',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => _openFullScreenImage(context, imagePath),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(imagePath),
                        width: double.infinity,
                        fit: BoxFit.fitWidth,
                        errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('نمایش تصویر ممکن نیست.'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text('برای مشاهدهٔ تمام‌صفحه و بزرگ‌نمایی، تصویر را لمس کن',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
          if (description.isNotEmpty) ...[
            const SizedBox(height: 14),
            _section(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('توضیحات',
                      style: TextStyle(color: _accent, fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SelectableText(description,
                      style: const TextStyle(fontSize: 14, height: 1.8)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          _section(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('شرایط قیمت',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                _detailRow('دارایی', symbol),
                _detailRow('منبع قیمت', source),
                _detailRow('قیمت هدف', formatPrice(alert['target'] as num?)),
                _detailRow('شرط عبور',
                    direction == 'cross_up'
                        ? 'فقط عبور صعودی'
                        : direction == 'cross_down'
                            ? 'فقط عبور نزولی'
                            : direction == 'both'
                                ? 'هر دو جهت'
                                : 'فقط عبور صعودی'),
                _detailRow('آخرین قیمت ثبت‌شده', formatPrice(alert['lastPrice'] as num?)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _section(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('تنظیمات اعلان',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                _detailRow('تعداد تکرار زنگ', '$repeatCount بار'),
                _detailRow('شدت صدا', '$volume٪'),
                _detailRow('لرزش', vibration ? 'روشن' : 'خاموش'),
                _detailRow('صدای هشدار', soundName),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section({required Widget child}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );

  Widget _tag(String value, {Color color = _accent}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 13)),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Text(value, textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  void _openFullScreenImage(BuildContext context, String path) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _FullScreenAlertImage(path: path),
      ),
    );
  }
}

class _FullScreenAlertImage extends StatelessWidget {
  const _FullScreenAlertImage({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('تصویر هشدار'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 6,
            child: SizedBox(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Center(
                  child: Text('فایل تصویر در دسترس نیست.',
                      style: TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
