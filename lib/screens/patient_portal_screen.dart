import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../services/local_report_processor.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/health_trend_chart.dart';
import 'report_detail_screen.dart';

class _ChatEntry {
  final String role;
  final String content;
  final List<String> parametersCited;
  final Map<String, dynamic>? recommendedDoctor;
  final String? sourceEngine;

  _ChatEntry({
    required this.role,
    required this.content,
    this.parametersCited = const [],
    this.recommendedDoctor,
    this.sourceEngine,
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

  // Vault Organization & On-Device Upload
  String _selectedFilterCategory = 'All';
  String _selectedUploadCategory = 'Laboratory Pathology';
  final _vaultSearchCtrl = TextEditingController();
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
  final _patientNameCtrl = TextEditingController(text: ApiService.currentUser?.name ?? "Sarah Connor");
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
    _slotPollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_currentIndex == 2 && _selectedDoctorId != null && mounted) {
        _loadDoctorSlots(_selectedDoctorId!, _selectedDate, silent: true);
        _refreshDoctorsList();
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
    if (!mounted) return;
    setState(() {
      _doctors = docs;
      if (docs.isNotEmpty && (_selectedDoctorId == null || !docs.any((d) => d.id == _selectedDoctorId))) {
        _selectedDoctorId = docs.first.id;
      }
    });
  }

  Future<void> _loadAllPatientData() async {
    setState(() => _isLoadingReports = true);
    final patient = _patientNameCtrl.text.trim();

    final serverReports = await ApiService.getReports(patientName: patient);
    final docs = await ApiService.getDoctors();
    final pairs = await ApiService.getPairings(patientName: patient);
    final appts = await ApiService.getAppointments(patientName: patient);
    final hosps = await ApiService.getHospitals();
    final hospPairs = await ApiService.getHospitalPairings(patientName: patient);

    if (!mounted) return;
    setState(() {
      // Preserve any on-device reports already in memory alongside synced records
      final onDevice = _vaultReports.where((r) => r.isOnDeviceOnly).toList();
      _vaultReports = [...onDevice, ...serverReports.where((sr) => !onDevice.any((od) => od.id == sr.id))];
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
    setState(() {
      _isLoadingSlots = false;
      if (res != null) {
        _slotsAvailable = res['available'] == true;
        _slotsReason = res['reason']?.toString();
        _doctorSlots = (res['slots'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (_selectedTime == null ||
            !_doctorSlots.any((s) => s['time'] == _selectedTime && s['available'] == true)) {
          final firstAvail = _doctorSlots.where((s) => s['available'] == true).toList();
          _selectedTime = firstAvail.isNotEmpty ? firstAvail.first['time']?.toString() : null;
        }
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

      // 100% On-Device Processing — raw file is NEVER uploaded to any server or cloud
      final report = LocalReportProcessor.processFileOnDevice(
        bytes: bytes,
        filename: file.name,
        patientName: _patientNameCtrl.text.trim(),
        reportType: _selectedUploadCategory,
      );

      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _selectedReport = report;
        _tokenCtrl.text = report.token;
        _vaultReports.insert(0, report);
      });
      if (widget.onReportLoaded != null) widget.onReportLoaded!(report);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Processed '${file.name}' locally on-device (no cloud upload)"),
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

  Future<void> _generateSampleReport(String sampleType) async {
    setState(() => _isAnalyzing = true);
    final report = LocalReportProcessor.generateSampleOnDevice(
      sampleType: sampleType,
      patientName: _patientNameCtrl.text.trim(),
    );

    setState(() {
      _isAnalyzing = false;
      _selectedReport = report;
      _tokenCtrl.text = report.token;
      _vaultReports.insert(0, report);
    });
    if (widget.onReportLoaded != null) widget.onReportLoaded!(report);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Loaded ${sampleType.toUpperCase()} panel on-device"),
        backgroundColor: AppColors.primary,
      ),
    );
    _openReportDetail(report);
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
    final target = _vaultReports.where((r) => r.id == id).toList();
    if (target.isNotEmpty && !target.first.isOnDeviceOnly) {
      await ApiService.deleteReport(id);
    }
    if (!mounted) return;
    setState(() {
      _vaultReports.removeWhere((r) => r.id == id);
      if (_selectedReport?.id == id) {
        _selectedReport = _vaultReports.isNotEmpty ? _vaultReports.first : null;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Document removed from vault.")),
    );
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
    if (_selectedDoctorId == null || _selectedTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select an available time slot first"), backgroundColor: AppColors.warning),
      );
      return;
    }

    final result = await ApiService.bookAppointment(
      patientName: _patientNameCtrl.text.trim(),
      patientPhone: _phoneCtrl.text.trim(),
      doctorId: _selectedDoctorId!,
      date: _selectedDate,
      time: _selectedTime!,
      reason: _reasonCtrl.text.trim(),
      hospitalId: _pairedHospital?.id,
      reportToken: _tokenCtrl.text.trim().isNotEmpty ? _tokenCtrl.text.trim() : null,
    );

    if (!mounted) return;
    if (result['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Appointment confirmed! Slot reserved."), backgroundColor: AppColors.primary),
      );
      final appts = await ApiService.getAppointments(patientName: _patientNameCtrl.text.trim());
      if (!mounted) return;
      setState(() => _appointments = appts);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['detail']?.toString() ?? "Slot is no longer available"),
          backgroundColor: AppColors.critical,
        ),
      );
    }
    await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
  }

  Future<void> _sendChatMessage(String text) async {
    if (text.trim().isEmpty) return;
    final userMsg = text.trim();
    _chatMsgCtrl.clear();

    setState(() {
      _chatHistory.add(_ChatEntry(role: "user", content: userMsg));
      _isChatLoading = true;
    });

    // If grounding in an on-device report, append parameter context text only (never raw file)
    String queryForRag = userMsg;
    if (_selectedReport != null && _selectedReport!.isOnDeviceOnly && _selectedReport!.parameters.isNotEmpty) {
      final summaryContext = _selectedReport!.parameters
          .map((p) => "${p.name}: ${p.value} (${p.status}, ref ${p.referenceRange})")
          .join("; ");
      queryForRag = "$userMsg\\n[On-Device Report Context: $summaryContext]";
    }

    final historyPayload = _chatHistory
        .map((e) => {"role": e.role, "content": e.content})
        .toList();

    final res = await ApiService.sendChatMessage(
      message: queryForRag,
      reportId: (_selectedReport != null && !_selectedReport!.isOnDeviceOnly) ? _selectedReport!.id : null,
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

  Future<void> _runVoiceQuery(String query) async {
    setState(() {
      _isVoiceProcessing = true;
      _chatHistory.add(_ChatEntry(role: "user", content: query));
    });
    final res = await ApiService.askVoiceQuery(
      query,
      reportId: (_selectedReport != null && !_selectedReport!.isOnDeviceOnly) ? _selectedReport!.id : null,
    );
    if (!mounted) return;
    if (res != null && (res['reply'] != null || res['spoken_summary'] != null)) {
      final reply = (res['reply'] ?? res['spoken_summary']).toString();
      setState(() {
        _isVoiceProcessing = false;
        _chatHistory.add(_ChatEntry(
          role: "assistant",
          content: reply,
          sourceEngine: "MediSync Voice Pipeline",
        ));
      });
    } else {
      setState(() => _isVoiceProcessing = false);
      _chatHistory.removeLast();
      await _sendChatMessage(query);
    }
  }

  void _showUploadSheet() {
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
                "Documents are analyzed and stored 100% locally on your device — never uploaded to any server or cloud.",
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _selectedUploadCategory,
                decoration: const InputDecoration(
                  labelText: "Document Category",
                  prefixIcon: Icon(Icons.folder_outlined, size: 18),
                ),
                items: _reportCategories
                    .map((cat) => DropdownMenuItem(value: cat, child: Text(cat, style: AppTypography.body)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _selectedUploadCategory = v);
                    setModalState(() {});
                  }
                },
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _uploadMedicalReport();
                },
                icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                label: const Text("Select PDF, Image, or Text File"),
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              const Text("Quick Sample Panels (Processed Locally)", style: AppTypography.caption),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _sampleChip("cbc", "CBC", Icons.water_drop_outlined, closeModalCtx: ctx),
                  _sampleChip("lipid", "Lipid", Icons.favorite_border_rounded, closeModalCtx: ctx),
                  _sampleChip("metabolic", "Metabolic", Icons.science_outlined, closeModalCtx: ctx),
                  _sampleChip("thyroid", "Thyroid", Icons.biotech_outlined, closeModalCtx: ctx),
                  _sampleChip("liver", "Liver", Icons.medical_services_outlined, closeModalCtx: ctx),
                  _sampleChip("kidney", "Kidney", Icons.healing_outlined, closeModalCtx: ctx),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: _currentIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _isAnalyzing ? null : _showUploadSheet,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded, size: 26),
              label: const Text("Upload", style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildVaultTab(),
          _buildAiAssistantTab(),
          _buildDoctorsAndVisitsTab(),
          _buildHospitalClientTab(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (i) {
          setState(() => _currentIndex = i);
          if (i == 2) {
            _refreshDoctorsList();
            if (_selectedDoctorId != null) {
              _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
            }
          }
        },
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

  // ------------------ Tab 1: Centralized Medical Vault (Layer 1) ------------------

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
          r.reportType.toLowerCase().contains(query) ||
          r.source.toLowerCase().contains(query);
      final matchesParam = r.parameters.any((p) => p.name.toLowerCase().contains(query));
      return matchesMeta || matchesParam;
    }).toList();
  }

  Widget _buildVaultTab() {
    final filteredReports = _filteredVaultReports;
    final mrn = ApiService.currentUser?.mrn ?? "MRN-78219";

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
                  child: const Icon(Icons.lock_outline_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Personal Medical Vault", style: AppTypography.h3),
                      const SizedBox(height: 2),
                      Text(
                        "${_patientNameCtrl.text} • $mrn • On-Device Private",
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
                    "${_vaultReports.length} Docs",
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
                    Text("Processing medical document locally on-device...", style: AppTypography.bodySmall),
                  ],
                ),
              ),
            ),

          // Available Documents Section (with big obvious + button)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Available Documents", style: AppTypography.h3),
                          SizedBox(height: 2),
                          Text("Tap any document to open summary, biomarkers & preview", style: AppTypography.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Tooltip(
                      message: "Upload Medical Report",
                      child: Material(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _isAnalyzing ? null : _showUploadSheet,
                          child: const SizedBox(
                            width: 48,
                            height: 48,
                            child: Icon(Icons.add_rounded, color: Colors.white, size: 30),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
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
                    onTap: _showUploadSheet,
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
                                ? "No documents yet. Tap + to add a medical report (processed 100% on-device)."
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
            ),
          ),
          const SizedBox(height: 16),

          // Longitudinal Health Trend Visualizer
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text("Longitudinal Health Biomarkers", style: AppTypography.h3),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        "30-Day Trend",
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const HealthTrendChart(
                  title: "Hemoglobin (Blood Oxygenation)",
                  unit: "g/dL",
                  minReference: 12.0,
                  maxReference: 15.5,
                  referenceRangeLabel: "12.0 - 15.5 g/dL",
                  points: [
                    HealthDataPoint(date: "Oct 12", value: 13.2, displayValue: "13.2"),
                    HealthDataPoint(date: "Oct 28", value: 12.6, displayValue: "12.6"),
                    HealthDataPoint(date: "Nov 08", value: 12.1, displayValue: "12.1"),
                    HealthDataPoint(date: "Nov 15", value: 11.4, displayValue: "11.4", isOutOfRange: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
              if (r.isOnDeviceOnly)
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

  Widget _sampleChip(String type, String label, IconData icon, {BuildContext? closeModalCtx}) {
    return ActionChip(
      avatar: Icon(icon, size: 15, color: AppColors.primaryDark),
      label: Text(label),
      backgroundColor: AppColors.surfaceSubtle,
      side: const BorderSide(color: AppColors.border, width: 1),
      labelStyle: AppTypography.caption.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      onPressed: () {
        if (closeModalCtx != null) Navigator.pop(closeModalCtx);
        _generateSampleReport(type);
      },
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
                      ? "RAG Grounded in: ${_selectedReport!.reportTitle} (${_selectedReport!.token})"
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
                    _promptChip("Explain my hemoglobin and RBC values", "What is my hemoglobin level and what does it mean?"),
                    _promptChip("What does elevated TSH indicate?", "Why is my TSH level above standard reference range?"),
                    _promptChip("Explain my kidney biomarkers", "Explain my serum creatinine and eGFR values"),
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
                      constraints: const BoxConstraints(maxWidth: 520),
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
                tooltip: "Voice medical inquiry",
                onPressed: () => _runVoiceQuery("Explain my latest laboratory findings in simple non-diagnostic terms."),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _chatMsgCtrl,
                  decoration: const InputDecoration(
                    hintText: "Ask about your lab indicators or doctor appointments...",
                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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

  Widget _buildDoctorsAndVisitsTab() {
    final filteredDocs = _filteredDoctors;
    final specialties = <String>{'All', 'Available Today', ..._doctors.map((d) => d.specialty)}.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Search & Filter Doctors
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
                      onPressed: _refreshDoctorsList,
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
                  decoration: InputDecoration(
                    hintText: "Try 'chest pain', 'sugar', 'Cardiology', or doctor name...",
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _docSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () => _docSearchCtrl.clear(),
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
                          onSelected: (_) => setState(() => _selectedSpecialtyFilter = spec),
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
                        onTap: () {
                          setState(() => _selectedDoctorId = doc.id);
                          _loadDoctorSlots(doc.id, _selectedDate);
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
                                onPressed: () => _pairWithDoctor(doc),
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
                    Text("Book Appointment (Live Slots)", style: AppTypography.h3),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _doctors.any((d) => d.id == _selectedDoctorId) ? _selectedDoctorId : null,
                  decoration: const InputDecoration(labelText: "Selected Physician"),
                  items: _doctors
                      .map((d) => DropdownMenuItem(value: d.id, child: Text("${d.name} (${d.specialty})")))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedDoctorId = val);
                      _loadDoctorSlots(val, _selectedDate);
                    }
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickAppointmentDate,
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
                          : () => _loadDoctorSlots(_selectedDoctorId!, _selectedDate),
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
                        onSelected: isAvail ? (_) => setState(() => _selectedTime = time) : null,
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
                ElevatedButton(
                  onPressed: (_selectedTime != null && _selectedDoctorId != null) ? _bookAppointment : null,
                  child: const Center(child: Text("Confirm Consultation Appointment")),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Appointments History
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Scheduled Clinical Appointments", style: AppTypography.h3),
                const SizedBox(height: 12),
                if (_appointments.isEmpty)
                  const Text("No active appointments scheduled.", style: AppTypography.bodySmall)
                else
                  ..._appointments.map((a) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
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
                                  Text("${a.doctorSpecialty} • ${a.date} at ${a.time}", style: AppTypography.bodySmall),
                                  if (a.reportToken != null)
                                    Text("Linked Chart Pass: ${a.reportToken}", style: AppTypography.caption.copyWith(color: AppColors.primary)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                              child: Text(a.status, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.primaryDark)),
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
