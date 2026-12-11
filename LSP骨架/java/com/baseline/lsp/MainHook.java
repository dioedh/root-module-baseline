package com.baseline.lsp;

import android.util.Log;

import java.lang.reflect.Method;

import io.github.libxposed.api.XposedInterface.Chain;
import io.github.libxposed.api.XposedInterface.Hooker;
import io.github.libxposed.api.XposedModule;
import io.github.libxposed.api.XposedModuleInterface.ModuleLoadedParam;
import io.github.libxposed.api.XposedModuleInterface.PackageLoadedParam;
import io.github.libxposed.api.XposedModuleInterface.PackageReadyParam;

/**
 * LSPosed 模块入口（Modern Xposed API 102）。
 *
 * 骨架约定：
 * <ul>
 *   <li>类名必须写进 {@code META-INF/xposed/java_init.list}，改包名时两处一起改。</li>
 *   <li>必须有 public 无参构造，否则框架反射实例化失败。</li>
 *   <li>构造期不要做初始化，框架会在 {@code onModuleLoaded} 之前完成注入。</li>
 *   <li>Modern API 不提供 XposedHelpers，钩子方法自己 find，写法见 {@link #hookMethod}。</li>
 * </ul>
 */
public class MainHook extends XposedModule {

    private static final String TAG = "LSPBaseline";

    /**
     * 框架把模块注入某个进程后调用，每个进程一次。这里只记录，不挂 hook。
     *
     * 这行日志是 tools/verify.ps1 判断"模块到底有没有被加载"的唯一依据，
     * 不要删。它落到设备的 /data/adb/lspd/log/modules_*.log，按包名可检索。
     * 带上框架真实 API 等级，便于和 module.prop 的 targetApiVersion 对账。
     */
    @Override
    public void onModuleLoaded(ModuleLoadedParam param) {
        log(Log.INFO, TAG, "loaded in " + param.getProcessName()
                + " api=" + getApiVersion()
                + " (systemServer=" + param.isSystemServer() + ")");
    }

    /** 作用域命中的包被加载时调用。要挂 hook 就在这里，骨架本身不挂任何目标。 */
    @Override
    public void onPackageLoaded(PackageLoadedParam param) {
        String pkg = param.getPackageName();
        log(Log.INFO, TAG, "package loaded: " + pkg);

        // 业务写法（照抄改包名即可）：
        // if (!"com.example.target".equals(pkg)) return;
        // hookMethod(param.getDefaultClassLoader(),
        //         "com.example.target.MainActivity", "onCreate", android.os.Bundle.class);
    }

    /**
     * 包已就绪、Application 已创建之后调用，需要晚于加载期的操作放这里。
     *
     * 保留这行日志是为了让 verify.ps1 能区分两种状态：
     *   只有 "package loaded"          -> 只是注入完成，hook 装配可能中途抛异常
     *   还有 "package ready"           -> 走完了整个加载链，Application 已创建
     * 没有晚绑定需求时可以不留，但删了就只能看到"加载过"，看不到"走完了"。
     */
    @Override
    public void onPackageReady(PackageReadyParam param) {
        log(Log.INFO, TAG, "package ready: " + param.getPackageName());
    }

    /**
     * 标准钩子写法。Modern API 没有 XposedHelpers，方法要自己 find。
     * 不做 swallow，异常一律记日志，避免静默失败。
     *
     * 注意用匿名类而不是 lambda：android.jar 不含 LambdaMetafactory，
     * javac -bootclasspath android.jar 时 lambda 直接编译不过。
     */
    protected void hookMethod(ClassLoader cl, String className, String methodName, Class<?>... paramTypes) {
        try {
            Class<?> clazz = Class.forName(className, false, cl);
            final Method method = clazz.getDeclaredMethod(methodName, paramTypes);
            method.setAccessible(true);
            hook(method).intercept(new Hooker() {
                @Override
                public Object intercept(Chain chain) throws Throwable {
                    log(Log.INFO, TAG, "-> " + className + "#" + methodName);
                    Object result = chain.proceed();
                    log(Log.INFO, TAG, "<- " + className + "#" + methodName + " = " + result);
                    return result;
                }
            });
        } catch (Throwable t) {
            log(Log.ERROR, TAG, "hook failed: " + className + "#" + methodName, t);
        }
    }
}
