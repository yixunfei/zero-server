import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';

/// 颜色配合图标和文字区分职责，外部资源类型只按明确声明识别。
typedef BoardNodeStyle = ({IconData icon, String label, Color accent});

extension BoardNodePresentation on BoardNode {
  bool get canQuickEdit =>
      unique && (design != null || kafkaBroker || draftDependency);
  bool get canRemove =>
      unique && (!dependency || kafkaBroker || draftDependency);
  int get blockingCount => issues.where((item) => item.blocking).length;

  BoardNodeStyle styleOf(ColorScheme colors) {
    final dark = colors.brightness == Brightness.dark;
    if (!dependency) {
      return design?.remote == false
          ? (icon: Icons.memory, label: '本地模块', accent: colors.tertiary)
          : (icon: Icons.dns_outlined, label: '逻辑服务', accent: colors.primary);
    }
    final storage = dark ? const Color(0xffa1c9ff) : const Color(0xff225d98);
    final transport = dark ? const Color(0xffffc387) : const Color(0xff894900);
    final routing = dark ? const Color(0xffceb6ff) : const Color(0xff644292);
    final type = ArchitectureDependency.read(object);
    if (kafkaBroker) {
      return (icon: Icons.hub_outlined, label: 'Kafka 集群', accent: transport);
    }
    final (icon, accent) = switch (type) {
      ArchitectureDependency.redis => (Icons.bolt_outlined, transport),
      ArchitectureDependency.kafka => (Icons.hub_outlined, transport),
      ArchitectureDependency.mongo => (Icons.description_outlined, storage),
      ArchitectureDependency.clickhouse => (Icons.analytics_outlined, storage),
      ArchitectureDependency.hadoop => (Icons.folder_copy_outlined, storage),
      ArchitectureDependency.nacos => (Icons.travel_explore, routing),
      ArchitectureDependency.leaseRegistry => (Icons.timer_outlined, routing),
      ArchitectureDependency.proxy => (Icons.alt_route, routing),
      ArchitectureDependency.externalApi => (Icons.api, routing),
      ArchitectureDependency.externalClient => (
        Icons.devices_outlined,
        routing,
      ),
      ArchitectureDependency.objectStorage => (Icons.cloud_outlined, storage),
      ArchitectureDependency.mysql => (
        Icons.table_chart_outlined,
        dark ? const Color(0xff8bd9dc) : const Color(0xff01696f),
      ),
      ArchitectureDependency.postgresql ||
      null => (Icons.storage_outlined, storage),
    };
    return (
      icon: icon,
      label:
          type?.label ??
          (object.attributes['provider'] == ServiceStateDomain.provider
              ? 'PostgreSQL'
              : '外部组件'),
      accent: accent,
    );
  }
}
