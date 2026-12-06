import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/fee_model.dart';
import '../../models/school_model.dart';
import '../../models/school_stats_model.dart';
import '../../models/stats_monthly_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/dashboard_service.dart';
import '../../services/pdf/report_pdf_service.dart';
import '../../services/report_service.dart';
import '../../utils/format_utils.dart';
import '../../utils/pdf_share.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/common/stat_card.dart';

enum ReportKind { monthlyFee, attendance, student, income }

List<String> _monthsBetween(DateTime from, DateTime to) {
  final out = <String>[];
  var cur = DateTime(from.year, from.month, 1);
  final end = DateTime(to.year, to.month, 1);
  while (!cur.isAfter(end)) {
    out.add('${cur.year}-${cur.month.toString().padLeft(2, '0')}');
    cur = DateTime(cur.year, cur.month + 1, 1);
  }
  return out;
}

class ReportsScreen extends StatefulWidget {
  final int initialTabIndex;

  const ReportsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _dashboardService = DashboardService();
  final _pdfService = ReportPdfService();

  late int _selectedTabIndex;
  String _range = 'Last 12 months';
  DateTimeRange? _customRange;

  // Session In-memory Caches
  final Map<String, List<StatsMonthlyModel>> _statsCache = {};
  final Map<String, List<StudentSummaryModel>> _summariesCache = {};
  final Map<String, List<ClassModel>> _classesCache = {};
  final Map<String, List<FeeModel>> _unpaidCache = {};
  final Map<String, SchoolStatsModel> _currentStatsCache = {};
  final Map<String, DateTime> _lastUpdatedCache = {};

  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex;
    _loadReportData();
  }

  ({DateTime from, DateTime to}) _getRangeDates() {
    final now = DateTime.now();
    if (_range == 'Last 3 months') {
      return (from: DateTime(now.year, now.month - 2, 1), to: now);
    } else if (_range == 'Last 6 months') {
      return (from: DateTime(now.year, now.month - 5, 1), to: now);
    } else if (_range == 'Custom' && _customRange != null) {
      return (from: _customRange!.start, to: _customRange!.end);
    }
    // Default: Last 12 months
    return (from: DateTime(now.year, now.month - 11, 1), to: now);
  }

  String _cacheKey() {
    final range = _getRangeDates();
    return '${_range}_${range.from.millisecondsSinceEpoch}_${range.to.millisecondsSinceEpoch}';
  }

  Future<void> _loadReportData({bool forceRefresh = false}) async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null || schoolId.isEmpty) return;

    final key = _cacheKey();
    if (!forceRefresh && _statsCache.containsKey(key)) {
      setState(() {});
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final range = _getRangeDates();
      final monthsList = _monthsBetween(range.from, range.to);

      // Fetch 12 months stats (or needed range)
      final all12 = await _dashboardService.getLast12MonthsStats(schoolId);
      final monthMap = {for (final m in all12) m.monthKey: m};

      final filteredMonths = monthsList.map((mKey) {
        return monthMap[mKey] ?? StatsMonthlyModel(monthKey: mKey);
      }).toList();

      final summaries = await _dashboardService.getStudentSummaries(schoolId);
      final classes = await _dashboardService.getClasses(schoolId);
      final unpaid = await _dashboardService.getUnpaidFees(schoolId);

      _statsCache[key] = filteredMonths;
      _summariesCache[key] = summaries;
      _classesCache[key] = classes;
      _unpaidCache[key] = unpaid;
      _lastUpdatedCache[key] = DateTime.now();

      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load report data';
          _loading = false;
        });
      }
    }
  }

  void _onRangeSelected(String label) {
    if (_range == label && label != 'Custom') return;
    setState(() {
      _range = label;
      _customRange = null;
    });
    _loadReportData();
  }

  Future<void> _exportPdf({bool directPrint = false}) async {
    final auth = context.read<AuthProvider>();
    final school = auth.school;
    if (school == null) return;

    final key = _cacheKey();
    final months = _statsCache[key] ?? [];
    final summaries = _summariesCache[key] ?? [];
    final classes = _classesCache[key] ?? [];
    final unpaid = _unpaidCache[key] ?? [];

    Uint8List bytes;
    String fileName;

    switch (ReportKind.values[_selectedTabIndex]) {
      case ReportKind.monthlyFee:
        bytes = await _pdfService.generateMonthlyFeeReportPDF(
          school: school,
          months: months,
          classes: classes,
        );
        fileName = 'monthly_fee_report_${DateTime.now().millisecondsSinceEpoch}.pdf';
        break;
      case ReportKind.attendance:
        final avg = ReportService.classAttendanceAverage(summaries: summaries, classes: classes);
        final below = ReportService.belowThreshold(threshold: 75, summaries: summaries, classes: classes);
        bytes = await _pdfService.generateAttendanceReportPDF(
          school: school,
          classes: classes,
          classAverages: avg,
          belowThreshold: below,
        );
        fileName = 'attendance_report_${DateTime.now().millisecondsSinceEpoch}.pdf';
        break;
      case ReportKind.student:
        final counts = ReportService.classStudentCounts(summaries: summaries);
        bytes = await _pdfService.generateStudentReportPDF(
          school: school,
          totalStudents: summaries.length,
          activeStudents: summaries.where((s) => s.isActive).length,
          months: months,
          classCounts: counts,
          classes: classes,
        );
        fileName = 'student_report_${DateTime.now().millisecondsSinceEpoch}.pdf';
        break;
      case ReportKind.income:
        final methods = ReportService.paymentMethodBreakdown(months);
        final aging = ReportService.agingBuckets(unpaid);
        bytes = await _pdfService.generateIncomeSummaryReportPDF(
          school: school,
          months: months,
          methodBreakdown: methods,
          agingBuckets: aging,
        );
        fileName = 'income_summary_${DateTime.now().millisecondsSinceEpoch}.pdf';
        break;
    }

    if (directPrint) {
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: fileName);
    } else {
      await PdfShare.share(bytes, fileName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.schoolId == null || auth.schoolId!.isEmpty) {
      return Scaffold(
        body: Center(child: AppErrorWidget(message: 'School not found')),
      );
    }

    final key = _cacheKey();
    final months = _statsCache[key] ?? [];
    final summaries = _summariesCache[key] ?? [];
    final classes = _classesCache[key] ?? [];
    final unpaid = _unpaidCache[key] ?? [];
    final lastUpdated = _lastUpdatedCache[key];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('reports_title'.tr()),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print Report',
            onPressed: _loading ? null : () => _exportPdf(directPrint: true),
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Export PDF',
            onPressed: _loading ? null : () => _exportPdf(directPrint: false),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loading ? null : () => _loadReportData(forceRefresh: true),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildRangeSelector(),
          _buildTabChips(),
          Expanded(
            child: _loading
                ? const Center(child: LoadingIndicator())
                : _error != null
                    ? Center(
                        child: AppErrorWidget(
                          message: _error!,
                          onRetry: () => _loadReportData(forceRefresh: true),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadReportData(forceRefresh: true),
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildActiveReportView(
                                months: months,
                                summaries: summaries,
                                classes: classes,
                                unpaid: unpaid,
                                lastUpdated: lastUpdated,
                              ),
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildRangeSelector() {
    final ranges = ['Last 3 months', 'Last 6 months', 'Last 12 months'];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.date_range, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'report_date_range'.tr(),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in ranges)
                  ChoiceChip(
                    label: Text(r),
                    selected: _range == r,
                    onSelected: (_) => _onRangeSelected(r),
                  ),
                ChoiceChip(
                  label: Text(_range == 'Custom' && _customRange != null
                      ? '${DateFormat('MMM yyyy').format(_customRange!.start)} - ${DateFormat('MMM yyyy').format(_customRange!.end)}'
                      : 'Custom'),
                  selected: _range == 'Custom',
                  onSelected: (_) async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      initialDateRange: _customRange ??
                          DateTimeRange(
                            start: DateTime(DateTime.now().year, DateTime.now().month - 5, 1),
                            end: DateTime.now(),
                          ),
                    );
                    if (picked != null) {
                      setState(() {
                        _range = 'Custom';
                        _customRange = picked;
                      });
                      _loadReportData();
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabChips() {
    final tabs = [
      'monthly_fee_report'.tr(),
      'attendance_report'.tr(),
      'student_report'.tr(),
      'income_summary'.tr(),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < tabs.length; i++)
            ChoiceChip(
              label: Text(tabs[i]),
              selected: _selectedTabIndex == i,
              onSelected: (_) => setState(() => _selectedTabIndex = i),
            ),
        ],
      ),
    );
  }

  Widget _buildActiveReportView({
    required List<StatsMonthlyModel> months,
    required List<StudentSummaryModel> summaries,
    required List<ClassModel> classes,
    required List<FeeModel> unpaid,
    required DateTime? lastUpdated,
  }) {
    switch (ReportKind.values[_selectedTabIndex]) {
      case ReportKind.monthlyFee:
        return _MonthlyFeeView(
          months: months,
          classes: classes,
          lastUpdated: lastUpdated,
        );
      case ReportKind.attendance:
        return _AttendanceView(
          months: months,
          summaries: summaries,
          classes: classes,
          lastUpdated: lastUpdated,
        );
      case ReportKind.student:
        return _StudentView(
          months: months,
          summaries: summaries,
          classes: classes,
          lastUpdated: lastUpdated,
        );
      case ReportKind.income:
        return _IncomeView(
          months: months,
          unpaid: unpaid,
          lastUpdated: lastUpdated,
        );
    }
  }
}

// ============================================================================
// 1. MONTHLY FEE REPORT VIEW
// ============================================================================

class _MonthlyFeeView extends StatelessWidget {
  final List<StatsMonthlyModel> months;
  final List<ClassModel> classes;
  final DateTime? lastUpdated;

  const _MonthlyFeeView({
    required this.months,
    required this.classes,
    required this.lastUpdated,
  });

  @override
  Widget build(BuildContext context) {
    final totalExpected = months.fold<double>(0, (a, b) => a + b.expected);
    final totalCollected = months.fold<double>(0, (a, b) => a + b.collected);
    final overallRate = totalExpected > 0 ? (totalCollected / totalExpected) * 100 : 0.0;

    final classMap = {for (final c in classes) c.id: c.name};

    // Class totals aggregation from byClass
    final classExpected = <String, double>{};
    final classCollected = <String, double>{};
    for (final m in months) {
      for (final entry in m.byClass.entries) {
        final cid = entry.key;
        classExpected[cid] = (classExpected[cid] ?? 0) + (entry.value['expected'] ?? 0);
        classCollected[cid] = (classCollected[cid] ?? 0) + (entry.value['collected'] ?? 0);
      }
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.payments_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'monthly_fee_report'.tr(),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Top KPI metrics
            Row(
              children: [
                Expanded(
                  child: StatCard(
                    label: 'Expected Total',
                    value: Fmt.pkr(totalExpected),
                    icon: Icons.account_balance_wallet,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatCard(
                    label: 'Collected Total',
                    value: Fmt.pkr(totalCollected),
                    icon: Icons.check_circle,
                    color: AppColors.success,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Overall Collection Rate: ${overallRate.toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 20),

            // Bar Chart (Expected vs Collected)
            Text(
              'Expected vs Collected Trend',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildChartLegend(),
            const SizedBox(height: 12),
            SizedBox(
              height: 250,
              child: months.isEmpty
                  ? const Center(child: Text('No data for this period'))
                  : BarChart(
                      BarChartData(
                        groupsSpace: months.length > 6 ? 12 : 24,
                        alignment: BarChartAlignment.spaceAround,
                        barGroups: [
                          for (var i = 0; i < months.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: months[i].expected,
                                  color: AppColors.primary.withValues(alpha: 0.5),
                                  width: months.length > 6 ? 8 : 14,
                                  borderRadius: const BorderRadius.all(Radius.circular(3)),
                                ),
                                BarChartRodData(
                                  toY: months[i].collected,
                                  color: AppColors.success,
                                  width: months.length > 6 ? 8 : 14,
                                  borderRadius: const BorderRadius.all(Radius.circular(3)),
                                ),
                              ],
                            ),
                        ],
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 32,
                              getTitlesWidget: (val, _) {
                                final idx = val.toInt();
                                if (idx < 0 || idx >= months.length) return const SizedBox.shrink();
                                final parts = months[idx].monthKey.split('-');
                                final label = parts.length == 2 ? '${parts[1]}/${parts[0].substring(2)}' : '';
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(label, style: const TextStyle(fontSize: 10)),
                                );
                              },
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 64,
                              getTitlesWidget: (v, _) => Text(
                                Fmt.pkrCompact(v),
                                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                              ),
                            ),
                          ),
                        ),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => FlLine(color: AppColors.divider, strokeWidth: 0.6),
                        ),
                        borderData: FlBorderData(show: false),
                        barTouchData: BarTouchData(
                          enabled: true,
                          touchTooltipData: BarTouchTooltipData(
                            getTooltipItem: (group, groupIndex, rod, rodIndex) {
                              final m = months[group.x.toInt()];
                              final isExp = rodIndex == 0;
                              return BarTooltipItem(
                                '${m.monthKey}\n${isExp ? 'Expected: ' : 'Collected: '}PKR ${Fmt.pkr(rod.toY)}',
                                const TextStyle(color: Colors.white, fontSize: 11),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 24),

            // Class-wise Table
            Text(
              'Class-wise Fee Collection',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildClassFeeTable(classExpected, classCollected, classMap),
            const SizedBox(height: 16),
            _buildFooter(lastUpdated),
          ],
        ),
      ),
    );
  }

  Widget _buildChartLegend() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(width: 12, height: 12, color: AppColors.primary.withValues(alpha: 0.5)),
        const SizedBox(width: 6),
        const Text('Expected', style: TextStyle(fontSize: 12)),
        const SizedBox(width: 18),
        Container(width: 12, height: 12, color: AppColors.success),
        const SizedBox(width: 6),
        const Text('Collected', style: TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _buildClassFeeTable(
    Map<String, double> classExpected,
    Map<String, double> classCollected,
    Map<String, String> classMap,
  ) {
    if (classExpected.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('No class-wise records found for this period', style: TextStyle(color: AppColors.textSecondary)),
      );
    }

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(2),
        2: FlexColumnWidth(2),
        3: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Class', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Expected', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Collected', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Rate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final entry in classExpected.entries)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(classMap[entry.key] ?? entry.key, style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text(Fmt.pkr(entry.value), style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text(Fmt.pkr(classCollected[entry.key] ?? 0), style: const TextStyle(fontSize: 12))),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  entry.value > 0
                      ? '${((classCollected[entry.key] ?? 0) / entry.value * 100).toStringAsFixed(0)}%'
                      : '0%',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ============================================================================
// 2. ATTENDANCE REPORT VIEW
// ============================================================================

class _AttendanceView extends StatefulWidget {
  final List<StatsMonthlyModel> months;
  final List<StudentSummaryModel> summaries;
  final List<ClassModel> classes;
  final DateTime? lastUpdated;

  const _AttendanceView({
    required this.months,
    required this.summaries,
    required this.classes,
    required this.lastUpdated,
  });

  @override
  State<_AttendanceView> createState() => _AttendanceViewState();
}

class _AttendanceViewState extends State<_AttendanceView> {
  final _service = DashboardService();
  String? _selectedClassId;
  String? _selectedMonthKey;
  Map<String, int> _dailyAttendance = {};
  bool _loadingDaily = false;

  @override
  void initState() {
    super.initState();
    if (widget.months.isNotEmpty) {
      _selectedMonthKey = widget.months.last.monthKey;
    }
  }

  Future<void> _fetchDailyAttendance(String classId) async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    final mKey = _selectedMonthKey ?? widget.months.lastOrNull?.monthKey;
    if (mKey == null) return;

    setState(() {
      _loadingDaily = true;
      _selectedClassId = classId;
    });

    try {
      final counts = await _service.getClassMonthlyAttendance(schoolId, classId, mKey);
      if (mounted) {
        setState(() {
          _dailyAttendance = counts;
          _loadingDaily = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDaily = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final averages = ReportService.classAttendanceAverage(
      summaries: widget.summaries,
      classes: widget.classes,
    );
    final belowThreshold = ReportService.belowThreshold(
      threshold: 75,
      summaries: widget.summaries,
      classes: widget.classes,
    );
    final classMap = {for (final c in widget.classes) c.id: c.name};

    final overallAverage = averages.isNotEmpty
        ? averages.values.fold<double>(0, (a, b) => a + b) / averages.length
        : 0.0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.how_to_reg_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'attendance_report'.tr(),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Top KPI metrics
            Row(
              children: [
                Expanded(
                  child: StatCard(
                    label: 'Overall Average',
                    value: '${overallAverage.toStringAsFixed(1)}%',
                    icon: Icons.insights,
                    color: overallAverage >= 75 ? AppColors.success : AppColors.warning,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatCard(
                    label: 'Below 75% Warning',
                    value: '${belowThreshold.length} Students',
                    icon: Icons.warning_amber_rounded,
                    color: belowThreshold.isEmpty ? AppColors.success : AppColors.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Class Average List
            Text(
              'Per-Class Average Attendance',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildClassAverageTable(averages),
            const SizedBox(height: 24),

            // Daily Line Chart section
            Text(
              'Daily Attendance Trend (Selected Class)',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Select a class to view its day-by-day attendance for ${_selectedMonthKey ?? ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: widget.classes.map((c) {
                final isSelected = _selectedClassId == c.id;
                return ChoiceChip(
                  label: Text(c.name),
                  selected: isSelected,
                  onSelected: (_) => _fetchDailyAttendance(c.id),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            if (_loadingDaily)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: LoadingIndicator()))
            else if (_selectedClassId != null && _dailyAttendance.isNotEmpty)
              _buildDailyLineChart()
            else if (_selectedClassId != null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: Text('No attendance sheets found for this class in selected month')),
              ),
            const SizedBox(height: 24),

            // Below 75% Warning List
            if (belowThreshold.isNotEmpty) ...[
              Text(
                'Low Attendance Warning (< 75%)',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.warning),
              ),
              const SizedBox(height: 8),
              _buildWarningsTable(belowThreshold, classMap),
            ],
            const SizedBox(height: 16),
            _buildFooter(widget.lastUpdated),
          ],
        ),
      ),
    );
  }

  Widget _buildClassAverageTable(Map<String, double> averages) {
    if (widget.classes.isEmpty) {
      return const Text('No classes found', style: TextStyle(color: AppColors.textSecondary));
    }
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(1.5),
        2: FlexColumnWidth(1.5),
        3: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Class', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Students', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Working Days', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Attendance %', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final c in widget.classes)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(c.name, style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${c.studentCount}', style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${c.workingDays}', style: const TextStyle(fontSize: 12))),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${(averages[c.id] ?? 0).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: (averages[c.id] ?? 0) < 75 ? AppColors.warning : AppColors.success,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildDailyLineChart() {
    final sortedEntries = _dailyAttendance.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final spots = <FlSpot>[];
    for (var i = 0; i < sortedEntries.length; i++) {
      spots.add(FlSpot(i.toDouble(), sortedEntries[i].value.toDouble()));
    }

    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              color: AppColors.primary,
              barWidth: 2.5,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(show: true, color: AppColors.primary.withValues(alpha: 0.1)),
            ),
          ],
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                getTitlesWidget: (val, _) {
                  final idx = val.toInt();
                  if (idx < 0 || idx >= sortedEntries.length) return const SizedBox.shrink();
                  final day = sortedEntries[idx].key.split('-').lastOrNull ?? '';
                  return Text(day, style: const TextStyle(fontSize: 10));
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 36,
                getTitlesWidget: (v, _) => Text('${v.toInt()}', style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: AppColors.divider, strokeWidth: 0.6),
          ),
          borderData: FlBorderData(show: false),
        ),
      ),
    );
  }

  Widget _buildWarningsTable(
    List<MapEntry<String, StudentSummaryModel>> belowThreshold,
    Map<String, String> classMap,
  ) {
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.2),
        1: FlexColumnWidth(2.5),
        2: FlexColumnWidth(1.5),
        3: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.15)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Roll #', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Student', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Class', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Attendance', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final entry in belowThreshold)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(entry.value.rollNumber, style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text(entry.value.studentName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              Padding(padding: const EdgeInsets.all(8), child: Text(classMap[entry.key] ?? entry.key, style: const TextStyle(fontSize: 12))),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${entry.value.attendancePercent(widget.classes.firstWhere((c) => c.id == entry.key, orElse: () => ClassModel(id: '', name: '')).workingDays).toStringAsFixed(1)}%',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.warning),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ============================================================================
// 3. STUDENT REPORT VIEW
// ============================================================================

class _StudentView extends StatelessWidget {
  final List<StatsMonthlyModel> months;
  final List<StudentSummaryModel> summaries;
  final List<ClassModel> classes;
  final DateTime? lastUpdated;

  const _StudentView({
    required this.months,
    required this.summaries,
    required this.classes,
    required this.lastUpdated,
  });

  @override
  Widget build(BuildContext context) {
    final activeCount = summaries.where((s) => s.isActive).length;
    final totalCount = summaries.length;
    final classCounts = ReportService.classStudentCounts(summaries: summaries);
    final classMap = {for (final c in classes) c.id: c.name};

    final totalJoined = months.fold<int>(0, (a, m) => a + m.newStudents);
    final totalLeft = months.fold<int>(0, (a, m) => a + m.leftStudents);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.people_alt_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'student_report'.tr(),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Top KPI metrics
            Row(
              children: [
                Expanded(
                  child: StatCard(
                    label: 'Total Students',
                    value: '$totalCount',
                    icon: Icons.groups,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatCard(
                    label: 'Active Students',
                    value: '$activeCount',
                    icon: Icons.check_circle,
                    color: AppColors.success,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Monthly joined / left table
            Text(
              'Monthly Student Movement (Joined & Left)',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildMovementTable(totalJoined, totalLeft),
            const SizedBox(height: 24),

            // Class-wise student distribution
            Text(
              'Class Distribution',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildClassDistributionTable(classCounts, classMap, activeCount),
            const SizedBox(height: 16),
            _buildFooter(lastUpdated),
          ],
        ),
      ),
    );
  }

  Widget _buildMovementTable(int totalJoined, int totalLeft) {
    if (months.isEmpty) {
      return const Text('No monthly stats available', style: TextStyle(color: AppColors.textSecondary));
    }
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(1.5),
        2: FlexColumnWidth(1.5),
        3: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Month', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Joined (New)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Left', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Net Change', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final m in months)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(Fmt.monthLabel(m.monthKey), style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${m.newStudents}', style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${m.leftStudents}', style: const TextStyle(fontSize: 12))),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  m.newStudents - m.leftStudents >= 0 ? '+${m.newStudents - m.leftStudents}' : '${m.newStudents - m.leftStudents}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: m.newStudents - m.leftStudents >= 0 ? AppColors.success : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
        // Total row
        TableRow(
          decoration: BoxDecoration(color: AppColors.surface, border: const Border(top: BorderSide(color: AppColors.divider, width: 1.5))),
          children: [
            const Padding(padding: EdgeInsets.all(8), child: Text('Total', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: const EdgeInsets.all(8), child: Text('$totalJoined', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: const EdgeInsets.all(8), child: Text('$totalLeft', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                totalJoined - totalLeft >= 0 ? '+$totalJoined' : '${totalJoined - totalLeft}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildClassDistributionTable(
    Map<String, int> classCounts,
    Map<String, String> classMap,
    int activeCount,
  ) {
    if (classCounts.isEmpty) {
      return const Text('No students found in any class', style: TextStyle(color: AppColors.textSecondary));
    }
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.5),
        1: FlexColumnWidth(1.5),
        2: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Class', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Active Students', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Share %', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final entry in classCounts.entries)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(classMap[entry.key] ?? entry.key, style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${entry.value}', style: const TextStyle(fontSize: 12))),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  activeCount > 0 ? '${(entry.value / activeCount * 100).toStringAsFixed(1)}%' : '0%',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ============================================================================
// 4. INCOME SUMMARY VIEW
// ============================================================================

class _IncomeView extends StatelessWidget {
  final List<StatsMonthlyModel> months;
  final List<FeeModel> unpaid;
  final DateTime? lastUpdated;

  const _IncomeView({
    required this.months,
    required this.unpaid,
    required this.lastUpdated,
  });

  @override
  Widget build(BuildContext context) {
    final totalCollected = months.fold<double>(0, (a, m) => a + m.collected);
    final totalSalaries = months.fold<double>(0, (a, m) => a + m.salariesPaid);
    final netIncome = totalCollected - totalSalaries;

    final methodBreakdown = ReportService.paymentMethodBreakdown(months);
    final aging = ReportService.agingBuckets(unpaid);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'income_summary'.tr(),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Top KPI metrics
            Row(
              children: [
                Expanded(
                  child: StatCard(
                    label: 'Fee Revenue',
                    value: Fmt.pkr(totalCollected),
                    icon: Icons.payments,
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatCard(
                    label: 'Salaries Paid',
                    value: Fmt.pkr(totalSalaries),
                    icon: Icons.badge,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Net Operating Income: PKR ${Fmt.pkr(netIncome)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: netIncome >= 0 ? AppColors.success : AppColors.error,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Monthly Trend Chart (Collected vs Salaries Paid)
            Text(
              'Monthly Revenue vs Salary Expense',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildIncomeLegend(),
            const SizedBox(height: 12),
            SizedBox(
              height: 240,
              child: months.isEmpty
                  ? const Center(child: Text('No data for this period'))
                  : BarChart(
                      BarChartData(
                        groupsSpace: months.length > 6 ? 12 : 24,
                        alignment: BarChartAlignment.spaceAround,
                        barGroups: [
                          for (var i = 0; i < months.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: months[i].collected,
                                  color: AppColors.success,
                                  width: months.length > 6 ? 8 : 14,
                                  borderRadius: const BorderRadius.all(Radius.circular(3)),
                                ),
                                BarChartRodData(
                                  toY: months[i].salariesPaid,
                                  color: AppColors.warning,
                                  width: months.length > 6 ? 8 : 14,
                                  borderRadius: const BorderRadius.all(Radius.circular(3)),
                                ),
                              ],
                            ),
                        ],
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 32,
                              getTitlesWidget: (val, _) {
                                final idx = val.toInt();
                                if (idx < 0 || idx >= months.length) return const SizedBox.shrink();
                                final parts = months[idx].monthKey.split('-');
                                final label = parts.length == 2 ? '${parts[1]}/${parts[0].substring(2)}' : '';
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(label, style: const TextStyle(fontSize: 10)),
                                );
                              },
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 64,
                              getTitlesWidget: (v, _) => Text(
                                Fmt.pkrCompact(v),
                                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                              ),
                            ),
                          ),
                        ),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => FlLine(color: AppColors.divider, strokeWidth: 0.6),
                        ),
                        borderData: FlBorderData(show: false),
                      ),
                    ),
            ),
            const SizedBox(height: 24),

            // Payment Methods Breakdown (Pie Chart)
            Text(
              'Payment Methods Breakdown',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (methodBreakdown.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No payment method data recorded', style: TextStyle(color: AppColors.textSecondary)),
              )
            else
              Row(
                children: [
                  SizedBox(
                    height: 180,
                    width: 180,
                    child: PieChart(
                      PieChartData(
                        sections: _buildPieSections(methodBreakdown),
                        centerSpaceRadius: 36,
                        sectionsSpace: 2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: methodBreakdown.entries.map((e) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: _methodColor(e.key),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(_methodLabel(e.key), style: const TextStyle(fontSize: 12)),
                              ),
                              Text('${e.value.toStringAsFixed(1)}%', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 24),

            // Outstanding Fees Aging
            Text(
              'Outstanding Fees Aging',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _buildAgingTable(aging),
            const SizedBox(height: 16),
            _buildFooter(lastUpdated),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomeLegend() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(width: 12, height: 12, color: AppColors.success),
        const SizedBox(width: 6),
        const Text('Fee Revenue', style: TextStyle(fontSize: 12)),
        const SizedBox(width: 18),
        Container(width: 12, height: 12, color: AppColors.warning),
        const SizedBox(width: 6),
        const Text('Salaries Paid', style: TextStyle(fontSize: 12)),
      ],
    );
  }

  Color _methodColor(String key) {
    switch (key.toLowerCase()) {
      case 'cash':
        return AppColors.success;
      case 'jazzcash':
        return AppColors.error;
      case 'easypaisa':
        return AppColors.primary;
      case 'bank':
        return AppColors.info;
      default:
        return AppColors.textSecondary;
    }
  }

  String _methodLabel(String key) {
    switch (key.toLowerCase()) {
      case 'cash':
        return 'Cash';
      case 'jazzcash':
        return 'JazzCash';
      case 'easypaisa':
        return 'Easypaisa';
      case 'bank':
        return 'Bank Transfer';
      default:
        return key;
    }
  }

  List<PieChartSectionData> _buildPieSections(Map<String, double> methodBreakdown) {
    return methodBreakdown.entries.map((e) {
      return PieChartSectionData(
        value: e.value,
        title: '${e.value.toStringAsFixed(0)}%',
        radius: 42,
        titleStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
        color: _methodColor(e.key),
      );
    }).toList();
  }

  Widget _buildAgingTable(Map<String, ({double pkr, int count})> aging) {
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(2),
        2: FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1)),
          children: const [
            Padding(padding: EdgeInsets.all(8), child: Text('Aging Bucket', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Outstanding Amount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            Padding(padding: EdgeInsets.all(8), child: Text('Invoices', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
        ),
        for (final entry in aging.entries)
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5))),
            children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(entry.key, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              Padding(padding: const EdgeInsets.all(8), child: Text('PKR ${Fmt.pkr(entry.value.pkr)}', style: const TextStyle(fontSize: 12))),
              Padding(padding: const EdgeInsets.all(8), child: Text('${entry.value.count}', style: const TextStyle(fontSize: 12))),
            ],
          ),
      ],
    );
  }
}

Widget _buildFooter(DateTime? lastUpdated) {
  final str = lastUpdated != null
      ? DateFormat('MMM d, yyyy h:mm a').format(lastUpdated)
      : 'Just now';
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text('last_updated'.tr(), style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      Text(str, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
    ],
  );
}
