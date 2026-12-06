import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/class_model.dart';
import '../../models/student_list_item.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/student_service.dart';
import '../../utils/phone_utils.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/students/student_card.dart';

/// Student list. Reads the small student_summaries documents (NOT the full
/// students collection): one class at a time, or "All classes" 50 per page.
class StudentListScreen extends StatefulWidget {
  const StudentListScreen({super.key});

  @override
  State<StudentListScreen> createState() => _StudentListScreenState();
}

class _StudentListScreenState extends State<StudentListScreen> {
  static const String _all = '__all__';

  final _students = StudentService();
  final _classes = ClassService();
  final _searchCtrl = TextEditingController();

  Timer? _debounce;
  Stream<List<ClassModel>>? _classStream;

  /// null = not chosen yet (a default is picked); _all = all classes.
  String? _selected;
  Stream<List<StudentListItem>>? _classItemsStream;
  String? _classItemsStreamFor;

  // Search state
  String _query = '';
  List<StudentListItem>? _results;
  bool _searching = false;
  String? _searchError;

  // "All classes" paging
  final List<StudentListItem> _allItems = [];
  DocumentSnapshot<Map<String, dynamic>>? _last;
  bool _hasMore = false;
  bool _loadingAll = false;
  bool _allLoadedOnce = false;
  String? _allError;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Selection
  // ------------------------------------------------------------------
  String _resolveSelected(List<ClassModel> classes, AuthProvider auth) {
    final chosen = _selected;
    if (chosen != null) {
      if (chosen == _all || classes.any((c) => c.id == chosen)) return chosen;
    }
    if (classes.isEmpty) return _all;
    if (auth.isTeacher) {
      for (final c in classes) {
        if (auth.assignedClassIds.contains(c.id)) return c.id;
      }
    }
    return classes.first.id;
  }

  Stream<List<StudentListItem>> _itemsFor(String schoolId, String classId) {
    if (_classItemsStreamFor != classId || _classItemsStream == null) {
      _classItemsStreamFor = classId;
      _classItemsStream = _students
          .watchClassSummaries(schoolId, classId)
          .map((list) => list.map(StudentListItem.fromSummary).toList());
    }
    return _classItemsStream!;
  }

