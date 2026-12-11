part of 'architecture_starter.dart';

/// 商业交付的可用性档位；与运行规模正交。
///
/// 档位只决定副本下限、故障域和恢复目标，不改变玩法需求。容量推算仍可能
/// 提高副本数，但不会降低用户选择的可用性下限。
enum AvailabilityTier {
  single(
    label: '单实例',
    description: '1 副本，无自动接管；只适合原型或允许停机的环境。',
    minReplicas: 1,
    zoneSpread: false,
    availabilityTarget: '99.0',
    rpoMinutes: 1440,
    rtoMinutes: 240,
  ),
  standard(
    label: '标准高可用',
    description: '2 副本，滚动更新；单实例故障时仍可继续服务。',
    minReplicas: 2,
    zoneSpread: false,
    availabilityTarget: '99.9',
    rpoMinutes: 60,
    rtoMinutes: 30,
  ),
  multiAz(
    label: '跨可用区',
    description: '3 副本跨可用区打散；单可用区故障时仍可服务。',
    minReplicas: 3,
    zoneSpread: true,
    availabilityTarget: '99.95',
    rpoMinutes: 15,
    rtoMinutes: 10,
  );

  const AvailabilityTier({
    required this.label,
    required this.description,
    required this.minReplicas,
    required this.zoneSpread,
    required this.availabilityTarget,
    required this.rpoMinutes,
    required this.rtoMinutes,
  });

  /// 用户可读名称。
  final String label;

  /// 档位说明。
  final String description;

  /// 每个无状态/可分区职责的副本下限。
  final int minReplicas;

  /// 是否要求跨可用区打散。
  final bool zoneSpread;

  /// 设计级可用性目标，不是生产 SLO 承诺。
  final String availabilityTarget;

  /// 设计级恢复点目标（分钟）。
  final int rpoMinutes;

  /// 设计级恢复时间目标（分钟）。
  final int rtoMinutes;
}

/// 运行环境的部署目标。
enum DeploymentTarget {
  localProcess(
    label: '本地进程',
    description: '单机进程，适合原型和本地联调。',
    catalogValue: '本地进程',
  ),
  compose(
    label: 'Compose',
    description: '单机或单区域容器编排，适合单区商业。',
    catalogValue: 'Compose',
  ),
  kubernetes(
    label: 'Kubernetes',
    description: '多实例、跨区和滚动发布，适合多区商业。',
    catalogValue: 'Kubernetes',
  );

  const DeploymentTarget({
    required this.label,
    required this.description,
    required this.catalogValue,
  });

  /// 用户可读名称。
  final String label;

  /// 目标说明。
  final String description;

  /// 对应 `DEPLOY.MODE` 的目录候选值。
  final String catalogValue;
}

/// 容量、可用性与部署目标的纯计算计划。
///
/// 所有数字都是设计起点：副本按“峰值 CCU ×（1 + 余量）/ 每实例容量”取整，
/// 再与可用性下限取较大值；单进程固定 1 副本。必须用压测和故障演练校准，
/// 不能当作生产承诺。
class _CapacityPlan {
  _CapacityPlan({
    required this.archetype,
    required this.scale,
    required this.regionCount,
    required this.monolith,
    required int? peakCcu,
    required int headroomPercent,
    required AvailabilityTier? availability,
    required DeploymentTarget? target,
  })  : peakCcu = (peakCcu ?? scale.defaultPeakCcu).clamp(1, 1000000).toInt(),
        headroomPercent = headroomPercent.clamp(0, 200).toInt(),
        availability = !scale.commercial
            ? AvailabilityTier.single
            : (monolith
                ? AvailabilityTier.single
                : (availability ?? scale.defaultAvailability)),
        target = scale.commercial
            ? (target ?? scale.defaultDeploymentTarget)
            : DeploymentTarget.localProcess;

  /// 游戏形态；决定业务实例的容量假设。
  final GameArchetype archetype;

  /// 运行规模；决定默认值和是否启用商业基线。
  final ArchitectureScale scale;

  /// 区域数；多区商业按区域分摊目标容量。
  final int regionCount;

  /// 是否所有职责合并进一个进程。
  final bool monolith;

  /// 用户输入的目标峰值 CCU。
  final int peakCcu;

  /// 容量余量百分比。
  final int headroomPercent;

  /// 可用性档位。
  final AvailabilityTier availability;

  /// 部署目标。
  final DeploymentTarget target;

  /// 是否商业基线。
  bool get commercial => scale.commercial;

  /// 含余量的设计容量。
  int get designCcu => (peakCcu * (100 + headroomPercent) / 100).ceil();

  /// 单区域需要承载的设计容量。
  int get regionalCcu => (designCcu / regionCount).ceil();

  /// 设计级峰值连接数；连接数不等于 CCU，预留给网关和心跳。
  int get peakConnections => (designCcu * 1.2).ceil();

  /// 部署对象覆盖的区域引用。
  List<String> get regionRefs => regionCount > 1
      ? const ['realm.primary', 'realm.secondary']
      : const [
          'realm.primary',
        ];

