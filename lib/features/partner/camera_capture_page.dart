import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:doctogp/core/database/db_helper.dart';
import '../../core/services/sync_service.dart';

class CameraCapturePage extends StatefulWidget {
  final String leadId;
  const CameraCapturePage({super.key, required this.leadId});
  @override
  State<CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<CameraCapturePage> {
  CameraController? _ctrl;
  Position? _pos;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final cameras = await availableCameras();
    _ctrl = CameraController(cameras.first, ResolutionPreset.medium);
    await _ctrl!.initialize();
    _pos = await Geolocator.getCurrentPosition();
    setState(() {});
  }

  Future<void> _capture() async {
    if (_ctrl == null || _busy) return;
    setState(() => _busy = true);
    final file = await _ctrl!.takePicture();
    final bytes = await file.readAsBytes();
    final decoded = img.decodeImage(bytes);
    // Watermark text drawn at bottom
    final stamped = img.drawString(decoded!, '${_pos?.latitude},${_pos?.longitude} | ${DateTime.now()} | ${widget.leadId}',
        font: img.arial24, x: 12, y: decoded.height - 40);
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/board_${const Uuid().v4()}.jpg';
    await File(path).writeAsBytes(img.encodeJpg(stamped, quality: 80));

    final db = await DbHelper.db;
    await db.insert('photos', {
      'id': const Uuid().v4(), 'lead_id': widget.leadId, 'path': path,
      'lat': _pos?.latitude, 'lng': _pos?.longitude,
      'captured_at': DateTime.now().toIso8601String(),
    });
    await SyncService.enqueue('/leads/${widget.leadId}/photos', {
      'path': path, 'lat': _pos?.latitude, 'lng': _pos?.longitude,
    });
    setState(() => _busy = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo saved — queued for upload')));
      Navigator.pop(context);
    }
  }

  @override
  void dispose() { _ctrl?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Capture Board')),
      body: _ctrl == null || !_ctrl!.value.isInitialized
          ? const Center(child: CircularProgressIndicator())
          : Stack(children: [
              CameraPreview(_ctrl!),
              Positioned(bottom: 24, left: 0, right: 0, child: Center(
                child: FloatingActionButton(
                  onPressed: _capture,
                  child: _busy ? const CircularProgressIndicator(color: Colors.white)
                               : const Icon(Icons.camera),
                ),
              )),
            ]),
    );
  }
}