import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/employee_profile.dart';
import '../../services/access_as_user.dart';
import '../../services/app_settings_service.dart';
import '../../services/app_store.dart';
import '../../services/auth_service.dart';
import '../../services/employee_service.dart';
import '../../services/team_hierarchy.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_layout.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/employee_management_ui.dart';
import '../../widgets/fomra_breadcrumb.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../widgets/portal_home_sections.dart';
import '../../widgets/portal_page_layout.dart';
import '../../widgets/ui/app_components.dart';
import 'add_employee_screen.dart';

/// Role chips shown under the search bar — same filter set as the former
/// Access as User page (All / Executive / Reporting Manager / Head).
enum _RoleFilter { all, executive, reportingManager, head }

extension on _RoleFilter {
  String get label => switch (this) {
        _RoleFilter.all => 'All',
        _RoleFilter.executive => 'Executive',
        _RoleFilter.reportingManager => 'Reporting Manager',
        _RoleFilter.head => 'Head',
      };

  bool matches(EmployeeProfile e) => switch (this) {
        _RoleFilter.all => true,
        _RoleFilter.executive => e.isExecutive,
        _RoleFilter.reportingManager => e.isReportingManager,
        _RoleFilter.head => e.isHead,
      };
}

class EmployeeManagementScreen extends StatefulWidget {
  final bool isTab;
  const EmployeeManagementScreen({super.key, this.isTab = true});

  @override
  State<EmployeeManagementScreen> createState() =>
      _EmployeeManagementScreenState();
}

class _EmployeeManagementScreenState extends State<EmployeeManagementScreen> {
  bool _loading = true;
  String? _loadError;
  String _search = '';
  _RoleFilter _roleFilter = _RoleFilter.all;

  @override
  void initState() {
    super.initState();
    AppStore.instance.addListener(_onStoreUpdate);
    AppSettingsService.instance.addListener(_onStoreUpdate);
    unawaited(AppSettingsService.instance.reload());
    _loadEmployees();
  }

  @override
  void dispose() {
    AppStore.instance.removeListener(_onStoreUpdate);
    AppSettingsService.instance.removeListener(_onStoreUpdate);
    super.dispose();
  }

  void _onStoreUpdate() {
    if (!AppSettingsService.instance.roleHierarchyEnabled &&
        (_roleFilter == _RoleFilter.reportingManager ||
            _roleFilter == _RoleFilter.head)) {
      _roleFilter = _RoleFilter.all;
    }
    setState(() {});
  }

  bool get _hierarchyOn =>
      AppSettingsService.instance.roleHierarchyEnabled;

