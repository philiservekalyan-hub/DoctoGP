import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:sqflite/sqflite.dart';
import 'package:doctogp/core/database/db_helper.dart';
import '../../core/services/sync_service.dart';
import 'camera_capture_page.dart';

class CapturePage extends StatefulWidget {
  const CapturePage({super.key});
  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  String _specialty = 'General';
  String _source = 'cold_call';
  double? _lat, _lng;
  String? _leadId;

  Future<void> _useLocation() async {
    LocationPermission p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.deniedForever) return;
    final pos = await Geolocator.getCurrentPosition();
    setState(() { _lat = pos.latitude; _lng = pos.longitude; });
  }

  Future<void> _save({bool thenPhoto = false}) async {
    if (!_form.currentState!.validate()) return;
    final id = _leadId ?? const Uuid().v4();
    _leadId = id;
    final payload = {
      'id': id, 'clinic_name': _name.text, 'owner_name': _owner.text,
      'phone': _phone.text, 'address': _address.text, 'lat': _lat, 'lng': _lng,
      'specialty': _specialty, 'source': _source, 'notes': _notes.text,
      'stage': 'COLD_CALL',
    };
    final db = await DbHelper.db;
    await db.insert('leads', {
      'id': id, 'clinic_name': _name.text, 'owner_name': _owner.text,
      'phone': _phone.text, 'address': _address.text, 'lat': _lat, 'lng': _lng,
      'specialty': _specialty, 'source': _source, 'stage': 'COLD_CALL',
      'notes': _notes.text, 'days_in_stage': 0, 'value': 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await SyncService.enqueue('/leads', payload);
    if (thenPhoto) {
      await Navigator.push(context, MaterialPageRoute(
          builder: (_) => CameraCapturePage(leadId: id)));
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved locally — will sync')));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Capture Clinic')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Clinic name *'),
              validator: (v) => v!.isEmpty ? 'Required' : null),
          TextFormField(controller: _owner, decoration: const InputDecoration(labelText: 'Doctor / Owner *'),
              validator: (v) => v!.isEmpty ? 'Required' : null),
          TextFormField(controller: _phone, keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone *'),
              validator: (v) => (v == null || v.length < 10) ? 'Valid phone required' : null),
          TextFormField(controller: _address, decoration: const InputDecoration(labelText: 'Address *'),
              validator: (v) => v!.isEmpty ? 'Required' : null),
          Row(children: [
            Expanded(child: Text(_lat == null ? 'No GPS' : '${_lat!.toStringAsFixed(4)}, ${_lng!.toStringAsFixed(4)}')),
            TextButton.icon(onPressed: _useLocation, icon: const Icon(Icons.my_location), label: const Text('Use location')),
          ]),
          DropdownButtonFormField<String>(
            value: _specialty, decoration: const InputDecoration(labelText: 'Specialty'),
            items: ['General', 'Dental', 'Derma', 'Ortho', 'Pediatric', 'Other']
                .map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _specialty = v!),
          ),
          DropdownButtonFormField<String>(
            value: _source, decoration: const InputDecoration(labelText: 'Source'),
            items: ['cold_call', 'walk_in', 'referral', 'campaign']
                .map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _source = v!),
          ),
          TextFormField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes')),
          const SizedBox(height: 24),
          ElevatedButton.icon(onPressed: () => _save(thenPhoto: true),
              icon: const Icon(Icons.camera_alt), label: const Text('Save & Capture Board')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => _save(), child: const Text('Save only')),
        ]),
      ),
    );
  }
}