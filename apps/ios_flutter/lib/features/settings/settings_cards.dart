import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/devices.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_pill.dart';
import '../../widgets/tabular_number.dart';

/// Connection status, endpoint summary and device card widgets used by the
/// Settings tab. Extracted from settings_page.dart to keep that file small.

String maskReadToken(String token) {
  if (token.isEmpty) return '未设置';
  if (token.length <= 4) return '•' * token.length;
  return '${'•' * 8}${token.substring(token.length - 4)}';
}

class SettingsConnectionStatusLine extends StatelessWidget {
  const SettingsConnectionStatusLine({super.key, required this.icon, required this.color, required this.text, this.pulse = false});

  final IconData icon;
  final Color color;
  final String text;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.15 : 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32), width: 0.9),
      ),
      child: Row(
        children: <Widget>[
          if (pulse)
            SizedBox(width: 18, height: 18, child: Center(child: PulseDot(color: color, size: 6)))
          else
            Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: context.texts.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700, fontSize: 12, height: 1.35))),
        ],
      ),
    );
  }
}

class SettingsCurrentEndpoint extends StatelessWidget {
  const SettingsCurrentEndpoint({super.key, required this.baseUrl, required this.readToken});

  final String baseUrl;
  final String readToken;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final mono = context.mono.copyWith(fontSize: 11.5, color: palette.inkSecondary, height: 1.35);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: palette.insetFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 56, child: Text('服务器', style: context.texts.labelSmall?.copyWith(color: palette.onMuted))),
              Expanded(child: Text(baseUrl, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              SizedBox(width: 56, child: Text('Token', style: context.texts.labelSmall?.copyWith(color: palette.onMuted))),
              Expanded(child: Text(maskReadToken(readToken), maxLines: 1, overflow: TextOverflow.ellipsis, style: mono)),
            ],
          ),
        ],
      ),
    );
  }
}

class SettingsDeviceCard extends StatelessWidget {
  const SettingsDeviceCard({super.key, required this.device});

  final DeviceInfo device;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final online = device.online;
    final statusColor = online ? palette.success : palette.muted;
    final title = device.deviceName.isEmpty ? device.deviceId : device.deviceName;
    final heartbeat = parseIso(device.lastHeartbeatAt);
    return GlassCard(
      key: ValueKey<String>('device-card-${device.deviceId}'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              PulseDot(color: statusColor, size: 8, breathe: online, cycles: 3),
              const SizedBox(width: 2),
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2))),
              InfoChip(label: online ? '在线' : '离线', color: statusColor, dense: true),
            ],
          ),
          if (device.deviceName.isNotEmpty && device.deviceId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 22, top: 1),
              child: Text(device.deviceId, style: context.mono.copyWith(fontSize: 10, color: palette.onMuted)),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              if ((device.platform ?? '').isNotEmpty) InfoChip(label: device.platform!, color: palette.accentSecondary, icon: Icons.computer_rounded),
              if ((device.collectorVersion ?? '').isNotEmpty) InfoChip(label: 'collector ${device.collectorVersion}', color: palette.accent, icon: Icons.memory_rounded),
              InfoChip(label: '30 天 ${formatInt(device.eventCount30d)} 次事件', color: palette.chartSeries[1], icon: Icons.bolt_rounded),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: palette.hairline),
          const SizedBox(height: 8),
          SettingsDeviceField(label: '最后同步', value: formatIsoDateTime(device.lastSyncAt)),
          const SizedBox(height: 4),
          SettingsDeviceField(label: '最后心跳', value: formatRelativeTime(heartbeat), detail: formatIsoDateTime(device.lastHeartbeatAt)),
          if (device.enabledHarnesses.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text('已启用 Harness', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final harness in device.enabledHarnesses)
                  Opacity(
                    opacity: online ? 1 : 0.55,
                    child: InfoChip(label: harnessDisplayName(harness), color: online ? palette.accent : palette.muted, icon: Icons.toggle_on_rounded, dense: true),
                  ),
              ],
            ),
          ],
          if (device.harnesses.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text('检测到的 Harness', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final harness in device.harnesses) InfoChip(label: harnessDisplayName(harness), color: palette.onMuted, dense: true),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class SettingsDeviceField extends StatelessWidget {
  const SettingsDeviceField({super.key, required this.label, required this.value, this.detail});

  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(width: 64, child: Padding(padding: const EdgeInsets.only(top: 1), child: Text(label, style: context.texts.labelSmall?.copyWith(color: palette.onMuted)))),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TabularNumber(value, style: context.texts.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (detail != null && detail != value)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(detail!, style: context.mono.copyWith(fontSize: 10, color: palette.onMuted)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
