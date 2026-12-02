import 'package:design_system/design_system.dart';

import 'dart:typed_data';
import 'dart:math';

import 'package:api_client/api_client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/api_configuration.dart';

class InvoiceQuoteScreen extends StatefulWidget {
  const InvoiceQuoteScreen({super.key});

  @override
  State<InvoiceQuoteScreen> createState() => _InvoiceQuoteScreenState();
}

class _InvoiceQuoteScreenState extends State<InvoiceQuoteScreen> {
  final _prompt = TextEditingController();
  bool _promptInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_promptInitialized) {
      _prompt.text = context.l10n.invoicePrompt;
      _promptInitialized = true;
    }
  }

  final _api = ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl);
  Uint8List? _image;
  String? _filename;
  int? _quote;
  Map<String, dynamic>? _result;
  String? _requestKey;
  String Function(ChatFlexLocalizations)? _error;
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
        setState(() => _error = (l10n) => l10n.imageTooLarge);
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
      if (mounted) setState(() => _error = (l10n) => l10n.imageOpenError);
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
        setState(() => _error = (l10n) => l10n.demoExecuteError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestQuote() async {
    if (_image == null || _filename == null || _prompt.text.trim().isEmpty) {
      setState(() => _error = (l10n) => l10n.imageQuestionRequired);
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
        setState(() => _error = (l10n) => l10n.quoteLoadError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.invoiceDemo),
      actions: const [LanguageMenu()],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: EdgeInsets.all(20),
          children: [
            Text(
              context.l10n.invoiceStart,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 8),
            Text(context.l10n.invoiceIntro),
            SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _busy ? null : _chooseImage,
              icon: Icon(Icons.add_photo_alternate_outlined),
              label: Text(_filename ?? context.l10n.chooseImage),
            ),
            if (_image != null) ...[
              SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(_image!, height: 180, fit: BoxFit.contain),
              ),
            ],
            SizedBox(height: 16),
            TextField(
              controller: _prompt,
              maxLines: 3,
              maxLength: 2000,
              onChanged: (_) => setState(() {
                _quote = null;
                _result = null;
                _requestKey = null;
              }),
              decoration: InputDecoration(
                labelText: context.l10n.questionLabel,
              ),
            ),
            SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _requestQuote,
              child: _busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(context.l10n.calculateEstimate),
            ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  _error!(context.l10n),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_quote != null)
              Card(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.invoiceEstimate(_quote! as Object),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(context.l10n.demoImageDisclaimer),
                      SizedBox(height: 12),
                      if (_result == null)
                        FilledButton(
                          onPressed: _busy ? null : _execute,
                          child: Text(context.l10n.approveDemo),
                        ),
                      if (_result != null) ...[
                        Text(context.l10n.demoResult),
                        SizedBox(height: 8),
                        Text(
                          context.l10n.demoBalanceRemaining(
                            _result!['balance_after'] as Object,
                          ),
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
