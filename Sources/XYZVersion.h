#ifndef XYZVersion_h
#define XYZVersion_h

// CI generates XYZBuildVersion.h on every build:
//   v<Sources/XYZBaseVersion.txt>.<commits since tag base-<base> + 1>
// The minor number resets whenever the game base package is migrated (tag the
// base-migration commit base-<base>, e.g. base-41.0). Local builds fall back to
// a fixed string.
#if __has_include("XYZBuildVersion.h")
#import "XYZBuildVersion.h"
#else
#define kOXVersionString @"v41.0.0"
#endif

#endif /* XYZVersion_h */