import 'package:flutter_test/flutter_test.dart';
import 'package:shavix/models/profile.dart';

void main() {
  test('shavix:// link round-trips', () {
    final p = Profile.blank()
      ..name = 'Test'
      ..domains = ['t.example.com']
      ..key = 'secret'
      ..preset = 'turbo'
      ..advanced = {'ARQ_WINDOW_SIZE': 900};
    final back = Profile.tryImport(p.toLink());
    expect(back, isNotNull);
    expect(back!.name, 'Test');
    expect(back.domains, ['t.example.com']);
    expect(back.key, 'secret');
    expect(back.preset, 'turbo');
    expect(back.advanced['ARQ_WINDOW_SIZE'], 900);
    expect(back.id, isNot(p.id));
  });

  test('imports a MasterDnsVPN TOML snippet', () {
    const toml = '''
DOMAINS = ["a.example.com", "b.example.com"]
DATA_ENCRYPTION_METHOD = 2
ENCRYPTION_KEY = "abc123"
RESOLVER_BALANCING_STRATEGY = 6
''';
    final p = Profile.tryImport(toml);
    expect(p, isNotNull);
    expect(p!.domains.length, 2);
    expect(p.encryption, 2);
    expect(p.key, 'abc123');
    expect(p.strategy, 6);
  });

  test('rejects garbage', () {
    expect(Profile.tryImport('hello world'), isNull);
  });
}
