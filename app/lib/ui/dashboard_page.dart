import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/status.dart';
import '../widgets/ambient.dart';
import '../widgets/charts.dart';
import '../widgets/orb.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.state, required this.onOpenProfiles});
  final AppState state;
  final VoidCallback onOpenProfiles;

  @override
  Widget build(BuildContext context) {
    final st = state.status;
    final s = state.s;
    final t = state.theme;
    final p = state.selected;
    final wide = MediaQuery.sizeOf(context).width >= 1100;

    String sub;
    if (st.isConnected) {
      sub = '${s.n(formatDuration(st.uptimeSec))} • ${st.preset.isEmpty ? '' : s.t(st.preset)}';
    } else if (st.state == 'error') {
      sub = st.error.length > 42 ? '${st.error.substring(0, 42)}…' : st.error;
    } else if (st.isBusy) {
      sub = st.preset.isEmpty ? '' : s.t(st.preset);
    } else {
      sub = p == null ? s.t('noProfile') : s.t('tapToConnect');
    }

    final orb = LivingOrb(
      theme: t,
      state: st.state,
      health: st.health,
      rate: st.downRate + st.upRate,
      label: s.state(st.state),
      sublabel: sub,
      size: wide ? 300 : 250,
      onTap: () {
        if (p == null) {
          onOpenProfiles();
          return;
        }
        state.toggleConnect();
      },
    );

    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShaderMask(
                shaderCallback: (r) => LinearGradient(colors: [t.primary, t.accent]).createShader(r),
                child: Text(s.t('app'),
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Colors.white)),
              ),
              Text(s.t('tagline'), style: TextStyle(color: t.muted, fontSize: 13)),
            ],
          ),
        ),
        if (state.profiles.isNotEmpty)
          _ProfileChip(state: state),
      ],
    );

    final stats = Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _Stat(state: state, icon: Icons.south_rounded, label: s.t('download'), value: st.downRate, fmt: (v) => s.n(formatRate(v)), color: t.accent),
        _Stat(state: state, icon: Icons.north_rounded, label: s.t('upload'), value: st.upRate, fmt: (v) => s.n(formatRate(v)), color: t.primary),
        _Stat(state: state, icon: Icons.favorite_rounded, label: s.t('health'), value: st.health.toDouble(), fmt: (v) => s.n('${v.round()}٪'.replaceAll('٪', s.isFa ? '٪' : '%')), color: t.orbColor(st.state, st.health)),
        _Stat(state: state, icon: Icons.speed_rounded, label: s.t('latency'), value: st.avgRttMs, fmt: (v) => s.n('${v.round()} ms'), color: t.secondary),
        _Stat(state: state, icon: Icons.hub_rounded, label: s.t('activePaths'), value: st.activeResolvers.toDouble(), fmt: (v) => s.n('${v.round()} / ${st.totalResolvers}'), color: t.secondary),
        _Stat(state: state, icon: Icons.bolt_rounded, label: s.t('cacheHit'), value: st.dnsHitRatio * 100, fmt: (v) => s.n('${v.round()}%'), color: t.accent),
        _Stat(state: state, icon: Icons.straighten_rounded, label: s.t('mtu'), value: st.downloadMtu.toDouble(), fmt: (v) => s.n('${st.uploadMtu} / ${v.round()}'), color: t.primary),
        _Stat(state: state, icon: Icons.healing_rounded, label: s.t('restarts'), value: st.restarts.toDouble(), fmt: (v) => s.n('${v.round()}'), color: t.primary),
      ],
    );

    final traffic = GlassCard(
      theme: t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.show_chart_rounded, color: t.accent),
            const SizedBox(width: 8),
            Text(s.t('traffic'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('↓ ${s.n(formatBytes(st.downBytes))}  ↑ ${s.n(formatBytes(st.upBytes))}',
                style: TextStyle(color: t.muted, fontSize: 12)),
          ]),
          const SizedBox(height: 12),
          TrafficSparkline(theme: t, down: state.downHistory, up: state.upHistory),
        ],
      ),
    );

    final constellation = GlassCard(
      theme: t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.auto_awesome_rounded, color: t.primary),
            const SizedBox(width: 8),
            Text(s.t('constellation'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(s.n('${st.activeResolvers} ${s.t('active')}'), style: TextStyle(color: t.muted, fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          ResolverConstellation(theme: t, resolvers: st.resolvers),
        ],
      ),
    );

    final orbBlock = Column(
      children: [
        const SizedBox(height: 8),
        Center(child: orb),
        const SizedBox(height: 10),
        if (p != null)
          Text(
            '${p.name} • ${p.domains.isEmpty ? '' : p.domains.first}',
            style: TextStyle(color: t.muted),
            textAlign: TextAlign.center,
          ),
      ],
    );

    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 20, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: ListView(children: [header, const SizedBox(height: 24), orbBlock, const SizedBox(height: 24), stats]),
            ),
            const SizedBox(width: 20),
            Expanded(
              flex: 4,
              child: ListView(children: [traffic, const SizedBox(height: 16), constellation]),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
      children: [
        header,
        const SizedBox(height: 12),
        orbBlock,
        const SizedBox(height: 20),
        stats,
        const SizedBox(height: 16),
        traffic,
        const SizedBox(height: 16),
        constellation,
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.state,
    required this.icon,
    required this.label,
    required this.value,
    required this.fmt,
    required this.color,
  });

  final AppState state;
  final IconData icon;
  final String label;
  final double value;
  final String Function(double) fmt;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = state.theme;
    final width = MediaQuery.sizeOf(context).width;
    final w = width >= 1100 ? 170.0 : (width - 16 * 2 - 12) / 2;
    return SizedBox(
      width: w.clamp(140.0, 220.0),
      child: GlassCard(
        theme: t,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.16),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(color: t.muted, fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                  CountUp(value: value, format: fmt, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = state.theme;
    final p = state.selected;
    return PopupMenuButton<String>(
      tooltip: state.s.t('profiles'),
      onSelected: state.select,
      itemBuilder: (_) => [
        for (final x in state.profiles)
          PopupMenuItem<String>(
            value: x.id,
            child: Row(children: [
              Icon(x.id == p?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: t.primary),
              const SizedBox(width: 8),
              Flexible(child: Text(x.name, overflow: TextOverflow.ellipsis)),
            ]),
          ),
      ],
      child: GlassCard(
        theme: t,
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.layers_rounded, size: 18, color: t.primary),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(p?.name ?? '', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          const Icon(Icons.expand_more_rounded, size: 18),
        ]),
      ),
    );
  }
}
