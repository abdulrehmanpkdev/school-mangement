import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../app/firestore_paths.dart';
import '../../models/student_summary_model.dart';
import '../../utils/format_utils.dart';

/// NOTIFICATION LOG (owner): reads notifications_log ordered by createdAt desc,
/// limit 50 with "load more". Push entries show type, counts and time; wa.me
/// entries show student name (looked up from the already-loaded summaries),
/// type and time. Entries never contain message text.
class NotificationLogScreen extends StatefulWidget {
  final String schoolId;

  const NotificationLogScreen({
    super.key,
    required this.schoolId,
  });

  @override
  State<NotificationLogScreen> createState() => _NotificationLogScreenState();
}

class _NotificationLogScreenState extends State<NotificationLogScreen> {
  final List<NotificationLogEntry> _entries = [];
  final Map<String, String> _studentNames = {}; // studentId -> name cache
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastDoc;

  static const int _pageSize = 50;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _entries.clear();
      _lastDoc = null;
      _hasMore = true;
    });

    await _loadStudentNames();
    await _loadLogs();

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadStudentNames() async {
    try {
      final snap =
          await FirestorePaths.studentSummaries(widget.schoolId).get();
      for (final doc in snap.docs) {
        final summary = StudentSummaryModel.fromFirestore(doc);
        _studentNames[summary.studentId] = summary.studentName;
      }
    } catch (e) {
      debugPrint('Failed to load student names: $e');
    }
  }

  Future<void> _loadLogs() async {
    if (!_hasMore) return;

    try {
      var query = FirestorePaths.notificationsLog(widget.schoolId)
          .orderBy('createdAt', descending: true)
          .limit(_pageSize);

      if (_lastDoc != null) {
        query = query.startAfterDocument(_lastDoc!);
      }

      final snap = await query.get();

      if (snap.docs.isEmpty) {
        if (mounted) setState(() => _hasMore = false);
        return;
      }

      final newEntries = snap.docs
          .map((d) => NotificationLogEntry.fromFirestore(d))
          .toList();

      if (mounted) {
        setState(() {
          _entries.addAll(newEntries);
          _lastDoc = snap.docs.last;
          _hasMore = snap.docs.length == _pageSize;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load logs: $e')),
        );
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;

    setState(() => _loadingMore = true);
    await _loadLogs();
    if (mounted) setState(() => _loadingMore = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification Log'),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadInitial,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? _buildEmpty()
              : _buildList(),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.notifications_none,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            'No notifications sent yet',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _entries.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _entries.length) {
          return _buildLoadMoreButton();
        }
        return _buildLogEntry(_entries[index]);
      },
    );
  }

  Widget _buildLogEntry(NotificationLogEntry entry) {
    final isPush = entry.channel == 'push';
    final icon = isPush ? Icons.notifications : Icons.message;
    final iconColor =
        isPush ? Colors.blue : Colors.green;

    String title;
    String? subtitle;

    if (isPush) {
      // Push entries: show type and count
      title = _formatType(entry.type);
      subtitle = entry.count != null && entry.count! > 1
          ? '${entry.count} recipients'
          : null;
    } else {
      // WhatsApp entries: show student name and type
      final studentName =
          _studentNames[entry.studentId] ?? 'Unknown Student';
      title = studentName;
      subtitle = _formatType(entry.type);
    }

    final timeStr = entry.createdAt != null
        ? _formatTime(entry.createdAt!)
        : 'Unknown time';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: iconColor.withOpacity(0.1),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle),
            ],
            const SizedBox(height: 4),
            Text(
              timeStr,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        trailing: Chip(
          label: Text(
            entry.channel.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  Widget _buildLoadMoreButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: _loadingMore
            ? const CircularProgressIndicator()
            : OutlinedButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.arrow_downward),
                label: const Text('Load More'),
              ),
      ),
    );
  }

  String _formatType(String type) {
    switch (type) {
      case 'fee_reminder':
        return 'Fee Reminder';
      case 'absent_alert':
        return 'Absent Alert';
      case 'result_published':
        return 'Result Published';
      case 'announcement':
        return 'Announcement';
      default:
        return type;
    }
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inMinutes < 1) {
      return 'Just now';
    } else if (diff.inHours < 1) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inDays < 1) {
      return '${diff.inHours}h ago';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d ago';
    } else {
      return Fmt.date(dt);
    }
  }
}

class NotificationLogEntry {
  final String id;
  final String type; // fee_reminder | absent_alert | result_published | announcement
  final String channel; // push | whatsapp
  final String studentId;
  final int? count; // For push notifications with multiple recipients
  final DateTime? createdAt;

  const NotificationLogEntry({
    required this.id,
    required this.type,
    required this.channel,
    required this.studentId,
    this.count,
    this.createdAt,
  });

  factory NotificationLogEntry.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return NotificationLogEntry(
      id: doc.id,
      type: data['type'] as String? ?? '',
      channel: data['channel'] as String? ?? 'push',
      studentId: data['studentId'] as String? ?? '',
      count: (data['count'] as num?)?.toInt(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}
