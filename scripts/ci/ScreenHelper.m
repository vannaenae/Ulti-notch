// CI only, never in the app. "hold w h": plugs in a pretend second screen until this is killed.
// "second": that screen's x, y, width and height. "mode": gives it another resolution.
// "islands <pid> <screens> <all|main>": whether the app has the right islands, in the right places.
// "dark <1|2>": how much is black, in percent, where an open notch would be. 1 is the main screen.
// "usage <pid> <seconds>": what the app and everything it started use.
// "display": whether the main screen is asleep, and whether the Mac is locked.
// Coordinates have their origin at the top-left of the main screen, like DragHelper's.
#import <AppKit/AppKit.h>
#import <libproc.h>
#import <mach/mach_time.h>
#import <sys/resource.h>

// Private classes in CoreGraphics. Looked up by name, so a macOS without them can say so.
@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic) unsigned int vendorID, productID, serialNum, maxPixelsWide, maxPixelsHigh;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@property(nonatomic, strong) NSString *name;
- (void)setDispatchQueue:(dispatch_queue_t)queue;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned int hiDPI;
@property(nonatomic, strong) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly, nonatomic) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static int skip(NSString *reason) { printf("SKIP %s\n", reason.UTF8String); return 3; }

static void pass(double seconds) {
    if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false) == kCFRunLoopRunFinished) [NSThread sleepForTimeInterval:seconds];
}

static CGDirectDisplayID secondScreen(void) {
    CGDirectDisplayID ids[16]; uint32_t count = 0;
    CGGetActiveDisplayList(16, ids, &count);
    for (uint32_t i = 0; i < count; i++) if (!CGDisplayIsMain(ids[i])) return ids[i];
    return kCGNullDirectDisplay;
}

static int hold(unsigned int width, unsigned int height) {
    Class Descriptor = NSClassFromString(@"CGVirtualDisplayDescriptor"), Mode = NSClassFromString(@"CGVirtualDisplayMode");
    Class Settings = NSClassFromString(@"CGVirtualDisplaySettings"), Display = NSClassFromString(@"CGVirtualDisplay");
    if (!Descriptor || !Mode || !Settings || !Display) return skip(@"this macOS has no CGVirtualDisplay");
    CGDirectDisplayID mainID = CGMainDisplayID();

    CGVirtualDisplayDescriptor *descriptor = [[Descriptor alloc] init];
    [descriptor setDispatchQueue:dispatch_get_main_queue()];
    descriptor.name = @"Test screen";
    descriptor.vendorID = 0x1234; descriptor.productID = 0x5678; descriptor.serialNum = 1;
    descriptor.maxPixelsWide = 1920; descriptor.maxPixelsHigh = 1080;
    descriptor.sizeInMillimeters = CGSizeMake(480, 270);
    descriptor.redPrimary = CGPointMake(0.64, 0.33); descriptor.greenPrimary = CGPointMake(0.30, 0.60);
    descriptor.bluePrimary = CGPointMake(0.15, 0.06); descriptor.whitePoint = CGPointMake(0.3127, 0.3290);
    // Static, because the screen is unplugged as soon as this is let go.
    static CGVirtualDisplay *display;
    display = [(CGVirtualDisplay *)[Display alloc] initWithDescriptor:descriptor];
    if (!display) return skip(@"macOS refused to create a virtual display");
    CGVirtualDisplaySettings *settings = [[Settings alloc] init];
    settings.hiDPI = 0;
    settings.modes = @[[(CGVirtualDisplayMode *)[Mode alloc] initWithWidth:width height:height refreshRate:60],
                       [(CGVirtualDisplayMode *)[Mode alloc] initWithWidth:1920 height:1080 refreshRate:60]];
    if (![display applySettings:settings]) return skip(@"macOS refused the virtual display's settings");

    CGDirectDisplayID screen = display.displayID;
    for (int i = 0; i < 50 && !(CGDisplayIsActive(screen) && !CGDisplayIsInMirrorSet(screen)); i++) {
        CGDisplayConfigRef config;
        // macOS may choose to show the same picture on both.
        if (CGDisplayIsInMirrorSet(screen) && CGBeginDisplayConfiguration(&config) == kCGErrorSuccess) {
            CGConfigureDisplayMirrorOfDisplay(config, screen, kCGNullDirectDisplay);
            CGConfigureDisplayMirrorOfDisplay(config, mainID, kCGNullDirectDisplay);
            CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
        }
        pass(0.2);
    }
    if (!CGDisplayIsActive(screen) || CGDisplayIsInMirrorSet(screen)) return skip(@"the virtual display never became a screen of its own");
    // Always to the right of the main one, so the test knows where things are.
    CGDisplayConfigRef config;
    if (CGBeginDisplayConfiguration(&config) == kCGErrorSuccess) {
        CGConfigureDisplayOrigin(config, mainID, 0, 0);
        CGConfigureDisplayOrigin(config, screen, (int32_t)CGDisplayBounds(mainID).size.width, 0);
        CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
    }
    pass(0.3);
    printf("screen %u\n", screen);
    for (;;) pass(60);
}

