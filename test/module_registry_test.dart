import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:module_interface/module_interface.dart';
import 'package:super_app/modules/module_registry.dart';

final _sampleProvider = Provider<String>((ref) => 'default');

class _TestModule extends BaseModule {
  _TestModule({
    required this.name,
    this.validationError,
    this.deps = const [],
    this.overrides = const [],
    this.initLog,
  });

  @override
  final String name;
  @override
  String get displayName => name;
  @override
  String get description => 'Test module $name';
  @override
  String get version => '1.0.0';

  final String? validationError;
  final List<String> deps;
  final List<Override> overrides;
  final List<String>? initLog;

  int initCount = 0;
  int loginCount = 0;
  int logoutCount = 0;

  @override
  List<String> get dependencies => deps;

  @override
  List<Override> get providerOverrides => overrides;

  @override
  String? validate() => validationError;

  @override
  Future<void> initialize() async {
    initCount++;
    initLog?.add(name);
  }

  @override
  Future<void> onUserLogin() async {
    loginCount++;
  }

  @override
  Future<void> onUserLogout() async {
    logoutCount++;
  }
}

void main() {
  setUp(() {
    ModuleRegistry.clear();
    dotenv.testLoad(
      fileInput: '''
ENABLE_MODULE_BASE=true
ENABLE_MODULE_CHILD=true
ENABLE_MODULE_INVALID=true
ENABLE_MODULE_DISABLED=false
''',
    );
  });

  tearDown(ModuleRegistry.clear);

  test('skips initialization for modules that fail validate()', () async {
    final initOrder = <String>[];
    final base = _TestModule(name: 'base', initLog: initOrder);
    final child = _TestModule(name: 'child', deps: const ['base'], initLog: initOrder);
    final invalid = _TestModule(
      name: 'invalid',
      validationError: 'Missing API key',
      initLog: initOrder,
    );

    ModuleRegistry.registerAll([child, invalid, base]);
    await ModuleRegistry.initializeAll();

    expect(initOrder, ['base', 'child']);
    expect(base.initCount, 1);
    expect(child.initCount, 1);
    expect(invalid.initCount, 0);
  });

  test('aggregates providerOverrides and dispatches login/logout hooks to active modules', () async {
    final active = _TestModule(
      name: 'base',
      overrides: [_sampleProvider.overrideWithValue('from-module')],
    );
    final disabled = _TestModule(name: 'disabled');

    ModuleRegistry.registerAll([active, disabled]);

    final container = ProviderContainer(
      overrides: [...ModuleRegistry.allProviderOverrides],
    );
    addTearDown(container.dispose);
    expect(container.read(_sampleProvider), 'from-module');

    await ModuleRegistry.notifyUserLogin();
    await ModuleRegistry.notifyUserLogout();

    expect(active.loginCount, 1);
    expect(active.logoutCount, 1);
    expect(disabled.loginCount, 0);
    expect(disabled.logoutCount, 0);
  });
}
