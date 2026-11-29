// Reads the Mac's system Now Playing (what Control Center shows) through
// MediaRemote and prints it as JSON lines on stdout, for Lunalyr's
// SystemNowPlayingReader.swift: AirPlay from an iPhone or iPad (reported by
// Control Center, the AirPlay receiver), and any other app that reports
// what it plays.
//
// It is loaded into /usr/bin/perl the same way as the queue helper
// (LunalyrQueue.m explains why), with the entry `lunalyr_nowplaying_watch`.
// It reads, and does one thing more: a "pause" line on stdin pauses what
// plays (Karaoke stops at the end of each song). Nothing here plays, skips
// or seeks.
//
// Output, one JSON object per line, flushed after each:
//   {"type":"ready","v":1}
//   {"type":"nowplaying","v":1,"client":…,"parent":…,"name":…,"pid":…,
//    "playing":true,"title":…,"artist":…,"album":…,"duration":…,
//    "elapsed":…,"rate":…,"timestamp":…,"id":…,"art":"<key>"}
//     client/parent: the reporting app's bundle ID and, for a helper
//     process (a browser's media process), its app's; name: its display
//     name; timestamp: Unix seconds at which `elapsed` was true; art: a
//     key that changes with the cover, when there is one.
//   {"type":"artwork","v":1,"key":…,"data":"<base64>"}  once per new cover
//   {"type":"none","v":1}  nothing reports a song
//   {"type":"error","code":"…"}
// A nowplaying line is a whole snapshot, printed only when it differs from
// the last.
//
// It asks again whenever MediaRemote announces a change (the playing app,
// its state, or its song), when any other line arrives on stdin, and once a minute
// in case an announcement is missed. It exits when stdin closes, so it
// never outlives Lunalyr.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef void (*NPGetInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*NPGetBool)(dispatch_queue_t, void (^)(Boolean));
typedef void (*NPGetPID)(dispatch_queue_t, void (^)(int));
typedef void (*NPGetClient)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*NPClientString)(id);
typedef void (*NPRegister)(dispatch_queue_t);
typedef Boolean (*NPSendCommand)(int, CFDictionaryRef);

/// MediaRemote's command number for Pause (kMRPause).
static const int NPPauseCommand = 1;

static const double NPSafetySeconds = 60;
static const double NPAnswerSeconds = 6;
/// Covers larger than this are not sent (the reader drops longer lines).
static const NSUInteger NPLargestArtwork = 600000;

static struct {
    void *handle;
    NPGetInfo info;
    NPGetBool isPlaying;
    NPGetPID pid;
    NPGetClient client;
    NPClientString bundle, parent, name;
    NPRegister registerNotifications;
    NPSendCommand sendCommand;
} NP;

static NSString *NPLast;
static NSString *NPLastArt;
static BOOL NPAsking, NPAskAgain;

static void NPEmit(NSDictionary *object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    if (!data) return;
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static BOOL NPLoad(void) {
    if (NP.handle) return YES;
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) return NO;
    NP.handle = h;
    NP.info = (NPGetInfo)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    NP.isPlaying = (NPGetBool)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    NP.pid = (NPGetPID)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationPID");
    NP.client = (NPGetClient)dlsym(h, "MRMediaRemoteGetNowPlayingClient");
    NP.bundle = (NPClientString)dlsym(h, "MRNowPlayingClientGetBundleIdentifier");
    NP.parent = (NPClientString)dlsym(h, "MRNowPlayingClientGetParentAppBundleIdentifier");
    NP.name = (NPClientString)dlsym(h, "MRNowPlayingClientGetDisplayName");
    NP.registerNotifications = (NPRegister)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    NP.sendCommand = (NPSendCommand)dlsym(h, "MRMediaRemoteSendCommand");
    return NP.info != NULL;
}

static NSString *NPConstant(const char *symbol) {
    CFStringRef *value = NP.handle ? (CFStringRef *)dlsym(NP.handle, symbol) : NULL;
    return value && *value ? (__bridge NSString *)*value : @(symbol);
}

static NSString *NPText(id value) {
    return [value isKindOfClass:NSString.class] && [(NSString *)value length] > 0 ? value : nil;
}

static NSNumber *NPNumber(id value) {
    if (![value isKindOfClass:NSNumber.class]) return nil;
    double number = [(NSNumber *)value doubleValue];
    return isfinite(number) ? @(number) : nil;
}

/// The info dictionary's own key for `suffix`.
static id NPValue(NSDictionary *info, NSString *suffix) {
    return info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:suffix]];
}

