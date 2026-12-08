import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../services/chat_booking_helpers.dart';
import '../services/local_report_processor.dart';
import '../services/local_vault_storage.dart';
import '../services/speech_service.dart';
import '../shared/widgets/status_badge.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/health_trend_chart.dart';
import '../shared/widgets/responsive_two_column_grid.dart';
import '../shared/widgets/share_qr_dialog.dart';
import 'report_detail_screen.dart';
import 'visit_summary_screen.dart';

part 'patient/vault_tab.dart';
part 'patient/ai_assistant_tab.dart';
part 'patient/doctors_tab.dart';
part 'patient/hospital_tab.dart';


enum _ChatActionType { none, selectDoctor, selectDate, selectSlot, selectCancelAppointment }

class _ChatEntry {
  final String role;
  final String content;
  final List<String> parametersCited;
  final Map<String, dynamic>? recommendedDoctor;
  final String? sourceEngine;
  final _ChatActionType actionType;
  final List<Doctor> doctorOptions;
  final Doctor? pendingDoctor;
  final List<String> dateOptions;
  final String? pendingDate;
  final List<Map<String, dynamic>> slotOptions;
  final List<Appointment> appointmentOptions;

  _ChatEntry({
    required this.role,
    required this.content,
    this.parametersCited = const [],
    this.recommendedDoctor,
    this.sourceEngine,
    this.actionType = _ChatActionType.none,
    this.doctorOptions = const [],
    this.pendingDoctor,
    this.dateOptions = const [],
    this.pendingDate,
    this.slotOptions = const [],
    this.appointmentOptions = const [],
  });
}

class PatientPortalScreen extends StatefulWidget {
  final Function(MedicalReport)? onReportLoaded;
  final VoidCallback? onLogout;
  final int initialTabIndex;
  final bool useExternalSideNav;

  const PatientPortalScreen({
    super.key,
    this.onReportLoaded,
    this.onLogout,
    this.initialTabIndex = 0,
    this.useExternalSideNav = false,
  });

  @override
  State<PatientPortalScreen> createState() => _PatientPortalScreenState();
}

class _PatientPortalScreenState extends State<PatientPortalScreen> with WidgetsBindingObserver {
  void _refresh(VoidCallback fn) => setState(fn);

  int _currentIndex = 0;
  List<MedicalReport> _vaultReports = [];
  MedicalReport? _selectedReport;
  bool _isLoadingReports = false;
  bool _isAnalyzing = false;

  // Vault Organization, Interpreted Medical Profile & Locked Folder
  String _selectedFilterCategory = 'All';
  String _selectedUploadCategory = 'Auto-Detect';
  final _vaultSearchCtrl = TextEditingController();
  Map<String, dynamic> _medicalProfileMetrics = {};
  Map<String, dynamic> _medicalProfileClassifications = {};
  bool _hasFolderPassword = false;
  bool _isFolderUnlocked = false;
  static const List<String> _reportCategories = [
    'Laboratory Pathology',
    'Cardiology & ECG',
    'Endocrine & Metabolic',
    'Imaging & Radiology',
    'Prescription & Discharge',
  ];

  // Doctors, Layman Search & Real-Time Slots
  List<Doctor> _doctors = [];
  List<Pairing> _pairings = [];
  List<Appointment> _appointments = [];
  String? _appointmentsError;
  String? _selectedDoctorId;
  final _docSearchCtrl = TextEditingController();
  String _selectedSpecialtyFilter = 'All';
  final _patientNameCtrl = TextEditingController(text: ApiService.currentUser?.name ?? "Patient");
  final _phoneCtrl = TextEditingController(
    text: ApiService.currentUser?.phone ?? "",
  );
  final _reasonCtrl = TextEditingController(text: "Cardiovascular and metabolic review");
  final _tokenCtrl = TextEditingController();
  late String _selectedDate;
  String? _selectedTime;
  List<Map<String, dynamic>> _doctorSlots = [];
  bool _slotsAvailable = true;
  String? _slotsReason;
  bool _isLoadingSlots = false;
  bool _isBooking = false;
  bool _isRefreshingAppointments = false;
  bool _isAppForeground = true;
  Timer? _slotPollTimer;

  // Hospital Layer 3
  List<HospitalPairing> _hospitalPairings = [];
  Hospital? _pairedHospital;

  // AI Chat & Voice
  final _chatMsgCtrl = TextEditingController();
  final List<_ChatEntry> _chatHistory = [];
  bool _isChatLoading = false;
  bool _isVoiceProcessing = false;

