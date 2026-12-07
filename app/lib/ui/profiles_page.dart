import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../models/profile.dart';
import '../widgets/ambient.dart';
import 'profile_editor.dart';

class ProfilesPage extends StatelessWidget {
  const ProfilesPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final t = state.theme;
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 180),
          children: [
            Text(s.t('profiles'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            if (state.profiles.isEmpty)
              GlassCard(
                theme: t,
                child: Column(children: [
                  Icon(Icons.layers_clear_rounded, size: 48, color: t.muted),
                  const SizedBox(height: 8),
                  Text(s.t('empty'), style: TextStyle(color: t.muted)),
                ]),
              ),
            for (final p in state.profiles) ...[
              _ProfileTile(state: state, profile: p),
              const SizedBox(height: 12),
            ],
          ],
        ),
        PositionedDirectional(
          end: 20,
          bottom: 100,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FloatingActionButton.small(
                heroTag: 'import',
                backgroundColor: t.secondary,
                foregroundColor: Colors.white,
                onPressed: () => _import(context),
                child: const Icon(Icons.qr_code_2_rounded),
              ),
              const SizedBox(height: 12),
              FloatingActionButton.extended(
                heroTag: 'add',
                backgroundColor: t.primary,
                foregroundColor: t.isDark ? Colors.black : Colors.white,
                onPressed: () => _edit(context, Profile.blank()),
                icon: const Icon(Icons.add_rounded),
                label: Text(s.t('addProfile')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, Profile p) async {
    final result = await Navigator.of(context).push<Profile>(
      MaterialPageRoute(builder: (_) => ProfileEditor(state: state, initial: p.copy())),
    );
    if (result != null) state.upsertProfile(result);
  }

  Future<void> _import(BuildContext context) async {
    final s = state.s;
    final ctrl = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = clip?.text ?? '';
    if (clipText.startsWith('shavix://') || clipText.contains('DOMAINS')) {
      ctrl.text = clipText;
    }
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('import')),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: ctrl,
            minLines: 4,
            maxLines: 10,
            decoration: InputDecoration(hintText: s.t('importHint')),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('import'))),
        ],
      ),
    );
    if (ok == true) state.importText(ctrl.text);
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({required this.state, required this.profile});
  final AppState state;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final t = state.theme;
    final selected = state.selected?.id == profile.id;
    final connected = state.status.isActive && state.status.profileId == profile.id;
    return GlassCard(
      theme: t,
      glow: selected ? t.primary : null,
      onTap: () {
        state.haptic();
        state.select(profile.id);
      },
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: selected ? [t.primary, t.accent] : [t.glass, t.glass],
              ),
              border: Border.all(color: t.glassBorder),
            ),
            child: Icon(
              connected ? Icons.shield_rounded : Icons.dns_rounded,
              color: selected ? Colors.white : t.muted,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(profile.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  profile.domains.join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  _Pill(t.primary, s.t(profile.preset)),
                  _Pill(t.secondary, '${s.n(profile.resolverCount)} ${s.t('resolvers')}'),
                  if (profile.fakeDns) _Pill(t.accent, 'FakeDNS'),
                ]),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) => _action(context, v),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: _menu(Icons.edit_rounded, s.t('edit'))),
              PopupMenuItem(value: 'share', child: _menu(Icons.qr_code_rounded, s.t('share'))),
              PopupMenuItem(value: 'copy', child: _menu(Icons.link_rounded, s.t('copyLink'))),
              PopupMenuItem(value: 'dup', child: _menu(Icons.copy_all_rounded, s.t('duplicate'))),
              PopupMenuItem(value: 'del', child: _menu(Icons.delete_outline_rounded, s.t('delete'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _menu(IconData i, String text) => Row(children: [Icon(i, size: 18), const SizedBox(width: 10), Text(text)]);

  Future<void> _action(BuildContext context, String v) async {
    final s = state.s;
    switch (v) {
      case 'edit':
        final result = await Navigator.of(context).push<Profile>(
          MaterialPageRoute(builder: (_) => ProfileEditor(state: state, initial: profile.copy())),
        );
        if (result != null) state.upsertProfile(result);
      case 'share':
        await showDialog<void>(context: context, builder: (_) => _QrDialog(state: state, profile: profile));
      case 'copy':
        await Clipboard.setData(ClipboardData(text: profile.toLink()));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('copied'))));
        }
      case 'dup':
        state.duplicateProfile(profile);
      case 'del':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.t('confirmDelete')),
            content: Text(profile.name),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('delete'))),
            ],
          ),
        );
        if (ok == true) state.deleteProfile(profile.id);
    }
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.color, this.text);
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

class _QrDialog extends StatelessWidget {
  const _QrDialog({required this.state, required this.profile});
  final AppState state;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final t = state.theme;
    final link = profile.toLink();
    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassCard(
        theme: t,
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(profile.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: t.primary.withValues(alpha: 0.45), blurRadius: 30)],
              ),
              child: QrImageView(
                data: link,
                version: QrVersions.auto,
                size: 240,
                backgroundColor: Colors.white,
                eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.circle, color: t.background.last),
                dataModuleStyle: QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: t.background.last),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.copy_rounded),
              label: Text(s.t('copyLink')),
            ),
          ],
        ),
      ),
    );
  }
}
