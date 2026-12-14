import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// «مساعد المحل»: the merchant teaches the assistant about the shop (info,
/// products with prices, Q&A), tries it, and switches auto-replies on.
class ShopPage extends StatefulWidget {
  const ShopPage({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  static const _fields = [
    'name',
    'about',
    'hours',
    'address',
    'delivery',
    'payment',
    'greeting',
    'notes',
  ];

  final Map<String, TextEditingController> _controllers = {
    for (final f in _fields) f: TextEditingController(),
  };
  final _try = TextEditingController();
  Map<String, dynamic>? _shop;
  bool _busy = false;
  String? _tryAnswer;
  bool _tryHandoff = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _try.dispose();
    super.dispose();
  }

  void _apply(Map<String, dynamic> shop) {
    setState(() => _shop = shop);
    for (final f in _fields) {
      _controllers[f]!.text = shop[f] is String ? shop[f] as String : '';
    }
  }

  Future<void> _load() async {
    try {
      _apply(await widget.api.shopProfile());
    } catch (e) {
      _fail(e);
      if (mounted) setState(() => _shop = const {});
    }
  }

  void _fail(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ChatFlexApiClient.errorMessage(e) ?? context.l10n.waError,
        ),
      ),
    );
  }

  Future<void> _run(
    Future<Map<String, dynamic>> Function() work, {
    bool keepFields = false,
    String? done,
  }) async {
    setState(() => _busy = true);
    try {
      final shop = await work();
      if (!mounted) return;
      if (keepFields) {
        setState(() => _shop = shop);
      } else {
        _apply(shop);
      }
      if (done != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveInfo() => _run(
    () => widget.api.shopSave({
      for (final f in _fields) f: _controllers[f]!.text.trim(),
    }),
    done: context.l10n.shopSaved,
  );

  Future<void> _toggleListed(bool on) =>
      _run(() => widget.api.shopSave({'listed': on}), keepFields: true);

  Future<void> _toggleAuto(bool on) =>
      _run(() => widget.api.shopSave({'auto_reply': on}), keepFields: true);

  Future<void> _tryIt() async {
    final message = _try.text.trim();
    if (message.isEmpty) return;
    setState(() => _busy = true);
    try {
      final reply = await widget.api.shopPreview(message);
      if (mounted) {
        setState(() {
          _tryAnswer = '${reply['text'] ?? ''}';
          _tryHandoff = reply['handoff'] == true;
        });
      }
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Adds or edits a product (`products`) or a question (`faqs`).
  Future<void> _editItem(String kind, [Map<String, dynamic>? item]) async {
    final l10n = context.l10n;
    final product = kind == 'products';
    final title = TextEditingController(text: '${item?['title'] ?? ''}');
    final body = TextEditingController(
      text: item?['body'] is String ? item!['body'] as String : '',
    );
    final price = TextEditingController(
      text: item?['price'] == null ? '' : '${item!['price']}',
    );
    var available = item?['available'] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(product ? l10n.shopAddProduct : l10n.shopAddFaq),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('shop-item-title'),
                  controller: title,
                  decoration: InputDecoration(
                    labelText: product
                        ? l10n.shopProductName
                        : l10n.shopQuestion,
                  ),
                ),
                if (product)
                  TextField(
                    key: const ValueKey('shop-item-price'),
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: l10n.shopPrice),
                  ),
                TextField(
                  key: const ValueKey('shop-item-body'),
                  controller: body,
                  minLines: product ? 1 : 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: product
                        ? l10n.shopProductDetail
                        : l10n.shopAnswer,
                  ),
                ),
                if (product)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.shopAvailable),
                    value: available,
                    onChanged: (v) => setDialog(() => available = v),
                  ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              key: const ValueKey('shop-item-save'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.shopSave),
            ),
          ],
        ),
      ),
    );
    final data = <String, dynamic>{
      'title': title.text.trim(),
      'body': body.text.trim(),
      if (product) 'available': available,
      if (product)
        'price': double.tryParse(price.text.trim().replaceAll(',', '.')),
    };
    // The dialog still animates out with these fields; dispose them after that.
    Future<void>.delayed(const Duration(seconds: 1), () {
      title.dispose();
      body.dispose();
      price.dispose();
    });
    if (ok != true || (data['title'] as String).isEmpty) return;
    final id = item?['id'];
    await _run(
      () => id is int
          ? widget.api.shopUpdateItem(kind, id, data)
          : widget.api.shopAddItem(kind, data),
      keepFields: true,
    );
  }

  Widget _items(String kind) {
    final l10n = context.l10n;
    final product = kind == 'products';
    final items = (_shop?[kind] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(
              product ? l10n.shopProducts : l10n.shopFaqs,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            trailing: TextButton.icon(
              key: ValueKey('shop-add-$kind'),
              onPressed: _busy ? null : () => _editItem(kind),
              icon: const Icon(Icons.add),
              label: Text(product ? l10n.shopAddProduct : l10n.shopAddFaq),
            ),
          ),
          for (final item in items)
            ListTile(
              key: ValueKey('shop-$kind-${item['id']}'),
              title: Text('${item['title']}'),
              subtitle: Text(
                product
                    ? [
                        if (item['price'] != null) '${item['price']} د.ل',
                        if (item['available'] == false) '✕',
                        if (item['body'] is String) item['body'] as String,
                      ].join(' · ')
                    : '${item['body'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: _busy ? null : () => _editItem(kind, item),
              trailing: IconButton(
                tooltip: l10n.shopDelete,
                onPressed: _busy
                    ? null
                    : () => _run(
                        () =>
                            widget.api.shopDeleteItem(kind, item['id'] as int),
                        keepFields: true,
                      ),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shop = _shop;
    final labels = {
      'name': l10n.shopName,
      'about': l10n.shopAbout,
      'hours': l10n.shopHours,
      'address': l10n.shopAddress,
      'delivery': l10n.shopDelivery,
      'payment': l10n.shopPayment,
      'greeting': l10n.shopGreeting,
      'notes': l10n.shopNotes,
    };
    return Scaffold(
      key: const ValueKey('shop-page'),
      appBar: AppBar(title: Text(l10n.shopTitle)),
      body: shop == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(l10n.shopIntro),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    key: const ValueKey('shop-auto-reply'),
                    title: Text(l10n.shopAutoReply),
                    subtitle: Text(l10n.shopAutoReplyHint),
                    value: shop['auto_reply'] == true,
                    onChanged: _busy ? null : _toggleAuto,
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    key: const ValueKey('shop-listed'),
                    title: const Text('اظهر منتجاتي في «وريني»'),
                    subtitle: const Text(
                      'لما حد يقول للأخطبوط «وريني» منتج عندك، يطلعله سعرك واسم محلك وعنوانه.',
                    ),
                    value: shop['listed'] == true,
                    onChanged: _busy ? null : _toggleListed,
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.shopInfo,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final f in _fields)
                          TextField(
                            key: ValueKey('shop-field-$f'),
                            controller: _controllers[f],
                            minLines: 1,
                            maxLines: f == 'about' || f == 'notes' ? 4 : 2,
                            decoration: InputDecoration(labelText: labels[f]),
                          ),
                        const SizedBox(height: 12),
                        FilledButton(
                          key: const ValueKey('shop-save-info'),
                          onPressed: _busy ? null : _saveInfo,
                          child: Text(l10n.shopSave),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _items('products'),
                const SizedBox(height: 12),
                _items('faqs'),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.shopTry,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        TextField(
                          key: const ValueKey('shop-try-input'),
                          controller: _try,
                          decoration: InputDecoration(
                            hintText: l10n.shopTryHint,
                            suffixIcon: IconButton(
                              key: const ValueKey('shop-try-send'),
                              onPressed: _busy ? null : _tryIt,
                              icon: const Icon(Icons.send),
                            ),
                          ),
                          onSubmitted: (_) => _tryIt(),
                        ),
                        if (_tryAnswer != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _tryAnswer!,
                            key: const ValueKey('shop-try-answer'),
                          ),
                          if (_tryHandoff)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                l10n.shopTryHandoff,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
