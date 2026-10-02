//
//  NexMTListenerInternal.h
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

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
