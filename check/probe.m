// Helps scripts/check-switching.sh. It is not part of Tilux.
//
//   Probe window TITLE COLOR                      shows one plain window until it is stopped
//   Probe watch LOG TRACE SWITCHES MEDIAN_MS WORST_MS FIRST_PID OTHER_PID...
//                                                 watches the switches of `tilux --rehearse` and judges them.
//                                                 FIRST_PID owns the window of the first workspace
//
// Watching reads the positions of windows from the WindowServer about once per millisecond. It never
// looks at what is inside a window.
#import <AppKit/AppKit.h>

static double now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }

// ---- A plain window

static int show_window(NSString *title, uint32_t color) {
    NSApplication *app = NSApplication.sharedApplication;
    app.activationPolicy = NSApplicationActivationPolicyRegular;
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSRect frame = NSMakeRect(200, 200, 500, 400);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.restorable = NO;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    window.title = title;
    window.backgroundColor = [NSColor colorWithSRGBRed:(color >> 16) / 255.0 green:(color >> 8 & 0xff) / 255.0 blue:(color & 0xff) / 255.0 alpha:1];
    [window makeKeyAndOrderFront:nil];
    // In case nobody is left to stop it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
    [app run];
    return 0;
}

// ---- Watching

enum { Columns = 32, Rows = 20, Points = Columns * Rows };

/// Which points of the area are under a window.
typedef struct {
    BOOL at[Points];
} Cover;

static void add_cover(Cover *cover, CGRect window, CGRect area) {
    for (int i = 0; i < Points; i++) {
        // The outermost points sit a little inside, because the corners of a window are round.
        CGFloat x = CGRectGetMinX(area) + 14 + (CGRectGetWidth(area) - 28) * (i % Columns) / (Columns - 1);
        CGFloat y = CGRectGetMinY(area) + 14 + (CGRectGetHeight(area) - 28) * (i / Columns) / (Rows - 1);
        if (CGRectContainsPoint(window, CGPointMake(x, y))) cover->at[i] = YES;
    }
}

static double share(const Cover *cover) {
    int count = 0;
    for (int i = 0; i < Points; i++) count += cover->at[i];
    return (double)count / Points;
}

typedef struct {
    double time;
    /// How much of the display is under any probe window, under the window of the first workspace, and under
    /// those of the second.
    double any, first, second;
    CGRect first_frame;
    /// Where every probe window is, as text.
    char frames[200];
} Sample;

/// The part of the main display that windows can use, counted down from its top like window positions.
static CGRect usable_area(void) {
    NSScreen *screen = NSScreen.screens.firstObject;
    NSRect visible = screen.visibleFrame;
    return CGRectMake(NSMinX(visible), NSMaxY(screen.frame) - NSMaxY(visible), NSWidth(visible), NSHeight(visible));
}

static Sample take_sample(pid_t first, NSSet<NSNumber *> *probes, CGRect area) {
    Sample sample = {0};
    Cover any = {0}, one = {0}, two = {0};
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    sample.time = now_ms();
    for (NSDictionary *window in list) {
        NSNumber *pid = window[(id)kCGWindowOwnerPID];
        if (![probes containsObject:pid] || [window[(id)kCGWindowLayer] intValue] != 0) continue;
        CGRect frame;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame)) continue;
        add_cover(&any, frame, area);
        add_cover(pid.intValue == first ? &one : &two, frame, area);
        if (pid.intValue == first) sample.first_frame = frame;
        size_t used = strlen(sample.frames);
        snprintf(sample.frames + used, sizeof sample.frames - used, "  %d: %.0f,%.0f %.0fx%.0f", pid.intValue, frame.origin.x, frame.origin.y, frame.size.width,
            frame.size.height);
    }
    sample.any = share(&any);
    sample.first = share(&one);
    sample.second = share(&two);
    return sample;
}

/// Which workspace fills the display. Both do for a moment while the new windows are there and the old ones
/// have not left yet, and then it is the one that was not there before.
static int shown(Sample s, int before) {
    if (s.first == 1 && s.second == 1) return before == 1 ? 2 : before;
    if (s.first == 1) return 1;
    return s.second == 1 ? 2 : before;
}

/// Reads the times of the last switches from what `tilux --timing` printed.
static NSArray<NSNumber *> *switch_times(NSString *log, NSUInteger count) {
    NSString *text = [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSMutableArray<NSNumber *> *times = [NSMutableArray new];
    NSString *before = nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        int windows, us;
        char name[32];
        if (sscanf(line.UTF8String, "%d windows in %d us, workspace %31s", &windows, &us, name) != 3) continue;
        // Later lines about the same workspace are about focus, not a switch.
        if (before && ![before isEqual:@(name)]) [times addObject:@(us / 1000.0)];
        before = @(name);
    }
    if (times.count > count) [times removeObjectsInRange:NSMakeRange(0, times.count - count)];
    return times;
}

enum { Passed = 0, Failed = 1, Unmeasured = 3 };