  /// 单实例可承载的在线玩家/连接数。
  ///
  /// 这些数字是保守的设计假设，不是任何实现的性能上限。
  int capacityPerReplica(ServerSlot slot) {
    if (slot.capacityPerReplica > 0) return slot.capacityPerReplica;
    if (monolith) {
      if (slot.position == ServerPosition.management ||
          slot.position == ServerPosition.observability ||
          slot.position == ServerPosition.worker) {
        return 1;
      }
      return _monolithCapacity;
    }
    return switch (slot.position) {
      ServerPosition.gateway => 8000,
      ServerPosition.login => 4000,
      ServerPosition.center => 50000,
      ServerPosition.business => switch (archetype) {
          GameArchetype.turnBasedRoom => 2000,
          GameArchetype.realtimeArena => 2000,
          GameArchetype.persistentWorld => 4000,
          GameArchetype.asyncService => 4000,
        },
      ServerPosition.support => 10000,
      ServerPosition.worker => 1,
      ServerPosition.management => 1,
      ServerPosition.observability => 1,
    };
  }

  /// 可用性档位给出的副本下限。
  ///
  /// 管理、后台任务和观测不按玩家容量扩容：管理面通常按运维并发和审计
  /// 需求单独评估；后台任务需要避免重复执行；观测按采集吞吐单独评估。
  int minimumReplicas(ServerSlot slot) {
    if (!commercial) return 1;
    return switch (slot.position) {
      ServerPosition.management => 1,
      ServerPosition.worker => 1,
      ServerPosition.observability =>
        availability == AvailabilityTier.multiAz ? 2 : 1,
      _ => availability.minReplicas,
    };
  }

  /// 最终副本数：用户覆盖 > 容量推算与可用性下限的较大值。
  int replicasFor(ServerSlot slot) {
    if (!commercial) return 1;
    // 单进程固定一个实例：没有共享状态或分区策略时，多副本会产生
    // 多个互相独立的世界，而不是高可用。需要多副本时拆分拓扑。
    if (monolith) return 1;
    if (slot.replicas > 0) return slot.replicas;
    final minimum = minimumReplicas(slot);
    if (slot.position == ServerPosition.management ||
        slot.position == ServerPosition.worker ||
        slot.position == ServerPosition.observability) {
      return minimum;
    }
    final byCapacity = (regionalCcu / capacityPerReplica(slot))
        .ceil()
        .clamp(1, 1000000)
        .toInt();
    return byCapacity > minimum ? byCapacity : minimum;
  }

  /// 副本数的决策依据，供总览和评审定位。
  String replicaBasis(ServerSlot slot) {
    if (!commercial) return 'prototype';
    if (monolith) return 'monolith-single';
    if (slot.replicas > 0) return 'user-override';
    final minimum = minimumReplicas(slot);
    if (slot.position == ServerPosition.management ||
        slot.position == ServerPosition.worker ||
        slot.position == ServerPosition.observability) {
      return 'availability';
    }
    final byCapacity = (regionalCcu / capacityPerReplica(slot))
        .ceil()
        .clamp(1, 1000000)
        .toInt();
    return byCapacity > minimum ? 'capacity' : 'availability';
  }

  /// 单副本资源预算。
  Map<String, num> budgetFor(ServerSlot slot) {
    if (!commercial) {
      return const {'cpu': 2, 'memoryMiB': 4096};
    }
    if (monolith && slot.key == 'game') {
      return const {'cpu': 16, 'memoryMiB': 32768};
    }
    final base = switch (slot.position) {
      ServerPosition.gateway => const {'cpu': 4, 'memoryMiB': 4096},
      ServerPosition.login => const {'cpu': 4, 'memoryMiB': 4096},
      ServerPosition.center => const {'cpu': 4, 'memoryMiB': 8192},
      ServerPosition.business => const {'cpu': 8, 'memoryMiB': 16384},
      ServerPosition.support => const {'cpu': 8, 'memoryMiB': 16384},
      ServerPosition.worker => const {'cpu': 4, 'memoryMiB': 4096},
      ServerPosition.management => const {'cpu': 2, 'memoryMiB': 4096},
      ServerPosition.observability => const {'cpu': 2, 'memoryMiB': 2048},
    };
    return {
      'cpu': slot.cpu > 0 ? slot.cpu : base['cpu']!,
      'memoryMiB': slot.memoryMiB > 0 ? slot.memoryMiB : base['memoryMiB']!,
    };
  }

  /// 环境资源上限：部署预算汇总加 30% 环境开销。
  ///
  /// 多区商业返回的是“每区域”上限，环境对象同时记录区域数。
  Map<String, num> environmentLimits(Iterable<ServerSlot> slots) {
    if (!commercial) {
      return const {'cpu': 16, 'memoryMiB': 32768, 'diskGiB': 512};
    }
    var cpu = 8.0;
    var memory = 16384.0;
    for (final slot in slots) {
      final replicas = replicasFor(slot);
      final budget = budgetFor(slot);
      cpu += replicas * (budget['cpu'] ?? 0);
      memory += replicas * (budget['memoryMiB'] ?? 0);
    }
    return {
      'cpu': (cpu * 1.3).ceil(),
      'memoryMiB': (memory * 1.3).ceil(),
      'diskGiB': 8192,
    };
  }

  /// 单进程模式的容量瓶颈：接入、登录和业务三者取最小。
  int get _monolithCapacity {
    final business = switch (archetype) {
      GameArchetype.turnBasedRoom => 2000,
      GameArchetype.realtimeArena => 2000,
      GameArchetype.persistentWorld => 4000,
      GameArchetype.asyncService => 4000,
    };
    final login = 4000;
    final gateway = 8000;
    return [business, login, gateway].reduce((a, b) => a < b ? a : b);
  }

  /// 接入层单实例连接预算。
  int get gatewayConnectionBudget => monolith ? _monolithCapacity : 8000;
}
