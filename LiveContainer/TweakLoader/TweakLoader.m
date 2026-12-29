#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#import "../LiveContainer/utils.h"

static NSString *loadTweakAtURL(NSURL *url) {
    NSString *tweakPath = url.path;
    NSString *tweak = tweakPath.lastPathComponent;
    if (![tweakPath hasSuffix:@".dylib"] && ![tweakPath hasSuffix:@".framework"]) {
        return nil;
    }
    if ([tweakPath hasSuffix:@".framework"]) {
        NSURL* infoPlistURL = [url URLByAppendingPathComponent:@"Info.plist"];
        NSDictionary* infoDict = [NSDictionary dictionaryWithContentsOfURL:infoPlistURL];
        NSString* binary = infoDict[@"CFBundleExecutable"];
        if (![binary isKindOfClass:NSString.class] || !binary.length || ![binary isEqualToString:binary.lastPathComponent] || [binary hasPrefix:@"."]) {
            return [NSString stringWithFormat:@"Unable to load %@: Unable to read Info.Plist", tweak];
        }
        tweakPath = [[url URLByAppendingPathComponent:binary] path];
        if (![[NSFileManager.defaultManager attributesOfItemAtPath:tweakPath error:nil].fileType isEqualToString:NSFileTypeRegular]) {
            return [NSString stringWithFormat:@"Missing executable in %@", tweak];
        }
    }
    
    void *handle = dlopen(tweakPath.UTF8String, RTLD_LAZY | RTLD_GLOBAL);
    const char *error = dlerror();
    if (handle) {
        NSLog(@"Loaded tweak %@", tweak);
        return nil;
    } else if (error) {
        NSLog(@"Error: %s", error);
        return @(error);
    } else {
        NSLog(@"Error: dlopen(%@): Unknown error because dlerror() returns NULL", tweak);
        return [NSString stringWithFormat:@"dlopen(%@): unknown error, handle is NULL", tweakPath];
    }
}

// The root, global and UIAddOns directories are flat. Only per-app folders
// support subdirectories. Never follow a symlink into another module directory.
static void collectTweaks(NSURL *folder, BOOL recursive, NSMutableArray<NSURL *> *items,
                          NSMutableSet<NSString *> *seen) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![[fm attributesOfItemAtPath:folder.path error:nil].fileType isEqualToString:NSFileTypeDirectory]) return;
    NSArray<NSURL *> *urls = [fm contentsOfDirectoryAtURL:folder includingPropertiesForKeys:@[NSURLFileResourceTypeKey]
                                                  options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    for (NSURL *url in urls) {
        NSString *name = url.lastPathComponent;
        if ([name hasSuffix:@".disabled"] || [name isEqualToString:@"TweakLoader.dylib"]) continue;
        NSString *type = nil;
        [url getResourceValue:&type forKey:NSURLFileResourceTypeKey error:nil];
        if ([type isEqualToString:NSURLFileResourceTypeDirectory]) {
            if (![name hasSuffix:@".framework"]) {
                if (recursive) collectTweaks(url, YES, items, seen);
                continue;
            }
        } else if (![type isEqualToString:NSURLFileResourceTypeRegular] || ![name hasSuffix:@".dylib"]) {
            continue;
        }
        if ([seen containsObject:name]) continue;
        [seen addObject:name];
        [items addObject:url];
    }
}

