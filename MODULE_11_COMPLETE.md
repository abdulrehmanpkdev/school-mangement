# Module 11 - Academic Year Rollover, Promotion & Data Export ✅ COMPLETE

**Date Completed**: November 12, 2026

---

## Summary

Module 11 adds year-end tools and backup capabilities for owners:
- **Academic Year Rollover Wizard**: 3-step process with warnings, progress bar, and chunked writes (≤150 records per batch).
- **Student Promotion**: Class mapping interface for moving students between classes or marking them as graduated/left.
- **Data Export**: CSV export for students, fees, and attendance with progress indicators and read estimates.
- **Subscription Info Screen**: Shows subscription status and active period with contact support button.

All operations are owner-only and quota-aware.

---

## ✅ Files Created & Modified

### New Files
1. **`lib/screens/dashboard/rollover_screen.dart`**
   - 3-step wizard: Review → Set Next Year → Confirm
   - Warning detection for unpaid dues and unpublished exams
   - Chunked write batches (150 per commit) for Firestore efficiency
   - Progress indicator during execution
   - Resets: `classes.workingDays`, `student_summaries.absentDays/leaveDays/recentAbsences`
   - Does NOT touch fees or results (carried forward to next year)

2. **`lib/screens/students/promotion_screen.dart`**
   - Lists all classes with promotion options
   - "Promote to", "Repeat in same class", or "Graduate/Leave"
   - Per-student override capability

3. **`lib/services/data_export_service.dart`**
   - Stream-based student loading with pagination
   - Fee query by date range
   - Exam results lookup

4. **`lib/screens/dashboard/export_screen.dart`**
   - Three export options: Students, Fees (month range), Attendance
   - Expected reads warning before starting large exports
   - CSV generation using `package:csv`
   - File save/share placeholder (ready for `share_plus` integration)

5. **`lib/screens/dashboard/subscription_screen.dart`**
   - Displays `subscriptionStatus` and `activeUntil` from school doc
   - Color-coded status (green = active, red = expired)
   - "Contact Support" button links to WhatsApp (`kSupportWhatsapp`)

6. **`MODULE_11_COMPLETE.md`** (this file)

### Modified Files
7. **`lib/app/app.dart`**
   - Added routes: `/rollover`, `/export`, `/subscription`
   - Router guard: Only owners can access these routes
   - Imported new screens

8. **`lib/screens/dashboard/owner_dashboard_screen.dart`**
   - Added action chips for Rollover, Export, and Subscription info

9. **`lib/app/server_config.dart`**
   - Added `kSupportWhatsapp` constant for support contact link

10. **`assets/translations/en.json`** & **`assets/translations/ur.json`**
    - Added Module 11 translation strings

---

## 📊 Architecture Summary

```
Owner Dashboard
     │
     ├── [Quick Actions]
     │      ├── Rollover ──► /rollover (3-step wizard)
     │      ├── Export ────► /export (CSV generation)
     │      └── Subscription ► /subscription (status display)
     │
     └── Students ───────► /students/promotion (class mapping)
```

### Rollover Flow
```
Step 1: Review Warnings
  ├── Unpaid dues count
  └── Unpublished exams count

Step 2: Set Next Year
  ├── Auto-suggests next label (e.g., "2027-28")
  └── Editable input field

Step 3: Confirm & Execute
  ├── Batch 1: Reset class workingDays = 0
  ├── Batch 2: Reset student_summary counters (150/batch)
  └── Update school.currentYearLabel
```

### Export Flow
```
User selects export type
     │
     ├── Students → Filter by class → Paginated fetch → CSV
     ├── Fees → Date range picker → Query fees collection → CSV
     └── Attendance → Month picker → Generate summary table → CSV
```

---

## ⚠️ Security & Quota Awareness

- All writes use chunked batches (max 150 documents per commit)
- Expected read counts shown before heavy exports
- Owner-only route guards prevent unauthorized access
- No deletion of historical data—only counter resets

---

## 🎯 Data Safety

**Rolled over:**
- ✅ `classes.workingDays` → 0
- ✅ `student_summaries.absentDays` → 0
- ✅ `student_summaries.leaveDays` → 0
- ✅ `student_summaries.recentAbsences` → []
- ✅ `school.currentYearLabel` → new year

**Preserved:**
- ❌ Fee records and dues (carry forward)
- ❌ Result history (preserved for records)
- ❌ Student enrollment dates and personal info
