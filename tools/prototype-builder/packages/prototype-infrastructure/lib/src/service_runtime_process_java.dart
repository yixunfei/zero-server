import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';

/// 进程选择只消费已审查的服务归属，不接受动态扩展服务或任意资源名。
String serviceProcessesJava(ServiceAssemblyPlan plan) {
  final entries = plan.processes.values.map((process) {
    final ids = plan.services
        .where((service) => plan.processFor(service.id) == process.id)
        .map((service) => jsonEncode(service.id))
        .join(', ');
    return 'Map.entry(${jsonEncode(process.id)}, List.of($ids))';
  }).join(',\n        ');
  return '''package group.zn.zero.prototype;

import java.util.List;
import java.util.Map;

/** 生成时确认的进程归属；只读清单不取得身份、网络或状态资源。 @author zn */
public final class ServiceProcesses {
    public static final Map<String, List<String>> ASSIGNMENTS = Map.ofEntries($entries);
    private ServiceProcesses() { }
    /** 一次实际根启动的身份；同一物理进程各服务共享代际，重启重新生成。 */
    record Startup(String processId, String incarnationId) { }
    /** 纯内存预检，不取得资源；只为选定远端职责创建身份，不允许服务跨多个进程。 */
    static Map<String, Startup> startup(final List<ServiceSpec> selected) {
        var byProcess = new java.util.LinkedHashMap<String, Startup>();
        var result = new java.util.LinkedHashMap<String, Startup>();
        for (var spec : selected) if (spec.remote()) {
            var matches = ASSIGNMENTS.entrySet().stream().filter(entry -> entry.getValue().contains(spec.id()))
                    .map(Map.Entry::getKey).toList();
            if (matches.size() != 1) throw new IllegalArgumentException("service requires one physical process");
            var identity = byProcess.computeIfAbsent(matches.getFirst(), id ->
                    new Startup(id, java.util.UUID.randomUUID().toString().replace("-", "")));
            result.put(spec.id(), identity);
        }
        if (byProcess.size() > 1) throw new IllegalArgumentException("one application cannot merge physical processes");
        return Map.copyOf(result);
    }
    /** 返回指定进程的不可变服务列表；未知或空标识明确拒绝，不回退到全部服务。 */
    public static List<ServiceSpec> services(final String processId) {
        var ids = ASSIGNMENTS.get(java.util.Objects.requireNonNull(processId, "processId"));
        if (ids == null) throw new IllegalArgumentException("unknown process; inspect ServiceProcesses.ASSIGNMENTS");
        return ServiceApplication.SERVICES.stream().filter(spec -> ids.contains(spec.id())).toList();
    }
    /** 本地模块独立运行，不随选定的远端进程取得资源。 */
    public static List<ServiceSpec> localServices() {
        return ServiceApplication.SERVICES.stream().filter(spec -> !spec.remote()).toList();
    }
    /** 保持既有单进程构造；多个进程必须明确选择，不能默默合并。 */
    static List<ServiceSpec> defaults() {
        if (ASSIGNMENTS.size() > 1) throw new IllegalArgumentException("multiple processes require explicit process selection");
        return ServiceApplication.SERVICES;
    }
}
''';
}

/// 组合根仍唯一；这些工厂先选定固定职责，再调用共同的预检和生命周期实现。
const serviceProcessFactoriesJava = r'''
    /** 只启动指定进程；默认参考业务不代表用户业务已完成。 */
    public static ServiceApplication forProcess(final String processId, final ServiceSettings settings) throws java.io.IOException {
        return forProcess(processId, settings, ignored -> DefaultServiceBusiness::new);
    }
    /** 只调用指定进程的业务工厂；未选进程不读取身份文件或取得任何资源。 */
    public static ServiceApplication forProcess(final String processId, final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        return forProcess(processId, settings, factories, ignored -> new ServiceRules() { });
    }
    /** 选定进程的业务与规则注入；规则借用和关闭责任与单进程构造一致。 */
    public static ServiceApplication forProcess(final String processId, final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> ruleFactories) throws java.io.IOException {
        return new ServiceApplication(settings, factories, ruleFactories, ServiceProcesses.services(processId));
    }
    /** 仅启动已选本地模块，使用可替换参考业务；不取得远端身份和监听。 */
    public static ServiceApplication forLocal(final ServiceSettings settings) throws java.io.IOException {
        return forLocal(settings, ignored -> DefaultServiceBusiness::new);
    }
    /** 本地业务工厂；调用线程与资源借用责任保持不变。 */
    public static ServiceApplication forLocal(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        return forLocal(settings, factories, ignored -> new ServiceRules() { });
    }
    /** 仅创建本地模块；没有本地职责时拒绝，不启动远端进程。 */
    public static ServiceApplication forLocal(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> ruleFactories) throws java.io.IOException {
        var selected = ServiceProcesses.localServices();
        if (selected.isEmpty()) throw new IllegalArgumentException("no local services selected");
        return new ServiceApplication(settings, factories, ruleFactories, selected);
    }
    /** 本实例实际负责的不可变服务清单；静态SERVICES仍为完整设计，不能当成活动实例。 */
    public List<ServiceSpec> activeServices() { return activeServices; }
''';