/// Asks MediaRemote for the playing app, its state and its song; `done`
/// runs once, on the main queue.
static void NPAsk(void (^done)(NSDictionary *line, NSData *artwork)) {
    __block NSDictionary *info = nil;
    __block BOOL playing = NO, knowsPlaying = NO;
    __block int pid = -1;
    __block NSString *bundle = nil, *parent = nil, *name = nil;
    __block BOOL finished = NO;
    __block int waiting = 1;
    void (^finish)(void) = ^{
        if (finished) return;
        finished = YES;
        NSString *title = NPText(NPValue(info, @"Title"));
        if (!info || !title) {
            done(@{@"type": @"none", @"v": @1}, nil);
            return;
        }
        NSMutableDictionary *line = [@{@"type": @"nowplaying", @"v": @1, @"title": title} mutableCopy];
        NSString *artist = NPText(NPValue(info, @"Artist"));
        NSString *album = NPText(NPValue(info, @"Album"));
        if (artist) line[@"artist"] = artist;
        if (album) line[@"album"] = album;
        NSNumber *duration = NPNumber(NPValue(info, @"Duration"));
        NSNumber *elapsed = NPNumber(NPValue(info, @"ElapsedTime"));
        NSNumber *rate = NPNumber(NPValue(info, @"PlaybackRate"));
        if (duration) line[@"duration"] = duration;
        if (elapsed) line[@"elapsed"] = elapsed;
        if (rate) line[@"rate"] = rate;
        id timestamp = NPValue(info, @"Timestamp");
        if ([timestamp isKindOfClass:NSDate.class]) line[@"timestamp"] = @([(NSDate *)timestamp timeIntervalSince1970]);
        id identifier = NPValue(info, @"UniqueIdentifier") ?: NPValue(info, @"ContentItemIdentifier");
        if ([identifier isKindOfClass:NSNumber.class]) identifier = [(NSNumber *)identifier stringValue];
        if (NPText(identifier)) line[@"id"] = identifier;
        // Without the app's own answer, a moving clock says it plays.
        line[@"playing"] = (knowsPlaying ? playing : rate.doubleValue > 0) ? @YES : @NO;
        if (bundle) line[@"client"] = bundle;
        if (parent) line[@"parent"] = parent;
        if (name) line[@"name"] = name;
        if (pid > 0) line[@"pid"] = @(pid);
        NSData *artwork = NPValue(info, @"ArtworkData");
        if (![artwork isKindOfClass:NSData.class] || artwork.length == 0 || artwork.length > NPLargestArtwork) artwork = nil;
        if (artwork) {
            NSString *identifier = NPText(NPValue(info, @"ArtworkIdentifier"));
            line[@"art"] = identifier ?: [NSString stringWithFormat:@"%lu-%lu", (unsigned long)artwork.length,
                                          (unsigned long)[artwork hash]];
        }
        done(line, artwork);
    };
    void (^one)(void) = ^{ if (--waiting == 0) finish(); };
    dispatch_queue_t main = dispatch_get_main_queue();
    if (NP.isPlaying) {
        waiting++;
        NP.isPlaying(main, ^(Boolean value) { playing = value != 0; knowsPlaying = YES; one(); });
    }
    if (NP.pid) {
        waiting++;
        NP.pid(main, ^(int value) { pid = value; one(); });
    }
    if (NP.client) {
        waiting++;
        NP.client(main, ^(id client) {
            if (client) {
                if (NP.bundle) bundle = NPText((__bridge NSString *)NP.bundle(client));
                if (NP.parent) parent = NPText((__bridge NSString *)NP.parent(client));
                if (NP.name) name = NPText((__bridge NSString *)NP.name(client));
            }
            one();
        });
    }
    NP.info(main, ^(CFDictionaryRef raw) {
        info = raw ? [(__bridge NSDictionary *)raw copy] : nil;
        one();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NPAnswerSeconds * NSEC_PER_SEC)), main, ^{
        if (!finished && !info) {
            finished = YES;
            done(@{@"type": @"error", @"code": @"timeout"}, nil);
        } else {
            finish();
        }
    });
}

static void NPRefresh(void) {
    if (NPAsking) {
        NPAskAgain = YES;
        return;
    }
    NPAsking = YES;
    NPAsk(^(NSDictionary *line, NSData *artwork) {
        NSString *art = line[@"art"];
        if (artwork && art && ![art isEqualToString:NPLastArt]) {
            NPLastArt = art;
            NPEmit(@{@"type": @"artwork", @"v": @1, @"key": art, @"data": [artwork base64EncodedStringWithOptions:0]});
        }
        NSData *data = [NSJSONSerialization dataWithJSONObject:line options:NSJSONWritingSortedKeys error:nil];
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (text && ![text isEqualToString:NPLast]) {
            NPLast = text;
            NPEmit(line);
        }
        NPAsking = NO;
        if (NPAskAgain) {
            NPAskAgain = NO;
            NPRefresh();
        }
    });
}

/// Coalesces bursts of announcements into one request.
static void NPSoon(void) {
    static BOOL scheduled = NO;
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        scheduled = NO;
        NPRefresh();
    });
}

/// Perl XSUB: runs until stdin closes.
void lunalyr_nowplaying_watch(void *perl, void *cv) {
    (void)perl; (void)cv;
    @autoreleasepool {
        if (!NPLoad()) {
            NPEmit(@{@"type": @"error", @"code": @"symbols"});
            return;
        }
        NPEmit(@{@"type": @"ready", @"v": @1});
        if (NP.registerNotifications) NP.registerNotifications(dispatch_get_main_queue());
        for (NSString *name in @[NPConstant("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
                                 NPConstant("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"),
                                 NPConstant("kMRMediaRemoteNowPlayingApplicationDidChangeNotification"),
                                 NPConstant("kMRMediaRemoteNowPlayingApplicationClientStateDidChange"),
                                 NPConstant("kMRMediaRemoteNowPlayingPlayerDidChange")]) {
            [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil
                                                          usingBlock:^(NSNotification *note) {
                (void)note;
                dispatch_async(dispatch_get_main_queue(), ^{ NPSoon(); });
            }];
        }
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NPSafetySeconds * NSEC_PER_SEC)),
                                  (uint64_t)(NPSafetySeconds * NSEC_PER_SEC), 5 * NSEC_PER_SEC);
        dispatch_source_set_event_handler(timer, ^{ NPRefresh(); });
        dispatch_resume(timer);
        [NSThread detachNewThreadWithBlock:^{
            char buffer[256];
            while (fgets(buffer, sizeof buffer, stdin)) {
                BOOL pause = strncmp(buffer, "pause", 5) == 0;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (pause && NP.sendCommand) NP.sendCommand(NPPauseCommand, NULL);
                    NPSoon();
                });
            }
            fflush(stdout);
            _exit(0);
        }];
        NPRefresh();
        for (;;) {
            @autoreleasepool {
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 60, false);
            }
        }
    }
}
