// DevConnect native crash handler.
//
// Installs `sigaction` handlers for SIGSEGV, SIGABRT, SIGBUS, SIGILL,
// SIGFPE, SIGSYS, SIGTRAP. The handler captures raw program counters via
// `_Unwind_Backtrace()` (<unwind.h> — available on every Android API
// level, unlike <execinfo.h>'s `backtrace()` which Bionic only exposes
// from API 33) and writes them, with a copy of /proc/self/maps, to the
// file path Kotlin prepared at install time. Only open/read/write/close
// and stack buffers are used, so it is async-signal-safe: no malloc, no
// stdio, no locks, no JNI.
//
// The process is about to die, so nothing in it can send the record: the
// next launch reads the file (CrashStore.kt), turns each PC into
// "<library> + offset" with the saved maps, and reports it as
// `client:crash` once a desktop is connected.
//
// After writing, the handler chains to the handler installed before it
// (debuggerd, Crashlytics, Sentry...), or restores the default
// disposition and re-raises when there was none, so the process still
// dies normally (tombstone + system crash dialog).

#include <jni.h>
#include <signal.h>
#include <unwind.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <cstdint>
#include <cstring>

#define DC_NATIVE_STACK_DEPTH 32
#define DC_NATIVE_SIGNAL_COUNT 7
#define DC_MAX_MAPS_BYTES (2 * 1024 * 1024)

static struct sigaction g_old_actions[DC_NATIVE_SIGNAL_COUNT];
static const int g_signals[DC_NATIVE_SIGNAL_COUNT] = {
    SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGSYS, SIGTRAP
};
static bool g_installed = false;

// The record's path, copied at install time: the handler can't touch the JVM.
static char g_path[1024];

// Re-entry guard. If a second signal fires while the handler is already
// running (e.g. SIGSEGV inside libunwind), drop the nested event and
// only chain it.
static volatile sig_atomic_t g_in_handler = 0;

struct DcUnwindState {
    uintptr_t *pcs;
    int count;
    int max;
};

static _Unwind_Reason_Code dc_unwind_callback(
        struct _Unwind_Context *ctx, void *data) {
    DcUnwindState *s = static_cast<DcUnwindState *>(data);
    if (s->count >= s->max) {
        return _URC_END_OF_STACK;
    }
    s->pcs[s->count++] = static_cast<uintptr_t>(_Unwind_GetIP(ctx));
    return _URC_NO_REASON;
}

static void dc_write_all(int fd, const char *buf, size_t len) {
    while (len > 0) {
        ssize_t written = write(fd, buf, len);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return;
        buf += written;
        len -= static_cast<size_t>(written);
    }
}

static void dc_write_str(int fd, const char *s) {
    dc_write_all(fd, s, strlen(s));
}

static void dc_write_hex(int fd, uintptr_t value) {
    char buf[2 + sizeof(uintptr_t) * 2];
    int i = sizeof(buf);
    do {
        buf[--i] = "0123456789abcdef"[value & 0xF];
        value >>= 4;
    } while (value != 0 && i > 2);
    buf[--i] = 'x';
    buf[--i] = '0';
    dc_write_all(fd, buf + i, sizeof(buf) - i);
}

static void dc_write_dec(int fd, long value) {
    char buf[24];
    int i = sizeof(buf);
    bool negative = value < 0;
    unsigned long v = negative ? -static_cast<unsigned long>(value) : static_cast<unsigned long>(value);
    do {
        buf[--i] = static_cast<char>('0' + v % 10);
        v /= 10;
    } while (v != 0);
    if (negative) buf[--i] = '-';
    dc_write_all(fd, buf + i, sizeof(buf) - i);
}

