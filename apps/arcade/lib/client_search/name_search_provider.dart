final class ClientNameMatch {
  const ClientNameMatch({
    required this.name,
    required this.taxId,
    this.age,
    this.approximateAge = false,
    this.province = '',
    this.locality = '',
  });

  final String name;
  final String taxId;
  final int? age;
  final bool approximateAge;
  final String province;
  final String locality;
}

typedef ClientNamePage = ({List<ClientNameMatch> matches, String? nextCursor});

abstract interface class ClientNameProvider {
  String get name;

  Future<ClientNamePage> search(String query, {String? cursor});
}
