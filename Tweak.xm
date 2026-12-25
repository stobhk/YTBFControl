#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "YTBFPreferences.h"
#import "YTBFSettingsController.h"

static const void *kYTBFPendingKey = &kYTBFPendingKey;
static const void *kYTBFBeganAtKey = &kYTBFBeganAtKey;
static const void *kYTBFBYPASSKey = &kYTBFBYPASSKey;
static NSHashTable<AVPlayerItem *> *gYTBFItems;
static NSHashTable *gYTBFHAMConfigs;
static __weak id gYTBFCurrentHAMItem;
static NSTimer *gYTBFBufferMeterTimer;

#ifndef YTBFCONTROL_VERSION
#define YTBFCONTROL_VERSION @"unknown"
#endif

static void YTBFSetDiagnostic(NSString *key, id value) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:value forKey:[@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:key]];
    [defaults synchronize];
}

static id YTBFReadConfigValue(id object, NSString *key) {
    if (!object) return nil;
    @try { return [object valueForKey:key]; }
    @catch (__unused NSException *exception) { return nil; }
}

static BOOL YTBFWriteConfigValue(id object, NSString *key, id value) {
    if (!object) return NO;
    @try {
        [object setValue:value forKey:key];
        return YES;
    }
    @catch (__unused NSException *exception) { return NO; }
}

// HAM's media config uses millisecond readahead fields. Update the available client
// and server policy values before MLServerABRLoader starts issuing segment requests.
static BOOL YTBFApplyHAMReadAhead(id mediaCommonConfig, NSInteger seconds) {
    NSInteger milliseconds = MAX(5000, MIN(1200, seconds) * 1000);
    BOOL applied = NO;
    id dynamicConfig = YTBFReadConfigValue(mediaCommonConfig, @"dynamicReadaheadConfig");
    // Raise both ends of the dynamic window: max alone is only a ceiling and
    // does not ask the client to maintain a larger forward window.
    applied |= YTBFWriteConfigValue(dynamicConfig, @"minReadAheadMediaTimeMs", @(milliseconds));
    applied |= YTBFWriteConfigValue(dynamicConfig, @"maxReadAheadMediaTimeMs", @(milliseconds));
    id serverConfig = YTBFReadConfigValue(mediaCommonConfig, @"serverReadaheadConfig");
    id nextRequest = YTBFReadConfigValue(serverConfig, @"nextRequestPolicy");
    applied |= YTBFWriteConfigValue(nextRequest, @"targetVideoReadaheadMs", @(milliseconds));
    applied |= YTBFWriteConfigValue(nextRequest, @"targetAudioReadaheadMs", @(milliseconds));
    return applied;
}

// Some YouTube builds construct the ABR loader behind a renamed/private type.
// MLHAMPlayerItem is the stable point that we have observed. Walk only its
// shallow object graph before -load builds/starts the ABR loader.
static BOOL YTBFFindAndApplyHAMConfig(id root, NSInteger seconds) {
    if (!root) return NO;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:@{ @"object": root, @"depth": @0 }];
    NSHashTable *visited = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    NSUInteger cursor = 0;
    while (cursor < queue.count && cursor < 160) {
        NSDictionary *node = queue[cursor++];
        id object = node[@"object"];
        NSUInteger depth = [node[@"depth"] unsignedIntegerValue];
        if (!object || [visited containsObject:object]) continue;
        [visited addObject:object];
        if (YTBFApplyHAMReadAhead(object, seconds)) {
            @synchronized (YTBFPreferences.class) {
                if (!gYTBFHAMConfigs) gYTBFHAMConfigs = [NSHashTable weakObjectsHashTable];
                [gYTBFHAMConfigs addObject:object];
            }
            return YES;
        }
        if (depth >= 4) continue;
        Class cls = object_getClass(object);
        if (!cls || class_isMetaClass(cls)) continue;
        NSString *className = NSStringFromClass(cls);
        if ([className hasPrefix:@"NS"] || [className hasPrefix:@"__NS"] || [className hasPrefix:@"UI"]) continue;
        for (Class current = cls; current && current != NSObject.class; current = class_getSuperclass(current)) {
            unsigned int count = 0;
            Ivar *ivars = class_copyIvarList(current, &count);
            for (unsigned int i = 0; i < count && queue.count < 160; i++) {
                const char *type = ivar_getTypeEncoding(ivars[i]);
                if (!type || type[0] != '@') continue;
                id child = object_getIvar(object, ivars[i]);
                if (child && child != object && ![child isKindOfClass:NSString.class] && ![child isKindOfClass:NSNumber.class]) {
                    [queue addObject:@{@"object": child, @"depth": @(depth + 1)}];
                }
            }
            free(ivars);
        }
    }
    return NO;
}

