#pragma once
#import <Foundation/Foundation.h>

// Called on the guest's defaults before SideStore registers isPairingReset=YES.
// Never copy a pairing record across containers or treat it as authenticated.
static BOOL LCRecoverEmbeddedRemotePairing(NSString *home, NSUserDefaults *defaults) {
    if (!home.length || !defaults || [defaults boolForKey:@"isPairingReset"]) return NO;
    NSString *preferred = [defaults stringForKey:@"preferredPairingProtocol"];
    NSString *active = [defaults stringForKey:@"activePairingProtocol"];
    NSString *rp = @"rppairing";
    if (preferred.length && ![preferred isEqualToString:rp]) return NO;
    if ([active isEqualToString:rp] && [defaults objectForKey:@"isPairingReset"]) return NO;

    NSString *docs = [home stringByAppendingPathComponent:@"Documents"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (!preferred.length && ![active isEqualToString:rp] &&
        [fm fileExistsAtPath:[docs stringByAppendingPathComponent:@"PairingFile_Lockdown.plist"]]) return NO;
    NSString *path = [docs stringByAppendingPathComponent:@"PairingFile_RemoteRP.plist"];
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (![attrs.fileType isEqualToString:NSFileTypeRegular] || !attrs.fileSize || attrs.fileSize > 1024 * 1024) return NO;
    NSDictionary *record = [NSDictionary dictionaryWithContentsOfFile:path];
    id identifier = record[@"identifier"];
    if (![identifier isKindOfClass:NSString.class] ||
        ![identifier stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return NO;
    for (NSString *key in @[@"private_key", @"public_key"]) {
        id value = record[key];
        if (![value isKindOfClass:NSData.class] || ![value length]) return NO;
    }
    [defaults setObject:rp forKey:@"activePairingProtocol"];
    [defaults setBool:NO forKey:@"isPairingReset"];
    return YES;
}
