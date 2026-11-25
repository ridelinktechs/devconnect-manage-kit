import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Cached host + the server's stable machineId for identity verification.
class _CachedHost {
  final String host;
  final String machineId;
  const _CachedHost(this.host, this.machineId);
}

/// Hands out dart:io's own HttpClient, whatever overrides are installed.
class _NoHttpOverrides extends HttpOverrides {}

/// UDP discovery port — server broadcasts beacons here.
const int _discoveryPort = 41234;

/// What the desktop calls itself in its beacon and on `GET /`.
const _desktopApp = 'DevConnect Manage Tool';

/// A dart:io HttpClient that no HttpOverrides intercepts.
HttpClient rawHttpClient() =>
    HttpOverrides.runWithHttpOverrides(HttpClient.new, _NoHttpOverrides());

/// Opens DevConnect's own sockets past any HttpOverrides: through
/// `DevConnectHttpOverrides` they would show up as the app's requests.
final wsHttpClient = rawHttpClient();

/// XOR key for obfuscating cached data.
const String _cacheKey = 'DcN3t\$ecR7!';

/// Cache file for last known server host.
File get _cacheFile => File('${Directory.systemTemp.path}/.dc_session');

/// XOR encrypt/decrypt with key.
String _xorCipher(String input, String key) {
  final output = StringBuffer();
  for (int i = 0; i < input.length; i++) {
    output.writeCharCode(input.codeUnitAt(i) ^ key.codeUnitAt(i % key.length));
  }
  return output.toString();
}

/// Save discovered server host to cache file (encrypted), keyed by host +
/// machineId so stale entries from a different desktop can be invalidated.
Future<void> saveHostCache(String host, int port, String? machineId) async {
  try {
    final plain = jsonEncode({
      'h': host,
      'p': port,
      't': DateTime.now().millisecondsSinceEpoch,
      if (machineId != null) 'm': machineId,
    });
    final encrypted = base64Encode(utf8.encode(_xorCipher(plain, _cacheKey)));
    await _cacheFile.writeAsString(encrypted);
  } catch (_) {}
}

/// Read cached server host (decrypted). Returns null if expired, missing,
/// or if the cache doesn't carry a machineId (legacy entries are ignored
/// since they can't be verified).
Future<_CachedHost?> _readHostCache(int port) async {
  try {
    if (!await _cacheFile.exists()) return null;
    final encrypted = await _cacheFile.readAsString();
    final decrypted =
        _xorCipher(utf8.decode(base64Decode(encrypted)), _cacheKey);
    final data = jsonDecode(decrypted) as Map<String, dynamic>;
    // Expire after 24 hours
    final cachedTime = data['t'] as int? ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - cachedTime > 24 * 3600000) {
      return null;
    }
    if (data['p'] != port) return null;
    final host = data['h'] as String?;
    final machineId = data['m'] as String?;
    // Require machineId — legacy caches without it cannot be verified and
    // would re-introduce the simulator/device-swap bug we are fixing.
    if (host == null || machineId == null || machineId.isEmpty) return null;
    return _CachedHost(host, machineId);
  } catch (_) {}
  return null;
}

/// The desktop's machineId when [host] answers `GET /` as DevConnect (an
/// open port alone isn't enough); null otherwise.
Future<String?> probeDesktop(String host, int port,
    {Duration connectTimeout = const Duration(milliseconds: 300)}) async {
  final client = rawHttpClient()..connectionTimeout = connectTimeout;
  try {
    final request = await client.getUrl(Uri(scheme: 'http', host: host, port: port));
    final response = await request.close().timeout(const Duration(seconds: 1));
    final body = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 1));
    final json = jsonDecode(body);
    return json is Map && json['app'] == _desktopApp
        ? '${json['machineId'] ?? ''}'
        : null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Finds the DevConnect desktop: the cached one, the emulator/USB hosts or
