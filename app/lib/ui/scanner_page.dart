import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/status.dart';
import '../widgets/ambient.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key, required this.state});
  final AppState state;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  late final TextEditingController _list =
      TextEditingController(text: widget.state.selected?.resolvers ?? '');

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final st = widget.state;
    final base = st.selected;
    if (base == null) return;
    final p = base.copy()..resolvers = _list.text;
    final err = await st.startScan(p);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  void _apply(List<ScanResult> ok) {
    final st = widget.state;
    final base = st.selected;
    if (base == null || ok.isEmpty) return;
    final seen = <String>{};
    final lines = <String>[];
    for (final r in ok) {
      if (seen.add(r.resolver)) lines.add(r.resolver);
    }
    final updated = base.copy()..resolvers = lines.join('\n');
    st.upsertProfile(updated);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(st.s.t('scanApplied'))));
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final s = st.s;
    final t = st.theme;
    final scan = st.scan;
    final results = scan.results;
    final ok = results.where((r) => r.ok).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        Text(s.t('scanner'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(s.t('scanHelp'), style: TextStyle(color: t.muted)),
        const SizedBox(height: 14),
        GlassCard(
          theme: t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _list,
                minLines: 4,
                maxLines: 10,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(labelText: s.t('resolverList'), alignLabelWithHint: true),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: st.selected == null ? null : (scan.running ? st.stopScan : _start),
                    icon: Icon(scan.running ? Icons.stop_rounded : Icons.radar_rounded),
                    label: Text(scan.running ? s.t('stopScan') : s.t('scan')),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: ok.isEmpty || scan.running ? null : () => _apply(ok),
                  icon: const Icon(Icons.done_all_rounded),
                  label: Text(s.t('scanApply')),
                ),
              ]),
              if (scan.running) ...[
                const SizedBox(height: 14),
                const LinearProgressIndicator(minHeight: 4),
              ],
              if (scan.error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(scan.error, style: const TextStyle(color: Color(0xFFFF6B81))),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${s.t('working')}: ${s.n(ok.length)} / ${s.n(results.length)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        for (final r in results)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              theme: t,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Icon(
                  r.ok ? Icons.check_circle_rounded : (r.standby ? Icons.pause_circle_rounded : Icons.cancel_rounded),
                  color: r.ok ? t.accent : (r.standby ? t.secondary : const Color(0xFFFF6B81)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(r.resolver,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                ),
                if (r.ok)
                  Text(
                    'MTU ${r.upMtu}/${r.downMtu} • ${r.latencyMs.round()} ms',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: t.muted, fontSize: 12),
                  )
                else
                  Text(r.standby ? s.t('standby') : s.t('failed'), style: TextStyle(color: t.muted, fontSize: 12)),
              ]),
            ),
          ),
      ],
    );
  }
}
