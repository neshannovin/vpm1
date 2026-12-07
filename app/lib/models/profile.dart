import 'dart:convert';
import 'dart:math';

/// A tunnel profile. Serialised 1:1 to the Go `profile.Profile` JSON.
class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.domains,
    required this.key,
    this.encryption = 1,
    this.resolvers = '',
    this.preset = 'auto',
    this.socksPort = 10808,
    this.httpPort = 10809,
    this.localDns = false,
    this.localDnsPort = 5353,
    this.fakeDns = true,
    this.strategy,
    this.duplication,
    this.uploadCompression,
    this.downloadCompression,
    this.socksUser = '',
    this.socksPass = '',
    this.logLevel = 'INFO',
    Map<String, dynamic>? advanced,
  }) : advanced = advanced ?? <String, dynamic>{};

  String id;
  String name;
  List<String> domains;
  String key;
  int encryption;
  String resolvers;
  String preset;
  int socksPort;
  int httpPort;
  bool localDns;
  int localDnsPort;
  bool fakeDns;
  int? strategy;
  int? duplication;
  int? uploadCompression;
  int? downloadCompression;
  String socksUser;
  String socksPass;
  String logLevel;
  Map<String, dynamic> advanced;

  static String newId() {
    final r = Random.secure();
    return List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
  }

  factory Profile.blank() => Profile(
        id: newId(),
        name: 'Shavix',
        domains: <String>[],
        key: '',
        resolvers: '8.8.8.8\n1.1.1.1\n9.9.9.9',
      );

  int get resolverCount => resolvers
      .split(RegExp(r'[\n,;]'))
      .map((l) => l.split('#').first.trim())
      .where((l) => l.isNotEmpty)
      .length;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'domains': domains,
        'key': key,
        'encryption': encryption,
        'resolvers': resolvers,
        'preset': preset,
        'socksPort': socksPort,
        'httpPort': httpPort,
        'localDns': localDns,
        'localDnsPort': localDnsPort,
        'fakeDns': fakeDns,
        if (strategy != null) 'strategy': strategy,
        if (duplication != null) 'duplication': duplication,
        if (uploadCompression != null) 'uploadCompression': uploadCompression,
        if (downloadCompression != null)
          'downloadCompression': downloadCompression,
        'socksUser': socksUser,
        'socksPass': socksPass,
        'logLevel': logLevel,
        if (advanced.isNotEmpty) 'advanced': advanced,
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: (j['id'] as String?)?.isNotEmpty == true
            ? j['id'] as String
            : newId(),
        name: (j['name'] as String?) ?? 'Shavix',
        domains: ((j['domains'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        key: (j['key'] as String?) ?? '',
        encryption: _int(j['encryption'], 1),
        resolvers: (j['resolvers'] as String?) ?? '',
        preset: (j['preset'] as String?) ?? 'auto',
        socksPort: _int(j['socksPort'], 10808),
        httpPort: _int(j['httpPort'], 10809),
        localDns: j['localDns'] == true,
        localDnsPort: _int(j['localDnsPort'], 5353),
        fakeDns: j['fakeDns'] != false,
        strategy: _intOrNull(j['strategy']),
        duplication: _intOrNull(j['duplication']),
        uploadCompression: _intOrNull(j['uploadCompression']),
        downloadCompression: _intOrNull(j['downloadCompression']),
        socksUser: (j['socksUser'] as String?) ?? '',
        socksPass: (j['socksPass'] as String?) ?? '',
        logLevel: (j['logLevel'] as String?) ?? 'INFO',
        advanced: (j['advanced'] is Map)
            ? Map<String, dynamic>.from(j['advanced'] as Map)
            : <String, dynamic>{},
      );

  Profile copy() => Profile.fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);

  static int _int(dynamic v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? fallback;
  }

  static int? _intOrNull(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toInt();
    return int.tryParse('$v');
  }

  // ---------------------------------------------------------------- sharing

  /// `shavix://` link: base64url(JSON) without the local id.
  String toLink() {
    final m = toJson()..remove('id');
    final b = base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
    return 'shavix://$b';
  }

  /// Parses a `shavix://` link, a raw JSON profile, or a MasterDnsVPN
  /// client_config.toml snippet. Returns null when nothing matched.
  static Profile? tryImport(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    try {
      if (t.startsWith('shavix://')) {
        var b = t.substring('shavix://'.length).trim();
        b = b.padRight(b.length + (4 - b.length % 4) % 4, '=');
        final m = jsonDecode(utf8.decode(base64Url.decode(b)));
        if (m is Map) {
          final p = Profile.fromJson(Map<String, dynamic>.from(m));
          p.id = newId();
          return p;
        }
      }
      if (t.startsWith('{')) {
        final m = jsonDecode(t);
        if (m is Map) {
          final p = Profile.fromJson(Map<String, dynamic>.from(m));
          p.id = newId();
          return p;
        }
      }
    } catch (_) {
      return null;
    }
    return _fromToml(t);
  }

  static Profile? _fromToml(String t) {
    String? str(String key) {
      final m = RegExp('^\\s*$key\\s*=\\s*"([^"]*)"', multiLine: true)
          .firstMatch(t);
      return m?.group(1);
    }

    int? intOf(String key) {
      final m =
          RegExp('^\\s*$key\\s*=\\s*(\\d+)', multiLine: true).firstMatch(t);
      return m == null ? null : int.tryParse(m.group(1)!);
    }

    final domainsMatch =
        RegExp(r'^\s*DOMAINS\s*=\s*\[([^\]]*)\]', multiLine: true)
            .firstMatch(t);
    if (domainsMatch == null) return null;
    final domains = RegExp(r'"([^"]+)"')
        .allMatches(domainsMatch.group(1)!)
        .map((m) => m.group(1)!)
        .toList();
    if (domains.isEmpty) return null;
    final p = Profile.blank()
      ..name = domains.first
      ..domains = domains
      ..key = str('ENCRYPTION_KEY') ?? ''
      ..encryption = intOf('DATA_ENCRYPTION_METHOD') ?? 1;
    final strategy = intOf('RESOLVER_BALANCING_STRATEGY');
    if (strategy != null) p.strategy = strategy;
    return p;
  }
}
