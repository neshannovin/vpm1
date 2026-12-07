import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/profile.dart';
import '../widgets/ambient.dart';

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.state, required this.initial});
  final AppState state;
  final Profile initial;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  final _form = GlobalKey<FormState>();
  late final Profile p = widget.initial;
  late final _name = TextEditingController(text: p.name);
  late final _domains = TextEditingController(text: p.domains.join(', '));
  late final _key = TextEditingController(text: p.key);
  late final _resolvers = TextEditingController(text: p.resolvers);
  late final _socks = TextEditingController(text: '${p.socksPort}');
  late final _http = TextEditingController(text: '${p.httpPort}');
  late final _advanced = TextEditingController(
      text: p.advanced.isEmpty ? '' : const JsonEncoder.withIndent('  ').convert(p.advanced));
  bool _showKey = false;
  String? _advancedError;

  static const _encryptions = <int, String>{
    0: 'None',
    1: 'XOR',
    2: 'ChaCha20',
    3: 'AES-128-GCM',
    4: 'AES-192-GCM',
    5: 'AES-256-GCM',
  };

  static const _strategies = <int, String>{
    9: 'Common Score (9)',
    6: 'Loss → Latency (6)',
    5: 'Hybrid (5)',
    4: 'Lowest Latency (4)',
    3: 'Least Loss (3)',
    7: 'Least-loss top random (7)',
    8: 'Least-loss top RR (8)',
    2: 'Round Robin (2)',
    1: 'Random (1)',
  };

  @override
  void dispose() {
    for (final c in [_name, _domains, _key, _resolvers, _socks, _http, _advanced]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Map<String, dynamic> adv = <String, dynamic>{};
    final raw = _advanced.text.trim();
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) throw const FormatException('object expected');
        adv = Map<String, dynamic>.from(decoded);
      } catch (e) {
        setState(() => _advancedError = '$e');
        return;
      }
    }
    p
      ..name = _name.text.trim().isEmpty ? 'Shavix' : _name.text.trim()
      ..domains = _domains.text
          .split(RegExp(r'[,\s]+'))
          .map((d) => d.trim())
          .where((d) => d.isNotEmpty)
          .toList()
      ..key = _key.text.trim()
      ..resolvers = _resolvers.text
      ..socksPort = int.tryParse(_socks.text) ?? 10808
      ..httpPort = int.tryParse(_http.text) ?? 0
      ..advanced = adv;
    Navigator.of(context).pop(p);
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;
    final t = widget.state.theme;
    String? req(String? v) => (v == null || v.trim().isEmpty) ? s.t('required') : null;

    Widget section(String title, IconData icon, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: GlassCard(
            theme: t,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(icon, color: t.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 12),
                ...children,
              ],
            ),
          ),
        );

    const gap = SizedBox(height: 12);

    return Directionality(
      textDirection: s.isFa ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: t.background.first,
        appBar: AppBar(
          title: Text(p.name.isEmpty ? s.t('addProfile') : p.name),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: Text(s.t('save'))),
            ),
          ],
        ),
        body: Stack(children: [
          Positioned.fill(child: AmbientBackground(theme: t, animate: false)),
          Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                section(s.t('app'), Icons.badge_rounded, [
                  TextFormField(controller: _name, decoration: InputDecoration(labelText: s.t('name'))),
                  gap,
                  TextFormField(
                    controller: _domains,
                    validator: req,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(labelText: s.t('domains'), hintText: 't.example.com'),
                  ),
                  gap,
                  _dropdown<int>(
                    label: s.t('encryption'),
                    value: p.encryption,
                    items: [
                      for (final e in _encryptions.entries) DropdownMenuItem<int>(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => p.encryption = v ?? 1),
                  ),
                  gap,
                  TextFormField(
                    controller: _key,
                    obscureText: !_showKey,
                    textDirection: TextDirection.ltr,
                    validator: (v) => p.encryption == 0 ? null : req(v),
                    decoration: InputDecoration(
                      labelText: s.t('key'),
                      suffixIcon: IconButton(
                        icon: Icon(_showKey ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                        onPressed: () => setState(() => _showKey = !_showKey),
                      ),
                    ),
                  ),
                ]),
                section(s.t('resolvers'), Icons.dns_rounded, [
                  TextFormField(
                    controller: _resolvers,
                    validator: req,
                    minLines: 5,
                    maxLines: 14,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: InputDecoration(labelText: s.t('resolverList'), alignLabelWithHint: true),
                  ),
                ]),
                section(s.t('preset'), Icons.auto_mode_rounded, [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final id in ['auto', 'balanced', 'turbo', 'survival', 'stealth'])
                      ChoiceChip(
                        label: Text(s.t(id)),
                        selected: p.preset == id,
                        onSelected: (_) => setState(() => p.preset = id),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Text(s.t('presetHelp'), style: TextStyle(color: t.muted, fontSize: 12)),
                  gap,
                  _dropdown<int?>(
                    label: s.t('strategy'),
                    value: p.strategy,
                    items: [
                      DropdownMenuItem<int?>(value: null, child: Text(s.t('default'))),
                      for (final e in _strategies.entries) DropdownMenuItem<int?>(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => p.strategy = v),
                  ),
                  gap,
                  _dropdown<int?>(
                    label: s.t('duplication'),
                    value: p.duplication,
                    items: [
                      DropdownMenuItem<int?>(value: null, child: Text(s.t('default'))),
                      for (final n in [1, 2, 3, 4, 5]) DropdownMenuItem<int?>(value: n, child: Text('×$n')),
                    ],
                    onChanged: (v) => setState(() => p.duplication = v),
                  ),
                ]),
                section(s.t('dnsTurbo'), Icons.bolt_rounded, [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: p.fakeDns,
                    title: Text(s.t('fakeDns')),
                    onChanged: (v) => setState(() => p.fakeDns = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: p.localDns,
                    title: Text('${s.t('localDns')} (127.0.0.1:${p.localDnsPort})'),
                    onChanged: (v) => setState(() => p.localDns = v),
                  ),
                  gap,
                  Row(children: [
                    Expanded(
                      child: TextFormField(
                        controller: _socks,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: s.t('socksPort')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _http,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: s.t('httpPort')),
                      ),
                    ),
                  ]),
                ]),
                section(s.t('advanced'), Icons.science_rounded, [
                  TextField(
                    controller: _advanced,
                    minLines: 3,
                    maxLines: 12,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: InputDecoration(
                      hintText: s.t('advancedHint'),
                      errorText: _advancedError,
                    ),
                  ),
                ]),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
