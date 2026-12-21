#import "AudioGuard.h"

NSErrorDomain const PSKAudioExceptionDomain = @"PodSkipper.AudioException";

static BOOL PSKGuard(NSError **error, void (NS_NOESCAPE ^call)(void)) {
    @try {
        call();
        return YES;
    } @catch (NSException *exception) {
        if (error) {
            NSString *reason = exception.reason ?: exception.name;
            *error = [NSError errorWithDomain:PSKAudioExceptionDomain code:1
                                     userInfo:@{NSLocalizedDescriptionKey: reason}];
        }
        return NO;
    }
}

@implementation PSKAudioGuard

+ (BOOL)play:(AVAudioPlayerNode *)node error:(NSError **)error {
    return PSKGuard(error, ^{ [node play]; });
}

+ (BOOL)schedule:(AVAudioPCMBuffer *)buffer
              on:(AVAudioPlayerNode *)node
    callbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType
           error:(NSError **)error
      completion:(void (^)(AVAudioPlayerNodeCompletionCallbackType))completion {
    return PSKGuard(error, ^{
        [node scheduleBuffer:buffer completionCallbackType:callbackType completionHandler:completion];
    });
}

+ (BOOL)connect:(AVAudioNode *)source
             to:(AVAudioNode *)destination
         format:(AVAudioFormat *)format
             in:(AVAudioEngine *)engine
          error:(NSError **)error {
    return PSKGuard(error, ^{ [engine connect:source to:destination format:format]; });
}

+ (BOOL)move:(AVAudioFile *)file to:(AVAudioFramePosition)frame error:(NSError **)error {
    return PSKGuard(error, ^{ file.framePosition = frame; });
}

+ (AVAudioTime *)timeOf:(AVAudioPlayerNode *)node {
    __block AVAudioTime *time = nil;
    PSKGuard(NULL, ^{
        AVAudioTime *rendered = node.lastRenderTime;
        if (rendered) time = [node playerTimeForNodeTime:rendered];
    });
    return time;
}

+ (BOOL)start:(AVAudioEngine *)engine error:(NSError **)error {
    __block BOOL started = NO;
    __block NSError *failure = nil;
    BOOL ran = PSKGuard(error, ^{
        [engine prepare];
        started = [engine startAndReturnError:&failure];
    });
    if (ran && !started && error) *error = failure;
    return ran && started;
}

@end
