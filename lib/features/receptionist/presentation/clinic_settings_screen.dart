
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/models/clinic_model.dart';
import '../../../core/services/clinic_service.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class ClinicSettingsScreen extends ConsumerStatefulWidget {
  const ClinicSettingsScreen({super.key});

  @override
  ConsumerState<ClinicSettingsScreen> createState() =>
      _ClinicSettingsScreenState();
}

class _ClinicSettingsScreenState
    extends ConsumerState<ClinicSettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();

  String? _logoLocalPath;

  bool _saving = false;
  bool _initialized = false;

  // -----------------------------------------------------------------
  // Theme helpers
  // -----------------------------------------------------------------

  ColorScheme get _cs => Theme.of(context).colorScheme;

  TextTheme get _tt => Theme.of(context).textTheme;

  Color get _border => _cs.outlineVariant;

  Color get _muted => _cs.onSurfaceVariant;

  Color get _elevated => _cs.surfaceContainerHighest;

  TextStyle get _body =>
      _tt.bodyMedium ?? const TextStyle();

  TextStyle get _caption =>
      _tt.bodySmall ?? const TextStyle();

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------------
  // Prefill clinic details
  // -----------------------------------------------------------------

  void _prefill(ClinicModel clinic) {
    if (_initialized) return;

    _name.text = clinic.name;
    _address.text = clinic.address ?? '';
    _phone.text = clinic.phone ?? '';

    _initialized = true;
  }

  // -----------------------------------------------------------------
  // Select clinic logo
  // -----------------------------------------------------------------

  Future<void> _pickLogo() async {
    if (_saving) return;

    try {
      final picker = ImagePicker();

      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        imageQuality: 80,
      );

      if (picked != null && mounted) {
        setState(() {
          _logoLocalPath = picked.path;
        });
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to select logo: $e'),
          backgroundColor: _cs.error,
        ),
      );
    }
  }

  // -----------------------------------------------------------------
  // Save clinic settings
  // -----------------------------------------------------------------

  Future<void> _save(String clinicId) async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      String? logoUrl;

      // Upload logo only when a new image is selected.
      if (_logoLocalPath != null) {
        logoUrl = await ref
            .read(clinicServiceProvider)
            .uploadLogo(
              clinicId: clinicId,
              localPath: _logoLocalPath!,
            );
      }

      await ref.read(clinicServiceProvider).updateClinic(
        clinicId,
        {
          'name': _name.text.trim(),
          'address': _address.text.trim().isEmpty
              ? null
              : _address.text.trim(),
          'phone': _phone.text.trim().isEmpty
              ? null
              : _phone.text.trim(),
          if (logoUrl != null) 'logoUrl': logoUrl,
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Clinic settings updated'),
          backgroundColor: _cs.primary,
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: _cs.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // -----------------------------------------------------------------
  // Logo preview
  // -----------------------------------------------------------------

  Widget _buildLogoPreview(ClinicModel clinic) {
    final hasLocalLogo = _logoLocalPath != null;
    final hasRemoteLogo = clinic.logoUrl != null &&
        clinic.logoUrl!.isNotEmpty;

    return Center(
      child: Column(
        children: [
          GestureDetector(
            onTap: _saving ? null : _pickLogo,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    color: _elevated,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: _border,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: hasLocalLogo
                      ? Image.file(
                          File(_logoLocalPath!),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) {
                            return _logoPlaceholder();
                          },
                        )
                      : hasRemoteLogo
                          ? Image.network(
                              clinic.logoUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) {
                                return _logoPlaceholder();
                              },
                              loadingBuilder:
                                  (context, child, progress) {
                                if (progress == null) {
                                  return child;
                                }

                                return Center(
                                  child:
                                      CircularProgressIndicator(
                                    color: _cs.primary,
                                    strokeWidth: 2,
                                  ),
                                );
                              },
                            )
                          : _logoPlaceholder(),
                ),

                Positioned(
                  right: -5,
                  bottom: -5,
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _cs.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _cs.surface,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      Icons.camera_alt_rounded,
                      color: _cs.onPrimary,
                      size: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          Text(
            'Tap to change clinic logo',
            style: _caption.copyWith(
              color: _muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _logoPlaceholder() {
    return Center(
      child: Icon(
        Icons.local_hospital_rounded,
        color: _cs.primary,
        size: 42,
      ),
    );
  }

  // -----------------------------------------------------------------
  // Main screen
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final clinicAsync = ref.watch(currentClinicProvider);

    return Scaffold(
      backgroundColor: _cs.surface,
      appBar: const ClinicAppBar(
        title: 'Clinic Settings',
        showBackButton: true,
      ),
      body: clinicAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            color: _cs.primary,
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
                  color: _cs.error,
                ),
                const SizedBox(height: 12),
                Text(
                  'Unable to load clinic settings',
                  style: _tt.titleMedium?.copyWith(
                    color: _cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$e',
                  textAlign: TextAlign.center,
                  style: _body.copyWith(
                    color: _muted,
                  ),
                ),
              ],
            ),
          ),
        ),

        data: (clinic) {
          if (clinic == null) {
            return Center(
              child: Text(
                'Clinic not found',
                style: _body.copyWith(
                  color: _muted,
                ),
              ),
            );
          }

          _prefill(clinic);

          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Clinic logo
                _buildLogoPreview(clinic),

                const SizedBox(height: 28),

                // Clinic name
                LabeledField(
                  label: 'Clinic Name',
                  required: true,
                  child: DarkTextField(
                    controller: _name,
                    hint: 'e.g. Sharma Family Clinic',
                    icon: Icons.local_hospital_outlined,
                    validator: (value) {
                      if (value == null ||
                          value.trim().isEmpty) {
                        return 'Clinic name is required';
                      }

                      return null;
                    },
                  ),
                ),

                // Address
                LabeledField(
                  label: 'Address',
                  child: DarkTextField(
                    controller: _address,
                    hint: 'Street, area, city',
                    maxLines: 2,
                    icon: Icons.location_on_outlined,
                  ),
                ),

                // Phone
                LabeledField(
                  label: 'Phone',
                  child: DarkTextField(
                    controller: _phone,
                    hint: '+91 80 4567 8900',
                    keyboardType: TextInputType.phone,
                    icon: Icons.phone_outlined,
                  ),
                ),

                const SizedBox(height: 20),

                // Save button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving
                        ? null
                        : () => _save(clinic.id),
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Text('Save Changes'),
                  ),
                ),

                const SizedBox(height: 12),
              ],
            ),
          );
        },
      ),
    );
  }
}