static BOOL YTBFReadSeconds(id value, Float64 *seconds) {
    if ([value isKindOfClass:NSNumber.class]) {
        *seconds = [value doubleValue];
        return isfinite(*seconds) && *seconds >= 0 && *seconds <= 86400;
    }
    if ([value isKindOfClass:NSValue.class] && strcmp([(NSValue *)value objCType], @encode(CMTime)) == 0) {
        CMTime time = [(NSValue *)value CMTimeValue];
        if (CMTIME_IS_NUMERIC(time)) { *seconds = CMTimeGetSeconds(time); return isfinite(*seconds) && *seconds >= 0; }
    }
    return NO;
}

static id YTBFReadAnyKey(id object, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id value = YTBFReadConfigValue(object, key);
        if (value) return value;
    }
    return nil;
}

// Returns a measured forward-buffer duration only when the player exposes a
// time range or a duration-like value. Never falls back to the configured goal.
static BOOL YTBFFindMeasuredBufferSeconds(id root, Float64 *resultSeconds) {
    if (!root) return NO;
    NSArray *durationKeys = @[@"bufferedDuration", @"bufferDuration", @"bufferAhead", @"loadedDuration"];
    NSArray *rangeKeys = @[@"loadedTimeRanges", @"bufferedTimeRanges", @"bufferedRanges", @"loadedRanges"];
    NSArray *positionKeys = @[@"currentTime", @"currentPlaybackTime", @"playbackTime"];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:@{@"object": root, @"depth": @0}];
    NSHashTable *visited = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    for (NSUInteger cursor = 0; cursor < queue.count && cursor < 160; cursor++) {
        NSDictionary *node = queue[cursor]; id object = node[@"object"];
        NSUInteger depth = [node[@"depth"] unsignedIntegerValue];
        if (!object || [visited containsObject:object]) continue;
        [visited addObject:object];
        Float64 now = 0; BOOL hasNow = YTBFReadSeconds(YTBFReadAnyKey(object, positionKeys), &now);
        id ranges = YTBFReadAnyKey(object, rangeKeys);
        if ([ranges isKindOfClass:NSArray.class]) {
            Float64 best = -1;
            for (id entry in (NSArray *)ranges) {
                if (![entry isKindOfClass:NSValue.class] || strcmp([(NSValue *)entry objCType], @encode(CMTimeRange)) != 0) continue;
                CMTimeRange range = [(NSValue *)entry CMTimeRangeValue];
                if (!CMTIMERANGE_IS_VALID(range)) continue;
                Float64 start = CMTimeGetSeconds(range.start), end = CMTimeGetSeconds(CMTimeRangeGetEnd(range));
                if (!isfinite(start) || !isfinite(end)) continue;
                Float64 ahead;
                if (hasNow) {
                    if (now < start || now > end) continue; // A later island is not contiguous buffer.
                    ahead = end - now;
                } else ahead = end - start;
                if (ahead > best) best = ahead;
            }
            if (best >= 0 && best <= 86400) { *resultSeconds = best; return YES; }
        }
        for (NSString *key in durationKeys) {
            Float64 duration = 0;
            if (YTBFReadSeconds(YTBFReadConfigValue(object, key), &duration) && duration > 0) {
                *resultSeconds = duration;
                return YES;
            }
        }
        if (depth >= 4) continue;
        Class cls = object_getClass(object);
        if (!cls || class_isMetaClass(cls)) continue;
        NSString *className = NSStringFromClass(cls);
        if ([className hasPrefix:@"NS"] || [className hasPrefix:@"__NS"] || [className hasPrefix:@"UI"]) continue;
        for (Class current = cls; current && current != NSObject.class; current = class_getSuperclass(current)) {
            unsigned int count = 0; Ivar *ivars = class_copyIvarList(current, &count);
            for (unsigned int i = 0; i < count && queue.count < 160; i++) {
                const char *type = ivar_getTypeEncoding(ivars[i]);
                if (!type || type[0] != '@') continue;
                id child = object_getIvar(object, ivars[i]);
                if (child && child != object && ![child isKindOfClass:NSString.class] && ![child isKindOfClass:NSNumber.class])
                    [queue addObject:@{@"object": child, @"depth": @(depth + 1)}];
            }
            free(ivars);
        }
    }
    return NO;
}

