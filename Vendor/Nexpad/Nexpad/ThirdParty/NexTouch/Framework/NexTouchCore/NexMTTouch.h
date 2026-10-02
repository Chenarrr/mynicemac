//
//  NexMTTouch.h
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#ifndef NexMTTouch_h
#define NexMTTouch_h

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, NexMTState) {
    NexMTStateNotTouching = 0,
    NexMTStateStarting,
    NexMTStateHovering,
    NexMTStateMaking,
    NexMTStateTouching,
    NexMTStateBreaking,
    NexMTStateLingering,
    NexMTStateLeaving
};

@interface NexMTTouch: NSObject

@property (assign, readonly) int identifier;
@property (assign, readonly) NexMTState state;
@property (assign, readonly) float posX, posY;
@property (assign, readonly) float velX, velY;
@property (assign, readonly) float total;
@property (assign, readonly) float pressure;
@property (assign, readonly) float minorAxis, majorAxis;
@property (assign, readonly) float angle;
@property (assign, readonly) float density;
@property (assign, readonly) double timestamp;

@end

#endif /* NexMTTouch_h */
