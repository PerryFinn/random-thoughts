#include "SystemBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/pwr_mgt/IOPMLib.h>

extern int SACLockScreenImmediate(void);

typedef enum {
    MRCommandPlay = 0,
    MRCommandPause = 1,
} MRCommand;

typedef void (^MRNowPlayingStateHandler)(Boolean isPlaying);

extern void MRMediaRemoteGetNowPlayingApplicationPID(
    dispatch_queue_t queue,
    void (^handler)(pid_t)
);
extern void MRMediaRemoteGetNowPlayingApplicationIsPlaying(
    dispatch_queue_t queue,
    MRNowPlayingStateHandler handler
);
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

void RTGetNowPlayingState(
    dispatch_queue_t queue,
    RTNowPlayingStateHandler handler
)
{
    MRMediaRemoteGetNowPlayingApplicationPID(queue, ^(pid_t playerPID) {
        MRMediaRemoteGetNowPlayingApplicationIsPlaying(queue, ^(Boolean isPlaying) {
            handler(playerPID, isPlaying);
        });
    });
}

bool RTSendMediaCommand(RTMediaCommand command)
{
    return MRMediaRemoteSendCommand((MRCommand)command, NULL);
}
