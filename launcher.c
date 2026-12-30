#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>
#include <mach-o/dyld.h>

int main(int argc, char *argv[]) {
    // Escalate to root if setuid bit is set (jailbroken); harmless no-op if sideloaded
    if (geteuid() == 0) {
        setuid(0);
        setgid(0);
    }

    char path[PATH_MAX];
    uint32_t size = sizeof(path) - 8;
    if (_NSGetExecutablePath(path, &size) == 0) {
        strcat(path, "Bin");
        execv(path, argv);
    }

    // Fallbacks for rootful / rootless
    execv("/Applications/DevCheck.app/DevCheckBin", argv);
    execv("/var/jb/Applications/DevCheck.app/DevCheckBin", argv);
    perror("execv");
    return 1;
}
