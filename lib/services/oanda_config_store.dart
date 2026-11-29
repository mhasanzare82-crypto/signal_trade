import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class OandaConfig {
  const OandaConfig({
    required this.accountId,
    required this.token,
    required this.environment,
  });

  final String accountId;
  final String token;
  final OandaEnvironment environment;

  bool get isComplete => accountId.trim().isNotEmpty && token.trim().isNotEmpty;
}

enum OandaEnvironment { practice, live }

class OandaConfigStore {
  OandaConfigStore()
      : _storage = const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<OandaConfig?> read() async {
    final accountId = await _storage.read(key: 'oanda_account_id');
    final token = await _storage.read(key: 'oanda_access_token');
    final environment = await _storage.read(key: 'oanda_environment');
    if (accountId == null || token == null) return null;
    return OandaConfig(
      accountId: accountId,
      token: token,
      environment: environment == 'live'
          ? OandaEnvironment.live
          : OandaEnvironment.practice,
    );
  }

  Future<void> save(OandaConfig config) async {
    await _storage.write(key: 'oanda_account_id', value: config.accountId.trim());
    await _storage.write(key: 'oanda_access_token', value: config.token.trim());
    await _storage.write(
      key: 'oanda_environment',
      value: config.environment == OandaEnvironment.live ? 'live' : 'practice',
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: 'oanda_account_id');
    await _storage.delete(key: 'oanda_access_token');
    await _storage.delete(key: 'oanda_environment');
  }
}
