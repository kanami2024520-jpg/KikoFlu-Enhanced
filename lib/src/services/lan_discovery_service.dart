import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:nsd/nsd.dart' as nsd;

import 'log_service.dart';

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
/// Android uses a native JmDNS bridge (the same approach as Moonlight): the
/// system NSD/resolver is unreliable for custom services and cannot resolve
/// `.local` names. Other platforms use the `nsd` plugin. If mDNS finds
/// nothing, a unicast /24 scan on port 8888 is used as a last resort.
class LanDiscoveryService {
  const LanDiscoveryService();

  static const String serviceType = '_kikoeru._tcp';
  static const int _kikoeruPort = 8888;
  static const MethodChannel _androidChannel = MethodChannel(
    'com.meteor.kikoeruflutter/lan_discovery',
  );

  Future<List<DiscoveredKikoeruServer>> scan({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    var results = <DiscoveredKikoeruServer>[];

    if (Platform.isAndroid) {
      results = await _scanAndroid(timeout: timeout);
    } else {
      results = await _scanWithNsd(timeout: timeout);
    }

    if (results.isEmpty) {
      LogService.instance.info(
        'LAN: mDNS found nothing, trying subnet scan',
        tag: 'LAN',
      );
      results = await _scanSubnet();
    }

    results.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return results;
  }

  Future<List<DiscoveredKikoeruServer>> _scanAndroid({
    required Duration timeout,
  }) async {
    final results = <String, DiscoveredKikoeruServer>{};

    Future<void> onCall(MethodCall call) async {
      switch (call.method) {
        case 'onService':
          final args = call.arguments;
          if (args is Map) {
            final host = args['host']?.toString().trim();
            final name = args['name']?.toString().trim();
            final port = (args['port'] as num?)?.toInt();
            if (host != null &&
                host.isNotEmpty &&
                !host.startsWith('127.') &&
                !host.startsWith('169.254.') &&
                port != null &&
                port > 0) {
              results.putIfAbsent(
                '$host:$port',
                () => DiscoveredKikoeruServer(
                  name: (name != null && name.isNotEmpty) ? name : host,
                  host: host,
                  port: port,
                ),
              );
            }
          }
          break;
        case 'onStarted':
          LogService.instance.info('LAN: native discovery started', tag: 'LAN');
          break;
        case 'onError':
          LogService.instance.warning(
            'LAN: native discovery error: ${call.arguments}',
            tag: 'LAN',
          );
          break;
      }
    }

    _androidChannel.setMethodCallHandler(onCall);
    try {
      await _androidChannel.invokeMethod<void>('start');
      await Future<void>.delayed(timeout);
    } catch (e) {
      LogService.instance.warning('LAN: native start failed: $e', tag: 'LAN');
    } finally {
      try {
        await _androidChannel.invokeMethod<void>('stop');
      } catch (_) {
        // Ignore cleanup errors.
      }
      _androidChannel.setMethodCallHandler(null);
    }

    LogService.instance.info(
      'LAN: native mDNS found ${results.length}',
      tag: 'LAN',
    );
    return results.values.toList();
  }

  Future<List<DiscoveredKikoeruServer>> _scanWithNsd({
    required Duration timeout,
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
    } catch (e) {
      LogService.instance.warning('LAN: nsd failed: $e', tag: 'LAN');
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

    return results.values.toList();
  }

  Future<List<DiscoveredKikoeruServer>> _scanSubnet() async {
    final prefixes = <String>{};

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('tun') ||
            name.contains('vpn') ||
            name.contains('clash') ||
            name.contains('meta')) {
          continue;
        }
        for (final address in iface.addresses) {
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          final first = int.tryParse(parts[0]) ?? -1;
          final second = int.tryParse(parts[1]) ?? -1;
          final isPrivate = first == 10 ||
              (first == 172 && second >= 16 && second <= 31) ||
              (first == 192 && second == 168);
          if (isPrivate) {
            prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }
    } catch (e) {
      LogService.instance.warning(
        'LAN: cannot list interfaces for subnet scan: $e',
        tag: 'LAN',
      );
    }

    if (prefixes.isEmpty) return [];

    final results = <String, DiscoveredKikoeruServer>{};
    for (final prefix in prefixes) {
      LogService.instance.info('LAN: subnet scan $prefix.0/24', tag: 'LAN');
      var next = 1;

      Future<void> worker() async {
        while (true) {
          final host = next++;
          if (host > 254) return;
          final ip = '$prefix.$host';
          try {
            final socket = await Socket.connect(
              ip,
              _kikoeruPort,
              timeout: const Duration(milliseconds: 250),
            );
            socket.destroy();
            if (await _looksLikeKikoeru(ip)) {
              results.putIfAbsent(
                '$ip:$_kikoeruPort',
                () => DiscoveredKikoeruServer(
                  name: 'Kikoeru ($ip)',
                  host: ip,
                  port: _kikoeruPort,
                ),
              );
            }
          } catch (_) {
            // Host is offline or the port is closed.
          }
        }
      }

      await Future.wait(List.generate(24, (_) => worker()));
    }

    LogService.instance.info(
      'LAN: subnet scan found ${results.length}',
      tag: 'LAN',
    );
    return results.values.toList();
  }

  Future<bool> _looksLikeKikoeru(String ip) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 400);
    try {
      final request = await client.getUrl(
        Uri.parse('http://$ip:$_kikoeruPort/api/health'),
      );
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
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
