//
//  NexMTManager.h
//  NexTouch
//
//  Created by Nex on 2019/07/11.
//  Copyright © 2019 Nex. All rights reserved.
//

#ifndef NexMTManager_h
#define NexMTManager_h

#import <Foundation/Foundation.h>
#import <NexTouchCore/NexMTListener.h>
#import <NexTouchCore/NexMTEvent.h>

@interface NexMTDeviceInfo: NSObject
@property (nonatomic, readonly) NSString *deviceName;
@property (nonatomic, readonly) NSString *deviceID;
@property (nonatomic, readonly) BOOL isBuiltIn;
@property (nonatomic, readonly) BOOL isTrackpad;
@end

@interface NexMTManager: NSObject

+ (BOOL)systemSupportsMultitouch;
+ (NexMTManager *)sharedManager;

- (NSArray<NexMTDeviceInfo *> *)availableDevices;
- (void)refreshDevices;
- (BOOL)selectDevice:(NexMTDeviceInfo *)deviceInfo;
- (BOOL)selectDevices:(NSArray<NexMTDeviceInfo *> *)deviceInfos;
- (NSArray<NexMTDeviceInfo *> *)selectedDevices;
- (NexMTDeviceInfo *)currentDevice;

- (NexMTListener *)addListenerWithTarget:(id)target selector:(SEL)selector;
- (void)removeListener:(NexMTListener *)listener;

- (BOOL)isHapticEnabled;
- (BOOL)setHapticEnabled:(BOOL)enabled;

// Advanced haptic feedback methods
- (BOOL)triggerRawHaptic:(SInt32)actuationID unknown1:(UInt32)unknown1 unknown2:(Float32)unknown2 unknown3:(Float32)unknown3;

@end

#endif /* NexMTManager_h */