static int watch(NSString *log, const char *trace_file, int switches, double median_limit, double worst_limit, pid_t first, NSSet<NSNumber *> *probes) {
    CGRect area = usable_area();
    double began = now_ms(), armed = 0, done = 0, last = 0, longest = 0;
    double steady = 0, bare_since = 0, bare_share = 0, bare_total = 0;
    int side = 0, flips = 0, moved = 0, flashes = 0;
    long samples = 0;
    int left_behind = 0;
    double changed = 0;
    BOOL reported = NO;
    CGRect home = CGRectNull;
    char before[200] = "";
    FILE *trace = fopen(trace_file, "w");
    if (!trace) {
        perror(trace_file);
        return Unmeasured;
    }
    fprintf(trace, "first workspace: %d\n", first);
    while (!done || now_ms() < done + 300) {
        @autoreleasepool {
            Sample s = take_sample(first, probes, area);
            if (strcmp(before, s.frames) != 0) {
                fprintf(trace, "%8.1f ms  switch %2d  covered %3.0f%%  first %3.0f%%  second %3.0f%%%s\n", s.time - began, flips, s.any * 100, s.first * 100,
                    s.second * 100, s.frames);
                fflush(trace);
                strcpy(before, s.frames);
            }
            if (s.time > began + 30000) {
                if (!armed) puts("Could not measure: the test windows never filled the display. Is only one display connected?");
                else printf("Could not measure: saw %d of %d switches in 30 seconds.\n", flips, switches);
                return Unmeasured;
            }
            if (!armed) {
                // Counting starts once the first workspace has been there for a moment.
                if (s.first < 1 || s.second > 0) steady = 0;
                else if (!steady) steady = s.time;
                else if (s.time > steady + 200) armed = last = changed = s.time, side = 1, home = s.first_frame;
                usleep(500);
                continue;
            }
            samples++;
            longest = MAX(longest, s.time - last);
            last = s.time;
            if (s.any < 1) {
                if (!bare_since) bare_since = s.time;
                bare_share = MAX(bare_share, 1 - s.any);
            } else if (bare_since) {
                printf("FLASH: %.0f%% of the display was uncovered for about %.1f ms, at %.0f ms, during switch %d.\n", bare_share * 100, s.time - bare_since,
                    bare_since - began, flips + 1);
                flashes++;
                bare_total += s.time - bare_since;
                bare_since = bare_share = 0;
            }
            int now = shown(s, side);
            if (now != side) {
                side = now;
                changed = s.time;
                reported = NO;
                if (++flips == switches) done = s.time;
            }
            // Windows that stay under the new ones would show on an emptier workspace.
            if (!reported && s.time > changed + 150 && (side == 1 ? s.second : s.first) > 0) {
                printf("LEFT BEHIND: a window of the old workspace was still there 150 ms after switch %d.\n", flips);
                left_behind++;
                reported = YES;
            }
            if (now == 1 && s.second == 0 && !CGRectEqualToRect(s.first_frame, home)) {
                home = s.first_frame;
                moved++;
            }
            usleep(500);
        }
    }
    fclose(trace);
    double spacing = (last - armed) / samples;
    NSArray<NSNumber *> *times = [switch_times(log, (NSUInteger)switches) sortedArrayUsingSelector:@selector(compare:)];
    if ((int)times.count != switches || spacing > 4) {
        printf("Could not measure: %d of %d switch times, one look every %.1f ms (4 at most).\n", (int)times.count, switches, spacing);
        return Unmeasured;
    }
    double median = times[times.count / 2].doubleValue, worst = times.lastObject.doubleValue;
    BOOL slow = median > median_limit || worst > worst_limit;
    printf("%s speed: %d switches, %.1f ms in the middle case (limit %.0f), %.1f ms at worst (limit %.0f)\n", slow ? "FAIL" : "ok  ", switches, median,
        median_limit, worst, worst_limit);
    if (flashes || bare_since) printf("FAIL flash: the desktop showed through %d times, %.1f ms in all\n", flashes + (bare_since > 0), bare_total);
    else printf("ok   flash: the display stayed covered in all %ld looks, one every %.1f ms, %.1f ms apart at most\n", samples, spacing, longest);
    printf("%s place: the window came back to %s\n", moved ? "FAIL" : "ok  ", moved ? "a different place" : "the same place every time");
    if (left_behind) printf("FAIL leave: old windows stayed on screen after %d switches\n", left_behind);
    return slow || flashes || bare_since || moved || left_behind ? Failed : Passed;
}

static int usage(void) {
    fputs("usage: Probe window TITLE COLOR | Probe watch LOG TRACE SWITCHES MEDIAN_MS WORST_MS FIRST_PID OTHER_PID...\n", stderr);
    return 2;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 4 && !strcmp(argv[1], "window")) return show_window(@(argv[2]), (uint32_t)strtoul(argv[3], NULL, 16));
        if (argc < 9 || strcmp(argv[1], "watch") != 0) return usage();
        NSMutableSet<NSNumber *> *probes = [NSMutableSet new];
        for (int i = 7; i < argc; i++) [probes addObject:@(atoi(argv[i]))];
        return watch(@(argv[2]), argv[3], atoi(argv[4]), atof(argv[5]), atof(argv[6]), atoi(argv[7]), probes);
    }
}
