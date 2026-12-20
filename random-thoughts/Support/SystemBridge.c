#include "SystemBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/pwr_mgt/IOPMLib.h>

extern int SACLockScreenImmediate(void);

typedef enum {
    MRCommandPause = 1,
} MRCommand;

extern Boolean MRMediaRemoteSendCommand(MRCommand command, CFTypeRef userInfo);

void RTWakeDisplay(void)
{
    static IOPMAssertionID assertionID;
    IOPMAssertionDeclareUserActivity(
        CFSTR("随想蓝牙解锁"),
        kIOPMUserActiveLocal,
        &assertionID
    );
}

int RTLockScreenImmediate(void)
{
    return SACLockScreenImmediate();
}

bool RTPauseNowPlaying(void)
{
    return MRMediaRemoteSendCommand(MRCommandPause, NULL);
}
