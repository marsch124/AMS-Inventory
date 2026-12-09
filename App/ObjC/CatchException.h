#import <Foundation/Foundation.h>
/// Runs the block; returns the Objective-C exception it threw, or nil. Swift cannot catch these itself
/// (a photo whose bytes iCloud has not brought yet throws one when read — AMS Packing's "crash A").
NSException * _Nullable AMSCatchException(void (NS_NOESCAPE ^ _Nonnull block)(void));
