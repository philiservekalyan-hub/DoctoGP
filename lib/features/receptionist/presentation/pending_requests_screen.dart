
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/models/appointment_request_model.dart';
import '../../../core/services/appointment_request_service.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

final requestServiceProvider =
    Provider<AppointmentRequestService>(
  (ref) => AppointmentRequestService(),
);

final pendingRequestsProvider =
    StreamProvider.autoDispose<List<AppointmentRequestModel>>((ref) {
  return ref.watch(requestServiceProvider).watchPendingRequests();
});

/// Streams all doctors (and owner-doctors) in the given clinic.
/// Owners only count as doctors if their user doc has `isDoctor: true`.
final clinicDoctorsProvider =
    StreamProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
  (ref, clinicId) {
    if (clinicId.isEmpty) return const Stream.empty();

    return FirebaseFirestore.instance
        .collection('users')
        .where('clinicId', isEqualTo: clinicId)
        .where('role', whereIn: ['doctor', 'owner'])
        .snapshots()
        .map((snap) {
      final docs = snap.docs
          .map((d) => <String, dynamic>{
                'uid': d.id,
                ...d.data(),
              })
          .where((m) {
        final role = '${m['role'] ?? ''}';

        if (role == 'owner') {
          return m['isDoctor'] == true;
        }

        return role == 'doctor';
      }).toList();

      docs.sort(
        (a, b) => '${a['name'] ?? ''}'
            .toLowerCase()
            .compareTo('${b['name'] ?? ''}'.toLowerCase()),
      );

      return docs;
    });
  },
);

