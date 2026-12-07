import 'package:flutter/material.dart';

import '../../services/review_note_catalog_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/portal_page_layout.dart';
import '../../widgets/fomra_app_shell.dart';
import '../../widgets/fomra_breadcrumb.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';

/// Settings › Review notes: the standard notes executives pick from when
/// reviewing a property. Add, rename, drag to reorder, hide or show again.
class ReviewNotesPage extends StatefulWidget {
  const ReviewNotesPage({super.key});

  @override
  State<ReviewNotesPage> createState() => _ReviewNotesPageState();
}

class _ReviewNotesPageState extends State<ReviewNotesPage> {
  ReviewNoteCatalogService get _catalog => ReviewNoteCatalogService.instance;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_rebuild);
    _catalog.load(force: true);
  }

  @override
  void dispose() {
    _catalog.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _save(Future<void> Function() change, String done) async {
    try {
      await change();
      if (mounted) AppFeedback.success(context, done);
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(
          context,
          e is StateError
              ? e.message
              : 'Could not save — only management can change review notes. ($e)');
    }
  }

  Future<void> _edit({ReviewNoteOption? note}) async {
    final ctrl = TextEditingController(text: note?.label ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(note == null ? 'Add review note' : 'Edit review note'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Note'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (saved == null || saved.isEmpty) return;
    if (note == null) {
      await _save(() => _catalog.add(saved),
          'Added "$saved" — it now shows for everyone when reviewing');
    } else if (saved != note.label) {
      await _save(() => _catalog.rename(note.id, saved), 'Renamed to "$saved"');
    }
  }

  @override
  Widget build(BuildContext context) {
    final notes = _catalog.current;
    final hidden = _catalog.all.where((r) => !r.active).toList();
    return FomraAppShell(
      currentRoute: '/settings',
      appBar: FomraSubPageAppBar(
        title: 'Review Notes',
        breadcrumbs: FomraBreadcrumbs.forSettingsChild('Review Notes'),
      ),
      backgroundColor: context.fomraPageBg,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          SectionHeader(
            title: 'Review notes',
            subtitle: 'The notes everyone picks from when reviewing a property '
                '(they can still choose "Other" and type one). Add, rename, '
                'drag to reorder, or hide one — changes show on every phone.',
            icon: Icons.rate_review_outlined,
            trailing: TextButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add note'),
            ),
          ),
          const SizedBox(height: 12),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (a, b) =>
                _save(() => _catalog.reorder(a, b), 'Order saved'),
            children: [
              for (var i = 0; i < notes.length; i++)
                Card(
                  key: ValueKey(notes[i].id),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: const Icon(Icons.drag_indicator_rounded),
                    ),
                    title: Text(notes[i].label),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: 'Edit',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _edit(note: notes[i]),
                      ),
                      IconButton(
                        tooltip: 'Hide',
                        icon: Icon(Icons.visibility_off_outlined,
                            size: 20, color: AppColors.error),
                        onPressed: () => _save(
                            () => _catalog.setActive(notes[i].id, false),
                            '"${notes[i].label}" hidden'),
                      ),
                    ]),
                  ),
                ),
            ],
          ),
          if (hidden.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'HIDDEN — not offered when reviewing',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: context.fomraTextTertiary,
              ),
            ),
            const SizedBox(height: 8),
            for (final r in hidden)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(r.label),
                  trailing: TextButton.icon(
                    onPressed: () => _save(() => _catalog.setActive(r.id, true),
                        '"${r.label}" offered again'),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('Show again'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
