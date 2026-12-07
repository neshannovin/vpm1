import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/bridge.dart';
import 'core/status.dart';
import 'i18n/strings.dart';
import 'models/profile.dart';
import 'theme/themes.dart';

class AppState extends ChangeNotifier {
  AppState(this.bridge);

  final CoreBridge bridge;
  late SharedPreferences _prefs;

  // Persistent settings
  List<Profile> profiles = <Profile>[];
  String? selectedId;
  String themeId = 'lapis';
  String lang = 'fa';
  String mode = Platform.isAndroid ? 'vpn' : 'proxy';
  bool systemProxy = true;
  String splitMode = 'off';
  Set<String> splitApps = <String>{};
  bool haptics = true;
  bool motion = true;

  // Live data
  EngineStatus status = EngineStatus.idle();
  final List<double> downHistory = List<double>.filled(90, 0, growable: true);
  final List<double> upHistory = List<double>.filled(90, 0, growable: true);
  final List<LogLine> logs = <LogLine>[];
  int _logSeq = 0;
  ScanStatus scan = ScanStatus(<String, dynamic>{});
  String? lastMessage;
  bool busy = false;

  Timer? _timer;
  bool _foreground = true;
  int _tick = 0;
  StreamSubscription<String>? _linkSub;

  S get s => S(lang);
  ShavixTheme get theme => themeById(themeId);
  Profile? get selected {
    for (final p in profiles) {
      if (p.id == selectedId) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs.getString('profiles');
    if (raw != null) {
      try {
        profiles = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((m) => Profile.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      } catch (_) {
        profiles = <Profile>[];
      }
    }
    selectedId = _prefs.getString('selected');
    themeId = _prefs.getString('theme') ?? themeId;
    lang = _prefs.getString('lang') ?? lang;
    mode = _prefs.getString('mode') ?? mode;
    systemProxy = _prefs.getBool('systemProxy') ?? systemProxy;
    splitMode = _prefs.getString('splitMode') ?? splitMode;
    splitApps = (_prefs.getStringList('splitApps') ?? const <String>[]).toSet();
    haptics = _prefs.getBool('haptics') ?? haptics;
    motion = _prefs.getBool('motion') ?? motion;
    if (!bridge.supportsVpn) mode = 'proxy';

    try {
      await bridge.init();
    } catch (e) {
      lastMessage = '$e';
    }
    _linkSub = bridge.incomingLinks.listen(importText);
    final link = await bridge.takeIncomingLink();
    if (link != null && link.isNotEmpty) importText(link);
    _startTimer();
    notifyListeners();
  }

  Future<void> _save() async {
    await _prefs.setString(
        'profiles', jsonEncode(profiles.map((p) => p.toJson()).toList()));
    if (selectedId != null) await _prefs.setString('selected', selectedId!);
    await _prefs.setString('theme', themeId);
    await _prefs.setString('lang', lang);
    await _prefs.setString('mode', mode);
    await _prefs.setBool('systemProxy', systemProxy);
    await _prefs.setString('splitMode', splitMode);
    await _prefs.setStringList('splitApps', splitApps.toList());
    await _prefs.setBool('haptics', haptics);
    await _prefs.setBool('motion', motion);
  }

  // ------------------------------------------------------------ polling

  void setForeground(bool fg) {
    _foreground = fg;
    if (fg) {
      _poll();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  bool _polling = false;
  Future<void> _poll() async {
    // Desktop must keep polling: the sidecar exits if the GUI goes silent.
    if (_polling || (!_foreground && Platform.isAndroid)) return;
    _polling = true;
    try {
      _tick++;
      final st = await bridge.status();
      status = st;
      downHistory
        ..removeAt(0)
        ..add(st.downRate);
      upHistory
        ..removeAt(0)
        ..add(st.upRate);
      if (st.logSeq > _logSeq || st.logSeq < _logSeq) {
        await _pullLogs(reset: st.logSeq < _logSeq);
      }
      if (scan.running || _tick % 5 == 0) {
        final sc = await bridge.scanStatus();
        scan = sc;
      }
      notifyListeners();
    } catch (_) {
      // transient: sidecar restarting or channel busy
    } finally {
      _polling = false;
    }
  }

  Future<void> _pullLogs({bool reset = false}) async {
    if (reset) {
      logs.clear();
      _logSeq = 0;
    }
    final lines = await bridge.logs(_logSeq, max: 800);
    if (lines.isEmpty) return;
    logs.addAll(lines);
    _logSeq = lines.last.seq;
    if (logs.length > 2500) logs.removeRange(0, logs.length - 2500);
  }

  Future<void> clearLogs() async {
    await bridge.clearLogs();
    logs.clear();
    notifyListeners();
  }

  // ------------------------------------------------------------ actions

  void haptic() {
    if (haptics) HapticFeedback.mediumImpact();
  }

  Future<void> toggleConnect() async {
    if (status.isActive) {
      await disconnect();
    } else {
      await connect();
    }
  }

  Future<void> connect() async {
    final p = selected;
    if (p == null) {
      lastMessage = s.t('noProfile');
      notifyListeners();
      return;
    }
    haptic();
    busy = true;
    notifyListeners();
    try {
      if (mode == 'vpn' && bridge.supportsVpn) {
        final granted = await bridge.prepareVpn();
        if (!granted) {
          lastMessage = s.t('vpnDenied');
          return;
        }
      }
      final err = await bridge.start(
        p,
        mode: mode,
        systemProxy: systemProxy && bridge.supportsSystemProxy,
        splitMode: splitMode,
        apps: splitApps.toList(),
      );
      if (err != null) lastMessage = err;
      status = EngineStatus(<String, dynamic>{'state': 'connecting'});
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    haptic();
    busy = true;
    status = EngineStatus(<String, dynamic>{'state': 'stopping'});
    notifyListeners();
    try {
      await bridge.stop();
    } finally {
      busy = false;
      await _poll();
    }
  }

  void select(String id) {
    selectedId = id;
    _save();
    notifyListeners();
  }

  void upsertProfile(Profile p) {
    final i = profiles.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      profiles[i] = p;
    } else {
      profiles.add(p);
    }
    selectedId ??= p.id;
    _save();
    notifyListeners();
  }

  void deleteProfile(String id) {
    profiles.removeWhere((p) => p.id == id);
    if (selectedId == id) {
      selectedId = profiles.isEmpty ? null : profiles.first.id;
    }
    _save();
    notifyListeners();
  }

  void duplicateProfile(Profile p) {
    final c = p.copy()
      ..id = Profile.newId()
      ..name = '${p.name} ✦';
    upsertProfile(c);
  }

  /// Imports a link / JSON / TOML. Returns true on success.
  bool importText(String text) {
    final p = Profile.tryImport(text);
    if (p == null) {
      lastMessage = s.t('importFail');
      notifyListeners();
      return false;
    }
    upsertProfile(p);
    selectedId = p.id;
    lastMessage = '${s.t('imported')}: ${p.name}';
    _save();
    notifyListeners();
    return true;
  }

  Future<String?> startScan(Profile p) async {
    final err = await bridge.scanStart(p);
    scan = ScanStatus(<String, dynamic>{'running': err == null, 'total': p.resolverCount});
    notifyListeners();
    return err;
  }

  Future<void> stopScan() async {
    await bridge.scanStop();
  }

  void setTheme(String id) {
    themeId = id;
    haptic();
    _save();
    notifyListeners();
  }

  void setLang(String l) {
    lang = l;
    _save();
    notifyListeners();
  }

  void setMode(String m) {
    mode = m;
    _save();
    notifyListeners();
  }

  void setSystemProxy(bool v) {
    systemProxy = v;
    _save();
    notifyListeners();
  }

  void setSplit(String m, Set<String> apps) {
    splitMode = m;
    splitApps = apps;
    _save();
    notifyListeners();
  }

  void setHaptics(bool v) {
    haptics = v;
    _save();
    notifyListeners();
  }

  void setMotion(bool v) {
    motion = v;
    _save();
    notifyListeners();
  }

  String? takeMessage() {
    final m = lastMessage;
    lastMessage = null;
    return m;
  }

  Future<void> shutdown() async {
    _timer?.cancel();
    await _linkSub?.cancel();
    await bridge.shutdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }
}
