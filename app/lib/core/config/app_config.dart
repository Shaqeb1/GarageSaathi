enum AppEnvironment { local, staging, prod }

class AppConfig {
  const AppConfig({
    required this.environment,
    required this.apiBaseUrl,
    required this.useDevAuth,
    required this.devUserId,
    this.useSyntheticData = false,
    this.buildVersion = '0.1.0+1',
    this.commitSha = 'local',
  });

  final AppEnvironment environment;
  final String apiBaseUrl;
  final bool useDevAuth;
  final String devUserId;
  final bool useSyntheticData;
  final String buildVersion;
  final String commitSha;

  bool get requiresHttps => environment != AppEnvironment.local;

  bool get hasValidApiUrl {
    if (apiBaseUrl.isEmpty) return false;
    final parsed = Uri.tryParse(apiBaseUrl);
    if (parsed == null || parsed.host.isEmpty) return false;
    if (requiresHttps) return parsed.scheme == 'https';
    return parsed.scheme == 'http' || parsed.scheme == 'https';
  }

  String get applicationId => switch (environment) {
        AppEnvironment.local => 'com.classicautomotive.workshop.local',
        AppEnvironment.staging => 'com.classicautomotive.workshop.staging',
        AppEnvironment.prod => 'com.classicautomotive.workshop',
      };

  factory AppConfig.fromEnvironment() {
    const rawEnv = String.fromEnvironment('ENV', defaultValue: 'local');
    const rawApiUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');
    const rawDevAuth = bool.fromEnvironment('USE_DEV_AUTH', defaultValue: true);
    const rawDevUserId =
        String.fromEnvironment('DEV_USER_ID', defaultValue: 'usr_owner_demo');
    const rawSynthetic =
        bool.fromEnvironment('USE_SYNTHETIC_DATA', defaultValue: true);
    const rawBuildVersion =
        String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0+1');
    const rawCommitSha =
        String.fromEnvironment('COMMIT_SHA', defaultValue: 'local');

    final environment = switch (rawEnv.toLowerCase()) {
      'staging' => AppEnvironment.staging,
      'prod' || 'production' => AppEnvironment.prod,
      _ => AppEnvironment.local,
    };

    final apiBaseUrl = rawApiUrl.isNotEmpty
        ? rawApiUrl
        : switch (environment) {
            AppEnvironment.local => 'http://127.0.0.1:8787',
            AppEnvironment.staging => '',
            AppEnvironment.prod => '',
          };

    // Never allow local dev auth or synthetic offline repository in staging/prod.
    final isLocal = environment == AppEnvironment.local;
    final useDevAuth = isLocal && rawDevAuth;
    final useSyntheticData = isLocal && rawSynthetic && rawApiUrl.isEmpty;

    return AppConfig(
      environment: environment,
      apiBaseUrl: apiBaseUrl,
      useDevAuth: useDevAuth,
      devUserId: rawDevUserId,
      useSyntheticData: useSyntheticData,
      buildVersion: rawBuildVersion,
      commitSha: rawCommitSha,
    );
  }
}