static void showDlerrAlert(NSString *error) {
    UIWindow *window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Failed to load tweaks" message:error preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction* okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction * action) {
        window.windowScene = nil;
    }];
    [alert addAction:okAction];
    UIAlertAction* cancelAction = [UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleCancel handler:^(UIAlertAction * action) {
        UIPasteboard.generalPasteboard.string = error;
        window.windowScene = nil;
    }];
    [alert addAction:cancelAction];
    window.rootViewController = [UIViewController new];
    window.windowLevel = 1000;
    window.windowScene = (id)UIApplication.sharedApplication.connectedScenes.anyObject;
    [window makeKeyAndVisible];
    [window.rootViewController presentViewController:alert animated:YES completion:nil];
    objc_setAssociatedObject(alert, @"window", window, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

 __attribute__((constructor))
static void TweakLoaderConstructor(void) {
    const char *tweakFolderC = getenv("LC_TWEAKS_FOLDER_ROOT");
    if (!tweakFolderC) tweakFolderC = getenv("LC_GLOBAL_TWEAKS_FOLDER");
    if (!tweakFolderC || !*tweakFolderC) return;
    NSURL *root = [NSURL fileURLWithPath:@(tweakFolderC) isDirectory:YES];
    unsetenv("LC_TWEAKS_FOLDER_ROOT");
    unsetenv("LC_GLOBAL_TWEAKS_FOLDER");
    const char *mode = getenv("LC_HOST_TWEAK_MODE");
    BOOL host = mode != NULL;
    BOOL selfEnabled = host && (!strcmp(mode, "self") || !strcmp(mode, "both"));
    BOOL addOns = host && (!strcmp(mode, "addons") || !strcmp(mode, "both"));
    unsetenv("LC_HOST_TWEAK_MODE");
    NSDictionary *guest = NSUserDefaults.guestAppInfo;
    if ([guest[@"dontInjectTweakLoader"] boolValue]) return;

    NSMutableArray *errors = [NSMutableArray new];
    NSMutableArray<NSURL *> *tweaks = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    if (host) {
        // The built-in copies have their own enable switches and initialization.
        for (NSString *name in @[@"LCModHub.dylib", @"LCAnimeTheme.dylib", @"LCQuickSwitcher.dylib", @"LCSourceManagerAddOn.dylib"]) {
            NSString *path = [NSUserDefaults.lcMainBundle.privateFrameworksPath stringByAppendingPathComponent:name];
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) [seen addObject:name];
        }
    }
    // A selected app's own copy wins by name. Load it after the other
    // globals so dependencies from those directories are already available.
    NSMutableArray<NSURL *> *appTweaks = [NSMutableArray array];
    NSString *selected = guest[@"LCTweakFolder"];
    if (!host && [selected isKindOfClass:NSString.class] && selected.length &&
        [selected isEqualToString:selected.lastPathComponent] && ![selected hasPrefix:@"."] &&
        ![selected hasSuffix:@".disabled"] && ![selected hasSuffix:@".framework"] &&
        ![selected.lowercaseString isEqualToString:@"uiaddons"] && ![selected isEqualToString:@"global"]) {
        collectTweaks([root URLByAppendingPathComponent:selected], YES, appTweaks, seen);
    }
    if (addOns) collectTweaks([root URLByAppendingPathComponent:@"UIAddOns"], NO, tweaks, seen);
    if (!host || selfEnabled) {
        collectTweaks([root URLByAppendingPathComponent:@"global"], NO, tweaks, seen);
        // The LC module picker and older releases install global modules here.
        if (host || (!NSUserDefaults.isSideStore && !NSUserDefaults.isStikDebug)) {
            collectTweaks(root, NO, tweaks, seen);
        }
    }
    [tweaks addObjectsFromArray:appTweaks];
    if (!tweaks.count) return;

    // Load CydiaSubstrate
    const char *lcMainBundlePath;
    if(NSUserDefaults.isLiveProcess) {
        lcMainBundlePath = NSUserDefaults.lcMainBundle.bundlePath.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.fileSystemRepresentation;
    } else {
        lcMainBundlePath = NSUserDefaults.lcMainBundle.bundlePath.fileSystemRepresentation;
    }
    char substratePath[PATH_MAX];
    snprintf(substratePath, sizeof(substratePath), "%s/Frameworks/CydiaSubstrate.framework/CydiaSubstrate", lcMainBundlePath);
    if (!dlopen(substratePath, RTLD_LAZY | RTLD_GLOBAL)) {
        const char *substrateError = dlerror();
        if (substrateError) [errors addObject:@(substrateError)];
    }

    for (NSURL *url in tweaks) {
        NSString *error = loadTweakAtURL(url);
        if (error) [errors addObject:error];
    }

    if (errors.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *error = [errors componentsJoinedByString:@"\n"];
            showDlerrAlert(error);
        });
    }
}
