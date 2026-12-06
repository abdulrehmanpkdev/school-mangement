import 'package:flutter/material.dart';

import '../../services/whatsapp_service.dart';

/// A generic reusable tap-through queue for WhatsApp messages. Shows a list
/// of recipients with progress tracking. User taps [Open WhatsApp] to send
/// each message, then [Next] to continue. WhatsApp requires one human tap per
/// message, so this is a fast tap-through queue, not silent bulk sending.
class WhatsAppQueueScreen extends StatefulWidget {
  final String title;
  final List<WhatsAppQueueItem> items;
  final String schoolId;
  final String sentBy;
  final String notificationType; // fee_reminder | absent_alert | announcement

  const WhatsAppQueueScreen({
    super.key,
    required this.title,
    required this.items,
    required this.schoolId,
    required this.sentBy,
    required this.notificationType,
  });

  @override
  State<WhatsAppQueueScreen> createState() => _WhatsAppQueueScreenState();
}

class _WhatsAppQueueScreenState extends State<WhatsAppQueueScreen> {
  final WhatsAppService _whatsapp = const WhatsAppService();
  int _currentIndex = 0;
  bool _opening = false;
  final Set<int> _skipped = {};
  final Set<int> _done = {};

  bool get _allProcessed => _currentIndex >= widget.items.length;
  int get _total => widget.items.length;
  int get _processed => _done.length;

  WhatsAppQueueItem? get _current =>
      _currentIndex < widget.items.length ? widget.items[_currentIndex] : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        elevation: 0,
      ),
      body: _allProcessed ? _buildComplete() : _buildQueue(),
    );
  }

  Widget _buildQueue() {
    final current = _current;
    if (current == null) return const SizedBox.shrink();

    return Column(
      children: [
        // Progress header
        Container(
          color: Theme.of(context).colorScheme.primaryContainer,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Progress: ${_currentIndex + 1} of $_total',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (_currentIndex + 1) / _total,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .onPrimaryContainer
                    .withOpacity(0.2),
                valueColor: AlwaysStoppedAnimation<Color>(
                  Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Sent: $_processed | Remaining: ${_total - _currentIndex}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
              ),
            ],
          ),
        ),

        // Current recipient
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Recipient',
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                        const SizedBox(height: 12),
                        _buildInfoRow(
                          context,
                          'Student',
                          current.studentName,
                          Icons.person,
                        ),
                        if (current.className != null) ...[
                          const SizedBox(height: 8),
                          _buildInfoRow(
                            context,
                            'Class',
                            current.className!,
                            Icons.class_,
                          ),
                        ],
                        const SizedBox(height: 8),
                        _buildInfoRow(
                          context,
                          'Phone',
                          current.phone,
                          Icons.phone,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Message preview
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Message Preview',
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceVariant
                                .withOpacity(0.3),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            current.message,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Info text
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 20,
                        color: Theme.of(context).colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tap "Open WhatsApp" to open the message. You will need to tap Send in WhatsApp, then return here and tap "Next".',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSecondaryContainer,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // Action buttons
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 4,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: _opening ? null : _openWhatsApp,
                  icon: _opening
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text(_opening ? 'Opening...' : 'Open WhatsApp'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _skip,
                        child: const Text('Skip'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _next,
                        child: const Text('Mark Done & Next'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(
      BuildContext context, String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  Widget _buildComplete() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle,
              size: 80,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 24),
            Text(
              'Queue Complete',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              'Sent: $_processed\nSkipped: ${_skipped.length}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.done),
              label: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openWhatsApp() async {
    final current = _current;
    if (current == null || _opening) return;

    setState(() => _opening = true);
    try {
      await _whatsapp.openWhatsApp(current.phone, current.message);
      // Successfully opened WhatsApp - the user will tap Send there, then
      // return here and tap "Mark Done & Next".
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to open WhatsApp: ${e.toString()}'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _skip() {
    setState(() {
      _skipped.add(_currentIndex);
      _currentIndex++;
    });
  }

  Future<void> _next() async {
    final current = _current;
    if (current == null) return;

    // Log the send
    try {
      await _whatsapp.logSend(
        widget.schoolId,
        studentId: current.studentId,
        type: widget.notificationType,
        sentBy: widget.sentBy,
      );
    } catch (e) {
      // Log errors are not critical - continue
      debugPrint('Failed to log WhatsApp send: $e');
    }

    setState(() {
      _done.add(_currentIndex);
      _currentIndex++;
    });
  }
}

class WhatsAppQueueItem {
  final String studentId;
  final String studentName;
  final String? className;
  final String phone;
  final String message;

  const WhatsAppQueueItem({
    required this.studentId,
    required this.studentName,
    this.className,
    required this.phone,
    required this.message,
  });
}
