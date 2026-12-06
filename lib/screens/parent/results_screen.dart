import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/result_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/parent_service.dart';
import '../../utils/format_utils.dart';

class ParentResultsScreen extends StatefulWidget {
  const ParentResultsScreen({super.key});

  @override
  State<ParentResultsScreen> createState() => _ParentResultsScreenState();
}

class _ParentResultsScreenState extends State<ParentResultsScreen> {
  String? _selectedStudentId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (_selectedStudentId == null && auth.linkedStudentIds.isNotEmpty) {
      _selectedStudentId = auth.linkedStudentIds.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      appBar: AppBar(title: Text('nav_results'.tr())),
      body: auth.linkedStudentIds.isEmpty
          ? Center(child: Text('no_students_linked'.tr()))
          : StreamBuilder<List<ResultModel>>(
              stream: ParentService.instance.watchPublishedResults(auth.schoolId!, _selectedStudentId ?? auth.linkedStudentIds.first),
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('error'.tr()));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final results = snapshot.data!;

                if (results.isEmpty) return Center(child: Text('no_results'.tr()));

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: results.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final res = results[index];
                    return Card(
                      child: ListTile(
                        title: Text(res.examName, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('result_row'.tr(args: [
                          res.percentage.toStringAsFixed(1),
                          res.grade
                        ])),
                        trailing: res.position != null
                            ? Text('position_label'.tr(args: ['${res.position}']),
                                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold))
                            : null,
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
