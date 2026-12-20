package group.zn.zero.runtime.assembly;

import group.zn.zero.runtime.api.BindingKey;
import group.zn.zero.runtime.api.ComponentId;
import group.zn.zero.runtime.api.ComponentKey;
import group.zn.zero.runtime.api.ComponentSetKey;
import group.zn.zero.runtime.api.GameRuntime;
import group.zn.zero.runtime.config.ConfigSource;
import group.zn.zero.runtime.config.RuntimeConfigDiagnostics;
import group.zn.zero.runtime.diagnostics.RuntimeAssemblyPlan;
import group.zn.zero.runtime.spi.ComponentKind;
import group.zn.zero.runtime.spi.RuntimeComponentProvider;
import group.zn.zero.runtime.spi.RuntimeProviders;
import java.time.Duration;
import java.util.ArrayList;
import java.util.function.Consumer;
import java.util.List;
import java.util.Objects;

/**
 * 显式装配运行时。组合器由单个装配线程使用，安装和诊断都不会扫描类路径或执行组件工厂。
 * 调用 {@link #build()} 后，即使构建失败，也需要新建组合器。
 *
 * <p>例如，集成测试想固定时间时，在组合根替换同一个能力键，使用时钟的组件无需改动。</p>
 * <pre>{@code
 * var clock = ComponentKey.single("app.clock", java.time.Clock.class);
 * var defaults = RuntimeModule.value(ComponentId.of("defaults.clock"), clock, java.time.Clock.systemUTC());
 * var fixed = java.time.Clock.fixed(java.time.Instant.EPOCH, java.time.ZoneOffset.UTC);
 * var composition = RuntimeComposition.builder(RuntimeProfile.local())
 *         .install(defaults)
 *         .replace(clock, fixed);
 * try (var runtime = composition.build()) {
 *     runtime.start();
 *     assert runtime.require(clock).instant().equals(java.time.Instant.EPOCH);
 * }
 * }</pre>
 *
 * <p>直接传入的值由调用方负责关闭。值实现了 {@link group.zn.zero.core.lifecycle.Lifecycle} 时，
 * 运行时仍会调用其启动和停止方法。需要框架创建并关闭资源时，使用 {@link RuntimeModule#component}
 * 声明延迟工厂。</p>
 */
public final class RuntimeComposition {
    private final List<RuntimeModule> modules = new ArrayList<>();
    private final List<RuntimeComponentProvider> providers = new ArrayList<>();
    private final List<Consumer<RuntimeAssembler.Builder>> selections = new ArrayList<>();
    private final List<ConfigSource> configSources = new ArrayList<>();
    private RuntimeProfile profile;
    private RuntimePreset preset;
    private Duration assemblyTimeout = Duration.ofSeconds(30);
    private Duration startupTimeout = Duration.ofSeconds(30);
    /** 停止及关闭累计预算。 */
    private Duration shutdownTimeout = Duration.ofSeconds(30);
    private boolean consumed;

    private RuntimeComposition(final RuntimeProfile profile) {
        this.profile = Objects.requireNonNull(profile, "profile");
    }

    public static RuntimeComposition builder(final RuntimeProfile profile) {
        return new RuntimeComposition(profile);
    }

    public RuntimeComposition install(final RuntimeModule module) {
        mutable();
        modules.add(Objects.requireNonNull(module, "module"));
        return this;
    }

    public RuntimeComposition register(final RuntimeComponentProvider provider) {
        mutable();
        providers.add(Objects.requireNonNull(provider, "provider"));
        return this;
    }

    public RuntimeComposition preset(final RuntimePreset value, final RuntimeProfile policy) {
        mutable();
        preset = Objects.requireNonNull(value, "preset");
        profile = Objects.requireNonNull(policy, "profile");
        return this;
    }

    public RuntimeComposition require(final BindingKey<?> key) {
        mutable();
        Objects.requireNonNull(key, "key");
        selections.add(builder -> builder.require(key));
        return this;
    }

    public <T> RuntimeComposition override(final ComponentKey<T> key, final ComponentId providerId) {
        mutable();
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(providerId, "providerId");
        selections.add(builder -> builder.overrideSelection(key, providerId, "composition"));
        return this;
    }

    public <T> RuntimeComposition replace(final ComponentKey<T> key, final T value) {
        return replace(ComponentId.of("application." + key.id()), key, value);
    }

    public <T> RuntimeComposition replace(final ComponentId id, final ComponentKey<T> key, final T value) {
        register(RuntimeProviders.value(id, key, value, ComponentKind.BUSINESS));
        return override(key, id);
    }

    public <T> RuntimeComposition contribute(final ComponentSetKey<T> key, final ComponentId providerId) {
        mutable();
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(providerId, "providerId");
        selections.add(builder -> builder.contribute(key, providerId, "composition").require(key));
        return this;
    }

    /** Explicit sources take precedence over module defaults. */
    public RuntimeComposition configSource(final ConfigSource source) {
        mutable();
        configSources.add(Objects.requireNonNull(source, "source"));
        return this;
    }

    public RuntimeComposition assemblyTimeout(final Duration timeout) {
        mutable();
        assemblyTimeout = positive(timeout);
        return this;
    }

    public RuntimeComposition startupTimeout(final Duration timeout) {
        mutable();
        startupTimeout = positive(timeout);
        return this;
    }

    /** 设置 stop/close 累计预算；仅装配阶段调用，非线程安全。 */
    public RuntimeComposition shutdownTimeout(final Duration timeout) {
        mutable(); shutdownTimeout = positive(timeout); return this;
    }

    public RuntimeAssemblyPlan diagnose() {
        mutable();
        return assembler().diagnose();
    }

    /**
     * 解析安全配置诊断；只读规划，不创建 provider 或资源，不消耗组合器。
     * @return 不可变、有序、可为空且线程安全的快照；组合器自身非线程安全。
     * @throws IllegalStateException 组合器已经被 build 消耗时抛出。
     * @throws group.zn.zero.runtime.diagnostics.RuntimeAssemblyException 组件规划或配置校验失败时抛出。
     */
    public RuntimeConfigDiagnostics diagnoseConfiguration() {
        mutable();
        return assembler().diagnoseConfiguration();
    }

    public GameRuntime build() {
        mutable();
        consumed = true;
        return assembler().build();
    }

    private RuntimeAssembler.Builder assembler() {
        ComponentCatalog.Builder catalog = ComponentCatalog.builder();
        modules.forEach(module -> module.providers().forEach(provider -> catalog.register(module.id(), provider)));
        providers.forEach(provider -> catalog.register("application", provider));
        RuntimeAssembler.Builder result = RuntimeAssembler.builder(catalog.build(), profile)
                .assemblyTimeout(assemblyTimeout).startupTimeout(startupTimeout).shutdownTimeout(shutdownTimeout);
        if (preset != null) {
            result.preset(preset);
        }
        for (RuntimeModule module : modules) {
            result.selection(module.preset().selection());
            module.preset().requirements().forEach(result::require);
        }
        selections.forEach(selection -> selection.accept(result));
        configSources.forEach(result::configSource);
        modules.forEach(module -> module.configSources().forEach(result::configSource));
        return result;
    }

    private Duration positive(final Duration duration) {
        Duration checked = Objects.requireNonNull(duration, "duration");
        if (checked.isZero() || checked.isNegative()) {
            throw new IllegalArgumentException("runtime timeout must be positive");
        }
        return checked;
    }

    private void mutable() {
        if (consumed) {
            throw new IllegalStateException("runtime composition has already been consumed");
        }
    }
}