static void YTBFUpdateBufferMeasurement(void) {
    Float64 seconds = 0;
    if (YTBFFindMeasuredBufferSeconds(gYTBFCurrentHAMItem, &seconds)) {
        YTBFSetDiagnostic(@"bufferMeasuredSeconds", @(seconds));
        YTBFSetDiagnostic(@"bufferMeasurement", @"measured");
    } else {
        YTBFSetDiagnostic(@"bufferMeasurement", @"unavailable");
    }
}

static void YTBFStartBufferMeter(id item) {
    gYTBFCurrentHAMItem = item;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gYTBFBufferMeterTimer) {
            gYTBFBufferMeterTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *timer) {
                if (!gYTBFCurrentHAMItem) {
                    [gYTBFBufferMeterTimer invalidate]; gYTBFBufferMeterTimer = nil;
                    return;
                }
                YTBFUpdateBufferMeasurement();
            }];
        }
        YTBFUpdateBufferMeasurement();
    });
}

static void YTBFWaitForBuffer(__weak AVPlayer *weakPlayer, __weak AVPlayerItem *weakItem, NSTimeInterval start, Float64 target) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        AVPlayer *player = weakPlayer;
        AVPlayerItem *item = weakItem;
        if (!player || !item || ![objc_getAssociatedObject(player, kYTBFPendingKey) boolValue]) return;
        CMTimeRange range = item.loadedTimeRanges.firstObject.CMTimeRangeValue;
        Float64 buffered = CMTIME_IS_VALID(range.duration) ? CMTimeGetSeconds(range.duration) : 0;
        BOOL done = buffered >= target || player.currentItem != item || item.status != AVPlayerItemStatusReadyToPlay ||
                    [[NSDate date] timeIntervalSince1970] - start >= 8.0;
        if (!done) {
            YTBFWaitForBuffer(weakPlayer, weakItem, start, target);
            return;
        }
        objc_setAssociatedObject(player, kYTBFPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player, kYTBFBYPASSKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [player play];
    });
}

%hook AVPlayerItem
- (void)setPreferredForwardBufferDuration:(NSTimeInterval)duration {
    %orig;
    @synchronized (YTBFPreferences.class) {
        if (!gYTBFItems) gYTBFItems = [NSHashTable weakObjectsHashTable];
        [gYTBFItems addObject:self];
    }
    YTBFPreferences *p = YTBFPreferences.shared;
    if (p.enabled) %orig((NSTimeInterval)p.effectiveSeconds);
    if (p.enabled) YTBFSetDiagnostic(@"avplayerItem", @YES);
}
%end

// Diagnostic only: YouTube's native playback path may use HAM rather than AVPlayer.
@interface YTPlayerViewController : UIViewController
@property(nonatomic, readonly) id activeVideo;
- (void)loadWithPlayerTransition:(id)transition playbackConfig:(id)config;
@end

%group YTPlayerHooks
%hook YTPlayerViewController
- (void)loadWithPlayerTransition:(id)transition playbackConfig:(id)config {
    %orig;
    id video = [self respondsToSelector:@selector(activeVideo)] ? self.activeVideo : nil;
    YTBFSetDiagnostic(@"ytPlayer", @YES);
    NSLog(@"[YTBFControl] YouTube player loaded; activeVideo class=%@", video ? NSStringFromClass([video class]) : @"nil");
}
%end
%end

%group YTHAMItemHooks
%hook MLHAMPlayerItem
- (void)load {
    YTBFPreferences *prefs = YTBFPreferences.shared;
    YTBFStartBufferMeter(self);
    BOOL appliedBeforeLoad = prefs.enabled && YTBFFindAndApplyHAMConfig(self, prefs.effectiveSeconds);
    if (prefs.enabled) {
        YTBFSetDiagnostic(@"hamRequestedSeconds", @(prefs.effectiveSeconds));
        YTBFSetDiagnostic(@"hamBufferApplied", @(appliedBeforeLoad));
        YTBFSetDiagnostic(@"hamBufferPhase", appliedBeforeLoad ? @"before-load" : @"not-found-before-load");
    }
    // The loader is constructed as part of the original load path. Applying
    // after %orig can write the object successfully but miss its first requests.
    %orig;
    YTBFSetDiagnostic(@"hamPlayer", @YES);
    BOOL applied = appliedBeforeLoad;
    if (prefs.enabled && !appliedBeforeLoad) {
        applied = YTBFFindAndApplyHAMConfig(self, prefs.effectiveSeconds);
        YTBFSetDiagnostic(@"hamBufferApplied", @(applied));
        YTBFSetDiagnostic(@"hamBufferPhase", applied ? @"after-load" : @"not-found");
    }
    NSLog(@"[YTBFControl] HAM item config %@ (%@, %ld s)", applied ? @"updated" : @"not found/writable",
          appliedBeforeLoad ? @"before load" : (applied ? @"after load" : @"no config"), (long)prefs.effectiveSeconds);
    NSLog(@"[YTBFControl] YouTube HAM player item load observed");
}
%end
%end

