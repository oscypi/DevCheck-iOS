#import <Foundation/Foundation.h>

#define DCL(key) [[DCLoc shared] stringForKey:(key)]

@interface DCLoc : NSObject
+ (instancetype)shared;
@property (nonatomic, copy) NSString *languageCode; // "en", "pl", "de", "es", "fr", "uk"
- (NSArray<NSDictionary *> *)supportedLanguages; // @{@"code":..., @"name":...}
- (NSString *)stringForKey:(NSString *)key;
@end