/// a beacon (preferring the cached desktop's), then the device's own Wi-Fi
/// or Ethernet /24. Null when none answers. [isRejected] skips a desktop
/// that failed the pairing check.
Future<String?> autoDetectHost(int port,
    {bool Function(String host, String machineId)? isRejected}) async {
  bool rejected(String host, String machineId) =>
      isRejected?.call(host, machineId) ?? false;

  final cached = await _readHostCache(port);
  if (cached != null && !rejected(cached.host, cached.machineId)) {
    final machineId = await probeDesktop(cached.host, port,
        connectTimeout: const Duration(milliseconds: 800));
    if (machineId == cached.machineId) return cached.host;
  }

  // USB (adb reverse) and emulators answer on these at once; Wi-Fi
  // devices hear a beacon.
  final knownHosts = Platform.isAndroid
      ? ['10.0.2.2', '10.0.3.2', 'localhost', '127.0.0.1']
      : ['localhost', '127.0.0.1'];
  final found = await _firstNonNull([
    _listenForBeacon(port, cached?.machineId, rejected),
    for (final host in knownHosts)
      probeDesktop(host, port,
              connectTimeout: const Duration(milliseconds: 800))
          .then((id) => id != null && !rejected(host, id) ? host : null),
  ]);
  if (found != null) return found;

  return scanHosts(await _lanHosts(), port, rejected);
}

/// Returns the first non-null result from a list of futures.
/// Waits for all to complete; returns first non-null in order.
Future<String?> _firstNonNull(List<Future<String?>> futures) async {
  final completer = Completer<String?>();
  int remaining = futures.length;

  for (final future in futures) {
    future.then((value) {
      if (value != null && !completer.isCompleted) {
        completer.complete(value);
      } else {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      }
    }).catchError((_) {
      remaining--;
      if (remaining == 0 && !completer.isCompleted) {
        completer.complete(null);
      }
    });
  }

  return completer.future;
}

/// Listens up to 3 s for the desktop's UDP beacon
/// (`{"type":"devconnect_beacon","port":9090,"machineId":…}`): the one
/// from [preferredMachineId] wins at once, else the first heard.
Future<String?> _listenForBeacon(int expectedPort, String? preferredMachineId,
    bool Function(String host, String machineId) rejected) async {
  RawDatagramSocket? udp;
  try {
    udp = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      _discoveryPort,
      reuseAddress: true,
    );

    final completer = Completer<String?>();
    String? first;
    final timer = Timer(const Duration(seconds: 3), () {
      if (!completer.isCompleted) completer.complete(first);
    });

    udp.listen((event) {
      if (event != RawSocketEvent.read || completer.isCompleted) return;
      final datagram = udp!.receive();
      if (datagram == null) return;
      try {
        final data = jsonDecode(utf8.decode(datagram.data));
        if (data['type'] != 'devconnect_beacon' ||
            data['port'] != expectedPort) {
          return;
        }
        final host = datagram.address.address;
        final machineId = '${data['machineId'] ?? ''}';
        if (rejected(host, machineId)) return;
        if (preferredMachineId == null || machineId == preferredMachineId) {
          timer.cancel();
          completer.complete(host);
        } else {
          first ??= host;
        }
      } catch (_) {}
    });

    return await completer.future;
  } catch (_) {
    return null;
  } finally {
    udp?.close();
  }
}

/// .1–.254 of each IPv4 /24 this device is on over Wi-Fi or Ethernet
/// (not cellular, VPN or loopback).
Future<List<String>> _lanHosts() async {
  final hosts = <String>[];
  try {
    for (final iface in await NetworkInterface.list()) {
      if (!RegExp(r'^(wl|eth|en|wi-?fi)', caseSensitive: false)
          .hasMatch(iface.name)) {
        continue;
      }
      for (final addr in iface.addresses) {
        final parts = addr.address.split('.');
        if (addr.type != InternetAddressType.IPv4 ||
            addr.isLoopback ||
            addr.isLinkLocal ||
            parts.length != 4) {
          continue;
        }
        final subnet = parts.take(3).join('.');
        for (var i = 1; i <= 254; i++) {
          final host = '$subnet.$i';
          if (host != addr.address && !hosts.contains(host)) hosts.add(host);
        }
      }
    }
  } catch (_) {}
  return hosts;
}

/// The first of [hosts] that answers as a desktop not [rejected], probing
/// at most 32 at a time.
Future<String?> scanHosts(List<String> hosts, int port,
    bool Function(String host, String machineId) rejected) async {
  String? found;
  var next = 0;
  Future<void> worker() async {
    while (found == null && next < hosts.length) {
      final host = hosts[next++];
      final machineId = await probeDesktop(host, port);
      if (machineId != null && !rejected(host, machineId)) found ??= host;
    }
  }

  await Future.wait([for (var i = 0; i < 32; i++) worker()]);
  return found;
}