static int changeMode(void) {
    CGDirectDisplayID screen = secondScreen();
    size_t width = CGDisplayPixelsWide(screen);
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(screen, NULL));
    for (id item in modes) {
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)item;
        if (CGDisplayModeGetWidth(mode) == width || CGDisplayModeGetWidth(mode) < 1024) continue;
        CGDisplayConfigRef config;
        if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return 1;
        CGConfigureDisplayWithDisplayMode(config, screen, mode, NULL);
        CGError error = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
        printf("asked for %zu x %zu, error %d\n", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode), error);
        return error == kCGErrorSuccess ? 0 : 1;
    }
    printf("no other resolution among %lu\n", (unsigned long)modes.count);
    return 1;
}

static int islands(int pid, uint32_t expected, BOOL mainOnly) {
    // The island's window level: IslandPanel puts it 3 above the menu bar.
    const int level = CGWindowLevelForKey(kCGMainMenuWindowLevelKey) + 3;
    NSMutableArray<NSValue *> *found = [NSMutableArray array];
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in windows) {
        if ([window[(__bridge id)kCGWindowOwnerPID] intValue] != pid || [window[(__bridge id)kCGWindowLayer] intValue] != level) continue;
        CGRect frame;
        if (CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds], &frame)) [found addObject:[NSValue valueWithRect:frame]];
    }
    CGDirectDisplayID ids[16]; uint32_t count = 0;
    CGGetActiveDisplayList(16, ids, &count);
    BOOL good = count == expected;
    NSUInteger placed = 0;
    printf("%u of %u screens", count, expected);
    for (uint32_t i = 0; i < count; i++) {
        CGRect bounds = CGDisplayBounds(ids[i]);
        int here = 0;
        printf("; %s %.0fx%.0f at %.0f,%.0f:", CGDisplayIsMain(ids[i]) ? "main" : "second", bounds.size.width, bounds.size.height, bounds.origin.x, bounds.origin.y);
        for (NSValue *value in found) {
            CGRect frame = value.rectValue;
            if (!CGRectContainsPoint(bounds, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)))) continue;
            here++;
            BOOL centred = fabs(CGRectGetMidX(frame) - CGRectGetMidX(bounds)) <= 1 && fabs(CGRectGetMinY(frame) - CGRectGetMinY(bounds)) <= 1;
            printf(" island %.0fx%.0f at %.0f,%.0f%s", frame.size.width, frame.size.height, frame.origin.x, frame.origin.y, centred ? "" : " NOT at the top centre");
            good = good && centred;
        }
        if (!here) printf(" no island");
        placed += here;
        good = good && here == (mainOnly && !CGDisplayIsMain(ids[i]) ? 0 : 1);
    }
    if (placed != found.count) printf("; %lu islands on no screen", (unsigned long)(found.count - placed));
    printf("\n");
    return good && placed == found.count ? 0 : 1;
}

