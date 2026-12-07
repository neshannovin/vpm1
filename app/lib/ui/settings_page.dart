import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/bridge.dart';
import '../theme/themes.dart';
import '../widgets/ambient.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final t = state.theme;
    final bridge = state.bridge;

    Widget card(String title, IconData icon, List<Widget> children) => Padding(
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        Text(s.t('settings'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        card(s.t('theme'), Icons.palette_rounded, [
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: shavixThemes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => _ThemeSwatch(
                theme: shavixThemes[i],
                selected: shavixThemes[i].id == state.themeId,
                label: s.isFa ? shavixThemes[i].nameFa : shavixThemes[i].nameEn,
                onTap: () => state.setTheme(shavixThemes[i].id),
              ),
            ),
          ),
        ]),
        card(s.t('language'), Icons.translate_rounded, [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fa', label: Text('فارسی')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {state.lang},
            onSelectionChanged: (v) => state.setLang(v.first),
          ),
        ]),
        card(s.t('mode'), Icons.alt_route_rounded, [
          if (bridge.supportsVpn)
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'vpn', label: Text(s.t('modeVpn')), icon: const Icon(Icons.vpn_lock_rounded)),
                ButtonSegment(value: 'proxy', label: Text(s.t('modeProxy')), icon: const Icon(Icons.lan_rounded)),
              ],
              selected: {state.mode},
              onSelectionChanged: (v) => state.setMode(v.first),
            )
          else
            Text(s.t('modeProxy'), style: TextStyle(color: t.muted)),
          if (bridge.supportsSystemProxy)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: state.systemProxy,
              title: Text(s.t('systemProxy')),
              onChanged: state.setSystemProxy,
            ),
        ]),
        if (bridge.supportsSplitTunnel)
          card(s.t('splitTunnel'), Icons.call_split_rounded, [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'off', label: Text(s.t('splitOff'))),
                ButtonSegment(value: 'include', label: Text(s.t('splitInclude'))),
                ButtonSegment(value: 'exclude', label: Text(s.t('splitExclude'))),
              ],
              selected: {state.splitMode},
              onSelectionChanged: (v) => state.setSplit(v.first, state.splitApps),
            ),
            if (state.splitMode != 'off') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _chooseApps(context),
                icon: const Icon(Icons.apps_rounded),
                label: Text('${s.t('chooseApps')} (${s.n(state.splitApps.length)})'),
              ),
            ],
          ]),
        card(s.t('settings'), Icons.tune_rounded, [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: state.haptics,
            title: Text(s.t('haptics')),
            onChanged: state.setHaptics,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: state.motion,
            title: Text(s.t('motion')),
            onChanged: state.setMotion,
          ),
        ]),
        card(s.t('about'), Icons.info_outline_rounded, [
          Text(s.t('aboutText'), style: TextStyle(color: t.muted)),
          const SizedBox(height: 6),
          Text('Shavix 1.0.0 • core ${state.status.coreVersion}',
              textDirection: TextDirection.ltr, style: TextStyle(color: t.muted, fontSize: 12)),
        ]),
      ],
    );
  }

  Future<void> _chooseApps(BuildContext context) async {
    final s = state.s;
    final apps = await state.bridge.installedApps();
    if (!context.mounted) return;
    final chosen = Set<String>.of(state.splitApps);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => _AppPicker(apps: apps, initial: chosen, s: s.t),
    );
    if (result != null) state.setSplit(state.splitMode, result);
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.theme, required this.selected, required this.label, required this.onTap});
  final ShavixTheme theme;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        width: 112,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: theme.background),
          border: Border.all(color: selected ? theme.primary : Colors.white24, width: selected ? 2.4 : 1),
          boxShadow: [if (selected) BoxShadow(color: theme.primary.withValues(alpha: 0.5), blurRadius: 18)],
        ),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              for (final c in [theme.primary, theme.secondary, theme.accent])
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: c),
                ),
            ]),
            const Spacer(),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Colors.white, theme.primary, theme.primary.withValues(alpha: 0.1)]),
              ),
            ),
            const SizedBox(height: 8),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.onSurface, fontWeight: FontWeight.w700, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _AppPicker extends StatefulWidget {
  const _AppPicker({required this.apps, required this.initial, required this.s});
  final List<InstalledApp> apps;
  final Set<String> initial;
  final String Function(String) s;

  @override
  State<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<_AppPicker> {
  late final Set<String> _sel = Set<String>.of(widget.initial);
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = widget.apps
        .where((a) => q.isEmpty || a.label.toLowerCase().contains(q) || a.package.contains(q))
        .toList();
    return AlertDialog(
      title: Text(widget.s('chooseApps')),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(children: [
          TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: widget.s('search'), isDense: true),
            onChanged: (v) => setState(() => _q = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final a = list[i];
                return CheckboxListTile(
                  dense: true,
                  value: _sel.contains(a.package),
                  title: Text(a.label),
                  subtitle: Text(a.package, style: const TextStyle(fontSize: 11)),
                  onChanged: (v) => setState(() => v == true ? _sel.add(a.package) : _sel.remove(a.package)),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.s('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(context, _sel), child: Text(widget.s('save'))),
      ],
    );
  }
}
