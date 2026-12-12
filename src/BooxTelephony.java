import java.lang.reflect.Method;

/**
 * Turns on Boox's calling / SMS feature switches through their binder interfaces,
 * looked up by method name, so no firmware-specific transaction codes are needed.
 *
 * Run as root:  CLASSPATH=booxtel.dex app_process /system/bin BooxTelephony [calling] [sms]
 * Exit code 0 when every requested switch was turned on.
 */
public class BooxTelephony {
    static Object service(String name, String stub) throws Exception {
        Object binder = Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, name);
        if (binder == null) throw new IllegalStateException("service '" + name + "' not running");
        return Class.forName(stub).getMethod("asInterface", Class.forName("android.os.IBinder"))
                .invoke(null, binder);
    }

    static boolean enable(String svc, String stub, String method) {
        try {
            Object iface = service(svc, stub);
            for (Method m : iface.getClass().getMethods()) {
                Class<?>[] p = m.getParameterTypes();
                if (m.getName().equals(method) && p.length == 1 && p[0] == boolean.class) {
                    m.invoke(iface, true);
                    System.out.println(method + ": ok");
                    return true;
                }
            }
            System.out.println(method + ": not found on '" + svc + "' (this firmware does not expose it)");
        } catch (Throwable t) {
            Throwable c = t.getCause() != null ? t.getCause() : t;
            System.out.println(method + ": failed: " + c);
        }
        return false;
    }

    public static void main(String[] args) {
        boolean ok = true;
        for (String a : args) {
            if (a.equals("calling")) {
                ok &= enable("telecom", "com.android.internal.telecom.ITelecomService$Stub",
                        "enableTelephonyCallingFeature");
            } else if (a.equals("sms")) {
                ok &= enable("isms", "com.android.internal.telephony.ISms$Stub",
                        "enableTelephonySmsFeature");
            } else {
                System.out.println("unknown argument: " + a);
                ok = false;
            }
        }
        System.exit(ok ? 0 : 1);
    }
}
