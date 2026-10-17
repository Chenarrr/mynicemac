#ifndef NexMTEventInternal_h
#define NexMTEventInternal_h

#import "NexMTEvent.h"

@interface NexMTEvent()

@property (strong, readwrite) NSArray *touches;
@property (assign, readwrite) int deviceID;
@property (strong, readwrite) NSString *deviceIdentifier;
@property (assign, readwrite) int frameID;
@property (assign, readwrite) double timestamp;

@end

#endif /* NexMTEventInternal_h */
