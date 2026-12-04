
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models/appointment_model.dart';
import '../../core/providers/service_providers.dart';

/// Shows the reschedule dialog for [appointment].
///
/// Returns `true` if the appointment was successfully rescheduled,
/// `false` if the user cancelled or the update failed.
Future<bool> showRescheduleDialog(
  BuildContext context,
  WidgetRef ref,
  AppointmentModel appointment,
) async {
  DateTime newDay = appointment.slot;
  String newPeriod = appointment.slotPeriod ?? 'morning';

  final theme = Theme.of(context);
  final colors = theme.colorScheme;

  final ok = await showDialog<bool>(
    context: context,
    builder: (dctx) => StatefulBuilder(
      builder: (dialogContext, setD) {
        final dialogTheme = Theme.of(dialogContext);
        final dialogColors = dialogTheme.colorScheme;

        return AlertDialog(
          backgroundColor: dialogColors.surface,
          title: Text(
            'Reschedule',
            style: dialogTheme.textTheme.titleLarge?.copyWith(
              color: dialogColors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Day',
                  style: dialogTheme.textTheme.labelLarge?.copyWith(
                    color: dialogColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        DateFormat('EEE, dd MMM yyyy').format(newDay),
                        style: dialogTheme.textTheme.bodyLarge?.copyWith(
                          color: dialogColors.onSurface,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final now = DateTime.now();
                        final today = DateTime(
                          now.year,
                          now.month,
                          now.day,
                        );

                        final initial = DateTime(
                          newDay.year,
                          newDay.month,
                          newDay.day,
                        );

                        final selectedDate = await showDatePicker(
                          context: dialogContext,
                          initialDate: initial.isBefore(today)
                              ? today
                              : initial,
                          firstDate: today,
                          lastDate: today.add(
                            const Duration(days: 180),
                          ),
                        );

                        if (selectedDate == null) return;

                        setD(() => newDay = selectedDate);
                      },
                      child: const Text('Change'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Slot',
                  style: dialogTheme.textTheme.labelLarge?.copyWith(
                    color: dialogColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['morning', 'afternoon', 'evening']
                      .map(
                        (period) => ChoiceChip(
                          label: Text(
                            period[0].toUpperCase() +
                                period.substring(1),
                          ),
                          selected: newPeriod == period,
                          selectedColor: dialogColors.primaryContainer,
                          backgroundColor:
                              dialogColors.surfaceContainerLow,
                          labelStyle:
                              dialogTheme.textTheme.labelLarge?.copyWith(
                            color: newPeriod == period
                                ? dialogColors.onPrimaryContainer
                                : dialogColors.onSurfaceVariant,
                            fontWeight: newPeriod == period
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                          side: BorderSide(
                            color: newPeriod == period
                                ? dialogColors.primary
                                : dialogColors.outlineVariant,
                          ),
                          onSelected: (_) {
                            setD(() => newPeriod = period);
                          },
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                Text(
                  'Patient will be asked to re-confirm the new slot.',
                  style: dialogTheme.textTheme.bodySmall?.copyWith(
                    color: dialogColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Reschedule'),
            ),
          ],
        );
      },
    ),
  );

  if (ok != true) return false;

  final (newSlotStart, _) =
      AppointmentModel.slotWindow(newDay, newPeriod);

  try {
    await ref.read(appointmentServiceProvider).rescheduleAppointment(
          docId: appointment.docId,
          newSlot: newSlotStart,
          newSlotPeriod: newPeriod,
          resetConfirmation: true,
        );
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not reschedule: $e'),
          backgroundColor: colors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return false;
  }
}
