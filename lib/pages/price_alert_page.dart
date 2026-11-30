import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PriceAlertPage extends StatefulWidget {
  const PriceAlertPage({
    super.key,
    required this.symbol,
    required this.source,
    required this.sourceSymbol,
    this.currentPrice,
  });

  final String symbol;
  final String source;
  final String sourceSymbol;
  final double? currentPrice;

  @override
  State<PriceAlertPage> createState() => _PriceAlertPageState();
}

class _PriceAlertPageState extends State<PriceAlertPage> {
  static const _channel = MethodChannel('signal_trade/price_alerts');
  final _targetController = TextEditingController();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  String? _imagePath;
  String? _soundPath;
  int _repeatCount = 3;
  double _volumePercent = 100;
  bool _vibrationEnabled = true;
  List<Map<String, dynamic>> _alerts = [];
  String _direction = 'cross_up';
  String? _editingId;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadAlerts();
  }

  @override
  void dispose() {
    _targetController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadAlerts() async {
    setState(() => _loading = true);
    try {
      final raw = await _channel.invokeMethod<String>('getAlerts', {
        'symbol': widget.symbol,
        'source': widget.source,
      });
      final decoded = jsonDecode(raw ?? '[]');
      if (!mounted) return;
      setState(() {
        _alerts = decoded is List
            ? decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
            : [];
        _loading = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message('خواندن هشدارها ناموفق بود: ${error.message ?? ''}');
    }
  }

  Future<void> _pickMedia(String method) async {
    try {
      final path = await _channel.invokeMethod<String>(method);
      if (!mounted || path == null || path.isEmpty) return;
      setState(() {
        if (method == 'pickAlertImage') _imagePath = path;
        if (method == 'pickAlertSound') _soundPath = path;
      });
    } on PlatformException catch (error) {
      _message('انتخاب فایل ناموفق بود: ${error.message ?? ''}');
    }
  }

  void _resetEditor() {
    _targetController.clear();
    _titleController.clear();
    _descriptionController.clear();
    _imagePath = null;
    _soundPath = null;
    _repeatCount = 3;
    _volumePercent = 100;
    _vibrationEnabled = true;
    _editingId = null;
    _direction = 'cross_up';
  }

  Future<void> _showAlertDetails(Map<String, dynamic> alert) async {
    final imagePath = (alert['imagePath'] as String?) ?? '';
    final title = (alert['title'] as String?)?.trim() ?? '';
    final description = (alert['description'] as String?)?.trim() ?? '';
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF18212D),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title.isEmpty ? 'هشدار ${alert['symbol']}' : title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (imagePath.isNotEmpty && File(imagePath).existsSync()) ...[
                ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(imagePath), width: double.infinity, height: 210, fit: BoxFit.contain)),
                const SizedBox(height: 12),
              ],
              if (description.isNotEmpty) ...[
                const Text('توضیحات', style: TextStyle(color: Color(0xFF39C6A5), fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text(description, style: const TextStyle(height: 1.6)),
                const SizedBox(height: 14),
              ],
              Text('دارایی: ${alert['symbol']} · منبع: ${alert['source']}'),
              const SizedBox(height: 6),
              Text('قیمت هدف: ${_formatPrice(alert['target'] as num?)}'),
              const SizedBox(height: 6),
              Text('جهت: ${alert['direction'] == 'cross_up' ? 'عبور از پایین به بالا' : 'عبور از بالا به پایین'}'),
              const SizedBox(height: 6),
              Text('تکرار زنگ: ${(alert['repeatCount'] as num?)?.toInt() ?? 1} بار'),
              const SizedBox(height: 6),
              Text('شدت صدا: ${(alert['volumePercent'] as num?)?.toInt() ?? 100}٪'),
              const SizedBox(height: 6),
              Text('لرزش: ${(alert['vibrationEnabled'] as bool? ?? true) ? 'روشن' : 'خاموش'}'),
              const SizedBox(height: 6),
              Text('صدای اختصاصی: ${(alert['soundPath'] as String?)?.isNotEmpty == true ? 'انتخاب شده' : 'صدای پیش‌فرض گوشی'}'),
              const SizedBox(height: 12),
              Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: () => Navigator.pop(sheetContext), child: const Text('بستن'))),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveAlert() async {
    final target = double.tryParse(_targetController.text.trim().replaceAll(',', '.'));
    if (target == null || !target.isFinite || target <= 0) {
      _message('یک قیمت هدف معتبر و بزرگ‌تر از صفر وارد کن.');
      return;
    }
    setState(() => _saving = true);
    try {
      final permission = await _channel.invokeMethod<bool>('requestNotificationPermission') ?? false;
      Map<String, dynamic>? existing;
      if (_editingId != null) {
        for (final item in _alerts) {
          if (item['id'] == _editingId) {
            existing = item;
            break;
          }
        }
      }
      final alert = <String, dynamic>{
        'id': _editingId ?? DateTime.now().microsecondsSinceEpoch.toString(),
        'symbol': widget.symbol,
        'source': widget.source,
        'sourceSymbol': widget.sourceSymbol,
        'target': target,
        'title': _titleController.text.trim(),
        'description': _descriptionController.text.trim(),
        'imagePath': _imagePath ?? '',
        'soundPath': _soundPath ?? '',
        'repeatCount': _repeatCount,
        'volumePercent': _volumePercent.round(),
        'vibrationEnabled': _vibrationEnabled,
        'direction': _direction,
        'enabled': existing?['enabled'] as bool? ?? true,
        'armed': true,
        'lastPrice': existing?['lastPrice'],
        'lastCheckedAt': existing?['lastCheckedAt'],
        'lastTriggeredAt': null,
      };
      await _channel.invokeMethod<bool>('saveAlert', {'alert': alert});
      if (!mounted) return;
      setState(() {
        _resetEditor();
        _saving = false;
      });
      await _loadAlerts();
      if (!permission) {
        _message('هشدار ذخیره شد؛ برای دیدن اعلان‌ها، مجوز اعلان را از تنظیمات اندروید فعال کن.');
      } else {
        _message('هشدار ذخیره شد و پایش قیمت فعال شد.');
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message('ذخیره هشدار ناموفق بود: ${error.message ?? ''}');
    }
  }

  void _editAlert(Map<String, dynamic> alert) {
    setState(() {
      _editingId = alert['id'] as String?;
      _targetController.text = (alert['target'] as num).toString();
      _direction = alert['direction'] as String? ?? 'cross_up';
      _titleController.text = alert['title'] as String? ?? '';
      _descriptionController.text = alert['description'] as String? ?? '';
      _imagePath = (alert['imagePath'] as String?)?.isNotEmpty == true ? alert['imagePath'] as String : null;
      _soundPath = (alert['soundPath'] as String?)?.isNotEmpty == true ? alert['soundPath'] as String : null;
      _repeatCount = (alert['repeatCount'] as num?)?.toInt() ?? 1;
      _volumePercent = (((alert['volumePercent'] as num?)?.toDouble() ?? 100).clamp(0, 100)).toDouble();
      _vibrationEnabled = alert['vibrationEnabled'] as bool? ?? true;
    });
  }

  Future<void> _toggleAlert(Map<String, dynamic> alert, bool enabled) async {
    try {
      if (enabled) {
        final permission = await _channel.invokeMethod<bool>('requestNotificationPermission') ?? false;
        if (!permission) _message('مجوز اعلان فعال نیست؛ هشدار ذخیره می‌شود اما اعلان ممکن است نمایش داده نشود.');
      }
      await _channel.invokeMethod<bool>('setAlertEnabled', {
        'id': alert['id'],
        'enabled': enabled,
      });
      await _loadAlerts();
    } on PlatformException catch (error) {
      _message('تغییر وضعیت هشدار ناموفق بود: ${error.message ?? ''}');
    }
  }

  Future<void> _deleteAlert(Map<String, dynamic> alert) async {
    try {
      await _channel.invokeMethod<bool>('deleteAlert', {'id': alert['id']});
      if (_editingId == alert['id']) {
        setState(() {
          _resetEditor();
        });
      }
      await _loadAlerts();
    } on PlatformException catch (error) {
      _message('حذف هشدار ناموفق بود: ${error.message ?? ''}');
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _formatPrice(num? value) {
    if (value == null) return '—';
    final number = value.toDouble();
    return number >= 100 ? number.toStringAsFixed(2) : number >= 1 ? number.toStringAsFixed(5) : number.toStringAsFixed(8);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('هشدار قیمت ${widget.symbol}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1A222E),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${widget.symbol} · ${widget.source}', style: const TextStyle(color: Color(0xFF39C6A5), fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const Text('منبع قیمت هشدار دقیقاً همان منبع انتخاب‌شده برای این دارایی است.', style: TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('آخرین قیمت در صفحه قبل', style: TextStyle(color: Colors.white60, fontSize: 12)),
                    const Spacer(),
                    Text(_formatPrice(widget.currentPrice), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(_editingId == null ? 'ایجاد هشدار جدید' : 'ویرایش هشدار', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _titleController,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'عنوان هشدار', hintText: 'مثلاً شکست مقاومت روزانه', border: OutlineInputBorder(), prefixIcon: Icon(Icons.title)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descriptionController,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'توضیحات هشدار', hintText: 'دلیل ثبت هشدار یا توضیحات استراتژی...', border: OutlineInputBorder(), prefixIcon: Icon(Icons.notes)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => _pickMedia('pickAlertImage'), icon: const Icon(Icons.image_outlined), label: Text(_imagePath == null ? 'افزودن تصویر' : 'تغییر تصویر'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => _pickMedia('pickAlertSound'), icon: const Icon(Icons.music_note), label: Text(_soundPath == null ? 'انتخاب صدای زنگ' : 'تغییر صدای زنگ'))),
          ]),
          if (_imagePath != null && File(_imagePath!).existsSync()) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(_imagePath!), height: 130, width: double.infinity, fit: BoxFit.contain)),
          ],
          if (_soundPath != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('فایل صدای اختصاصی انتخاب شده است.', style: TextStyle(color: Colors.white60, fontSize: 11))),
          const SizedBox(height: 12),
          Row(children: [
            const Expanded(child: Text('تعداد تکرار زنگ')),
            DropdownButton<int>(value: _repeatCount, items: List.generate(10, (index) => DropdownMenuItem(value: index + 1, child: Text('${index + 1} بار'))), onChanged: (value) { if (value != null) setState(() => _repeatCount = value); }),
          ]),
          Row(children: [const Expanded(child: Text('شدت صدای هشدار')), Text('${_volumePercent.round()}٪')]),
          Slider(value: _volumePercent, min: 0, max: 100, divisions: 20, label: '${_volumePercent.round()}٪', onChanged: (value) => setState(() => _volumePercent = value)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('لرزش هنگام هشدار'), value: _vibrationEnabled, onChanged: (value) => setState(() => _vibrationEnabled = value)),
          const SizedBox(height: 12),
          TextField(
            controller: _targetController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'قیمت هدف',
              hintText: 'مثلاً 95000',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.price_change_outlined),
            ),
          ),
          const SizedBox(height: 12),
          const Text('جهت عبور قیمت', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'cross_up', label: Text('عبور از پایین به بالا'), icon: Icon(Icons.trending_up)),
              ButtonSegment(value: 'cross_down', label: Text('عبور از بالا به پایین'), icon: Icon(Icons.trending_down)),
            ],
            selected: {_direction},
            onSelectionChanged: (value) => setState(() => _direction = value.first),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _saving ? null : _saveAlert,
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_editingId == null ? Icons.add_alert : Icons.save_outlined),
            label: Text(_editingId == null ? 'ذخیره و فعال‌کردن هشدار' : 'ذخیره تغییرات'),
          ),
          if (_editingId != null)
            TextButton(
              onPressed: () => setState(_resetEditor),
              child: const Text('انصراف از ویرایش'),
            ),
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(child: Text('هشدارهای ثبت‌شده', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
              Text('${_alerts.length} مورد', style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_alerts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('هنوز هشداری برای این دارایی ثبت نشده است.', style: TextStyle(color: Colors.white54))),
            )
          else
            ..._alerts.map(_alertTile),
          const SizedBox(height: 14),
          const Text(
            'پس از اولین اعلان، هشدار خاموش نمی‌شود. تا وقتی قیمت از محدوده شرط خارج نشده، اعلان تکرار نخواهد شد؛ با خروج و عبور دوباره، اعلان مجدداً ارسال می‌شود.',
            style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _alertTile(Map<String, dynamic> alert) {
    final enabled = alert['enabled'] as bool? ?? false;
    final armed = alert['armed'] as bool? ?? true;
    final direction = alert['direction'] as String? ?? 'cross_up';
    return Card(
      color: const Color(0xFF1A222E),
      margin: const EdgeInsets.only(bottom: 9),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            SwitchListTile(
              value: enabled,
              onChanged: (value) => _toggleAlert(alert, value),
              title: Text(((alert['title'] as String?)?.trim().isNotEmpty == true) ? (alert['title'] as String) : _formatPrice(alert['target'] as num?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              subtitle: Text(
                '${direction == 'cross_up' ? 'عبور از پایین به بالا' : 'عبور از بالا به پایین'} · ${enabled ? (armed ? 'فعال و آماده اعلان' : 'فعال؛ منتظر خروج و عبور مجدد') : 'غیرفعال'}',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 12, bottom: 6),
              child: Row(
                children: [
                  Text('آخرین قیمت: ${_formatPrice(alert['lastPrice'] as num?)}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                  const Spacer(),
                  TextButton.icon(onPressed: () => _showAlertDetails(alert), icon: const Icon(Icons.info_outline, size: 17), label: const Text('جزئیات')),
                  IconButton(tooltip: 'ویرایش', onPressed: () => _editAlert(alert), icon: const Icon(Icons.edit_outlined, size: 19)),
                  IconButton(tooltip: 'حذف', onPressed: () => _deleteAlert(alert), icon: const Icon(Icons.delete_outline, size: 19, color: Colors.redAccent)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
