import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../app/firestore_paths.dart';
import '../../models/class_model.dart';
import '../../models/student_summary_model.dart';
import '../../services/auth_service.dart';
import '../../services/message_templates.dart';
import '../../services/push_sender_client.dart';
import '../../utils/phone_utils.dart';
import 'whatsapp_queue_screen.dart';

/// ANNOUNCEMENTS (owner only): choose one class, several classes or all; title
/// and body; "Send push to parents" (via PushSenderClient) and/or "Open
/// WhatsApp queue". Push button is disabled while offline.
class AnnouncementsScreen extends StatefulWidget {
  final String schoolId;
  final String institutionName;
  final String institutionPhone;

  const AnnouncementsScreen({
    super.key,
    required this.schoolId,
    required this.institutionName,
    required this.institutionPhone,
  });

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  List<ClassModel> _classes = [];
  final Set<String> _selectedClassIds = {};
  bool _selectAll = false;
  bool _loading = true;
  bool _sendingPush = false;
  bool _online = true;

  @override
  void initState() {
    super.initState();
    _loadClasses();
    _checkConnectivity();
    Connectivity().onConnectivityChanged.listen((result) {
      final online = !result.contains(ConnectivityResult.none);
      if (mounted && online != _online) {
        setState(() => _online = online);
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _loadClasses() async {
    try {
      final snap = await FirestorePaths.classes(widget.schoolId)
          .orderBy('displayOrder')
          .get();
      if (!mounted) return;
      setState(() {
        _classes = snap.docs.map((d) => ClassModel.fromFirestore(d)).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load classes: $e')),
      );
    }
  }

  Future<void> _checkConnectivity() async {
    final result = await Connectivity().checkConnectivity();
    if (mounted) {
      setState(() => _online = !result.contains(ConnectivityResult.none));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Send Announcement'),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Title
                  TextFormField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: 'Title *',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.title),
                    ),
                    maxLength: 100,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 16),

                  // Body
                  TextFormField(
                    controller: _bodyController,
                    decoration: const InputDecoration(
                      labelText: 'Message Body *',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.message),
                      alignLabelWithHint: true,
                    ),
                    maxLines: 6,
                    maxLength: 500,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 24),

                  // Class selection
                  Text(
                    'Select Recipients',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),

                  CheckboxListTile(
                    value: _selectAll,
                    onChanged: (v) {
                      setState(() {
                        _selectAll = v ?? false;
                        if (_selectAll) {
                          _selectedClassIds.clear();
                          _selectedClassIds
                              .addAll(_classes.map((c) => c.id));
                        } else {
                          _selectedClassIds.clear();
                        }
                      });
                    },
                    title: const Text('All Classes'),
                    tileColor:
                        Theme.of(context).colorScheme.primaryContainer.withOpacity(0.3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(height: 8),

                  ..._classes.map((cls) {
                    final selected = _selectedClassIds.contains(cls.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: CheckboxListTile(
                        value: selected,
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              _selectedClassIds.add(cls.id);
                              if (_selectedClassIds.length == _classes.length) {
                                _selectAll = true;
                              }
                            } else {
                              _selectedClassIds.remove(cls.id);
                              _selectAll = false;
                            }
                          });
                        },
                        title: Text(cls.name),
                        subtitle: Text('${cls.studentCount} students'),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.outline,
                            width: 1,
                          ),
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 24),

                  // Send buttons
                  if (!_online)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wifi_off,
                            color: Theme.of(context).colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Push notifications require internet connection',
                              style: TextStyle(
                                color:
                                    Theme.of(context).colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  FilledButton.icon(
                    onPressed: _online && !_sendingPush ? _sendPush : null,
                    icon: _sendingPush
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.notifications),
                    label: Text(_sendingPush
                        ? 'Sending...'
                        : 'Send Push to Parents'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 8),

                  OutlinedButton.icon(
                    onPressed: _openWhatsAppQueue,
                    icon: const Icon(Icons.message),
                    label: const Text('Open WhatsApp Queue'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Info text
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 20,
                          color:
                              Theme.of(context).colorScheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'WhatsApp requires one human tap per message. The queue will guide you through sending to each parent.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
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
    );
  }

  Future<void> _sendPush() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedClassIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one class')),
      );
      return;
    }

    setState(() => _sendingPush = true);

    try {
      // Fetch student IDs from selected classes
      final studentIds = await _getStudentIds();

      if (studentIds.isEmpty) {
        throw const AppAuthException('err_no_students');
      }

      // Send push notification
      final result = await PushSenderClient().sendPush(
        schoolId: widget.schoolId,
        type: 'announcement',
        studentIds: studentIds,
        title: _titleController.text.trim(),
        body: _bodyController.text.trim(),
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Push sent: ${result.successCount} delivered, ${result.failureCount} failed',
          ),
          backgroundColor: Theme.of(context).colorScheme.primary,
        ),
      );

      // Clear form after successful send
      _titleController.clear();
      _bodyController.clear();
      setState(() {
        _selectedClassIds.clear();
        _selectAll = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to send: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingPush = false);
    }
  }

  Future<void> _openWhatsAppQueue() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedClassIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one class')),
      );
      return;
    }

    try {
      // Fetch student summaries with phone numbers
      final items = await _buildWhatsAppQueue();

      if (items.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No students with valid phone numbers found'),
          ),
        );
        return;
      }

      if (!mounted) return;

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw const AppAuthException('err_not_signed_in');

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WhatsAppQueueScreen(
            title: 'Announcement',
            items: items,
            schoolId: widget.schoolId,
            sentBy: user.uid,
            notificationType: 'announcement',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to prepare queue: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<List<String>> _getStudentIds() async {
    final futures = _selectedClassIds.map((classId) async {
      final snap = await FirestorePaths.studentSummaries(widget.schoolId)
          .where('classId', isEqualTo: classId)
          .where('isActive', isEqualTo: true)
          .get();
      return snap.docs.map((d) => d.id).toList();
    });

    final results = await Future.wait(futures);
    return results.expand((list) => list).toList();
  }

  Future<List<WhatsAppQueueItem>> _buildWhatsAppQueue() async {
    final items = <WhatsAppQueueItem>[];
    final message = MessageTemplates.announcement(
      title: _titleController.text.trim(),
      body: _bodyController.text.trim(),
      institutionName: widget.institutionName,
      institutionPhone: widget.institutionPhone,
    );

    for (final classId in _selectedClassIds) {
      final snap = await FirestorePaths.studentSummaries(widget.schoolId)
          .where('classId', isEqualTo: classId)
          .where('isActive', isEqualTo: true)
          .get();

      for (final doc in snap.docs) {
        final summary = StudentSummaryModel.fromFirestore(doc);

        // Need to fetch the full student document to get the phone number
        final studentDoc =
            await FirestorePaths.students(widget.schoolId).doc(summary.studentId).get();
        final studentData = studentDoc.data();
        if (studentData == null) continue;

        final phone = studentData['parentMobile'] as String?;
        if (phone == null || !PhoneUtils.isValidMobile(phone)) continue;

        final className = _classes
            .firstWhere((c) => c.id == summary.classId, orElse: () => _emptyClass)
            .name;

        items.add(WhatsAppQueueItem(
          studentId: summary.studentId,
          studentName: summary.studentName,
          className: className.isEmpty ? null : className,
          phone: phone,
          message: message,
        ));
      }
    }

    return items;
  }

  static final _emptyClass = ClassModel(
    id: '',
    schoolId: '',
    name: '',
    monthlyFee: 0,
    displayOrder: 0,
    studentCount: 0,
    workingDays: 0,
  );
}
