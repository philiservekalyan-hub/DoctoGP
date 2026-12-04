
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/theme_provider.dart';
import '../../core/models/user_model.dart';
import '../../core/services/clinic_service.dart';

import 'logout_helper.dart';
import 'role_chip.dart';

class ClinicAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget>? extraActions;
  final bool showBackButton;

  const ClinicAppBar({
    super.key,
    required this.title,
    this.extraActions,
    this.showBackButton = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final textMuted = colors.onSurfaceVariant;

    // Current user
    final user = ref.watch(currentUserProvider).valueOrNull;

    // Current clinic
    final clinicAsync = ref.watch(currentClinicProvider);

    final clinicName = user?.role == UserRole.admin
        ? 'STAT Admin'
        : user?.role == UserRole.chemist
            ? 'STAT Pharmacy'
            : clinicAsync.maybeWhen(
                data: (c) => c?.name ?? 'Clinic',
                orElse: () => 'Clinic',
              );

    final roleLabel = user?.roleLabel ?? '';
    final roleColor = _roleColor(user?.role, textMuted);
    final roleIcon = _roleIcon(user?.role);

    final screenWidth = MediaQuery.of(context).size.width;
    final showRoleChip = roleLabel.isNotEmpty && screenWidth >= 400;

    return AppBar(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 64,
      automaticallyImplyLeading: showBackButton,
      titleSpacing: 8,

      title: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              'assets/images/icon.png',
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) {
                return Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        colors.primary,
                        colors.secondary,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.local_hospital_rounded,
                    color: colors.onPrimary,
                    size: 18,
                  ),
                );
              },
            ),
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  clinicName,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),

                const SizedBox(height: 1),

                Text(
                  title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: textMuted,
                    fontSize: 11,
                    letterSpacing: 0.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),

      actions: [
        ...?extraActions,

        // Theme toggle
        IconButton(
          tooltip: theme.brightness == Brightness.dark
              ? 'Switch to light'
              : 'Switch to dark',
          icon: Icon(
            theme.brightness == Brightness.dark
                ? Icons.light_mode_rounded
                : Icons.dark_mode_rounded,
            color: colors.onSurface,
            size: 20,
          ),
          onPressed: () {
            ref.read(themeModeProvider.notifier).toggle();
          },
        ),

        // Role chip
        if (showRoleChip)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: RoleChip(
              label: roleLabel,
              color: roleColor,
              icon: roleIcon,
            ),
          ),

        // Clinic settings (receptionist only)
        if (user?.role == UserRole.receptionist)
          IconButton(
            tooltip: 'Clinic settings',
            icon: Icon(
              Icons.settings_outlined,
              color: textMuted,
              size: 20,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 36,
            ),
            onPressed: () {
              context.push('/clinic-settings');
            },
          ),

        // Sign out
        IconButton(
          tooltip: 'Sign out',
          icon: Icon(
            Icons.logout_rounded,
            color: colors.error,
            size: 20,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 36,
          ),
          onPressed: () {
            LogoutHelper.confirmAndSignOut(
              context,
              ref,
              userName: user?.name,
            );
          },
        ),

        const SizedBox(width: 4),
      ],
    );
  }

  Color _roleColor(UserRole? role, Color fallback) {
    switch (role) {
      case UserRole.patient:
        return AppColors.patientAccent;
      case UserRole.owner:
        return AppColors.secondary;
      case UserRole.receptionist:
        return AppColors.receptionAccent;
      case UserRole.doctor:
        return AppColors.doctorAccent;
      case UserRole.nurse:
        return AppColors.nurseAccent;
      case UserRole.lab:
        return AppColors.labAccent;
      case UserRole.admin:
        return AppColors.secondary;
      case UserRole.chemist:
        return AppColors.patientAccent;
      default:
        return fallback;
    }
  }

  IconData _roleIcon(UserRole? role) {
    switch (role) {
      case UserRole.patient:
        return Icons.person_rounded;
      case UserRole.owner:
        return Icons.business_center_rounded;
      case UserRole.receptionist:
        return Icons.support_agent_rounded;
      case UserRole.doctor:
        return Icons.medical_services_rounded;
      case UserRole.nurse:
        return Icons.volunteer_activism_rounded;
      case UserRole.lab:
        return Icons.science_rounded;
      case UserRole.admin:
        return Icons.shield_rounded;
      case UserRole.chemist:
        return Icons.local_pharmacy_rounded;
      default:
        return Icons.person_outline_rounded;
    }
  }
}
