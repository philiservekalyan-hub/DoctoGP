
// lib/features/doctor/presentation/patient_history_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/models/disposition.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../domain/patient_history.dart';
import 'doctor_providers.dart';
import 'lab_order_history_screen.dart';

final patientHistoryProvider =
    StreamProvider.autoDispose.family<PatientHistory, String>((ref, id) {
  return ref.read(patientHistoryServiceProvider).watchPatientHistory(id);
});

class PatientHistoryScreen extends ConsumerWidget {
  final String patientDocId;
  final String? patientNameHint;

  const PatientHistoryScreen({
    super.key,
    required this.patientDocId,
    this.patientNameHint,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final historyAsync = ref.watch(patientHistoryProvider(patientDocId));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        title: historyAsync.maybeWhen(
          data: (h) => Text(
            h.patientName,
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          orElse: () => Text(
            patientNameHint ?? 'Patient history',
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ),
      ),
      body: historyAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Failed: $e',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (h) => RefreshIndicator(
          color: colors.primary,
          onRefresh: () async =>
              ref.invalidate(patientHistoryProvider(patientDocId)),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _summaryCard(context, h),
                const SizedBox(height: 16),
                _resumeButton(context, ref, h),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Last visit'),
                const SizedBox(height: 8),
                _lastVisitCard(context, h),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Active tests ordered'),
                const SizedBox(height: 8),
                _activeTests(context, h),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Timeline'),
                const SizedBox(height: 8),
                _timeline(context, h),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _resumeButton(
    BuildContext context,
    WidgetRef ref,
    PatientHistory h,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    AppointmentModel? live;

    for (final a in h.appointments) {
      if (a.status == AppointmentStatus.checkedIn ||
          a.status == AppointmentStatus.inConsult) {
        live = a;
        break;
      }
    }

    if (live == null) return const SizedBox.shrink();

    final liveAppointment = live;

    return GlassCard(
      borderColor: colors.tertiary.withOpacity(.4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          ref.read(selectedAppointmentProvider.notifier).state =
              liveAppointment;
          ref.read(doctorTabProvider.notifier).state = 1;
          Navigator.of(context).popUntil((r) => r.isFirst);
        },
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.tertiary.withOpacity(.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: colors.tertiary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Resume in-progress consultation',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      liveAppointment.statusLabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryCard(BuildContext context, PatientHistory h) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final totalVisits = h.appointments
        .where((a) => a.status == AppointmentStatus.completed)
        .length;
    final totalTests = h.allTests.length;

    return GlassCard(
      borderColor: colors.tertiary.withOpacity(.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: colors.tertiary.withOpacity(.15),
                child: Text(
                  _initials(h.patientName),
                  style: textTheme.titleLarge?.copyWith(
                    color: colors.tertiary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.patientName,
                      style: textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'ID: ${h.patientCode}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _metric(context, 'Visits', '$totalVisits')),
              Expanded(child: _metric(context, 'Tests', '$totalTests')),
              Expanded(
                child: _metric(
                  context,
                  'Pending',
                  '${h.pendingTests.length}',
                  color: h.pendingTests.isEmpty
                      ? colors.tertiary
                      : colors.secondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value, {
    Color? color,
  }) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: textTheme.titleLarge?.copyWith(
            color: color ?? colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(' ');

    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();

    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  Widget _lastVisitCard(BuildContext context, PatientHistory h) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final last = h.lastConsultation;
    final visit = h.lastVisit;

    if (last == null && visit == null) {
      return GlassCard(
        child: Column(
          children: [
            Icon(
              Icons.history_toggle_off_rounded,
              size: 34,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 10),
            Text(
              'No previous visits',
              style: textTheme.titleMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'This will be the first consultation.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final when = last?.startedAt ?? last?.createdAt ?? visit!.slot;
    final disp = dispositionFromString(last?.disposition);

    return GlassCard(
      borderColor: colors.primary.withOpacity(.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_note_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  DateFormat('EEE, dd MMM yyyy • hh:mm a').format(when),
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (disp != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colors.tertiary.withOpacity(.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    disp.label,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.tertiary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (visit?.consultationFees != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: colors.secondary.withOpacity(.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Fees ₹${visit!.consultationFees!.toStringAsFixed(0)} · '
                '${visit.paymentStatusLabel}',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (last != null) ...[
            _field(context, 'Chief complaint', last.chiefComplaint),

            // ICD-10 coded diagnosis, with free-text fallback.
            if ((last.diagnosisCode ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              _icdField(
                context,
                last.diagnosisCode!,
                last.diagnosisText,
              ),
            ] else if (last.diagnosis?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              _field(context, 'Diagnosis', last.diagnosis),
            ],

            if (last.symptoms?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              _field(context, 'Symptoms', last.symptoms),
            ],
            if (last.vitals.isNotEmpty) ...[
              const SizedBox(height: 10),
              _field(
                context,
                'Vitals',
                last.vitals.entries
                    .map((e) => '${e.key}: ${e.value}')
                    .join('  •  '),
              ),
            ],
            const SizedBox(height: 10),
            _field(context, "Doctor's note", last.notes),
            if (last.rx != null && last.rx!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              _field(context, 'Prescription', last.rx!),
            ],
            if (last.medications.isNotEmpty) ...[
              const SizedBox(height: 10),
              _field(
                context,
                'Medications',
                last.medications
                    .map((m) =>
                        '${m.name} ${m.dose} ${m.frequency}'.trim())
                    .join('  •  '),
              ),
            ],
            if (last.followUpPlan != null &&
                last.followUpPlan!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              _field(context, 'Follow-up plan', last.followUpPlan!),
            ],
          ] else ...[
            _field(
              context,
              'Chief complaint',
              visit!.chiefComplaint ?? 'Not recorded',
            ),
            const SizedBox(height: 10),
            _field(context, 'Status', visit.statusLabel),
          ],
        ],
      ),
    );
  }

  Widget _field(BuildContext context, String label, String? value) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          (value == null || value.trim().isEmpty) ? '—' : value,
          style: textTheme.bodyMedium?.copyWith(
            color: colors.onSurface,
          ),
        ),
      ],
    );
  }

  /// ICD-10 coded diagnosis — code in a pill, description below.
  Widget _icdField(
    BuildContext context,
    String code,
    String? description,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Diagnosis (ICD-10)',
          style: textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: colors.primary.withOpacity(.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                code,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                description ?? '',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _activeTests(BuildContext context, PatientHistory h) {
    // Report-release gate:
    // Only show lab orders whose report is either:
    // - NOT yet ready (in-progress pipeline), OR
    // - ready AND released by the receptionist.
    //
    // Excludes reports that are ready but unreleased.
    final visible = h.pendingTests.where((o) {
      if (o.status == LabOrderStatus.ready && !o.released) return false;
      return true;
    }).toList();

    if (visible.isEmpty) {
      return GlassCard(
        child: Text(
          'No active lab orders for this patient.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return Column(
      children: visible
          .map(
            (o) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _labRow(context, h, o),
            ),
          )
          .toList(),
    );
  }

  Widget _labRow(
    BuildContext context,
    PatientHistory h,
    LabOrderModel o,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final color = switch (o.status) {
      LabOrderStatus.ready => colors.tertiary,
      LabOrderStatus.processing => colors.secondary,
      LabOrderStatus.cancelled || LabOrderStatus.noShow => colors.error,
      _ => colors.primary,
    };

    final dateLabel = o.orderedAt == null
        ? '—'
        : DateFormat('dd MMM').format(o.orderedAt!);

    return GlassCard(
      borderColor: color.withOpacity(.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LabOrderHistoryScreen(
              patientDocId: h.patientDocId,
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withOpacity(.13),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.science_outlined,
                size: 18,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    o.testsSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${o.labName} • $dateLabel',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: color.withOpacity(.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                o.statusLabel,
                style: textTheme.bodySmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeline(BuildContext context, PatientHistory h) {
    final entries = h.timeline;

    if (entries.isEmpty) {
      return GlassCard(
        child: Text(
          'No consultation history yet.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < entries.length; i++)
          _timelineTile(
            context,
            entries[i],
            isLast: i == entries.length - 1,
          ),
      ],
    );
  }

  Widget _timelineTile(
    BuildContext context,
    HistoryEntry e, {
    required bool isLast,
  }) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final isConsult = e.consult != null;

    final title = isConsult
        ? (e.consult!.chiefComplaint?.trim().isNotEmpty == true
            ? e.consult!.chiefComplaint!
            : 'Consultation')
        : (e.visit!.chiefComplaint ?? e.visit!.statusLabel);

    final subtitle = isConsult
        ? (e.consult!.notes ?? 'No notes')
        : '${e.visit!.statusLabel} • '
            '${(e.visit!.type ?? '').replaceAll('_', ' ')}';

    final dotColor = isConsult ? colors.tertiary : colors.primary;

    final icdCode = isConsult ? e.consult!.diagnosisCode : null;
    final icdText = isConsult ? e.consult!.diagnosisText : null;

    final disp = isConsult
        ? dispositionFromString(e.consult!.disposition)
        : null;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    color: colors.outlineVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
              child: GlassCard(
                borderColor: dotColor.withOpacity(.25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            DateFormat('dd MMM yyyy • hh:mm a')
                                .format(e.when),
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (disp != null) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              disp.label,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Text(
                          isConsult ? 'Consult' : 'Visit',
                          style: textTheme.bodySmall?.copyWith(
                            color: dotColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    // ICD-10 chip on timeline tile.
                    if ((icdCode ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withOpacity(.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              icdCode!,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              icdText ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (isConsult &&
                        (e.consult!.rx?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.medication_rounded,
                            size: 13,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              e.consult!.rx!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
