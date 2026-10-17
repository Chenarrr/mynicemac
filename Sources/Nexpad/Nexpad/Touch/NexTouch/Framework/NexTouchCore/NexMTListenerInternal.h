#ifndef NexMTListenerInternal_h
#define NexMTListenerInternal_h

#import "NexMTListener.h"
#import "NexMTEventInternal.h"

@interface NexMTListener()

- (instancetype)initWithTarget:(id)target selector:(SEL)selector;
- (void)listenToEvent:(NexMTEvent *)event;
- (BOOL)dead;

@end

#endif /* NexMTListenerInternal_h */
