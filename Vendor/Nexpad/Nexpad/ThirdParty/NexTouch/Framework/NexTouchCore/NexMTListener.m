//
//  NexMTListener.m
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#import "NexMTListenerInternal.h"

@implementation NexMTListener {
@private
    NexMTEventCallback _callback;
    __weak id _target;
    SEL _selector;
}

- (instancetype)init {
    if (self = [super init]) {
        _listening = YES;
    }
    return self;
}

- (instancetype)initWithTarget:(id)target selector:(SEL)selector {
    if (self = [self init]) {
        _target = target;
        _selector = selector;
    }
    return self;
}

- (void)listenToEvent:(NexMTEvent *)event {
    if (self.dead || !self.listening) {
        return;
    }
    if (_callback) {
        _callback(event);
        return;
    }
    if (_target) {
        ((void(*)(id, SEL, NexMTEvent*))[_target methodForSelector:_selector])(_target, _selector, event);
        return;
    }
}

- (BOOL)dead {
    return !(_callback || (_target && _selector && [_target respondsToSelector:_selector]));
}

@end