class PendingRequestsScreen extends ConsumerWidget {
  const PendingRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final async = ref.watch(pendingRequestsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(
        title: 'Appointment requests',
      ),
      body: SafeArea(
        child: async.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 40,
                    color: colors.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Unable to load requests',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$e',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          data: (reqs) {
            if (reqs.isEmpty) {
              return const EmptyState(
                icon: Icons.inbox_rounded,
                title: 'No pending requests',
                subtitle:
                    'New appointment requests from patients will appear here.',
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: reqs.length,
              itemBuilder: (context, i) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _requestCard(context, ref, reqs[i]),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _requestCard(
    BuildContext context,
    WidgetRef ref,
    AppointmentRequestModel request,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final warning = colors.tertiary;
    final borderColor = colors.outlineVariant;

    return GlassCard(
      borderColor: warning.withOpacity(0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  request.patientName,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: warning.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Pending',
                  style: textTheme.labelSmall?.copyWith(
                    color: warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${request.patientId} • ${request.patientPhone ?? 'No phone'}',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            request.reason,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
          if (request.preferredTimeOfDay != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Preferred: ${request.preferredTimeOfDay}',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _rejectDialog(
                    context,
                    ref,
                    request,
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                  ),
                  label: const Text('Reject'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.error,
                    side: BorderSide(
                      color: colors.error,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _assignDialog(
                    context,
                    ref,
                    request,
                  ),
                  icon: const Icon(
                    Icons.check_rounded,
                    size: 18,
                  ),
                  label: const Text('Assign'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _assignDialog(
    BuildContext context,
    WidgetRef ref,
    AppointmentRequestModel request,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final clinicId = request.clinicId ?? '';

    if (clinicId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'This request has no clinic. Cannot assign.',
          ),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    // Load doctors once before displaying the assignment dialog.
    List<Map<String, dynamic>> doctors;

    try {
      doctors = await ref.read(
        clinicDoctorsProvider(clinicId).future,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not load doctors: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;

    if (doctors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'No doctors found in this clinic.',
          ),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    String? selectedUid =
        doctors.length == 1 ? doctors.first['uid'] as String : null;

    DateTime slotDay = DateTime.now().add(
      const Duration(days: 1),
    );

    String slotPeriod = 'morning';

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            backgroundColor: colors.surface,
            title: Text(
              'Assign appointment',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    request.patientName,
                    style: textTheme.titleSmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    request.patientId,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),

                  Text(
                    'Assign to',
                    style: textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),

                  DropdownButtonFormField<String>(
                    value: selectedUid,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      hintText: 'Select doctor',
                      prefixIcon: Icon(Icons.medical_services_outlined),
                    ),
                    items: doctors.map((doctor) {
                      return DropdownMenuItem<String>(
                        value: doctor['uid'] as String,
                        child: Text(
                          _doctorLabel(doctor),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setDialogState(() {
                        selectedUid = value;
                      });
                    },
                  ),

                  if (doctors.length == 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Only one doctor in this clinic — auto-selected.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),

                  const SizedBox(height: 20),

                  Text(
                    'Day',
                    style: textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            DateFormat('EEE, dd MMM yyyy')
                                .format(slotDay),
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.onSurface,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final now = DateTime.now();

                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: slotDay,
                              firstDate: DateTime(
                                now.year,
                                now.month,
                                now.day,
                              ),
                              lastDate: now.add(
                                const Duration(days: 180),
                              ),
                            );

                            if (picked == null) return;

                            setDialogState(() {
                              slotDay = picked;
                            });
                          },
                          child: const Text('Change'),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  Text(
                    'Slot',
                    style: textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      'morning',
                      'afternoon',
                      'evening',
                    ].map((period) {
                      final selected = slotPeriod == period;

                      return ChoiceChip(
                        label: Text(
                          period[0].toUpperCase() +
                              period.substring(1),
                        ),
                        selected: selected,
                        showCheckmark: false,
                        selectedColor: colors.primaryContainer,
                        backgroundColor: colors.surface,
                        labelStyle: TextStyle(
                          color: selected
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                        side: BorderSide(
                          color: selected
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                        onSelected: (_) {
                          setDialogState(() {
                            slotPeriod = period;
                          });
                        },
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Icon(
                        Icons.access_time_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _periodWindowLabel(slotPeriod),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedUid == null
                    ? null
                    : () {
                        Navigator.pop(dialogContext, true);
                      },
                child: const Text('Confirm assignment'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true || selectedUid == null) return;

    final chosen = doctors.firstWhere(
      (doctor) => doctor['uid'] == selectedUid,
      orElse: () => const <String, dynamic>{},
    );

    final doctorName = '${chosen['name'] ?? 'Doctor'}';

    final (slotStart, _) =
        AppointmentModel.slotWindow(slotDay, slotPeriod);

    try {
      await ref.read(requestServiceProvider).approveRequest(
            request: request,
            doctorDocId: selectedUid!,
            doctorName: doctorName,
            slot: slotStart,
            slotPeriod: slotPeriod,
          );

      // Refresh the routed-to-doctor section on the dashboard.
      ref.invalidate(upcomingAppointmentsProvider);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Assigned to $doctorName.'),
            backgroundColor: colors.primary,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not assign: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }

  /// "Name • Specialization" — falls back if specialization is missing.
  String _doctorLabel(Map<String, dynamic> doctor) {
    final name = '${doctor['name'] ?? 'Unnamed'}';
    final specialization =
        '${doctor['specialization'] ?? ''}'.trim();

    return specialization.isEmpty
        ? name
        : '$name • $specialization';
  }

  String _periodWindowLabel(String period) {
    switch (period) {
      case 'morning':
        return '9:00 AM – 12:00 PM';
      case 'afternoon':
        return '1:00 PM – 4:00 PM';
      case 'evening':
        return '5:00 PM – 8:00 PM';
      default:
        return '';
    }
  }

  Future<void> _rejectDialog(
    BuildContext context,
    WidgetRef ref,
    AppointmentRequestModel request,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final reasonController = TextEditingController();

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.surface,
          title: Text(
            'Reject request',
            style: textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: TextField(
            controller: reasonController,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'Enter a reason for rejecting this request',
              alignLabelWithHint: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Reject request'),
            ),
          ],
        ),
      );

      if (ok != true) return;

      await ref.read(requestServiceProvider).rejectRequest(
            request.docId,
            reason: reasonController.text.trim().isEmpty
                ? null
                : reasonController.text.trim(),
          );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Appointment request rejected.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not reject: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    } finally {
      reasonController.dispose();
    }
  }
}
