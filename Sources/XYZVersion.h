#ifndef XYZVersion_h
#define XYZVersion_h

// CI generates XYZBuildVersion.h on every build (v40.0.<run_number>), so each
// artifact carries a unique, auto-incrementing version. Local builds fall back
// to a fixed string.
#if __has_include("XYZBuildVersion.h")
#import "XYZBuildVersion.h"
#else
#define kOXVersionString @"v40.0.0"
#endif

#endif /* XYZVersion_h */