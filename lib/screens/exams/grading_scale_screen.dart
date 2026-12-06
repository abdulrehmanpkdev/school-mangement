import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/firestore_paths.dart';
import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/grading_service.dart';
import '../../utils/firestore_utils.dart';

class _BandRow {
  final TextEditingController grade;
  final TextEditingController min;
  final TextEditingController remark;
  _BandRow(GradeBand b)
      : grade = TextEditingController(text: b.grade),
        min = TextEditingController(
            text: b.minPercent == b.minPercent.roundToDouble()
                ? b.minPercent.toStringAsFixed(0)
                : b.minPercent.toString()),
        remark = TextEditingController(text: b.remark);

  void dispose() {
    grade.dispose();
    min.dispose();
    remark.dispose();
  }
}

/// Owner only: choose the institution's grading system and edit the custom
/// scale. The built-in Matric and O-Level scales are defaults you can copy
/// into a custom scale and change.
class GradingScaleScreen extends StatefulWidget {
  const GradingScaleScreen({super.key});

  @override
  State<GradingScaleScreen> createState() => _GradingScaleScreenState();
}

class _GradingScaleScreenState extends State<GradingScaleScreen> {
  late String _system;
  final List<_BandRow> _rows = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final school = context.read<AuthProvider>().school;
    _system = school?.gradingSystem ?? GradingService.matric;
    _setRows(GradingService.scaleFor(school));
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _setRows(List<GradeBand> bands) {
    for (final r in _rows) {
      r.dispose();
    }
    _rows
      ..clear()
      ..addAll(GradingService.normalize(bands).map(_BandRow.new));
  }

  void _copyFrom(String system) {
    setState(() {
      _system = GradingService.custom;
      _setRows(GradingService.defaultScale(system));
    });
  }

  List<GradeBand>? _readBands() {
    final bands = <GradeBand>[];
    for (final r in _rows) {
      final min = double.tryParse(r.min.text.trim());
      final grade = r.grade.text.trim();
      if (min == null || min < 0 || min > 100 || grade.isEmpty) return null;
      bands.add(GradeBand(min, grade, r.remark.text.trim()));
    }
    final mins = bands.map((b) => b.minPercent).toSet();
    final grades = bands.map((b) => b.grade.toLowerCase()).toSet();
    if (bands.length < 2 ||
        mins.length != bands.length ||
        grades.length != bands.length ||
        !mins.contains(0)) {
      return null;
    }
    return bands;
  }

  Future<void> _save() async {
    if (_saving) return;
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return;

    List<GradeBand>? bands;
    if (_system == GradingService.custom) {
      bands = _readBands();
      if (bands == null) {
        setState(() => _error = 'grading_invalid'.tr());
        return;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final batch = FirebaseFirestore.instance.batch();
      batch.update(FirestorePaths.school(schoolId), {
        'gradingSystem': _system,
        if (bands != null)
          'customGradeScale':
              GradingService.normalize(bands).map((b) => b.toMap()).toList(),
      });
      await FirestoreUtils.commit(batch);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('grading_saved'.tr())));
      if (context.canPop()) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = AuthService.mapError(e).message;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = _system == GradingService.custom;
    final shown = editable ? null : GradingService.defaultScale(_system);

    return Scaffold(
      appBar: AppBar(title: Text('grading_scale_title'.tr())),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        value: _system,
                        decoration: InputDecoration(
                          labelText: 'grading_system'.tr(),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem(
                              value: GradingService.matric,
                              child: Text('grading_matric'.tr())),
                          DropdownMenuItem(
                              value: GradingService.olevel,
                              child: Text('grading_olevel'.tr())),
                          DropdownMenuItem(
                              value: GradingService.custom,
                              child: Text('grading_custom'.tr())),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _system = v;
                            if (v == GradingService.custom && _rows.length < 2) {
                              _setRows(GradingService.matricDefault());
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      if (!editable) ...[
                        Text('grading_default_note'.tr(),
                            style: const TextStyle(color: AppColors.textSecondary)),
                        const SizedBox(height: 8),
                        for (final b in shown!)
                          ListTile(
                            dense: true,
                            title: Text(b.grade,
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(b.remark),
                            trailing: Text('${b.minPercent.toStringAsFixed(0)}%+'),
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => _copyFrom(_system),
                          icon: const Icon(Icons.copy),
                          label: Text('grading_copy_to_custom'.tr()),
                        ),
                      ] else ...[
                        Text('grading_custom_help'.tr(),
                            style: const TextStyle(color: AppColors.textSecondary)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                                onPressed: () => _copyFrom(GradingService.matric),
                                child: Text('grading_start_matric'.tr())),
                            OutlinedButton(
                                onPressed: () => _copyFrom(GradingService.olevel),
                                child: Text('grading_start_olevel'.tr())),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (var i = 0; i < _rows.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _rows[i].grade,
                                    decoration: InputDecoration(
                                      labelText: 'marks_grade'.tr(),
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _rows[i].min,
                                    keyboardType: TextInputType.number,
                                    decoration: InputDecoration(
                                      labelText: 'grading_min'.tr(),
                                      suffixText: '%',
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _rows[i].remark,
                                    decoration: InputDecoration(
                                      labelText: 'marks_remarks'.tr(),
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: AppColors.error),
                                  onPressed: _rows.length <= 2
                                      ? null
                                      : () => setState(() => _rows.removeAt(i).dispose()),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () => setState(
                                () => _rows.add(_BandRow(const GradeBand(0, '', '')))),
                            icon: const Icon(Icons.add),
                            label: Text('grading_add_band'.tr()),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(_error!,
                            style: const TextStyle(color: AppColors.error),
                            textAlign: TextAlign.center),
                      ],
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : Text('save'.tr()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
