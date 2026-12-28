// Helps scripts/compare.sh. It is not part of Tilux.
//
//   Compare window TITLE COLOR                    shows one plain window until it is stopped, and writes down
//                                                 every time it moves or changes size
//   Compare clock                                 checks that the processor time below is in the right unit
//   Compare idle PID SAMPLES SECONDS              reads what a process uses, SAMPLES times with SECONDS between
//   Compare series PID WARM_UP SWITCHES WINDOW_PID...
//                                                 presses alt-2 and alt-1 in turn, and writes when, and where
//                                                 macOS says the windows are before and after
//
// It knows nothing about the window manager under test, so that every one is measured the same way. It only
// writes down what it sees. check/compare.py works out the results.
//
// The windows keep the time themselves, because asking macOS for their places over and over slows down the very
// switches that are measured, and leaves gaps of more than 10 ms on a small Mac.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <libproc.h>
#import <mach/mach_time.h>
#import <sys/resource.h>

static double now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }

static int fail(const char *why) {
    fprintf(stderr, "%s\n", why);
    return 1;
}

// ---- A plain window

static int show_window(NSString *title, uint32_t color) {
    NSApplication *app = NSApplication.sharedApplication;
    app.activationPolicy = NSApplicationActivationPolicyRegular;
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSRect frame = NSMakeRect(200, 200, 300, 250);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.restorable = NO;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    window.title = title;
    window.backgroundColor = [NSColor colorWithSRGBRed:(color >> 16) / 255.0 green:(color >> 8 & 0xff) / 255.0 blue:(color & 0xff) / 255.0 alpha:1];
    // The frame counts down from the top of the display, like the ones from macOS below.
    void (^moved)(NSNotification *) = ^(NSNotification *note) {
        double time = now_ms();
        NSRect now = ((NSWindow *)note.object).frame;
        printf("moved %.3f %d,%.0f,%.0f,%.0f,%.0f\n", time, getpid(), NSMinX(now), NSMaxY(NSScreen.screens.firstObject.frame) - NSMaxY(now), NSWidth(now),
            NSHeight(now));
        fflush(stdout);
    };
    for (NSNotificationName name in @[NSWindowDidMoveNotification, NSWindowDidResizeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:window queue:nil usingBlock:moved];
    }
    [window makeKeyAndOrderFront:nil];
    // In case nobody is left to stop it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
    [app run];
    return 0;
}

// ---- What a process uses

typedef struct {
    /// Processor time since the process started.
    double cpu_ms;
    /// The physical footprint, which is what Activity Monitor shows as Memory.
    uint64_t footprint;
} Usage;

static BOOL read_usage(pid_t pid, Usage *usage) {
    struct rusage_info_v4 info;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&info) != 0) return NO;
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    usage->cpu_ms = (double)(info.ri_user_time + info.ri_system_time) * base.numer / base.denom / 1e6;
    usage->footprint = info.ri_phys_footprint;
    return YES;
}

static BOOL print_usage(const char *label, pid_t pid) {
    Usage usage;
    if (!read_usage(pid, &usage)) return NO;
    printf("%s %.3f %.3f %llu\n", label, now_ms(), usage.cpu_ms, usage.footprint);
    return YES;
}

/// Works for a moment, and compares the processor time from above with the one from getrusage.
static int check_clock(void) {
    double end = now_ms() + 300;
    while (now_ms() < end) {}
    Usage usage;
    struct rusage own;
    if (!read_usage(getpid(), &usage) || getrusage(RUSAGE_SELF, &own) != 0) return fail("Cannot read processor time.");
    double expected = (own.ru_utime.tv_sec + own.ru_stime.tv_sec) * 1e3 + (own.ru_utime.tv_usec + own.ru_stime.tv_usec) / 1e3;
    fprintf(stderr, "Processor time of this check: %.1f ms, and %.1f ms from getrusage.\n", usage.cpu_ms, expected);
    return fabs(usage.cpu_ms - expected) < expected * 0.05 ? 0 : fail("The two processor times differ, so the results would be wrong.");
}

