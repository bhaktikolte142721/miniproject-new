import 'package:flutter_test/flutter_test.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';

void main() {
  test('ApiConfig provides exact local and production base URLs', () {
    const local = ApiConfig.local();
    const prod = ApiConfig.production();

    expect(local.environment, ApiEnvironment.local);
    expect(local.baseUrl, 'http://127.0.0.1:3000');
    expect(
      local.buildUri('/health').toString(),
      'http://127.0.0.1:3000/api/health',
    );

    expect(prod.environment, ApiEnvironment.production);
    expect(prod.baseUrl, 'https://miniproject-new-production.up.railway.app');
    expect(
      prod.buildUri('patients', queryParameters: {'status': 'active'}).toString(),
      'https://miniproject-new-production.up.railway.app/api/patients?status=active',
    );
  });

  test('ApiConfig.fromEnvironment defaults to production Railway backend', () {
    final config = ApiConfig.fromEnvironment();

    expect(config.environment, ApiEnvironment.production);
    expect(config.baseUrl, 'https://miniproject-new-production.up.railway.app');
    expect(
      config.buildUri('/health').toString(),
      'https://miniproject-new-production.up.railway.app/api/health',
    );
  });

  test('ApiConfig.resolve preserves local development and base URL overrides', () {
    final localEnv = ApiConfig.resolve(envOverride: 'local');
    expect(localEnv.environment, ApiEnvironment.local);
    expect(localEnv.baseUrl, 'http://127.0.0.1:3000');

    final explicitProd = ApiConfig.resolve(envOverride: 'production');
    expect(explicitProd.environment, ApiEnvironment.production);
    expect(explicitProd.baseUrl, 'https://miniproject-new-production.up.railway.app');

    final emulatorOverride = ApiConfig.resolve(
      urlOverride: 'http://10.0.2.2:3000/',
    );
    expect(emulatorOverride.environment, ApiEnvironment.local);
    expect(emulatorOverride.baseUrl, 'http://10.0.2.2:3000');
  });
}
