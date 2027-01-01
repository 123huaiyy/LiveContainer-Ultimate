#import "../LiveContainer/LiveContainer/LCEmbeddedPairing.h"
#include <assert.h>

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc == 3) {
            NSUserDefaults *cold = [[NSUserDefaults alloc] initWithSuiteName:@(argv[1])];
            assert(!LCRecoverEmbeddedRemotePairing(@(argv[2]), cold));
            [cold registerDefaults:@{@"isPairingReset":@YES}];
            assert(![cold boolForKey:@"isPairingReset"]);
            assert([[cold stringForKey:@"activePairingProtocol"] isEqualToString:@"rppairing"]);
            return 0;
        }
        NSString *suite = [@"lc.test." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSString *home = [NSTemporaryDirectory() stringByAppendingPathComponent:suite];
        NSString *docs = [home stringByAppendingPathComponent:@"Documents"];
        NSFileManager *fm = NSFileManager.defaultManager;
        assert([fm createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:nil]);
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSString *file = [docs stringByAppendingPathComponent:@"PairingFile_RemoteRP.plist"];
        NSString *lock = [docs stringByAppendingPathComponent:@"PairingFile_Lockdown.plist"];
        NSString *active = @"activePairingProtocol", *reset = @"isPairingReset";
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        assert([@{@"identifier": @"dummy"} writeToFile:file atomically:YES]);
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        NSData *stub = [NSMutableData dataWithLength:32];
        NSDictionary *sample = @{@"identifier": @"dummy", @"private_key":stub, @"public_key":stub};
        assert([sample writeToFile:file atomically:YES]);
        NSData *before = [NSData dataWithContentsOfFile:file];
        assert(!LCRecoverEmbeddedRemotePairing([home stringByAppendingPathComponent:@"Other"], d));
        assert(LCRecoverEmbeddedRemotePairing(home, d));
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        [d synchronize];
        NSTask *task = [NSTask launchedTaskWithLaunchPath:@(argv[0]) arguments:@[suite, home]];
        [task waitUntilExit];
        assert(task.terminationStatus == 0);
        d = [[NSUserDefaults alloc] initWithSuiteName:suite];
        [d registerDefaults:@{@"isPairingReset":@YES}];
        assert(![d boolForKey:reset] && [[d stringForKey:active] isEqualToString:@"rppairing"]);
        [d removeObjectForKey:active];
        [d setBool:YES forKey:reset];
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        [d setBool:NO forKey:reset];
        [d setObject:@"lockdown" forKey:@"preferredPairingProtocol"];
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        [d removeObjectForKey:@"preferredPairingProtocol"];
        assert([stub writeToFile:lock atomically:YES]);
        assert(!LCRecoverEmbeddedRemotePairing(home, d));
        [d setObject:@"rppairing" forKey:@"preferredPairingProtocol"];
        assert(LCRecoverEmbeddedRemotePairing(home, d));
        assert([before isEqualToData:[NSData dataWithContentsOfFile:file]]);
        [d removePersistentDomainForName:suite];
        [fm removeItemAtPath:home error:nil];
        NSLog(@"Embedded remote pairing preferences passed");
    }
    return 0;
}
