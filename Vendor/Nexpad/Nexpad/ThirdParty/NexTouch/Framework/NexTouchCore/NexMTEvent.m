//
//  NexMTEvent.m
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#import "NexMTEventInternal.h"

@implementation NexMTEvent

- (NSString *)description {
    NSMutableString *str = [[NSMutableString alloc] initWithString:@""];
    [str appendString:[NSString stringWithFormat:@"Touches: %@, ", _touches.description]];
    [str appendString:[NSString stringWithFormat:@"Device ID: %i, ", _deviceID]];
    if (_deviceIdentifier) {
        [str appendString:[NSString stringWithFormat:@"Device Identifier: %@, ", _deviceIdentifier]];
    }
    [str appendString:[NSString stringWithFormat:@"Frame ID: %i, ", _frameID]];
    [str appendString:[NSString stringWithFormat:@"Timestamp: %f", _timestamp]];
    return str;
}

@end
