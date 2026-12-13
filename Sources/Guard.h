// SPDX-License-Identifier: MIT
#pragma once
#import <AppKit/AppKit.h>
#import <libproc.h>
#import <sys/proc_info.h>
#import <unistd.h>

// Restrict IP sockets for the launched process. Do not block local Unix IPC.
static const char *offlinePolicy =
    "(version 1)\n"
    "(allow default)\n"
    "(deny network* (remote ip \"*:*\") (local ip \"*:*\"))\n";

static NSString *const acroID = @"com.adobe.Acrobat.Pro";
static NSString *const appPath = @"/Applications/Adobe Acrobat DC/Adobe Acrobat.app";
static NSString *const exePath = @"/Applications/Adobe Acrobat DC/Adobe Acrobat.app/Contents/MacOS/AdobeAcrobat";

static inline BOOL infoFor(pid_t pid, struct proc_bsdinfo *info) {
    return pid > 1 &&
        proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, info, sizeof(*info)) == sizeof(*info) &&
        info->pbi_pid == (uint32_t)pid && info->pbi_uid == getuid();
}

static inline BOOL isAcro(pid_t pid) {
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    return proc_pidpath(pid, path, sizeof(path)) > 0 &&
        strcmp(path, exePath.fileSystemRepresentation) == 0;
}

// File events must go only to the original child, even after a PID is reused.
static inline BOOL verifiedTarget(pid_t pid, uint64_t sec, uint64_t usec) {
    struct proc_bsdinfo info = {0};
    return infoFor(pid, &info) && info.pbi_ppid == (uint32_t)getpid() &&
        info.pbi_start_tvsec == sec && info.pbi_start_tvusec == usec && isAcro(pid);
}
