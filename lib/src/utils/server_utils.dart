class ServerUtils {
  static const String officialHostKeyword = 'api.asmr';
  static const String defaultRemoteHost = 'https://api.asmr-200.com';
  static const String defaultLocalHost = 'localhost:8888';

  static const List<String> preferredHosts = [
    'api.asmr-200.com',
    'api.asmr.one',
    'api.asmr-100.com',
    'api.asmr-300.com',
  ];

  /// Checks if the provided host string corresponds to the official server.
  static bool isOfficialServer(String? host) {
    if (host == null || host.isEmpty) return false;
    return host.contains(officialHostKeyword);
  }

  /// Whether [host] points at a server on the local network (loopback, private
  /// IPv4 ranges, `.local` names or a bare LAN hostname without a public TLD).
  ///
  /// Local servers are allowed to use the full-id shuffling path, which costs
  /// more traffic than the seeded `/api/works` random order.
  static bool isLocalServer(String? host) {
    if (host == null) return false;
    var value = host.trim().toLowerCase();
    if (value.isEmpty) return false;

    if (value.startsWith('http://')) {
      value = value.substring(7);
    } else if (value.startsWith('https://')) {
      value = value.substring(8);
    }
    // Strip path/query and port.
    final slash = value.indexOf('/');
    if (slash >= 0) value = value.substring(0, slash);
    final colon = value.lastIndexOf(':');
    if (colon > 0 && !value.contains(']')) {
      final port = value.substring(colon + 1);
      if (int.tryParse(port) != null) value = value.substring(0, colon);
    }
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    if (value.isEmpty) return false;

    if (value == 'localhost' ||
        value.endsWith('.localhost') ||
        value.endsWith('.local')) {
      return true;
    }

    final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
        .firstMatch(value);
    if (ipv4 != null) {
      final a = int.parse(ipv4.group(1)!);
      final b = int.parse(ipv4.group(2)!);
      if (a == 127 || a == 10) return true;
      if (a == 192 && b == 168) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 169 && b == 254) return true;
      return false;
    }

    // No dot: a bare LAN hostname such as "nas" or "kuionc".
    if (!value.contains('.')) return true;
    return false;
  }
}
