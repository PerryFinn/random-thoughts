#ifndef RandomThoughtsSystemBridge_h
#define RandomThoughtsSystemBridge_h

#include <stdbool.h>
#include <sys/types.h>
#include <dispatch/dispatch.h>

typedef enum {
    RTMediaCommandPlay = 0,
    RTMediaCommandPause = 1,
} RTMediaCommand;

typedef void (^RTNowPlayingStateHandler)(pid_t playerPID, bool isPlaying);

void RTWakeDisplay(void);
int RTLockScreenImmediate(void);
void RTGetNowPlayingState(
    dispatch_queue_t queue,
    RTNowPlayingStateHandler handler
);
bool RTSendMediaCommand(RTMediaCommand command);

#endif
