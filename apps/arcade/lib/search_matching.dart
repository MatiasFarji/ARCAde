import 'invoice_index.dart';

bool matchesTaxId(String query, String? taxId) {
  final digits = taxIdDigits(query);
  return digits.isNotEmpty &&
      RegExp(r'^[0-9 -]+$').hasMatch(query.trim()) &&
      taxIdDigits(taxId ?? '').contains(digits);
}

bool matchesSearch(String query, Iterable<String?> values) {
  final text = values.nonNulls.join(' ').toLowerCase();
  return query.trim().toLowerCase().split(RegExp(r'\s+')).every(text.contains);
}