static int dark(int number) {
    CGDirectDisplayID screen = number == 1 ? CGMainDisplayID() : secondScreen();
    NSTask *shot = [[NSTask alloc] init];
    shot.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    shot.arguments = @[@"-x", @"-D", @(number).stringValue, @"dark.png"];
    [NSFileManager.defaultManager removeItemAtPath:@"dark.png" error:nil];
    if (![shot launchAndReturnError:nil]) return 1;
    [shot waitUntilExit];
    NSData *data = [NSData dataWithContentsOfFile:@"dark.png"];
    NSBitmapImageRep *image = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
    CGFloat width = CGDisplayBounds(screen).size.width;
    if (!image || width <= 0) return 1;
    CGFloat scale = image.pixelsWide / width;
    int black = 0, all = 0;
    // Inside the open notch, 460 by 148, and below the closed one.
    for (int x = -210; x <= 210; x += 6) for (int y = 64; y <= 136; y += 6) {
        NSColor *colour = [[image colorAtX:(NSInteger)((width / 2 + x) * scale) y:(NSInteger)(y * scale)] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        all++;
        if (colour && colour.redComponent < 0.16 && colour.greenComponent < 0.16 && colour.blueComponent < 0.16) black++;
    }
    printf("%d\n", 100 * black / all);
    return 0;
}

typedef struct { double ticks, wakeups, idleWakeups, bytes; int processes; } Usage;

static void add(int pid, Usage *total) {
    struct rusage_info_v4 info;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&info) != 0) return;
    // The child figures are for ones that have finished, so nothing is lost or counted twice when one does.
    total->ticks += (double)info.ri_user_time + info.ri_system_time + info.ri_child_user_time + info.ri_child_system_time;
    total->wakeups += (double)info.ri_interrupt_wkups + info.ri_child_interrupt_wkups;
    total->idleWakeups += (double)info.ri_pkg_idle_wkups + info.ri_child_pkg_idle_wkups;
    total->bytes += info.ri_phys_footprint;
    total->processes++;
    pid_t children[256] = {0};
    proc_listchildpids(pid, children, sizeof(children));
    for (int i = 0; i < 256 && children[i] > 0; i++) add(children[i], total);
}

static int usage(int pid, double seconds) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    Usage before = {0}, after = {0};
    add(pid, &before);
    uint64_t start = mach_absolute_time();
    [NSThread sleepForTimeInterval:seconds];
    add(pid, &after);
    if (!before.processes || !after.processes) return 1;
    // Both are in the same ticks, so their ratio needs no conversion.
    double ticks = mach_absolute_time() - start, passed = ticks * base.numer / base.denom / 1e9;
    printf("%.2f %.1f %.1f %.1f %d\n", 100 * (after.ticks - before.ticks) / ticks, (after.wakeups - before.wakeups) / passed,
           after.bytes / 1048576, (after.idleWakeups - before.idleWakeups) / passed, after.processes);
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        NSString *command = argc > 1 ? @(argv[1]) : @"";
        if ([command isEqual:@"hold"] && argc > 3) {
            @try { return hold((unsigned int)atoi(argv[2]), (unsigned int)atoi(argv[3])); }
            @catch (NSException *exception) { return skip(exception.reason ?: exception.name); }
        }
        if ([command isEqual:@"second"]) {
            CGDirectDisplayID screen = secondScreen();
            if (screen == kCGNullDirectDisplay) return 1;
            CGRect bounds = CGDisplayBounds(screen);
            printf("%.0f %.0f %.0f %.0f\n", bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height);
            return 0;
        }
        if ([command isEqual:@"mode"]) return changeMode();
        if ([command isEqual:@"islands"] && argc > 4) return islands(atoi(argv[2]), (uint32_t)atoi(argv[3]), strcmp(argv[4], "main") == 0);
        if ([command isEqual:@"dark"] && argc > 2) return dark(atoi(argv[2]));
        if ([command isEqual:@"usage"] && argc > 3) return usage(atoi(argv[2]), atof(argv[3]));
        if ([command isEqual:@"display"]) {
            NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
            printf("%s %s\n", CGDisplayIsAsleep(CGMainDisplayID()) ? "asleep" : "awake", [session[@"CGSSessionScreenIsLocked"] boolValue] ? "locked" : "unlocked");
            return 0;
        }
        return 1;
    }
}
