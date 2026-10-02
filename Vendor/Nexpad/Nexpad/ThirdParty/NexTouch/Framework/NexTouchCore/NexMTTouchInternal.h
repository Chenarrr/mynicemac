//
//  NexMTTouchInternal.h
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#ifndef NexMTTouchInternal_h
#define NexMTTouchInternal_h

#import "NexMTTouch.h"
#import "NexMTInternal.h"

@interface NexMTTouch()

- (id)initWithMTTouch:(MTTouch *)touch;

@property (assign, readwrite) int identifier;
@property (assign, readwrite) NexMTState state;
@property (assign, readwrite) float posX, posY;
@property (assign, readwrite) float velX, velY;
@property (assign, readwrite) float total;
@property (assign, readwrite) float pressure;
@property (assign, readwrite) float minorAxis, majorAxis;
@property (assign, readwrite) float angle;
@property (assign, readwrite) float density;
@property (assign, readwrite) double timestamp;

@end

#endif /* NexMTTouchInternal_h */
