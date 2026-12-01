import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../shared/widgets/app_card.dart';

class ProfileScreen extends StatefulWidget {
  final User user;
  final ValueChanged<User> onUserUpdated;
  final VoidCallback onLogout;

  const ProfileScreen({
    super.key,
    required this.user,
    required this.onUserUpdated,
    required this.onLogout,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _specialtyCtrl;

  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  final _confirmPwdCtrl = TextEditingController();

  bool _isSavingProfile = false;
  bool _isChangingPwd = false;
  bool _isCheckingServer = false;
  String? _serverStatus;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.user.name);
    _phoneCtrl = TextEditingController(text: widget.user.phone);
    _specialtyCtrl = TextEditingController(text: widget.user.specialty ?? '');
    _pingServer();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _specialtyCtrl.dispose();
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _confirmPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _pingServer() async {
    setState(() => _isCheckingServer = true);
    final res = await ApiService.checkHealth();
    if (!mounted) return;
    setState(() {
      _isCheckingServer = false;
      _serverStatus = res != null
          ? "Connected (${res['database'] ?? 'sqlite'} • v${res['version'] ?? '2.5.0'})"
          : "Unreachable (waking up or offline)";
    });
  }

  Future<void> _saveProfile() async {
    setState(() => _isSavingProfile = true);
    final updated = await ApiService.updateProfile(
      uid: widget.user.uid,
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      specialty: widget.user.role == 'doctor' ? _specialtyCtrl.text.trim() : null,
    );
    if (!mounted) return;
    setState(() => _isSavingProfile = false);

    if (updated != null) {
      widget.onUserUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Profile updated"), backgroundColor: AppColors.primary),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not update profile on server"), backgroundColor: AppColors.critical),
      );
    }
  }

  Future<void> _updatePassword() async {
    if (_newPwdCtrl.text.trim().length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("New password must be at least 6 characters"), backgroundColor: AppColors.warning),
      );
      return;
    }
    if (_newPwdCtrl.text != _confirmPwdCtrl.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("New passwords do not match"), backgroundColor: AppColors.critical),
      );
      return;
    }

    setState(() => _isChangingPwd = true);
    final err = await ApiService.changePassword(
      uid: widget.user.uid,
      currentPassword: _currentPwdCtrl.text.trim(),
      newPassword: _newPwdCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _isChangingPwd = false);

    if (err == null) {
      _currentPwdCtrl.clear();
      _newPwdCtrl.clear();
      _confirmPwdCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Password changed successfully"), backgroundColor: AppColors.primary),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.critical),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDoctor = widget.user.role == 'doctor';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Identity Banner
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.primary,
                  child: Text(
                    widget.user.name.isNotEmpty ? widget.user.name[0].toUpperCase() : 'M',
                    style: AppTypography.h2.copyWith(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.user.name, style: AppTypography.h2),
                      const SizedBox(height: 2),
                      Text(widget.user.email, style: AppTypography.bodySmall),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              isDoctor ? "Physician Account" : "Patient Account",
                              style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                            ),
                          ),
                          if (widget.user.mrn != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                widget.user.mrn!,
                                style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700),
                              ),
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

          // Account Profile Settings
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text("Profile Information", style: AppTypography.h3),
                const SizedBox(height: 14),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: "Full Name",
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phoneCtrl,
                  decoration: const InputDecoration(
                    labelText: "Phone Number",
                    prefixIcon: Icon(Icons.phone_outlined, size: 18),
                  ),
                ),
                if (isDoctor) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _specialtyCtrl,
                    decoration: const InputDecoration(
                      labelText: "Medical Specialty",
                      prefixIcon: Icon(Icons.medical_services_outlined, size: 18),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _isSavingProfile ? null : _saveProfile,
                  child: _isSavingProfile
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text("Save Profile Changes"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Security & Password Change
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text("Security & Password", style: AppTypography.h3),
                const SizedBox(height: 14),
                TextField(
                  controller: _currentPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: "Current Password",
                    prefixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _newPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: "New Password (min 6 chars)",
                    prefixIcon: Icon(Icons.vpn_key_outlined, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _confirmPwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: "Confirm New Password",
                    prefixIcon: Icon(Icons.check_circle_outline_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _isChangingPwd ? null : _updatePassword,
                  child: _isChangingPwd
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text("Update Password"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Server & Connection Settings
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Backend Connection & API", style: AppTypography.h3),
                const SizedBox(height: 8),
                Text("Endpoint: ${ApiService.baseUrl}", style: AppTypography.caption.copyWith(fontFamily: 'monospace')),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      _serverStatus?.startsWith("Connected") == true ? Icons.cloud_done_outlined : Icons.cloud_queue_rounded,
                      size: 16,
                      color: _serverStatus?.startsWith("Connected") == true ? AppColors.success : AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isCheckingServer ? "Checking server health..." : (_serverStatus ?? "Unknown"),
                        style: AppTypography.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: _isCheckingServer ? null : _pingServer,
                      child: const Text("Test"),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Sign Out
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.critical,
              side: const BorderSide(color: AppColors.criticalBorder),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text("Sign Out of MediSync"),
          ),
        ],
      ),
    );
  }
}
