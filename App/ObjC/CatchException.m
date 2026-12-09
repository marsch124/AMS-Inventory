#import "CatchException.h"
NSException * _Nullable AMSCatchException(void (NS_NOESCAPE ^ _Nonnull block)(void)) {
    @try { block(); } @catch (NSException *e) { return e; }
    return nil;
}
