import 'package:flutter/material.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../localization/app_localizations.dart';

/// Computes strictly role-adaptive navigation items across P0 and P1 modules.
/// Note: Server always enforces resource-level authorization independently of UI visibility.
List<OmegaNavItem> buildRoleNavItems(List<String> roles, AppLocalizations l10n) {
  final lower = roles.map((r) => r.toLowerCase()).toSet();
  final items = _roleItems(lower, l10n);
  const chatRoles = {'schooladmin', 'principal', 'teacher', 'admissionclerk',
    'cashier', 'accountant', 'librarian', 'transportclerk', 'guardian'};
  if (lower.any(chatRoles.contains)) {
    items.add(const OmegaNavItem(label: 'Chat', icon: Icons.forum_outlined, route: '/chat'));
  }
  return items;
}

List<OmegaNavItem> _roleItems(Set<String> lower, AppLocalizations l10n) {

  if (lower.contains('guardian') || lower.contains('student')) {
    return [
      OmegaNavItem(label: l10n.t('parentPortal'), icon: Icons.family_restroom, route: '/parent'),
      OmegaNavItem(label: l10n.t('attendance'), icon: Icons.fact_check_outlined, route: '/attendance'),
      OmegaNavItem(label: l10n.t('familyFees'), icon: Icons.payments_outlined, route: '/fees'),
      OmegaNavItem(label: l10n.t('exams'), icon: Icons.assignment_outlined, route: '/exams'),
      OmegaNavItem(label: l10n.t('homework'), icon: Icons.assignment_turned_in_outlined, route: '/lms'),
      OmegaNavItem(label: l10n.t('timetable'), icon: Icons.schedule_outlined, route: '/timetable'),
      OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
    ];
  }

  if (lower.contains('auditor')) {
    return [
      OmegaNavItem(label: l10n.t('dashboard'), icon: Icons.dashboard_outlined, route: '/dashboard'),
      OmegaNavItem(label: l10n.t('students'), icon: Icons.people_outline, route: '/students'),
      OmegaNavItem(label: l10n.t('reports'), icon: Icons.bar_chart_outlined, route: '/reports'),
    ];
  }

  if (lower.contains('librarian') && !lower.contains('schooladmin') && !lower.contains('principal')) {
    return [
      OmegaNavItem(label: l10n.t('campusOps'), icon: Icons.menu_book_outlined, route: '/campus'),
      OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
    ];
  }

  if (lower.contains('transportclerk') && !lower.contains('schooladmin') && !lower.contains('principal')) {
    return [
      OmegaNavItem(label: l10n.t('campusOps'), icon: Icons.directions_bus_outlined, route: '/campus-transport'),
      OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
    ];
  }

  if (lower.contains('teacher') && !lower.contains('schooladmin') && !lower.contains('principal')) {
    return [
      OmegaNavItem(label: l10n.t('dashboard'), icon: Icons.dashboard_outlined, route: '/dashboard'),
      OmegaNavItem(label: l10n.t('students'), icon: Icons.people_outline, route: '/students'),
      OmegaNavItem(label: l10n.t('attendance'), icon: Icons.fact_check_outlined, route: '/attendance'),
      OmegaNavItem(label: l10n.t('exams'), icon: Icons.assignment_outlined, route: '/exams'),
      OmegaNavItem(label: l10n.t('timetable'), icon: Icons.schedule_outlined, route: '/timetable'),
      OmegaNavItem(label: l10n.t('homework'), icon: Icons.assignment_turned_in_outlined, route: '/lms'),
      OmegaNavItem(label: l10n.t('smartboards'), icon: Icons.co_present_outlined, route: '/smartboards'),
      OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
      OmegaNavItem(label: l10n.t('myStaffPortal'), icon: Icons.badge_outlined, route: '/staff-self-service'),
    ];
  }

  if ((lower.contains('cashier') || lower.contains('accountant')) &&
      !lower.contains('schooladmin') &&
      !lower.contains('principal')) {
    return [
      OmegaNavItem(label: l10n.t('dashboard'), icon: Icons.dashboard_outlined, route: '/dashboard'),
      OmegaNavItem(label: l10n.t('fees'), icon: Icons.payments_outlined, route: '/fees'),
      if (lower.contains('accountant'))
        OmegaNavItem(label: l10n.t('campusOps'), icon: Icons.inventory_2_outlined, route: '/campus'),
      if (lower.contains('accountant'))
        OmegaNavItem(label: l10n.t('hrPayroll'), icon: Icons.account_balance_wallet_outlined, route: '/hr-payroll'),
      OmegaNavItem(label: l10n.t('reports'), icon: Icons.bar_chart_outlined, route: '/reports'),
    ];
  }

  if (!lower.contains('schooladmin') && !lower.contains('principal')) {
    return [
      if (lower.contains('admissionclerk')) ...[
        OmegaNavItem(label: l10n.t('admissions'), icon: Icons.how_to_reg_outlined, route: '/admissions'),
        OmegaNavItem(label: l10n.t('students'), icon: Icons.people_outline, route: '/students'),
      ],
      if (lower.contains('technicalsupport'))
        OmegaNavItem(label: l10n.t('serverManager'), icon: Icons.dns_outlined, route: '/server'),
      OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
    ];
  }

  return [
    OmegaNavItem(label: l10n.t('dashboard'), icon: Icons.dashboard_outlined, route: '/dashboard'),
    OmegaNavItem(label: l10n.t('settings'), icon: Icons.settings_outlined, route: '/school'),
    OmegaNavItem(label: l10n.t('admissions'), icon: Icons.how_to_reg_outlined, route: '/admissions'),
    OmegaNavItem(label: l10n.t('students'), icon: Icons.people_outline, route: '/students'),
    OmegaNavItem(label: l10n.t('attendance'), icon: Icons.fact_check_outlined, route: '/attendance'),
    OmegaNavItem(label: l10n.t('fees'), icon: Icons.payments_outlined, route: '/fees'),
    OmegaNavItem(label: l10n.t('exams'), icon: Icons.assignment_outlined, route: '/exams'),
    OmegaNavItem(label: l10n.t('timetable'), icon: Icons.schedule_outlined, route: '/timetable'),
    OmegaNavItem(label: l10n.t('hrPayroll'), icon: Icons.account_balance_wallet_outlined, route: '/hr-payroll'),
    const OmegaNavItem(label: 'School office', icon: Icons.apartment_outlined, route: '/office'),
    OmegaNavItem(label: l10n.t('campusOps'), icon: Icons.domain_outlined, route: '/campus'),
    OmegaNavItem(label: l10n.t('homework'), icon: Icons.assignment_turned_in_outlined, route: '/lms'),
      OmegaNavItem(label: l10n.t('smartboards'), icon: Icons.co_present_outlined, route: '/smartboards'),
    OmegaNavItem(label: l10n.t('documents'), icon: Icons.badge_outlined, route: '/documents'),
    OmegaNavItem(label: l10n.t('notices'), icon: Icons.campaign_outlined, route: '/notices'),
    OmegaNavItem(label: l10n.t('reports'), icon: Icons.bar_chart_outlined, route: '/reports'),
    OmegaNavItem(label: l10n.t('serverManager'), icon: Icons.dns_outlined, route: '/server'),
  ];
}
