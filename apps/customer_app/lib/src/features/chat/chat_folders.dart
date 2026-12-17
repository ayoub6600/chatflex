import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../study/study_common.dart';

/// The folder a chat sits in, or null.
String? folderOf(Map<String, dynamic> chat) {
  final folder = chat['folder'];
  return folder is String && folder.trim().isNotEmpty ? folder.trim() : null;
}

/// The customer's folders, in the order they were last used.
List<String> foldersIn(List<Map<String, dynamic>> chats) {
  final names = <String>[];
  for (final chat in chats) {
    final folder = folderOf(chat);
    if (folder != null && !names.contains(folder)) names.add(folder);
  }
  return names;
}

/// Ready names so making a first folder is one tap.
const suggestedFolders = ['الشغل', 'الدراسة', 'البيت', 'أفكار'];

/// Picks a folder for a chat. Returns the folder name, an empty string to
/// take the chat out of its folder, or null when the sheet is closed.
class FolderSheet extends StatefulWidget {
  const FolderSheet({super.key, required this.current, required this.folders});

  final String? current;
  final List<String> folders;

  @override
  State<FolderSheet> createState() => _FolderSheetState();
}

class _FolderSheetState extends State<FolderSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(String name) => Navigator.pop(context, name.trim());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ready = [
      ...widget.folders,
      for (final name in suggestedFolders)
        if (!widget.folders.contains(name)) name,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'حط المحادثة في مجلد', 'Move chat to a folder'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                context,
                'رتّب محادثاتك: الشغل، الدراسة، أو أي اسم تبيه.',
                'Keep chats tidy: work, study, or any name you like.',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in ready)
                  ChoiceChip(
                    key: ValueKey('folder-choice-$name'),
                    avatar: Icon(
                      name == widget.current
                          ? Icons.folder_rounded
                          : Icons.folder_outlined,
                      size: 18,
                      color: ChatFlexColors.orange,
                    ),
                    label: Text(name),
                    selected: name == widget.current,
                    showCheckmark: false,
                    selectedColor: ChatFlexColors.orange.withValues(alpha: .18),
                    onSelected: (_) => _pick(name),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('folder-new-name'),
                    controller: _name,
                    maxLength: 40,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (value) {
                      if (value.trim().isNotEmpty) _pick(value);
                    },
                    decoration: InputDecoration(
                      hintText: tr(context, 'مجلد جديد…', 'New folder…'),
                      prefixIcon: const Icon(Icons.create_new_folder_outlined),
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ListenableBuilder(
                  listenable: _name,
                  builder: (context, _) => FilledButton(
                    key: const ValueKey('folder-new-save'),
                    onPressed: _name.text.trim().isEmpty
                        ? null
                        : () => _pick(_name.text),
                    child: Text(tr(context, 'احفظ', 'Save')),
                  ),
                ),
              ],
            ),
            if (widget.current != null) ...[
              const SizedBox(height: 6),
              TextButton.icon(
                key: const ValueKey('folder-remove'),
                onPressed: () => Navigator.pop(context, ''),
                icon: const Icon(Icons.folder_off_outlined),
                label: Text(
                  tr(context, 'طلّعها من المجلد', 'Take it out of the folder'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// «اليوم», «أمس», «آخر ٧ أيام», «آخر ٣٠ يوم» or «أقدم», like the
/// headers in the chat list of the big chat apps.
String chatAgeLabel(BuildContext context, Object? updatedAt, DateTime now) {
  final when = DateTime.tryParse('${updatedAt ?? ''}')?.toLocal();
  if (when == null) return tr(context, 'أقدم', 'Older');
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(when.year, when.month, when.day);
  final days = today.difference(day).inDays;
  if (days <= 0) return tr(context, 'اليوم', 'Today');
  if (days == 1) return tr(context, 'أمس', 'Yesterday');
  if (days < 7) return tr(context, 'آخر ٧ أيام', 'Previous 7 days');
  if (days < 30) return tr(context, 'آخر ٣٠ يوم', 'Previous 30 days');
  return tr(context, 'أقدم', 'Older');
}
