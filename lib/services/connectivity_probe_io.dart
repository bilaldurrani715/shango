import 'dart:io';

Future<bool> probeInternetConnection() async {
  final res = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 3));
  return res.isNotEmpty && res[0].rawAddress.isNotEmpty;
}
