import 'package:flutter/services.dart';

class AccessStatus {
  const AccessStatus({
    this.vendor,
    this.manufacturer,
    this.brand,
    this.model,
    required this.label,
    required this.notifications,
    required this.notificationPermission,
    required this.batteryExempt,
  });

  final String? vendor;
  final String? manufacturer;
  final String? brand;
  final String? model;
  final String label;
  final bool notifications;
  final bool notificationPermission;
  final bool batteryExempt;

  factory AccessStatus.fromMap(Map<dynamic, dynamic> map) => AccessStatus(
        vendor: map['vendor'] as String?,
        manufacturer: map['manufacturer'] as String?,
        brand: map['brand'] as String?,
        model: map['model'] as String?,
        label: (map['label'] as String?)?.trim().isNotEmpty == true
            ? map['label'] as String
            : 'And OC',
        notifications: map['notifications'] == true,
        notificationPermission: map['notificationPermission'] == true,
        batteryExempt: map['batteryExempt'] == true,
      );
}

class AccessBridge {
  static const _channel = MethodChannel('oc_pocket/access');

  Future<AccessStatus?> readStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map>('status');
      if (raw == null) return null;
      return AccessStatus.fromMap(raw);
    } catch (_) {
      return null;
    }
  }

  Future<bool> requestNotifications({bool again = false}) async {
    try {
      return await _channel.invokeMethod<bool>('requestNotifications', {'again': again}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestBatteryExempt() async {
    try {
      return await _channel.invokeMethod<bool>('requestBatteryExempt') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> openVendorSettings(String switchName) async {
    try {
      return await _channel.invokeMethod<String>('openVendorSettings', {'switch': switchName});
    } catch (_) {
      return null;
    }
  }

  Future<bool> openAppDetails() async {
    try {
      return await _channel.invokeMethod<bool>('openAppDetails') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openUrl(String url) async {
    try {
      return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
