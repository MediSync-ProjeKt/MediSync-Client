import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/metric_tile.dart';
import '../shared/widgets/responsive_two_column_grid.dart';
import 'qr_scanner_screen.dart';

class DoctorPortalScreen extends StatefulWidget {
  final MedicalReport? initialReport;
  final VoidCallback? onLogout;
  final int initialTabIndex;
  final bool useExternalSideNav;

  const DoctorPortalScreen({
    super.key,
    this.initialReport,
    this.onLogout,
    this.initialTabIndex = 0,
    this.useExternalSideNav = false,
  });

  @override
  State<DoctorPortalScreen> createState() => _DoctorPortalScreenState();
}

class _DoctorPortalScreenState extends State<DoctorPortalScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final _tokenCtrl = TextEditingController();
  late final TextEditingController _docNameCtrl;
  final _notesCtrl = TextEditingController();
  final _prescriptionCtrl = TextEditingController();

  MedicalReport? _patientReport;
  String? _sharedScope; // 'appointment_share' | 'single_report'
  String? _sharedAppointmentId;
  String? _sharedPatientName;
  List<MedicalReport> _sharedReports = [];
  Map<String, dynamic>? _sharedMedicalProfile;
  bool _isLoading = false;
  bool _isSavingNotes = false;
  bool _isFinishingConsultation = false;
  List<Appointment> _doctorAppointments = [];
  List<Pairing> _pairedPatients = [];

  // Doctor Schedule Management
  Doctor? _currentDoctor;
  List<String> _availableDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
  String _availableTime = "09:00 AM - 04:00 PM";
  final List<String> _offDates = [];
  final _newOffDateCtrl = TextEditingController();
  bool _isSavingSchedule = false;

  final List<String> _allWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  Timer? _queuePollTimer;
  String? _resolvedDoctorId;
  bool _isRefreshingQueue = false;
  bool _isAppForeground = true;
  String? _queueError;

  String get _activeDoctorId =>
      _resolvedDoctorId ?? ApiService.currentUser?.doctorId ?? "doc_1";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialTabIndex;
    _docNameCtrl = TextEditingController(text: ApiService.currentUser?.name ?? "Dr. Sarah Jenkins");
    if (widget.initialReport != null) {
      _patientReport = widget.initialReport;
      _tokenCtrl.text = widget.initialReport!.token;
    }
    _loadDoctorData();
    _queuePollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && _isAppForeground) {
        _refreshQueueOnly();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _isAppForeground = resumed;
    if (resumed && mounted) {
      _refreshQueueOnly();
    }
  }

  Future<void> _refreshQueueOnly() async {
    if (_isRefreshingQueue || !_isAppForeground) return;
    _isRefreshingQueue = true;
    final appts = await ApiService.getAppointmentsOrNull(doctorId: _activeDoctorId);
    _isRefreshingQueue = false;
    if (!mounted || appts == null) return;

    final changed = appts.length != _doctorAppointments.length ||
        appts.asMap().entries.any((e) =>
            e.value.id != _doctorAppointments[e.key].id ||
            e.value.status != _doctorAppointments[e.key].status);
    if (changed) {
      setState(() => _doctorAppointments = appts);
    }
  }

  @override
  void didUpdateWidget(covariant DoctorPortalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != oldWidget.initialTabIndex) {
      setState(() => _currentIndex = widget.initialTabIndex);
      if (widget.initialTabIndex == 1 || widget.initialTabIndex == 2) {
        _loadDoctorData();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _queuePollTimer?.cancel();
    _tokenCtrl.dispose();
    _docNameCtrl.dispose();
    _notesCtrl.dispose();
    _prescriptionCtrl.dispose();
    _newOffDateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDoctorData() async {
    final docs = await ApiService.getDoctors();
    final user = ApiService.currentUser;
    String docId = user?.doctorId ?? "";

    Doctor? currentDoc;
    if (docs.isNotEmpty) {
      if (docId.isNotEmpty && docs.any((d) => d.id == docId)) {
        currentDoc = docs.firstWhere((d) => d.id == docId);
      } else if (user != null) {
        final byEmailOrName = docs.where((d) =>
            (d.email.isNotEmpty && d.email.toLowerCase() == user.email.toLowerCase()) ||
            d.name.toLowerCase() == user.name.toLowerCase());
        if (byEmailOrName.isNotEmpty) {
          currentDoc = byEmailOrName.first;
          docId = currentDoc.id;
        }
      }
      currentDoc ??= docs.first;
      if (docId.isEmpty) docId = currentDoc.id;
    }
    if (docId.isEmpty) docId = "doc_1";
    _resolvedDoctorId = docId;

    final apptsRes = await ApiService.getAppointmentsResult(doctorId: docId);
    final pairs = await ApiService.getPairings(doctorId: docId);

    if (!mounted) return;
    setState(() {
      _currentDoctor = currentDoc;
      if (currentDoc != null) {
        _availableDays = List.from(currentDoc.availableDays);
        _availableTime = currentDoc.availableTime;
        _offDates
          ..clear()
          ..addAll(currentDoc.offDates);
      }
      _queueError = apptsRes.error;
      if (apptsRes.isOk && apptsRes.data != null) {
        _doctorAppointments = apptsRes.data!;
      }
      _pairedPatients = pairs;
    });
  }

  Future<void> _fetchReport() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) return;

    setState(() => _isLoading = true);

    if (token.contains('.') || token.startsWith('medisync://share')) {
      final res = await ApiService.redeemShareToken(token);
      if (!mounted) return;
      if (!res.isOk || res.data == null) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.error ?? "Invalid or unauthorized share pass"),
            backgroundColor: AppColors.critical,
          ),
        );
        return;
      }
      final data = res.data!;
      final scope = data['scope']?.toString();
      if (scope == 'appointment_share') {
        final rawReports = (data['reports'] as List<dynamic>? ?? []);
        final parsedReports = rawReports
            .map((r) => MedicalReport.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();
        setState(() {
          _isLoading = false;
          _sharedScope = scope;
          _sharedAppointmentId = data['appointment_id']?.toString();
          _sharedPatientName = data['patient_name']?.toString();
          _sharedMedicalProfile = data['medical_profile'] != null
              ? Map<String, dynamic>.from(data['medical_profile'] as Map)
              : null;
          _sharedReports = parsedReports;
          _patientReport = parsedReports.isNotEmpty ? parsedReports.first : null;
        });
        return;
      } else if (scope == 'single_report' && data['report'] != null) {
        final single = MedicalReport.fromJson(Map<String, dynamic>.from(data['report'] as Map));
        setState(() {
          _isLoading = false;
          _sharedScope = scope;
          _sharedAppointmentId = null;
          _sharedPatientName = data['patient_name']?.toString();
          _sharedMedicalProfile = null;
          _sharedReports = [];
          _patientReport = single;
        });
        return;
      }
    }

    final report = await ApiService.getReportByToken(token);
    setState(() {
      _isLoading = false;
      _sharedScope = null;
      _sharedAppointmentId = null;
      _sharedPatientName = null;
      _sharedMedicalProfile = null;
      _sharedReports = [];
      _patientReport = report;
    });

    if (report == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("No medical record located with this access token"), backgroundColor: AppColors.critical),
      );
    }
  }

  Future<void> _saveNotes() async {
    if (_patientReport == null || _notesCtrl.text.trim().isEmpty) return;

    String? apptId = _sharedAppointmentId;
    if (apptId == null || apptId.isEmpty) {
      if (_doctorAppointments.isEmpty) {
        final fetched = await ApiService.getAppointmentsOrNull(doctorId: _activeDoctorId);
        if (fetched != null && mounted) {
          _doctorAppointments = fetched;
        }
      }
      final targetPatient = (_sharedPatientName ?? _patientReport?.patientName ?? '').trim().toLowerCase();
      if (targetPatient.isNotEmpty) {
        for (final a in _doctorAppointments) {
          if (a.statusEnum.isActive && a.patientName.trim().toLowerCase() == targetPatient) {
            apptId = a.id;
            break;
          }
        }
      }
    }

    setState(() => _isSavingNotes = true);
    final currentReport = _patientReport!;
    final success = await ApiService.addDoctorNotes(
      currentReport.id,
      _docNameCtrl.text.trim(),
      _notesCtrl.text.trim(),
      prescription: _prescriptionCtrl.text.trim(),
      appointmentId: apptId,
    );
    setState(() => _isSavingNotes = false);

    if (success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Clinical consultation note & Rx attached to patient chart"),
          backgroundColor: AppColors.primary,
        ),
      );
      _notesCtrl.clear();
      _prescriptionCtrl.clear();
      final refreshed = await ApiService.getReportByToken(
        currentReport.token.isNotEmpty ? currentReport.token : currentReport.id,
      );
      if (refreshed != null && mounted) {
        setState(() {
          _patientReport = refreshed;
          final idx = _sharedReports.indexWhere((r) => r.id == refreshed.id);
          if (idx != -1) {
            _sharedReports[idx] = refreshed;
          }
        });
      }
    }
  }

  Future<void> _finishConsultation() async {
    if (_isFinishingConsultation) return;
    setState(() => _isFinishingConsultation = true);

    if (_notesCtrl.text.trim().isNotEmpty && _patientReport != null) {
      await _saveNotes();
    }

    // Refresh appointments to ensure we have the latest active appointment for this patient
    final latest = await ApiService.getAppointmentsOrNull(doctorId: _activeDoctorId);
    if (latest != null && mounted) {
      setState(() => _doctorAppointments = latest);
    }

    final targetPatient = (_sharedPatientName ?? _patientReport?.patientName ?? '').trim().toLowerCase();
    Appointment? targetAppt;

    if (_sharedAppointmentId != null && _sharedAppointmentId!.isNotEmpty) {
      for (final a in _doctorAppointments) {
        if (a.id == _sharedAppointmentId && a.statusEnum.isActive) {
          targetAppt = a;
          break;
        }
      }
    }
    if (targetAppt == null && targetPatient.isNotEmpty) {
      for (final a in _doctorAppointments) {
        if (a.statusEnum.isActive && a.patientName.trim().toLowerCase() == targetPatient) {
          targetAppt = a;
          break;
        }
      }
    }

    if (targetAppt == null) {
      if (mounted) {
        setState(() => _isFinishingConsultation = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("No active scheduled appointment found to finish for this patient."),
            backgroundColor: AppColors.warning,
          ),
        );
      }
      return;
    }

    final ok = await ApiService.updateAppointmentStatus(targetAppt.id, 'Completed');
    if (ok) {
      await _loadDoctorData();
    }
    if (!mounted) return;
    setState(() => _isFinishingConsultation = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? "Consultation finished! Visit moved to Past Appointments."
              : "Could not mark consultation as completed.",
        ),
        backgroundColor: ok ? AppColors.success : AppColors.critical,
      ),
    );
  }

  Future<void> _updateStatus(String apptId, String newStatus) async {
    final success = await ApiService.updateAppointmentStatus(apptId, newStatus);
    if (success) {
      _loadDoctorData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Appointment marked as $newStatus"), backgroundColor: AppColors.primary),
      );
    }
  }

  Future<void> _saveSchedule() async {
    setState(() => _isSavingSchedule = true);
    final success = await ApiService.updateDoctorSchedule(
      _activeDoctorId,
      availableDays: _availableDays,
      availableTime: _availableTime,
      offDates: _offDates,
    );
    setState(() => _isSavingSchedule = false);

    if (!mounted) return;
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Schedule & availability preferences updated!"), backgroundColor: AppColors.primary),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Updated local schedule configuration"), backgroundColor: AppColors.primary),
      );
    }
  }

  void _toggleDay(String day) {
    setState(() {
      if (_availableDays.contains(day)) {
        if (_availableDays.length > 1) {
          _availableDays.remove(day);
        }
      } else {
        _availableDays.add(day);
      }
    });
  }

  void _addOffDate() {
    final text = _newOffDateCtrl.text.trim();
    if (text.isNotEmpty && !_offDates.contains(text)) {
      setState(() {
        _offDates.add(text);
        _newOffDateCtrl.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cancelReqCount = _doctorAppointments.where((a) => a.status == 'Cancellation Requested').length;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 840;
    final isExtended = screenWidth >= 1120;

    void onTabSelected(int i) {
      setState(() => _currentIndex = i);
      if (i == 1 || i == 2) _loadDoctorData();
    }

    final tabsBody = IndexedStack(
      index: _currentIndex,
      children: [
        _buildChartTab(),
        _buildQueueTab(),
        _buildScheduleTab(),
      ],
    );

    final apptIcon = cancelReqCount > 0
        ? Badge(
            label: Text("$cancelReqCount"),
            backgroundColor: AppColors.critical,
            child: const Icon(Icons.event_note_outlined),
          )
        : const Icon(Icons.event_note_outlined);

    return Scaffold(
      backgroundColor: AppColors.background,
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
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.qr_code_scanner_outlined),
                      selectedIcon: Icon(Icons.qr_code_scanner_rounded),
                      label: Text("Receive Data"),
                    ),
                    NavigationRailDestination(
                      icon: apptIcon,
                      selectedIcon: apptIcon,
                      label: const Text("Appointments"),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.calendar_month_outlined),
                      selectedIcon: Icon(Icons.calendar_month_rounded),
                      label: Text("Schedule"),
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
              items: [
                const BottomNavigationBarItem(icon: Icon(Icons.qr_code_scanner_outlined), label: "Receive Data"),
                BottomNavigationBarItem(
                  icon: apptIcon,
                  label: "Appointments",
                ),
                const BottomNavigationBarItem(icon: Icon(Icons.calendar_month_outlined), label: "Schedule"),
              ],
            ),
    );
  }

  // ------------------ Tab 1: Receive Medical Data via QR / Token ------------------

  Widget _buildChartTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Doctor ID Header Banner
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primaryDark,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.badge_outlined, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_docNameCtrl.text, style: AppTypography.h3),
                      const Text(
                        "Cardiology Specialist • MediSync Metro Health City • License #MD-48192",
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (widget.onLogout != null)
                  IconButton(
                    icon: const Icon(Icons.logout_rounded, size: 20, color: AppColors.primaryDark),
                    tooltip: "Sign Out",
                    onPressed: widget.onLogout,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Token / QR Scan Card
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 22),
                    SizedBox(width: 8),
                    Expanded(child: Text("Receive Patient Medical Data", style: AppTypography.h3)),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  "Paste or enter a patient's 15-minute JWT QR pass (or report token) to securely load shared records:",
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 340,
                      child: TextField(
                        controller: _tokenCtrl,
                        decoration: const InputDecoration(
                          hintText: "Paste JWT QR pass or Token (e.g. TK-C7CA9F)",
                          prefixIcon: Icon(Icons.qr_code_scanner, size: 18),
                        ),
                        onSubmitted: (_) => _fetchReport(),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final scanned = await Navigator.of(context).push<String>(
                          MaterialPageRoute(builder: (_) => const QrScannerScreen()),
                        );
                        if (!mounted) return;
                        if (scanned != null && scanned.trim().isNotEmpty) {
                          _tokenCtrl.text = scanned.trim();
                          _fetchReport();
                        }
                      },
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                      label: const Text("Scan QR"),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final clip = await Clipboard.getData(Clipboard.kTextPlain);
                        final text = clip?.text?.trim() ?? '';
                        if (text.isNotEmpty) {
                          _tokenCtrl.text = text;
                          _fetchReport();
                        }
                      },
                      icon: const Icon(Icons.content_paste_rounded, size: 16),
                      label: const Text("Paste Pass"),
                    ),
                    ElevatedButton.icon(
                      onPressed: _fetchReport,
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: const Text("Decrypt & Access"),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  "Only a patient's 15-minute QR/JWT pass or explicit report token grants access to medical data.",
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_sharedScope == 'appointment_share') ...[
            AppCard(
              variant: CardVariant.sage,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, color: AppColors.primaryDark, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Shared Appointment Data: ${_sharedPatientName ?? 'Patient'}",
                          style: AppTypography.h3,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                        child: const Text(
                          "15-Min Pass",
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ),
                    ],
                  ),
                  if (_sharedMedicalProfile != null &&
                      (_sharedMedicalProfile!['metrics'] is Map) &&
                      (_sharedMedicalProfile!['metrics'] as Map).isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text("Interpreted Patient Biomarkers:", style: AppTypography.caption),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: (_sharedMedicalProfile!['metrics'] as Map).values.map((m) {
                        final entry = Map<String, dynamic>.from(m as Map);
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            "${entry['name']}: ${entry['value']} (${entry['status'] ?? 'Normal'})",
                            style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  if (_sharedReports.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      "${_sharedReports.length} shared report(s) — select one to inspect:",
                      style: AppTypography.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _sharedReports.map((r) {
                        final isSel = _patientReport?.id == r.id;
                        return ChoiceChip(
                          label: Text(r.reportTitle),
                          selected: isSel,
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            color: isSel ? Colors.white : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => setState(() => _patientReport = r),
                        );
                      }).toList(),
                    ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text("No uploaded reports on server yet for this patient.", style: AppTypography.bodySmall),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          if (_isLoading)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.primary))),

          if (!_isLoading && _patientReport != null) ...[
            // Patient details & parameters
            AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_patientReport!.patientName, style: AppTypography.h2),
                          const SizedBox(height: 2),
                          Text("Report: ${_patientReport!.reportTitle} • ${_patientReport!.source}", style: AppTypography.bodySmall),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _patientReport!.token,
                          style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  const Text("Observed Clinical Biomarkers", style: AppTypography.sectionHeader),
                  const SizedBox(height: 12),
                  ..._patientReport!.parameters.map((p) => MetricTile(parameter: p)),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Attending Physician Consultation Notes & Rx
            AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Physician Consultation Notes & Digital Rx", style: AppTypography.h3),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _docNameCtrl,
                    decoration: const InputDecoration(labelText: "Attending Physician Name"),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: "Clinical Findings & Diagnostic Impressions"),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _prescriptionCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: "Rx: Prescription, Dosage & Follow-Up Directions",
                      hintText: "e.g. Iron supplementation 325mg daily with Vitamin C; repeat CBC in 8 weeks",
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _isSavingNotes ? null : _saveNotes,
                    child: Center(
                      child: Text(_isSavingNotes ? "Signing & Synchronizing..." : "Sign & Synchronize to Patient Vault"),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _isFinishingConsultation ? null : _finishConsultation,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.success,
                      side: const BorderSide(color: AppColors.successBorder),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.task_alt_rounded, size: 18),
                    label: Center(
                      child: Text(
                        _isFinishingConsultation ? "Finishing Visit..." : "Mark Visit as Finished",
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const Divider(height: 32),
                  const Text("Clinical Consultation Audit Trail", style: AppTypography.sectionHeader),
                  const SizedBox(height: 10),
                  if (_patientReport!.doctorNotes.isEmpty)
                    const Text("No prior physician notes recorded on this report.", style: AppTypography.bodySmall)
                  else
                    ..._patientReport!.doctorNotes.map((n) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(n.doctorName, style: AppTypography.bodyMedium),
                                  Text(n.createdAt.split('T').first, style: AppTypography.caption),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(n.notes, style: AppTypography.body),
                              if (n.prescription.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(Icons.medication_outlined, size: 14, color: AppColors.primary),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        "Rx: ${n.prescription}",
                                        style: AppTypography.bodySmall.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primaryDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        )),
                ],
              ),
            ),
          ]
        ],
      ),
    );
  }

  // ------------------ Tab 2: Appointments Queue ------------------

  Widget _buildQueueTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      children: [
        AppCard(
          variant: CardVariant.sage,
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.event_note_outlined, color: AppColors.primaryDark, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Appointments Queue", style: AppTypography.h3),
                    Text(
                      "${_currentDoctor?.name ?? _docNameCtrl.text} • ${_doctorAppointments.length} appointment(s)",
                      style: AppTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: AppColors.primaryDark),
                tooltip: "Refresh queue",
                onPressed: _loadDoctorData,
              ),
            ],
          ),
        ),
        if (_doctorAppointments.isNotEmpty && _doctorAppointments.any((a) => a.status == 'Cancellation Requested'))
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.warning, width: 1.5),
            ),
            child: Row(
              children: [
                const Icon(Icons.notification_important_rounded, color: AppColors.warning, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "Action Required: ${_doctorAppointments.where((a) => a.status == 'Cancellation Requested').length} patient cancellation request(s) need your review.",
                    style: AppTypography.bodySmall.copyWith(color: AppColors.warning, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        if (_queueError != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.criticalLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.criticalBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.critical),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _queueError!,
                    style: AppTypography.bodySmall.copyWith(color: AppColors.critical),
                  ),
                ),
                TextButton(
                  onPressed: _loadDoctorData,
                  child: const Text("Retry"),
                ),
              ],
            ),
          ),
        if (_doctorAppointments.isEmpty && _queueError == null)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(24),
            child: const Text(
              "No appointments booked yet for your profile. New patient bookings will appear here automatically.",
              style: AppTypography.bodySmall,
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          () {
            final activeQueue = [
              ..._doctorAppointments.where((a) => a.status == 'Cancellation Requested'),
              ..._doctorAppointments.where((a) => a.status != 'Cancellation Requested' && a.statusEnum.isActive),
            ];
            final pastQueue = _doctorAppointments.where((a) => !a.statusEnum.isActive).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (activeQueue.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      "Active & Upcoming (${activeQueue.length})",
                      style: AppTypography.sectionHeader,
                    ),
                  ),
                  ResponsiveTwoColumnGrid(
                    children: activeQueue.map(_buildDoctorAppointmentCard).toList(),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: Text("No active upcoming appointments.", style: AppTypography.bodySmall),
                  ),
                if (pastQueue.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      "Past Appointments (${pastQueue.length})",
                      style: AppTypography.sectionHeader.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                  ResponsiveTwoColumnGrid(
                    children: pastQueue.map(_buildDoctorAppointmentCard).toList(),
                  ),
                ],
              ],
            );
          }(),
        ],
      ],
    );
  }

  Widget _buildDoctorAppointmentCard(Appointment a) {
            final isCancelReq = a.status == 'Cancellation Requested';
            final isCancelled = a.status == 'Cancelled';
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isCancelReq
                    ? AppColors.warningLight.withValues(alpha: 0.45)
                    : (isCancelled ? AppColors.surfaceSubtle : AppColors.surface),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isCancelReq ? AppColors.warning : AppColors.border,
                  width: isCancelReq ? 1.8 : 1,
                ),
                boxShadow: const [AppColors.subtleShadow],
              ),
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isCancelReq) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.criticalLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.criticalBorder),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.critical),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          "PATIENT REQUESTED CANCELLATION — ACTION REQUIRED",
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.critical),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(a.patientName, style: AppTypography.h3),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: isCancelReq
                          ? AppColors.warningLight
                          : (isCancelled ? AppColors.criticalLight : AppColors.surfaceSecondary),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      a.status,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                        color: isCancelReq
                            ? AppColors.warning
                            : (isCancelled ? AppColors.critical : AppColors.primaryDark),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.calendar_today, size: 12, color: AppColors.textSecondary),
                  const SizedBox(width: 4),
                  Text("${a.date} at ${a.time} • Phone: ${a.patientPhone}", style: AppTypography.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              Text("Reason: \"${a.reason}\"", style: AppTypography.body),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (a.status == 'Completed')
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.successLight,
                        border: Border.all(color: AppColors.successBorder),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.success),
                          SizedBox(width: 6),
                          Text(
                            "Visit Finished • Status Locked",
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success),
                          ),
                        ],
                      ),
                    ),
                  if (a.status != 'Cancelled' && a.status != 'Completed')
                    PopupMenuButton<String>(
                    onSelected: (val) => _updateStatus(a.id, val),
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: "Confirmed", child: Text("Set Confirmed")),
                      const PopupMenuItem(value: "In Consultation", child: Text("Start Consultation")),
                      const PopupMenuItem(value: "Completed", child: Text("Mark Completed")),
                      const PopupMenuItem(
                        value: "Cancelled",
                        child: Text("Cancel Appointment", style: TextStyle(color: AppColors.critical)),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(8),
                        color: AppColors.surfaceSubtle,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("Status Action", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                          Icon(Icons.arrow_drop_down, size: 16, color: AppColors.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  if (a.status != 'Cancelled' && a.status != 'Completed')
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: AppColors.critical,
                        side: const BorderSide(color: AppColors.criticalBorder),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      onPressed: () => _updateStatus(a.id, "Cancelled"),
                      icon: const Icon(Icons.cancel_outlined, size: 14),
                      label: Text(
                        a.status == 'Cancellation Requested' ? "Approve Cancel" : "Cancel",
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              )
            ],
          ),
        );
  }

  // ------------------ Tab 3: Manage Schedule & Availability ------------------

  Widget _buildScheduleTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Weekly Schedule Configuration Card
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule_rounded, color: AppColors.primary, size: 22),
                    const SizedBox(width: 8),
                    const Text("Weekly Availability & Working Days", style: AppTypography.h3),
                    if (_currentDoctor != null) ...[
                      const Spacer(),
                      Text(
                        _currentDoctor!.name,
                        style: AppTypography.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  "Select the days you are available for patient consultations. ${_pairedPatients.isNotEmpty ? '${_pairedPatients.length} paired patient(s).' : ''} Days not selected are marked as OFF:",
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _allWeekdays.map((day) {
                    final isAvailable = _availableDays.contains(day);
                    return FilterChip(
                      label: Text(day),
                      selected: isAvailable,
                      selectedColor: AppColors.surfaceSecondary,
                      backgroundColor: AppColors.surfaceSubtle,
                      checkmarkColor: AppColors.primaryDark,
                      labelStyle: TextStyle(
                        color: isAvailable ? AppColors.primaryDark : AppColors.textSecondary,
                        fontWeight: isAvailable ? FontWeight.bold : FontWeight.normal,
                      ),
                      side: BorderSide(color: isAvailable ? AppColors.primary : AppColors.border),
                      onSelected: (_) => _toggleDay(day),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                const Text("Consultation Hours:", style: AppTypography.sectionHeader),
                const SizedBox(height: 8),
                TextField(
                  controller: TextEditingController(text: _availableTime),
                  decoration: const InputDecoration(
                    labelText: "Daily Hours",
                    hintText: "e.g. 09:00 AM - 04:00 PM",
                    prefixIcon: Icon(Icons.access_time_rounded, size: 18),
                  ),
                  onChanged: (val) => _availableTime = val,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Vacation & Days Off Management Card
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.event_busy_rounded, color: AppColors.critical, size: 22),
                    SizedBox(width: 8),
                    Text("Mark Specific Days OFF / Leave", style: AppTypography.h3),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  "Prevent patients from booking appointments on specific dates (e.g. conferences, leave):",
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _newOffDateCtrl,
                        decoration: const InputDecoration(
                          hintText: "YYYY-MM-DD e.g. 2026-11-29",
                          prefixIcon: Icon(Icons.calendar_today, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.critical),
                      onPressed: _addOffDate,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text("Mark OFF"),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_offDates.isEmpty)
                  const Text("No specific days marked off. You are available according to your weekly schedule.", style: AppTypography.bodySmall)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _offDates.map((date) => Chip(
                          backgroundColor: AppColors.criticalLight,
                          side: const BorderSide(color: AppColors.criticalBorder),
                          label: Text("OFF: $date", style: const TextStyle(color: AppColors.critical, fontWeight: FontWeight.bold, fontSize: 12)),
                          deleteIcon: const Icon(Icons.close, size: 16, color: AppColors.critical),
                          onDeleted: () {
                            setState(() => _offDates.remove(date));
                          },
                        )).toList(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Save Schedule Button
          ElevatedButton(
            onPressed: _isSavingSchedule ? null : _saveSchedule,
            child: Center(
              child: Text(_isSavingSchedule ? "Updating Schedule..." : "Save Schedule & Availability"),
            ),
          ),
        ],
      ),
    );
  }
}
