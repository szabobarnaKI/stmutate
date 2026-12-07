// MutLaunch: process launcher of mutrun (stmutate package).
// Called from Stata with  javacall MutLaunch <method>, jars(stmutate.jar)
// (javacall exists in Stata 16+, so there is one Java route for Stata 16-19;
// no embedded java: blocks). Every entry point has the javacall signature
// public static int m(String[] args); input and results go through local
// macros (mr_*). Java 8 API only: the jar is compiled with javac --release 8.
//
// The class keeps the running processes in a static map between calls:
// javacall keeps loaded classes until -discard-, so start/poll/killall see
// the same map during one mutrun call.

import com.stata.sfi.Macro;
import com.stata.sfi.SFIToolkit;

import java.io.File;
import java.io.IOException;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

public class MutLaunch {

    static final String VERSION = "0.1.5";

    static final class Job {
        String id;
        Process p;
        long t0;
        long timeoutMs;
    }

    static final Map<String, Job> RUNNING = new LinkedHashMap<String, Job>();

    static String loc(String name) {
        String s = Macro.getLocal(name);
        return s == null ? "" : s;
    }

    // Stata paths use /; give Windows its own separator on the command line
    static String osPath(String p) {
        return File.separatorChar == '\\' ? p.replace('/', '\\') : p;
    }

    static void set(String name, String value) {
        Macro.setLocal(name, value);
    }

    // info: version of this class and of Java, logical processors
    //       -> mr_jversion, mr_java, mr_cpus
    public static int info(String[] args) {
        set("mr_jversion", VERSION);
        set("mr_java", System.getProperty("java.version"));
        set("mr_cpus", String.valueOf(Runtime.getRuntime().availableProcessors()));
        return 0;
    }

    // start one batch Stata.
    // in : mr_jid, mr_jobdir, mr_timeout (seconds), mr_exe, mr_flag (/e or -b),
    //      mr_wrap (absolute path of mutrun_wrap.do), mr_dev, mr_test, mr_failg,
    //      mr_mlib, mr_tier, mr_vbs (Windows hide: VBScript that starts Stata hidden)
    // out: mr_rc (0 = started), mr_msg
    public static int start(String[] args) {
        set("mr_rc", "677");
        set("mr_msg", "");
        try {
            String id = loc("mr_jid");
            Path jd = Paths.get(loc("mr_jobdir"));
            double tsec = Double.parseDouble(loc("mr_timeout").trim());
            List<String> cmd = new ArrayList<String>();
            String vbs = loc("mr_vbs").trim();
            if (!vbs.isEmpty()) {
                // Windows, option hide: a VBScript starts Stata with a hidden
                // window (WScript.Shell.Run, window style 0) and waits for it
                cmd.add("wscript.exe");
                cmd.add("//B");
                cmd.add("//Nologo");
                cmd.add(osPath(vbs));
            }
            else {
                cmd.add(osPath(loc("mr_exe")));
                String flag = loc("mr_flag").trim();
                // the flag may hold several switches, e.g. "/e /i"
                if (!flag.isEmpty()) for (String sw : flag.split("\\s+")) cmd.add(sw);
                cmd.add("do");
                cmd.add(osPath(loc("mr_wrap")));
            }

            ProcessBuilder pb = new ProcessBuilder(cmd);
            pb.directory(jd.toFile());
            Map<String, String> env = pb.environment();
            env.put("MUTRUN_ACTIVE", "1");
            env.put("MUTRUN_JOB", id);
            env.put("MUTRUN_JOBDIR", jd.toString());
            env.put("MUTRUN_DEV", loc("mr_dev"));
            env.put("MUTRUN_TEST", loc("mr_test"));
            env.put("MUTRUN_FAILG", loc("mr_failg"));
            env.put("MUTRUN_MLIB", loc("mr_mlib"));
            env.put("MUTRUN_TIER", loc("mr_tier"));
            pb.redirectErrorStream(true);
            pb.redirectOutput(jd.resolve("launcher_out.txt").toFile());

            Job j = new Job();
            j.id = id;
            j.t0 = System.currentTimeMillis();
            j.timeoutMs = (long) (tsec * 1000.0);
            j.p = pb.start();
            RUNNING.put(id, j);
            set("mr_rc", "0");
        }
        catch (Throwable t) {
            set("mr_msg", t.getClass().getSimpleName() + ": " + t.getMessage());
        }
        return 0;
    }

