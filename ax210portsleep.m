// ax210portsleep: stops the Bluetooth side of an Intel AX210 from waking the Mac.
// Before sleep: turns Bluetooth off, then the ports of its USB hub.
// After wake:   turns the ports on, then Bluetooth, if it was on before.
// The order matters: cutting the port while Bluetooth is in use can hang the
// card until it loses power. If Bluetooth can't be turned off, nothing is cut.
//
// Based on BTPortSleep, by jzrodriguez98
// (https://github.com/laguillo/IntelBTUnified/issues/5).
//
// Usage: ax210portsleep <uhubctl> <hub> <vid:pid> [ports]
//        ax210portsleep --check <uhubctl> <hub> <vid:pid>   changes nothing
//        ax210portsleep --bt status|off|on                  Bluetooth only
// Runs as your user, not as root. Needs the Bluetooth permission.
// On SIGUSR1 the service tests turning Bluetooth off and on, without touching
// the ports, and logs the result.
#import <CoreBluetooth/CoreBluetooth.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOMessage.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

// Private IOBluetooth functions, the same ones blueutil uses.
extern int IOBluetoothPreferenceGetControllerPowerState(void);
extern void IOBluetoothPreferenceSetControllerPowerState(int state);

enum { BT_OFF = 10, BT_ON = 11, BT_DENIED = 12 };  // exit codes of --bt

extern char **environ;
static const char *tool, *hub, *ports;
static char self[1024];
static int vid, pid_usb;
static io_connect_t rootPort;
static bool cut;        // we turned the ports off
static bool restoreBT;  // Bluetooth was on and we turned it off

static void note(const char *msg, int value) {
    char t[32];
    time_t now = time(NULL);
    strftime(t, sizeof t, "%F %T", localtime(&now));
    fprintf(stderr, "%s ax210portsleep: %s (%d)\n", t, msg, value);
}

// IORegistry ID of the device, or 0 if it is absent. It changes every time macOS
// detects the device again.
static uint64_t deviceID(void) {
    CFMutableDictionaryRef m = IOServiceMatching("IOUSBHostDevice");
    if (!m) return 0;
    CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &vid);
    CFNumberRef p = CFNumberCreate(NULL, kCFNumberIntType, &pid_usb);
    CFDictionarySetValue(m, CFSTR("idVendor"), v);
    CFDictionarySetValue(m, CFSTR("idProduct"), p);
    CFRelease(v);
    CFRelease(p);
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, m);  // consumes m
    if (!s) return 0;
    uint64_t id = 0;
    IORegistryEntryGetRegistryEntryID(s, &id);
    IOObjectRelease(s);
    return id;
}

// Runs a program with a time limit, so that it cannot hold up sleep.
static int run(char *const argv[], int seconds) {
    pid_t child;
    int status = 0;
    if (posix_spawn(&child, argv[0], NULL, NULL, argv, environ) != 0) return -1;
    for (int i = 0; i < seconds * 20; i++) {
        pid_t r = waitpid(child, &status, WNOHANG);
        if (r == child) return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
        if (r < 0) return -1;
        usleep(50000);
    }
    kill(child, SIGKILL);
    waitpid(child, &status, 0);
    return -2;
}

static int setPorts(const char *action) {
    char *argv[12];
    int n = 0;
    argv[n++] = (char *)tool;
    argv[n++] = "-e";
    argv[n++] = "-f";
    argv[n++] = "-l";
    argv[n++] = (char *)hub;
    if (ports) {
        argv[n++] = "-p";
        argv[n++] = (char *)ports;
    }
    argv[n++] = "-a";
    argv[n++] = (char *)action;
    argv[n] = NULL;
    int rc = run(argv, 5);
    note(strcmp(action, "off") == 0 ? "ports off, code" : "ports on, code", rc);
    return rc;
}

// Done in a separate process with a time limit: if it hangs, or macOS kills it,
// the service keeps running.
static int bluetooth(const char *what) {
    char *argv[] = {self, "--bt", (char *)what, NULL};
#ifdef TESTING
    argv[0] = getenv("BT_FAKE");
#endif
    return run(argv, 4);
}

static int bluetoothCommand(const char *what) {
    // Without permission, macOS reports "off" even when Bluetooth is on.
    if (CBManager.authorization != CBManagerAuthorizationAllowedAlways) return BT_DENIED;
    if (strcmp(what, "status") != 0) {
        int wanted = strcmp(what, "on") == 0;
        if (IOBluetoothPreferenceGetControllerPowerState() != wanted)
            IOBluetoothPreferenceSetControllerPowerState(wanted);
        for (int i = 0; i < 30 && IOBluetoothPreferenceGetControllerPowerState() != wanted; i++)
            usleep(100000);
    }
    return IOBluetoothPreferenceGetControllerPowerState() ? BT_ON : BT_OFF;
}

