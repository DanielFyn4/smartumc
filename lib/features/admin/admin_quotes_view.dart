import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/design_system/app_colors.dart';
import 'admin_form_modal.dart';
import 'admin_repository.dart';
import 'admin_student_views.dart';

/// Admin & Super Admin Daily Quotes management view.
/// Quotes configured here rotate every 1 minute on the Student Homepage.
class AdminQuotesView extends StatefulWidget {
  const AdminQuotesView({
    required this.quotes,
    required this.repository,
    required this.onRefresh,
    super.key,
  });

  final List<Map<String, dynamic>> quotes;
  final AdminRepository repository;
  final Future<void> Function() onRefresh;

  @override
  State<AdminQuotesView> createState() => _AdminQuotesViewState();
}

class _AdminQuotesViewState extends State<AdminQuotesView> {
  final _searchCtrl = TextEditingController();
  String _categoryFilter = 'all';

  static const _categories = <String>[
    'Stoicism',
    'Focus',
    'Growth',
    'Discipline',
    'Resilience',
    'General',
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.quotes.where((q) {
      final category = (q['category'] as String?) ?? 'Stoicism';
      if (_categoryFilter != 'all' && category != _categoryFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final hay = [
        q['quoteText'],
        q['author'],
        q['category'],
        q['status'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daily Quotes',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'PlusJakartaSans',
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Manage motivational quotes displayed on the Student Homepage (rotates every 1 minute).',
                    style: TextStyle(color: AppColors.slate, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              key: const ValueKey('admin-add-quote-cta'),
              style: adminPrimaryButtonStyle(),
              onPressed: () => _openQuoteModal(context),
              icon: const Icon(LucideIcons.plus, size: 17),
              label: const Text('Add Quote'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: adminSurfaceCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'Search quotes by text or author...',
                      prefixIcon: const Icon(LucideIcons.search, size: 19),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 17),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: PortalDropdownField<String>(
                    key: const ValueKey('admin-quotes-category-filter'),
                    value: _categoryFilter,
                    options: [
                      const PortalDropdownOption(
                        value: 'all',
                        label: 'All Categories',
                      ),
                      for (final c in _categories)
                        PortalDropdownOption(value: c, label: c),
                    ],
                    onChanged: (v) =>
                        setState(() => _categoryFilter = v ?? 'all'),
                  ),
                ),
              ],
            ),
          ),
        ),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No daily quotes match your filter. Click "+ Add Quote" to add one.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Quote')),
                    DataColumn(label: Text('Author')),
                    DataColumn(label: Text('Category')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((q) {
                    final id = (q['id'] as String?) ?? '';
                    final quoteText = (q['quoteText'] as String?) ?? '';
                    final author = (q['author'] as String?) ?? '-';
                    final category = (q['category'] as String?) ?? 'Stoicism';
                    final status = (q['status'] as String?) ?? 'active';

                    return DataRow(
                      cells: [
                        DataCell(
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Text(
                              quoteText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            author,
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            category,
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(adminStatusBadge(status)),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    _openQuoteModal(context, existing: q),
                                child: const Text('Edit'),
                              ),
                              if (id.isNotEmpty)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFB91C1C),
                                  ),
                                  onPressed: () =>
                                      _confirmDeleteQuote(context, id, author),
                                  child: const Text('Delete'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Future<void> _openQuoteModal(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    final quoteCtrl = TextEditingController(
      text: (existing?['quoteText'] as String?) ?? '',
    );
    final authorCtrl = TextEditingController(
      text: (existing?['author'] as String?) ?? '',
    );
    var category = _categories.contains(existing?['category'])
        ? existing!['category'] as String
        : 'Stoicism';
    var status = (existing?['status'] as String?) == 'inactive'
        ? 'inactive'
        : 'active';

    final save = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: isEdit ? 'Edit Daily Quote' : 'Add Daily Quote',
          subtitle:
              'Active quotes appear in the 1-minute rotating Daily Motivation card for students.',
          icon: LucideIcons.quote,
          primaryLabel: isEdit ? 'Save Changes' : 'Add Quote',
          maxWidth: 580,
          onSubmit: () {
            if (quoteCtrl.text.trim().length < 5 ||
                authorCtrl.text.trim().isEmpty) {
              return;
            }
            Navigator.pop(ctx, true);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Quote Text',
                requiredField: true,
                child: TextField(
                  controller: quoteCtrl,
                  minLines: 3,
                  maxLines: 4,
                  maxLength: 280,
                  decoration: adminInputDecoration(
                    hintText: 'Enter an inspiring quote (concise 1-2 sentences)...',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              AdminLabeledField(
                label: 'Author / Attribution',
                requiredField: true,
                child: TextField(
                  controller: authorCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Marcus Aurelius, Seneca, SmartUMC Campus',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Category',
                  child: PortalDropdownField<String>(
                    value: category,
                    options: [
                      for (final c in _categories)
                        PortalDropdownOption(value: c, label: c),
                    ],
                    onChanged: (v) =>
                        setLocal(() => category = v ?? 'Stoicism'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Status',
                  child: PortalDropdownField<String>(
                    value: status,
                    options: const [
                      PortalDropdownOption(
                        value: 'active',
                        label: 'Active (Shown to Students)',
                      ),
                      PortalDropdownOption(
                        value: 'inactive',
                        label: 'Inactive (Hidden)',
                      ),
                    ],
                    onChanged: (v) => setLocal(() => status = v ?? 'active'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      if (save == true) {
        await widget.repository.upsertDailyQuote({
          if (isEdit) 'quoteId': existing['id'],
          'quoteText': quoteCtrl.text.trim(),
          'author': authorCtrl.text.trim(),
          'category': category,
          'status': status,
        });
        await widget.onRefresh();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEdit ? 'Daily quote updated.' : 'Daily quote added.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to save quote: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([quoteCtrl, authorCtrl]);
    }
  }

  Future<void> _confirmDeleteQuote(
    BuildContext context,
    String id,
    String author,
  ) async {
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Delete Quote',
        subtitle: 'Remove quote by "$author"?',
        icon: LucideIcons.trash2,
        primaryLabel: 'Delete',
        maxWidth: 460,
        onSubmit: () => Navigator.pop(ctx, true),
        child: const Text(
          'This removes the quote from the Student Homepage rotation and records an audit log entry.',
          style: TextStyle(color: AppColors.slate, fontSize: 13.5, height: 1.5),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await widget.repository.deletePortalRecord(
        entityType: 'dailyQuote',
        recordId: id,
      );
      await widget.onRefresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Daily quote deleted.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to delete quote: $e')),
        );
      }
    }
  }
}
