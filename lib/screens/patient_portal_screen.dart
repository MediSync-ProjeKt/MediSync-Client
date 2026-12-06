import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../models/doctor_directory_model.dart';
import '../services/doctor_directory_service.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/clinical_disclaimer.dart';
import '../shared/widgets/health_trend_chart.dart';
import '../shared/widgets/metric_tile.dart';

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

class _PatientPortalScreenState extends State<PatientPortalScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<MedicalReport> _vaultReports = [];
  MedicalReport? _selectedReport;
  bool _isLoadingReports = false;
  bool _isAnalyzing = false;

  // Vault Organization & Upload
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

  // Doctors & Appointments
  List<Doctor> _doctors = [];
  List<Pairing> _pairings = [];
  // Doctor Directory
  late final DoctorDirectoryService _doctorDirectoryService;
  List<DoctorDirectoryProfile> _directorySearchResults = [];
  bool _isSearchingDirectory = false;
  bool _hasSearchedDirectory = false;
  String? _directorySearchError;
  String _selectedDirectorySpecialty = 'All Specialties';
  String _selectedDirectoryHospital = 'All Hospitals';
  List<Appointment> _appointments = [];
  String? _selectedDoctorId;
  final _patientNameCtrl = TextEditingController(text: ApiService.currentUser?.name ?? "Sarah Connor");
  final _phoneCtrl = TextEditingController(
    text: (ApiService.currentUser?.phone.isNotEmpty ?? false) ? ApiService.currentUser!.phone : "+1 (555) 019-2834",
  );
  final _reasonCtrl = TextEditingController(text: "Cardiovascular and metabolic review");
  final _tokenCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now().add(const Duration(days: 1));
  String? _selectedTime;
  List<String> _availableSlots = [];
  bool _isLoadingSlots = false;
  final _doctorSearchCtrl = TextEditingController();
  String _selectedSpecialty = 'All';

  // Hospital Layer 3
  List<HospitalPairing> _hospitalPairings = [];
  Hospital? _pairedHospital;
  // Only doctors with an active patient pairing.
  List<Doctor> get _pairedDoctors {
    final activeDoctorIds = _pairings
        .where((pairing) => pairing.status.toLowerCase() == 'active')
        .map((pairing) => pairing.doctorId)
        .toSet();

    return _doctors
        .where((doctor) => activeDoctorIds.contains(doctor.id))
        .toList();
  }

  // AI Chat & Voice
  final _chatMsgCtrl = TextEditingController();
  final List<_ChatEntry> _chatHistory = [];
  bool _isChatLoading = false;
  bool _isVoiceProcessing = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this, initialIndex: widget.initialTabIndex);
    _vaultSearchCtrl.addListener(() => setState(() {}));
    _doctorDirectoryService = DoctorDirectoryService(
      baseUrl: ApiService.baseUrl,
      sessionToken: ApiService.sessionToken ?? '',
    );
    _loadAllPatientData();
  }

  bool _selectedDoctorIdIsPaired(Set<String> pairedDoctorIds) {
    return _selectedDoctorId != null &&
        pairedDoctorIds.contains(_selectedDoctorId);
  }

  @override
  void didUpdateWidget(covariant PatientPortalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != oldWidget.initialTabIndex &&
        widget.initialTabIndex != _tabController.index) {
      _tabController.animateTo(widget.initialTabIndex);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _vaultSearchCtrl.dispose();
    _patientNameCtrl.dispose();
    _phoneCtrl.dispose();
    _reasonCtrl.dispose();
    _tokenCtrl.dispose();
    _doctorSearchCtrl.dispose();
    _chatMsgCtrl.dispose();
    _doctorDirectoryService.close();
    super.dispose();
  }

  Future<void> _loadAllPatientData() async {
    setState(() => _isLoadingReports = true);
    final patient = _patientNameCtrl.text.trim();

    final reports = await ApiService.getReports(patientName: patient);
    final docs = await ApiService.getDoctors();
    final pairs = await ApiService.getPairings(patientName: patient);
    final appts = await ApiService.getAppointments(patientName: patient);
    final hosps = await ApiService.getHospitals();
    final hospPairs = await ApiService.getHospitalPairings(patientName: patient);

    setState(() {
      _vaultReports = reports;
      if (reports.isNotEmpty && _selectedReport == null) {
        _selectedReport = reports.first;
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

      final activePairedDoctorIds = pairs
          .where((pairing) => pairing.status.toLowerCase() == 'active')
          .map((pairing) => pairing.doctorId)
          .toSet();

      final pairedDoctorList = docs
          .where((doctor) => activePairedDoctorIds.contains(doctor.id))
          .toList();

      if (!_selectedDoctorIdIsPaired(activePairedDoctorIds)) {
        _selectedDoctorId =
            pairedDoctorList.isNotEmpty ? pairedDoctorList.first.id : null;
      }

      _isLoadingReports = false;
    });
  }

  Future<void> _uploadMedicalReport() async {
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Select Medical Report (PDF, Image, or Text)',
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'txt'],
      );
      if (picked.isEmpty) return;

      final file = picked.first;
      setState(() => _isAnalyzing = true);
      final bytes = await file.xFile.readAsBytes();

      final report = await ApiService.uploadReportBytes(
        bytes,
        file.name,
        _patientNameCtrl.text.trim(),
        reportType: _selectedUploadCategory,
      );

      setState(() => _isAnalyzing = false);

      if (report != null) {
        setState(() {
          _selectedReport = report;
          _tokenCtrl.text = report.token;
          _vaultReports.insert(0, report);
        });
        if (widget.onReportLoaded != null) widget.onReportLoaded!(report);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Uploaded & analyzed '${file.name}' into $_selectedUploadCategory"),
            backgroundColor: AppColors.primary,
          ),
        );
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Could not upload report. Ensure the MediSync backend is running."),
            backgroundColor: AppColors.critical,
          ),
        );
      }
    } catch (e) {
      setState(() => _isAnalyzing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("File selection failed: $e"),
          backgroundColor: AppColors.critical,
        ),
      );
    }
  }

  Future<void> _generateSampleReport(String sampleType) async {
    setState(() => _isAnalyzing = true);
    final report = await ApiService.loadSampleReport(
      sampleType,
      patientName: _patientNameCtrl.text.trim(),
    );

    setState(() => _isAnalyzing = false);

    if (report != null) {
      setState(() {
        _selectedReport = report;
        _tokenCtrl.text = report.token;
        _vaultReports.insert(0, report);
      });
      if (widget.onReportLoaded != null) widget.onReportLoaded!(report);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Ingested ${sampleType.toUpperCase()} test into Centralized Vault"),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _deleteReport(String id) async {
    final success = await ApiService.deleteReport(id);
    if (success) {
      setState(() {
        _vaultReports.removeWhere((r) => r.id == id);
        if (_selectedReport?.id == id) {
          _selectedReport = _vaultReports.isNotEmpty ? _vaultReports.first : null;
        }
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Report archived from vault.")),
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
      setState(() {
        _pairings = pairs;
        _selectedDoctorId = doc.id;
      });
      await _loadAvailableSlots();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Paired with ${doc.name}"),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _unpairWithDoctor(Doctor doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Unpair Doctor"),
        content: Text("Are you sure you want to unpair from ${doc.name}?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Unpair"),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final pairs = await ApiService.getPairings(
      patientName: _patientNameCtrl.text.trim(),
    );

    Pairing? pairingToRemove;

    for (final pairing in pairs) {
      if (pairing.doctorId == doc.id &&
          pairing.status.toLowerCase() == "active") {
        pairingToRemove = pairing;
        break;
      }
    }

    if (pairingToRemove == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Active pairing not found")),
      );
      return;
    }

    final success = await ApiService.unpairDoctor(pairingToRemove.id);

    if (!mounted) return;

    if (success) {
      final updatedPairs = await ApiService.getPairings(
        patientName: _patientNameCtrl.text.trim(),
      );

      if (!mounted) return;

      setState(() {
        _pairings = updatedPairs;
        if (_selectedDoctorId == doc.id) {
          _selectedDoctorId = null;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Unpaired from ${doc.name}")),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not unpair. Please try again.")),
      );
    }
  }

  Future<void> _searchDirectoryDoctors() async {
    final query = _doctorSearchCtrl.text.trim();
    final hasSpecialtyFilter =
        _selectedDirectorySpecialty != 'All Specialties';
    final hasHospitalFilter =
        _selectedDirectoryHospital != 'All Hospitals';

    if (query.isEmpty && !hasSpecialtyFilter && !hasHospitalFilter) {
      setState(() {
        _directorySearchResults = [];
        _hasSearchedDirectory = false;
        _directorySearchError = null;
      });
      return;
    }

    setState(() {
      _isSearchingDirectory = true;
      _hasSearchedDirectory = true;
      _directorySearchError = null;
    });

    try {
      final results = await _doctorDirectoryService.searchDoctors(
        query: query,
        specialty: _selectedDirectorySpecialty == 'All Specialties'
            ? null
            : _selectedDirectorySpecialty,
        hospitalId: _selectedDirectoryHospital == 'All Hospitals'
            ? null
            : const {
                'MediSync Metro Health City': 'hosp_1',
                'Apex University Medical Center': 'hosp_2',
              }[_selectedDirectoryHospital],
      );

      if (!mounted) return;

      setState(() {
        _directorySearchResults = results;
        _isSearchingDirectory = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _directorySearchResults = [];
        _isSearchingDirectory = false;
        _directorySearchError =
            error.toString().replaceFirst('Exception: ', '');
      });
    }
  }
  
Widget _buildDoctorDirectoryCard() {
  const specialties = [
    'All Specialties',
    'Cardiology',
    'Dermatology',
    'Endocrinology',
    'ENT',
    'Gastroenterology',
    'General Surgery',
    'Gynecology',
    'Nephrology',
    'Neurology',
    'Neurosurgery',
    'Oncology',
    'Ophthalmology',
    'Orthopedics',
    'Pediatrics',
    'Plastic Surgery',
    'Psychiatry',
    'Urology',
  ];

  const hospitals = {
    'All Hospitals': null,
    'MediSync Metro Health City': 'hosp_1',
    'Apex University Medical Center': 'hosp_2',
  };

  final pairedDoctors = _doctors.where((doctor) {
    return _pairings.any(
      (pairing) =>
          pairing.doctorId == doctor.id &&
          pairing.status.toLowerCase() == 'active',
    );
  }).toList();

  Widget searchControls(bool compact) {
    final searchField = TextField(
      controller: _doctorSearchCtrl,
      decoration: InputDecoration(
        hintText: 'Search doctors or specialties',
        prefixIcon: const Icon(Icons.search),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );

    final specialtyField = DropdownButtonFormField<String>(
      initialValue: _selectedDirectorySpecialty,
      isExpanded: true,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
      ),
      items: specialties.map((value) {
        return DropdownMenuItem(
          value: value,
          child: Text(value, overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: (value) {
        setState(() {
          _selectedDirectorySpecialty = value ?? 'All Specialties';
        });
      },
    );

    final hospitalField = DropdownButtonFormField<String>(
      initialValue: _selectedDirectoryHospital,
      isExpanded: true,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
      ),
      items: hospitals.keys.map((value) {
        return DropdownMenuItem(
          value: value,
          child: Text(value, overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: (value) {
        setState(() {
          _selectedDirectoryHospital = value ?? 'All Hospitals';
        });
      },
    );

    final searchButton = SizedBox(
      height: 56,
      child: ElevatedButton.icon(
        onPressed:
            _isSearchingDirectory ? null : _searchDirectoryDoctors,
        icon: _isSearchingDirectory
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.search),
        label: const Text('Search'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          searchField,
          const SizedBox(height: 10),
          specialtyField,
          const SizedBox(height: 10),
          hospitalField,
          const SizedBox(height: 10),
          searchButton,
        ],
      );
    }

    return Row(
      children: [
        Expanded(flex: 3, child: searchField),
        const SizedBox(width: 16),
        Expanded(flex: 1, child: specialtyField),
        const SizedBox(width: 16),
        Expanded(flex: 1, child: hospitalField),
        const SizedBox(width: 16),
        searchButton,
      ],
    );
  }

  return AppCard(
    variant: CardVariant.standard,
    padding: const EdgeInsets.all(28),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 850;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.medical_services_outlined,
                  color: AppColors.primary,
                  size: 38,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Clinical Specialists',
                        style: AppTypography.h2,
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Search for doctors or specialists to find and pair '
                        'with a clinical specialist for ongoing care.',
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 36),

            searchControls(compact),

            if (_directorySearchError != null) ...[
              const SizedBox(height: 12),
              Text(
                _directorySearchError!,
                style: const TextStyle(color: AppColors.critical),
              ),
            ],

            if (_hasSearchedDirectory) ...[
              const SizedBox(height: 22),
              Text('Search Results', style: AppTypography.h3),
              const SizedBox(height: 12),

              if (_isSearchingDirectory)
                const Center(child: CircularProgressIndicator())
              else if (_directorySearchResults.isEmpty)
                const Text(
                  'No specialists found. Try another name or specialty.',
                  style: AppTypography.bodySmall,
                )
              else
                ..._directorySearchResults.map((profile) {
                  final matchingDoctor = _doctors
                      .where((doctor) => doctor.id == profile.id)
                      .firstOrNull;

                  final isPaired = pairedDoctors.any(
                    (doctor) => doctor.id == profile.id,
                  );

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.medical_services_outlined,
                          color: AppColors.primary,
                          size: 28,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.name,
                                style: AppTypography.bodyMedium,
                              ),
                              Text(
                                '${profile.specialty} • ${profile.qualification}',
                                style: AppTypography.bodySmall,
                              ),
                              Text(
                                profile.hospital,
                                style: AppTypography.caption,
                              ),
                            ],
                          ),
                        ),
                        if (isPaired)
                          const Text('Paired')
                        else if (profile.canPair &&
                            matchingDoctor != null)
                          OutlinedButton(
                            onPressed: () =>
                                _pairWithDoctor(matchingDoctor),
                            child: const Text('Pair'),
                          )
                        else
                          const Text(
                            'Not yet connected',
                            style: AppTypography.caption,
                          ),
                      ],
                    ),
                  );
                }),
            ],

            const SizedBox(height: 30),
            const Divider(),
            const SizedBox(height: 30),

            Row(
              children: [
                const Icon(
                  Icons.link,
                  color: AppColors.primary,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Text(
                  'Paired Clinical Specialists',
                  style: AppTypography.h2,
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Doctors who can access your Centralized Medical Vault.',
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: 28),

            if (pairedDoctors.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 32,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTinted,
                  border: Border.all(
                    color: AppColors.surfaceSecondary,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.person_search_outlined,
                      size: 64,
                      color: AppColors.primaryDark,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'No paired clinical Specialists yet',
                      style: AppTypography.h3,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Search for a doctor above and click “Pair” '
                      'to add them to your care team.',
                      style: AppTypography.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              ...pairedDoctors.map((doctor) {
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  leading: const Icon(
                    Icons.medical_services_outlined,
                    color: AppColors.primary,
                    size: 28,
                  ),
                  title: Text(doctor.name),
                  subtitle: Text(
                    '${doctor.specialty} • ${doctor.hospital}',
                  ),
                  trailing: OutlinedButton(
                    onPressed: () => _unpairWithDoctor(doctor),
                    child: const Text('Unpair'),
                  ),
                );
              }),
          ],
        );
      },
    ),
  );
}


         

  String get _bookingDateString => "${_selectedDate.year.toString().padLeft(4, '0')}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}";

  Future<void> _loadAvailableSlots() async {
    if (_selectedDoctorId == null) {
      setState(() { _availableSlots = []; _selectedTime = null; });
      return;
    }
    setState(() { _isLoadingSlots = true; _selectedTime = null; });
    final slots = await ApiService.getDoctorAvailability(_selectedDoctorId!, _bookingDateString);
    if (!mounted) return;
    setState(() { _availableSlots = slots; _isLoadingSlots = false; });
  }

  Future<void> _bookAppointment() async {
    if (_selectedDoctorId == null || _selectedTime == null || _reasonCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Choose a doctor, date, available time and consultation reason.")));
      return;
    }
    final success = await ApiService.bookAppointment(
      patientName: _patientNameCtrl.text.trim(),
      patientPhone: _phoneCtrl.text.trim(),
      doctorId: _selectedDoctorId!,
      date: _bookingDateString,
      time: _selectedTime ?? '',
      reason: _reasonCtrl.text.trim(),
      hospitalId: _pairedHospital?.id,
      reportToken: _tokenCtrl.text.trim().isNotEmpty ? _tokenCtrl.text.trim() : null,
    );

    if (success) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Consultation confirmed with attending physician"), backgroundColor: AppColors.primary),
      );
      final appts = await ApiService.getAppointments(patientName: _patientNameCtrl.text.trim());
      setState(() => _appointments = appts);
      await _loadAvailableSlots();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("That slot is no longer available. Please choose another time.")));
      await _loadAvailableSlots();
    }
  }

  Future<void> _cancelAppointment(Appointment appointment) async {
    final ok = await ApiService.updateAppointmentStatus(appointment.id, 'Cancelled');
    if (!mounted) return;
    if (ok) {
      final updated = await ApiService.getAppointments(patientName: _patientNameCtrl.text.trim());
      setState(() => _appointments = updated);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Appointment cancelled.")));
      await _loadAvailableSlots();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Unable to cancel this appointment.")));
    }
  }

  Future<void> _sendChatMessage(String text) async {
    if (text.trim().isEmpty) return;
    final userMsg = text.trim();
    _chatMsgCtrl.clear();

    setState(() {
      _chatHistory.add(_ChatEntry(role: "user", content: userMsg));
      _isChatLoading = true;
    });

    final historyPayload = _chatHistory
        .map((e) => {"role": e.role, "content": e.content})
        .toList();

    final res = await ApiService.sendChatMessage(
      message: userMsg,
      reportId: _selectedReport?.id,
      history: historyPayload,
    );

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
    final res = await ApiService.askVoiceQuery(query, reportId: _selectedReport?.id);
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
      // Fallback to RAG chat if voice endpoint is unavailable
      _chatHistory.removeLast();
      await _sendChatMessage(query);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Serene, minimal tab navigation
        Container(
          color: AppColors.surface,
          child: TabBar(
            controller: _tabController,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.primary,
            indicatorWeight: 2.5,
            tabs: const [
              Tab(icon: Icon(Icons.folder_shared_outlined, size: 18), text: "Central Vault"),
              Tab(icon: Icon(Icons.psychology_outlined, size: 18), text: "AI Assistant"),
              Tab(icon: Icon(Icons.event_available_outlined, size: 18), text: "Doctors & Visits"),
              Tab(icon: Icon(Icons.apartment_outlined, size: 18), text: "Hospital Client"),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildVaultTab(),
              _buildAiAssistantTab(),
              _buildDoctorsAndVisitsTab(),
              _buildHospitalClientTab(),
            ],
          ),
        ),
      ],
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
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
                      const Text("Personal Medical Records Vault", style: AppTypography.h3),
                      const SizedBox(height: 2),
                      Text(
                        "${_patientNameCtrl.text} • $mrn • Centralized Storage",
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
                    "${_vaultReports.length} Records",
                    style: AppTypography.badge.copyWith(color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Upload Medical Report Card (PDF / Image / Text) + Quick Clinical Panels
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.upload_file_rounded, color: AppColors.primary, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text("Upload & Organize Medical Report", style: AppTypography.h3),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        "PDF • PNG • JPG",
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  "Upload laboratory reports, prescriptions, or imaging summaries. AI extracts biomarkers, checks reference ranges, and organizes them into your vault.",
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _selectedUploadCategory,
                  decoration: const InputDecoration(
                    labelText: "Report Category",
                    prefixIcon: Icon(Icons.folder_outlined, size: 18),
                  ),
                  items: _reportCategories
                      .map((cat) => DropdownMenuItem(value: cat, child: Text(cat, style: AppTypography.body)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedUploadCategory = v);
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isAnalyzing ? null : _uploadMedicalReport,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: const Text("Choose Medical Report & Analyze"),
                  ),
                ),
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 10),
                const Text("Or Ingest Verified Sample Diagnostic Panel", style: AppTypography.caption),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _sampleChip("cbc", "CBC Hematology", Icons.water_drop_outlined),
                    _sampleChip("lipid", "Lipid & Cardio", Icons.favorite_border_rounded),
                    _sampleChip("metabolic", "Metabolic Glucose", Icons.science_outlined),
                    _sampleChip("thyroid", "Thyroid Profile", Icons.biotech_outlined),
                    _sampleChip("liver", "Hepatic Function", Icons.medical_services_outlined),
                    _sampleChip("kidney", "Renal Function", Icons.healing_outlined),
                  ],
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
                    Text("AI extracting laboratory parameters & organizing into vault...", style: AppTypography.bodySmall),
                  ],
                ),
              ),
            ),

          // Organized Centralized Document Repository (Search + Category Filter + Grouped List)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Organized Medical Records", style: AppTypography.h3),
                const SizedBox(height: 4),
                const Text(
                  "Filter by category, search biomarkers or filenames, and select any report to inspect its structured breakdown.",
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _vaultSearchCtrl,
                  decoration: InputDecoration(
                    hintText: "Search by title, biomarker (e.g. Hemoglobin), or token...",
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
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      _vaultReports.isEmpty
                          ? "No clinical records currently in your vault. Upload a PDF/image report or load a sample panel above."
                          : "No reports match the current search or category filter.",
                      style: AppTypography.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._buildOrganizedReportList(filteredReports),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Active Selected Report Organized Breakdown
          if (_selectedReport != null) ...[
            const ClinicalDisclaimerBanner(),
            const SizedBox(height: 16),
            _buildSelectedReportDetail(_selectedReport!),
            const SizedBox(height: 16),
          ],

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
                  referenceRangeLabel: "12.0 – 15.5 g/dL",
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
              if (r.doctorNotes.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    "${r.doctorNotes.length} Dr. Note(s)",
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                  ),
                ),
            ],
          ),
        ),
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textSecondary),
        onTap: () {
          setState(() {
            _selectedReport = r;
            _tokenCtrl.text = r.token;
          });
          if (widget.onReportLoaded != null) widget.onReportLoaded!(r);
        },
      ),
    );
  }

  Widget _buildSelectedReportDetail(MedicalReport report) {
    final flaggedParams = report.parameters.where((p) => p.status.toLowerCase() != 'normal').toList();
    final normalParams = report.parameters.where((p) => p.status.toLowerCase() == 'normal').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Doctor QR Access Pass Card
        AppCard(
          variant: CardVariant.tonal,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(6),
                child: QrImageView(
                  data: "http://127.0.0.1:8000/?portal=doctor&token=${report.token}",
                  version: QrVersions.auto,
                  size: 92.0,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Attending Physician QR Pass", style: AppTypography.h3),
                    const SizedBox(height: 3),
                    const Text(
                      "Show this QR code or token to your doctor for instant chart access.",
                      style: AppTypography.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            "PASS: ${report.token}",
                            style: AppTypography.caption.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text("Copy Token", style: TextStyle(fontSize: 12)),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: report.token));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text("Copied token ${report.token}")),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Structured Report Breakdown
        AppCard(
          variant: CardVariant.standard,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSecondary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            report.reportType,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(report.reportTitle, style: AppTypography.h2),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.archive_outlined, size: 20, color: AppColors.textSecondary),
                    tooltip: "Archive report",
                    onPressed: () => _deleteReport(report.id),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                "${report.source} • ${report.filename} • Recorded ${report.createdAt.split('T').first}",
                style: AppTypography.caption,
              ),
              const SizedBox(height: 12),
              Text(report.summaryOverview, style: AppTypography.body),
              const SizedBox(height: 14),

              // Biomarker Summary Strip
              Row(
                children: [
                  _summaryStatPill("Total Indicators", "${report.parameters.length}", AppColors.surfaceSubtle, AppColors.textPrimary),
                  const SizedBox(width: 8),
                  _summaryStatPill(
                    "Flagged",
                    "${flaggedParams.length}",
                    flaggedParams.isNotEmpty ? AppColors.warningLight : AppColors.surfaceSubtle,
                    flaggedParams.isNotEmpty ? AppColors.warning : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  _summaryStatPill("Normal", "${normalParams.length}", AppColors.successLight, AppColors.success),
                ],
              ),
              const Divider(height: 28),

              if (flaggedParams.isNotEmpty) ...[
                Text(
                  "Flagged / Out-of-Range Indicators (${flaggedParams.length})",
                  style: AppTypography.sectionHeader.copyWith(color: AppColors.warning),
                ),
                const SizedBox(height: 10),
                ...flaggedParams.map((p) => MetricTile(parameter: p)),
                const SizedBox(height: 12),
              ],

              if (normalParams.isNotEmpty) ...[
                Text(
                  "Within Reference Range (${normalParams.length})",
                  style: AppTypography.sectionHeader,
                ),
                const SizedBox(height: 10),
                ...normalParams.map((p) => MetricTile(parameter: p)),
              ],

              if (report.generalObservations.isNotEmpty) ...[
                const Divider(height: 28),
                const Text("General Clinical Observations", style: AppTypography.sectionHeader),
                const SizedBox(height: 8),
                ...report.generalObservations.map((obs) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("• ", style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary)),
                          Expanded(child: Text(obs, style: AppTypography.bodySmall)),
                        ],
                      ),
                    )),
              ],

              if (report.questionsForDoctor.isNotEmpty) ...[
                const Divider(height: 28),
                const Text("Suggested Questions for Your Doctor", style: AppTypography.sectionHeader),
                const SizedBox(height: 8),
                ...report.questionsForDoctor.map((q) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(q, style: AppTypography.bodySmall)),
                          TextButton(
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: () {
                              _tabController.animateTo(1);
                              _sendChatMessage(q);
                            },
                            child: const Text("Ask AI", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    )),
              ],

              if (report.doctorNotes.isNotEmpty) ...[
                const Divider(height: 28),
                const Text("Attending Physician Notes & Prescriptions", style: AppTypography.sectionHeader),
                const SizedBox(height: 10),
                ...report.doctorNotes.map((n) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(n.doctorName, style: AppTypography.bodyMedium.copyWith(color: AppColors.primaryDark)),
                              Text(n.createdAt.split('T').first, style: AppTypography.caption),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(n.notes, style: AppTypography.bodySmall),
                          if (n.prescription.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                "Rx: ${n.prescription}",
                                style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryStatPill(String label, String value, Color bg, Color fg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.caption.copyWith(fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(value, style: AppTypography.h3.copyWith(color: fg)),
          ],
        ),
      ),
    );
  }

  Widget _sampleChip(String type, String label, IconData icon) {
    return ActionChip(
      avatar: Icon(icon, size: 15, color: AppColors.primaryDark),
      label: Text(label),
      backgroundColor: AppColors.surfaceSubtle,
      side: const BorderSide(color: AppColors.border, width: 1),
      labelStyle: AppTypography.caption.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      onPressed: () => _generateSampleReport(type),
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
                          "RAG-grounded explanations for your uploaded lab reports, reference ranges, and specialist guidance.",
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
                                      }
                                      _tabController.animateTo(2);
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

  // ------------------ Tab 3: Doctors & Visits (Layer 2) ------------------

  Widget _buildDoctorsAndVisitsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clinical Specialists Directory
          _buildDoctorDirectoryCard(),
          const SizedBox(height: 16),

          // Booking Form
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
                    Text("Schedule Clinical Consultation", style: AppTypography.h3),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _pairedDoctors.any((d) => d.id == _selectedDoctorId)
                      ? _selectedDoctorId
                      : null,
                  decoration: const InputDecoration(labelText: "Attending Physician"),
                  hint: const Text("Pair with a doctor to schedule a consultation"),
                  items: _pairedDoctors
                      .map((d) => DropdownMenuItem(
                            value: d.id,
                            child: Text("${d.name} (${d.specialty})"),
                          ))
                      .toList(),
                  onChanged: _pairedDoctors.isEmpty
                      ? null
                      : (val) {
                          setState(() => _selectedDoctorId = val);
                          _loadAvailableSlots();
                        },
                ),
                
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text("Appointment date: $_bookingDateString"),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _selectedDate.isBefore(DateTime.now()) ? DateTime.now() : _selectedDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 180)),
                    );
                    if (picked != null) {
                      setState(() => _selectedDate = picked);
                      await _loadAvailableSlots();
                    }
                  },
                ),
                const SizedBox(height: 8),
                if (_isLoadingSlots)
                  const LinearProgressIndicator()
                else
                  DropdownButtonFormField<String>(
                    value: _selectedTime,
                    decoration: const InputDecoration(labelText: "Available appointment time"),
                    items: _availableSlots.map((slot) => DropdownMenuItem(value: slot, child: Text(slot))).toList(),
                    onChanged: _availableSlots.isEmpty ? null : (v) => setState(() => _selectedTime = v),
                    hint: Text(
                      _selectedDoctorId == null
                          ? "Select a doctor first"
                          : _isLoadingSlots
                              ? "Loading available times..."
                              : _availableSlots.isEmpty
                                  ? "No available slots for this date"
                                  : "Select an appointment time",
                    ),
                  ),
                const SizedBox(height: 12),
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
                  onPressed: _selectedTime == null ? null : _bookAppointment,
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
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.doctorName, style: AppTypography.bodyMedium),
                                Text("${a.doctorSpecialty} • ${a.date} at ${a.time}", style: AppTypography.bodySmall),
                                if (a.reportToken != null) Text("Linked Chart Pass: ${a.reportToken}", style: AppTypography.caption.copyWith(color: AppColors.primary)),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                                  child: Text(a.status, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.primaryDark)),
                                ),
                                if (!['Cancelled', 'Completed', 'Rejected'].contains(a.status))
                                  TextButton(onPressed: () => _cancelAppointment(a), child: const Text("Cancel")),
                              ],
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
