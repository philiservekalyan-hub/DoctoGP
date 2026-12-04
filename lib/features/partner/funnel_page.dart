import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/dio_client.dart';
import '../../core/models/lead.dart';
import '../../shared/widgets/stage_chip.dart';

class FunnelPage extends StatefulWidget {
  const FunnelPage({super.key});
  @override
  State<FunnelPage> createState() => _FunnelPageState();
}

class _FunnelPageState extends State<FunnelPage> {
  List<Lead> _leads = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final res = await DioClient.instance.get('/funnel');
      _leads = (res.data['leads'] as List).map((e) => Lead.fromJson(e)).toList();
    } catch (_) { /* show cached later */ }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: _leads.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final l = _leads[i];
          return Card(
            child: ListTile(
              title: Text(l.clinicName),
              subtitle: Text('${l.stage} · ${l.daysInStage}d · ₹${l.value.toStringAsFixed(0)}'),
              trailing: StageChip(stage: l.stage),
              onTap: () => context.push('/lead/${l.id}'),
            ),
          );
        },
      ),
    );
  }
}