static void beforeSleep(void) {
    if (!deviceID()) {  // another card, or ports already off: leave alone
        note("device absent, nothing to do", cut);
        return;
    }
    int state = bluetooth("status");
    if (state == BT_ON) {
        restoreBT = true;
        state = bluetooth("off");
        note("Bluetooth off, code", state);
    }
    if (state != BT_OFF) {
        note("could not turn Bluetooth off: ports left on", state);
        return;
    }
    sleep(1);
    cut = true;  // even if this partly fails, turn them on after wake
    setPorts("off");
}

static void afterWake(void) {
    if (cut) {
        for (int i = 0; i < 20 && setPorts("on") != 0; i++) usleep(500000);
        cut = false;
        int i;
        for (i = 0; i < 80 && !deviceID(); i++) usleep(100000);
        note(deviceID() ? "device detected" : "device did not come back", i);
        sleep(4);  // firmware upload
    }
    if (restoreBT) {
        int rc = 0;
        for (int i = 0; i < 3 && rc != BT_ON; i++) rc = bluetooth("on");
        note("Bluetooth on, code", rc);
        restoreBT = false;
    }
}

static void testBluetooth(void) {
    int before = bluetooth("status");
    if (before != BT_ON) {
        note("self-test: turn Bluetooth on first, code", before);
        return;
    }
    int off = bluetooth("off");
    sleep(2);
    int on = bluetooth("on");
    note(off == BT_OFF && on == BT_ON ? "self-test passed" : "self-test FAILED", off * 100 + on);
}

static void onPower(void *ref, io_service_t service, natural_t type, void *arg) {
    switch (type) {
    case kIOMessageCanSystemSleep:
        IOAllowPowerChange(rootPort, (long)arg);
        break;
    case kIOMessageSystemWillSleep:  // sleep waits for our reply
        beforeSleep();
        IOAllowPowerChange(rootPort, (long)arg);
        break;
    case kIOMessageSystemHasPoweredOn:
        afterWake();
        break;
    }
}

int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "--bt") == 0) return bluetoothCommand(argv[2]);
    bool check = argc > 1 && strcmp(argv[1], "--check") == 0;
    if (check) {
        argc--;
        argv++;
    }
    uint32_t size = sizeof self;
    if ((argc != 4 && argc != 5) || sscanf(argv[3], "%x:%x", &vid, &pid_usb) != 2 ||
        _NSGetExecutablePath(self, &size) != 0) {
        fprintf(stderr, "usage: ax210portsleep [--check] <uhubctl> <hub> <vid:pid> [ports]\n"
                        "       ax210portsleep --bt status|off|on\n");
        return 64;
    }
    tool = argv[1];
    hub = argv[2];
    ports = argc == 5 ? argv[4] : NULL;
    if (check) {
        printf("%s: %s\n", argv[3], deviceID() ? "present" : "absent");
        return 0;
    }
#ifdef TESTING
    beforeSleep();
    afterWake();
    return 0;
#endif
    IONotificationPortRef notify;
    io_object_t notifier;
    rootPort = IORegisterForSystemPower(NULL, &notify, onPower, &notifier);
    if (!rootPort) {
        note("cannot receive power notifications", -1);
        return 1;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(notify),
                       kCFRunLoopCommonModes);
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0,
                                                 dispatch_get_main_queue());
    dispatch_source_set_event_handler(s, ^{ testBluetooth(); });
    dispatch_resume(s);
    if (!deviceID()) setPorts("on");  // in case a restart left them off
    note("running, version", 2);
    // Creating this makes macOS show the permission prompt if not answered yet.
    CBCentralManager *ask = [[CBCentralManager alloc] initWithDelegate:nil queue:nil options:nil];
    (void)ask;
    __block int last = -1;
    CFRunLoopTimerRef t = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent(), 2, 0, 0,
        ^(CFRunLoopTimerRef timer) {
            int now = (int)CBManager.authorization;
            if (now != last && now == CBManagerAuthorizationAllowedAlways) note("Bluetooth permission granted", now);
            else if (now != last) note("no Bluetooth permission: nothing will be cut", now);
            last = now;
        });
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), t, kCFRunLoopCommonModes);
    CFRunLoopRun();
    return 0;
}
