part of 'service_assembly_plan.dart';

/// 一条运行绑定对应的设计对象、参与职责及可追溯配置。计划本身没有执行证据。
final class ServiceDelivery {
  final String target;
  final ProviderBinding binding;
  final List<String> services;
  final Map<String, EffectiveServiceParameter> configuration;

  ServiceDelivery._(this.target, this.binding, Iterable<String> participants,
      [this.configuration = const {}])
      : services = List.unmodifiable(participants);
}

List<ServiceDelivery> _deliveries(ServiceAssemblyPlan plan) {
  ServiceDelivery role(String id, ProviderBinding binding) => ServiceDelivery._(
      id, binding, [id], plan.configurations[id]?.values ?? const {});
  ServiceDelivery module(ModuleInstanceSpec spec, ProviderBinding binding,
          [Map<String, EffectiveServiceParameter> config = const {}]) =>
      ServiceDelivery._(spec.id, binding, [spec.ownerRef], config);
  ServiceDelivery link(ServiceCallLink call, ProviderBinding binding) =>
      ServiceDelivery._(call.id, binding, [call.source, call.target]);

  return List.unmodifiable([
    for (final service in plan.services.where((s) => s.features.isEmpty))
      role(
          service.id,
          ServiceAssemblyPlan.bindingFor(service.id,
              remote: service.remote,
              localCalls: plan.localCallServices.contains(service.id))),
    for (final service in plan.services)
      for (final feature in service.features)
        role(
            service.id,
            ServiceAssemblyPlan.bindingFor(service.id,
                remote: service.remote, feature: feature)),
    for (final call
        in plan.calls.where((c) => c.transport == ServiceCallTransport.kafka))
      link(call, ServiceAssemblyPlan.callBindingFor(call.id)),
    for (final message in plan.messages.where((route) => route.broker != null))
      ServiceDelivery._(
          message.id,
          ServiceAssemblyPlan.kafkaMessageBindingFor(message.id),
          [message.source.id, message.target.id]),
    for (final call in plan.directCalls)
      link(
          call,
          ServiceAssemblyPlan.callBindingFor(call.id,
              transport: call.transport)),
    for (final id in plan.tracedServices)
      role(id, ServiceAssemblyPlan.traceBindingFor(id)),
    for (final id in plan.otlpServices)
      role(id, ServiceAssemblyPlan.otlpBindingFor(id)),
    for (final id in plan.localCacheServices)
      role(id, ServiceAssemblyPlan.localCacheBindingFor(id)),
    for (final item in plan.localCacheModules)
      module(item.spec, ServiceAssemblyPlan.localCacheBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.localActorModules)
      module(item.spec, ServiceAssemblyPlan.localActorBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.localPeriodicTaskModules)
      module(
          item.spec,
          item.quartz
              ? ServiceAssemblyPlan.quartzTaskBindingFor(item.spec.id)
              : ServiceAssemblyPlan.localPeriodicTaskBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.startupConfigModules)
      module(
          item.spec,
          ServiceAssemblyPlan.startupConfigBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.csvConfigModules)
      module(
          item.spec,
          item.reload
              ? ServiceAssemblyPlan.csvReloadBindingFor(item.spec.id)
              : ServiceAssemblyPlan.csvConfigBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.localLogModules)
      module(item.spec, ServiceAssemblyPlan.localLogBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.logCollectors) ...[
      module(item.module,
          ServiceAssemblyPlan.logCollectorBindingFor(item.module.id)),
      if (item.archive != null)
        module(item.module,
            ServiceAssemblyPlan.logArchiveBindingFor(item.module.id)),
    ],
    for (final query in plan.logQueries)
      ServiceDelivery._(query.id,
          ServiceAssemblyPlan.logQueryBindingFor(query.id), [query.service]),
    for (final item in plan.clickHouseViews)
      module(item.spec,
          ServiceAssemblyPlan.clickHouseViewBindingFor(item.spec.id)),
    for (final item in plan.localMetricsModules)
      module(
          item.spec,
          ServiceAssemblyPlan.localMetricsBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.redisCacheModules)
      module(item.spec, ServiceAssemblyPlan.redisCacheBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.postgresqlRepositoryModules)
      module(
          item.spec,
          ServiceAssemblyPlan.postgresqlRepositoryBindingFor(item.spec.id),
          item.configuration),
    for (final item in plan.mongoRepositoryModules)
      module(
          item.spec,
          ServiceAssemblyPlan.mongoRepositoryBindingFor(item.spec.id),
          item.configuration),
    for (final id in plan.discoveryServices)
      role(id, ServiceAssemblyPlan.discoveryBindingFor(id)),
    for (final call
        in plan.directCalls.where((call) => call.nacosDirectoryRef != null))
      link(call, ServiceAssemblyPlan.nacosDirectBindingFor(call.id)),
    for (final directory in plan.leaseDirectories)
      ServiceDelivery._(
          directory.id,
          ServiceAssemblyPlan.leaseDirectoryBindingFor(directory.id),
          [directory.call.source, directory.call.target]),
    for (final domain in plan.stateDomains)
      ServiceDelivery._(domain.id,
          ServiceAssemblyPlan.stateBindingFor(domain.id), [domain.owner]),
  ]);
}
