import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'model.dart';

class HomeworkList extends StatelessWidget {
  const HomeworkList({
    super.key,
    required this.snapshot,
    required this.onScrape,
    required this.onCompleted,
  });

  final Snapshot? snapshot;
  final VoidCallback? onScrape;
  final void Function(int, bool)? onCompleted;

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
        if (onScrape != null)
          FilledButton.icon(
            onPressed: onScrape,
            icon: const Icon(Icons.sync),
            label: const Text('Scrape homework'),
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
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(task['title'] ?? 'Homework'),
                    content: SingleChildScrollView(child: _details(task)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
                leading: Checkbox(
                  semanticLabel: 'Mark ${task['title'] ?? 'homework'} complete',
                  value: task['completed'] == 'true',
                  onChanged: onCompleted == null
                      ? null
                      : (value) => onCompleted!(index, value ?? false),
                ),
                title: Text(
                  task['title']?.isNotEmpty == true
                      ? task['title']!
                      : 'Untitled homework',
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: _details(task),
                ),
              ),
            ),
          ),
      ],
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
    ],
  );
}