static int watch_idle(pid_t pid, int samples, int seconds) {
    for (int i = 0; i < samples; i++) {
        if (i > 0) sleep((unsigned)seconds);
        if (!print_usage("idle", pid)) return fail("The window manager is gone.");
    }
    return 0;
}

// ---- Switching

static void press(CGEventSourceRef source, CGKeyCode key, BOOL down, CGEventFlags flags) {
    CGEventRef event = CGEventCreateKeyboardEvent(source, key, down);
    if (!event) return; // Then the switch counts as missed.
    CGEventSetFlags(event, flags);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

/// Where the test windows are, as "PID,X,Y,WIDTH,HEIGHT" with a space between them.
static NSString *window_frames(NSSet<NSNumber *> *pids) {
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    NSMutableArray<NSString *> *frames = [NSMutableArray array];
    for (NSDictionary *window in list) {
        NSNumber *pid = window[(id)kCGWindowOwnerPID];
        if (![pids containsObject:pid] || [window[(id)kCGWindowLayer] intValue] != 0) continue;
        CGRect frame;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame)) continue;
        [frames
            addObject:[NSString stringWithFormat:@"%d,%.0f,%.0f,%.0f,%.0f", pid.intValue, frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]];
    }
    // The order from front to back changes with the focus, which is no movement.
    return [[frames sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

static int run_series(pid_t manager, int warm_up, int switches, NSSet<NSNumber *> *pids) {
    if (!CGPreflightPostEventAccess()) return fail("This shell may not press keys. It needs Accessibility.");
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if (!source) return fail("Cannot press keys.");
    NSScreen *screen = NSScreen.screens.firstObject;
    NSRect visible = screen.visibleFrame;
    // The part of the display that windows can use, counted down from its top like window positions.
    printf("area %.0f %.0f %.0f %.0f\n", NSMinX(visible), NSMaxY(screen.frame) - NSMaxY(visible), NSWidth(visible), NSHeight(visible));
    BOOL alive = YES;
    for (int i = 0; i < warm_up + switches && alive; i++) {
        if (i == warm_up) alive = print_usage("before", manager);
        BOOL second = i % 2 == 0;
        printf("%s %d\n", i < warm_up ? "warm-up" : "switch", second ? 2 : 1);
        printf("frames %.3f %s\n", now_ms(), window_frames(pids).UTF8String);
        CGKeyCode key = second ? kVK_ANSI_2 : kVK_ANSI_1;
        press(source, kVK_Option, YES, kCGEventFlagMaskAlternate);
        double pressed = now_ms();
        press(source, key, YES, kCGEventFlagMaskAlternate);
        press(source, key, NO, kCGEventFlagMaskAlternate);
        press(source, kVK_Option, NO, 0);
        printf("press %.3f\n", pressed);
        // Not the same pause each time, so that the presses do not fall in step with the display.
        usleep((useconds_t)(700 + i * 37 % 100) * 1000);
        printf("frames %.3f %s\n", now_ms(), window_frames(pids).UTF8String);
    }
    CFRelease(source);
    return alive && print_usage("after", manager) ? 0 : fail("The window manager is gone.");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? @(argv[1]) : @"";
        if ([mode isEqualToString:@"window"] && argc == 4) return show_window(@(argv[2]), (uint32_t)strtoul(argv[3], NULL, 16));
        if ([mode isEqualToString:@"clock"] && argc == 2) return check_clock();
        if ([mode isEqualToString:@"idle"] && argc == 5) return watch_idle(atoi(argv[2]), atoi(argv[3]), atoi(argv[4]));
        if ([mode isEqualToString:@"series"] && argc > 5) {
            NSMutableSet<NSNumber *> *pids = [NSMutableSet set];
            for (int i = 5; i < argc; i++) [pids addObject:@(atoi(argv[i]))];
            return run_series(atoi(argv[2]), atoi(argv[3]), atoi(argv[4]), pids);
        }
        return fail("See the top of check/compare.m.");
    }
}
