import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'model.dart';
import 'windows_title_bar.dart';

class HomeworkList extends StatelessWidget {
  const HomeworkList({
    super.key,
    required this.snapshot,
    required this.onScrape,
    required this.onAutoScrape,
    required this.onCompleted,
    required this.detailsAsPage,
    this.refreshing = false,
    this.refreshError,
  });

  final Snapshot? snapshot;
  final VoidCallback? onScrape;
  final VoidCallback? onAutoScrape;
  final void Function(int, bool)? onCompleted;
  final bool detailsAsPage;
  final bool refreshing;
  final String? refreshError;

  static String _date(String? value) {
    if (value == null || value.isEmpty) return 'Unavailable';
    final date = homeworkDate(value);
    return date == null ? value : DateFormat('d MMM y').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tasks =
        (snapshot?.homework ?? <Map<String, String>>[]).indexed.toList()
          ..sort((a, b) {
            final dateA = homeworkDate(a.$2['due'] ?? '') ?? DateTime(9999);
            final dateB = homeworkDate(b.$2['due'] ?? '') ?? DateTime(9999);
            final date = dateA.compareTo(dateB);
            return date == 0 ? a.$1.compareTo(b.$1) : date;
          });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Homework',
          style: theme.textTheme.headlineLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: onAutoScrape,
              icon: refreshing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
              label: Text(refreshing ? 'Refreshing homework…' : 'Auto scrape'),
            ),
            OutlinedButton.icon(
              onPressed: onScrape,
              icon: const Icon(Icons.open_in_browser),
              label: const Text('Scrape homework'),
            ),
          ],
        ),
        if (refreshError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ),
        if (snapshot?.homeworkAt case final refreshed?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Last updated ${DateFormat.yMMMd().add_jm().format(refreshed.toLocal())}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        if (tasks.isEmpty)
          Text(
            snapshot?.homeworkAt == null
                ? 'No homework saved yet.'
                : 'No homework found in the imported table.',
          ),
        for (final (index, task) in tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                onTap: () => _openDetails(context, task),
                leading: Checkbox(
                  semanticLabel: 'Mark ${task['title'] ?? 'homework'} complete',
                  value: task['completed'] == 'true',
                  onChanged: onCompleted == null
                      ? null
                      : (value) => onCompleted!(index, value ?? false),
                ),
                title: Text(_title(task)),
              ),
            ),
          ),
      ],
    );
  }

  String _title(Map<String, String> task) =>
      task['title']?.isNotEmpty == true ? task['title']! : 'Untitled homework';

  void _openDetails(BuildContext context, Map<String, String> task) {
    if (detailsAsPage) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: usesWindowsTitleBar
                ? const WindowsTitleBar(
                    title: Text('Homework details'),
                    leading: BackButton(),
                  )
                : AppBar(title: const Text('Homework details')),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text(
                        _title(task),
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 20),
                      _details(task),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_title(task)),
        scrollable: true,
        content: _details(task),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _details(Map<String, String> task) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (task['subject']?.isNotEmpty == true) Text(task['subject']!),
      if (task['teacher']?.isNotEmpty == true) Text(task['teacher']!),
      Text('Set ${_date(task['set'])}'),
      Text('Due ${_date(task['due'])}'),
      if (task['status']?.isNotEmpty == true)
        Text('Bromcom · ${task['status']}'),
      const SizedBox(height: 14),
      const Text('Instructions', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      SelectableText(
        task['description'] ?? 'No instructions have been imported.',
      ),
    ],
  );
}
