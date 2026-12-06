import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/fee_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/fee_service.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/fees/fee_actions.dart';

/// "Send all reminders": a fast tap-through queue. WhatsApp cannot be
/// triggered in true bulk without a paid API, so the app opens ONE
/// pre-filled WhatsApp chat at a time and the human presses Send there.
class ReminderFlowScreen extends StatefulWidget {
  final String month; // YYYY-MM
  const ReminderFlowScreen({super.key, required this.month});

  @override
  State<ReminderFlowScreen> createState() => _ReminderFlowScreenState();
}

class _ReminderFlowScreenState extends State<ReminderFlowScreen> {
  List<FeeModel> _queue = [];
  Map<String, String> _classNames = {};
  int _index = 0;
  int _opened = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fees = await FeeService().getFeesByMonth(schoolId, widget.month);
      final classes = await ClassService().loadClasses(schoolId);
      _classNames = {for (final c in classes) c.id: c.name};
      final unpaid = fees.where((f) => f.balance > 0.001).toList()
        ..sort((a, b) {
          final c = (_classNames[a.classId] ?? '').compareTo(_classNames[b.classId] ?? '');
          if (c != 0) return c;
          final x = int.tryParse(a.rollNumber);
          final y = int.tryParse(b.rollNumber);
          if (x != null && y != null) return x.compareTo(y);
          return a.studentName.compareTo(b.studentName);
        });
      if (mounted) setState(() => _queue = unpaid);
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCurrent() async {
    if (_busy || _index >= _queue.length) return;
    final fee = _queue[_index];
    setState(() => _busy = true);
    final opened = await FeeActions.whatsAppReminder(
        context, fee, _classNames[fee.classId] ?? '');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (opened) {
        _opened++;
        _index++;
      }
    });
  }

  void _skip() {
    if (_index < _queue.length) setState(() => _index++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('rem_title'.tr())),
      body: Builder(builder: (context) {
        if (_loading) return LoadingIndicator(message: 'loading'.tr());
        if (_error != null) return AppErrorWidget(message: _error!, onRetry: _load);
        if (_queue.isEmpty) {
          return EmptyState(icon: Icons.verified_outlined, title: 'rem_none'.tr());
        }

        final done = _index >= _queue.length;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(Fmt.monthLabel(widget.month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  'rem_progress'.tr(namedArgs: {
                    'current': '${done ? _queue.length : _index + 1}',
                    'total': '${_queue.length}',
                  }),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _queue.isEmpty ? 0 : _index / _queue.length,
                  minHeight: 8,
                ),
                const SizedBox(height: 16),
                if (done) _doneCard() else _currentCard(_queue[_index]),
                const SizedBox(height: 16),
                Text('rem_help'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _doneCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.check_circle, color: AppColors.success, size: 56),
            const SizedBox(height: 8),
            Text('rem_done'.tr(),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('rem_done_body'.tr(
                namedArgs: {'sent': '$_opened', 'total': '${_queue.length}'})),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.pop(),
              child: Text('close'.tr()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _currentCard(FeeModel fee) {
    final reminded = fee.reminderSentAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(fee.studentName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              [
                _classNames[fee.classId] ?? '',
                'roll_short'.tr(namedArgs: {'roll': fee.rollNumber}),
              ].where((e) => e.isNotEmpty).join('  ·  '),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (fee.fatherName.isNotEmpty)
              Text(fee.fatherName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            Text(Fmt.pkr(fee.balance),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.error)),
            if (reminded != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'fee_reminder_sent_at'.tr(namedArgs: {'date': Fmt.date(reminded)}),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _busy ? null : _openCurrent,
              icon: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.chat),
              label: Text('rem_open'.tr(namedArgs: {'name': fee.studentName})),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : _skip,
              child: Text('rem_skip'.tr()),
            ),
          ],
        ),
      ),
    );
  }
}