// `signal=`, `code=`, `addr=`, one `pc=` per frame, then `maps` and the
// process's memory map, so the next launch can place each PC.
static void dc_write_record(int sig, siginfo_t *info, const uintptr_t *pcs, int frames) {
    if (g_path[0] == '\0') return;
    int fd = open(g_path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    if (fd < 0) return;
    dc_write_str(fd, "signal=");
    dc_write_dec(fd, sig);
    dc_write_str(fd, "\n");
    if (info != nullptr) {
        dc_write_str(fd, "code=");
        dc_write_dec(fd, info->si_code);
        dc_write_str(fd, "\naddr=");
        dc_write_hex(fd, reinterpret_cast<uintptr_t>(info->si_addr));
        dc_write_str(fd, "\n");
    }
    for (int i = 0; i < frames; i++) {
        dc_write_str(fd, "pc=");
        dc_write_hex(fd, pcs[i]);
        dc_write_str(fd, "\n");
    }
    dc_write_str(fd, "maps\n");
    int maps = open("/proc/self/maps", O_RDONLY | O_CLOEXEC);
    if (maps >= 0) {
        char chunk[1024]; // small: the handler may be on the 16 KB alternate stack
        size_t total = 0;
        ssize_t n;
        while (total < DC_MAX_MAPS_BYTES && (n = read(maps, chunk, sizeof(chunk))) != 0) {
            if (n < 0) {
                if (errno == EINTR) continue;
                break;
            }
            dc_write_all(fd, chunk, static_cast<size_t>(n));
            total += static_cast<size_t>(n);
        }
        close(maps);
    }
    close(fd);
}

// Hands the signal to what was installed before us (debuggerd, Crashlytics, Sentry...).
static void dc_chain_old_action(int sig, siginfo_t *info, void *ucontext) {
    for (int i = 0; i < DC_NATIVE_SIGNAL_COUNT; i++) {
        if (g_signals[i] != sig) continue;
        const struct sigaction &old = g_old_actions[i];
        if (old.sa_handler == SIG_IGN || old.sa_handler == SIG_DFL) break;
        if (old.sa_flags & SA_SIGINFO) {
            old.sa_sigaction(sig, info, ucontext);
        } else {
            old.sa_handler(sig);
        }
        break;
    }

    // Restore default disposition for this signal and re-raise so the
    // process exits through the normal crash path (which the OS uses
    // to dump tombstone, surface to the user, etc). If we leave our
    // handler installed the process would loop forever.
    struct sigaction dfl;
    memset(&dfl, 0, sizeof(dfl));
    dfl.sa_handler = SIG_DFL;
    sigemptyset(&dfl.sa_mask);
    sigaction(sig, &dfl, nullptr);
    raise(sig);
}

static void dc_crash_handler(int sig, siginfo_t *info, void *ucontext) {
    if (g_in_handler) {
        dc_chain_old_action(sig, info, ucontext);
        return;
    }
    g_in_handler = 1;
    int saved_errno = errno;

    // `_Unwind_Backtrace` walks the DWARF/EHABI unwind tables without
    // allocating, so it is usable from signal context.
    uintptr_t pcs[DC_NATIVE_STACK_DEPTH];
    DcUnwindState state{pcs, 0, DC_NATIVE_STACK_DEPTH};
    _Unwind_Backtrace(dc_unwind_callback, &state);
    dc_write_record(sig, info, pcs, state.count);

    errno = saved_errno;
    dc_chain_old_action(sig, info, ucontext);
}

extern "C" JNIEXPORT void JNICALL
Java_com_devconnect_plugins_NativeCrashHandler_nativeInstall(
        JNIEnv *env, jclass /*clazz*/, jstring path) {
    const char *chars = env->GetStringUTFChars(path, nullptr);
    if (chars == nullptr) return;
    strncpy(g_path, chars, sizeof(g_path) - 1);
    g_path[sizeof(g_path) - 1] = '\0';
    env->ReleaseStringUTFChars(path, chars);
    if (g_installed) return;

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = dc_crash_handler;
    // SA_ONSTACK: a stack overflow still gets a stack to run on (bionic
    // gives every thread an alternate one). SA_NODEFER lets the handler
    // run for nested signals; the re-entry guard drops their records.
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
    sigemptyset(&sa.sa_mask);

    for (int i = 0; i < DC_NATIVE_SIGNAL_COUNT; i++) {
        sigaction(g_signals[i], &sa, &g_old_actions[i]);
    }
    g_installed = true;
}

extern "C" JNIEXPORT void JNICALL
Java_com_devconnect_plugins_NativeCrashHandler_nativeUninstall(
        JNIEnv * /*env*/, jclass /*clazz*/) {
    if (!g_installed) return;
    for (int i = 0; i < DC_NATIVE_SIGNAL_COUNT; i++) {
        sigaction(g_signals[i], &g_old_actions[i], nullptr);
    }
    g_installed = false;
}
