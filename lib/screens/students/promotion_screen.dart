import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/class_service.dart';

class StudentPromotionScreen extends StatefulWidget {
  const StudentPromotionScreen({super.key});

  @override
  State<StudentPromotionScreen> createState() => _StudentPromotionScreenState();
}

class _StudentPromotionScreenState extends State<StudentPromotionScreen> {
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      appBar: AppBar(title: Text('promotion_title'.tr())),
      body: StreamBuilder<List<ClassModel>>(
        stream: ClassService().watchClasses(auth.schoolId!),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final classes = snapshot.data!;
          return ListView.builder(
            itemCount: classes.length,
            itemBuilder: (context, index) {
              final cls = classes[index];
              return ListTile(
                title: Text(cls.name),
                subtitle: Text('promotion_class_hint'.tr()),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  // Navigate to individual class promotion view
                },
              );
            },
          );
        },
      ),
    );
  }
}
