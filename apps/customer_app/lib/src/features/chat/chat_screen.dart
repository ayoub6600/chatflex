import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _showAttachmentMenu() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => const SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'أضف إلى المحادثة',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              SizedBox(height: 12),
              _AttachmentTile(
                icon: Icons.photo_outlined,
                title: 'الصور',
                subtitle: 'اختار من المعرض',
              ),
              _AttachmentTile(
                icon: Icons.photo_camera_outlined,
                title: 'الكاميرا',
                subtitle: 'صوّر فاتورة أو مستند',
              ),
              _AttachmentTile(
                icon: Icons.description_outlined,
                title: 'الملفات',
                subtitle: 'PDF ومستندات — قريبًا',
              ),
              _AttachmentTile(
                icon: Icons.auto_fix_high_outlined,
                title: 'تعديل صورة',
                subtitle: 'ابدأ مهمة إخراج جديدة',
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChatFlexMark(size: 38),
            SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ChatFlex',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  'تشات فليكس',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.account_balance_wallet_outlined, size: 17),
            label: const Text('40 وحدة'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 16),
                children: [
                  Center(
                    child: Column(
                      children: [
                        const ChatFlexMark(size: 58),
                        const SizedBox(height: 16),
                        Text(
                          'كيف نقدر نساعدك؟',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'اسأل، ارفع صورة، أو خلّينا نختار لك الموديل الأنسب حسب طلبك وميزانيتك.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 30),
                  _QuickAction(
                    icon: Icons.receipt_long_outlined,
                    title: 'اشرحلي صورة',
                    subtitle: 'فاتورة، مستند، أو لقطة شاشة',
                    onTap: () => _controller.text = 'بكم حسبولي التوصيل؟',
                  ),
                  const SizedBox(height: 10),
                  _QuickAction(
                    icon: Icons.auto_fix_high_outlined,
                    title: 'عدّل لي الصورة',
                    subtitle: 'غيّر الخلفية أو جهّز نسخة جديدة',
                    onTap: () => _controller.text = 'خلّي الخلفية بيضاء',
                  ),
                  const SizedBox(height: 10),
                  _QuickAction(
                    icon: Icons.support_agent_outlined,
                    title: 'أنشئ موظفًا ذكيًا',
                    subtitle: 'مساعد يتابع المهام والمواعيد — معاينة مستقبلية',
                    onTap: () => context.push('/agents'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.auto_awesome, size: 15),
                    label: const Text('اختارلي  ⌄'),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      border: Border.all(
                        color: colors.outline.withValues(alpha: .6),
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        _ComposerButton(
                          icon: Icons.add,
                          onPressed: _showAttachmentMenu,
                        ),
                        _ComposerButton(
                          icon: Icons.graphic_eq_rounded,
                          onPressed: () => context.push('/voice'),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            focusNode: _focusNode,
                            textDirection: TextDirection.rtl,
                            decoration: const InputDecoration(
                              hintText: 'اكتب رسالة',
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        _ComposerButton(
                          icon: Icons.arrow_upward_rounded,
                          filled: true,
                          onPressed: () {
                            if (_controller.text.trim().isEmpty) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'إرسال تجريبي محلي — لم يتم الاتصال بمزوّد AI.',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      'المعاينة محلية؛ لا يتم إرسال النصوص أو الصور إلى أي مزوّد.',
                      style: TextStyle(
                        fontSize: 10,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerButton extends StatelessWidget {
  const _ComposerButton({
    required this.icon,
    required this.onPressed,
    this.filled = false,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: IconButton.filledTonal(
      onPressed: onPressed,
      style: filled
          ? IconButton.styleFrom(
              backgroundColor: ChatFlexColors.orangeStrong,
              foregroundColor: Colors.white,
            )
          : null,
      icon: Icon(icon),
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: ChatFlexColors.orange.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: ChatFlexColors.orangeStrong),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    ),
  );
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: ChatFlexColors.orangeStrong),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    onTap: () => Navigator.pop(context),
  );
}
