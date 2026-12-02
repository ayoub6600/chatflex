import 'dart:typed_data';
import 'dart:math';

import 'package:api_client/api_client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

class InvoiceQuoteScreen extends StatefulWidget {
  const InvoiceQuoteScreen({super.key});

  @override
  State<InvoiceQuoteScreen> createState() => _InvoiceQuoteScreenState();
}

class _InvoiceQuoteScreenState extends State<InvoiceQuoteScreen> {
  final _prompt = TextEditingController(text: 'اشرح لي هذه الفاتورة');
  final _api = ChatFlexApiClient(
    baseUrl: const String.fromEnvironment(
      'CHATFLEX_API_URL',
      defaultValue: 'http://127.0.0.1:8000',
    ),
  );
  Uint8List? _image;
  String? _filename;
  int? _quote;
  Map<String, dynamic>? _result;
  String? _requestKey;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _chooseImage() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (!mounted || file == null) return;
      final length = await file.length();
      if (!mounted) return;
      if (length == null || length > 5 * 1024 * 1024) {
        setState(() => _error = 'اختر صورة بحجم لا يتجاوز 5 ميغابايت.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _image = bytes;
        _filename = file.name;
        _quote = null;
        _result = null;
        _requestKey = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر فتح الصورة. حاول مرة أخرى.');
    }
  }

  String _newRequestKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _execute() async {
    if (_image == null || _filename == null || _quote == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _requestKey ??= _newRequestKey();
    try {
      final result = await _api.executeDemoInvoice(
        image: _image!,
        filename: _filename!,
        prompt: _prompt.text.trim(),
        requestKey: _requestKey!,
      );
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'تعذّر تنفيذ التجربة. تحقق من الخادم أو الرصيد ثم أعد المحاولة.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestQuote() async {
    if (_image == null || _filename == null || _prompt.text.trim().isEmpty) {
      setState(() => _error = 'اختر صورة واكتب سؤالك أولًا.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _quote = null;
    });
    try {
      final units = await _api.quoteInvoice(
        image: _image!,
        filename: _filename!,
        prompt: _prompt.text.trim(),
      );
      if (mounted) setState(() => _quote = units);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'تعذّر الحصول على التقدير. تأكد من تشغيل الخادم المحلي وحاول مجددًا.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('تجربة الفاتورة')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'ابدأ بصورة فاتورتك',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'اختر صورة واكتب سؤالك لتحصل على تقدير تجريبي قبل التنفيذ.',
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _busy ? null : _chooseImage,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_filename ?? 'اختار صورة'),
            ),
            if (_image != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(_image!, height: 180, fit: BoxFit.contain),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _prompt,
              maxLines: 3,
              maxLength: 2000,
              onChanged: (_) => setState(() {
                _quote = null;
                _result = null;
                _requestKey = null;
              }),
              decoration: const InputDecoration(labelText: 'شنو تبي تعرف؟'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _requestQuote,
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('احسب التقدير'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_quote != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'التقدير: $_quote وحدات تجريبية',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'رصيد تجريبي فقط؛ التنفيذ لا يحلل الصورة فعليًا.',
                      ),
                      const SizedBox(height: 12),
                      if (_result == null)
                        FilledButton(
                          onPressed: _busy ? null : _execute,
                          child: const Text('وافق ونفّذ التجربة'),
                        ),
                      if (_result != null) ...[
                        Text(_result!['result'] as String),
                        const SizedBox(height: 8),
                        Text(
                          'الرصيد التجريبي المتبقي: ${_result!['balance_after']} وحدة',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