%group YTHAMLoaderHooks
@interface MLServerABRLoader : NSObject
- (instancetype)initWithQueue:(id)queue
                    dataLoader:(id)dataLoader
             playerEventCenter:(id)playerEventCenter
         playerItemEventCenter:(id)playerItemEventCenter
                 streamingData:(id)streamingData
             mediaCommonConfig:(id)mediaCommonConfig
                hamplayerConfig:(id)hamplayerConfig
                 onesieVideoData:(id)onesieVideoData
                    QOEController:(id)qoeController
                  loadRetryPolicy:(id)loadRetryPolicy
                    isLiveSource:(BOOL)isLiveSource
                  livePlayerConfig:(id)livePlayerConfig
              windowedLiveConfig:(id)windowedLiveConfig
                        metadata:(id)metadata;
@end

%hook MLServerABRLoader
- (instancetype)initWithQueue:(id)queue
                    dataLoader:(id)dataLoader
             playerEventCenter:(id)playerEventCenter
         playerItemEventCenter:(id)playerItemEventCenter
                 streamingData:(id)streamingData
             mediaCommonConfig:(id)mediaCommonConfig
                hamplayerConfig:(id)hamplayerConfig
                 onesieVideoData:(id)onesieVideoData
                    QOEController:(id)qoeController
                  loadRetryPolicy:(id)loadRetryPolicy
                    isLiveSource:(BOOL)isLiveSource
                  livePlayerConfig:(id)livePlayerConfig
              windowedLiveConfig:(id)windowedLiveConfig
                        metadata:(id)metadata {
    YTBFPreferences *prefs = YTBFPreferences.shared;
    if (prefs.enabled) {
        BOOL applied = YTBFApplyHAMReadAhead(mediaCommonConfig, prefs.effectiveSeconds);
        @synchronized (YTBFPreferences.class) {
            if (!gYTBFHAMConfigs) gYTBFHAMConfigs = [NSHashTable weakObjectsHashTable];
            if (mediaCommonConfig) [gYTBFHAMConfigs addObject:mediaCommonConfig];
        }
        YTBFSetDiagnostic(@"hamBufferApplied", @(applied));
        NSLog(@"[YTBFControl] HAM readahead config %@ for %ld s", applied ? @"updated" : @"not writable", (long)prefs.effectiveSeconds);
    }
    return %orig(queue, dataLoader, playerEventCenter, playerItemEventCenter, streamingData,
                 mediaCommonConfig, hamplayerConfig, onesieVideoData, qoeController, loadRetryPolicy,
                 isLiveSource, livePlayerConfig, windowedLiveConfig, metadata);
}
%end
%end

static BOOL gYTBFPlayerHookInstalled = NO;
static BOOL gYTBFAmItemHookInstalled = NO;
static BOOL gYTBFAmLoaderHookInstalled = NO;
static void YTBFInstallPrivatePlayerHooks(NSUInteger attemptsLeft) {
    Class playerClass = objc_getClass("YTPlayerViewController");
    SEL playerSelector = @selector(loadWithPlayerTransition:playbackConfig:);
    if (!gYTBFPlayerHookInstalled && playerClass && class_getInstanceMethod(playerClass, playerSelector)) {
        %init(YTPlayerHooks);
        gYTBFPlayerHookInstalled = YES;
        YTBFSetDiagnostic(@"ytPlayerInstalled", @YES);
    }
    Class hamClass = objc_getClass("MLHAMPlayerItem");
    SEL hamSelector = @selector(load);
    if (!gYTBFAmItemHookInstalled && hamClass && class_getInstanceMethod(hamClass, hamSelector)) {
        %init(YTHAMItemHooks);
        gYTBFAmItemHookInstalled = YES;
        YTBFSetDiagnostic(@"hamPlayerInstalled", @YES);
    }
    Class loaderClass = objc_getClass("MLServerABRLoader");
    SEL loaderSelector = sel_registerName("initWithQueue:dataLoader:playerEventCenter:playerItemEventCenter:streamingData:mediaCommonConfig:hamplayerConfig:onesieVideoData:QOEController:loadRetryPolicy:isLiveSource:livePlayerConfig:windowedLiveConfig:metadata:");
    if (!gYTBFAmLoaderHookInstalled && loaderClass && class_getInstanceMethod(loaderClass, loaderSelector)) {
        %init(YTHAMLoaderHooks);
        gYTBFAmLoaderHookInstalled = YES;
        YTBFSetDiagnostic(@"hamLoaderInstalled", @YES);
    }
    if (attemptsLeft && (!gYTBFPlayerHookInstalled || !gYTBFAmItemHookInstalled || !gYTBFAmLoaderHookInstalled)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            YTBFInstallPrivatePlayerHooks(attemptsLeft - 1);
        });
    }
}

