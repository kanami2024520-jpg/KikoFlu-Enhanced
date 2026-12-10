import 'dart:convert';
import 'dart:io';

import 'package:nsd/nsd.dart' as nsd;

/// A Kikoeru server found on the local network via mDNS/DNS-SD.
class DiscoveredKikoeruServer {
  const DiscoveredKikoeruServer({
    required this.name,
    required this.host,
    required this.port,
    this.scheme = 'http',
  });

  final String name;
  final String host;
  final int port;
  final String scheme;

  String get serverAddress => '$scheme://$host:$port';

  String get displayAddress => '$host:$port';
}

/// Discovers servers advertised as `_kikoeru._tcp` on the local network.
///
/// This is used by the login screen to fill the server address without the
/// user having to type an IP. It relies on the platform NSD implementation
/// (Android NsdManager / Bonjour on Apple platforms), so it works even though
/// the Android system resolver does not resolve `.local` names for browsers.
class LanDiscoveryService {
  const LanDiscoveryService();

  static const String serviceType = '_kikoeru._tcp';

  Future<List<DiscoveredKikoeruServer>> scan({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final results = <String, DiscoveredKikoeruServer>{};
    nsd.Discovery? discovery;

    try {
      discovery = await nsd.startDiscovery(
        serviceType,
        autoResolve: true,
        ipLookupType: nsd.IpLookupType.v4,
      );

      void collect() {
        final current = discovery;
        if (current == null) return;
        for (final service in current.services) {
          final host = _pickAddress(service);
          final port = service.port;
          if (host == null || port == null || port <= 0) continue;

          final key = '$host:$port';
          results.putIfAbsent(
            key,
            () => DiscoveredKikoeruServer(
              name: _displayName(service, host),
              host: host,
              port: port,
              scheme: _schemeOf(service),
            ),
          );
        }
      }

      discovery.addListener(collect);
      collect();
      await Future<void>.delayed(timeout);
    } catch (_) {
      // Discovery is best-effort: return whatever was found before the error.
    } finally {
      final current = discovery;
      if (current != null) {
        try {
          await nsd.stopDiscovery(current);
        } catch (_) {
          // Ignore cleanup errors.
        }
      }
    }

    final list = results.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  String _displayName(nsd.Service service, String fallbackHost) {
    final name = service.name?.trim();
    return (name != null && name.isNotEmpty) ? name : fallbackHost;
  }

  String _schemeOf(nsd.Service service) {
    final raw = service.txt?['scheme'];
    if (raw == null) return 'http';
    final value = utf8.decode(raw, allowMalformed: true).trim().toLowerCase();
    return value == 'https' ? 'https' : 'http';
  }

  String? _pickAddress(nsd.Service service) {
    for (final address in service.addresses ?? const <InternetAddress>[]) {
      if (address.type != InternetAddressType.IPv4) continue;
      if (address.isLoopback) continue;
      if (address.address.startsWith('169.254.')) continue;
      return address.address;
    }

    final host = service.host;
    if (host != null) {
      final parsed = InternetAddress.tryParse(host);
      if (parsed != null &&
          parsed.type == InternetAddressType.IPv4 &&
          !parsed.isLoopback) {
        return parsed.address;
      }
    }
    return null;
  }
}
