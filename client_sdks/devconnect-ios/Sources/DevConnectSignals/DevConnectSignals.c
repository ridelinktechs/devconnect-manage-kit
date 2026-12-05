#include "DevConnectSignals.h"

#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const int kSignals[] = {SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV, SIGSYS, SIGTRAP};
#define kSignalCount (sizeof(kSignals) / sizeof(kSignals[0]))

static char gPath[1024];
static struct sigaction gPrevious[kSignalCount];
static int gInstalled;

static void put(int fd, const char *text) {
    write(fd, text, strlen(text));
}

static void put_number(int fd, uintptr_t value, unsigned base) {
    char buffer[32];
    size_t i = sizeof(buffer);
    do {
        buffer[--i] = "0123456789abcdef"[value % base];
        value /= base;
    } while (value != 0 && i > 0);
    write(fd, buffer + i, sizeof(buffer) - i);
}

void dc_signals_write_record(const char *path, int signal) {
    // O_EXCL: an uncaught-exception record written just before abort() wins.
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) return;
    put(fd, "kind=signal\nsignal=");
    put_number(fd, (uintptr_t)signal, 10);
    put(fd, "\ntime=");
    put_number(fd, (uintptr_t)time(NULL), 10);
    put(fd, "\n");
    void *frames[64];
    int count = backtrace(frames, 64);
    for (int i = 0; i < count; i++) {
        put(fd, "0x");
        put_number(fd, (uintptr_t)frames[i], 16);
        put(fd, "\n");
    }
    close(fd);
}

static void handle(int signal, siginfo_t *info, void *context) {
    (void)info;
    (void)context;
    dc_signals_write_record(gPath, signal);
    for (size_t i = 0; i < kSignalCount; i++) {
        if (kSignals[i] == signal) {
            sigaction(signal, &gPrevious[i], NULL);
            break;
        }
    }
    // Pending until this handler returns, then the previous handler (or the
    // default action) gets it.
    raise(signal);
}

void dc_signals_install(const char *path) {
    if (gInstalled) return;
    gInstalled = 1;
    strlcpy(gPath, path, sizeof(gPath));
    // backtrace() may set itself up on first use; do that now, not in a handler.
    void *warm[1];
    backtrace(warm, 1);
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = handle;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    for (size_t i = 0; i < kSignalCount; i++) {
        sigaction(kSignals[i], &action, &gPrevious[i]);
    }
}