// YouTube can attach an AVPlayerItem without calling its buffer-duration setter.
// Apply the preference at the point the item becomes active as well.
%hook AVPlayer
- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    %orig;
    YTBFPreferences *p = YTBFPreferences.shared;
    if (item && p.enabled) {
        item.preferredForwardBufferDuration = (NSTimeInterval)p.effectiveSeconds;
        YTBFSetDiagnostic(@"avplayerItem", @YES);
        NSLog(@"[YTBFControl] AVPlayer item %@ requested forward buffer: %ld s", item, (long)p.effectiveSeconds);
    }
}

- (void)play {
    if ([objc_getAssociatedObject(self, kYTBFBYPASSKey) boolValue]) {
        objc_setAssociatedObject(self, kYTBFBYPASSKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig;
        return;
    }
    YTBFPreferences *p = YTBFPreferences.shared;
    AVPlayerItem *item = self.currentItem;
    if ([objc_getAssociatedObject(self, kYTBFPendingKey) boolValue]) return;
    if (!p.enabled || !p.prebuffer || !item || item.status != AVPlayerItemStatusReadyToPlay) {
        %orig;
        return;
    }
    // Best-effort start gate: wait for a short playable window, with a hard 8 s timeout.
    // YouTube may use a non-AVPlayer pipeline; this adapter intentionally fails open.
    objc_setAssociatedObject(self, kYTBFPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSTimeInterval start = [[NSDate date] timeIntervalSince1970];
    objc_setAssociatedObject(self, kYTBFBeganAtKey, @(start), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    YTBFWaitForBuffer(self, item, start, MIN(8.0, MAX(1.0, p.effectiveSeconds)));
}
- (void)pause {
    objc_setAssociatedObject(self, kYTBFPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}
%end

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.google.ios.youtube"]) return;
        YTBFSetDiagnostic(@"injected", @YES);
        YTBFSetDiagnostic(@"version", YTBFCONTROL_VERSION);
        YTBFSetDiagnostic(@"avplayerItem", @NO);
        YTBFSetDiagnostic(@"ytPlayer", @NO);
        YTBFSetDiagnostic(@"hamPlayer", @NO);
        YTBFSetDiagnostic(@"hamBufferApplied", @NO);
        YTBFSetDiagnostic(@"ytPlayerInstalled", @NO);
        YTBFSetDiagnostic(@"hamPlayerInstalled", @NO);
        YTBFSetDiagnostic(@"hamLoaderInstalled", @NO);
        YTBFSetDiagnostic(@"avplayerInstalled", @YES);
        YTBFSetDiagnostic(@"bufferMeasurement", @"unavailable");
        YTBFSetDiagnostic(@"bufferMeasuredSeconds", @0);
        %init;
        YTBFInstallPrivatePlayerHooks(40);
        [[NSNotificationCenter defaultCenter] addObserverForName:@"YTBFPreferencesDidChange" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            YTBFPreferences *prefs = YTBFPreferences.shared;
            if (!prefs.enabled || !prefs.autoApply) return;
            NSArray<AVPlayerItem *> *items;
            @synchronized (YTBFPreferences.class) { items = gYTBFItems.allObjects ?: @[]; }
            for (AVPlayerItem *item in items) item.preferredForwardBufferDuration = (NSTimeInterval)prefs.effectiveSeconds;
            // Do not mutate a config object already consumed by an active HAM
            // playback thread. The new target is applied when the next HAM item
            // is constructed; live AVPlayer items remain safe to update here.
        }];
    }
}
