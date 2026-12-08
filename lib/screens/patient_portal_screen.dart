import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../services/local_report_processor.dart';
import '../services/local_vault_storage.dart';
import '../services/speech_service.dart';
import '../shared/widgets/status_badge.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/health_trend_chart.dart';
import 'report_detail_screen.dart';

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

  const PatientPortalScreen({
    super.key,
    this.onReportLoaded,
    this.onLogout,
    this.initialTabIndex = 0,
  });

  @override
  State<PatientPortalScreen> createState() => _PatientPortalScreenState();
}

class _PatientPortalScreenState extends State<PatientPortalScreen> {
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
  String? _selectedDoctorId;
  final _docSearchCtrl = TextEditingController();
  String _selectedSpecialtyFilter = 'All';
  final _patientNameCtrl = TextEditingController(text: ApiService.currentUser?.name ?? "Patient");
  final _phoneCtrl = TextEditingController(
    text: (ApiService.currentUser?.phone.isNotEmpty ?? false) ? ApiService.currentUser!.phone : "+1 (555) 019-2834",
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
    _currentIndex = widget.initialTabIndex;
    final now = DateTime.now();
    _selectedDate = "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    _vaultSearchCtrl.addListener(() => setState(() {}));
    _docSearchCtrl.addListener(() => setState(() {}));
    _loadAllPatientData();
    _slotPollTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (_currentIndex == 2 && _selectedDoctorId != null && mounted && !_isBooking) {
        _loadDoctorSlots(_selectedDoctorId!, _selectedDate, silent: true);
      }
    });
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
    final hasPwd = await LocalVaultStorage.hasFolderPassword(uid);
    final profile = await ApiService.getMedicalProfile(uid);
    final docs = await ApiService.getDoctors();
    final pairs = await ApiService.getPairings(patientName: patient);
    final appts = await ApiService.getAppointments(patientName: patient);
    final hosps = await ApiService.getHospitals();
    final hospPairs = await ApiService.getHospitalPairings(patientName: patient);

    if (!mounted) return;
    setState(() {
      _vaultReports = localReports;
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
      _appointments = appts;
      _hospitalPairings = hospPairs;

      if (hosps.isNotEmpty) {
        if (hospPairs.isNotEmpty) {
          _pairedHospital = hosps.firstWhere(
            (h) => h.id == hospPairs.first.hospitalId,
            orElse: () => hosps.first,
          );
        } else {
          _pairedHospital = hosps.first;
        }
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
      reportToken: _tokenCtrl.text.trim().isNotEmpty ? _tokenCtrl.text.trim() : null,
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

  bool _isBookingIntent(String lower) {
    final hasBookVerb = lower.contains('book') || lower.contains('schedule') || lower.contains('make an appointment') || lower.contains('reserve');
    final hasApptNoun = lower.contains('appointment') || lower.contains('visit') || lower.contains('consultation') || lower.contains('doctor');
    return hasBookVerb && hasApptNoun && !lower.contains('cancel');
  }

  bool _isCancelIntent(String lower) {
    return lower.contains('cancel') && (lower.contains('appointment') || lower.contains('visit') || lower.contains('booking') || lower.contains('my '));
  }

  List<String> _upcomingDatesForDoctor(Doctor doc) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final dates = <String>[];
    final now = DateTime.now();
    for (int i = 0; i < 21 && dates.length < 5; i++) {
      final d = now.add(Duration(days: i));
      final wd = weekdays[d.weekday - 1];
      final iso = "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";
      if (doc.availableDays.contains(wd) && !doc.offDates.contains(iso)) {
        dates.add(iso);
      }
    }
    if (dates.isEmpty) {
      dates.add("${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}");
    }
    return dates;
  }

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
      reportToken: _tokenCtrl.text.trim().isNotEmpty ? _tokenCtrl.text.trim() : null,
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
      body: isWide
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

  // ------------------ Tab 1: Personal Medical Vault (Medical Profile + Locked Folder) ------------------

  List<MedicalReport> get _filteredVaultReports {
    final query = _vaultSearchCtrl.text.trim().toLowerCase();
    return _vaultReports.where((r) {
      if (_selectedFilterCategory == 'Flagged') {
        final hasFlagged = r.parameters.any((p) => p.status.toLowerCase() != 'normal');
        if (!hasFlagged) return false;
      } else if (_selectedFilterCategory != 'All') {
        if (r.reportType != _selectedFilterCategory) return false;
      }

      if (query.isEmpty) return true;
      final matchesMeta = r.reportTitle.toLowerCase().contains(query) ||
          r.filename.toLowerCase().contains(query) ||
          r.token.toLowerCase().contains(query) ||
          r.reportType.toLowerCase().contains(query);
      final matchesParam = r.parameters.any((p) => p.name.toLowerCase().contains(query));
      return matchesMeta || matchesParam;
    }).toList();
  }

  Widget _buildVaultTab() {
    final filteredReports = _filteredVaultReports;
    final mrn = ApiService.currentUser?.mrn ?? "Assigned on Pairing";

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Vault Header Card
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.health_and_safety_outlined, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Personal Medical Vault", style: AppTypography.h3),
                      const SizedBox(height: 2),
                      Text(
                        "${_patientNameCtrl.text} • $mrn",
                        style: AppTypography.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border, width: 1),
                  ),
                  child: Text(
                    "${_medicalProfileMetrics.length} Metrics",
                    style: AppTypography.badge.copyWith(color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_isAnalyzing)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2.5),
                    SizedBox(height: 12),
                    Text("Classifying & interpreting medical indicators on-device...", style: AppTypography.bodySmall),
                  ],
                ),
              ),
            ),

          // 1. Synced Interpreted Patient Medical Profile (Accessible Anywhere)
          _buildInterpretedMedicalProfileCard(),
          const SizedBox(height: 16),

          // 2. Real Longitudinal Chart (only if >= 2 real readings exist)
          _buildRealTrendCardIfAvailable(),

          // 3. Locked Documents Folder (Available Documents stored strictly on-device)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _isFolderUnlocked ? Icons.folder_open_rounded : Icons.folder_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("Available Documents (Locked Folder)", style: AppTypography.h3),
                          Text(
                            _isFolderUnlocked
                                ? "Unlocked on this device • ${_vaultReports.length} document(s)"
                                : "Protected on-device • Unlock to view or upload documents",
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (_isFolderUnlocked) ...[
                      IconButton(
                        icon: const Icon(Icons.lock_outline_rounded, color: AppColors.textSecondary),
                        tooltip: "Lock Folder",
                        onPressed: () => setState(() => _isFolderUnlocked = false),
                      ),
                      const SizedBox(width: 4),
                      Tooltip(
                        message: "Upload Medical Report",
                        child: Material(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _isAnalyzing ? null : _handleAddDocumentTap,
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Icons.add_rounded, color: Colors.white, size: 28),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                if (!_hasFolderPassword)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.enhanced_encryption_outlined, size: 34, color: AppColors.primary),
                        const SizedBox(height: 8),
                        const Text("Set Your Locked Folder Password", style: AppTypography.bodyMedium),
                        const SizedBox(height: 4),
                        const Text(
                          "Your uploaded reports stay on this device inside a password-protected folder.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _showSetFolderPasswordDialog,
                          icon: const Icon(Icons.lock_person_outlined, size: 18),
                          label: const Text("Set Folder Password"),
                        ),
                      ],
                    ),
                  )
                else if (!_isFolderUnlocked)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.lock_rounded, size: 36, color: AppColors.primaryDark),
                        const SizedBox(height: 8),
                        const Text("Documents Folder is Locked", style: AppTypography.bodyMedium),
                        const SizedBox(height: 4),
                        const Text(
                          "Enter your folder password to view or add on-device medical documents.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _showUnlockFolderDialog,
                              icon: const Icon(Icons.lock_open_rounded, size: 18),
                              label: const Text("Unlock Folder"),
                            ),
                            TextButton(
                              onPressed: _showResetFolderPasswordDialog,
                              child: const Text("Forgot Password?"),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else ...[
                  TextField(
                    controller: _vaultSearchCtrl,
                    decoration: InputDecoration(
                      hintText: "Search documents, biomarkers, or tokens...",
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _vaultSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () => _vaultSearchCtrl.clear(),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('All'),
                        _filterChip('Flagged'),
                        ..._reportCategories.map(_filterChip),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_isLoadingReports)
                    const Center(child: CircularProgressIndicator(color: AppColors.primary))
                  else if (filteredReports.isEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _handleAddDocumentTap,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.add_circle_outline_rounded, size: 36, color: AppColors.primary),
                            const SizedBox(height: 8),
                            Text(
                              _vaultReports.isEmpty
                                  ? "No documents yet. Tap + to add a medical report."
                                  : "No documents match your filter.",
                              style: AppTypography.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ..._buildOrganizedReportList(filteredReports),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInterpretedMedicalProfileCard() {
    final entries = _medicalProfileMetrics.values
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return AppCard(
      variant: CardVariant.standard,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.analytics_outlined, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text("Interpreted Medical Profile", style: AppTypography.h3),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  "Synced Anywhere",
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            "Clinical values interpreted from your uploaded reports (accessible from any device on login).",
            style: AppTypography.bodySmall,
          ),
          if (_medicalProfileClassifications.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _medicalProfileClassifications.entries.map((e) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    "${e.key}: ${e.value}",
                    style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          if (entries.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: const Text(
                "No medical profile data yet. Upload your first medical report using + to build your interpreted health profile.",
                style: AppTypography.bodySmall,
                textAlign: TextAlign.center,
              ),
            )
          else
            ...entries.map((m) {
              final status = m['status']?.toString() ?? 'Normal';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m['name']?.toString() ?? '', style: AppTypography.bodyMedium),
                          const SizedBox(height: 2),
                          Text(
                            "Ref: ${m['reference_range'] ?? 'N/A'} • ${m['category'] ?? ''}",
                            style: AppTypography.caption,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(m['value']?.toString() ?? '', style: AppTypography.h3),
                        const SizedBox(height: 4),
                        StatusBadge(status: status),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRealTrendCardIfAvailable() {
    for (final raw in _medicalProfileMetrics.values) {
      final m = Map<String, dynamic>.from(raw as Map);
      final hist = (m['history'] as List<dynamic>? ?? []);
      if (hist.length >= 2) {
        final points = <HealthDataPoint>[];
        for (final h in hist) {
          final hm = Map<String, dynamic>.from(h as Map);
          final valStr = hm['value']?.toString() ?? '';
          final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(valStr);
          final numVal = numMatch != null ? double.tryParse(numMatch.group(1)!) : null;
          if (numVal != null) {
            points.add(HealthDataPoint(
              date: hm['date']?.toString() ?? '',
              value: numVal,
              displayValue: valStr,
              isOutOfRange: (hm['status']?.toString().toLowerCase() ?? 'normal') != 'normal',
            ));
          }
        }
        if (points.length >= 2) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: HealthTrendChart(
                title: "${m['name']} Trend",
                unit: "",
                minReference: 0,
                maxReference: 999,
                referenceRangeLabel: m['reference_range']?.toString() ?? '',
                points: points,
              ),
            ),
          );
        }
      }
    }
    return const SizedBox.shrink();
  }

  Widget _filterChip(String label) {
    final selected = _selectedFilterCategory == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _selectedFilterCategory = label),
        selectedColor: AppColors.surfaceSecondary,
        backgroundColor: AppColors.surfaceSubtle,
        checkmarkColor: AppColors.primaryDark,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        labelStyle: AppTypography.caption.copyWith(
          color: selected ? AppColors.primaryDark : AppColors.textSecondary,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }

  List<Widget> _buildOrganizedReportList(List<MedicalReport> reports) {
    if (_selectedFilterCategory == 'All' && _vaultSearchCtrl.text.trim().isEmpty) {
      final Map<String, List<MedicalReport>> grouped = {};
      for (final r in reports) {
        final key = r.reportType.isNotEmpty ? r.reportType : 'Laboratory Pathology';
        grouped.putIfAbsent(key, () => []).add(r);
      }
      final widgets = <Widget>[];
      grouped.forEach((category, items) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.folder_open_rounded, size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                Text(
                  "$category (${items.length})",
                  style: AppTypography.sectionHeader.copyWith(color: AppColors.primaryDark),
                ),
              ],
            ),
          ),
        );
        for (final r in items) {
          widgets.add(_buildReportListTile(r));
        }
      });
      return widgets;
    }

    return reports.map(_buildReportListTile).toList();
  }

  Widget _buildReportListTile(MedicalReport r) {
    final isSel = r.id == _selectedReport?.id;
    final flaggedCount = r.parameters.where((p) => p.status.toLowerCase() != 'normal').length;
    final dateLabel = r.createdAt.split('T').first;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isSel ? AppColors.surfaceSecondary.withValues(alpha: 0.35) : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isSel ? AppColors.primary : AppColors.border, width: isSel ? 1.5 : 1),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isSel ? AppColors.primary : AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.description_outlined, color: isSel ? Colors.white : AppColors.primary, size: 20),
        ),
        title: Text(r.reportTitle, style: AppTypography.bodyMedium),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("${r.reportType} • $dateLabel", style: AppTypography.caption),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: flaggedCount > 0 ? AppColors.warningLight : AppColors.successLight,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  flaggedCount > 0 ? "$flaggedCount Flagged" : "All Normal",
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: flaggedCount > 0 ? AppColors.warning : AppColors.success,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  "On-Device",
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.primary),
        onTap: () => _openReportDetail(r),
      ),
    );
  }

  // ------------------ Tab 2: AI Assistant (Ambient Intelligence + RAG) ------------------

  Widget _buildAiAssistantTab() {
    return Column(
      children: [
        // Ambient Active Record Context Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: AppColors.surfaceSubtle,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              const Icon(Icons.link_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _selectedReport != null
                      ? "RAG Grounded in: ${_selectedReport!.reportTitle} (${_selectedReport!.filename})"
                      : "Medical Knowledge Base Active (ADLM / Tietz Clinical Standards)",
                  style: AppTypography.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(4), border: Border.all(color: AppColors.border)),
                child: const Text("Non-Diagnostic", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
              )
            ],
          ),
        ),

        // Conversation History Stream
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            children: [
              if (_chatHistory.isEmpty) ...[
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSecondary,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.psychology_outlined, color: AppColors.primaryDark, size: 30),
                        ),
                        const SizedBox(height: 14),
                        const Text("Personal Medical AI Assistant", style: AppTypography.h2),
                        const SizedBox(height: 4),
                        const Text(
                          "RAG-grounded explanations for your lab reports, reference ranges, and specialist guidance.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const Text("Suggested Inquiries", style: AppTypography.sectionHeader),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _promptChip("Book an Appointment", "I want to book an appointment"),
                    _promptChip("Cancel an Appointment", "I wish to cancel my appointment"),
                    _promptChip("Full Report Summary", "Summarize my entire medical report including all values and remarks."),
                    _promptChip("High & Low Values", "Which values in my report are high, low, or out of range and what do they mean?"),
                    _promptChip("Normal Values", "Which values in my report are normal and within reference range?"),
                    _promptChip("Remarks & Notes", "What remarks, notes, or doctor comments are on my report?"),
                    _promptChip("Questions for Doctor", "What questions should I ask my doctor about these results?"),
                    _promptChip("Which specialist should I visit?", "Which specialist doctor should I book an appointment with?"),
                  ],
                ),
              ] else
                ..._chatHistory.map((m) {
                  final isUser = m.role == "user";
                  return Align(
                    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(16),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width >= 840 ? 680 : 520,
                      ),
                      decoration: BoxDecoration(
                        color: isUser ? AppColors.primary : AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: isUser ? AppColors.primary : AppColors.border, width: 1),
                        boxShadow: const [AppColors.subtleShadow],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!isUser) ...[
                            Row(
                              children: [
                                const Icon(Icons.auto_awesome, size: 14, color: AppColors.primary),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    m.sourceEngine ?? "MediSync Clinical Assistant",
                                    style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                          ],
                          Text(
                            m.content,
                            style: AppTypography.body.copyWith(
                              color: isUser ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                          if (!isUser && m.parametersCited.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: m.parametersCited
                                  .map((param) => Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceSecondary,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          "Cited: $param",
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                                        ),
                                      ))
                                  .toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectDoctor) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: m.doctorOptions.map((doc) {
                                return ActionChip(
                                  avatar: const Icon(Icons.medical_services_outlined, size: 15, color: AppColors.primaryDark),
                                  label: Text("${doc.name} • ${doc.specialty}"),
                                  backgroundColor: AppColors.surfaceSubtle,
                                  side: const BorderSide(color: AppColors.border),
                                  onPressed: () => _selectChatDoctor(doc),
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectDate) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ...m.dateOptions.map((d) => ActionChip(
                                      avatar: const Icon(Icons.calendar_today, size: 14, color: AppColors.primaryDark),
                                      label: Text(d),
                                      backgroundColor: AppColors.surfaceSubtle,
                                      side: const BorderSide(color: AppColors.border),
                                      onPressed: () => _selectChatDate(d),
                                    )),
                                ActionChip(
                                  avatar: const Icon(Icons.date_range_rounded, size: 15, color: AppColors.primary),
                                  label: const Text("Pick Custom Date"),
                                  backgroundColor: AppColors.surfaceSecondary,
                                  side: const BorderSide(color: AppColors.primary),
                                  onPressed: () async {
                                    final now = DateTime.now();
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: now,
                                      firstDate: now,
                                      lastDate: now.add(const Duration(days: 90)),
                                    );
                                    if (picked != null && mounted) {
                                      final iso = "${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                                      await _selectChatDate(iso);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectSlot) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: m.slotOptions.map((slot) {
                                final time = slot['time'].toString();
                                final isAvail = slot['available'] == true;
                                return ActionChip(
                                  label: Text(isAvail ? time : "$time (Booked)"),
                                  backgroundColor: isAvail ? AppColors.surfaceSecondary : AppColors.surfaceSubtle,
                                  side: BorderSide(color: isAvail ? AppColors.primary : AppColors.border),
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isAvail ? AppColors.primaryDark : AppColors.textTertiary,
                                    decoration: isAvail ? null : TextDecoration.lineThrough,
                                  ),
                                  onPressed: isAvail ? () => _selectChatSlot(time) : null,
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectCancelAppointment) ...[
                            const SizedBox(height: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: m.appointmentOptions.map((appt) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      alignment: Alignment.centerLeft,
                                      foregroundColor: AppColors.critical,
                                      side: const BorderSide(color: AppColors.criticalBorder),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    ),
                                    icon: const Icon(Icons.cancel_outlined, size: 16),
                                    label: Text("${appt.doctorName} (${appt.doctorSpecialty}) • ${appt.date} at ${appt.time}"),
                                    onPressed: () => _selectChatCancelAppointment(appt),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.recommendedDoctor != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.medical_services_outlined, size: 18, color: AppColors.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.recommendedDoctor!['name']?.toString() ?? 'Recommended Specialist',
                                          style: AppTypography.bodyMedium,
                                        ),
                                        Text(
                                          m.recommendedDoctor!['specialty']?.toString() ?? '',
                                          style: AppTypography.caption,
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      final recId = m.recommendedDoctor!['id']?.toString();
                                      if (recId != null && _doctors.any((d) => d.id == recId)) {
                                        setState(() => _selectedDoctorId = recId);
                                        _loadDoctorSlots(recId, _selectedDate);
                                      }
                                      setState(() => _currentIndex = 2);
                                    },
                                    child: const Text("Book Visit", style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              if (_isChatLoading)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2)),
                        SizedBox(width: 10),
                        Text("Retrieving verified context & analyzing indicators...", style: AppTypography.caption),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Persistent Quick Question Suggestions Strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: const BoxDecoration(
            color: AppColors.surfaceSubtle,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _promptChip("📅 Book Appointment", "I want to book an appointment"),
                _promptChip("❌ Cancel Appointment", "I wish to cancel my appointment"),
                _promptChip("📋 Full Summary", "Summarize my entire medical report including all values and remarks."),
                const SizedBox(width: 8),
                _promptChip("🔴 High & Low Values", "Which values in my report are high or low and what do they mean?"),
                const SizedBox(width: 8),
                _promptChip("🟢 Normal Values", "Which values in my report are within the normal reference range?"),
                const SizedBox(width: 8),
                _promptChip("📝 Remarks & Notes", "What remarks, notes, or doctor comments are on my report?"),
                const SizedBox(width: 8),
                _promptChip("❓ Questions for Doctor", "What questions should I ask my doctor about my report?"),
                const SizedBox(width: 8),
                _promptChip("🩺 Which Doctor?", "Which specialist doctor should I book an appointment with?"),
              ],
            ),
          ),
        ),

        // Input & Voice Action Bar
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  _isVoiceProcessing ? Icons.mic : Icons.mic_none_outlined,
                  color: _isVoiceProcessing ? AppColors.critical : AppColors.primary,
                ),
                tooltip: _isVoiceProcessing ? "Listening..." : "Speak medical question",
                onPressed: _isVoiceProcessing ? null : _listenAndSendVoiceQuery,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _chatMsgCtrl,
                  decoration: InputDecoration(
                    hintText: _isVoiceProcessing
                        ? "Listening... speak now"
                        : "Ask about your lab indicators or doctor appointments...",
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  onSubmitted: _sendChatMessage,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                onPressed: () => _sendChatMessage(_chatMsgCtrl.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _promptChip(String label, String fullQuery) {
    return ActionChip(
      label: Text(label),
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
      labelStyle: AppTypography.caption.copyWith(color: AppColors.textPrimary),
      onPressed: () => _sendChatMessage(fullQuery),
    );
  }

  // ------------------ Tab 3: Doctors & Visits (Layman Search, Filters & Real-Time Slots) ------------------

  List<Doctor> get _filteredDoctors {
    final q = _docSearchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final todayDay = weekdays[now.weekday - 1];
    final todayDate = "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    return _doctors.where((doc) {
      if (_selectedSpecialtyFilter == 'Available Today') {
        final isTodayAvail = doc.availableDays.contains(todayDay) && !doc.offDates.contains(todayDate);
        if (!isTodayAvail) return false;
      } else if (_selectedSpecialtyFilter != 'All') {
        if (doc.specialty != _selectedSpecialtyFilter) return false;
      }

      if (q.isEmpty) return true;
      if (doc.name.toLowerCase().contains(q) ||
          doc.specialty.toLowerCase().contains(q) ||
          doc.hospital.toLowerCase().contains(q)) {
        return true;
      }

      // Layman language matching
      final specLower = doc.specialty.toLowerCase();
      for (final entry in _laymanSpecialtyKeywords.entries) {
        if (specLower.contains(entry.key)) {
          if (entry.value.any((kw) => q.contains(kw) || kw.contains(q))) {
            return true;
          }
        }
      }
      return false;
    }).toList();
  }

  Future<void> _pickAppointmentDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_selectedDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked != null && mounted) {
      final formatted = "${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
      setState(() => _selectedDate = formatted);
      if (_selectedDoctorId != null) {
        await _loadDoctorSlots(_selectedDoctorId!, formatted);
      }
    }
  }

  Future<void> _requestCancellation(Appointment appt) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Request Cancellation", style: AppTypography.h3),
        content: Text(
          "Request cancellation for your appointment with ${appt.doctorName} on ${appt.date} at ${appt.time}?",
          style: AppTypography.bodySmall,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Keep")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.critical),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Request Cancel"),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final ok = await ApiService.updateAppointmentStatus(appt.id, "Cancellation Requested");
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Cancellation requested. Waiting for doctor confirmation."),
          backgroundColor: AppColors.warning,
        ),
      );
      final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
      if (mounted && appts != null) {
        setState(() => _appointments = appts);
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not submit cancellation request."), backgroundColor: AppColors.critical),
      );
    }
  }

  Future<void> _openBookAppointmentPage() async {
    await _refreshDoctorsList();
    if (_selectedDoctorId != null) {
      await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setPageState) {
            final filteredDocs = _filteredDoctors;
            final specialties = <String>{'All', 'Available Today', ..._doctors.map((d) => d.specialty)}.toList();

            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(
                backgroundColor: AppColors.surface,
                elevation: 0,
                title: const Text("Book Appointment", style: AppTypography.h3),
              ),
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Find a Specialist (Name, Specialization, Layman Symptoms + Filters)
                        AppCard(
                          variant: CardVariant.standard,
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.search_rounded, color: AppColors.primary, size: 20),
                                  const SizedBox(width: 8),
                                  const Expanded(child: Text("Find a Specialist", style: AppTypography.h3)),
                                  IconButton(
                                    icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.primary),
                                    tooltip: "Refresh doctors",
                                    onPressed: () async {
                                      await _refreshDoctorsList();
                                      setPageState(() {});
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                "Search by doctor name, specialization, or symptoms (e.g. heart, sugar, thyroid, breathing, skin):",
                                style: AppTypography.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _docSearchCtrl,
                                onChanged: (_) => setPageState(() {}),
                                decoration: InputDecoration(
                                  hintText: "Try 'chest pain', 'sugar', 'Cardiology', or doctor name...",
                                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                                  suffixIcon: _docSearchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear_rounded, size: 18),
                                          onPressed: () {
                                            _docSearchCtrl.clear();
                                            setPageState(() {});
                                          },
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: specialties.map((spec) {
                                    final sel = _selectedSpecialtyFilter == spec;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: FilterChip(
                                        label: Text(spec),
                                        selected: sel,
                                        onSelected: (_) {
                                          setState(() => _selectedSpecialtyFilter = spec);
                                          setPageState(() {});
                                        },
                                        selectedColor: AppColors.surfaceSecondary,
                                        backgroundColor: AppColors.surfaceSubtle,
                                        checkmarkColor: AppColors.primaryDark,
                                        side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
                                        labelStyle: AppTypography.caption.copyWith(
                                          color: sel ? AppColors.primaryDark : AppColors.textSecondary,
                                          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (filteredDocs.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Text("No doctors match your search or filter.", style: AppTypography.bodySmall),
                                )
                              else
                                ...filteredDocs.map((doc) {
                                  final isPaired = _pairings.any((p) => p.doctorId == doc.id);
                                  final isSelected = _selectedDoctorId == doc.id;
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.surfaceSecondary.withValues(alpha: 0.35) : AppColors.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: isSelected ? AppColors.primary : AppColors.border, width: isSelected ? 1.5 : 1),
                                    ),
                                    child: InkWell(
                                      onTap: () async {
                                        setState(() => _selectedDoctorId = doc.id);
                                        setPageState(() {});
                                        await _loadDoctorSlots(doc.id, _selectedDate);
                                        setPageState(() {});
                                      },
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: AppColors.surfaceSecondary,
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: const Icon(Icons.medical_services_outlined, color: AppColors.primaryDark, size: 20),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(doc.name, style: AppTypography.bodyMedium),
                                                Text("${doc.specialty} • ${doc.qualification}", style: AppTypography.bodySmall),
                                                Text(
                                                  "${doc.availableDays.join(', ')} • ${doc.availableTime}",
                                                  style: AppTypography.caption.copyWith(fontSize: 10, color: AppColors.primaryDark),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isPaired)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                              decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                                              child: const Text("Paired", style: TextStyle(color: AppColors.primaryDark, fontSize: 11, fontWeight: FontWeight.bold)),
                                            )
                                          else
                                            OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              ),
                                              onPressed: () async {
                                                await _pairWithDoctor(doc);
                                                setPageState(() {});
                                              },
                                              child: const Text("Pair"),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Real-Time Slot Booking Card
                        AppCard(
                          variant: CardVariant.standard,
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.calendar_month_outlined, color: AppColors.primary, size: 20),
                                  SizedBox(width: 8),
                                  Text("Select Date & Live Time Slot", style: AppTypography.h3),
                                ],
                              ),
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                initialValue: _doctors.any((d) => d.id == _selectedDoctorId) ? _selectedDoctorId : null,
                                decoration: const InputDecoration(labelText: "Selected Physician"),
                                items: _doctors
                                    .map((d) => DropdownMenuItem(value: d.id, child: Text("${d.name} (${d.specialty})")))
                                    .toList(),
                                onChanged: (val) async {
                                  if (val != null) {
                                    setState(() => _selectedDoctorId = val);
                                    setPageState(() {});
                                    await _loadDoctorSlots(val, _selectedDate);
                                    setPageState(() {});
                                  }
                                },
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        await _pickAppointmentDate();
                                        setPageState(() {});
                                      },
                                      icon: const Icon(Icons.date_range_rounded, size: 18),
                                      label: Text("Date: $_selectedDate"),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.sync_rounded, color: AppColors.primary),
                                    tooltip: "Refresh live slots",
                                    onPressed: _selectedDoctorId == null
                                        ? null
                                        : () async {
                                            await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
                                            setPageState(() {});
                                          },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Text("Available Time Slots", style: AppTypography.sectionHeader),
                              const SizedBox(height: 8),
                              if (_isLoadingSlots)
                                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: AppColors.primary)))
                              else if (!_slotsAvailable && _doctorSlots.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.warningLight,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.warningBorder),
                                  ),
                                  child: Text(
                                    _slotsReason ?? "Doctor is unavailable on $_selectedDate",
                                    style: AppTypography.bodySmall.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _doctorSlots.map((slot) {
                                    final time = slot['time'].toString();
                                    final isAvail = slot['available'] == true;
                                    final isSel = _selectedTime == time && isAvail;
                                    return ChoiceChip(
                                      label: Text(isAvail ? time : "$time (Booked)"),
                                      selected: isSel,
                                      onSelected: isAvail
                                          ? (_) {
                                              setState(() => _selectedTime = time);
                                              setPageState(() {});
                                            }
                                          : null,
                                      selectedColor: AppColors.primary,
                                      disabledColor: AppColors.surfaceSubtle,
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: !isAvail
                                            ? AppColors.textTertiary
                                            : (isSel ? Colors.white : AppColors.textPrimary),
                                        decoration: isAvail ? null : TextDecoration.lineThrough,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: _reasonCtrl,
                                decoration: const InputDecoration(labelText: "Consultation Reason / Clinical Symptoms"),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _tokenCtrl,
                                decoration: const InputDecoration(labelText: "Attached Medical Vault Token (Optional)"),
                              ),
                              const SizedBox(height: 16),
                              Builder(
                                builder: (_) {
                                  final hasSameDayActive = _appointments.any((a) =>
                                      a.doctorId == _selectedDoctorId &&
                                      a.date == _selectedDate &&
                                      a.status != 'Cancelled');
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (hasSameDayActive) ...[
                                        Container(
                                          padding: const EdgeInsets.all(12),
                                          margin: const EdgeInsets.only(bottom: 12),
                                          decoration: BoxDecoration(
                                            color: AppColors.warningLight,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: AppColors.warningBorder),
                                          ),
                                          child: Text(
                                            "You already have an active appointment with this doctor on $_selectedDate. Only one active appointment per doctor per day is allowed.",
                                            style: AppTypography.caption.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ],
                                      ElevatedButton(
                                        onPressed: (!hasSameDayActive && !_isBooking && _selectedTime != null && _selectedDoctorId != null)
                                            ? () async {
                                                setPageState(() {});
                                                await _bookAppointment();
                                                if (ctx.mounted) {
                                                  setPageState(() {});
                                                  Navigator.pop(ctx);
                                                }
                                              }
                                            : null,
                                        child: Center(
                                          child: _isBooking
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                                )
                                              : const Text("Confirm Consultation Appointment"),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDoctorsAndVisitsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Doctors Header + Prominent Book Appointment Button
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.medical_services_outlined, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Doctors & Appointments", style: AppTypography.h3),
                      SizedBox(height: 2),
                      Text("View your scheduled visits or book a new consultation", style: AppTypography.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _openBookAppointmentPage,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: const Text("Book Appointment"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Scheduled Clinical Appointments (Primary View)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Your Scheduled Appointments", style: AppTypography.h3),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.primary),
                      tooltip: "Refresh appointments",
                      onPressed: () async {
                        final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
                        if (mounted && appts != null) {
                          setState(() => _appointments = appts);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_appointments.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.event_available_outlined, size: 32, color: AppColors.primary),
                        const SizedBox(height: 8),
                        const Text(
                          "No appointments scheduled yet.",
                          style: AppTypography.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          "Tap 'Book Appointment' above to search specialists and reserve a live slot.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _openBookAppointmentPage,
                          icon: const Icon(Icons.calendar_month_outlined, size: 16),
                          label: const Text("Book Appointment"),
                        ),
                      ],
                    ),
                  )
                else
                  ..._appointments.map((a) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.doctorName, style: AppTypography.bodyMedium),
                                  const SizedBox(height: 2),
                                  Text("${a.doctorSpecialty} • ${a.date} at ${a.time}", style: AppTypography.bodySmall),
                                  if (a.reason.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text("Reason: ${a.reason}", style: AppTypography.caption),
                                    ),
                                  if (a.reportToken != null && a.reportToken!.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text("Linked Chart Pass: ${a.reportToken}", style: AppTypography.caption.copyWith(color: AppColors.primary)),
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: a.status == 'Cancelled'
                                        ? AppColors.criticalLight
                                        : (a.status == 'Cancellation Requested' ? AppColors.warningLight : AppColors.surfaceSecondary),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    a.status,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                      color: a.status == 'Cancelled'
                                          ? AppColors.critical
                                          : (a.status == 'Cancellation Requested' ? AppColors.warning : AppColors.primaryDark),
                                    ),
                                  ),
                                ),
                                if (a.status != 'Cancelled' && a.status != 'Completed' && a.status != 'Cancellation Requested') ...[
                                  const SizedBox(height: 6),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      foregroundColor: AppColors.critical,
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    ),
                                    onPressed: () => _requestCancellation(a),
                                    child: const Text("Request Cancel", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      )),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Paired Doctors Summary
          if (_pairings.isNotEmpty)
            AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Your Paired Physicians", style: AppTypography.h3),
                  const SizedBox(height: 10),
                  ..._pairings.map((p) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.handshake_outlined, size: 18, color: AppColors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.doctorName, style: AppTypography.bodyMedium),
                                  Text(p.specialty, style: AppTypography.caption),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                              child: Text(p.status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                            ),
                          ],
                        ),
                      )),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------ Tab 4: Hospital Client (Layer 3) ------------------

  Widget _buildHospitalClientTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Paired Hospital Profile Card
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.apartment_rounded, color: AppColors.primaryDark, size: 26),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_pairedHospital?.name ?? "MediSync Metro Health City", style: AppTypography.h2),
                            const Text("Verified Institutional Healthcare Client", style: AppTypography.caption),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                      child: const Text("Paired Hub", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.primaryDark)),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Text(
                  "Patient Medical Record Number (MRN): ${_hospitalPairings.isNotEmpty ? _hospitalPairings.first.mrn : 'MRN-78219'}",
                  style: AppTypography.h3.copyWith(color: AppColors.primaryDark),
                ),
                const SizedBox(height: 4),
                const Text(
                  "Official pathology, radiology, and discharge documentation issued by this hospital are synchronized into your Centralized Vault.",
                  style: AppTypography.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Clinical Departments
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Hospital Clinical Services & Facilities", style: AppTypography.h3),
                const SizedBox(height: 12),
                ...(_pairedHospital?.departments ?? [
                  "Comprehensive Diagnostics & Laboratory",
                  "Cardiovascular Institute",
                  "Endocrine & Metabolic Clinic",
                  "Pulmonary & Respiratory Care",
                  "Internal Medicine & Acute Care"
                ]).map((dept) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(child: Text(dept, style: AppTypography.bodyMedium)),
                        ],
                      ),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Hospital Assistance & Emergency Contact
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Hospital Contact & Patient Support", style: AppTypography.h3),
                const SizedBox(height: 8),
                Text("Inpatient Helpline: ${_pairedHospital?.phone ?? '+1 (800) 555-0100'}", style: AppTypography.bodyMedium),
                const SizedBox(height: 2),
                Text("Address: ${_pairedHospital?.address ?? '100 Healthcare Boulevard, Metro District'}", style: AppTypography.bodySmall),
                const SizedBox(height: 10),
                const Text(
                  "Reports delivered directly by hospital pathology are accessible anytime in your Centralized Medical Vault tab.",
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
