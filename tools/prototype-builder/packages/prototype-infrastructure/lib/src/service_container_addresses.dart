import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

/// Java 字面式保留原公开地址，仅在显式容器入口启用已声明的网络 DNS 地址。
String containerAddressExpression(
        String hostAddress, String? containerAddress) =>
    containerAddress == null
        ? jsonEncode(hostAddress)
        : '(Boolean.getBoolean("zero.service.containerNetwork") ? ${jsonEncode(containerAddress)} : ${jsonEncode(hostAddress)})';

Map<String, String> kafkaAddressExpressions(
        ServiceAssemblyPlan plan, ServiceContainerSettings settings) =>
    {
      for (final entry in plan.kafkaBrokers.entries)
        if (settings.resources[entry.value.id] case final local?)
          entry.key: containerAddressExpression(
              entry.value.bootstrap ?? local.hostAddress(),
              local.containerAddress(entry.value.id))
        else if (entry.value.bootstrap case final address?)
          entry.key: jsonEncode(address),
    };
