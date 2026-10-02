//
//  NexMTEvent.h
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#ifndef NexMTEvent_h
#define NexMTEvent_h

#import <Foundation/Foundation.h>

@interface NexMTEvent: NSObject

@property (strong, readonly) NSArray *touches;
@property (assign, readonly) int deviceID;
@property (strong, readonly) NSString *deviceIdentifier;
@property (assign, readonly) int frameID;
@property (assign, readonly) double timestamp;

@end

typedef void (^NexMTEventCallback)(NexMTEvent *event);

#endif /* NexMTEvent_h */