  // ------------------------------------------------------------------
  // "All classes" paging
  // ------------------------------------------------------------------
  Future<void> _loadAll(String schoolId, {bool reset = false}) async {
    if (_loadingAll) return;
    setState(() {
      _loadingAll = true;
      _allError = null;
      if (reset) {
        _allItems.clear();
        _last = null;
        _hasMore = false;
      }
    });
    try {
      final page =
          await _students.getAllSummariesPage(schoolId, after: reset ? null : _last);
      if (!mounted) return;
      setState(() {
        _allItems.addAll(page.items.map(StudentListItem.fromSummary));
        _last = page.last;
        _hasMore = page.hasMore;
        _allLoadedOnce = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _allError = AuthService.mapError(e).message;
          _allLoadedOnce = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingAll = false);
    }
  }

  // ------------------------------------------------------------------
  // Search
  // ------------------------------------------------------------------
  void _onQueryChanged(String value, String schoolId, String? classId) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _query = '';
        _results = null;
        _searchError = null;
      });
      return;
    }
    setState(() => _query = q);
    _debounce = Timer(const Duration(milliseconds: 450), () => _runSearch(q, schoolId, classId));
  }

  Future<void> _runSearch(String q, String schoolId, String? classId) async {
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      List<StudentListItem> items;
      final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length >= 10 && PhoneUtils.normalizeMobile(q) != null) {
        final found = await _students.getStudentsForPhone(schoolId, q);
        items = found.map(StudentListItem.fromStudent).toList();
      } else {
        final found = await _students.searchSummaries(
          schoolId,
          q,
          classId: (classId == null || classId == _all) ? null : classId,
        );
        items = found.map(StudentListItem.fromSummary).toList();
      }
      if (!mounted || q != _query) return;
      setState(() => _results = items);
    } catch (e) {
      if (mounted) setState(() => _searchError = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  // ------------------------------------------------------------------
  // UI pieces
  // ------------------------------------------------------------------
  Widget _list(List<StudentListItem> items, Map<String, String> classNames,
      {Widget? footer}) {
    if (items.isEmpty) {
      return ListView(children: [
        const SizedBox(height: 60),
        EmptyState(
          icon: Icons.groups_outlined,
          title: 'no_students'.tr(),
          subtitle: _query.isEmpty ? 'no_students_hint'.tr() : null,
        ),
      ]);
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          itemCount: items.length + (footer != null ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, i) {
            if (i == items.length) return footer!;
            final item = items[i];
            return StudentCard(
              item: item,
              className: classNames[item.classId] ?? '',
              onTap: () => context.push('/students/${item.id}'),
            );
          },
        ),
      ),
    );
  }

  Widget _classChips(List<ClassModel> classes, String selected, String schoolId) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final c in classes)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(c.name),
                selected: selected == c.id,
                onSelected: (_) => setState(() => _selected = c.id),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              label: Text('all_classes'.tr()),
              selected: selected == _all,
              onSelected: (_) {
                setState(() => _selected = _all);
                if (!_allLoadedOnce) _loadAll(schoolId, reset: true);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(String schoolId, String selected, Map<String, String> classNames) {
    // 1. Search results
    if (_query.isNotEmpty) {
      if (_searching && _results == null) return LoadingIndicator(message: 'loading'.tr());
      if (_searchError != null) {
        return AppErrorWidget(
          message: _searchError!,
          onRetry: () => _runSearch(_query, schoolId, selected),
        );
      }
      return _list(_results ?? const [], classNames);
    }

    // 2. All classes (50 per page)
    if (selected == _all) {
      if (!_allLoadedOnce && !_loadingAll) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_allLoadedOnce && !_loadingAll) _loadAll(schoolId, reset: true);
        });
      }
      if (_allError != null && _allItems.isEmpty) {
        return AppErrorWidget(
          message: _allError!,
          onRetry: () => _loadAll(schoolId, reset: true),
        );
      }
      if (!_allLoadedOnce || (_loadingAll && _allItems.isEmpty)) {
        return LoadingIndicator(message: 'loading'.tr());
      }
      return RefreshIndicator(
        onRefresh: () => _loadAll(schoolId, reset: true),
        child: _list(
          _allItems,
          classNames,
          footer: _hasMore
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: _loadingAll
                        ? const CircularProgressIndicator()
                        : OutlinedButton(
                            onPressed: () => _loadAll(schoolId),
                            child: Text('load_more'.tr()),
                          ),
                  ),
                )
              : null,
        ),
      );
    }

    // 3. One class (live)
    return StreamBuilder<List<StudentListItem>>(
      stream: _itemsFor(schoolId, selected),
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(
            message: AuthService.mapError(snap.error!).message,
            onRetry: () => setState(() {
              _classItemsStream = null;
              _classItemsStreamFor = null;
            }),
          );
        }
        if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
        return RefreshIndicator(
          // Live stream: refreshing simply re-subscribes.
          onRefresh: () async => setState(() {
            _classItemsStream = null;
            _classItemsStreamFor = null;
          }),
          child: _list(snap.data!, classNames),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return LoadingIndicator(message: 'loading'.tr());
    _classStream ??= _classes.watchClasses(schoolId);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: auth.isOwner
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/students/add'),
              icon: const Icon(Icons.person_add),
              label: Text('student_add'.tr()),
            )
          : null,
      body: StreamBuilder<List<ClassModel>>(
        stream: _classStream,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
          }
          if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());

          final classes = snap.data!;
          final classNames = {for (final c in classes) c.id: c.name};
          final selected = _resolveSelected(classes, auth);

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => _onQueryChanged(v, schoolId, selected),
                  decoration: InputDecoration(
                    hintText: 'students_search_hint'.tr(),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _searchCtrl.clear();
                              _onQueryChanged('', schoolId, selected);
                            },
                          ),
                  ),
                ),
              ),
              _classChips(classes, selected, schoolId),
              Expanded(child: _body(schoolId, selected, classNames)),
            ],
          );
        },
      ),
    );
  }
}
