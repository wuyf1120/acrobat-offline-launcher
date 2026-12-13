// SPDX-License-Identifier: MIT
// Keep real TCP listeners open during both tests. A refused connection is not
// proof that the sandbox denied anything. No DNS queries or payloads are sent.
#import <Cocoa/Cocoa.h>
#include <crt_externs.h>
#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
#include "../Sources/Guard.h"

static const char *hosts[] = { "127.0.0.1", "::1" };

static struct addrinfo *endpoint(int index, const char *port) {
    struct addrinfo hints = { .ai_flags = AI_NUMERICHOST | AI_NUMERICSERV,
                              .ai_socktype = SOCK_STREAM }, *addr;
    int rc = getaddrinfo(hosts[index], port, &hints, &addr);
    if (rc) errx(1, "%s: %s", hosts[index], gai_strerror(rc));
    return addr;
}

static void probe(struct addrinfo *addr, int index, bool restricted) {
    int fd = socket(addr->ai_family, SOCK_STREAM, 0);
    if (fd < 0) err(1, "socket");
    alarm(5);
    int rc = connect(fd, addr->ai_addr, addr->ai_addrlen);
    int reason = errno;
    alarm(0);
    close(fd);
    if (rc && (!restricted || (reason != EPERM && reason != EACCES)))
        errx(1, "%s: connect: %s", hosts[index], strerror(reason));
    if (restricted && !rc) errx(1, "%s: sandbox allowed connect", hosts[index]);
    printf("PASS  TCP %s %s\n", hosts[index], restricted ? "blocked" : "reachable");
}

int main(int argc, char **argv) {
    if (argc == 3) {
        for (int i = 0; i < 2; i++) {
            struct addrinfo *addr = endpoint(i, argv[i + 1]);
            probe(addr, i, true);
            freeaddrinfo(addr);
        }
        return 0;
    }
    if (argc != 1) return 1;
    char ports[2][NI_MAXSERV];
    for (int i = 0; i < 2; i++) {
        struct addrinfo *addr = endpoint(i, "0");
        int fd = socket(addr->ai_family, SOCK_STREAM, 0);
        if (fd < 0 || fcntl(fd, F_SETFD, FD_CLOEXEC) < 0 ||
            bind(fd, addr->ai_addr, addr->ai_addrlen) || listen(fd, 2) ||
            getsockname(fd, addr->ai_addr, &addr->ai_addrlen))
            err(1, "%s: loopback listener", hosts[i]);
        int rc = getnameinfo(addr->ai_addr, addr->ai_addrlen, NULL, 0,
                             ports[i], sizeof ports[i], NI_NUMERICSERV);
        if (rc) errx(1, "%s", gai_strerror(rc));
        probe(addr, i, false);
        freeaddrinfo(addr);
    }
    fflush(stdout);
    char *args[] = { "/usr/bin/sandbox-exec", "-p", (char *)offlinePolicy,
                     argv[0], ports[0], ports[1], NULL };
    pid_t pid;
    int status, rc = posix_spawn(&pid, args[0], NULL, NULL, args, *_NSGetEnviron());
    if (rc) errx(1, "sandbox-exec: %s", strerror(rc));
    while (waitpid(pid, &status, 0) < 0) if (errno != EINTR) err(1, "waitpid");
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : 1;
}
