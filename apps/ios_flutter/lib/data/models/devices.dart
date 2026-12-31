import 'json_utils.dart';

/// One collector device registered with the cloud service.
class DeviceInfo {
  const DeviceInfo({
    this.deviceId = '',
    this.deviceName = '',
    this.online = false,
    this.lastSyncAt,
    this.lastHeartbeatAt,
    this.collectorVersion,
    this.platform,
    this.harnesses = const <String>[],
    this.enabledHarnesses = const <String>[],
    this.eventCount30d = 0,
    this.createdAt,
  });

  final String deviceId;
  final String deviceName;
  final bool online;
  final String? lastSyncAt;
  final String? lastHeartbeatAt;
  final String? collectorVersion;
  final String? platform;
  final List<String> harnesses;
  final List<String> enabledHarnesses;
  final int eventCount30d;
  final String? createdAt;

  factory DeviceInfo.fromJson(Map<String, dynamic> json) => DeviceInfo(
        deviceId: asString(json['device_id']),
        deviceName: asString(json['device_name']),
        online: asBool(json['online']),
        lastSyncAt: asStringOrNull(json['last_sync_at']),
        lastHeartbeatAt: asStringOrNull(json['last_heartbeat_at']),
        collectorVersion: asStringOrNull(json['collector_version']),
        platform: asStringOrNull(json['platform']),
        harnesses: asStringList(json['harnesses']),
        enabledHarnesses: asStringList(json['enabled_harnesses']),
        eventCount30d: asInt(json['event_count_30d']),
        createdAt: asStringOrNull(json['created_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'device_id': deviceId,
        'device_name': deviceName,
        'online': online,
        'last_sync_at': lastSyncAt,
        'last_heartbeat_at': lastHeartbeatAt,
        'collector_version': collectorVersion,
        'platform': platform,
        'harnesses': harnesses,
        'enabled_harnesses': enabledHarnesses,
        'event_count_30d': eventCount30d,
        'created_at': createdAt,
      };
}

/// `GET /devices` response.
class DevicesResponse {
  const DevicesResponse({this.devices = const <DeviceInfo>[], this.onlineWindowSeconds = 0, this.generatedAt});

  final List<DeviceInfo> devices;
  final int onlineWindowSeconds;
  final String? generatedAt;

  factory DevicesResponse.fromJson(Map<String, dynamic> json) => DevicesResponse(
        devices: asList(json['devices'], DeviceInfo.fromJson),
        onlineWindowSeconds: asInt(json['online_window_seconds']),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'devices': devices.map((device) => device.toJson()).toList(growable: false),
        'online_window_seconds': onlineWindowSeconds,
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
