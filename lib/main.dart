import 'dart:convert';
import 'package:flutter/material.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_typography.dart';
import 'models/report_model.dart';
import 'screens/auth_screen.dart';
import 'screens/doctor_portal_screen.dart';
import 'screens/knowledge_base_screen.dart';
import 'screens/patient_portal_screen.dart';
import 'screens/profile_screen.dart';
import 'services/api_service.dart';
import 'services/local_kv.dart';

void main() {
  runApp(const MediSyncApp());
}

class MediSyncApp extends StatelessWidget {
  const MediSyncApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MediSync — Clinical Healthcare & AI Assistant',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final width = mq.size.width;
        final extraScale = width >= 1100 ? 1.14 : (width >= 720 ? 1.07 : 1.0);
        final currentScale = mq.textScaler.scale(1.0);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear((currentScale * extraScale).clamp(0.85, 1.6)),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const AppShell(),
    );
  }
}

enum _AppSection { portal, knowledgeBase, profile }

/// Auth-gated shell: shows AuthScreen when logged out,
/// routes to PatientPortalScreen or DoctorPortalScreen with Burger Menu Drawer after login.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const String _sessionKey = 'medisync_auth_session';
  User? _currentUser;
  bool _isRestoringSession = true;
  _AppSection _section = _AppSection.portal;
  int _portalTabIndex = 0;

  @override
  void initState() {
    super.initState();
    ApiService.onUnauthorized = () {
      if (mounted && _currentUser != null) {
        _onLogout();
      }
    };
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final raw = await LocalKv.getString(_sessionKey);
      if (raw != null && raw.isNotEmpty) {
        final data = json.decode(raw) as Map<String, dynamic>;
        final expiresStr = data['expires_at']?.toString();
        final expiresAt = expiresStr != null ? DateTime.tryParse(expiresStr) : null;
        final token = data['access_token']?.toString() ?? '';
        if (expiresAt != null &&
            DateTime.now().isBefore(expiresAt) &&
            data['user'] != null &&
            token.isNotEmpty) {
          final restored = User.fromJson(Map<String, dynamic>.from(data['user'] as Map));
          ApiService.currentUser = restored;
          ApiService.authToken = token;
          if (mounted) {
            setState(() {
              _currentUser = restored;
              _isRestoringSession = false;
            });
          }
          return;
        } else {
          await LocalKv.setString(_sessionKey, '');
        }
      }
    } catch (_) {
      // Ignore corrupt session
    }
    if (mounted) {
      setState(() => _isRestoringSession = false);
    }
  }

  Future<void> _persistSession(User user) async {
    final expiresAt = DateTime.now().add(const Duration(days: 3)).toIso8601String();
    await LocalKv.setString(
      _sessionKey,
      json.encode({
        'user': user.toJson(),
        'access_token': ApiService.authToken,
        'expires_at': expiresAt,
      }),
    );
  }

  void _onLoginSuccess(User user) {
    ApiService.currentUser = user;
    _persistSession(user);
    setState(() {
      _currentUser = user;
      _section = _AppSection.portal;
      _portalTabIndex = 0;
    });
  }

  void _onUserUpdated(User user) {
    ApiService.currentUser = user;
    _persistSession(user);
    setState(() => _currentUser = user);
  }

  void _onLogout() {
    LocalKv.setString(_sessionKey, '');
    setState(() {
      _currentUser = null;
      _section = _AppSection.portal;
      _portalTabIndex = 0;
      ApiService.currentUser = null;
      ApiService.authToken = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isRestoringSession) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    if (_currentUser == null) {
      return AuthScreen(onLoginSuccess: _onLoginSuccess);
    }

    return _AppFrame(
      user: _currentUser!,
      section: _section,
      portalTabIndex: _portalTabIndex,
      onSelectPortalTab: (tabIdx) {
        setState(() {
          _section = _AppSection.portal;
          _portalTabIndex = tabIdx;
        });
      },
      onSelectSection: (sec) => setState(() => _section = sec),
      onLogout: _onLogout,
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    switch (_section) {
      case _AppSection.knowledgeBase:
        return const KnowledgeBaseScreen();
      case _AppSection.profile:
        return ProfileScreen(
          user: _currentUser!,
          onUserUpdated: _onUserUpdated,
          onLogout: _onLogout,
        );
      case _AppSection.portal:
        if (_currentUser!.role == 'doctor') {
          return DoctorPortalScreen(
            onLogout: _onLogout,
            initialTabIndex: _portalTabIndex,
            useExternalSideNav: true,
          );
        }
        return PatientPortalScreen(
          onLogout: _onLogout,
          initialTabIndex: _portalTabIndex,
          useExternalSideNav: true,
        );
    }
  }
}

/// Shared app chrome: clinical top bar + slidable side menu (wide) / Burger Drawer (mobile).
class _AppFrame extends StatefulWidget {
  final User user;
  final _AppSection section;
  final int portalTabIndex;
  final ValueChanged<int> onSelectPortalTab;
  final ValueChanged<_AppSection> onSelectSection;
  final VoidCallback onLogout;
  final Widget child;

  const _AppFrame({
    required this.user,
    required this.section,
    required this.portalTabIndex,
    required this.onSelectPortalTab,
    required this.onSelectSection,
    required this.onLogout,
    required this.child,
  });

  @override
  State<_AppFrame> createState() => _AppFrameState();
}

class _AppFrameState extends State<_AppFrame> with SingleTickerProviderStateMixin {
  static const double _collapsedWidth = 72.0;
  static const double _expandedWidth = 248.0;
  late final AnimationController _sideMenuCtrl;

  @override
  void initState() {
    super.initState();
    _sideMenuCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void dispose() {
    _sideMenuCtrl.dispose();
    super.dispose();
  }

  void _toggleSideMenu() {
    if (_sideMenuCtrl.value >= 0.5) {
      _sideMenuCtrl.reverse();
    } else {
      _sideMenuCtrl.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDoctor = widget.user.role == 'doctor';
    final isWide = MediaQuery.of(context).size.width >= 840;
    final subtitle = switch (widget.section) {
      _AppSection.knowledgeBase => 'Medical Knowledge Base & Standards',
      _AppSection.profile => 'Account, Security & Settings',
      _AppSection.portal => isDoctor
          ? 'Physician & Clinical Specialist Portal'
          : 'Personal AI Health Assistant & Vault',
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: isWide ? null : _buildDrawer(context, isDoctor),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  // Menu Button: toggles slidable side rail on wide screens, opens Drawer on mobile
                  Builder(
                    builder: (ctx) => AnimatedBuilder(
                      animation: _sideMenuCtrl,
                      builder: (context, _) {
                        final isOpen = _sideMenuCtrl.value >= 0.5;
                        return IconButton(
                          icon: Icon(
                            isWide && isOpen
                                ? Icons.menu_open_rounded
                                : Icons.menu_rounded,
                            color: AppColors.textPrimary,
                          ),
                          tooltip: isWide
                              ? (isOpen ? 'Collapse Menu' : 'Expand Menu')
                              : 'Open Navigation Menu',
                          onPressed: () {
                            if (isWide) {
                              _toggleSideMenu();
                            } else {
                              Scaffold.of(ctx).openDrawer();
                            }
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Brand mark
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      width: 36,
                      height: 36,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('MediSync', style: AppTypography.h3),
                        Text(
                          subtitle,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // User identity pill (tapping opens Profile & Settings)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => widget.onSelectSection(_AppSection.profile),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isDoctor ? Icons.healing_rounded : Icons.person_outline_rounded,
                            size: 14,
                            color: AppColors.primaryDark,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: isWide ? 180 : 110),
                              child: Text(
                                widget.user.name,
                                style: AppTypography.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDark,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: isWide
          ? Row(
              children: [
                _buildSlidableSideMenu(isDoctor),
                const VerticalDivider(width: 1, thickness: 1, color: AppColors.border),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1360),
                      child: widget.child,
                    ),
                  ),
                ),
              ],
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1360),
                child: widget.child,
              ),
            ),
    );
  }

  Widget _buildSlidableSideMenu(bool isDoctor) {
    final portalItems = isDoctor
        ? [
            (Icons.qr_code_scanner_rounded, 'Receive Data', 0),
            (Icons.event_note_outlined, 'Appointments', 1),
            (Icons.calendar_month_outlined, 'Schedule', 2),
          ]
        : [
            (Icons.folder_shared_outlined, 'Vault', 0),
            (Icons.psychology_outlined, 'AI Assistant', 1),
            (Icons.event_available_outlined, 'Doctors', 2),
            (Icons.apartment_outlined, 'Hospital', 3),
          ];

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) {
        final delta = details.delta.dx / (_expandedWidth - _collapsedWidth);
        _sideMenuCtrl.value = (_sideMenuCtrl.value + delta).clamp(0.0, 1.0);
      },
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v > 220) {
          _sideMenuCtrl.forward();
        } else if (v < -220) {
          _sideMenuCtrl.reverse();
        } else if (_sideMenuCtrl.value >= 0.5) {
          _sideMenuCtrl.forward();
        } else {
          _sideMenuCtrl.reverse();
        }
      },
      child: AnimatedBuilder(
        animation: _sideMenuCtrl,
        builder: (context, _) {
          final t = _sideMenuCtrl.value;
          final currentWidth = _collapsedWidth + (_expandedWidth - _collapsedWidth) * t;
          final labelOpacity = ((t - 0.15) / 0.85).clamp(0.0, 1.0);
          final isOpen = t >= 0.5;

          return Container(
            width: currentWidth,
            color: AppColors.surface,
            child: ClipRect(
              child: OverflowBox(
                minWidth: currentWidth,
                maxWidth: _expandedWidth,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: _expandedWidth,
                  child: Column(
                    children: [
                      // Slide / Expand Handle
                      InkWell(
                        onTap: _toggleSideMenu,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: AppColors.border)),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 40,
                                child: Align(
                                  alignment: Alignment.center,
                                  child: Icon(
                                    isOpen ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                                    size: 20,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Opacity(
                                  opacity: labelOpacity,
                                  child: Text(
                                    isDoctor ? 'CLINICAL MENU' : 'PATIENT MENU',
                                    style: AppTypography.caption.copyWith(
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: AppColors.primaryDark,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          children: [
                            ...portalItems.map((item) => _sideNavItem(
                                  icon: item.$1,
                                  label: item.$2,
                                  selected: widget.section == _AppSection.portal &&
                                      widget.portalTabIndex == item.$3,
                                  labelOpacity: labelOpacity,
                                  isOpen: isOpen,
                                  onTap: () => widget.onSelectPortalTab(item.$3),
                                )),
                            const Divider(height: 20),
                            _sideNavItem(
                              icon: Icons.menu_book_rounded,
                              label: 'Knowledge Base',
                              selected: widget.section == _AppSection.knowledgeBase,
                              labelOpacity: labelOpacity,
                              isOpen: isOpen,
                              onTap: () => widget.onSelectSection(_AppSection.knowledgeBase),
                            ),
                            _sideNavItem(
                              icon: Icons.manage_accounts_outlined,
                              label: 'Profile & Settings',
                              selected: widget.section == _AppSection.profile,
                              labelOpacity: labelOpacity,
                              isOpen: isOpen,
                              onTap: () => widget.onSelectSection(_AppSection.profile),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: _sideNavItem(
                          icon: Icons.logout_rounded,
                          label: 'Sign Out',
                          selected: false,
                          isDestructive: true,
                          labelOpacity: labelOpacity,
                          isOpen: isOpen,
                          onTap: widget.onLogout,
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
    );
  }

  Widget _sideNavItem({
    required IconData icon,
    required String label,
    required bool selected,
    required double labelOpacity,
    required bool isOpen,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    final fg = isDestructive
        ? AppColors.critical
        : (selected ? AppColors.primaryDark : AppColors.textSecondary);

    final tile = InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 46,
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.surfaceSecondary.withValues(alpha: 0.75) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Center(child: Icon(icon, size: 22, color: fg)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Opacity(
                opacity: labelOpacity,
                child: Text(
                  label,
                  style: AppTypography.bodyMedium.copyWith(
                    color: isDestructive
                        ? AppColors.critical
                        : (selected ? AppColors.primaryDark : AppColors.textPrimary),
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return isOpen ? tile : Tooltip(message: label, child: tile);
  }

  Widget _buildDrawer(BuildContext context, bool isDoctor) {
    return Drawer(
      backgroundColor: AppColors.surface,
      child: SafeArea(
        child: Column(
          children: [
            // Drawer Profile Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.surfaceSecondary,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primary,
                    child: Text(
                      widget.user.name.isNotEmpty ? widget.user.name[0].toUpperCase() : 'M',
                      style: AppTypography.h3.copyWith(color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(widget.user.name, style: AppTypography.h3),
                  const SizedBox(height: 2),
                  Text(widget.user.email, style: AppTypography.caption),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      isDoctor
                          ? 'Doctor • ${widget.user.specialty ?? 'Specialist'}'
                          : 'Patient • ${widget.user.mrn ?? 'Vault Active'}',
                      style: AppTypography.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Navigation Items
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text(
                      isDoctor ? 'CLINICAL WORKSPACE' : 'PATIENT ECOSYSTEM',
                      style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
                    ),
                  ),
                  if (!isDoctor) ...[
                    _drawerItem(
                      context,
                      icon: Icons.folder_shared_outlined,
                      label: 'Central Medical Vault',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 0,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(0);
                      },
                    ),
                    _drawerItem(
                      context,
                      icon: Icons.psychology_outlined,
                      label: 'AI & RAG Assistant',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 1,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(1);
                      },
                    ),
                    _drawerItem(
                      context,
                      icon: Icons.event_available_outlined,
                      label: 'Doctors & Visits',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 2,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(2);
                      },
                    ),
                    _drawerItem(
                      context,
                      icon: Icons.apartment_outlined,
                      label: 'Hospital Client',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 3,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(3);
                      },
                    ),
                  ] else ...[
                    _drawerItem(
                      context,
                      icon: Icons.qr_code_scanner_rounded,
                      label: 'Receive Medical Data',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 0,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(0);
                      },
                    ),
                    _drawerItem(
                      context,
                      icon: Icons.event_note_outlined,
                      label: 'Appointments Queue',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 1,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(1);
                      },
                    ),
                    _drawerItem(
                      context,
                      icon: Icons.calendar_month_outlined,
                      label: 'Manage Schedule',
                      selected: widget.section == _AppSection.portal && widget.portalTabIndex == 2,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onSelectPortalTab(2);
                      },
                    ),
                  ],

                  const Divider(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text(
                      'RESOURCES & ACCOUNT',
                      style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
                    ),
                  ),
                  _drawerItem(
                    context,
                    icon: Icons.menu_book_rounded,
                    label: 'Medical Knowledge Base',
                    selected: widget.section == _AppSection.knowledgeBase,
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSelectSection(_AppSection.knowledgeBase);
                    },
                  ),
                  _drawerItem(
                    context,
                    icon: Icons.manage_accounts_outlined,
                    label: 'Profile & Settings',
                    selected: widget.section == _AppSection.profile,
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSelectSection(_AppSection.profile);
                    },
                  ),
                ],
              ),
            ),

            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                leading: const Icon(Icons.logout_rounded, color: AppColors.critical, size: 20),
                title: Text(
                  'Sign Out',
                  style: AppTypography.bodyMedium.copyWith(color: AppColors.critical),
                ),
                onTap: () {
                  Navigator.pop(context);
                  widget.onLogout();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected ? AppColors.surfaceSecondary.withValues(alpha: 0.6) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(icon, size: 20, color: selected ? AppColors.primaryDark : AppColors.textSecondary),
        title: Text(
          label,
          style: AppTypography.bodyMedium.copyWith(
            color: selected ? AppColors.primaryDark : AppColors.textPrimary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
