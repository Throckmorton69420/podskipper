#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

/// The domain of an error made from an AVFAudio exception; its description is the exception's own reason.
FOUNDATION_EXPORT NSErrorDomain const PSKAudioExceptionDomain;

/// AVFAudio calls that can throw, each returning NO and an error instead.
@interface PSKAudioGuard : NSObject
- (instancetype)init NS_UNAVAILABLE;

+ (BOOL)play:(AVAudioPlayerNode *)node error:(NSError **)error;

/// The handler is called as AVFAudio would call it; never when this returns NO.
+ (BOOL)schedule:(AVAudioPCMBuffer *)buffer
              on:(AVAudioPlayerNode *)node
    callbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType
           error:(NSError **)error
      completion:(void (^ NS_SWIFT_SENDABLE)(AVAudioPlayerNodeCompletionCallbackType))completion;

+ (BOOL)connect:(AVAudioNode *)source
             to:(AVAudioNode *)destination
         format:(nullable AVAudioFormat *)format
             in:(AVAudioEngine *)engine
          error:(NSError **)error;

/// Moves where the file is read from next.
+ (BOOL)move:(AVAudioFile *)file to:(AVAudioFramePosition)frame error:(NSError **)error;

/// The node's own time now; nil while it isn't rendering, and when asking throws.
+ (nullable AVAudioTime *)timeOf:(AVAudioPlayerNode *)node;

/// Prepares and starts the engine.
+ (BOOL)start:(AVAudioEngine *)engine error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