  Future<void> _loadEmployees() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await EmployeeService.getAll();
      AppStore.instance.setEmployees(list);
    } catch (e) {
      setState(() => _loadError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openAddEmployee() async {
    final created = await Navigator.push<EmployeeProfile>(
      context,
      MaterialPageRoute(builder: (_) => const AddEmployeeScreen()),
    );
    if (created != null) {
      AppStore.instance.addEmployee(created);
    }
  }

  /// Set (or reset) an employee's login to a freshly generated password and
  /// show it so management can hand it over. Works whether or not they already
  /// had a login — no invite email involved.
  Future<void> _resendInvite(EmployeeProfile employee) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        title: const Text('Resend invite'),
        content: Text(
          'Email ${employee.email} a link to set their own password? If they '
          'already have a login, a reset-password email is sent instead.',
          style: TextStyle(fontSize: 13, color: context.fomraTextSecondary),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      final kind = await EmployeeService.inviteEmployee(
        employee.email,
        designation: employee.designation,
        fullName: employee.fullName,
      );
      if (!mounted) return;
      AppFeedback.success(
        context,
        kind == 'recovery'
            ? 'Reset-password email sent to ${employee.email}.'
            : 'Invite sent to ${employee.email}.',
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.errorDetails(
        context,
        title: 'Could not send the invite',
        message: 'Emailing ${employee.email} failed:\n\n'
            '${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  /// The name of whoever [e] reports to ('' when nobody / not found).
  String _managerName(EmployeeProfile e) {
    final m = e.reportsTo.trim().toLowerCase();
    if (m.isEmpty) return '';
    for (final p in AppStore.instance.employees) {
      if (p.email.trim().toLowerCase() == m) return p.fullName;
    }
    return '';
  }

  /// Management sets who [employee] reports to: a Reporting Manager (for an
  /// Executive) or a Head (for a Reporting Manager), or nobody.
  Future<void> _pickReportsTo(EmployeeProfile employee) async {
    final wanted = employee.designation == EmployeeDesignations.reportingManager
        ? const [EmployeeDesignations.head]
        : const [
            EmployeeDesignations.reportingManager,
            EmployeeDesignations.head,
          ];
    final me = employee.email.trim().toLowerCase();
    final managers = [
      for (final p in AppStore.instance.employees)
        if (wanted.contains(p.designation) &&
            p.status == EmployeeStatus.active &&
            p.email.trim().toLowerCase() != me)
          p,
    ]..sort((a, b) => a.fullName.compareTo(b.fullName));
    final current = employee.reportsTo.trim().toLowerCase();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.fomraSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${employee.fullName} reports to',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.fomraTextPrimary)),
              const SizedBox(height: 4),
              Text(
                managers.isEmpty
                    ? 'No active ${wanted.join(' or ')} yet — make someone '
                        'one with Change role first.'
                    : 'Their manager sees their leads and approves their '
                        'requests.',
                style:
                    TextStyle(fontSize: 13, color: context.fomraTextSecondary),
              ),
              const SizedBox(height: 8),
              for (final m in managers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    m.email.trim().toLowerCase() == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(m.fullName),
                  subtitle: Text(m.designation),
                  onTap: () => Navigator.pop(ctx, m.email),
                ),
              if (current.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link_off_rounded, color: AppColors.error),
                  title: const Text('Nobody'),
                  onTap: () => Navigator.pop(ctx, ''),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    try {
      await EmployeeService.assignReportsTo(employee.email, picked);
      if (!mounted) return;
      final list = AppStore.instance.employees
          .map((p) => p.email.trim().toLowerCase() == me
              ? p.copyWith(reportsTo: picked.trim().toLowerCase())
              : p)
          .toList();
      AppStore.instance.setEmployees(list);
      setState(() {});
      AppFeedback.success(
          context,
          picked.isEmpty
              ? '${employee.fullName} no longer reports to anyone.'
              : '${employee.fullName} now reports to ${_managerName(employee.copyWith(reportsTo: picked))}.');
    } catch (e) {
      if (mounted) {
        AppFeedback.error(
            context, e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  /// A set-password link to send on WhatsApp instead of email: it isn't
  /// used up until the person presses "Set password", and no email limit
  /// applies.
  Future<void> _setPasswordLink(EmployeeProfile employee) async {
    String link;
    try {
      link = await EmployeeService.setPasswordLink(
        employee.email,
        designation: employee.designation,
        fullName: employee.fullName,
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.errorDetails(
        context,
        title: 'Could not create the link',
        message: e.toString().replaceFirst('Exception: ', ''),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    final name = employee.fullName.trim().isEmpty
        ? employee.email
        : employee.fullName.trim();
    final message = 'Hi $name, set your Fomra LandIQ password here: $link';
    final digits = employee.phone.replaceAll(RegExp(r'\D'), '');
    final phone = digits.length == 10 ? '91$digits' : digits;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set-password link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Copied. Send it to $name on WhatsApp. It works once, when '
              'they press "Set password" (opening or previewing it does not '
              'use it up).',
              style: TextStyle(fontSize: 13, color: context.fomraTextSecondary),
            ),
            const SizedBox(height: 12),
            SelectableText(link, style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(
                Uri.parse('https://wa.me/${phone.length >= 12 ? phone : ''}'
                    '?text=${Uri.encodeComponent(message)}'),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Send on WhatsApp'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRemoveAccess(EmployeeProfile employee) async {
    final reports = TeamHierarchy.directReports(employee.email).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        title: const Text('Delete user?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${employee.fullName} (${employee.email}) will be permanently '
              'deleted — their login, their profile, and their place in every '
              'dropdown, team, report and dashboard. They will not be able to '
              'sign in again.',
            ),
            if (reports > 0) ...[
              const SizedBox(height: 12),
              Text(
                '$reports team member${reports == 1 ? '' : 's'} reporting to '
                'them will become unassigned, ready to move to another manager '
                'in Team Management.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Sites they added are kept for the record.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Delete user'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await EmployeeService.deleteEmployee(employee.id);
      AppStore.instance.removeEmployee(employee.id);
      if (!mounted) return;
      AppFeedback.success(context, '${employee.fullName} deleted');
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, e.toString().replaceFirst('Exception: ', ''));
    }
  }

  /// Access the app as [employee] from this page — no separate Access as User
  /// screen. Confirmation + audit log via [AccessAsUser].
  Future<void> _accessAsUser(EmployeeProfile employee) async {
    if (employee.status != EmployeeStatus.active) {
      AppFeedback.info(context, 'Only active users can be accessed.');
      return;
    }
    final role = employee.designation.trim().isEmpty
        ? EmployeeDesignations.executive
        : employee.designation.trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        icon: Icon(Icons.visibility_outlined, color: AppColors.warning),
        title: const Text('Access as this user?'),
        content: Text(
          'You will use the app exactly as ${employee.fullName} '
          '($role) sees it — their dashboard, menus, leads and reports. '
          'A banner will let you return to management anytime.',
          style: TextStyle(fontSize: 13, color: context.fomraTextSecondary),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Access'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AccessAsUser.start(employee);
    if (!mounted) return;
    fomraNavigateHome(context);
  }

  /// Change designation. With Role Hierarchy ON: Executive / RM / Head.
  /// With Role Hierarchy OFF: Employee only (flat org).
  Future<void> _changeRole(EmployeeProfile employee) async {
    final roles = _hierarchyOn
        ? const [
            EmployeeDesignations.executive,
            EmployeeDesignations.reportingManager,
            EmployeeDesignations.head,
          ]
        : const [
            EmployeeDesignations.executive,
          ];
    final current = employee.designation.trim().isEmpty
        ? EmployeeDesignations.executive
        : employee.designation.trim();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.fomraSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.fomraBorder,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Change role',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _hierarchyOn
                    ? employee.fullName
                    : '${employee.fullName} · Role Hierarchy is off '
                        '(Employee ↔ Management only)',
                style: TextStyle(
                  fontSize: 13,
                  color: context.fomraTextSecondary,
                ),
              ),
              const SizedBox(height: 12),
              for (final role in roles)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    role == current
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: role == current
                        ? AppColors.primary
                        : context.fomraTextTertiary,
                  ),
                  title: Text(
                    role == EmployeeDesignations.executive
                        ? 'Employee (Executive)'
                        : role,
                    style: TextStyle(
                      fontWeight:
                          role == current ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, role),
                ),
              if (!_hierarchyOn &&
                  (current == EmployeeDesignations.reportingManager ||
                      current == EmployeeDesignations.head)) ...[
                const SizedBox(height: 4),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.arrow_downward_rounded,
                    color: AppColors.warning,
                  ),
                  title: const Text('Set to Employee (Executive)'),
                  subtitle: Text(
                    'Currently $current — hierarchy roles are disabled.',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.fomraTextSecondary,
                    ),
                  ),
                  onTap: () =>
                      Navigator.pop(ctx, EmployeeDesignations.executive),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == current || !mounted) return;
    try {
      await EmployeeService.updateDesignation(employee.email, picked);
      if (!mounted) return;
      setState(() {});
      AppFeedback.success(
        context,
        '${employee.fullName} is now $picked.',
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, e.toString().replaceFirst('Exception: ', ''));
    }
  }

  List<EmployeeProfile> get _employees => AppStore.instance.employees;

  List<EmployeeProfile> get _filtered {
    final q = _search.trim().toLowerCase();
    return _employees.where((e) {
      if (!_roleFilter.matches(e)) return false;
      if (q.isEmpty) return true;
      return e.fullName.toLowerCase().contains(q) ||
          e.email.toLowerCase().contains(q) ||
          e.phone.contains(q) ||
          e.designation.toLowerCase().contains(q);
    }).toList();
  }

  Widget _roleFilterChips(BuildContext context) {
    final filters = _hierarchyOn
        ? _RoleFilter.values
        : const [_RoleFilter.all, _RoleFilter.executive];
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in filters) ...[
            ChoiceChip(
              label: Text(
                f == _RoleFilter.executive && !_hierarchyOn
                    ? 'Employee'
                    : f.label,
              ),
              selected: _roleFilter == f,
              onSelected: (_) => setState(() => _roleFilter = f),
              showCheckmark: false,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _roleFilter == f
                    ? Colors.white
                    : context.fomraTextSecondary,
              ),
              backgroundColor: context.fomraSurfaceVar.withValues(alpha: 0.7),
              selectedColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide.none,
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!AuthService.instance.isManagement) {
      return Center(
        child: Padding(
          padding: FomraLayout.pagePadding(context),
          child: Text(
            'Employee management is available to management only.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.fomraTextSecondary),
          ),
        ),
      );
    }

    final pagePad = FomraLayout.pagePadding(context);

    final header = Padding(
      padding: pagePad.copyWith(bottom: 8),
      child: PortalFadeSection(
        index: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 640;
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      EmployeeManagementSearchBar(
                        onChanged: (v) => setState(() => _search = v),
                      ),
                      const SizedBox(height: 10),
                      EmployeeManagementAddButton(
                        onPressed: _openAddEmployee,
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(
                      child: EmployeeManagementSearchBar(
                        onChanged: (v) => setState(() => _search = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    EmployeeManagementAddButton(
                      onPressed: _openAddEmployee,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _roleFilterChips(context),
          ],
        ),
      ),
    );

    // Full-width list so the scrollbar sits at the window edge; the header and
    // list items stay centered (~94% width) like the home page.
    return LayoutBuilder(
      builder: (context, constraints) {
        final side =
            FomraLayout.isDesktop(context) ? constraints.maxWidth * 0.03 : 0.0;
        final listPad = pagePad.copyWith(top: 0, bottom: 24);
        return Column(
          children: [
            portalPageWidthConstraint(context, header),
            Expanded(
              child: _loading
                  ? const _EmployeeLoadingSkeleton()
                  : _loadError != null
                      ? portalPageWidthConstraint(
                          context,
                          EmptyState(
                            icon: Icons.cloud_off_outlined,
                            title: 'Couldn’t load employees',
                            message: _loadError,
                            action: PrimaryButton(
                              label: 'Retry',
                              icon: Icons.refresh,
                              onPressed: _loadEmployees,
                            ),
                          ),
                        )
                      : _filtered.isEmpty
                          ? portalPageWidthConstraint(
                              context,
                              EmptyState(
                                icon: Icons.groups_outlined,
                                title: _employees.isEmpty
                                    ? 'No employees yet'
                                    : 'No matches',
                                message: _employees.isEmpty
                                    ? 'Add an employee profile to get started.'
                                    : 'Try a different search or role filter.',
                                action: _employees.isEmpty
                                    ? PrimaryButton(
                                        label: 'Add Employee',
                                        icon: Icons.person_add_outlined,
                                        onPressed: _openAddEmployee,
                                      )
                                    : null,
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _loadEmployees,
                              child: ListView.builder(
                                padding: EdgeInsets.fromLTRB(
                                    listPad.left + side,
                                    listPad.top,
                                    listPad.right + side,
                                    listPad.bottom),
                                itemCount: _filtered.length,
                                itemBuilder: (_, i) => PortalFadeSection(
                                  index: i.clamp(0, 6),
                                  child: EmployeeManagementCard(
                                    employee: _filtered[i],
                                    onRemoveAccess: () =>
                                        _confirmRemoveAccess(_filtered[i]),
                                    onResendInvite: () =>
                                        _resendInvite(_filtered[i]),
                                    onCopyLink: () =>
                                        _setPasswordLink(_filtered[i]),
                                    reportsToName:
                                        _managerName(_filtered[i]),
                                    onReportsTo: _hierarchyOn &&
                                            _filtered[i].designation !=
                                                EmployeeDesignations.head
                                        ? () => _pickReportsTo(_filtered[i])
                                        : null,
                                    onAccess: () => _accessAsUser(_filtered[i]),
                                    onChangeRole: () =>
                                        _changeRole(_filtered[i]),
                                  ),
                                ),
                              ),
                            ),
            ),
          ],
        );
      },
    );
  }
}

class _EmployeeLoadingSkeleton extends StatelessWidget {
  const _EmployeeLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: FomraLayout.pagePadding(context),
      children: List.generate(
        6,
        (_) => const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: LoadingSkeleton(height: 96, radius: 16),
        ),
      ),
    );
  }
}
