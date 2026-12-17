import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'desktop_agent.dart';

/// «الكمبيوتر»: one switch to let ChatFlex drive this Windows computer.
class DesktopPage extends StatefulWidget {
  const DesktopPage({super.key});

  @override
  State<DesktopPage> createState() => _DesktopPageState();
}

class _DesktopPageState extends State<DesktopPage> {
  final _agent = DesktopAgent.instance;
  late final _phone = TextEditingController(text: _agent.myWhatsApp);
  late final _sql = TextEditingController(text: _agent.sqlConnection);

  @override
  void dispose() {
    _phone.dispose();
    _sql.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الكمبيوتر وأبو غريس')),
      body: !DesktopAgent.supported
          ? ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'نزّل شات فلكس على كمبيوتر الشركة (ويندوز)، سجّل دخول بنفس الحساب، '
                  'وافتح الإضافات ← الكمبيوتر ← اسمح. بعدها اطلب من هنا أو بالصوت '
                  '(مثلا: «اعملي فاتورة مبدئية لمحمد وابعثهالي على الواتساب») وهو يخدمها على الكمبيوتر.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://chatflex.aljidartech.com/windows'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.download),
                  label: const Text('رابط التنزيل للويندوز'),
                ),
              ],
            )
          : ListenableBuilder(
              listenable: _agent,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  SwitchListTile(
                    key: const ValueKey('desktop-allow'),
                    value: _agent.allowed,
                    onChanged: _agent.setAllowed,
                    title: const Text('اسمح لشات فلكس يتحكم في الكمبيوتر'),
                    subtitle: const Text(
                      'مرة وحدة بس. بعدها أي طلب منك في الشات أو بالصوت ينفذه على طول: '
                      'يفتح أبو غريس، يضغط ويكتب، ويبعتلك النتيجة.',
                    ),
                  ),
                  if (_agent.allowed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: FilledButton.icon(
                        key: const ValueKey('desktop-stop'),
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                        ),
                        onPressed: _agent.stop,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('وقّف الشغل'),
                      ),
                    ),
                  if (_agent.status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _agent.status,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  if (_agent.allowed) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم واتسابك (باش يبعتلك عليه)',
                        hintText: '091xxxxxxx',
                      ),
                      onSubmitted: _agent.setMyWhatsApp,
                      onTapOutside: (_) => _agent.setMyWhatsApp(_phone.text),
                    ),
                    const SizedBox(height: 16),
                    ExpansionTile(
                      title: const Text('متقدم: قاعدة بيانات أبو غريس'),
                      subtitle: Text(
                        _agent.sqlConnection.isEmpty
                            ? 'مش مربوطة (يخدم من الشاشة بس)'
                            : 'مربوطة: يقرا الأرصدة والأسعار مباشرة',
                      ),
                      children: [
                        TextField(
                          controller: _sql,
                          decoration: const InputDecoration(
                            labelText: 'Connection string',
                            hintText: 'Server=192.168.0.105;Database=Marketing;Integrated Security=true',
                          ),
                          onSubmitted: _agent.setSqlConnection,
                          onTapOutside: (_) =>
                              _agent.setSqlConnection(_sql.text),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _agent.scan,
                            icon: const Icon(Icons.search),
                            label: const Text('دوّر على أبو غريس من جديد'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _agent.testDb,
                          icon: const Icon(Icons.storage),
                          label: const Text('فحص القاعدة'),
                        ),
                      ],
                    ),
                    if (_agent.dbInfo.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _agent.dbInfo,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: Colors.green.shade700,
                          ),
                        ),
                      ),
                    if (_agent.dbError.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SelectableText(
                          'خطأ القاعدة: ${_agent.dbError}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