  static const Map<String, List<String>> _laymanSpecialtyKeywords = {
    'cardio': ['heart', 'chest', 'chest pain', 'bp', 'blood pressure', 'palpitations', 'cholesterol', 'ecg', 'cardiac'],
    'endo': ['sugar', 'diabetes', 'insulin', 'thyroid', 'hormone', 'weight', 'fatigue', 'tsh', 'hba1c'],
    'pulmo': ['breathing', 'breath', 'cough', 'asthma', 'lungs', 'wheezing', 'shortness of breath'],
    'internal': ['fever', 'cold', 'flu', 'headache', 'weakness', 'checkup', 'general', 'infection', 'pain'],
    'derma': ['skin', 'rash', 'itching', 'acne', 'allergy', 'hair'],
    'gastro': ['stomach', 'digestion', 'acidity', 'liver', 'nausea', 'abdomen'],
    'nephro': ['kidney', 'urine', 'creatinine', 'swelling'],
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialTabIndex;
    final now = DateTime.now();
    _selectedDate = "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    _vaultSearchCtrl.addListener(() => setState(() {}));
    _docSearchCtrl.addListener(() => setState(() {}));
    _loadAllPatientData();
    _slotPollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || !_isAppForeground) return;
      if (!_isBooking) {
        _refreshAppointmentsSilent();
        _refreshVaultReportsSilent();
      }
      if (_currentIndex == 2 && _selectedDoctorId != null && !_isBooking) {
        _loadDoctorSlots(_selectedDoctorId!, _selectedDate, silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _isAppForeground = resumed;
    if (resumed && mounted) {
      _refreshAppointmentsSilent();
      _refreshVaultReportsSilent();
      if (_currentIndex == 2 && _selectedDoctorId != null && !_isBooking) {
        _loadDoctorSlots(_selectedDoctorId!, _selectedDate, silent: true);
      }
    }
  }

  Future<void> _refreshVaultReportsSilent() async {
    if (!_isAppForeground) return;
    final res = await ApiService.getReportsResult(
      patientUid: _activeUid,
      patientName: _patientNameCtrl.text.trim(),
    );
    if (!mounted || !res.isOk || res.data == null) return;

    final updated = List<MedicalReport>.from(_vaultReports);
    bool changed = false;
    final indexByKey = <String, int>{};
    for (int i = 0; i < updated.length; i++) {
      final r = updated[i];
      indexByKey[r.token.isNotEmpty ? r.token : r.id] = i;
    }
    for (final remote in res.data!) {
      final key = remote.token.isNotEmpty ? remote.token : remote.id;
      final idx = indexByKey[key];
      if (idx == null) {
        indexByKey[key] = updated.length;
        updated.add(remote);
        changed = true;
      } else if (remote.doctorNotes.length != updated[idx].doctorNotes.length) {
        updated[idx] = remote;
        changed = true;
      }
    }
    if (changed) {
      await LocalVaultStorage.saveReports(_activeUid, updated);
      if (mounted) {
        setState(() {
          _vaultReports = updated;
          if (_selectedReport != null) {
            final selKey = _selectedReport!.token.isNotEmpty ? _selectedReport!.token : _selectedReport!.id;
            final matchIdx = updated.indexWhere((r) => (r.token.isNotEmpty ? r.token : r.id) == selKey);
            if (matchIdx != -1) _selectedReport = updated[matchIdx];
          }
        });
      }
    }
  }

  Future<void> _refreshAppointmentsSilent() async {
    if (_isRefreshingAppointments || !_isAppForeground) return;
    _isRefreshingAppointments = true;
    final appts = await ApiService.getAppointmentsOrNull(
      patientName: _patientNameCtrl.text.trim(),
    );
    _isRefreshingAppointments = false;
    if (!mounted || appts == null) return;
    final changed = appts.length != _appointments.length ||
        appts.asMap().entries.any((e) =>
            e.value.id != _appointments[e.key].id ||
            e.value.status != _appointments[e.key].status);
    if (changed) {
      setState(() => _appointments = appts);
    }
  }

  @override
  void didUpdateWidget(covariant PatientPortalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != oldWidget.initialTabIndex) {
      setState(() => _currentIndex = widget.initialTabIndex);
      if (widget.initialTabIndex == 2) {
        _refreshDoctorsList();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _slotPollTimer?.cancel();
    _vaultSearchCtrl.dispose();
    _docSearchCtrl.dispose();
    _patientNameCtrl.dispose();
    _phoneCtrl.dispose();
    _reasonCtrl.dispose();
    _tokenCtrl.dispose();
    _chatMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshDoctorsList() async {
    final docs = await ApiService.getDoctors();
    if (!mounted || docs.isEmpty) return;
    final changed = docs.length != _doctors.length ||
        docs.asMap().entries.any((e) =>
            e.value.id != _doctors[e.key].id ||
            e.value.availableTime != _doctors[e.key].availableTime);
    if (!changed) return;
    setState(() {
      _doctors = docs;
      if (_selectedDoctorId == null || !docs.any((d) => d.id == _selectedDoctorId)) {
        _selectedDoctorId = docs.first.id;
      }
    });
  }

  String get _activeUid => ApiService.currentUser?.uid ?? "usr_patient_1";

  Future<void> _loadAllPatientData() async {
    setState(() => _isLoadingReports = true);
    final patient = _patientNameCtrl.text.trim();
    final uid = _activeUid;

    final localReports = await LocalVaultStorage.loadReports(uid);
    final remoteReportsRes = await ApiService.getReportsResult(
      patientUid: uid,
      patientName: patient,
    );
    final mergedReports = List<MedicalReport>.from(localReports);
    if (remoteReportsRes.isOk && remoteReportsRes.data != null) {
      bool changed = false;
      final indexByKey = <String, int>{};
      for (int i = 0; i < mergedReports.length; i++) {
        final r = mergedReports[i];
        final key = r.token.isNotEmpty ? r.token : r.id;
        indexByKey[key] = i;
      }
      for (final remote in remoteReportsRes.data!) {
        final key = remote.token.isNotEmpty ? remote.token : remote.id;
        final existingIdx = indexByKey[key];
        if (existingIdx == null) {
          indexByKey[key] = mergedReports.length;
          mergedReports.add(remote);
          changed = true;
        } else if (remote.doctorNotes.length > mergedReports[existingIdx].doctorNotes.length) {
          mergedReports[existingIdx] = remote;
          changed = true;
        }
      }
      if (changed) {
        await LocalVaultStorage.saveReports(uid, mergedReports);
      }
    }

    final hasPwd = await LocalVaultStorage.hasFolderPassword(uid);
    final profile = await ApiService.getMedicalProfile(uid);
    final docs = await ApiService.getDoctors();
    final pairs = await ApiService.getPairings(patientUid: uid, patientName: patient);
    final apptsRes = await ApiService.getAppointmentsResult(patientUid: uid, patientName: patient);
    final hosps = await ApiService.getHospitals();
    final hospPairs = await ApiService.getHospitalPairings(patientUid: uid, patientName: patient);

    if (!mounted) return;
    setState(() {
      _vaultReports = mergedReports;
      _hasFolderPassword = hasPwd;
      _isFolderUnlocked = false; // Always start locked on fresh login
      if (profile != null) {
        _medicalProfileMetrics = Map<String, dynamic>.from(profile['metrics'] ?? {});
        _medicalProfileClassifications = Map<String, dynamic>.from(profile['classifications'] ?? {});
      }
      if (_vaultReports.isNotEmpty && _selectedReport == null) {
        _selectedReport = _vaultReports.first;
        _tokenCtrl.text = _selectedReport!.token;
        if (widget.onReportLoaded != null) widget.onReportLoaded!(_selectedReport!);
      }
      _doctors = docs;
      _pairings = pairs;
      _appointmentsError = apptsRes.error;
      if (apptsRes.isOk && apptsRes.data != null) {
        _appointments = apptsRes.data!;
      }
      _hospitalPairings = hospPairs;

      if (hosps.isNotEmpty && hospPairs.isNotEmpty) {
        _pairedHospital = hosps.firstWhere(
          (h) => h.id == hospPairs.first.hospitalId,
          orElse: () => hosps.first,
        );
      } else {
        _pairedHospital = null;
      }

      if (docs.isNotEmpty && _selectedDoctorId == null) {
        _selectedDoctorId = docs.first.id;
      }
      _isLoadingReports = false;
    });

    if (_selectedDoctorId != null) {
      await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
    }
  }

  Future<void> _loadDoctorSlots(String docId, String date, {bool silent = false}) async {
    if (!silent) setState(() => _isLoadingSlots = true);
    final res = await ApiService.getDoctorSlots(docId, date);
    if (!mounted) return;
    if (res == null) {
      if (!silent) setState(() => _isLoadingSlots = false);
      return;
    }

    final newAvail = res['available'] == true;
    final newReason = res['reason']?.toString();
    final newSlots = (res['slots'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final slotsChanged = newAvail != _slotsAvailable ||
        newReason != _slotsReason ||
        newSlots.length != _doctorSlots.length ||
        newSlots.asMap().entries.any((e) =>
            e.value['time'] != _doctorSlots[e.key]['time'] ||
            e.value['available'] != _doctorSlots[e.key]['available']);

    if (!slotsChanged && silent) return;

    setState(() {
      _isLoadingSlots = false;
      _slotsAvailable = newAvail;
      _slotsReason = newReason;
      _doctorSlots = newSlots;
      if (_selectedTime == null ||
          !_doctorSlots.any((s) => s['time'] == _selectedTime && s['available'] == true)) {
        final firstAvail = _doctorSlots.where((s) => s['available'] == true).toList();
        _selectedTime = firstAvail.isNotEmpty ? firstAvail.first['time']?.toString() : null;
      }
    });
  }

  Future<void> _uploadMedicalReport() async {
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Select Medical Report (Processed On-Device)',
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'txt'],
      );
      if (picked.isEmpty) return;

      final file = picked.first;
      setState(() => _isAnalyzing = true);
      final bytes = await file.xFile.readAsBytes();
      final patientName = _patientNameCtrl.text.trim().isNotEmpty ? _patientNameCtrl.text.trim() : 'Patient';

      // Primary: Use MediSync RAG + PDF/Vision OCR Server Engine for accurate PDF & scanned OCR ingestion
      final serverReport = await ApiService.uploadReportBytes(
        bytes,
        file.name,
        patientName,
        reportType: _selectedUploadCategory == 'Auto-Detect' ? 'Laboratory Pathology' : _selectedUploadCategory,
      );

      final MedicalReport report;
      if (serverReport != null) {
        report = MedicalReport(
          id: serverReport.id,
          token: serverReport.token,
          patientName: serverReport.patientName,
          filename: serverReport.filename,
          createdAt: serverReport.createdAt,
          reportType: serverReport.reportType,
          source: serverReport.source,
          reportTitle: serverReport.reportTitle,
          summaryOverview: serverReport.summaryOverview,
          disclaimer: serverReport.disclaimer,
          parameters: serverReport.parameters,
          generalObservations: serverReport.generalObservations,
          questionsForDoctor: serverReport.questionsForDoctor,
          doctorNotes: serverReport.doctorNotes,
          localBytes: bytes,
          rawText: serverReport.rawText,
          isOnDeviceOnly: false,
        );
      } else {
        // Offline fallback: process locally on-device
        report = LocalReportProcessor.processFileOnDevice(
          bytes: bytes,
          filename: file.name,
          patientName: patientName,
          reportType: _selectedUploadCategory,
        );
      }

      final uid = _activeUid;
      final updatedList = [report, ..._vaultReports];
      await LocalVaultStorage.saveReports(uid, updatedList);

      // Sync interpreted biomarker profile to server
      final syncedProfile = await ApiService.syncMedicalProfile(
        uid: uid,
        patientName: patientName,
        reportType: report.reportType,
        parameters: report.parameters,
        recordedAt: report.createdAt,
      );

      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _selectedReport = report;
        _tokenCtrl.text = report.token;
        _vaultReports = updatedList;
        if (syncedProfile != null) {
          _medicalProfileMetrics = Map<String, dynamic>.from(syncedProfile['metrics'] ?? {});
          _medicalProfileClassifications = Map<String, dynamic>.from(syncedProfile['classifications'] ?? {});
        } else {
          // Local fallback update if offline
          for (final p in report.parameters) {
            _medicalProfileMetrics[p.name] = {
              'name': p.name,
              'value': p.value,
              'reference_range': p.referenceRange,
              'status': p.status,
              'explanation': p.explanation,
              'category': report.reportType,
              'updated_at': report.createdAt,
            };
          }
          _medicalProfileClassifications[report.reportType] =
              (_medicalProfileClassifications[report.reportType] as int? ?? 0) + 1;
        }
      });
      if (widget.onReportLoaded != null) widget.onReportLoaded!(report);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Classified as ${report.reportType} & updated Medical Profile (document kept on-device)"),
          backgroundColor: AppColors.primary,
        ),
      );
      _openReportDetail(report);
    } catch (e) {
      if (mounted) setState(() => _isAnalyzing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Could not read file locally: $e"),
          backgroundColor: AppColors.critical,
        ),
      );
    }
  }

  void _openReportDetail(MedicalReport report) {
    setState(() {
      _selectedReport = report;
      _tokenCtrl.text = report.token;
    });
    if (widget.onReportLoaded != null) widget.onReportLoaded!(report);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReportDetailScreen(
          report: report,
          onArchive: () => _deleteReport(report.id),
          onAskAi: (question) {
            setState(() => _currentIndex = 1);
            _sendChatMessage(question);
          },
        ),
      ),
    );
  }

  Future<void> _deleteReport(String id) async {
    final updated = _vaultReports.where((r) => r.id != id).toList();
    await LocalVaultStorage.saveReports(_activeUid, updated);
    if (!mounted) return;
    setState(() {
      _vaultReports = updated;
      if (_selectedReport?.id == id) {
        _selectedReport = _vaultReports.isNotEmpty ? _vaultReports.first : null;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Document removed from device vault.")),
    );
  }

  // ------------------ Locked Folder Password Dialogs ------------------

  Future<void> _handleAddDocumentTap() async {
    if (!_hasFolderPassword) {
      final created = await _showSetFolderPasswordDialog();
      if (!created) return;
    } else if (!_isFolderUnlocked) {
      final unlocked = await _showUnlockFolderDialog();
      if (!unlocked) return;
    }
    if (mounted) _showUploadSheet();
  }

  Future<bool> _showSetFolderPasswordDialog() async {
    final pwdCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text("Set Locked Folder Password", style: AppTypography.h3),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                "Your uploaded medical documents stay encrypted/locked on this device. Set a password to protect your folder.",
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: "Folder Password (min 4 chars)"),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: "Confirm Folder Password"),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: AppTypography.caption.copyWith(color: AppColors.critical)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                if (pwdCtrl.text.trim().length < 4) {
                  setDlgState(() => err = "Password must be at least 4 characters.");
                  return;
                }
                if (pwdCtrl.text != confirmCtrl.text) {
                  setDlgState(() => err = "Passwords do not match.");
                  return;
                }
                await LocalVaultStorage.setFolderPassword(_activeUid, pwdCtrl.text.trim());
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text("Save & Unlock"),
            ),
          ],
        ),
      ),
    );
    if (res == true && mounted) {
      setState(() {
        _hasFolderPassword = true;
        _isFolderUnlocked = true;
      });
      return true;
    }
    return false;
  }

  Future<bool> _showUnlockFolderDialog() async {
    final pwdCtrl = TextEditingController();
    String? err;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text("Unlock Documents Folder", style: AppTypography.h3),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text("Enter your Locked Folder password to access your on-device documents.", style: AppTypography.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: "Folder Password",
                  prefixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                ),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: AppTypography.caption.copyWith(color: AppColors.critical)),
              ],
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    Navigator.pop(ctx, false);
                    _showResetFolderPasswordDialog();
                  },
                  child: const Text("Forgot Folder Password?", style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                final ok = await LocalVaultStorage.verifyFolderPassword(_activeUid, pwdCtrl.text.trim());
                if (!ok) {
                  setDlgState(() => err = "Incorrect folder password.");
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text("Unlock"),
            ),
          ],
        ),
      ),
    );
    if (res == true && mounted) {
      setState(() => _isFolderUnlocked = true);
      return true;
    }
    return false;
  }

  Future<void> _showResetFolderPasswordDialog() async {
    final mainPwdCtrl = TextEditingController();
    final newFolderPwdCtrl = TextEditingController();
    String? err;
    bool busy = false;

    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text("Reset Folder Password", style: AppTypography.h3),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                "Verify your main MediSync account password to set a new Locked Folder password.",
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: mainPwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: "Main Account Password",
                  prefixIcon: Icon(Icons.account_circle_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newFolderPwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: "New Folder Password (min 4 chars)",
                  prefixIcon: Icon(Icons.vpn_key_outlined, size: 18),
                ),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: AppTypography.caption.copyWith(color: AppColors.critical)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (newFolderPwdCtrl.text.trim().length < 4) {
                        setDlgState(() => err = "New folder password must be at least 4 characters.");
                        return;
                      }
                      setDlgState(() {
                        busy = true;
                        err = null;
                      });
                      final email = ApiService.currentUser?.email ?? '';
                      final verified = await ApiService.verifyAccountPassword(email, mainPwdCtrl.text.trim());
                      if (!verified) {
                        setDlgState(() {
                          busy = false;
                          err = "Main account password is incorrect.";
                        });
                        return;
                      }
                      await LocalVaultStorage.setFolderPassword(_activeUid, newFolderPwdCtrl.text.trim());
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    },
              child: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text("Verify & Reset"),
            ),
          ],
        ),
      ),
    );
    if (res == true && mounted) {
      setState(() {
        _hasFolderPassword = true;
        _isFolderUnlocked = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Folder password reset and unlocked!"), backgroundColor: AppColors.primary),
      );
    }
  }

  Future<void> _pairWithDoctor(Doctor doc) async {
    final pair = await ApiService.createPairing(
      patientName: _patientNameCtrl.text.trim(),
      doctorId: doc.id,
      notes: "Paired via MediSync Patient Portal",
    );
    if (pair != null) {
      final pairs = await ApiService.getPairings(patientName: _patientNameCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _pairings = pairs;
        _selectedDoctorId = doc.id;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Paired with ${doc.name}"), backgroundColor: AppColors.primary),
      );
    }
  }

  Future<void> _bookAppointment() async {
    if (_isBooking) return;
    if (_selectedDoctorId == null || _selectedTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select an available time slot first"), backgroundColor: AppColors.warning),
      );
      return;
    }

    setState(() => _isBooking = true);
    final bookedDoctorId = _selectedDoctorId!;
    final bookedDate = _selectedDate;
    final bookedTime = _selectedTime!;

    final result = await ApiService.bookAppointment(
      patientName: _patientNameCtrl.text.trim(),
      patientPhone: _phoneCtrl.text.trim(),
      doctorId: bookedDoctorId,
      date: bookedDate,
      time: bookedTime,
      reason: _reasonCtrl.text.trim(),
      hospitalId: _pairedHospital?.id,
      reportToken: null,
    );

    if (!mounted) return;
    setState(() => _isBooking = false);

    if (result['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Appointment confirmed! Slot reserved."), backgroundColor: AppColors.primary),
      );
      final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
      if (mounted && appts != null) {
        setState(() => _appointments = appts);
      }
    } else {
      // Check if booking actually succeeded despite transient timeout
      final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
      final confirmedOnServer = appts != null &&
          appts.any((a) => a.doctorId == bookedDoctorId && a.date == bookedDate && a.time == bookedTime);
      if (mounted && appts != null) {
        setState(() => _appointments = appts);
      }
      if (!mounted) return;
      if (confirmedOnServer) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Appointment confirmed! Slot reserved."), backgroundColor: AppColors.primary),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['detail']?.toString() ?? "Slot is no longer available"),
            backgroundColor: AppColors.critical,
          ),
        );
      }
    }
    await _loadDoctorSlots(bookedDoctorId, bookedDate);
  }

  // Conversational Appointment Booking & Cancellation State
  String _chatFlowMode = 'none'; // 'none', 'booking_doctor', 'booking_date', 'booking_slot', 'cancelling'
  Doctor? _chatSelectedDoctor;
  String? _chatSelectedDate;
  List<Map<String, dynamic>> _chatAvailableSlots = [];

  bool _isBookingIntent(String lower) => ChatBookingHelpers.isBookingIntent(lower);

  bool _isCancelIntent(String lower) => ChatBookingHelpers.isCancelIntent(lower);

  List<String> _upcomingDatesForDoctor(Doctor doc) =>
      ChatBookingHelpers.upcomingDatesForDoctor(doc);

  Future<void> _startChatBookingFlow({Doctor? preselectedDoctor}) async {
    await _refreshDoctorsList();
    if (!mounted) return;
    if (preselectedDoctor != null) {
      await _selectChatDoctor(preselectedDoctor, echoUser: false);
      return;
    }
    setState(() {
      _chatFlowMode = 'booking_doctor';
      _chatSelectedDoctor = null;
      _chatSelectedDate = null;
      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: "Of course! Which doctor would you like to visit? Please select a specialist below (or type their name/specialty):",
        sourceEngine: "MediSync Appointment Concierge",
        actionType: _ChatActionType.selectDoctor,
        doctorOptions: List.from(_doctors),
      ));
    });
  }

  Future<void> _selectChatDoctor(Doctor doc, {bool echoUser = true}) async {
    if (echoUser) {
      setState(() => _chatHistory.add(_ChatEntry(role: "user", content: "${doc.name} (${doc.specialty})")));
    }
    final dates = _upcomingDatesForDoctor(doc);
    setState(() {
      _chatFlowMode = 'booking_date';
      _chatSelectedDoctor = doc;
      _chatSelectedDate = null;
      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: "Got it — ${doc.name} (${doc.specialty}). Which date would you like to book?",
        sourceEngine: "MediSync Appointment Concierge",
        actionType: _ChatActionType.selectDate,
        pendingDoctor: doc,
        dateOptions: dates,
      ));
    });
  }

  Future<void> _selectChatDate(String dateIso, {bool echoUser = true}) async {
    final doc = _chatSelectedDoctor;
    if (doc == null) return;
    if (echoUser) {
      setState(() => _chatHistory.add(_ChatEntry(role: "user", content: dateIso)));
    }

    // Enforce 1 active appointment per patient/doctor/day
    final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
    if (mounted && appts != null) {
      setState(() => _appointments = appts);
    }
    final hasSameDayActive = _appointments.any((a) =>
        a.doctorId == doc.id && a.date == dateIso && a.status != 'Cancelled');
    if (hasSameDayActive) {
      if (!mounted) return;
      setState(() {
        _chatFlowMode = 'booking_date';
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: "You already have an active appointment with ${doc.name} on $dateIso. Only one active appointment per doctor per day is allowed. Please choose another date:",
          sourceEngine: "MediSync Appointment Concierge",
          actionType: _ChatActionType.selectDate,
          pendingDoctor: doc,
          dateOptions: _upcomingDatesForDoctor(doc),
        ));
      });
      return;
    }

    setState(() => _isChatLoading = true);
    final res = await ApiService.getDoctorSlots(doc.id, dateIso);
    if (!mounted) return;
    setState(() => _isChatLoading = false);

    final avail = res?['available'] == true;
    final slots = (res?['slots'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    if (!avail || slots.where((s) => s['available'] == true).isEmpty) {
      setState(() {
        _chatFlowMode = 'booking_date';
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: "${res?['reason'] ?? 'No available slots'} on $dateIso. Please pick another date:",
          sourceEngine: "MediSync Appointment Concierge",
          actionType: _ChatActionType.selectDate,
          pendingDoctor: doc,
          dateOptions: _upcomingDatesForDoctor(doc),
        ));
      });
      return;
    }

    setState(() {
      _chatFlowMode = 'booking_slot';
      _chatSelectedDate = dateIso;
      _chatAvailableSlots = slots;
      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: "Here are the available time slots for ${doc.name} on $dateIso. Tap a slot to confirm your booking:",
        sourceEngine: "MediSync Appointment Concierge",
        actionType: _ChatActionType.selectSlot,
        pendingDoctor: doc,
        pendingDate: dateIso,
        slotOptions: slots,
      ));
    });
  }

  Future<void> _selectChatSlot(String timeSlot, {bool echoUser = true}) async {
    final doc = _chatSelectedDoctor;
    final dateIso = _chatSelectedDate;
    if (doc == null || dateIso == null) return;
    if (echoUser) {
      setState(() => _chatHistory.add(_ChatEntry(role: "user", content: timeSlot)));
    }
    setState(() => _isChatLoading = true);

    final res = await ApiService.bookAppointment(
      patientName: _patientNameCtrl.text.trim(),
      patientPhone: _phoneCtrl.text.trim(),
      doctorId: doc.id,
      date: dateIso,
      time: timeSlot,
      reason: _reasonCtrl.text.trim().isNotEmpty ? _reasonCtrl.text.trim() : "Scheduled via MediSync AI Assistant",
      hospitalId: _pairedHospital?.id,
      reportToken: null,
    );

    final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
    if (!mounted) return;
    setState(() {
      _isChatLoading = false;
      if (appts != null) _appointments = appts;
    });

    if (res['success'] == true) {
      setState(() {
        _chatFlowMode = 'none';
        _chatSelectedDoctor = null;
        _chatSelectedDate = null;
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: "Your appointment with ${doc.name} (${doc.specialty}) on $dateIso at $timeSlot has been scheduled! You can view it anytime in the Doctors menu.",
          sourceEngine: "MediSync Appointment Concierge",
        ));
      });
    } else {
      final err = res['detail']?.toString() ?? "That slot is no longer available.";
      final refreshed = await ApiService.getDoctorSlots(doc.id, dateIso);
      final newSlots = (refreshed?['slots'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (!mounted) return;
      setState(() {
        _chatAvailableSlots = newSlots;
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: "$err Please select another slot:",
          sourceEngine: "MediSync Appointment Concierge",
          actionType: _ChatActionType.selectSlot,
          pendingDoctor: doc,
          pendingDate: dateIso,
          slotOptions: newSlots,
        ));
      });
    }
  }

  Future<void> _startChatCancelFlow() async {
    setState(() => _isChatLoading = true);
    final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
    if (!mounted) return;
    setState(() {
      _isChatLoading = false;
      if (appts != null) _appointments = appts;
    });

    final cancellable = _appointments
        .where((a) => a.status != 'Cancelled' && a.status != 'Completed' && a.status != 'Cancellation Requested')
        .toList();

    if (cancellable.isEmpty) {
      setState(() {
        _chatFlowMode = 'none';
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: "You have no active scheduled appointments eligible for cancellation right now.",
          sourceEngine: "MediSync Appointment Concierge",
        ));
      });
      return;
    }

    setState(() {
      _chatFlowMode = 'cancelling';
      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: "Here are your scheduled appointments. Please select the appointment you wish to request cancellation for:",
        sourceEngine: "MediSync Appointment Concierge",
        actionType: _ChatActionType.selectCancelAppointment,
        appointmentOptions: cancellable,
      ));
    });
  }

  Future<void> _selectChatCancelAppointment(Appointment appt, {bool echoUser = true}) async {
    if (echoUser) {
      setState(() => _chatHistory.add(_ChatEntry(role: "user", content: "Cancel: ${appt.doctorName} on ${appt.date} at ${appt.time}")));
    }
    setState(() => _isChatLoading = true);
    final ok = await ApiService.updateAppointmentStatus(appt.id, "Cancellation Requested");
    final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
    if (!mounted) return;
    setState(() {
      _isChatLoading = false;
      _chatFlowMode = 'none';
      if (appts != null) _appointments = appts;
      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: ok
            ? "Your cancellation request for ${appt.doctorName} on ${appt.date} at ${appt.time} has been made. The doctor has been notified to review and confirm it."
            : "Sorry, I couldn't submit the cancellation request right now. Please try again from the Doctors menu.",
        sourceEngine: "MediSync Appointment Concierge",
      ));
    });
  }

  Future<void> _sendChatMessage(String text) async {
    if (text.trim().isEmpty) return;
    final userMsg = text.trim();
    final lower = userMsg.toLowerCase();
    _chatMsgCtrl.clear();

    setState(() {
      _chatHistory.add(_ChatEntry(role: "user", content: userMsg));
    });

    // 1. Handle active conversational booking/cancellation flow replies
    if (_chatFlowMode == 'booking_doctor') {
      final matched = _doctors.where((d) =>
          d.name.toLowerCase().contains(lower) ||
          d.specialty.toLowerCase().contains(lower)).toList();
      if (matched.isNotEmpty) {
        await _selectChatDoctor(matched.first, echoUser: false);
        return;
      }
    } else if (_chatFlowMode == 'booking_date') {
      final dateMatch = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(userMsg);
      if (dateMatch != null) {
        await _selectChatDate(dateMatch.group(0)!, echoUser: false);
        return;
      }
    } else if (_chatFlowMode == 'booking_slot') {
      final matchedSlot = _chatAvailableSlots.where((s) =>
          s['available'] == true &&
          s['time'].toString().toLowerCase() == lower).toList();
      if (matchedSlot.isNotEmpty) {
        await _selectChatSlot(matchedSlot.first['time'].toString(), echoUser: false);
        return;
      }
    } else if (_chatFlowMode == 'cancelling') {
      final cancellable = _appointments
          .where((a) => a.status != 'Cancelled' && a.status != 'Completed' && a.status != 'Cancellation Requested')
          .toList();
      final matchedAppt = cancellable.where((a) =>
          a.doctorName.toLowerCase().contains(lower) ||
          a.date.contains(lower)).toList();
      if (matchedAppt.isNotEmpty) {
        await _selectChatCancelAppointment(matchedAppt.first, echoUser: false);
        return;
      }
    }

    // 2. Detect new booking or cancellation intent
    if (_isCancelIntent(lower)) {
      await _startChatCancelFlow();
      return;
    }
    if (_isBookingIntent(lower)) {
      final mentionedDoc = _doctors.where((d) =>
          lower.contains(d.name.toLowerCase()) ||
          lower.contains(d.specialty.toLowerCase())).toList();
      await _startChatBookingFlow(preselectedDoctor: mentionedDoc.isNotEmpty ? mentionedDoc.first : null);
      return;
    }

    // 3. Otherwise reset flow mode and query RAG Chatbot
    _chatFlowMode = 'none';
    setState(() => _isChatLoading = true);

    // If grounding in an on-device report, append parameter/summary context text only (never raw file)
    String queryForRag = userMsg;
    if (_selectedReport != null && _selectedReport!.isOnDeviceOnly) {
      if (_selectedReport!.parameters.isNotEmpty) {
        final summaryContext = _selectedReport!.parameters
            .map((p) => "${p.name}: ${p.value} (${p.status}, ref ${p.referenceRange})")
            .join("; ");
        queryForRag = "$userMsg\n[On-Device Report Context: $summaryContext]";
      } else if (_selectedReport!.summaryOverview.isNotEmpty) {
        queryForRag = "$userMsg\n[On-Device Report Context: Summary: ${_selectedReport!.summaryOverview} (${_selectedReport!.filename})]";
      }
    }

    final historyPayload = _chatHistory
        .map((e) => {"role": e.role, "content": e.content})
        .toList();

    final res = await ApiService.sendChatMessage(
      message: queryForRag,
      reportId: (_selectedReport != null && !_selectedReport!.isOnDeviceOnly) ? _selectedReport!.id : null,
      patientName: _patientNameCtrl.text.trim(),
      history: historyPayload,
    );

    if (!mounted) return;
    setState(() {
      _isChatLoading = false;
      final reply = res?['reply'] ?? res?['response'] ?? "I could not analyze your inquiry at this moment.";
      final cited = (res?['parameters_cited'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList();
      final docRec = res?['doctor_recommendation'] as Map<String, dynamic>? ??
          res?['recommended_doctor'] as Map<String, dynamic>?;
      final sourceEngine = res?['source']?.toString();

      _chatHistory.add(_ChatEntry(
        role: "assistant",
        content: reply,
        parametersCited: cited,
        recommendedDoctor: docRec,
        sourceEngine: sourceEngine,
      ));
    });
  }

  Future<void> _listenAndSendVoiceQuery() async {
    if (_isVoiceProcessing) return;
    setState(() => _isVoiceProcessing = true);

    final transcript = await SpeechService.listen();
    if (!mounted) return;
    setState(() => _isVoiceProcessing = false);

    if (transcript != null && transcript.trim().isNotEmpty) {
      await _sendChatMessage(transcript.trim());
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("No speech detected. Check microphone permission or type your question."),
          backgroundColor: AppColors.warning,
        ),
      );
    }
  }

  void _showUploadSheet() {
    final uploadOptions = ['Auto-Detect', ..._reportCategories];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.shield_outlined, color: AppColors.primary, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text("Add Medical Document (On-Device)", style: AppTypography.h3),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                "Documents stay strictly inside your Locked Folder on this device. Only interpreted clinical indicators sync to your Medical Profile.",
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: uploadOptions.contains(_selectedUploadCategory) ? _selectedUploadCategory : 'Auto-Detect',
                decoration: const InputDecoration(
                  labelText: "Classification (Auto-Detect recommended)",
                  prefixIcon: Icon(Icons.auto_awesome_outlined, size: 18),
                ),
                items: uploadOptions
                    .map((cat) => DropdownMenuItem(value: cat, child: Text(cat, style: AppTypography.body)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _selectedUploadCategory = v);
                    setModalState(() {});
                  }
                },
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _uploadMedicalReport();
                },
                icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                label: const Text("Select PDF, Image, or Text File"),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 840;
    final isExtended = screenWidth >= 1120;

    void onTabSelected(int i) {
      setState(() => _currentIndex = i);
      if (i == 2) {
        _refreshDoctorsList();
        if (_selectedDoctorId != null) {
          _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
        }
      }
    }

    final tabsBody = IndexedStack(
      index: _currentIndex,
      children: [
        _buildVaultTab(),
        _buildAiAssistantTab(),
        _buildDoctorsAndVisitsTab(),
        _buildHospitalClientTab(),
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: _currentIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _isAnalyzing ? null : _handleAddDocumentTap,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded, size: 26),
              label: const Text("Upload", style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
      body: (isWide && !widget.useExternalSideNav)
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: onTabSelected,
                  extended: isExtended,
                  minWidth: 76,
                  minExtendedWidth: 200,
                  backgroundColor: AppColors.surface,
                  indicatorColor: AppColors.surfaceSecondary,
                  selectedIconTheme: const IconThemeData(color: AppColors.primary),
                  unselectedIconTheme: const IconThemeData(color: AppColors.textSecondary),
                  selectedLabelTextStyle: AppTypography.bodyMedium.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelTextStyle: AppTypography.body.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.folder_shared_outlined),
                      selectedIcon: Icon(Icons.folder_shared_rounded),
                      label: Text("Vault"),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.psychology_outlined),
                      selectedIcon: Icon(Icons.psychology_rounded),
                      label: Text("AI Assistant"),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.event_available_outlined),
                      selectedIcon: Icon(Icons.event_available_rounded),
                      label: Text("Doctors"),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.apartment_outlined),
                      selectedIcon: Icon(Icons.apartment_rounded),
                      label: Text("Hospital"),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, thickness: 1, color: AppColors.border),
                Expanded(child: tabsBody),
              ],
            )
          : tabsBody,
      bottomNavigationBar: isWide
          ? null
          : BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: onTabSelected,
              selectedItemColor: AppColors.primary,
              unselectedItemColor: AppColors.textSecondary,
              backgroundColor: AppColors.surface,
              type: BottomNavigationBarType.fixed,
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.folder_shared_outlined), label: "Vault"),
                BottomNavigationBarItem(icon: Icon(Icons.psychology_outlined), label: "AI Assistant"),
                BottomNavigationBarItem(icon: Icon(Icons.event_available_outlined), label: "Doctors"),
                BottomNavigationBarItem(icon: Icon(Icons.apartment_outlined), label: "Hospital"),
              ],
            ),
    );
  }

}
