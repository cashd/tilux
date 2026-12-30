// Crash and freeze reports, for people who turned them on. macOS notices the problem and hands Tilux its
// diagnostics the next time it runs. Tilux sends them to its site, together with a proof from Apple's App Attest that they
// come from an unchanged Tilux on a real Mac. `site/src/attest.ts` checks that proof.
//
// Nothing waits on disk before it is sent, because the proof would then also cover what someone else wrote there.
// The frameworks load only when they are needed, so they cost no memory while reports are off.

#include "ui.h"
#import <CommonCrypto/CommonDigest.h>
#import <DeviceCheck/DeviceCheck.h>
#import <MetricKit/MetricKit.h>
#include <dlfcn.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *const Address = @"https://tilux.cashd.dev/reports";
/// When the person turned reports on. Not in the config file, because people copy that to other Macs.
static NSString *const Since = @"SendReportsSince";
/// Each wait is twice as long as the one before, about 10 hours in all.
enum { Tries = 6, FirstWait = 10 * 60, MostAtOnce = 5 };

/// Blood handles crashes to print where they happened, and only then passes them on. Without that macOS sees the crash
/// itself, not the handler.
void tl_reports_leave_to_macos(void) {
    int crashes[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP, SIGABRT};
    for (size_t i = 0; i < sizeof crashes / sizeof *crashes; i++) signal(crashes[i], SIG_DFL);
}

/// Blood ends a broken program with this call, which looks like a normal end to macOS. As an abort it gets a crash
/// report, with the broken function still on the stack.
__attribute__((noreturn)) void _exit(int status) {
    if (status == 101) {
        tl_reports_leave_to_macos();
        abort();
    }
    _Exit(status);
}

static Class class_in(NSString *framework, NSString *name) {
    NSString *path = [NSString stringWithFormat:@"/System/Library/Frameworks/%@.framework/%@", framework, framework];
    dlopen(path.fileSystemRepresentation, RTLD_LAZY);
    return NSClassFromString(name);
}

/// Nothing where Tilux cannot prove who it is: before macOS 27, and in a build without Apple's provisioning profile.
/// macOS calls the service supported there too, and then refuses to make a key.
static DCAppAttestService *attester(void) {
    NSURL *profile = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/embedded.provisionprofile"];
    if (![profile checkResourceIsReachableAndReturnError:nil]) return nil;
    if (@available(macOS 27.0, *)) {
        DCAppAttestService *service = [class_in(@"DeviceCheck", @"DCAppAttestService") sharedService];
        return [service isSupported] ? service : nil;
    }
    return nil;
}

static NSDate *since(void) {
    NSDate *date = [NSUserDefaults.standardUserDefaults objectForKey:Since];
    return [date isKindOfClass:NSDate.class] ? date : nil;
}

// ---- Sending

static void send_report(NSMutableDictionary *report, int64_t wait);

static void try_later(NSMutableDictionary *report, int64_t wait) {
    if (wait >= (int64_t)FirstWait << Tries) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{ send_report(report, wait * 2); });
}

static void post(NSString *text, NSData *attestation, void (^done)(BOOL again)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:Address]];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *envelope = @{@"attestation": [attestation base64EncodedStringWithOptions:0], @"report": text};
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:envelope options:0 error:nil];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        (void)data;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        // A refusal stays one.
        done(error || status >= 500);
    }] resume];
    [session finishTasksAndInvalidate];
}

/// Makes a new key for each report. That ties the proof to these exact words, and the site has to remember nothing.
static void send_report(NSMutableDictionary *report, int64_t wait) {
    DCAppAttestService *service = attester();
    if (!since() || !service) return;
    report[@"sent"] = [[NSISO8601DateFormatter new] stringFromDate:NSDate.date];
    NSData *words = [NSJSONSerialization dataWithJSONObject:report options:0 error:nil];
    if (!words) return;
    NSString *text = [[NSString alloc] initWithData:words encoding:NSUTF8StringEncoding];
    NSMutableData *hash = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(words.bytes, (CC_LONG)words.length, hash.mutableBytes);
    void (^again)(void) = ^{ dispatch_async(dispatch_get_main_queue(), ^{ try_later(report, wait); }); };
    [service generateKeyWithCompletionHandler:^(NSString *key, NSError *no_key) {
        if (no_key || !key) {
            again();
            return;
        }
        [service attestKey:key clientDataHash:hash completionHandler:^(NSData *attestation, NSError *no_proof) {
            if (no_proof || !attestation) {
                again();
                return;
            }
            post(text, attestation, ^(BOOL failed) {
                if (failed) again();
            });
        }];
    }];
}

// ---- What a report holds

