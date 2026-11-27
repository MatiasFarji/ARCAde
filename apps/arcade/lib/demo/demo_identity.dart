import 'dart:convert';

import 'package:crypto/crypto.dart';

const _weights = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];

int demoCuitDigit(String firstTen) {
  var sum = 0;
  for (var i = 0; i < _weights.length; i++) {
    sum += (firstTen.codeUnitAt(i) - 48) * _weights[i];
  }
  return (11 - sum % 11) % 11;
}

bool isDemoCuit(String cuit) =>
    RegExp(r'^(?:20|23|24|27|30|33|34)[0-9]{9}$').hasMatch(cuit) &&
    demoCuitDigit(cuit.substring(0, 10)) == int.parse(cuit[10]);

String demoName(String cuit) {
  final digest = sha256.convert(utf8.encode('arcade.demo.identity.v1:$cuit'));
  return 'Demo ${digest.toString().substring(0, 12).toUpperCase()}';
}
