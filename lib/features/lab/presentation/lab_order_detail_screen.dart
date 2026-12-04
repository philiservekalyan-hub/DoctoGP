
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/models/subscription_access.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../subscription/widgets/subscription_gate.dart'
    show InactiveEntityCard;
import 'sample_label_preview.dart';

class LabOrderDetailScreen extends ConsumerStatefulWidget {
  final LabOrderModel order;

  const LabOrderDetailScreen({
    super.key,
    required this.order,
  });

  @override
  ConsumerState<LabOrderDetailScreen> createState() =>
      _LabOrderDetailScreenState();
}

class _LabOrderDetailScreenState
    extends ConsumerState<LabOrderDetailScreen> {
  late LabOrderModel _order;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
  }

  Future<void> _uploadReport() async {
    // Defense in depth: never upload while the lab is inactive.
    if (!_labActive) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Lab is inactive — report uploads are disabled until renewal.',
            ),
          ),
        );
      }
      return;
    }

    setState(() => _uploading = true);

    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );

      if (file == null) return;

      final Uint8List bytes = await file.readAsBytes();
      final safeName =
          file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

      final path =
          'labReports/${_order.docId}/${DateTime.now().millisecondsSinceEpoch}_$safeName';

      await FirebaseStorage.instance.ref(path).putData(
        bytes,
        SettableMetadata(
          contentType: _contentType(file.name),
          customMetadata: {
            'labOrderId': _order.docId,
            'uploadedAt': DateTime.now().toIso8601String(),
          },
        ),
      );

      final url =
          await FirebaseStorage.instance.ref(path).getDownloadURL();

      await ref.read(labServiceProvider).attachReport(
            orderId: _order.docId,
            reportUrl: url,
            reportStoragePath: path,
            reportFileName: file.name,
          );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Report uploaded and marked ready.'),
            backgroundColor: Theme.of(context).colorScheme.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _reprintLabels() async {
    if (!_labActive) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Lab is inactive — label reprint is disabled until renewal.',
            ),
          ),
        );
      }
      return;
    }

    if (_order.sampleGroups.isEmpty) return;

    final colors = Theme.of(context).colorScheme;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (_) => SampleLabelsPreviewSheet(
        order: _order,
        groups: _order.sampleGroups,
        collectedAt: _order.sampleCollectedAt ?? DateTime.now(),
      ),
    );
  }

  String _contentType(String name) {
    final lower = name.toLowerCase();

    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';

    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }

    return 'application/octet-stream';
  }

  // Lab-active flag
  bool get _labActive {
    final user = ref.read(currentUserProvider).valueOrNull;
    final labClinicId = user?.clinicId ?? '';

    if (labClinicId.isEmpty) return false;

    final access = ref.read(subscriptionAccessProvider((
      entityType: 'lab',
      entityId: labClinicId,
      planType: 'lab_monthly',
    )));

    return access.allows(SubscriptionFeature.createLabOrder);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    // Watch the access provider so the UI rebuilds when the subscription
    // flips between active and inactive mid-session.
    final labClinicId =
        ref.watch(currentUserProvider).valueOrNull?.clinicId ?? '';

    final labActive = labClinicId.isEmpty
        ? false
        : ref
            .watch(subscriptionAccessProvider((
              entityType: 'lab',
              entityId: labClinicId,
              planType: 'lab_monthly',
            )))
            .allows(SubscriptionFeature.createLabOrder);

    final canUpload =
        labActive && _order.status == LabOrderStatus.processing;

    final body = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _order.testsSummary,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _order.statusLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Patient: ${_order.patientName}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                Text(
                  'Patient ID: ${_order.patientId}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (_order.patientPhone != null)
                  Text(
                    'Phone: ${_order.patientPhone}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Ordered by: ${_order.doctorName}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (_order.orderedAt != null)
                  Text(
                    'On: ${DateFormat('EEE, dd MMM • hh:mm a').format(_order.orderedAt!)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          const SectionHeader(title: 'Tests'),
          const SizedBox(height: 8),

          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _order.tests.map((test) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.science_outlined,
                        color: colors.tertiary,
                        size: 16,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          test.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),

          if (_order.sampleGroups.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Sample labels'),
            const SizedBox(height: 8),

            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.qr_code_2_rounded,
                        color: colors.tertiary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${_order.sampleGroups.length} label${_order.sampleGroups.length == 1 ? '' : 's'} generated',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  ..._order.sampleGroups.map(
                    (group) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              group.sampleType.toUpperCase(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onPrimaryContainer,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              group.sampleIds.join(', '),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: labActive ? _reprintLabels : null,
                      icon: const Icon(
                        Icons.print_rounded,
                        size: 18,
                      ),
                      label: Text(
                        labActive
                            ? 'Reprint labels'
                            : 'Renew to reprint labels',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: labActive
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        side: BorderSide(
                          color: labActive
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_order.instructions != null &&
              _order.instructions!.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Instructions'),
            const SizedBox(height: 8),
            GlassCard(
              child: Text(
                _order.instructions!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],

          if (_order.referralNotes != null &&
              _order.referralNotes!.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Clinical notes'),
            const SizedBox(height: 8),
            GlassCard(
              child: Text(
                _order.referralNotes!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],

          // Report viewing stays available in every state — this is
          // clinical data the patient already owns and may already have
          // downloaded.
          if (_order.reportUrl != null &&
              _order.reportUrl!.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Report'),
            const SizedBox(height: 8),

            GlassCard(
              child: Row(
                children: [
                  Icon(
                    Icons.description_rounded,
                    color: colors.tertiary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _order.reportFileName ?? 'Uploaded report',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final url = Uri.tryParse(_order.reportUrl!);

                      if (url != null) {
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          if (canUpload)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _uploading ? null : _uploadReport,
                icon: _uploading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onTertiary,
                        ),
                      )
                    : const Icon(Icons.upload_file_rounded),
                label: Text(
                  _uploading
                      ? 'Uploading...'
                      : 'Upload report & mark ready',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),

          if (!canUpload &&
              _order.status == LabOrderStatus.processing &&
              !labActive) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.error.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    color: colors.onErrorContainer,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Lab is inactive — report upload is disabled. '
                      'Contact the lab owner to renew.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 40),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Lab order'),
      ),
      body: labActive
          ? body
          : InactiveEntityCard(
              message: 'Lab is inactive — order actions are disabled. '
                  'Contact the lab owner to renew.',
              child: body,
            ),
    );
  }
}