    // poll: collect finished jobs and stop jobs past their time limit.
    // out: mr_done = "id|status|seconds|exitcode;..." (status exit or timeout)
    //      mr_nrun = number of jobs still running
    public static int poll(String[] args) {
        StringBuilder done = new StringBuilder();
        long now = System.currentTimeMillis();
        Iterator<Map.Entry<String, Job>> it = RUNNING.entrySet().iterator();
        while (it.hasNext()) {
            Job j = it.next().getValue();
            String status = null;
            int exit = -1;
            if (!j.p.isAlive()) {
                status = "exit";
                exit = j.p.exitValue();
            }
            else if (j.timeoutMs > 0 && now - j.t0 > j.timeoutMs) {
                status = "timeout";
                kill(j.p);
            }
            if (status != null) {
                double sec = (System.currentTimeMillis() - j.t0) / 1000.0;
                if (done.length() > 0) done.append(';');
                done.append(j.id).append('|').append(status).append('|')
                    .append(String.format(java.util.Locale.ROOT, "%.1f", sec))
                    .append('|').append(exit);
                it.remove();
            }
        }
        set("mr_done", done.toString());
        set("mr_nrun", Integer.toString(RUNNING.size()));
        set("mr_now", Long.toString(System.currentTimeMillis()));
        set("mr_cpuload", String.format(java.util.Locale.ROOT, "%.4f", cpuLoad()));
        return 0;
    }

    // system-wide CPU load 0..1 (all processes), or -1 if the JVM does not
    // report it. com.sun.management.OperatingSystemMXBean.getSystemCpuLoad()
    // exists from Java 7 (deprecated, still present, in 14+); called through
    // the exported interface by reflection, so nothing breaks where it is
    // missing.
    static double cpuLoad() {
        try {
            Object os = java.lang.management.ManagementFactory.getOperatingSystemMXBean();
            Class<?> c = Class.forName("com.sun.management.OperatingSystemMXBean");
            if (!c.isInstance(os)) return -1;
            Object v = c.getMethod("getSystemCpuLoad").invoke(os);
            double d = ((Number) v).doubleValue();
            return (d >= 0 && d <= 1) ? d : -1;
        } catch (Throwable t) {
            return -1;
        }
    }

    // killall: stop every job still running (after an error or Break)
    // out: mr_killed
    public static int killall(String[] args) {
        int n = 0;
        for (Job j : RUNNING.values()) {
            if (j.p.isAlive()) {
                kill(j.p);
                n++;
            }
        }
        RUNNING.clear();
        set("mr_killed", Integer.toString(n));
        return 0;
    }

    // Stop a batch Stata and anything it started. Java 9+ (Stata 17+ ship
    // Java 11 or later) has Process.toHandle().descendants(); it is called
    // through reflection so the class still loads on a Java 8 runtime.
    static void kill(Process p) {
        try {
            // methods looked up on the public interface, not on the
            // (inaccessible) implementation class
            Class<?> ph = Class.forName("java.lang.ProcessHandle");
            Object h = Process.class.getMethod("toHandle").invoke(p);
            java.util.stream.Stream<?> st =
                (java.util.stream.Stream<?>) ph.getMethod("descendants").invoke(h);
            java.lang.reflect.Method kill = ph.getMethod("destroyForcibly");
            for (Object k : st.toArray()) kill.invoke(k);
        }
        catch (Throwable t) {
            // Java 8: no process handles; the batch Stata itself is stopped below
        }
        try {
            p.destroyForcibly();
            p.waitFor(10, TimeUnit.SECONDS);
        }
        catch (Throwable t) {
            // nothing more to do
        }
    }

    // rmtree: delete the folder mr_path with everything in it.
    // Guard: the folder's own name must start with "mutrun_" (only mutrun's
    // temporary folders can be deleted).  out: mr_rc (0 = deleted or absent)
    public static int rmtree(String[] args) {
        set("mr_rc", "0");
        try {
            Path p = Paths.get(loc("mr_path")).toAbsolutePath().normalize();
            if (p.getFileName() == null || !p.getFileName().toString().startsWith("mutrun_")) {
                SFIToolkit.errorln("mutrun: refusing to delete " + p);
                set("mr_rc", "198");
                return 0;
            }
            if (!Files.exists(p)) return 0;
            // Windows releases the files of a stopped process with a delay:
            // retry for up to 15 seconds
            IOException last = null;
            for (int k = 0; k < 30; k++) {
                try {
                    deleteTree(p);
                    return 0;
                }
                catch (IOException e) {
                    last = e;
                    try { Thread.sleep(500); } catch (InterruptedException ie) { break; }
                }
            }
            throw last;
        }
        catch (Throwable t) {
            SFIToolkit.errorln("mutrun: could not delete the temporary folder: " + t);
            set("mr_rc", "693");
        }
        return 0;
    }

    static void deleteTree(Path p) throws IOException {
            if (!Files.exists(p)) return;
            Files.walkFileTree(p, new SimpleFileVisitor<Path>() {
                @Override
                public FileVisitResult visitFile(Path f, BasicFileAttributes a) throws IOException {
                    Files.delete(f);
                    return FileVisitResult.CONTINUE;
                }
                @Override
                public FileVisitResult postVisitDirectory(Path d, IOException e) throws IOException {
                    if (e != null) throw e;
                    Files.delete(d);
                    return FileVisitResult.CONTINUE;
                }
            });
    }

    // mkdirs: create mr_path and its parents.  out: mr_rc
    public static int mkdirs(String[] args) {
        File f = new File(loc("mr_path"));
        set("mr_rc", (f.isDirectory() || f.mkdirs()) ? "0" : "693");
        return 0;
    }
}