/// The stack of the thread that had the problem: names of libraries and places in them.
static NSArray *stacks(MXCallStackTree *tree) {
    NSDictionary *all = [NSJSONSerialization JSONObjectWithData:[tree JSONRepresentation] options:0 error:nil];
    NSArray *list = [all isKindOfClass:NSDictionary.class] ? all[@"callStacks"] : nil;
    if (![list isKindOfClass:NSArray.class]) return @[];
    NSArray *broken = [list filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *stack, NSDictionary *bindings) {
        (void)bindings;
        return [stack[@"threadAttributed"] boolValue];
    }]];
    return broken.count ? broken : [list subarrayWithRange:NSMakeRange(0, MIN(list.count, 1u))];
}

static NSMutableDictionary *report_of(MXDiagnostic *diagnostic, NSString *kind, NSDictionary *facts, MXCallStackTree *tree) {
    return [@{
        @"kind": kind,
        @"version": diagnostic.applicationVersion ?: @"",
        @"macos": diagnostic.metaData.osVersion ?: @"",
        @"mac": diagnostic.metaData.deviceType ?: @"",
        @"facts": facts,
        @"stacks": stacks(tree),
    } mutableCopy];
}

static NSMutableDictionary *crash_report(MXCrashDiagnostic *crash) {
    NSMutableDictionary *facts = [NSMutableDictionary new];
    facts[@"signal"] = crash.signal.stringValue;
    facts[@"exception"] = crash.exceptionType.stringValue;
    facts[@"code"] = crash.exceptionCode.stringValue;
    // A path could have the person's name in it.
    facts[@"ended by"] = [crash.terminationReason stringByReplacingOccurrencesOfString:NSHomeDirectory() withString:@"~"];
    facts[@"error"] = crash.exceptionReason.exceptionName;
    // Without the values that were filled in, which could be the title of a window.
    facts[@"message"] = crash.exceptionReason.formatString;
    return report_of(crash, @"crash", facts, crash.callStackTree);
}

static NSMutableDictionary *hang_report(MXHangDiagnostic *hang) {
    double seconds = [hang.hangDuration measurementByConvertingToUnit:NSUnitDuration.seconds].doubleValue;
    return report_of(hang, @"hang", @{@"seconds": [NSString stringWithFormat:@"%.1f", seconds]}, hang.callStackTree);
}

@interface TlReporter : NSObject <MXMetricManagerSubscriber>
@end
@implementation TlReporter
- (void)didReceiveDiagnosticPayloads:(NSArray<MXDiagnosticPayload *> *)payloads {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDate *start = since();
        NSMutableArray<NSMutableDictionary *> *reports = [NSMutableArray new];
        for (MXDiagnosticPayload *payload in payloads) {
            // Nobody agreed to share what happened before.
            if (!start || [payload.timeStampEnd compare:start] == NSOrderedAscending) continue;
            for (MXCrashDiagnostic *crash in payload.crashDiagnostics) [reports addObject:crash_report(crash)];
            for (MXHangDiagnostic *hang in payload.hangDiagnostics) [reports addObject:hang_report(hang)];
        }
        for (NSUInteger i = 0; i < MIN(reports.count, (NSUInteger)MostAtOnce); i++) send_report(reports[i], FirstWait);
    });
}
@end

// ---- On and off

static void subscribe(BOOL on) {
    static TlReporter *reporter;
    if (on == (reporter != nil)) return;
    MXMetricManager *manager = [class_in(@"MetricKit", @"MXMetricManager") sharedManager];
    if (on) {
        reporter = [TlReporter new];
        [manager addSubscriber:reporter];
    } else {
        [manager removeSubscriber:reporter];
        reporter = nil;
    }
}

void tl_reports_start(void) {
    if (since()) subscribe(YES);
}

NSSwitch *tl_reports_switch(void) {
    if (!attester()) return nil;
    NSSwitch *s = [NSSwitch new];
    s.controlSize = NSControlSizeSmall;
    s.state = since() ? NSControlStateValueOn : NSControlStateValueOff;
    [s sizeToFit];
    return on(s, ^(NSSwitch *sender) {
        BOOL want = sender.state == NSControlStateValueOn;
        if (want) [NSUserDefaults.standardUserDefaults setObject:NSDate.date forKey:Since];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:Since];
        subscribe(want);
    });
}

void tl_report_bug(void) {
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *facts = [NSString stringWithFormat:@"\n\nTilux %@, macOS %@", version ?: @"", NSProcessInfo.processInfo.operatingSystemVersionString];
    NSURLComponents *link = [NSURLComponents componentsWithString:@"https://github.com/cashd/tilux/issues/new"];
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"body" value:facts]];
    [NSWorkspace.sharedWorkspace openURL:link.URL];
}
