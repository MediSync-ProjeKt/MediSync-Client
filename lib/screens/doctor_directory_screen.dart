import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/doctor_directory_model.dart';
import '../services/api_service.dart';
import '../services/doctor_directory_service.dart';
import '../widgets/doctor_directory_search.dart';

/// Search-first patient-facing doctor directory.
///
/// Existing paired doctors are shown in their own section. The searchable
/// catalogue is queried only after the patient enters a non-empty search term.
/// This screen is kept separate from the existing PatientPortalScreen.
class DoctorDirectoryScreen extends StatefulWidget {
  const DoctorDirectoryScreen({
    super.key,
    this.sessionToken,
  });

  /// Optional override for tests or future session management.
  /// In the current app, ApiService.sessionToken is used by default.
  final String? sessionToken;

  @override
  State<DoctorDirectoryScreen> createState() => _DoctorDirectoryScreenState();
}

class _DoctorDirectoryScreenState extends State<DoctorDirectoryScreen> {
  late final DoctorDirectoryService _directoryService;
  final TextEditingController _searchController = TextEditingController();

  List<DoctorDirectoryProfile> _searchResults = [];
  List<Map<String, String>> _pairedDoctors = [];
  bool _loadingSearch = false;
  bool _loadingPaired = true;
  bool _pairingInProgress = false;
  String? _error;
  String? _pairedError;
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    final token = widget.sessionToken ?? ApiService.sessionToken ?? '';
    _directoryService = DoctorDirectoryService(
      baseUrl: ApiService.baseUrl,
      sessionToken: token,
    );
    _loadPairedDoctors();
  }

  Future<void> _loadPairedDoctors() async {
    if ((widget.sessionToken ?? ApiService.sessionToken ?? '').isEmpty) {
      if (!mounted) return;
      setState(() {
        _loadingPaired = false;
        _pairedError = 'Please sign in again to view your paired doctors.';
      });
      return;
    }

    try {
      final patientName = ApiService.currentUser?.name;
      final pairings = await ApiService.getPairings(
        patientName: patientName,
      );
      final doctors = await ApiService.getDoctors();
      final activeIds = pairings
          .where((pairing) => pairing.status.toLowerCase() == 'active')
          .map((pairing) => pairing.doctorId)
          .toSet();

      final paired = doctors
          .where((doctor) => activeIds.contains(doctor.id))
          .map((doctor) => {
                'id': doctor.id,
                'name': doctor.name,
                'specialty': doctor.specialty,
                'qualification': doctor.qualification,
                'hospital': doctor.hospital,
                'avatar': doctor.avatar,
              })
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _pairedDoctors = paired;
        _loadingPaired = false;
        _pairedError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingPaired = false;
        _pairedError = 'Could not load paired doctors. Please try again.';
      });
    }
  }

  Future<void> _search(String value) async {
    final query = value.trim();
    _lastQuery = query;

    if (query.isEmpty) {
      setState(() {
        _searchResults = [];
        _loadingSearch = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loadingSearch = true;
      _error = null;
    });

    try {
      final results = await _directoryService.searchDoctors(query: query);
      if (!mounted || query != _lastQuery) return;
      setState(() {
        _searchResults = results;
        _loadingSearch = false;
      });
    } catch (error) {
      if (!mounted || query != _lastQuery) return;
      setState(() {
        _searchResults = [];
        _loadingSearch = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _pairDoctor(DoctorDirectoryProfile doctor) async {
    // The additional catalogue profiles are deliberately not linked to
    // operational doctor accounts yet. Do not create a pairing for them.
    if (doctor.id.startsWith('dir_doc_')) {
      _showMessage(
        'This demo directory profile is not connected to a doctor account yet.',
      );
      return;
    }

    if (_pairingInProgress) return;
    setState(() => _pairingInProgress = true);

    final patientName = ApiService.currentUser?.name ?? '';
    final pairing = await ApiService.createPairing(
      patientName: patientName,
      doctorId: doctor.id,
    );

    if (!mounted) return;
    setState(() => _pairingInProgress = false);

    if (pairing == null) {
      _showMessage('Could not pair with this doctor. Please try again.');
      return;
    }

    _showMessage('Successfully paired with ${doctor.name}.');
    await _loadPairedDoctors();
    if (!mounted) return;
    setState(() {
      _searchResults = _searchResults;
    });
  }

  Future<void> _unpairDoctor(Map<String, String> doctor) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unpair doctor?'),
        content: Text(
          'Are you sure you want to unpair ${doctor['name']}? '
          'This will revoke the pairing, but will not delete your '
          'appointments or medical records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Unpair'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    if (_pairingInProgress) return;

    setState(() => _pairingInProgress = true);

    final pairingList = await ApiService.getPairings();
    final pairing = pairingList
        .where(
          (item) =>
              item.doctorId == doctor['id'] &&
              item.status.toLowerCase() == 'active',
        )
        .firstOrNull;

    if (pairing == null) {
      if (!mounted) return;
      setState(() => _pairingInProgress = false);
      _showMessage('Could not find an active pairing. Please refresh.');
      await _loadPairedDoctors();
      return;
    }

    final success = await ApiService.unpairDoctor(pairing.id);

    if (!mounted) return;
    setState(() => _pairingInProgress = false);

    if (!success) {
      _showMessage('Could not unpair this doctor. Please try again.');
      return;
    }

    _showMessage('Successfully unpaired ${doctor['name']}.');
    await _loadPairedDoctors();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _directoryService.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Clinical Specialists'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          children: [
            const Text('Clinical Specialists', style: AppTypography.h1),
            const SizedBox(height: 6),
            Text(
              'Find a doctor by name, specialty, qualification or hospital.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: 16),
            DoctorDirectorySearch(
              onChanged: _search,
              enabled: !_loadingSearch,
            ),
            const SizedBox(height: 24),
            _buildPairedDoctorsSection(),
            if (_searchController.text.trim().isNotEmpty ||
                _lastQuery.isNotEmpty) ...[
              const SizedBox(height: 24),
              _buildSearchResultsSection(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPairedDoctorsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Your Paired Doctors', style: AppTypography.h2),
        const SizedBox(height: 10),
        if (_loadingPaired)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_pairedError != null)
          _InlineMessage(
            message: _pairedError!,
            actionLabel: 'Retry',
            onAction: _loadPairedDoctors,
          )
        else if (_pairedDoctors.isEmpty)
          const _InlineMessage(
            message:
                'You have no paired doctors yet. Search above to find a doctor.',
          )
        else
          ..._pairedDoctors.map(_buildPairedDoctorCard),
      ],
    );
  }

  Widget _buildPairedDoctorCard(Map<String, String> doctor) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          _DoctorAvatar(avatar: doctor['avatar'] ?? ''),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doctor['name'] ?? 'Doctor',
                  style: AppTypography.bodyMedium,
                ),
                Text(
                  doctor['specialty'] ?? '',
                  style: AppTypography.bodySmall,
                ),
                Text(
                  doctor['hospital'] ?? '',
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: _pairingInProgress
                ? null
                : () => _unpairDoctor(doctor),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primaryDark,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Unpair'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResultsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Search Results', style: AppTypography.h2),
        const SizedBox(height: 10),
        if (_loadingSearch)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null)
          _InlineMessage(
            message: _error!,
            actionLabel: 'Retry',
            onAction: () => _search(_lastQuery),
          )
        else if (_searchResults.isEmpty)
          const _InlineMessage(
            message: 'No doctors matched your search. Try another term.',
          )
        else
          ..._searchResults.map(_buildSearchResultCard),
      ],
    );
  }

  Widget _buildSearchResultCard(DoctorDirectoryProfile doctor) {
    final isAlreadyPaired =
        _pairedDoctors.any((paired) => paired['id'] == doctor.id);
    final isCatalogueOnly = doctor.id.startsWith('dir_doc_');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: const [AppColors.subtleShadow],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DoctorAvatar(avatar: doctor.avatar),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(doctor.name, style: AppTypography.bodyMedium),
                    const SizedBox(height: 2),
                    Text(
                      doctor.specialty +
                          (doctor.subspecialty.isEmpty
                              ? ''
                              : ' • ${doctor.subspecialty}'),
                      style: AppTypography.bodySmall,
                    ),
                    if (doctor.qualification.isNotEmpty)
                      Text(
                        doctor.qualification,
                        style: AppTypography.caption,
                      ),
                  ],
                ),
              ),
              if (doctor.isVerified)
                const Icon(
                  Icons.verified_rounded,
                  color: AppColors.success,
                  size: 19,
                )
              else
                const Tooltip(
                  message: 'Demo profile; verification has not been confirmed',
                  child: Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.textTertiary,
                    size: 19,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _DetailLine(
            icon: Icons.local_hospital_outlined,
            text: doctor.hospital,
          ),
          _DetailLine(
            icon: Icons.school_outlined,
            text: doctor.experienceYears > 0
                ? '${doctor.experienceYears} years experience'
                : doctor.doctorType,
          ),
          _DetailLine(
            icon: Icons.calendar_today_outlined,
            text: doctor.availableDays.isEmpty
                ? 'Schedule not listed'
                : '${doctor.availableDays.join(', ')} • ${doctor.availableTime}',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'Consultation fee: ${doctor.consultationFeeLabel}',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.primaryDark,
                ),
              ),
              const Spacer(),
              if (isAlreadyPaired)
                const Text(
                  'Paired',
                  style: TextStyle(
                    color: AppColors.success,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (isCatalogueOnly)
                const Text(
                  'Not yet available',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                OutlinedButton(
                  onPressed:
                      _pairingInProgress ? null : () => _pairDoctor(doctor),
                  child: const Text('Pair'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DoctorAvatar extends StatelessWidget {
  const _DoctorAvatar({required this.avatar});

  final String avatar;

  @override
  Widget build(BuildContext context) {
    final hasNetworkImage =
        avatar.startsWith('https://') || avatar.startsWith('http://');
    return CircleAvatar(
      radius: 25,
      backgroundColor: AppColors.surfaceSecondary,
      backgroundImage: hasNetworkImage ? NetworkImage(avatar) : null,
      child: hasNetworkImage
          ? null
          : const Icon(
              Icons.medical_services_outlined,
              color: AppColors.primaryDark,
              size: 23,
            ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text, style: AppTypography.caption),
          ),
        ],
      ),
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(message, style: AppTypography.bodySmall),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}
