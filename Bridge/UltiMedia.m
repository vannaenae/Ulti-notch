// Reads system-wide Now Playing and prints one JSON object per line on stdout.
// Commands arrive on stdin: "toggle", "next", "previous", "seek <seconds>".
//
// Since macOS 15.4 the private MediaRemote framework only answers Apple-signed
// processes, so this library is loaded by /usr/bin/perl (see media-bridge.pl). Every
// symbol is looked up at run time: if Apple removes one, we exit and the app falls back
// to the public Music/Spotify notifications.
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*InfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*PlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*ClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*ClientStringFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*CommandFn)(int, CFDictionaryRef);
typedef void (*SeekFn)(double);

static InfoFn getInfo;
static PlayingFn getPlaying;
static ClientFn getClient;
static ClientStringFn clientBundleID, clientParentBundleID;
static CommandFn sendCommand;
static SeekFn setElapsed;
static NSString *lastLine;
static uint64_t generation;

static void emit(NSDictionary *object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    if (!data) return;
    NSString *line = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if ([line isEqualToString:lastLine]) return;
    lastLine = line;
    fprintf(stdout, "%s\n", line.UTF8String);
    fflush(stdout);
}

static id field(NSDictionary *info, NSString *name) {
    return info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
}

static void publish(void) {
    getInfo(dispatch_get_main_queue(), ^(CFDictionaryRef raw) {
        NSDictionary *info = [(__bridge NSDictionary *)raw copy];
        NSString *title = field(info, @"Title");
        if (![title isKindOfClass:NSString.class] || title.length == 0) {
            emit(@{@"type": @"track"});
            return;
        }
        getPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
            NSMutableDictionary *out = [@{@"type": @"track", @"title": title, @"playing": @(playing != 0)} mutableCopy];
            void (^copyString)(NSString *, NSString *) = ^(NSString *key, NSString *name) {
                id value = field(info, name);
                if ([value isKindOfClass:NSString.class]) out[key] = value;
            };
            void (^copyNumber)(NSString *, NSString *) = ^(NSString *key, NSString *name) {
                id value = field(info, name);
                if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) out[key] = value;
            };
            copyString(@"artist", @"Artist");
            copyString(@"album", @"Album");
            copyNumber(@"duration", @"Duration");
            copyNumber(@"elapsed", @"ElapsedTime");
            copyNumber(@"rate", @"PlaybackRate");
            NSDate *stamp = field(info, @"Timestamp");
            if ([stamp isKindOfClass:NSDate.class]) out[@"timestamp"] = @(stamp.timeIntervalSince1970);
            NSData *art = field(info, @"ArtworkData");
            if ([art isKindOfClass:NSData.class] && art.length > 0 && art.length < 8000000)
                out[@"artwork"] = [art base64EncodedStringWithOptions:0];
            if (!getClient) { emit(out); return; }
            getClient(dispatch_get_main_queue(), ^(id client) {
                NSString *bundleID = nil;
                if (client && clientParentBundleID) bundleID = (__bridge NSString *)clientParentBundleID(client);
                if (client && !bundleID && clientBundleID) bundleID = (__bridge NSString *)clientBundleID(client);
                if (bundleID) out[@"bundleID"] = bundleID;
                emit(out);
            });
        });
    });
}

/// Players fire several notifications per change; answer once, shortly after the last.
static void schedulePublish(void) {
    uint64_t mine = ++generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (mine == generation) publish();
    });
}

static void handleCommand(NSString *line) {
    if ([line isEqualToString:@"toggle"]) sendCommand(2, NULL);
    else if ([line isEqualToString:@"next"]) sendCommand(4, NULL);
    else if ([line isEqualToString:@"previous"]) sendCommand(5, NULL);
    else if ([line hasPrefix:@"seek "] && setElapsed) setElapsed([line substringFromIndex:5].doubleValue);
    schedulePublish();
}

__attribute__((visibility("default"))) void ulti_media_run(void) {
    @autoreleasepool {
        void *lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (!lib) exit(2);
        getInfo = (InfoFn)dlsym(lib, "MRMediaRemoteGetNowPlayingInfo");
        getPlaying = (PlayingFn)dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getClient = (ClientFn)dlsym(lib, "MRMediaRemoteGetNowPlayingClient");
        clientBundleID = (ClientStringFn)dlsym(lib, "MRNowPlayingClientGetBundleIdentifier");
        clientParentBundleID = (ClientStringFn)dlsym(lib, "MRNowPlayingClientGetParentAppBundleIdentifier");
        sendCommand = (CommandFn)dlsym(lib, "MRMediaRemoteSendCommand");
        setElapsed = (SeekFn)dlsym(lib, "MRMediaRemoteSetElapsedTime");
        RegisterFn registerForNotifications = (RegisterFn)dlsym(lib, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (!getInfo || !getPlaying || !sendCommand || !registerForNotifications) exit(3);

        registerForNotifications(dispatch_get_main_queue());
        for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) { schedulePublish(); }];
        }

        // The app closing our stdin (quit or crash) ends this process: no orphans.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            char buffer[256];
            while (fgets(buffer, sizeof buffer, stdin)) {
                NSString *line = [@(buffer) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                dispatch_async(dispatch_get_main_queue(), ^{ handleCommand(line); });
            }
            exit(0);
        });

        emit(@{@"type": @"ready"});
        publish();
        CFRunLoopRun();
    }
}
