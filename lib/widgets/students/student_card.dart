import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../models/student_list_item.dart';
import '../../utils/format_utils.dart';
import '../../utils/name_utils.dart';

/// One student row: initials avatar, name, class + roll number, fee chip
/// (green = no dues, red = amount due).
class StudentCard extends StatelessWidget {
  final StudentListItem item;
  final String className;
  final VoidCallback onTap;

  const StudentCard({
    super.key,
    required this.item,
    required this.className,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final due = item.feesDue;
    final hasDue = due != null && due > 0;

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: item.isActive ? AppColors.primary : AppColors.textSecondary,
          child: Text(
            NameUtils.initials(item.name),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (className.isNotEmpty) className,
            'roll_short'.tr(namedArgs: {'roll': item.rollNumber}),
            if (item.fatherName != null && item.fatherName!.isNotEmpty) item.fatherName!,
            if (!item.isActive) 'inactive_label'.tr(),
          ].join('  ·  '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: due == null
            ? null
            : Chip(
                visualDensity: VisualDensity.compact,
                side: BorderSide.none,
                backgroundColor: hasDue
                    ? AppColors.error.withValues(alpha: 0.12)
                    : AppColors.success.withValues(alpha: 0.12),
                label: Text(
                  hasDue
                      ? 'fee_due_chip'.tr(namedArgs: {'amount': Fmt.pkr(due)})
                      : 'fee_clear'.tr(),
                  style: TextStyle(
                    fontSize: 12,
                    color: hasDue ? AppColors.error : AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
      ),
    );
  }
}
