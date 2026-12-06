import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/fee_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/parent_service.dart';
import '../../utils/format_utils.dart';

class ParentFeesScreen extends StatefulWidget {
  const ParentFeesScreen({super.key});

  @override
  State<ParentFeesScreen> createState() => _ParentFeesScreenState();
}

class _ParentFeesScreenState extends State<ParentFeesScreen> {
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
      appBar: AppBar(title: Text('nav_fees'.tr())),
      body: auth.linkedStudentIds.isEmpty
          ? Center(child: Text('no_students_linked'.tr()))
          : StreamBuilder<List<FeeModel>>(
              stream: ParentService.instance.watchFees(auth.schoolId!, _selectedStudentId ?? auth.linkedStudentIds.first),
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('error'.tr()));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final fees = snapshot.data!;

                if (fees.isEmpty) return Center(child: Text('no_fees'.tr()));

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: fees.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final fee = fees[index];
                    final isPaid = fee.balance <= 0.001;
                    return Card(
                      child: ListTile(
                        title: Text(FormatUtils.monthName(fee.month), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          isPaid ? 'fee_paid'.tr() : 'dues_pkr'.tr(args: [FormatUtils.pkr(fee.balance)]),
                          style: TextStyle(color: isPaid ? AppColors.success : AppColors.error),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(FormatUtils.pkr(fee.amountDue), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            if (fee.paidAt != null)
                              Text(FormatUtils.date(fee.paidAt!), style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
