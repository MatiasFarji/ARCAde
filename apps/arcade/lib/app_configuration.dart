import 'workspace.dart';

abstract interface class ConfigurableWorkspace {
  Future<String> loadLanguage(String systemLanguage);
  Future<void> saveLanguage(String language);
  bool get includeSkuOnInvoice;
  Future<void> saveIncludeSkuOnInvoice(bool value);
  bool get priceIncludesVat;
  Future<void> savePriceIncludesVat(bool value);
}

abstract interface class PeriodicWorkspaceSync {
  Future<void> syncSharedSettings();
  Future<void> loadLocalStatisticsPreference();
  Future<ArcaCertificateStatus?> syncArcaCertificate();
}

const interfaceLanguageEnvironment = 'ARCADE_UI_LANGUAGE';

String supportedLanguage(String code) => code == 'en' ? 'en' : 'es';

SyncInterval? configurationInterval(Object? value) {
  if (value is! Map) return null;
  final amount = value['amount'];
  final unit = SyncUnit.values
      .where((unit) => unit.name == value['unit'])
      .firstOrNull;
  if (amount is! int || amount < 1 || amount > 999999 || unit == null) {
    return null;
  }
  return (amount: amount, unit: unit);
}

IssuerDetails? configurationIssuerDetails(Object? value) {
  if (value
      case {
        'activityStart': final String start,
        'grossIncome': final String income,
      }
      when start.trim().isNotEmpty && income.trim().isNotEmpty) {
    return (activityStart: start.trim(), grossIncome: income.trim());
  }
  return null;
}

Map<String, String> issuerDetailsConfiguration(IssuerDetails details) => {
  'activityStart': details.activityStart,
  'grossIncome': details.grossIncome,
};
