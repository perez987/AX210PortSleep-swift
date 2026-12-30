// Private IOBluetooth functions, the same ones blueutil uses, and the IOKit
// messages that Swift can't import because they are macros.
#include <IOKit/IOMessage.h>
#include <stdint.h>

extern int IOBluetoothPreferenceGetControllerPowerState(void);
extern void IOBluetoothPreferenceSetControllerPowerState(int state);

static const uint32_t PowerMessageCanSleep = kIOMessageCanSystemSleep;
static const uint32_t PowerMessageWillSleep = kIOMessageSystemWillSleep;
static const uint32_t PowerMessageHasPoweredOn = kIOMessageSystemHasPoweredOn;
