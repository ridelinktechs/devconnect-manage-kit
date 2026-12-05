#ifndef DEVCONNECT_SIGNALS_H
#define DEVCONNECT_SIGNALS_H

/// Installs handlers for fatal signals (SIGABRT, SIGBUS, SIGFPE, SIGILL,
/// SIGSEGV, SIGSYS, SIGTRAP). Each writes a crash record to `path`, unless a
/// record is already there, then hands the signal on to the handler that was
/// installed before (or the default action). Only the first call installs.
void dc_signals_install(const char *path);

/// Writes the record a handler writes for `signal` to `path` (exposed for tests).
/// Async-signal-safe: open/write/close and a pre-warmed backtrace only.
void dc_signals_write_record(const char *path, int signal);

#endif
