#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <zlib.h>

static NSString * const kSHPBundleID = @"com.beeasy.shopee.tw";
static NSString * const kSHPBackendBaseURL = @"http://103.146.231.72:2036/decrypt_proxy.php";
static NSString * const kSHPLoginURL = @"http://103.146.231.72:2036/decrypt_proxy.php/api/login";
static NSString * const kSHPTakeTaskURL = @"http://103.146.231.72:2036/decrypt_proxy.php/api/task";
static NSString * const kSHPSubmitURL = @"http://103.146.231.72:2036/decrypt_proxy.php/api/submit";
static NSString * const kSHPHeartbeatURL = @"http://103.146.231.72:2036/decrypt_proxy.php/api/heartbeat";
static NSString * const kSHPDefaultDispatchID = @"U260721324288";
static NSString * const kSHPSubmitAppVersion = @"vv2";
static NSTimeInterval const kSHPHeartbeatInterval = 30.0;

static NSString * const kSHPDefaultsUsernameKey = @"shp.rebuild.username";
static NSString * const kSHPDefaultsPasswordKey = @"shp.rebuild.password";
static NSString * const kSHPDefaultsTokenKey = @"shp.rebuild.token";
static NSString * const kSHPDefaultsGroupIDKey = @"shp.rebuild.groupID";
static NSString * const kSHPDefaultsApiTypeKey = @"shp.rebuild.apiType";
static NSString * const kSHPDefaultsDeviceIDKey = @"shp.rebuild.deviceID";
static NSString * const kSHPDefaultsRunningKey = @"shp.rebuild.running";
static NSString * const kSHPDefaultsCollapsedKey = @"shp.rebuild.collapsed";
static NSString * const kSHPDefaultsCurrentTaskKey = @"shp.rebuild.currentTask";
static NSString * const kSHPDefaultsSuccessCountKey = @"shp.rebuild.successCount";
static NSString * const kSHPDefaultsPanelWidthKey = @"shp.rebuild.panelWidth";
static NSString * const kSHPDefaultsPanelHeightKey = @"shp.rebuild.panelHeight";
static NSString * const kSHPDefaultsIntervalRangeKey = @"shp.rebuild.intervalRange";
static NSString * const kSHPDefaultsMiniModeKey = @"shp.rebuild.miniMode";
static NSString * const kSHPDefaultsRestEnabledKey = @"shp.rebuild.restEnabled";
static NSString * const kSHPDefaultsRestCountKey = @"shp.rebuild.restCount";
static NSString * const kSHPDefaultsRestMinutesKey = @"shp.rebuild.restMinutes";
static NSString * const kSHPDefaultsLastRestSuccessCountKey = @"shp.rebuild.lastRestSuccessCount";
static NSString * const kSHPDefaultsNoJumpKey = @"shp.rebuild.noJump";
static BOOL const kSHPEnableShopeeSpecificHooks = YES;
static BOOL SHPGenericHooksInstalled = NO;
static BOOL SHPShopeeSpecificHooksInstalled = NO;

static BOOL SHPBundleIDIsSupportedShopee(NSString *bundleID) {
    if (!bundleID.length) {
        return NO;
    }
    NSArray<NSString *> *supportedBundleIDs = @[
        @"com.beeasy.shopee.tw",
        @"com.shopee.tw",
        @"com.shopee.shopeetw",
        @"com.shopee.shopee.tw"
    ];
    for (NSString *candidate in supportedBundleIDs) {
        if ([bundleID caseInsensitiveCompare:candidate] == NSOrderedSame) {
            return YES;
        }
    }
    NSString *lower = bundleID.lowercaseString ?: @"";
    return [lower containsString:@"shopee"] && ([lower containsString:@".tw"] || [lower hasSuffix:@"tw"] || [lower containsString:@"taiwan"]);
}

static NSMutableDictionary<NSString *, NSValue *> *SHPOriginalDidReceiveDataIMPMap;
static NSMutableDictionary<NSString *, NSValue *> *SHPOriginalDidCompleteIMPMap;
static IMP SHPOriginalNSURLSessionDataTaskWithRequestIMP = NULL;
static IMP SHPOriginalNSURLSessionDataTaskWithURLIMP = NULL;
static IMP SHPOriginalNSJSONSerializationJSONObjectWithDataIMP = NULL;
static IMP SHPOriginalSessionWithConfigDelegateIMP = NULL;
static void SHPInstallShopeeSpecificHooks(void);
static NSURLSession *SHPSessionWithConfigDelegateHook(id self, SEL _cmd, NSURLSessionConfiguration *config, id delegate, NSOperationQueue *queue);
static NSDictionary *SHPDictionaryValue(id object);
static NSString *SHPStringValue(id object);
static NSString *SHPJSONStringFromObject(id object);
static BOOL SHPIsReplayUsefulHTTPHeader(NSString *key);

static NSString *SHPStringFromMaskedBytes(const unsigned char *bytes, NSUInteger length, unsigned char mask) {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    unsigned char *decoded = (unsigned char *)data.mutableBytes;
    for (NSUInteger index = 0; index < length; index++) {
        decoded[index] = bytes[index] ^ mask;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

static NSString *SHPPreferencesDomain(void) {
    static NSString *domain;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        static const unsigned char bytes[] = {
            0x39, 0x35, 0x37, 0x74, 0x3B, 0x30, 0x33, 0x3F,
            0x74, 0x37, 0x35, 0x38, 0x33, 0x36, 0x3F
        };
        domain = SHPStringFromMaskedBytes(bytes, sizeof(bytes), 0x5A);
    });
    return domain;
}

static NSString *SHPClientName(void) {
    static NSString *clientName;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        static const unsigned char bytes[] = {
            0x1B, 0x30, 0x33, 0x3F
        };
        clientName = SHPStringFromMaskedBytes(bytes, sizeof(bytes), 0x5A);
    });
    return clientName;
}

@class SHPPluginController;

static id SHPExistingPluginControllerInstance = nil;

static id SHPExistingPluginController(void) {
    return SHPExistingPluginControllerInstance;
}

static id SHPSharedPluginController(void) {
    Class controllerClass = objc_getClass("SHPPluginController");
    SEL sharedSelector = @selector(shared);
    if (!controllerClass || ![controllerClass respondsToSelector:sharedSelector]) {
        return nil;
    }
    id controller = ((id (*)(id, SEL))objc_msgSend)(controllerClass, sharedSelector);
    if (controller) {
        SHPExistingPluginControllerInstance = controller;
    }
    return controller;
}

static id SHPPreferencesCopyValue(NSString *key) {
    if (!key.length) {
        return nil;
    }
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)SHPPreferencesDomain()));
}

static void SHPPreferencesSetValue(NSString *key, id value) {
    if (!key.length) {
        return;
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, value ? (__bridge CFPropertyListRef)value : NULL, (__bridge CFStringRef)SHPPreferencesDomain());
}

static void SHPPreferencesSynchronize(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)SHPPreferencesDomain());
}

static NSString *SHPStringValue(id value) {
    if (!value || value == [NSNull null]) {
        return nil;
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return text.length ? text : nil;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)value stringValue];
    }
    return nil;
}

static id SHPCallNoArgObject(id target, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!target || !selector || ![target respondsToSelector:selector]) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(target, selector);
}

static Class SHPResolveRuntimeClass(NSArray<NSString *> *candidateNames) {
    for (NSString *candidateName in candidateNames) {
        Class candidateClass = NSClassFromString(candidateName);
        if (candidateClass) {
            return candidateClass;
        }
    }

    int classCount = objc_getClassList(NULL, 0);
    if (classCount <= 0) {
        return Nil;
    }

    Class *classes = (Class *)calloc((size_t)classCount, sizeof(Class));
    if (!classes) {
        return Nil;
    }

    classCount = objc_getClassList(classes, classCount);
    Class matchedClass = Nil;
    for (int index = 0; index < classCount && !matchedClass; index++) {
        NSString *runtimeName = NSStringFromClass(classes[index]);
        if (!runtimeName.length) {
            continue;
        }

        for (NSString *candidateName in candidateNames) {
            if (!candidateName.length) {
                continue;
            }

            if ([runtimeName isEqualToString:candidateName] ||
                [runtimeName hasSuffix:candidateName] ||
                [runtimeName containsString:candidateName]) {
                matchedClass = classes[index];
                break;
            }
        }
    }

    free(classes);
    return matchedClass;
}

static IMP SHPOriginalIMPForClass(NSMutableDictionary<NSString *, NSValue *> *map, Class cls) {
    Class currentClass = cls;
    while (currentClass) {
        NSValue *value = map[NSStringFromClass(currentClass)];
        if (value) {
            return (IMP)[value pointerValue];
        }
        currentClass = class_getSuperclass(currentClass);
    }
    return NULL;
}

static BOOL SHPMethodHasVoidReturnAndObjectArguments(Method method, unsigned int objectArgumentCount) {
    if (!method) {
        return NO;
    }

    unsigned int totalArgs = method_getNumberOfArguments(method);
    if (totalArgs != objectArgumentCount + 2) {
        return NO;
    }

    char returnType[16] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (returnType[0] != 'v') {
        return NO;
    }

    for (unsigned int index = 2; index < totalArgs; index++) {
        char *argType = method_copyArgumentType(method, index);
        BOOL isObject = argType && argType[0] == '@';
        if (argType) {
            free(argType);
        }
        if (!isObject) {
            return NO;
        }
    }

    return YES;
}

static id SHPFindValueForKeys(id object, NSSet<NSString *> *normalizedKeys) {
    if (!object || object == [NSNull null]) {
        return nil;
    }

    if ([object isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)object;
        for (id rawKey in dict.allKeys) {
            if (![rawKey isKindOfClass:[NSString class]]) {
                continue;
            }

            NSString *key = [(NSString *)rawKey lowercaseString];
            if ([normalizedKeys containsObject:key]) {
                return dict[rawKey];
            }
        }

        for (id value in dict.allValues) {
            id found = SHPFindValueForKeys(value, normalizedKeys);
            if (found) {
                return found;
            }
        }
        return nil;
    }

    if ([object isKindOfClass:[NSArray class]]) {
        for (id value in (NSArray *)object) {
            id found = SHPFindValueForKeys(value, normalizedKeys);
            if (found) {
                return found;
            }
        }
    }

    return nil;
}

static NSString *SHPFindStringForKeys(id object, NSArray<NSString *> *keys) {
    NSMutableSet<NSString *> *normalizedKeys = [NSMutableSet setWithCapacity:keys.count];
    for (NSString *key in keys) {
        [normalizedKeys addObject:key.lowercaseString];
    }
    return SHPStringValue(SHPFindValueForKeys(object, normalizedKeys));
}

static NSDictionary *SHPDictionaryValue(id object) {
    if ([object isKindOfClass:[NSDictionary class]]) {
        return (NSDictionary *)object;
    }
    return nil;
}

static NSString *SHPURLStringFromRequestLikeObject(id object) {
    if (!object || object == [NSNull null]) {
        return nil;
    }

    if ([object isKindOfClass:[NSURL class]]) {
        return ((NSURL *)object).absoluteString;
    }

    if ([object isKindOfClass:[NSURLRequest class]]) {
        return ((NSURLRequest *)object).URL.absoluteString;
    }

    NSString *stringValue = SHPStringValue(object);
    if (stringValue.length && [stringValue containsString:@"http"]) {
        return stringValue;
    }

    NSArray<NSString *> *directSelectors = @[@"originalURL", @"URL", @"url", @"serverURL", @"originalUrl"];
    for (NSString *selectorName in directSelectors) {
        id value = SHPCallNoArgObject(object, selectorName);
        if ([value isKindOfClass:[NSURL class]]) {
            return ((NSURL *)value).absoluteString;
        }
        NSString *directString = SHPStringValue(value);
        if (directString.length && [directString containsString:@"http"]) {
            return directString;
        }
    }

    NSArray<NSString *> *nestedSelectors = @[@"currentRequest", @"request", @"URLRequest", @"originalRequest"];
    for (NSString *selectorName in nestedSelectors) {
        NSString *nestedURL = SHPURLStringFromRequestLikeObject(SHPCallNoArgObject(object, selectorName));
        if (nestedURL.length) {
            return nestedURL;
        }
    }

    return nil;
}

static void SHPDispatchOnMainThread(dispatch_block_t block) {
    if (!block) {
        return;
    }

    if ([NSThread isMainThread]) {
        block();
        return;
    }

    dispatch_async(dispatch_get_main_queue(), block);
}

static NSURLSessionDataTask *SHPNSURLSessionDataTaskWithRequestHook(id self, SEL _cmd, NSURLRequest *request, void (^completionHandler)(NSData *data, NSURLResponse *response, NSError *error)) {
    id controllerForContext = SHPExistingPluginController();
    if (controllerForContext && request) {
        ((void (*)(id, SEL, NSURLRequest *))objc_msgSend)(controllerForContext, @selector(rememberRequestContextFromRequest:), request);
    }

    void (^wrappedHandler)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (completionHandler) {
            completionHandler(data, response, error);
        }
        id controller = SHPExistingPluginController();
        if (controller) {
            ((void (*)(id, SEL, NSURLRequest *))objc_msgSend)(controller, @selector(rememberRequestContextFromRequest:), request);
            ((void (*)(id, SEL, NSData *, NSURLResponse *, NSURLRequest *, NSError *))objc_msgSend)(controller, @selector(inspectResponseData:response:request:error:), data, response, request, error);
        }
    };

    if (SHPOriginalNSURLSessionDataTaskWithRequestIMP) {
        return ((NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *, id))SHPOriginalNSURLSessionDataTaskWithRequestIMP)(self, _cmd, request, wrappedHandler);
    }
    return nil;
}

static NSURLSessionDataTask *SHPNSURLSessionDataTaskWithURLHook(id self, SEL _cmd, NSURL *url, void (^completionHandler)(NSData *data, NSURLResponse *response, NSError *error)) {
    NSURLRequest *request = url ? [NSURLRequest requestWithURL:url] : nil;
    id controllerForContext = SHPExistingPluginController();
    if (controllerForContext && request) {
        ((void (*)(id, SEL, NSURLRequest *))objc_msgSend)(controllerForContext, @selector(rememberRequestContextFromRequest:), request);
    }

    void (^wrappedHandler)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (completionHandler) {
            completionHandler(data, response, error);
        }
        id controller = SHPExistingPluginController();
        if (controller) {
            ((void (*)(id, SEL, NSURLRequest *))objc_msgSend)(controller, @selector(rememberRequestContextFromRequest:), request);
            ((void (*)(id, SEL, NSData *, NSURLResponse *, NSURLRequest *, NSError *))objc_msgSend)(controller, @selector(inspectResponseData:response:request:error:), data, response, request, error);
        }
    };

    if (SHPOriginalNSURLSessionDataTaskWithURLIMP) {
        return ((NSURLSessionDataTask *(*)(id, SEL, NSURL *, id))SHPOriginalNSURLSessionDataTaskWithURLIMP)(self, _cmd, url, wrappedHandler);
    }
    return nil;
}

static id SHPNSJSONSerializationJSONObjectWithDataHook(id self, SEL _cmd, NSData *data, NSJSONReadingOptions options, NSError **error) {
    id object = nil;
    if (SHPOriginalNSJSONSerializationJSONObjectWithDataIMP) {
        object = ((id (*)(id, SEL, NSData *, NSJSONReadingOptions, NSError **))SHPOriginalNSJSONSerializationJSONObjectWithDataIMP)(self, _cmd, data, options, error);
    }
    id controller = SHPExistingPluginController();
    if (controller) {
        ((void (*)(id, SEL, id, NSData *))objc_msgSend)(controller, @selector(inspectParsedJSONObject:rawData:), object, data);
    }
    return object;
}

static NSString *SHPRegexFirstMatch(NSString *text, NSString *pattern, NSInteger captureIndex) {
    if (!text.length || !pattern.length) {
        return nil;
    }

    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:&error];
    if (error || !regex) {
        return nil;
    }

    NSTextCheckingResult *result = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!result || captureIndex >= result.numberOfRanges) {
        return nil;
    }

    NSRange range = [result rangeAtIndex:captureIndex];
    if (range.location == NSNotFound || range.length == 0) {
        return nil;
    }

    return [text substringWithRange:range];
}

static NSDictionary<NSString *, NSString *> *SHPExtractIDsFromString(NSString *text) {
    if (!text.length) {
        return @{};
    }

    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];

    NSURLComponents *components = [NSURLComponents componentsWithString:text];
    NSString *path = components.path ?: @"";
    NSArray<NSString *> *pathParts = [path componentsSeparatedByString:@"/"];
    NSMutableArray<NSString *> *filteredParts = [NSMutableArray array];
    for (NSString *part in pathParts) {
        if (part.length) {
            [filteredParts addObject:part];
        }
    }
    if (filteredParts.count >= 3) {
        NSString *marker = filteredParts[0].lowercaseString;
        if ([marker isEqualToString:@"product"]) {
            NSString *shopCandidate = filteredParts[1];
            NSString *itemCandidate = filteredParts[2];
            if (shopCandidate.length && itemCandidate.length) {
                result[@"shop_id"] = shopCandidate;
                result[@"item_id"] = itemCandidate;
            }
        }
    }

    NSString *shopFromProductURL = SHPRegexFirstMatch(text, @"/product/(\\d+)/(\\d+)", 1);
    NSString *itemFromProductURL = SHPRegexFirstMatch(text, @"/product/(\\d+)/(\\d+)", 2);
    if (shopFromProductURL.length && itemFromProductURL.length) {
        result[@"shop_id"] = shopFromProductURL;
        result[@"item_id"] = itemFromProductURL;
    }

    NSString *shopFromCanonicalURL = SHPRegexFirstMatch(text, @"-i\\.(\\d+)\\.(\\d+)", 1);
    NSString *itemFromCanonicalURL = SHPRegexFirstMatch(text, @"-i\\.(\\d+)\\.(\\d+)", 2);
    if (shopFromCanonicalURL.length && itemFromCanonicalURL.length) {
        result[@"shop_id"] = shopFromCanonicalURL;
        result[@"item_id"] = itemFromCanonicalURL;
    }

    NSString *itemQuery = SHPRegexFirstMatch(text, @"(?:item_id|itemid)=([0-9]+)", 1);
    NSString *shopQuery = SHPRegexFirstMatch(text, @"(?:shop_id|shopid)=([0-9]+)", 1);

    if (itemQuery.length) {
        result[@"item_id"] = itemQuery;
    }
    if (shopQuery.length) {
        result[@"shop_id"] = shopQuery;
    }

    return result.copy;
}

static NSDictionary<NSString *, NSString *> *SHPExtractTrailingPathIDs(NSString *text) {
    if (!text.length) {
        return @{};
    }

    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    if (parts.count < 2) {
        return @{};
    }

    NSString *shopID = SHPStringValue(parts[parts.count - 2]);
    NSString *itemID = SHPStringValue(parts.lastObject);
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    BOOL shopNumeric = shopID.length && [[shopID stringByTrimmingCharactersInSet:digits] length] == 0;
    BOOL itemNumeric = itemID.length && [[itemID stringByTrimmingCharactersInSet:digits] length] == 0;
    if (!shopNumeric || !itemNumeric) {
        return @{};
    }
    return @{@"shop_id": shopID, @"item_id": itemID};
}

static NSString *SHPBuildProductURL(NSString *shopID, NSString *itemID) {
    if (!shopID.length || !itemID.length) {
        return nil;
    }
    return [NSString stringWithFormat:@"https://shopee.tw/product/%@/%@", shopID, itemID];
}

static NSString *SHPBuildPDPURL(NSString *shopID, NSString *itemID) {
    if (!shopID.length || !itemID.length) {
        return nil;
    }
    return [NSString stringWithFormat:@"https://shopee.tw/api/v4/pdp/get_pc?display_model_id=0&item_id=%@&model_selection_logic=3&shop_id=%@&tz_offset_in_minutes=480&detail_level=0", itemID, shopID];
}

static NSString *SHPBuildPDPMobileURL(NSString *shopID, NSString *itemID) {
    if (!shopID.length || !itemID.length) {
        return nil;
    }
    return [NSString stringWithFormat:@"https://shopee.tw/api/v4/pdp/get?itemid=%@&shopid=%@&tz_offset_in_minutes=480", itemID, shopID];
}

static NSDictionary<NSString *, NSString *> *SHPStringHeaderDictionary(id headersObject) {
    if (![headersObject isKindOfClass:[NSDictionary class]]) {
        return @{};
    }

    NSDictionary *headers = (NSDictionary *)headersObject;
    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
    for (id rawKey in headers) {
        NSString *key = SHPStringValue(rawKey);
        NSString *value = SHPStringValue(headers[rawKey]);
        if (key.length && value.length && SHPIsReplayUsefulHTTPHeader(key)) {
            result[key] = value;
        }
    }
    return result.copy;
}

static NSDictionary<NSString *, NSString *> *SHPHTTPHeadersFromRequestLikeObject(id object) {
    if (!object || object == [NSNull null]) {
        return @{};
    }

    if ([object isKindOfClass:[NSURLRequest class]]) {
        return SHPStringHeaderDictionary(((NSURLRequest *)object).allHTTPHeaderFields);
    }

    NSArray<NSString *> *headerSelectors = @[
        @"allHTTPHeaderFields",
        @"HTTPHeaderFields",
        @"headers",
        @"headerFields",
        @"requestHeaders",
        @"allHeaders",
        @"HTTPHeaders"
    ];
    for (NSString *selectorName in headerSelectors) {
        NSDictionary<NSString *, NSString *> *headers = SHPStringHeaderDictionary(SHPCallNoArgObject(object, selectorName));
        if (headers.count) {
            return headers;
        }
    }

    NSArray<NSString *> *nestedSelectors = @[@"currentRequest", @"request", @"URLRequest", @"originalRequest"];
    for (NSString *selectorName in nestedSelectors) {
        NSDictionary<NSString *, NSString *> *headers = SHPHTTPHeadersFromRequestLikeObject(SHPCallNoArgObject(object, selectorName));
        if (headers.count) {
            return headers;
        }
    }

    return @{};
}

static NSString *SHPHeaderValueForKey(NSDictionary<NSString *, NSString *> *headers, NSString *targetKey) {
    if (!headers.count || !targetKey.length) {
        return nil;
    }
    for (NSString *key in headers) {
        if ([key caseInsensitiveCompare:targetKey] == NSOrderedSame) {
            return headers[key];
        }
    }
    return nil;
}

static BOOL SHPHTTPHeaderNameLooksValid(NSString *key) {
    if (!key.length || key.length > 96) {
        return NO;
    }
    static NSCharacterSet *invalidSet;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableCharacterSet *allowed = [NSMutableCharacterSet characterSetWithCharactersInString:@"!#$%&'*+-.^_`|~"];
        [allowed formUnionWithCharacterSet:[NSCharacterSet alphanumericCharacterSet]];
        invalidSet = [[allowed invertedSet] copy];
    });
    return [key rangeOfCharacterFromSet:invalidSet].location == NSNotFound;
}

static BOOL SHPIsReplayUnsafeHTTPHeader(NSString *key) {
    NSString *lower = key.lowercaseString ?: @"";
    if (!lower.length) {
        return YES;
    }
    return [lower isEqualToString:@"host"] ||
           [lower isEqualToString:@"content-length"] ||
           [lower isEqualToString:@"connection"] ||
           [lower isEqualToString:@"proxy-connection"] ||
           [lower isEqualToString:@"upgrade"] ||
           [lower isEqualToString:@"te"] ||
           [lower isEqualToString:@"trailer"] ||
           [lower isEqualToString:@"transfer-encoding"] ||
           [lower isEqualToString:@"accept-encoding"] ||
           [lower isEqualToString:@"if-none-match"] ||
           [lower isEqualToString:@"if-modified-since"] ||
           [lower isEqualToString:@"if-range"] ||
           [lower isEqualToString:@"range"] ||
           [lower hasPrefix:@":"] ||
           [lower hasPrefix:@"proxy-"];
}

static BOOL SHPIsReplayUsefulHTTPHeader(NSString *key) {
    if (!SHPHTTPHeaderNameLooksValid(key) || SHPIsReplayUnsafeHTTPHeader(key)) {
        return NO;
    }
    NSString *lower = key.lowercaseString ?: @"";
    if ([lower isEqualToString:@"accept"] ||
        [lower isEqualToString:@"accept-language"] ||
        [lower isEqualToString:@"authorization"] ||
        [lower isEqualToString:@"content-type"] ||
        [lower isEqualToString:@"cookie"] ||
        [lower isEqualToString:@"origin"] ||
        [lower isEqualToString:@"referer"] ||
        [lower isEqualToString:@"user-agent"]) {
        return YES;
    }
    return [lower hasPrefix:@"x-"] ||
           [lower hasPrefix:@"af-"] ||
           [lower hasPrefix:@"sz-"] ||
           [lower hasPrefix:@"shopee-"] ||
           [lower hasPrefix:@"client-"] ||
           [lower hasPrefix:@"app-"] ||
           [lower hasPrefix:@"device-"];
}

static void SHPSetHeaderIfAbsent(NSMutableURLRequest *request, NSString *key, NSString *value) {
    if (!request || !key.length || !value.length) {
        return;
    }
    if (SHPHeaderValueForKey(request.allHTTPHeaderFields, key).length) {
        return;
    }
    [request setValue:value forHTTPHeaderField:key];
}

static NSString *SHPDirectWebUserAgent(void) {
    return @"Mozilla/5.0 (iPhone; CPU iPhone OS 16_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1";
}


static NSString *SHPLogSnippetFromData(NSData *data) {
    if (!data.length) {
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text.length) {
        return nil;
    }
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSArray<NSString *> *parts = [text componentsSeparatedByCharactersInSet:whitespace];
    NSString *compact = [parts componentsJoinedByString:@""];
    if (compact.length > 96) {
        compact = [[compact substringToIndex:96] stringByAppendingString:@"..."];
    }
    return compact;
}

static BOOL SHPURLLooksLikePCPDP(NSURL *url) {
    NSString *absolute = url.absoluteString.lowercaseString ?: @"";
    return [absolute containsString:@"/api/v4/pdp/get_pc"] || [absolute containsString:@"/api/v4/pdp/get_rw"];
}

static BOOL SHPURLLooksLikeAppPDP(NSURL *url) {
    NSString *absolute = url.absoluteString.lowercaseString ?: @"";
    return [absolute containsString:@"/api/v4/pdp/get"] && !SHPURLLooksLikePCPDP(url);
}

static NSString *SHPPDPURLKind(NSURL *url) {
    NSString *absolute = url.absoluteString.lowercaseString ?: @"";
    if ([absolute containsString:@"/api/v4/pdp/get_pc"]) {
        return @"get_pc";
    }
    if ([absolute containsString:@"/api/v4/pdp/get_rw"]) {
        return @"get_rw";
    }
    if ([absolute containsString:@"/api/v4/pdp/get"]) {
        return @"app-get";
    }
    return @"pdp";
}

static void SHPAppendCookieHeaderParts(NSMutableArray<NSString *> *cookieParts, NSMutableSet<NSString *> *cookieNames, NSString *cookieHeader) {
    if (!cookieHeader.length) {
        return;
    }
    for (NSString *part in [cookieHeader componentsSeparatedByString:@";"]) {
        NSString *trimmed = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSRange eq = [trimmed rangeOfString:@"="];
        if (!trimmed.length || eq.location == NSNotFound) {
            continue;
        }
        NSString *name = [[trimmed substringToIndex:eq.location] lowercaseString];
        if (!name.length || [cookieNames containsObject:name]) {
            continue;
        }
        [cookieNames addObject:name];
        [cookieParts addObject:trimmed];
    }
}

static NSString *SHPMergedCookieHeaderForURL(NSURL *url, NSString *existingCookieHeader) {
    NSMutableArray<NSString *> *cookieParts = [NSMutableArray array];
    NSMutableSet<NSString *> *cookieNames = [NSMutableSet set];
    SHPAppendCookieHeaderParts(cookieParts, cookieNames, existingCookieHeader);

    NSMutableArray<NSHTTPCookie *> *cookies = [NSMutableArray array];
    NSHTTPCookieStorage *cookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    NSArray<NSHTTPCookie *> *urlCookies = url ? [cookieStorage cookiesForURL:url] : @[];
    if (urlCookies.count) {
        [cookies addObjectsFromArray:urlCookies];
    }
    NSURL *baseURL = [NSURL URLWithString:@"https://shopee.tw/"];
    NSArray<NSHTTPCookie *> *baseCookies = [cookieStorage cookiesForURL:baseURL];
    for (NSHTTPCookie *cookie in baseCookies) {
        BOOL exists = NO;
        for (NSHTTPCookie *existing in cookies) {
            if ([existing.name isEqualToString:cookie.name] &&
                [existing.domain isEqualToString:cookie.domain] &&
                [existing.path isEqualToString:cookie.path]) {
                exists = YES;
                break;
            }
        }
        if (!exists) {
            [cookies addObject:cookie];
        }
    }
    if (cookies.count) {
        NSDictionary<NSString *, NSString *> *cookieHeaders = [NSHTTPCookie requestHeaderFieldsWithCookies:cookies];
        SHPAppendCookieHeaderParts(cookieParts, cookieNames, cookieHeaders[@"Cookie"]);
    }
    return cookieParts.count ? [cookieParts componentsJoinedByString:@"; "] : nil;
}

static BOOL SHPIsTransientPDPNoDataObject(id object) {
    if (!object || object == [NSNull null]) {
        return NO;
    }
    NSString *raw = SHPJSONStringFromObject(object) ?: SHPStringValue(object) ?: @"";
    if ([raw containsString:@"266900002"] || [raw containsString:@"get_pc error=266900002"]) {
        return YES;
    }
    NSDictionary *dict = SHPDictionaryValue(object);
    NSString *error = SHPStringValue(dict[@"error"]) ?: SHPStringValue(dict[@"code"]);
    NSString *message = SHPStringValue(dict[@"message"]) ?: SHPStringValue(dict[@"msg"]) ?: SHPStringValue(dict[@"error_msg"]);
    return [error isEqualToString:@"266900002"] || [message containsString:@"266900002"];
}


static BOOL SHPIsVerifyRequiredPDPObject(id object) {
    if (!object || object == [NSNull null]) {
        return NO;
    }
    NSString *raw = SHPJSONStringFromObject(object) ?: SHPStringValue(object) ?: @"";
    if ([raw containsString:@"90309999"] || [raw.lowercaseString containsString:@"verify"] || [raw.lowercaseString containsString:@"captcha"]) {
        return YES;
    }
    NSDictionary *dict = SHPDictionaryValue(object);
    NSString *error = SHPStringValue(dict[@"error"]) ?: SHPStringValue(dict[@"code"]);
    NSString *message = SHPStringValue(dict[@"message"]) ?: SHPStringValue(dict[@"msg"]) ?: SHPStringValue(dict[@"error_msg"]);
    return [error isEqualToString:@"90309999"] || [message containsString:@"90309999"] || [message.lowercaseString containsString:@"verify"] || [message.lowercaseString containsString:@"captcha"];
}

static NSString *SHPRewritePDPURLForTask(NSString *templateURL, NSString *shopID, NSString *itemID) {
    if (!templateURL.length || !shopID.length || !itemID.length || ![templateURL containsString:@"/api/v4/pdp/"]) {
        return nil;
    }

    NSURLComponents *components = [NSURLComponents componentsWithString:templateURL];
    if (!components) {
        return nil;
    }

    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
    BOOL hasItem = NO;
    BOOL hasShop = NO;
    for (NSURLQueryItem *item in components.queryItems) {
        NSString *name = item.name ?: @"";
        NSString *lower = name.lowercaseString;
        if ([lower isEqualToString:@"item_id"] || [lower isEqualToString:@"itemid"] || [lower isEqualToString:@"itemids"]) {
            [items addObject:[NSURLQueryItem queryItemWithName:name value:itemID]];
            hasItem = YES;
        } else if ([lower isEqualToString:@"shop_id"] || [lower isEqualToString:@"shopid"]) {
            [items addObject:[NSURLQueryItem queryItemWithName:name value:shopID]];
            hasShop = YES;
        } else {
            [items addObject:item];
        }
    }
    if (!hasItem) {
        NSString *itemName = [components.path containsString:@"get_pc"] ? @"item_id" : @"itemid";
        [items addObject:[NSURLQueryItem queryItemWithName:itemName value:itemID]];
    }
    if (!hasShop) {
        NSString *shopName = [components.path containsString:@"get_pc"] ? @"shop_id" : @"shopid";
        [items addObject:[NSURLQueryItem queryItemWithName:shopName value:shopID]];
    }
    components.queryItems = items;
    return components.URL.absoluteString ?: templateURL;
}

static NSDictionary<NSString *, NSString *> *SHPExtractPDPMainIDs(id object) {
    NSDictionary *root = SHPDictionaryValue(object);
    if (!root.count) {
        return @{};
    }

    NSDictionary *data = SHPDictionaryValue(root[@"data"]) ?: root;
    NSDictionary *itemData = SHPDictionaryValue(data[@"item_data"]) ?: SHPDictionaryValue(data[@"item"]);
    if (!itemData.count) {
        itemData = SHPDictionaryValue(root[@"item_data"]) ?: SHPDictionaryValue(root[@"item"]);
    }

    NSString *itemID = SHPStringValue(itemData[@"itemid"]) ?: SHPStringValue(itemData[@"item_id"]) ?: SHPStringValue(itemData[@"itemId"]);
    NSString *shopID = SHPStringValue(itemData[@"shopid"]) ?: SHPStringValue(itemData[@"shop_id"]) ?: SHPStringValue(itemData[@"shopId"]);
    if (!itemID.length) {
        itemID = SHPStringValue(data[@"itemid"]) ?: SHPStringValue(data[@"item_id"]) ?: SHPStringValue(data[@"itemId"]);
    }
    if (!shopID.length) {
        shopID = SHPStringValue(data[@"shopid"]) ?: SHPStringValue(data[@"shop_id"]) ?: SHPStringValue(data[@"shopId"]);
    }

    if (!itemID.length || !shopID.length) {
        return @{};
    }
    return @{@"item_id": itemID, @"shop_id": shopID};
}

static NSString *SHPJSONStringFromObject(id object) {
    if (!object || object == [NSNull null]) {
        return nil;
    }
    if (![NSJSONSerialization isValidJSONObject:object]) {
        return SHPStringValue(object);
    }

    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:&error];
    if (error || !data.length) {
        return nil;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static BOOL SHPObjectHasPDPDetail(id object) {
    NSArray<NSString *> *detailKeys = @[
        @"models",
        @"tier_variations",
        @"price",
        @"price_min",
        @"price_max",
        @"stock",
        @"description",
        @"images",
        @"item_rating",
        @"shop_detailed"
    ];

    NSUInteger detailScore = 0;
    for (NSString *key in detailKeys) {
        id value = SHPFindValueForKeys(object, [NSSet setWithObject:key.lowercaseString]);
        if (!value || value == [NSNull null]) {
            continue;
        }
        if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] == 0) {
            continue;
        }
        if ([value isKindOfClass:[NSDictionary class]] && [(NSDictionary *)value count] == 0) {
            continue;
        }
        if ([value isKindOfClass:[NSString class]] && ![(NSString *)value length]) {
            continue;
        }
        detailScore += 1;
    }

    return detailScore >= 3;
}

static BOOL SHPObjectMatchesPDPTask(id object, NSString *shopID, NSString *itemID) {
    if (!shopID.length || !itemID.length) {
        return NO;
    }
    NSDictionary *mainIDs = SHPExtractPDPMainIDs(object);
    NSString *foundItem = mainIDs[@"item_id"];
    NSString *foundShop = mainIDs[@"shop_id"];
    return [foundItem isEqualToString:itemID] && [foundShop isEqualToString:shopID] && SHPObjectHasPDPDetail(object);
}

static id SHPFindMatchingPDPObject(id object, NSString *shopID, NSString *itemID, NSUInteger depth) {
    if (!object || object == [NSNull null] || depth > 8) {
        return nil;
    }
    if (SHPObjectMatchesPDPTask(object, shopID, itemID)) {
        return object;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        for (id value in [(NSDictionary *)object allValues]) {
            id found = SHPFindMatchingPDPObject(value, shopID, itemID, depth + 1);
            if (found) {
                return found;
            }
        }
    } else if ([object isKindOfClass:[NSArray class]]) {
        for (id value in (NSArray *)object) {
            id found = SHPFindMatchingPDPObject(value, shopID, itemID, depth + 1);
            if (found) {
                return found;
            }
        }
    }
    return nil;
}

static NSData *SHPGzipData(NSData *data) {
    if (!data.length) {
        return nil;
    }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return nil;
    }

    NSMutableData *compressed = [NSMutableData dataWithLength:MAX((NSUInteger)16384, data.length / 2)];
    stream.next_in = (Bytef *)data.bytes;
    stream.avail_in = (uInt)data.length;

    int status = Z_OK;
    do {
        if (stream.total_out >= compressed.length) {
            [compressed increaseLengthBy:16384];
        }
        stream.next_out = (Bytef *)compressed.mutableBytes + stream.total_out;
        stream.avail_out = (uInt)(compressed.length - stream.total_out);
        status = deflate(&stream, Z_FINISH);
    } while (status == Z_OK);

    deflateEnd(&stream);
    if (status != Z_STREAM_END) {
        return nil;
    }

    compressed.length = stream.total_out;
    return compressed.copy;
}

@interface SHPPassthroughWindow : UIWindow
@end

@implementation SHPPassthroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];
    if (hitView == self || hitView == self.rootViewController.view) {
        return nil;
    }
    return hitView;
}

@end

@interface SHPFallbackNavigationPath : NSObject
@property (nonatomic, copy) NSString *appRL;
+ (instancetype)pathWithAppRL:(NSString *)appRL;
- (instancetype)initWithAppRL:(NSString *)appRL;
@end

@implementation SHPFallbackNavigationPath

+ (instancetype)pathWithAppRL:(NSString *)appRL {
    return [[self alloc] initWithAppRL:appRL];
}

- (instancetype)initWithAppRL:(NSString *)appRL {
    self = [super init];
    if (self) {
        self.appRL = [appRL copy] ?: @"";
    }
    return self;
}

- (NSString *)route {
    return self.appRL;
}

- (NSString *)pathString {
    return self.appRL;
}

- (NSString *)stringValue {
    return self.appRL;
}

- (NSString *)absoluteString {
    return self.appRL;
}

- (NSString *)description {
    return self.appRL ?: @"";
}

@end

@interface SHPTask : NSObject
@property (nonatomic, copy) NSString *traceID;
@property (nonatomic, copy) NSString *itemID;
@property (nonatomic, copy) NSString *shopID;
@property (nonatomic, copy) NSString *productURL;
@property (nonatomic, copy) NSString *pdpURL;
@property (nonatomic, strong) id rawPayload;
- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)taskFromDictionary:(NSDictionary *)dictionary;
@end

@implementation SHPTask

- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    if (self.traceID.length) {
        dict[@"traceID"] = self.traceID;
    }
    if (self.itemID.length) {
        dict[@"itemID"] = self.itemID;
    }
    if (self.shopID.length) {
        dict[@"shopID"] = self.shopID;
    }
    if (self.productURL.length) {
        dict[@"productURL"] = self.productURL;
    }
    if (self.pdpURL.length) {
        dict[@"pdpURL"] = self.pdpURL;
    }
    return dict.copy;
}

+ (instancetype)taskFromDictionary:(NSDictionary *)dictionary {
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    SHPTask *task = [SHPTask new];
    task.traceID = SHPStringValue(dictionary[@"traceID"]);
    task.itemID = SHPStringValue(dictionary[@"itemID"]);
    task.shopID = SHPStringValue(dictionary[@"shopID"]);
    task.productURL = SHPStringValue(dictionary[@"productURL"]);
    task.pdpURL = SHPStringValue(dictionary[@"pdpURL"]);
    return task;
}

@end

@interface SHPPluginController : NSObject <UITextFieldDelegate>
@property (nonatomic, strong) SHPPassthroughWindow *overlayWindow;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIButton *collapseButton;
@property (nonatomic, strong) UIButton *bubbleButton;
@property (nonatomic, strong) UIView *resizeHandle;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *taskLabel;
@property (nonatomic, strong) UILabel *counterLabel;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIButton *passwordVisibilityButton;
@property (nonatomic, strong) UITextField *intervalField;
@property (nonatomic, strong) UIButton *startTaskButton;
@property (nonatomic, strong) UIButton *resetCountButton;
@property (nonatomic, strong) UIButton *miniModeButton;
@property (nonatomic, strong) UIButton *noJumpButton;
@property (nonatomic, strong) UIButton *restModeButton;
@property (nonatomic, strong) UITextField *restCountField;
@property (nonatomic, strong) UITextField *restMinutesField;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, strong) UIView *miniView;
@property (nonatomic, strong) UILabel *miniInfoLabel;
@property (nonatomic, strong) NSTimer *countdownTimer;
@property (nonatomic, strong) NSDate *nextFireDate;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, strong) NSTimer *heartbeatTimer;
@property (nonatomic, strong) SHPTask *currentTask;
@property (nonatomic, copy) NSString *token;
@property (nonatomic, copy) NSString *groupID;
@property (nonatomic, copy) NSString *deviceID;
@property (nonatomic, copy) NSString *pendingSubmitJSONString;
@property (nonatomic, copy) NSString *pendingSubmitSourceURL;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *lastShopeeHeaders;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *lastPDPHeaders;
@property (nonatomic, copy) NSString *lastShopeeRequestURLString;
@property (nonatomic, copy) NSString *lastPDPRequestURLString;
@property (nonatomic, copy) NSString *currentDirectPDPURLString;
@property (nonatomic, strong) NSURLSessionConfiguration *lastShopeeSessionConfiguration;
@property (nonatomic, strong) NSURLSession *directShopeeSession;
@property (nonatomic, assign) NSInteger successCount;
@property (nonatomic, assign) BOOL isRunning;
@property (nonatomic, assign) BOOL isCollapsed;
@property (nonatomic, assign) BOOL requestInFlight;
@property (nonatomic, assign) BOOL submittingCurrentTask;
@property (nonatomic, assign) BOOL waitingForPDP;
@property (nonatomic, assign) BOOL directFetchInProgress;
@property (nonatomic, assign) BOOL hasBootstrappedSession;
@property (nonatomic, assign) BOOL isMiniMode;
@property (nonatomic, assign) BOOL noJumpEnabled;
@property (nonatomic, assign) BOOL isRestModeEnabled;
@property (nonatomic, assign) BOOL isResting;
@property (nonatomic, assign) NSInteger lastRestSuccessCount;
@property (nonatomic, strong) UILabel *riskControlLabel;
@property (nonatomic, assign) BOOL isRiskControlled;
@property (nonatomic, assign) NSInteger consecutivePDPFailures;
@property (nonatomic, assign) NSInteger apiType;
@property (nonatomic, assign) CGPoint panelOrigin;
@property (nonatomic, assign) CGPoint bubbleOrigin;
@property (nonatomic, assign) CGPoint miniOrigin;
@property (nonatomic, assign) CGSize panelSize;
+ (instancetype)shared;
- (void)start;
- (NSString *)currentDispatchID;
- (void)installCaptureHooksIfNeeded;
- (void)installShopeeSpecificHooksIfNeeded;
- (void)scheduleNextTaskCycleWithReason:(NSString *)reason immediate:(BOOL)immediate;
- (void)startHeartbeatWithCompletion:(void (^)(BOOL allowed))completion;
- (void)inspectCapturedData:(NSData *)data sourceURLString:(NSString *)urlString;
- (void)inspectResponseData:(NSData *)data response:(NSURLResponse *)response request:(NSURLRequest *)request error:(NSError *)error;
- (void)inspectParsedJSONObject:(id)object rawData:(NSData *)rawData;
- (void)requestCurrentTaskDirectly;
- (void)rememberRequestContextFromRequest:(NSURLRequest *)request;
- (void)rememberRequestContextFromRequestLikeObject:(id)object;
- (void)rememberSessionConfiguration:(NSURLSessionConfiguration *)configuration;
- (NSURLSession *)sessionForDirectShopeeRequest;
- (BOOL)handleNoDataCaptureWithMessage:(NSString *)message currentItemID:(NSString *)currentItemID;
- (void)handleRiskControlDetectedWithMessage:(NSString *)message;
- (void)handleVerifyRequiredWithMessage:(NSString *)message;
@end

@implementation SHPPluginController

+ (instancetype)shared {
    static SHPPluginController *controller;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controller = [SHPPluginController new];
    });
    if (controller) {
        SHPExistingPluginControllerInstance = controller;
    }
    return controller;
}

- (instancetype)init {
    self = [super init];
    if (!self) {
        return nil;
    }

    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.timeoutIntervalForRequest = 15.0;
    configuration.timeoutIntervalForResource = 20.0;
    configuration.HTTPMaximumConnectionsPerHost = 2;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    self.session = [NSURLSession sessionWithConfiguration:configuration];

    [self loadDefaults];
    return self;
}

- (void)start {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(applicationDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(applicationWillResignActive:) name:UIApplicationWillResignActiveNotification object:nil];

    if (!self.hasBootstrappedSession) {
        self.hasBootstrappedSession = YES;
        if (self.currentTask || self.isRunning) {
            self.currentTask = nil;
            self.isRunning = NO;
            [self clearPendingSubmissionState];
            [self persistDefaults];
        }
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
            [self applicationDidBecomeActive:nil];
        }
    });
}

- (void)loadDefaults {
    self.token = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsTokenKey));
    self.groupID = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsGroupIDKey));
    self.apiType = 1;
    self.deviceID = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsDeviceIDKey));
    if (!self.deviceID.length) {
        self.deviceID = NSUUID.UUID.UUIDString;
        SHPPreferencesSetValue(kSHPDefaultsDeviceIDKey, self.deviceID);
        SHPPreferencesSynchronize();
    }
    self.isRunning = [SHPPreferencesCopyValue(kSHPDefaultsRunningKey) boolValue];
    self.isCollapsed = [SHPPreferencesCopyValue(kSHPDefaultsCollapsedKey) boolValue];
    self.successCount = [SHPPreferencesCopyValue(kSHPDefaultsSuccessCountKey) integerValue];
    self.isMiniMode = [SHPPreferencesCopyValue(kSHPDefaultsMiniModeKey) boolValue];
    self.noJumpEnabled = [SHPPreferencesCopyValue(kSHPDefaultsNoJumpKey) boolValue];
    self.isRestModeEnabled = [SHPPreferencesCopyValue(kSHPDefaultsRestEnabledKey) boolValue];
    self.lastRestSuccessCount = [SHPPreferencesCopyValue(kSHPDefaultsLastRestSuccessCountKey) integerValue];
    self.currentTask = [SHPTask taskFromDictionary:SHPPreferencesCopyValue(kSHPDefaultsCurrentTaskKey)];
    CGFloat savedWidth = [SHPPreferencesCopyValue(kSHPDefaultsPanelWidthKey) doubleValue];
    CGFloat savedHeight = [SHPPreferencesCopyValue(kSHPDefaultsPanelHeightKey) doubleValue];
    self.panelSize = CGSizeMake(savedWidth > 0.0 ? savedWidth : 312.0, savedHeight > 0.0 ? savedHeight : 424.0);
}

- (void)persistDefaults {
    SHPPreferencesSetValue(kSHPDefaultsRunningKey, @(self.isRunning));
    SHPPreferencesSetValue(kSHPDefaultsCollapsedKey, @(self.isCollapsed));
    SHPPreferencesSetValue(kSHPDefaultsMiniModeKey, @(self.isMiniMode));
    SHPPreferencesSetValue(kSHPDefaultsNoJumpKey, @(self.noJumpEnabled));
    SHPPreferencesSetValue(kSHPDefaultsRestEnabledKey, @(self.isRestModeEnabled));
    SHPPreferencesSetValue(kSHPDefaultsLastRestSuccessCountKey, @(self.lastRestSuccessCount));
    SHPPreferencesSetValue(kSHPDefaultsSuccessCountKey, @(self.successCount));
    SHPPreferencesSetValue(kSHPDefaultsPanelWidthKey, @(self.panelSize.width));
    SHPPreferencesSetValue(kSHPDefaultsPanelHeightKey, @(self.panelSize.height));
    if (self.intervalField.text.length) {
        SHPPreferencesSetValue(kSHPDefaultsIntervalRangeKey, self.intervalField.text);
    }
    if (self.restCountField.text.length) {
        SHPPreferencesSetValue(kSHPDefaultsRestCountKey, self.restCountField.text);
    }
    if (self.restMinutesField.text.length) {
        SHPPreferencesSetValue(kSHPDefaultsRestMinutesKey, self.restMinutesField.text);
    }
    if (self.token.length) {
        SHPPreferencesSetValue(kSHPDefaultsTokenKey, self.token);
    } else {
        SHPPreferencesSetValue(kSHPDefaultsTokenKey, nil);
    }
    if (self.groupID.length) {
        SHPPreferencesSetValue(kSHPDefaultsGroupIDKey, self.groupID);
    } else {
        SHPPreferencesSetValue(kSHPDefaultsGroupIDKey, nil);
    }
    SHPPreferencesSetValue(kSHPDefaultsApiTypeKey, @(self.apiType > 0 ? self.apiType : 1));
    if (self.deviceID.length) {
        SHPPreferencesSetValue(kSHPDefaultsDeviceIDKey, self.deviceID);
    }

    if (self.currentTask) {
        SHPPreferencesSetValue(kSHPDefaultsCurrentTaskKey, self.currentTask.dictionaryRepresentation);
    } else {
        SHPPreferencesSetValue(kSHPDefaultsCurrentTaskKey, nil);
    }
    SHPPreferencesSynchronize();
}

- (void)saveCredentials {
    NSString *dispatchID = SHPStringValue(self.usernameField.text);
    if (!dispatchID.length) {
        dispatchID = kSHPDefaultDispatchID;
    }
    if (dispatchID.length) {
        SHPPreferencesSetValue(kSHPDefaultsUsernameKey, dispatchID);
        if (self.usernameField && !self.usernameField.text.length) {
            self.usernameField.text = dispatchID;
        }
    }
    SHPPreferencesSetValue(kSHPDefaultsPasswordKey, nil);
    SHPPreferencesSynchronize();
}

- (NSString *)savedUsername {
    NSString *saved = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsUsernameKey));
    return saved.length ? saved : kSHPDefaultDispatchID;
}

- (NSString *)currentDispatchID {
    NSString *dispatchID = SHPStringValue(self.usernameField.text);
    if (!dispatchID.length) {
        dispatchID = [self savedUsername];
    }
    if (!dispatchID.length) {
        dispatchID = kSHPDefaultDispatchID;
    }
    return dispatchID;
}

- (NSString *)savedPassword {
    return @"";
}

- (NSString *)savedIntervalRange {
    NSString *saved = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsIntervalRangeKey));
    return saved.length ? saved : @"1-8";
}

- (NSString *)savedRestCount {
    NSString *saved = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsRestCountKey));
    return saved.length ? saved : @"40";
}

- (NSString *)savedRestMinutes {
    NSString *saved = SHPStringValue(SHPPreferencesCopyValue(kSHPDefaultsRestMinutesKey));
    return saved.length ? saved : @"10";
}

- (BOOL)isShopeeURLString:(NSString *)urlString {
    if (!urlString.length) {
        return NO;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    NSString *host = url.host.lowercaseString;
    return [host containsString:@"shopee.tw"] || [host hasSuffix:@".shopee.tw"];
}

- (NSDictionary<NSString *, NSString *> *)mergedShopeeHeadersWithHeaders:(NSDictionary<NSString *, NSString *> *)headers {
    NSMutableDictionary<NSString *, NSString *> *merged = [NSMutableDictionary dictionary];
    if (self.lastShopeeHeaders.count) {
        [merged addEntriesFromDictionary:self.lastShopeeHeaders];
    }
    for (NSString *key in headers) {
        NSString *value = headers[key];
        if (key.length && value.length) {
            merged[key] = value;
        }
    }
    return merged.copy;
}

- (void)rememberShopeeHeaders:(NSDictionary<NSString *, NSString *> *)headers sourceURLString:(NSString *)urlString {
    if (!headers.count && !urlString.length) {
        return;
    }
    if (urlString.length && ![self isShopeeURLString:urlString]) {
        return;
    }
    if (urlString.length && self.currentDirectPDPURLString.length && [urlString isEqualToString:self.currentDirectPDPURLString]) {
        return;
    }
    if ((self.directFetchInProgress || self.submittingCurrentTask) && [urlString containsString:@"/api/v4/pdp/"]) {
        return;
    }

    NSDictionary<NSString *, NSString *> *normalizedHeaders = SHPStringHeaderDictionary(headers);
    NSDictionary<NSString *, NSString *> *mergedHeaders = self.lastShopeeHeaders ?: @{};
    if (normalizedHeaders.count) {
        mergedHeaders = [self mergedShopeeHeadersWithHeaders:normalizedHeaders];
        self.lastShopeeHeaders = mergedHeaders;
    }
    if (urlString.length) {
        self.lastShopeeRequestURLString = urlString;
        if ([urlString containsString:@"/api/v4/pdp/"]) {
            self.lastPDPRequestURLString = urlString;
            if (mergedHeaders.count) {
                self.lastPDPHeaders = mergedHeaders;
            }
        }
    }
}

- (void)rememberRequestContextFromRequest:(NSURLRequest *)request {
    if (!request) {
        return;
    }
    [self rememberShopeeHeaders:SHPStringHeaderDictionary(request.allHTTPHeaderFields) sourceURLString:request.URL.absoluteString];
}

- (void)rememberRequestContextFromRequestLikeObject:(id)object {
    NSString *urlString = SHPURLStringFromRequestLikeObject(object);
    NSDictionary<NSString *, NSString *> *headers = SHPHTTPHeadersFromRequestLikeObject(object);
    [self rememberShopeeHeaders:headers sourceURLString:urlString];
}

- (void)rememberSessionConfiguration:(NSURLSessionConfiguration *)configuration {
    if (!configuration || self.directFetchInProgress || self.submittingCurrentTask) {
        return;
    }

    NSDictionary<NSString *, NSString *> *headers = SHPStringHeaderDictionary(configuration.HTTPAdditionalHeaders);
    if (headers.count) {
        self.lastShopeeHeaders = [self mergedShopeeHeadersWithHeaders:headers];
    }

    BOOL shouldReplaceConfiguration = self.lastShopeeSessionConfiguration == nil;
    NSDictionary<NSString *, NSString *> *savedHeaders = SHPStringHeaderDictionary(self.lastShopeeSessionConfiguration.HTTPAdditionalHeaders);
    if (headers.count && !savedHeaders.count) {
        shouldReplaceConfiguration = YES;
    }
    if (headers.count && savedHeaders.count) {
        shouldReplaceConfiguration = YES;
    }

    if (shouldReplaceConfiguration) {
        self.lastShopeeSessionConfiguration = [configuration copy];
        if (self.directShopeeSession) {
            [self.directShopeeSession invalidateAndCancel];
            self.directShopeeSession = nil;
        }
    }
}

- (NSURLSession *)sessionForDirectShopeeRequest {
    if (self.directShopeeSession) {
        return self.directShopeeSession;
    }

    NSURLSessionConfiguration *configuration = self.lastShopeeSessionConfiguration ? [self.lastShopeeSessionConfiguration copy] : [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.timeoutIntervalForRequest = 15.0;
    configuration.timeoutIntervalForResource = 20.0;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.HTTPShouldSetCookies = YES;
    if (!configuration.HTTPCookieStorage) {
        configuration.HTTPCookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    }

    configuration.HTTPAdditionalHeaders = nil;

    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:nil delegateQueue:nil];
    self.directShopeeSession = session ?: self.session;
    return self.directShopeeSession ?: self.session;
}

- (NSInteger)currentRestCountThreshold {
    NSString *rawValue = SHPStringValue(self.restCountField.text);
    if (!rawValue.length) {
        rawValue = [self savedRestCount];
    }
    NSInteger value = [rawValue integerValue];
    return MAX(1, MIN(value, 9999));
}

- (NSTimeInterval)currentRestDuration {
    NSString *rawValue = SHPStringValue(self.restMinutesField.text);
    if (!rawValue.length) {
        rawValue = [self savedRestMinutes];
    }
    double minutes = [rawValue doubleValue];
    minutes = MAX(1.0, MIN(minutes, 1440.0));
    return minutes * 60.0;
}

- (NSArray<NSNumber *> *)currentIntervalBounds {
    NSString *raw = SHPStringValue(self.intervalField.text) ?: [self savedIntervalRange];
    NSString *normalized = [[raw lowercaseString] stringByReplacingOccurrencesOfString:@"s" withString:@""];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"sec" withString:@""];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"~" withString:@"-"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"," withString:@"-"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@" " withString:@""];

    NSInteger minValue = 1;
    NSInteger maxValue = 8;
    NSArray<NSString *> *parts = [normalized componentsSeparatedByString:@"-"];
    if (parts.count >= 2) {
        NSInteger first = [parts[0] integerValue];
        NSInteger second = [parts[1] integerValue];
        if (first > 0) {
            minValue = first;
        }
        if (second > 0) {
            maxValue = second;
        }
    } else if (normalized.length) {
        NSInteger single = [normalized integerValue];
        if (single > 0) {
            minValue = single;
            maxValue = single;
        }
    }

    minValue = MAX(1, MIN(minValue, 60));
    maxValue = MAX(1, MIN(maxValue, 60));
    if (minValue > maxValue) {
        NSInteger temp = minValue;
        minValue = maxValue;
        maxValue = temp;
    }

    return @[@(minValue), @(maxValue)];
}

- (NSTimeInterval)randomTaskDelay {
    NSArray<NSNumber *> *bounds = [self currentIntervalBounds];
    NSInteger minValue = bounds[0].integerValue;
    NSInteger maxValue = bounds[1].integerValue;
    if (minValue >= maxValue) {
        return (NSTimeInterval)minValue;
    }
    uint32_t span = (uint32_t)(maxValue - minValue + 1);
    return (NSTimeInterval)(minValue + arc4random_uniform(span));
}

- (UIWindowScene *)activeWindowScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) {
                continue;
            }
            if (scene.activationState == UISceneActivationStateForegroundActive || scene.activationState == UISceneActivationStateForegroundInactive) {
                return (UIWindowScene *)scene;
            }
        }
    }
    return nil;
}

- (void)ensureOverlay {
    if (self.overlayWindow) {
        self.overlayWindow.hidden = NO;
        return;
    }

    CGRect screenBounds = UIScreen.mainScreen.bounds;
    UIViewController *rootController = [UIViewController new];
    rootController.view.backgroundColor = UIColor.clearColor;

    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = [self activeWindowScene];
        if (!scene) {
            return;
        }
        self.overlayWindow = [[SHPPassthroughWindow alloc] initWithWindowScene:scene];
    } else {
        self.overlayWindow = [[SHPPassthroughWindow alloc] initWithFrame:screenBounds];
    }

    self.overlayWindow.frame = screenBounds;
    self.overlayWindow.backgroundColor = UIColor.clearColor;
    self.overlayWindow.windowLevel = UIWindowLevelAlert + 20.0;
    self.overlayWindow.rootViewController = rootController;
    self.overlayWindow.hidden = NO;

    [self buildInterfaceInView:rootController.view];
    [self layoutInterface];
}

- (void)buildInterfaceInView:(UIView *)containerView {
    self.panelView = [[UIView alloc] initWithFrame:CGRectZero];
    self.panelView.backgroundColor = [UIColor colorWithRed:0.07 green:0.10 blue:0.16 alpha:0.94];
    self.panelView.layer.cornerRadius = 18.0;
    self.panelView.layer.borderWidth = 1.0;
    self.panelView.layer.borderColor = [UIColor colorWithRed:0.26 green:0.74 blue:0.73 alpha:1.0].CGColor;
    self.panelView.clipsToBounds = YES;
    [containerView addSubview:self.panelView];

    self.headerView = [[UIView alloc] initWithFrame:CGRectZero];
    self.headerView.backgroundColor = [UIColor colorWithRed:0.10 green:0.16 blue:0.25 alpha:0.98];
    [self.panelView addSubview:self.headerView];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = @"\u963f\u6770\u52a9\u624b";
    titleLabel.textColor = [UIColor colorWithRed:0.92 green:0.98 blue:0.98 alpha:1.0];
    titleLabel.font = [UIFont boldSystemFontOfSize:16.0];
    [self.headerView addSubview:titleLabel];

    self.collapseButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.collapseButton setTitle:@"\u9690\u85cf" forState:UIControlStateNormal];
    [self.collapseButton setTitleColor:[UIColor colorWithRed:0.55 green:0.90 blue:0.86 alpha:1.0] forState:UIControlStateNormal];
    self.collapseButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [self.collapseButton addTarget:self action:@selector(toggleCollapsed) forControlEvents:UIControlEventTouchUpInside];
    [self.headerView addSubview:self.collapseButton];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.statusLabel.textColor = [UIColor colorWithRed:0.89 green:0.94 blue:0.96 alpha:1.0];
    self.statusLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    [self.panelView addSubview:self.statusLabel];

    self.taskLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.taskLabel.textColor = [UIColor colorWithRed:0.65 green:0.76 blue:0.84 alpha:1.0];
    self.taskLabel.font = [UIFont systemFontOfSize:11.0];
    self.taskLabel.numberOfLines = 2;
    [self.panelView addSubview:self.taskLabel];

    self.counterLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.counterLabel.textColor = [UIColor colorWithRed:0.88 green:0.83 blue:0.58 alpha:1.0];
    self.counterLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    [self.panelView addSubview:self.counterLabel];

    self.usernameField = [self makeTextFieldWithPlaceholder:@"\u4e0b\u53d1ID"];
    self.usernameField.text = [self savedUsername];
    self.usernameField.delegate = self;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [self.panelView addSubview:self.usernameField];

    self.passwordField = [self makeTextFieldWithPlaceholder:@""];
    self.passwordField.hidden = YES;
    self.passwordField.userInteractionEnabled = NO;
    self.passwordField.text = @"";
    [self.panelView addSubview:self.passwordField];

    self.intervalField = [self makeTextFieldWithPlaceholder:@"\u95f4\u96941-8\u79d2"];
    self.intervalField.text = [self savedIntervalRange];
    self.intervalField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    [self.intervalField addTarget:self action:@selector(intervalFieldChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.panelView addSubview:self.intervalField];

    self.startTaskButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.startTaskButton.backgroundColor = [UIColor colorWithRed:0.19 green:0.44 blue:0.78 alpha:1.0];
    [self.startTaskButton setTitle:@"\u5f00\u59cb" forState:UIControlStateNormal];
    [self.startTaskButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.startTaskButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    self.startTaskButton.titleLabel.numberOfLines = 2;
    self.startTaskButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.startTaskButton.layer.cornerRadius = 12.0;
    [self.startTaskButton addTarget:self action:@selector(startTaskButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.startTaskButton];

    self.resetCountButton = [self makeButtonWithTitle:@"\u6e05\u96f6" color:[UIColor colorWithRed:0.37 green:0.39 blue:0.45 alpha:1.0]];
    self.resetCountButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.resetCountButton.titleLabel.minimumScaleFactor = 0.72;
    [self.resetCountButton addTarget:self action:@selector(resetCountButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.resetCountButton];

    self.miniModeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.miniModeButton.backgroundColor = [UIColor colorWithRed:0.14 green:0.18 blue:0.26 alpha:1.0];
    self.miniModeButton.titleLabel.font = [UIFont systemFontOfSize:13.0];
    self.miniModeButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.miniModeButton.titleLabel.minimumScaleFactor = 0.72;
    self.miniModeButton.layer.cornerRadius = 10.0;
    self.miniModeButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.miniModeButton.contentEdgeInsets = UIEdgeInsetsMake(0.0, 10.0, 0.0, 0.0);
    [self.miniModeButton addTarget:self action:@selector(toggleMiniMode) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.miniModeButton];

    self.noJumpButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.noJumpButton.backgroundColor = [UIColor colorWithRed:0.14 green:0.18 blue:0.26 alpha:1.0];
    self.noJumpButton.titleLabel.font = [UIFont systemFontOfSize:13.0];
    self.noJumpButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.noJumpButton.titleLabel.minimumScaleFactor = 0.72;
    self.noJumpButton.layer.cornerRadius = 10.0;
    self.noJumpButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.noJumpButton.contentEdgeInsets = UIEdgeInsetsMake(0.0, 8.0, 0.0, 0.0);
    [self.noJumpButton addTarget:self action:@selector(toggleNoJumpMode) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.noJumpButton];

    self.restModeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.restModeButton.backgroundColor = [UIColor colorWithRed:0.14 green:0.18 blue:0.26 alpha:1.0];
    self.restModeButton.titleLabel.font = [UIFont systemFontOfSize:12.0];
    self.restModeButton.layer.cornerRadius = 10.0;
    self.restModeButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.restModeButton.contentEdgeInsets = UIEdgeInsetsMake(0.0, 8.0, 0.0, 0.0);
    [self.restModeButton addTarget:self action:@selector(toggleRestMode) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.restModeButton];

    self.restCountField = [self makeTextFieldWithPlaceholder:@"\u6b21\u6570"];
    self.restCountField.text = [self savedRestCount];
    self.restCountField.keyboardType = UIKeyboardTypeNumberPad;
    [self.restCountField addTarget:self action:@selector(restSettingFieldChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.panelView addSubview:self.restCountField];

    self.restMinutesField = [self makeTextFieldWithPlaceholder:@"\u5206\u949f"];
    self.restMinutesField.text = [self savedRestMinutes];
    self.restMinutesField.keyboardType = UIKeyboardTypeDecimalPad;
    [self.restMinutesField addTarget:self action:@selector(restSettingFieldChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.panelView addSubview:self.restMinutesField];

    self.logView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.logView.backgroundColor = [UIColor colorWithRed:0.04 green:0.06 blue:0.10 alpha:0.95];
    self.logView.textColor = [UIColor colorWithRed:0.75 green:0.87 blue:0.89 alpha:1.0];
    self.logView.font = [UIFont monospacedSystemFontOfSize:11.0 weight:UIFontWeightRegular];
    self.logView.editable = NO;
    self.logView.selectable = YES;
    self.logView.layer.cornerRadius = 12.0;
    [self.panelView addSubview:self.logView];

    self.bubbleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.bubbleButton setTitle:@"\u963f\u6770" forState:UIControlStateNormal];
    [self.bubbleButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.bubbleButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.bubbleButton.backgroundColor = [UIColor colorWithRed:0.15 green:0.58 blue:0.63 alpha:0.94];
    self.bubbleButton.layer.cornerRadius = 28.0;
    self.bubbleButton.layer.borderWidth = 2.0;
    self.bubbleButton.layer.borderColor = [UIColor colorWithRed:0.80 green:0.98 blue:0.96 alpha:1.0].CGColor;
    [self.bubbleButton addTarget:self action:@selector(toggleCollapsed) forControlEvents:UIControlEventTouchUpInside];
    [containerView addSubview:self.bubbleButton];

    self.miniView = [[UIView alloc] initWithFrame:CGRectZero];
    self.miniView.backgroundColor = [UIColor colorWithRed:0.05 green:0.08 blue:0.14 alpha:0.75];
    self.miniView.layer.cornerRadius = 12.0;
    self.miniView.layer.borderWidth = 1.0;
    self.miniView.layer.borderColor = [UIColor colorWithRed:0.26 green:0.74 blue:0.73 alpha:0.5].CGColor;
    [containerView addSubview:self.miniView];

    self.miniInfoLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.miniInfoLabel.textColor = [UIColor colorWithRed:0.85 green:0.94 blue:0.92 alpha:1.0];
    self.miniInfoLabel.font = [UIFont monospacedSystemFontOfSize:11.0 weight:UIFontWeightMedium];
    self.miniInfoLabel.numberOfLines = 3;
    [self.miniView addSubview:self.miniInfoLabel];

    UIPanGestureRecognizer *miniPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleMiniPan:)];
    [self.miniView addGestureRecognizer:miniPan];

    UITapGestureRecognizer *miniTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(miniViewTapped)];
    [self.miniView addGestureRecognizer:miniTap];

    self.riskControlLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.riskControlLabel.text = @"\u89e6\u53d1\u98ce\u63a7";
    self.riskControlLabel.textColor = [UIColor whiteColor];
    self.riskControlLabel.backgroundColor = [UIColor colorWithRed:0.90 green:0.30 blue:0.25 alpha:0.92];
    self.riskControlLabel.font = [UIFont boldSystemFontOfSize:15.0];
    self.riskControlLabel.textAlignment = NSTextAlignmentCenter;
    self.riskControlLabel.layer.cornerRadius = 10.0;
    self.riskControlLabel.clipsToBounds = YES;
    self.riskControlLabel.hidden = YES;
    [containerView addSubview:self.riskControlLabel];

    UIPanGestureRecognizer *panelPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelPan:)];
    [self.headerView addGestureRecognizer:panelPan];

    UIPanGestureRecognizer *bubblePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleBubblePan:)];
    [self.bubbleButton addGestureRecognizer:bubblePan];

    self.resizeHandle = [[UIView alloc] initWithFrame:CGRectZero];
    self.resizeHandle.backgroundColor = [UIColor colorWithRed:0.34 green:0.85 blue:0.82 alpha:0.95];
    self.resizeHandle.layer.cornerRadius = 7.0;
    [self.panelView addSubview:self.resizeHandle];

    UIPanGestureRecognizer *resizePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleResizePan:)];
    [self.resizeHandle addGestureRecognizer:resizePan];
}

- (UITextField *)makeTextFieldWithPlaceholder:(NSString *)placeholder {
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectZero];
    field.backgroundColor = [UIColor colorWithRed:0.11 green:0.14 blue:0.20 alpha:1.0];
    field.textColor = [UIColor colorWithRed:0.95 green:0.97 blue:0.98 alpha:1.0];
    field.tintColor = [UIColor colorWithRed:0.46 green:0.89 blue:0.86 alpha:1.0];
    field.font = [UIFont systemFontOfSize:13.0];
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder attributes:@{
        NSForegroundColorAttributeName: [UIColor colorWithRed:0.48 green:0.58 blue:0.67 alpha:1.0]
    }];
    field.borderStyle = UITextBorderStyleNone;
    field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 10.0, 10.0)];
    field.leftViewMode = UITextFieldViewModeAlways;
    field.layer.cornerRadius = 10.0;
    return field;
}

- (void)installPasswordVisibilityButton {
    self.passwordVisibilityButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.passwordVisibilityButton.frame = CGRectMake(0.0, 0.0, 44.0, 36.0);
    self.passwordVisibilityButton.tintColor = [UIColor colorWithRed:0.55 green:0.90 blue:0.86 alpha:1.0];
    self.passwordVisibilityButton.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
    [self.passwordVisibilityButton addTarget:self action:@selector(togglePasswordVisibility) forControlEvents:UIControlEventTouchUpInside];
    self.passwordField.rightView = self.passwordVisibilityButton;
    self.passwordField.rightViewMode = UITextFieldViewModeAlways;
    [self updatePasswordVisibilityButton];
}

- (void)setPasswordVisible:(BOOL)visible {
    if (!self.passwordField) {
        return;
    }

    NSString *password = self.passwordField.text ?: @"";
    UITextRange *selectedRange = self.passwordField.selectedTextRange;
    self.passwordField.secureTextEntry = !visible;
    self.passwordField.text = password;
    if (selectedRange) {
        self.passwordField.selectedTextRange = selectedRange;
    }
    [self updatePasswordVisibilityButton];
}

- (void)togglePasswordVisibility {
    [self setPasswordVisible:self.passwordField.secureTextEntry];
}

- (void)updatePasswordVisibilityButton {
    BOOL visible = self.passwordField && !self.passwordField.secureTextEntry;
    [self.passwordVisibilityButton setImage:nil forState:UIControlStateNormal];
    [self.passwordVisibilityButton setTitle:(visible ? @"\u9690\u85cf" : @"\u663e\u793a") forState:UIControlStateNormal];
    self.passwordVisibilityButton.accessibilityLabel = visible ? @"\u9690\u85cf\u5bc6\u7801" : @"\u663e\u793a\u5bc6\u7801";
}

- (UIButton *)makeButtonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.backgroundColor = color;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    button.layer.cornerRadius = 10.0;
    return button;
}

- (void)layoutInterface {
    if (!self.overlayWindow || !self.panelView) {
        return;
    }

    CGRect bounds = self.overlayWindow.bounds;
    self.overlayWindow.frame = bounds;

    CGSize panelSize = self.panelSize;
    panelSize.width = MIN(MAX(280.0, panelSize.width), MAX(280.0, CGRectGetWidth(bounds) - 12.0));
    panelSize.height = MIN(MAX(390.0, panelSize.height), MAX(390.0, CGRectGetHeight(bounds) - 24.0));
    self.panelSize = panelSize;
    if (CGPointEqualToPoint(self.panelOrigin, CGPointZero)) {
        self.panelOrigin = CGPointMake(18.0, MAX(96.0, CGRectGetMidY(bounds) - panelSize.height * 0.35));
    }

    CGFloat maxPanelX = MAX(8.0, CGRectGetWidth(bounds) - panelSize.width - 8.0);
    CGFloat maxPanelY = MAX(40.0, CGRectGetHeight(bounds) - panelSize.height - 20.0);
    self.panelOrigin = CGPointMake(MIN(MAX(8.0, self.panelOrigin.x), maxPanelX), MIN(MAX(48.0, self.panelOrigin.y), maxPanelY));
    self.panelView.frame = CGRectMake(self.panelOrigin.x, self.panelOrigin.y, panelSize.width, panelSize.height);

    CGFloat padding = 14.0;
    self.headerView.frame = CGRectMake(0.0, 0.0, panelSize.width, 42.0);
    UILabel *titleLabel = self.headerView.subviews.firstObject;
    titleLabel.frame = CGRectMake(padding, 0.0, 160.0, 42.0);
    self.collapseButton.frame = CGRectMake(panelSize.width - 64.0, 0.0, 56.0, 42.0);

    self.statusLabel.frame = CGRectMake(padding, 52.0, panelSize.width - padding * 2.0, 18.0);
    self.taskLabel.frame = CGRectMake(padding, 72.0, panelSize.width - padding * 2.0, 28.0);
    self.counterLabel.frame = CGRectMake(padding, 102.0, panelSize.width - padding * 2.0, 18.0);

    CGFloat squareSize = 90.0;
    CGFloat fieldWidth = panelSize.width - padding * 3.0 - squareSize;
    self.usernameField.frame = CGRectMake(padding, 128.0, fieldWidth, 36.0);
    self.passwordField.frame = CGRectZero;
    self.startTaskButton.frame = CGRectMake(CGRectGetMaxX(self.usernameField.frame) + padding, 128.0, squareSize, squareSize);
    self.intervalField.frame = CGRectMake(padding, 172.0, panelSize.width - padding * 2.0, 36.0);
    CGFloat optionGap = 8.0;
    CGFloat optionWidth = (panelSize.width - padding * 2.0 - optionGap * 2.0) / 3.0;
    self.resetCountButton.frame = CGRectMake(padding, 216.0, optionWidth, 36.0);
    self.miniModeButton.frame = CGRectMake(CGRectGetMaxX(self.resetCountButton.frame) + optionGap, 216.0, optionWidth, 36.0);
    self.noJumpButton.frame = CGRectMake(CGRectGetMaxX(self.miniModeButton.frame) + optionGap, 216.0, panelSize.width - CGRectGetMaxX(self.miniModeButton.frame) - optionGap - padding, 36.0);
    CGFloat restY = 260.0;
    CGFloat restGap = 8.0;
    CGFloat restButtonWidth = MAX(92.0, panelSize.width - padding * 2.0 - restGap * 2.0 - 116.0);
    self.restModeButton.frame = CGRectMake(padding, restY, restButtonWidth, 34.0);
    self.restCountField.frame = CGRectMake(CGRectGetMaxX(self.restModeButton.frame) + restGap, restY, 54.0, 34.0);
    self.restMinutesField.frame = CGRectMake(CGRectGetMaxX(self.restCountField.frame) + restGap, restY, 54.0, 34.0);
    CGFloat logY = 306.0;
    CGFloat logHeight = MAX(54.0, panelSize.height - logY - 16.0);
    self.logView.frame = CGRectMake(padding, logY, panelSize.width - padding * 2.0, logHeight);
    self.resizeHandle.frame = CGRectMake(panelSize.width - 18.0, panelSize.height - 18.0, 12.0, 12.0);

    if (CGPointEqualToPoint(self.bubbleOrigin, CGPointZero)) {
        self.bubbleOrigin = CGPointMake(CGRectGetWidth(bounds) - 72.0, CGRectGetMidY(bounds));
    }

    CGFloat bubbleSize = 56.0;
    CGFloat maxBubbleX = MAX(8.0, CGRectGetWidth(bounds) - bubbleSize - 8.0);
    CGFloat maxBubbleY = MAX(40.0, CGRectGetHeight(bounds) - bubbleSize - 18.0);
    self.bubbleOrigin = CGPointMake(MIN(MAX(8.0, self.bubbleOrigin.x), maxBubbleX), MIN(MAX(40.0, self.bubbleOrigin.y), maxBubbleY));
    self.bubbleButton.frame = CGRectMake(self.bubbleOrigin.x, self.bubbleOrigin.y, bubbleSize, bubbleSize);

    CGFloat miniWidth = 155.0;
    CGFloat miniHeight = 52.0;
    if (CGPointEqualToPoint(self.miniOrigin, CGPointZero)) {
        self.miniOrigin = CGPointMake(CGRectGetWidth(bounds) - miniWidth - 12.0, 60.0);
    }
    CGFloat maxMiniX = MAX(4.0, CGRectGetWidth(bounds) - miniWidth - 4.0);
    CGFloat maxMiniY = MAX(40.0, CGRectGetHeight(bounds) - miniHeight - 18.0);
    self.miniOrigin = CGPointMake(MIN(MAX(4.0, self.miniOrigin.x), maxMiniX), MIN(MAX(40.0, self.miniOrigin.y), maxMiniY));
    self.miniView.frame = CGRectMake(self.miniOrigin.x, self.miniOrigin.y, miniWidth, miniHeight);
    self.miniInfoLabel.frame = CGRectMake(8.0, 4.0, miniWidth - 16.0, miniHeight - 8.0);

    CGFloat riskLabelWidth = CGRectGetWidth(bounds) - 60.0;
    CGFloat riskLabelHeight = 44.0;
    self.riskControlLabel.frame = CGRectMake(
        (CGRectGetWidth(bounds) - riskLabelWidth) / 2.0,
        CGRectGetHeight(bounds) - riskLabelHeight - 34.0,
        riskLabelWidth,
        riskLabelHeight
    );
    self.riskControlLabel.hidden = !self.isRiskControlled;

    BOOL showMini = self.isCollapsed && self.isMiniMode;
    self.panelView.hidden = self.isCollapsed;
    self.bubbleButton.hidden = !self.isCollapsed || showMini;
    self.miniView.hidden = !showMini;
}

- (void)refreshUI {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self layoutInterface];

        NSString *modeText = self.isRunning ? @"\u8fd0\u884c\u4e2d" : @"\u5df2\u6682\u505c";
        NSString *tokenText = self.token.length ? @"\u5df2\u767b\u5f55" : @"\u672a\u767b\u5f55";
        self.statusLabel.text = [NSString stringWithFormat:@"\u72b6\u6001\uff1a%@ | %@", tokenText, modeText];

        if (self.currentTask.itemID.length && self.currentTask.shopID.length) {
            self.taskLabel.text = [NSString stringWithFormat:@"\u4efb\u52a1\uff1a\u5e97\u94fa=%@  \u5546\u54c1=%@", self.currentTask.shopID, self.currentTask.itemID];
        } else if (self.currentTask.traceID.length) {
            self.taskLabel.text = [NSString stringWithFormat:@"\u4efb\u52a1\uff1a%@", self.currentTask.traceID];
        } else {
            self.taskLabel.text = @"\u4efb\u52a1\uff1a\u6682\u65e0";
        }

        self.counterLabel.text = [NSString stringWithFormat:@"\u5df2\u4e0a\u4f20\uff1a%ld", (long)self.successCount];
        [self.startTaskButton setTitle:(self.isRunning ? @"\u505c\u6b62" : @"\u5f00\u59cb") forState:UIControlStateNormal];
        self.startTaskButton.backgroundColor = self.isRunning ? [UIColor colorWithRed:0.80 green:0.34 blue:0.22 alpha:1.0] : [UIColor colorWithRed:0.19 green:0.44 blue:0.78 alpha:1.0];

        NSString *miniTitle = self.isMiniMode ? @"[x] \u8ff7\u4f60" : @"[ ] \u8ff7\u4f60";
        [self.miniModeButton setTitle:miniTitle forState:UIControlStateNormal];
        [self.miniModeButton setTitleColor:(self.isMiniMode ? [UIColor colorWithRed:0.46 green:0.89 blue:0.86 alpha:1.0] : [UIColor colorWithRed:0.55 green:0.62 blue:0.70 alpha:1.0]) forState:UIControlStateNormal];

        NSString *noJumpTitle = self.noJumpEnabled ? @"[x] \u4e0d\u8df3\u8f6c" : @"[ ] \u4e0d\u8df3\u8f6c";
        [self.noJumpButton setTitle:noJumpTitle forState:UIControlStateNormal];
        self.noJumpButton.selected = self.noJumpEnabled;
        self.noJumpButton.backgroundColor = self.noJumpEnabled ? [UIColor colorWithRed:0.12 green:0.31 blue:0.28 alpha:1.0] : [UIColor colorWithRed:0.14 green:0.18 blue:0.26 alpha:1.0];
        [self.noJumpButton setTitleColor:(self.noJumpEnabled ? [UIColor colorWithRed:0.46 green:0.89 blue:0.86 alpha:1.0] : [UIColor colorWithRed:0.55 green:0.62 blue:0.70 alpha:1.0]) forState:UIControlStateNormal];

        if (self.isResting) {
            if (self.nextFireDate) {
                NSTimeInterval remaining = MAX(0.0, [self.nextFireDate timeIntervalSinceNow]);
                NSInteger minutes = (NSInteger)(remaining / 60.0);
                NSInteger seconds = (NSInteger)remaining % 60;
                self.counterLabel.text = [NSString stringWithFormat:@"\u5df2\u4e0a\u4f20\uff1a%ld | \u4f11\u606f %02ld:%02ld", (long)self.successCount, (long)minutes, (long)seconds];
            }
            [self.startTaskButton setTitle:@"\u4f11\u606f\u4e2d" forState:UIControlStateNormal];
            self.startTaskButton.backgroundColor = [UIColor colorWithRed:0.34 green:0.39 blue:0.47 alpha:1.0];
        }

        NSString *restTitle = self.isRestModeEnabled ? @"\u4f11\u606f\uff1a\u5f00" : @"\u4f11\u606f\uff1a\u5173";
        [self.restModeButton setTitle:restTitle forState:UIControlStateNormal];
        [self.restModeButton setTitleColor:(self.isRestModeEnabled ? [UIColor colorWithRed:0.46 green:0.89 blue:0.86 alpha:1.0] : [UIColor colorWithRed:0.55 green:0.62 blue:0.70 alpha:1.0]) forState:UIControlStateNormal];

        [self updateMiniViewContent];
    });
}

- (void)appendLog:(NSString *)message {
    if (!message.length) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.dateFormat = @"HH:mm:ss";
        NSString *timestamp = [formatter stringFromDate:[NSDate date]];
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", timestamp, message];
        NSString *existing = self.logView.text ?: @"";
        NSString *combined = [existing stringByAppendingString:line];

        NSArray<NSString *> *lines = [combined componentsSeparatedByString:@"\n"];
        if (lines.count > 80) {
            NSRange keepRange = NSMakeRange(MAX((NSInteger)lines.count - 81, 0), MIN((NSInteger)80, (NSInteger)lines.count - 1));
            NSArray<NSString *> *tail = [lines subarrayWithRange:keepRange];
            combined = [[tail componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
        }

        self.logView.text = combined;
        NSRange bottom = NSMakeRange(self.logView.text.length, 0);
        [self.logView scrollRangeToVisible:bottom];
    });
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    (void)note;
    [self ensureOverlay];
    [self refreshUI];
}

- (void)applicationWillResignActive:(NSNotification *)note {
    (void)note;
    [self persistDefaults];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.passwordField) {
        [textField resignFirstResponder];
        [self saveCredentials];
        return NO;
    }
    if (textField == self.restCountField || textField == self.restMinutesField) {
        [textField resignFirstResponder];
        [self restSettingFieldChanged:textField];
        return NO;
    }
    if (textField == self.intervalField) {
        [textField resignFirstResponder];
        [self intervalFieldChanged:textField];
        return NO;
    }
    [textField resignFirstResponder];
    return YES;
}

- (void)toggleCollapsed {
    self.isCollapsed = !self.isCollapsed;
    [self persistDefaults];
    [self refreshUI];
}

- (void)handlePanelPan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.overlayWindow.rootViewController.view];
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateEnded) {
        CGPoint origin = self.panelOrigin;
        origin.x += translation.x;
        origin.y += translation.y;
        self.panelOrigin = origin;
        [gesture setTranslation:CGPointZero inView:self.overlayWindow.rootViewController.view];
        [self layoutInterface];
    }
}

- (void)handleBubblePan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.overlayWindow.rootViewController.view];
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateEnded) {
        CGPoint origin = self.bubbleOrigin;
        origin.x += translation.x;
        origin.y += translation.y;
        self.bubbleOrigin = origin;
        [gesture setTranslation:CGPointZero inView:self.overlayWindow.rootViewController.view];
        [self layoutInterface];
    }
}

- (void)handleResizePan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.overlayWindow.rootViewController.view];
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateEnded) {
        CGSize size = self.panelSize;
        size.width += translation.x;
        size.height += translation.y;
        self.panelSize = size;
        [gesture setTranslation:CGPointZero inView:self.overlayWindow.rootViewController.view];
        [self layoutInterface];
        if (gesture.state == UIGestureRecognizerStateEnded) {
            [self persistDefaults];
        }
    }
}

- (void)intervalFieldChanged:(UITextField *)textField {
    (void)textField;
    [self persistDefaults];
}

- (void)restSettingFieldChanged:(UITextField *)textField {
    (void)textField;
    [self persistDefaults];
}

- (void)startTaskButtonTapped {
    [self saveCredentials];
    self.isRunning = !self.isRunning;
    [self persistDefaults];
    [self refreshUI];

    if (self.isRunning) {
        self.isRiskControlled = NO;
        self.isResting = NO;
        self.consecutivePDPFailures = 0;
        self.token = nil;
        [self persistDefaults];
        [self appendLog:@"\u5df2\u5f00\u59cb\uff0c\u6b63\u5728\u767b\u5f55"];
        [self loginWithCompletion:^(BOOL success) {
            if (success) {
                [self startHeartbeatWithCompletion:^(BOOL allowed) {
                    if (allowed && self.isRunning) {
                        [self scheduleNextTaskCycleWithReason:nil immediate:YES];
                    }
                }];
            } else {
                [self stopRunningWithReason:nil];
            }
        }];
    } else {
        [self.pollTimer invalidate];
        self.pollTimer = nil;
        self.nextFireDate = nil;
        self.isResting = NO;
        [self stopCountdownTimer];
        [self stopHeartbeat];
        [self appendLog:@"\u5df2\u505c\u6b62"];
    }
}

- (void)loginButtonTapped {
    [self saveCredentials];
    [self loginWithCompletion:^(BOOL success) {
        if (success && self.isRunning) {
            [self startHeartbeatWithCompletion:^(BOOL allowed) {
                if (allowed && self.isRunning) {
                    [self scheduleNextTaskCycleWithReason:nil immediate:YES];
                }
            }];
        }
    }];
}

- (void)runButtonTapped {
    self.isRunning = !self.isRunning;
    [self persistDefaults];
    [self refreshUI];

    if (self.isRunning) {
        [self appendLog:@"\u5df2\u5f00\u59cb"];
        [self refreshPollingState];
        [self startHeartbeatWithCompletion:^(BOOL allowed) {
            if (allowed && self.isRunning) {
                [self scheduleFetchSoon];
            }
        }];
    } else {
        [self appendLog:@"\u5df2\u505c\u6b62"];
        [self stopHeartbeat];
        [self refreshPollingState];
    }
}

- (void)fetchTaskButtonTapped {
    [self fetchTaskIfPossibleForce:YES];
}

- (void)openTaskButtonTapped {
    if (!self.currentTask) {
        [self appendLog:@"\u6682\u65e0\u4efb\u52a1"];
        return;
    }
    [self openCurrentTask];
}

- (void)resetCountButtonTapped {
    self.successCount = 0;
    self.lastRestSuccessCount = 0;
    [self persistDefaults];
    [self refreshUI];
    [self appendLog:@"\u8ba1\u6570\u5df2\u6e05\u96f6"];
}

- (void)refreshPollingState {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
}

- (void)pollTimerFired {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.nextFireDate = nil;
    [self stopCountdownTimer];
    if (!self.isRunning) {
        return;
    }
    if (self.isResting) {
        self.isResting = NO;
        [self appendLog:@"\u4f11\u606f\u7ed3\u675f\uff0c\u7ee7\u7eed\u4efb\u52a1"];
        [self persistDefaults];
        [self refreshUI];
    }
    if (self.currentTask) {
        [self openCurrentTask];
        return;
    }
    [self fetchTaskIfPossibleForce:NO];
}

- (void)scheduleFetchSoon {
    [self scheduleNextTaskCycleWithReason:nil immediate:YES];
}

- (void)toggleMiniMode {
    self.isMiniMode = !self.isMiniMode;
    [self persistDefaults];
    [self refreshUI];
}

- (void)toggleNoJumpMode {
    self.noJumpEnabled = !self.noJumpEnabled;
    [self persistDefaults];
    [self refreshUI];
    [self appendLog:(self.noJumpEnabled ? @"\u4e0d\u8df3\u8f6c\u5df2\u5f00\u542f" : @"\u4e0d\u8df3\u8f6c\u5df2\u5173\u95ed")];

    if (self.isRunning && self.currentTask && !self.submittingCurrentTask) {
        if (self.noJumpEnabled) {
            self.waitingForPDP = NO;
            [self requestCurrentTaskDirectly];
        } else {
            if (self.directShopeeSession) {
                [self.directShopeeSession invalidateAndCancel];
                self.directShopeeSession = nil;
            }
            self.waitingForPDP = NO;
            self.directFetchInProgress = NO;
            self.currentDirectPDPURLString = nil;
            [self openCurrentTask];
        }
    }
}

- (void)toggleRestMode {
    self.isRestModeEnabled = !self.isRestModeEnabled;
    if (self.isRestModeEnabled) {
        self.lastRestSuccessCount = self.successCount;
    } else if (self.isResting) {
        self.isResting = NO;
        [self.pollTimer invalidate];
        self.pollTimer = nil;
        self.nextFireDate = nil;
        [self stopCountdownTimer];
        if (self.isRunning) {
            [self scheduleNextTaskCycleWithReason:@"\u4f11\u606f\u5df2\u5173\u95ed" immediate:YES];
        }
    }
    [self persistDefaults];
    [self refreshUI];
}

- (void)miniViewTapped {
    self.isCollapsed = NO;
    [self persistDefaults];
    [self refreshUI];
}

- (void)handleMiniPan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.overlayWindow.rootViewController.view];
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateEnded) {
        CGPoint origin = self.miniOrigin;
        origin.x += translation.x;
        origin.y += translation.y;
        self.miniOrigin = origin;
        [gesture setTranslation:CGPointZero inView:self.overlayWindow.rootViewController.view];
        [self layoutInterface];
    }
}

- (void)updateMiniViewContent {
    NSString *status = self.isRunning ? @"\u8fd0\u884c\u4e2d" : @"\u5df2\u6682\u505c";
    NSString *count = [NSString stringWithFormat:@"\u5b8c\u6210:%ld", (long)self.successCount];
    NSString *countdown = @"";
    if (self.nextFireDate && self.isRunning) {
        NSTimeInterval remaining = [self.nextFireDate timeIntervalSinceNow];
        if (remaining > 0.0) {
            countdown = [NSString stringWithFormat:@" | %.0fs", remaining];
        }
    }
    self.miniInfoLabel.text = [NSString stringWithFormat:@"%@ | %@%@", status, count, countdown];
}

- (void)startCountdownTimer {
    [self stopCountdownTimer];
    if (!self.isMiniMode && !self.isResting) {
        return;
    }
    self.countdownTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(countdownTick) userInfo:nil repeats:YES];
}

- (void)stopCountdownTimer {
    [self.countdownTimer invalidate];
    self.countdownTimer = nil;
}

- (void)countdownTick {
    if (self.isResting) {
        [self refreshUI];
    }
    [self updateMiniViewContent];
    if (!self.nextFireDate || [self.nextFireDate timeIntervalSinceNow] <= 0.0) {
        [self stopCountdownTimer];
    }
}

- (void)installCaptureHooksIfNeeded {
    if (SHPGenericHooksInstalled) {
        [self installShopeeSpecificHooksIfNeeded];
        return;
    }

    SHPGenericHooksInstalled = YES;

    @try {
        Class sessionClass = objc_getClass("NSURLSession");
        if (sessionClass) {
            MSHookMessageEx(sessionClass, @selector(dataTaskWithRequest:completionHandler:), (IMP)&SHPNSURLSessionDataTaskWithRequestHook, &SHPOriginalNSURLSessionDataTaskWithRequestIMP);
            MSHookMessageEx(sessionClass, @selector(dataTaskWithURL:completionHandler:), (IMP)&SHPNSURLSessionDataTaskWithURLHook, &SHPOriginalNSURLSessionDataTaskWithURLIMP);
            Class sessionMetaClass = object_getClass(sessionClass);
            if (sessionMetaClass) {
                MSHookMessageEx(sessionMetaClass, @selector(sessionWithConfiguration:delegate:delegateQueue:), (IMP)&SHPSessionWithConfigDelegateHook, &SHPOriginalSessionWithConfigDelegateIMP);
            }
        }

        Class jsonClass = objc_getClass("NSJSONSerialization");
        if (jsonClass) {
            MSHookMessageEx(object_getClass(jsonClass), @selector(JSONObjectWithData:options:error:), (IMP)&SHPNSJSONSerializationJSONObjectWithDataHook, &SHPOriginalNSJSONSerializationJSONObjectWithDataIMP);
        }

        [self appendLog:@"\u6293\u53d6\u5df2\u5f00\u542f\uff0c\u7b49\u5f85PDP\u6570\u636e"];
        [self installShopeeSpecificHooksIfNeeded];
    } @catch (NSException *exception) {
        SHPGenericHooksInstalled = NO;
        [self appendLog:[NSString stringWithFormat:@"\u6293\u53d6\u5f00\u542f\u5931\u8d25\uff1a%@", exception.reason ?: exception.description]];
    }
}

- (void)installShopeeSpecificHooksIfNeeded {
    if (!kSHPEnableShopeeSpecificHooks || SHPShopeeSpecificHooksInstalled) {
        return;
    }

    @try {
        SHPInstallShopeeSpecificHooks();
        SHPShopeeSpecificHooksInstalled = YES;
        [self appendLog:@"\u865e\u76ae\u56de\u8c03\u6293\u53d6\u5df2\u5f00\u542f"];
    } @catch (NSException *exception) {
        [self appendLog:[NSString stringWithFormat:@"\u865e\u76ae\u56de\u8c03\u6293\u53d6\u5931\u8d25\uff1a%@", exception.reason ?: exception.description]];
    }
}

- (void)scheduleNextTaskCycleWithReason:(NSString *)reason immediate:(BOOL)immediate {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self scheduleNextTaskCycleWithReason:reason immediate:immediate];
        });
        return;
    }

    [self.pollTimer invalidate];
    self.pollTimer = nil;

    if (!self.isRunning) {
        return;
    }

    NSTimeInterval delay = immediate ? 0.2 : [self randomTaskDelay];
    if (!immediate) {
        [self appendLog:[NSString stringWithFormat:@"%.0f\u79d2\u540e\u83b7\u53d6\u4e0b\u4e2a\u4efb\u52a1", delay]];
    }

    self.nextFireDate = [NSDate dateWithTimeIntervalSinceNow:delay];
    [self startCountdownTimer];

    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:delay target:self selector:@selector(pollTimerFired) userInfo:nil repeats:NO];
}

- (BOOL)scheduleRestIfNeededAfterSuccess {
    if (!self.isRunning || !self.isRestModeEnabled || self.isResting) {
        return NO;
    }

    NSInteger threshold = [self currentRestCountThreshold];
    NSInteger completedSinceRest = self.successCount - self.lastRestSuccessCount;
    if (completedSinceRest < threshold) {
        return NO;
    }

    NSTimeInterval delay = [self currentRestDuration];
    self.isResting = YES;
    self.lastRestSuccessCount = self.successCount;
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.nextFireDate = [NSDate dateWithTimeIntervalSinceNow:delay];
    [self startCountdownTimer];
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:delay target:self selector:@selector(pollTimerFired) userInfo:nil repeats:NO];
    [self persistDefaults];
    [self refreshUI];
    [self appendLog:[NSString stringWithFormat:@"\u6bcf\u5b8c\u6210%ld\u5355\u4f11\u606f%.0f\u5206\u949f", (long)threshold, delay / 60.0]];
    return YES;
}

- (void)sendJSONRequestToURL:(NSString *)urlString
                      method:(NSString *)method
                        body:(NSDictionary *)body
                  authorized:(BOOL)authorized
                  completion:(void (^)(NSInteger statusCode, id jsonObject, NSData *data, NSError *error))completion {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        if (completion) {
            completion(0, nil, nil, [NSError errorWithDomain:@"SHPPlugin" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"invalid URL"}]);
        }
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method ?: @"GET";
    if (body || [[request.HTTPMethod uppercaseString] isEqualToString:@"POST"]) {
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    if ([urlString isEqualToString:kSHPTakeTaskURL]) {
        [request setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"];
    } else {
        [request setValue:@"*/*" forHTTPHeaderField:@"Accept"];
    }
    if ([urlString isEqualToString:kSHPLoginURL]) {
        [request setValue:@"keep-alive" forHTTPHeaderField:@"Connection"];
    }
    if (authorized && self.token.length) {
        [request setValue:[NSString stringWithFormat:@"Bearer %@", self.token] forHTTPHeaderField:@"Authorization"];
    }
    NSString *dispatchID = [self currentDispatchID];
    if (dispatchID.length) {
        [request setValue:dispatchID forHTTPHeaderField:@"X-Ajie-Dispatch-ID"];
        [request setValue:dispatchID forHTTPHeaderField:@"X-Dispatch-ID"];
    }
    if (self.deviceID.length) {
        [request setValue:self.deviceID forHTTPHeaderField:@"X-Ajie-Device-ID"];
    }
    [request setValue:@"ajie-ios" forHTTPHeaderField:@"X-Ajie-Client"];

    if (body) {
        NSError *jsonError = nil;
        NSData *bodyData = [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonError];
        if (!jsonError && bodyData.length) {
            request.HTTPBody = bodyData;
        }
    }

    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger statusCode = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            statusCode = ((NSHTTPURLResponse *)response).statusCode;
        }

        id jsonObject = nil;
        if (data.length) {
            jsonObject = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        }

        if (completion) {
            SHPDispatchOnMainThread(^{
                completion(statusCode, jsonObject, data, error);
            });
        }
    }];
    [task resume];
}

- (void)sendGzippedJSONRequestToURL:(NSString *)urlString
                               body:(NSDictionary *)body
                         completion:(void (^)(NSInteger statusCode, id jsonObject, NSData *data, NSError *error))completion {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        if (completion) {
            completion(0, nil, nil, [NSError errorWithDomain:@"SHPPlugin" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"invalid URL"}]);
        }
        return;
    }

    NSError *jsonError = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:(body ?: @{}) options:0 error:&jsonError];
    NSData *gzippedData = jsonError ? nil : SHPGzipData(jsonData);
    if (!gzippedData.length) {
        if (completion) {
            completion(0, nil, nil, jsonError ?: [NSError errorWithDomain:@"SHPPlugin" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"gzip failed"}]);
        }
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    request.HTTPBody = gzippedData;
    [request setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"gzip" forHTTPHeaderField:@"Content-Encoding"];
    [request setValue:@"*/*" forHTTPHeaderField:@"Accept"];

    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger statusCode = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            statusCode = ((NSHTTPURLResponse *)response).statusCode;
        }

        id jsonObject = nil;
        if (data.length) {
            jsonObject = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        }

        if (completion) {
            SHPDispatchOnMainThread(^{
                completion(statusCode, jsonObject, data, error);
            });
        }
    }];
    [task resume];
}

- (NSString *)extractTokenFromObject:(id)object {
    NSDictionary *root = SHPDictionaryValue(object);
    NSDictionary *data = SHPDictionaryValue(root[@"data"]);
    NSString *exactToken = SHPStringValue(data[@"token"]);
    if (exactToken.length) {
        return exactToken;
    }

    NSArray<NSString *> *candidates = @[@"access_token", @"token", @"jwt", @"accessToken"];
    NSString *direct = SHPFindStringForKeys(object, candidates);
    if (direct.length) {
        return direct;
    }

    NSString *raw = SHPJSONStringFromObject(object);
    if (!raw.length) {
        return nil;
    }

    NSString *regexToken = SHPRegexFirstMatch(raw, @"\"(?:access_token|accessToken|token|jwt)\"\\s*:\\s*\"([^\"]+)\"", 1);
    return regexToken;
}

- (void)clearPendingSubmissionState {
    self.pendingSubmitJSONString = nil;
    self.pendingSubmitSourceURL = nil;
    self.waitingForPDP = NO;
    self.directFetchInProgress = NO;
    self.currentDirectPDPURLString = nil;
}

- (NSString *)api2Number {
    return @"";
}

- (NSDictionary *)controlPayloadWithAction:(NSString *)action username:(NSString *)username extra:(NSDictionary *)extra {
    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    if (action.length) {
        payload[@"act"] = action;
    }
    NSString *resolvedAccountId = SHPStringValue(username) ?: SHPStringValue(self.usernameField.text) ?: [self savedUsername];
    if (resolvedAccountId.length) {
        payload[@"username"] = resolvedAccountId;
        payload[@"accountId"] = resolvedAccountId;
        payload[@"account_id"] = resolvedAccountId;
        payload[@"plugin_account_id"] = resolvedAccountId;
        payload[@"dispatch_id"] = resolvedAccountId;
    }
    if (self.deviceID.length) {
        payload[@"device_id"] = self.deviceID;
        payload[@"fingerprint_key"] = self.deviceID;
        payload[@"client_instance_id"] = self.deviceID;
        payload[@"clientInstanceId"] = self.deviceID;
    }
    if (self.groupID.length) {
        payload[@"group_id"] = self.groupID;
    } else if (resolvedAccountId.length) {
        payload[@"group_id"] = resolvedAccountId;
    }
    if (self.token.length) {
        payload[@"token"] = self.token;
        payload[@"auth_token"] = self.token;
        payload[@"plugin_token"] = self.token;
    }
    payload[@"api_type"] = @1;
    payload[@"client"] = @"ajie-ios";
    payload[@"client_name"] = SHPClientName();
    payload[@"source"] = @"ios_plugin";
    payload[@"platform"] = @"ios";
    payload[@"device_type"] = @"ios";
    payload[@"device_label"] = @"ios_plugin";
    payload[@"bundle_id"] = kSHPBundleID;
    payload[@"appVersion"] = kSHPSubmitAppVersion;
    payload[@"plugin_version"] = kSHPSubmitAppVersion;
    if (extra.count) {
        [payload addEntriesFromDictionary:extra];
    }
    return payload.copy;
}

- (BOOL)responseObjectAllowsAccess:(id)object {
    NSDictionary *dict = SHPDictionaryValue(object);
    if (!dict.count) {
        return YES;
    }

    id allowedValue = dict[@"allowed"];
    if ([allowedValue respondsToSelector:@selector(boolValue)] && ![allowedValue boolValue]) {
        return NO;
    }

    NSString *code = SHPStringValue(dict[@"code"]);
    if ([code isEqualToString:@"403"]) {
        return NO;
    }

    id okValue = dict[@"ok"];
    if ([okValue respondsToSelector:@selector(boolValue)] && ![okValue boolValue]) {
        return NO;
    }

    id successValue = dict[@"success"];
    if ([successValue respondsToSelector:@selector(boolValue)] && ![successValue boolValue]) {
        return NO;
    }

    return YES;
}

- (NSString *)messageFromResponseObject:(id)object fallback:(NSString *)fallback {
    NSDictionary *dict = SHPDictionaryValue(object);
    NSString *message = SHPStringValue(dict[@"msg"]) ?: SHPStringValue(dict[@"message"]) ?: SHPFindStringForKeys(object, @[@"msg", @"message", @"error"]);
    return message.length ? message : fallback;
}

- (void)stopRunningWithReason:(NSString *)reason {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stopRunningWithReason:reason];
        });
        return;
    }

    self.isRunning = NO;
    self.isResting = NO;
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.nextFireDate = nil;
    [self stopCountdownTimer];
    [self stopHeartbeat];
    [self persistDefaults];
    [self refreshUI];
    if (reason.length) {
        [self appendLog:reason];
    }
}

- (void)sendHeartbeatWithCompletion:(void (^)(BOOL allowed))completion {
    NSString *username = [self currentDispatchID];
    NSDictionary *payload = [self controlPayloadWithAction:@"heartbeat" username:username extra:nil];
    [self sendJSONRequestToURL:kSHPHeartbeatURL method:@"POST" body:payload authorized:YES completion:^(NSInteger statusCode, id jsonObject, NSData *data, NSError *error) {
        (void)data;
        if (error) {
            [self appendLog:[NSString stringWithFormat:@"\u5fc3\u8df3\u5931\u8d25\uff1a%@", error.localizedDescription ?: @"\u9519\u8bef"]];
            if (completion) {
                completion(YES);
            }
            return;
        }

        if (![self responseObjectAllowsAccess:jsonObject]) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:[NSString stringWithFormat:@"Heartbeat rejected HTTP=%ld", (long)statusCode]];
            [self stopRunningWithReason:[NSString stringWithFormat:@"\u8d26\u53f7\u6216\u8bbe\u5907\u672a\u6388\u6743\uff1a%@", message]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        if (completion) {
            completion(YES);
        }
    }];
}

- (void)heartbeatTimerFired {
    if (!self.isRunning) {
        [self stopHeartbeat];
        return;
    }
    [self sendHeartbeatWithCompletion:nil];
}

- (void)startHeartbeatWithCompletion:(void (^)(BOOL allowed))completion {
    [self stopHeartbeat];
    if (!self.isRunning) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    [self sendHeartbeatWithCompletion:^(BOOL allowed) {
        if (allowed && self.isRunning) {
            self.heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:kSHPHeartbeatInterval target:self selector:@selector(heartbeatTimerFired) userInfo:nil repeats:YES];
        }
        if (completion) {
            completion(allowed);
        }
    }];
}

- (void)startHeartbeat {
    [self startHeartbeatWithCompletion:nil];
}

- (void)stopHeartbeat {
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer = nil;
}

- (void)finishCurrentTaskAndContinueWithSuccess:(BOOL)success reason:(NSString *)reason {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishCurrentTaskAndContinueWithSuccess:success reason:reason];
        });
        return;
    }

    self.submittingCurrentTask = NO;
    if (success) {
        self.successCount += 1;
    }

    self.currentTask = nil;
    [self clearPendingSubmissionState];
    [self persistDefaults];
    [self refreshUI];

    if (success) {
        [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u6210\u529f #%ld", (long)self.successCount]];
    } else if (reason.length) {
        [self appendLog:reason];
    }

    if (success && [self scheduleRestIfNeededAfterSuccess]) {
        return;
    }

    if (self.isRunning) {
        [self scheduleNextTaskCycleWithReason:(success ? @"\u4efb\u52a1\u5b8c\u6210" : @"\u4efb\u52a1\u5931\u8d25\uff0c\u91cd\u8bd5") immediate:NO];
    }
}

- (void)loginApi1WithUsername:(NSString *)username password:(NSString *)password completion:(void (^)(BOOL success))completion {
    [self appendLog:@"API1 \u767b\u5f55\u4e2d..."];
    NSDictionary *loginBody = [self controlPayloadWithAction:@"api1_login" username:username extra:@{@"password": password}];
    [self sendJSONRequestToURL:kSHPLoginURL method:@"POST" body:loginBody authorized:NO completion:^(NSInteger statusCode, id jsonObject, NSData *data, NSError *error) {
        if (error) {
            [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u5931\u8d25\uff1a%@", error.localizedDescription ?: @"\u9519\u8bef"]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        if (![self responseObjectAllowsAccess:jsonObject]) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:[NSString stringWithFormat:@"HTTP=%ld", (long)statusCode]];
            [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u88ab\u62d2\u7edd\uff1a%@", message]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        NSString *token = [self extractTokenFromObject:jsonObject];
        if (!token.length && data.length) {
            NSString *rawString = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            token = SHPRegexFirstMatch(rawString, @"\"(?:access_token|accessToken|token|jwt)\"\\s*:\\s*\"([^\"]+)\"", 1);
        }

        if (!token.length) {
        [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u5931\u8d25 HTTP=%ld", (long)statusCode]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        self.token = token;
        self.groupID = nil;
        self.apiType = 1;
        [self persistDefaults];
        [self appendLog:@"API1 \u767b\u5f55\u6210\u529f"];
        [self refreshUI];
        if (completion) {
            completion(YES);
        }
    }];
}

- (void)loginWithCompletion:(void (^)(BOOL success))completion {
    NSString *dispatchID = [self currentDispatchID];
    if (!dispatchID.length) {
        [self appendLog:@"\u8bf7\u586b\u5199\u4e0b\u53d1ID"];
        [self refreshUI];
        if (completion) {
            completion(NO);
        }
        return;
    }

    [self saveCredentials];
    [self appendLog:@"\u4e0b\u53d1ID\u767b\u5f55\u4e2d..."];
    NSDictionary *loginBody = [self controlPayloadWithAction:@"api1_login" username:dispatchID extra:nil];
    [self sendJSONRequestToURL:kSHPLoginURL method:@"POST" body:loginBody authorized:NO completion:^(NSInteger statusCode, id jsonObject, NSData *data, NSError *error) {
        if (error) {
            [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u5931\u8d25\uff1a%@", error.localizedDescription ?: @"\u9519\u8bef"]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        if (statusCode < 200 || statusCode >= 300 || ![self responseObjectAllowsAccess:jsonObject]) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:[NSString stringWithFormat:@"HTTP=%ld", (long)statusCode]];
            [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u88ab\u62d2\u7edd\uff1a%@", message ?: @"-"]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        NSString *token = [self extractTokenFromObject:jsonObject];
        if (!token.length && data.length) {
            NSString *rawString = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            token = SHPRegexFirstMatch(rawString, @"\"(?:access_token|accessToken|token|jwt)\"\\s*:\\s*\"([^\"]+)\"", 1);
        }

        if (!token.length) {
        [self appendLog:[NSString stringWithFormat:@"\u767b\u5f55\u5931\u8d25 HTTP=%ld", (long)statusCode]];
            if (completion) {
                completion(NO);
            }
            return;
        }

        NSDictionary *root = SHPDictionaryValue(jsonObject);
        NSDictionary *respData = SHPDictionaryValue(root[@"data"]);
        NSString *accountId = SHPStringValue(respData[@"accountId"]) ?: SHPStringValue(respData[@"account_id"]) ?: SHPStringValue(respData[@"groupId"]) ?: dispatchID;
        self.token = token;
        self.groupID = accountId.length ? accountId : dispatchID;
        self.apiType = 1;
        [self persistDefaults];
        [self appendLog:@"\u4e0b\u53d1ID\u767b\u5f55\u6210\u529f"];
        [self refreshUI];
        if (completion) {
            completion(YES);
        }
    }];
}

- (SHPTask *)buildTaskFromResponseObject:(id)object {
    if (!object || object == [NSNull null]) {
        return nil;
    }

    NSDictionary *root = SHPDictionaryValue(object);
    NSDictionary *payload = root;
    if (root.count) {
        NSString *code = SHPStringValue(root[@"code"]);
        NSDictionary *data = SHPDictionaryValue(root[@"data"]);
        NSDictionary *rootTask = SHPDictionaryValue(root[@"task"]);
        if (data) {
            if (code.length && ![code isEqualToString:@"200"]) {
                return nil;
            }
            NSDictionary *dataTask = SHPDictionaryValue(data[@"task"]);
            payload = dataTask.count ? dataTask : data;
        } else if (rootTask.count) {
            payload = rootTask;
        }
    }

    SHPTask *task = [SHPTask new];
    task.rawPayload = payload ?: object;

    task.traceID = SHPStringValue(payload[@"taskId"]) ?: SHPFindStringForKeys(payload, @[@"deal_id", @"dealId", @"trace_id", @"traceId", @"request_id", @"requestId", @"task_id", @"taskId", @"tid", @"id"]);
    task.itemID = SHPStringValue(payload[@"itemId"]) ?: SHPStringValue(payload[@"item_id"]) ?: SHPFindStringForKeys(payload, @[@"item_id", @"itemid", @"itemId"]);
    task.shopID = SHPStringValue(payload[@"shopId"]) ?: SHPStringValue(payload[@"shop_id"]) ?: SHPFindStringForKeys(payload, @[@"shop_id", @"shopid", @"shopId"]);
    task.productURL = SHPStringValue(payload[@"taskUrl"]) ?: SHPStringValue(payload[@"task_url"]) ?: SHPFindStringForKeys(payload, @[@"url", @"link", @"product_url", @"target_url", @"jump_url", @"task_url", @"taskUrl"]);
    task.pdpURL = SHPStringValue(payload[@"pdpUrl"]) ?: SHPStringValue(payload[@"pdp_url"]) ?: SHPFindStringForKeys(payload, @[@"pdp_url", @"pdpUrl", @"detail_url", @"detailUrl", @"api_url", @"apiUrl"]);

    if (task.productURL.length) {
        NSDictionary *ids = SHPExtractIDsFromString(task.productURL);
        if (!task.itemID.length) {
            task.itemID = ids[@"item_id"];
        }
        if (!task.shopID.length) {
            task.shopID = ids[@"shop_id"];
        }
        if (!task.pdpURL.length && [task.productURL containsString:@"/api/v4/pdp/get"]) {
            task.pdpURL = task.productURL;
        }
    }

    if (task.pdpURL.length) {
        NSDictionary *ids = SHPExtractIDsFromString(task.pdpURL);
        if (!task.itemID.length) {
            task.itemID = ids[@"item_id"];
        }
        if (!task.shopID.length) {
            task.shopID = ids[@"shop_id"];
        }
    }

    if (task.shopID.length && task.itemID.length) {
        task.productURL = SHPBuildProductURL(task.shopID, task.itemID);
    } else if (!task.productURL.length) {
        task.productURL = SHPBuildProductURL(task.shopID, task.itemID);
    }

    if (!task.pdpURL.length) {
        task.pdpURL = SHPBuildPDPURL(task.shopID, task.itemID);
    }

    if (!task.traceID.length) {
        task.traceID = NSUUID.UUID.UUIDString;
    }

    if (!task.itemID.length || !task.shopID.length) {
        return nil;
    }
    return task;
}

- (SHPTask *)buildApi2TaskFromResponseObject:(id)object {
    NSDictionary *root = SHPDictionaryValue(object);
    if (!root.count) {
        return nil;
    }
    id okValue = root[@"ok"];
    if ([okValue respondsToSelector:@selector(boolValue)] && ![okValue boolValue]) {
        return nil;
    }

    NSDictionary *taskData = SHPDictionaryValue(root[@"TaskData"]);
    if (!taskData.count) {
        return nil;
    }

    SHPTask *task = [SHPTask new];
    task.rawPayload = taskData;
    task.productURL = SHPStringValue(taskData[@"Url"]) ?: SHPFindStringForKeys(taskData, @[@"url", @"Url"]);
    NSDictionary *taskInfo = SHPDictionaryValue(taskData[@"Task"]);
    task.traceID = SHPStringValue(taskInfo[@"ID"]) ?: SHPStringValue(taskInfo[@"id"]) ?: NSUUID.UUID.UUIDString;

    if (task.productURL.length) {
        NSDictionary *ids = SHPExtractIDsFromString(task.productURL);
        if (!ids.count) {
            ids = SHPExtractTrailingPathIDs(task.productURL);
        }
        task.shopID = ids[@"shop_id"];
        task.itemID = ids[@"item_id"];
    }
    if (task.shopID.length && task.itemID.length) {
        task.productURL = SHPBuildProductURL(task.shopID, task.itemID);
    } else if (!task.productURL.length) {
        task.productURL = SHPBuildProductURL(task.shopID, task.itemID);
    }
    task.pdpURL = SHPBuildPDPURL(task.shopID, task.itemID);
    if (!task.itemID.length || !task.shopID.length) {
        return nil;
    }
    return task;
}

- (void)fetchTaskIfPossibleForce:(BOOL)force {
    if (self.requestInFlight || self.submittingCurrentTask) {
        return;
    }

    if (self.currentTask) {
        if (force) {
            [self appendLog:@"\u5df2\u6709\u4efb\u52a1"];
        }
        return;
    }

    if (!self.token.length) {
        [self appendLog:@"\u81ea\u52a8\u767b\u5f55"];
        [self loginWithCompletion:^(BOOL success) {
            if (success) {
                [self fetchTaskIfPossibleForce:force];
            } else if (self.isRunning) {
                [self scheduleNextTaskCycleWithReason:@"\u767b\u5f55\u5931\u8d25" immediate:NO];
            }
        }];
        return;
    }

    NSString *dispatchID = [self currentDispatchID];
    NSDictionary *takeBody = [self controlPayloadWithAction:@"api1_take" username:dispatchID extra:@{@"batch_size": @1, @"request_count": @1}];
    self.requestInFlight = YES;
    [self appendLog:@"\u6b63\u5728\u5411\u540e\u7aef\u53d6\u4efb\u52a1..."];
    [self sendJSONRequestToURL:kSHPTakeTaskURL method:@"POST" body:takeBody authorized:YES completion:^(NSInteger statusCode, id jsonObject, NSData *data, NSError *error) {
        self.requestInFlight = NO;

        if (statusCode == 401) {
            self.token = nil;
            [self persistDefaults];
            [self appendLog:@"401\uff0c\u91cd\u65b0\u767b\u5f55"];
            [self loginWithCompletion:^(BOOL success) {
                if (success) {
                    [self fetchTaskIfPossibleForce:force];
                } else if (self.isRunning) {
                    [self scheduleNextTaskCycleWithReason:@"\u91cd\u65b0\u767b\u5f55\u5931\u8d25" immediate:NO];
                }
            }];
            return;
        }

        if (error) {
            [self appendLog:[NSString stringWithFormat:@"\u53d6\u4efb\u52a1\u5931\u8d25\uff1a%@", error.localizedDescription ?: @"\u9519\u8bef"]];
            if (self.isRunning) {
                [self scheduleNextTaskCycleWithReason:@"\u53d6\u4efb\u52a1\u5931\u8d25" immediate:NO];
            }
            return;
        }

        if (statusCode == 403) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:@"HTTP=403"];
            [self stopRunningWithReason:[NSString stringWithFormat:@"\u540e\u7aef\u62d2\u7edd\uff1a%@", message ?: @"-"]];
            return;
        }

        if (statusCode < 200 || statusCode >= 300) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:[NSString stringWithFormat:@"HTTP=%ld", (long)statusCode]];
            [self appendLog:[NSString stringWithFormat:@"\u53d6\u4efb\u52a1HTTP\u9519\u8bef\uff1a%@", message ?: @"-"]];
            if (self.isRunning) {
                [self scheduleNextTaskCycleWithReason:@"\u53d6\u4efb\u52a1HTTP\u9519\u8bef" immediate:NO];
            }
            return;
        }

        if (!jsonObject && data.length) {
            NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            [self appendLog:[NSString stringWithFormat:@"\u4efb\u52a1\u54cd\u5e94\u5f02\u5e38\uff1a%@", raw ?: @""]];
            if (self.isRunning) {
                [self scheduleNextTaskCycleWithReason:@"\u4efb\u52a1\u54cd\u5e94\u5f02\u5e38" immediate:NO];
            }
            return;
        }

        SHPTask *task = [self buildTaskFromResponseObject:jsonObject];
        if (!task) {
            NSString *message = [self messageFromResponseObject:jsonObject fallback:[NSString stringWithFormat:@"HTTP=%ld", (long)statusCode]];
            [self appendLog:[NSString stringWithFormat:@"\u6682\u65e0\u4efb\u52a1\uff1a%@", message ?: @"-"]];
            if (self.isRunning) {
                [self scheduleNextTaskCycleWithReason:@"\u6682\u65e0\u4efb\u52a1" immediate:NO];
            }
            return;
        }

        self.currentTask = task;
        [self persistDefaults];
        [self refreshUI];
        [self appendLog:[NSString stringWithFormat:@"\u4efb\u52a1 %@/%@", task.shopID, task.itemID]];
        [self openCurrentTask];
    }];
}

- (BOOL)handleNoDataCaptureWithMessage:(NSString *)message currentItemID:(NSString *)currentItemID {
    (void)currentItemID;
    BOOL directNoJumpFailure = [message containsString:@"NoJump"] || [message containsString:@"direct"] || [message containsString:@"Direct"] || [message containsString:@"\u4e0d\u8df3\u8f6c"];
    if (directNoJumpFailure) {
        [self appendLog:[NSString stringWithFormat:@"%@\uff1b\u4e0d\u8df3\u8f6c\u76f4\u8fde\u5931\u8d25\uff0c\u7ee7\u7eed\u4e0b\u4e2a\u4efb\u52a1", message ?: @"\u4e0d\u8df3\u8f6c\u76f4\u8fde\u5931\u8d25"]];
        if (self.isRunning) {
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:@"\u4e0d\u8df3\u8f6c\u76f4\u8fde\u5931\u8d25\uff0c\u91cd\u8bd5"];
        }
        return NO;
    }

    self.consecutivePDPFailures += 1;
    [self appendLog:[NSString stringWithFormat:@"%@\uff1b\u65e0\u6570\u636e\u6b21\u6570=%ld", message ?: @"PDP\u65e0\u6570\u636e", (long)self.consecutivePDPFailures]];
    if (self.consecutivePDPFailures >= 2) {
        [self handleRiskControlDetectedWithMessage:@"PDP\u8fde\u7eed\u65e0\u6570\u636e\uff0c\u5df2\u6682\u505c"];
        return YES;
    }
    if (self.isRunning) {
        [self finishCurrentTaskAndContinueWithSuccess:NO reason:[NSString stringWithFormat:@"%@\uff0c\u5df2\u8df3\u8fc7", message]];
    }
    return NO;
}

- (BOOL)isUsableMainWindow:(UIWindow *)window {
    if (!window || window == self.overlayWindow) {
        return NO;
    }

    if ([window isKindOfClass:[SHPPassthroughWindow class]]) {
        return NO;
    }

    if (window.hidden || window.alpha < 0.01 || !window.rootViewController) {
        return NO;
    }

    if (window.windowLevel > UIWindowLevelNormal + 1.0) {
        return NO;
    }

    return YES;
}

- (NSArray<UIWindow *> *)candidateWindows {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];

    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = [self activeWindowScene];
        if (scene.windows.count) {
            [windows addObjectsFromArray:scene.windows];
        }
    }

    NSArray<UIWindow *> *legacyWindows = [[UIApplication sharedApplication] valueForKey:@"windows"];
    for (UIWindow *window in legacyWindows) {
        if (![windows containsObject:window]) {
            [windows addObject:window];
        }
    }

    return windows.copy;
}

- (UIWindow *)mainApplicationWindow {
    NSArray<UIWindow *> *windows = [self candidateWindows];

    for (UIWindow *window in windows) {
        if ([self isUsableMainWindow:window] && window.isKeyWindow) {
            return window;
        }
    }

    for (UIWindow *window in windows) {
        if ([self isUsableMainWindow:window] && window.windowLevel <= UIWindowLevelNormal + 0.1) {
            return window;
        }
    }

    for (UIWindow *window in windows) {
        if ([self isUsableMainWindow:window]) {
            return window;
        }
    }

    return nil;
}

- (UIViewController *)resolvedTopViewControllerFromController:(UIViewController *)controller {
    UIViewController *current = controller;
    BOOL advanced = YES;

    while (current && advanced) {
        advanced = NO;

        UIViewController *presented = current.presentedViewController;
        if (presented && ![presented isKindOfClass:[UIAlertController class]]) {
            current = presented;
            advanced = YES;
            continue;
        }

        if ([current isKindOfClass:[UITabBarController class]]) {
            UIViewController *selected = ((UITabBarController *)current).selectedViewController;
            if (selected && selected != current) {
                current = selected;
                advanced = YES;
                continue;
            }
        }

        if ([current isKindOfClass:[UINavigationController class]]) {
            UINavigationController *navigationController = (UINavigationController *)current;
            UIViewController *visible = navigationController.visibleViewController ?: navigationController.topViewController;
            if (visible && visible != current) {
                current = visible;
                advanced = YES;
            }
        }
    }

    if ([current isKindOfClass:[UIAlertController class]] && current.presentingViewController) {
        current = current.presentingViewController;
    }

    return current;
}

- (void)popToRootViewControllerIfNeeded {
    UIWindow *window = [self mainApplicationWindow];
    UIViewController *rootController = window.rootViewController;
    UIViewController *topController = [self resolvedTopViewControllerFromController:rootController];
    UINavigationController *navigationController = nil;

    if ([topController isKindOfClass:[UINavigationController class]]) {
        navigationController = (UINavigationController *)topController;
    } else {
        navigationController = topController.navigationController;
    }

    if (!navigationController && [rootController isKindOfClass:[UITabBarController class]]) {
        UIViewController *selected = ((UITabBarController *)rootController).selectedViewController;
        if ([selected isKindOfClass:[UINavigationController class]]) {
            navigationController = (UINavigationController *)selected;
        } else {
            navigationController = selected.navigationController;
        }
    }

    if (!navigationController && [rootController isKindOfClass:[UINavigationController class]]) {
        navigationController = (UINavigationController *)rootController;
    }

    if (navigationController.viewControllers.count > 1) {
        [navigationController popToRootViewControllerAnimated:NO];
    }
}

- (UIViewController *)topViewController {
    UIWindow *mainWindow = [self mainApplicationWindow];
    if (!mainWindow.rootViewController) {
        return nil;
    }

    return [self resolvedTopViewControllerFromController:mainWindow.rootViewController];
}

- (id)buildNavigationPathObjectForRoute:(NSString *)route {
    if (!route.length) {
        return nil;
    }

    Class pathClass = SHPResolveRuntimeClass(@[@"SHPNavigatorNavigationPath"]);
    if (pathClass) {
        NSArray<NSString *> *classSelectors = @[
            @"pathWithAppRL:",
            @"navigationPathWithAppRL:",
            @"pathWithString:",
            @"navigationPathWithString:",
            @"pathWithRoute:"
        ];

        for (NSString *selectorName in classSelectors) {
            SEL selector = NSSelectorFromString(selectorName);
            if (![pathClass respondsToSelector:selector]) {
                continue;
            }
            @try {
                id candidate = ((id (*)(id, SEL, id))objc_msgSend)(pathClass, selector, route);
                if (candidate) {
                    return candidate;
                }
            } @catch (__unused NSException *exception) {}
        }

        NSArray<NSString *> *initSelectors = @[
            @"initWithAppRL:",
            @"initWithString:",
            @"initWithRoute:"
        ];

        for (NSString *selectorName in initSelectors) {
            SEL selector = NSSelectorFromString(selectorName);
            id instance = [pathClass alloc];
            if (![instance respondsToSelector:selector]) {
                continue;
            }
            @try {
                id candidate = ((id (*)(id, SEL, id))objc_msgSend)(instance, selector, route);
                if (candidate) {
                    return candidate;
                }
            } @catch (__unused NSException *exception) {}
        }
    }

    return [SHPFallbackNavigationPath pathWithAppRL:route];
}

- (id)resolvedNavigationManager {
    NSArray<NSString *> *managerClassNames = @[@"BTAppManager", @"BTApplicationAddonProvider", @"SHPNavigator"];
    NSArray<NSString *> *sharedSelectors = @[@"sharedInstance", @"sharedManager", @"defaultManager", @"manager", @"shared"];
    NSArray<NSString *> *nestedSelectors = @[@"appManager", @"navigationManager", @"defaultManager", @"manager", @"navigator", @"navigatorManager", @"pageNavigator", @"router"];

    for (NSString *className in managerClassNames) {
        Class candidateClass = SHPResolveRuntimeClass(@[className]);
        if (!candidateClass) {
            continue;
        }

        for (NSString *sharedName in sharedSelectors) {
            SEL sharedSelector = NSSelectorFromString(sharedName);
            if (![candidateClass respondsToSelector:sharedSelector]) {
                continue;
            }

            id candidate = ((id (*)(id, SEL))objc_msgSend)(candidateClass, sharedSelector);
            if (!candidate) {
                continue;
            }

            SEL navigateSelector = NSSelectorFromString(@"navigateFromViewController:destinationPath:navigateOption:completion:");
            SEL pushSelector = NSSelectorFromString(@"pushFromViewController:destinationPath:pushOption:completion:");
            if ([candidate respondsToSelector:navigateSelector] || [candidate respondsToSelector:pushSelector]) {
                return candidate;
            }

            for (NSString *nestedName in nestedSelectors) {
                id nested = SHPCallNoArgObject(candidate, nestedName);
                if (!nested) {
                    continue;
                }
                if ([nested respondsToSelector:navigateSelector] || [nested respondsToSelector:pushSelector]) {
                    return nested;
                }
            }
        }
    }

    return nil;
}

- (BOOL)invokeSelector:(SEL)selector onTarget:(id)target arguments:(NSArray *)arguments {
    if (!target || !selector) {
        return NO;
    }

    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature) {
        return NO;
    }

    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = target;
    invocation.selector = selector;

    NSUInteger expected = signature.numberOfArguments > 2 ? signature.numberOfArguments - 2 : 0;
    NSUInteger provided = arguments.count;
    NSUInteger count = MIN(expected, provided);
    for (NSUInteger index = 0; index < count; index++) {
        id value = arguments[index];
        if (value == [NSNull null]) {
            value = nil;
        }
        const char *argType = [signature getArgumentTypeAtIndex:index + 2];
        if (argType && argType[0] == '@') {
            id obj = value;
            [invocation setArgument:&obj atIndex:index + 2];
        } else {
            long long zero = 0;
            [invocation setArgument:&zero atIndex:index + 2];
        }
    }

    for (NSUInteger index = count; index < expected; index++) {
        const char *argType = [signature getArgumentTypeAtIndex:index + 2];
        if (argType && argType[0] == '@') {
            id nilObject = nil;
            [invocation setArgument:&nilObject atIndex:index + 2];
        } else {
            long long zero = 0;
            [invocation setArgument:&zero atIndex:index + 2];
        }
    }

    @try {
        [invocation invoke];
        return YES;
    } @catch (NSException *exception) {
        [self appendLog:[NSString stringWithFormat:@"\u8df3\u8f6c\u5f02\u5e38\uff1a%@", exception.reason ?: exception.description]];
        return NO;
    }
}

- (BOOL)invokeRouteNavigationOnManager:(id)manager topController:(UIViewController *)topController route:(NSString *)route {
    if (!manager || !topController || !route.length) {
        return NO;
    }

    id pathObject = [self buildNavigationPathObjectForRoute:route];
    if (!pathObject) {
        return NO;
    }

    SEL navigateSelector = NSSelectorFromString(@"navigateFromViewController:destinationPath:navigateOption:completion:");
    if ([manager respondsToSelector:navigateSelector]) {
        if ([self invokeSelector:navigateSelector onTarget:manager arguments:@[topController, pathObject, [NSNull null], [NSNull null]]]) {
            [self appendLog:@"\u8df3\u8f6c\u6210\u529f"];
            return YES;
        }
    }

    SEL pushSelector = NSSelectorFromString(@"pushFromViewController:destinationPath:pushOption:completion:");
    if ([manager respondsToSelector:pushSelector]) {
        if ([self invokeSelector:pushSelector onTarget:manager arguments:@[topController, pathObject, [NSNull null], [NSNull null]]]) {
            [self appendLog:@"\u8df3\u8f6c\u6210\u529f"];
            return YES;
        }
    }

    SEL directSelector = NSSelectorFromString(@"navigateToProduct:goodID:");
    if ([manager respondsToSelector:directSelector]) {
        if ([self invokeSelector:directSelector onTarget:manager arguments:@[self.currentTask.shopID ?: @"", self.currentTask.itemID ?: @""]]) {
            [self appendLog:@"\u8df3\u8f6c\u6210\u529f"];
            return YES;
        }
    }

    SEL directSelector2 = NSSelectorFromString(@"openProductPage:goodID:");
    if ([manager respondsToSelector:directSelector2]) {
        if ([self invokeSelector:directSelector2 onTarget:manager arguments:@[self.currentTask.shopID ?: @"", self.currentTask.itemID ?: @""]]) {
            [self appendLog:@"\u8df3\u8f6c\u6210\u529f"];
            return YES;
        }
    }

    SEL directSelector3 = NSSelectorFromString(@"openProduct:goodID:");
    if ([manager respondsToSelector:directSelector3]) {
        if ([self invokeSelector:directSelector3 onTarget:manager arguments:@[self.currentTask.shopID ?: @"", self.currentTask.itemID ?: @""]]) {
            [self appendLog:@"\u8df3\u8f6c\u6210\u529f"];
            return YES;
        }
    }

    return NO;
}

- (BOOL)navigateWithBTManagerToRoute:(NSString *)route {
    if (!route.length) {
        [self appendLog:@"\u8df3\u8f6c\u5931\u8d25\uff1a\u8def\u7531\u4e3a\u7a7a"];
        return NO;
    }

    id manager = [self resolvedNavigationManager];
    if (!manager) {
        [self appendLog:@"\u8df3\u8f6c\u5931\u8d25\uff1a\u672a\u627e\u5230\u7ba1\u7406\u5668"];
        return NO;
    }

    UIViewController *topController = [self topViewController];
    if (!topController) {
        [self appendLog:@"\u8df3\u8f6c\u5931\u8d25\uff1a\u672a\u627e\u5230\u9875\u9762"];
        return NO;
    }

    NSMutableArray<NSString *> *routes = [NSMutableArray array];
    if (route.length) {
        [routes addObject:route];
    }
    if (self.currentTask.shopID.length && self.currentTask.itemID.length) {
        [routes addObject:[NSString stringWithFormat:@"rn/PRODUCT_PAGE?item_id=%@&shop_id=%@", self.currentTask.itemID, self.currentTask.shopID]];
        [routes addObject:[NSString stringWithFormat:@"rn/PRODUCT_PAGE?good_id=%@&shop_id=%@", self.currentTask.itemID, self.currentTask.shopID]];
        [routes addObject:[NSString stringWithFormat:@"rn/PRODUCT_PAGE?shopid=%@&itemid=%@", self.currentTask.shopID, self.currentTask.itemID]];
        [routes addObject:[NSString stringWithFormat:@"PRODUCT_PAGE?itemid=%@&shopid=%@", self.currentTask.itemID, self.currentTask.shopID]];
    }

    for (NSString *candidateRoute in routes) {
        if ([self invokeRouteNavigationOnManager:manager topController:topController route:candidateRoute]) {
            return YES;
        }
    }

    [self appendLog:@"\u8def\u7531\u8df3\u8f6c\u5931\u8d25"];
    return NO;
}

- (void)addDirectPDPURLCandidate:(NSString *)urlString toArray:(NSMutableArray<NSString *> *)candidates seen:(NSMutableSet<NSString *> *)seen {
    if (!urlString.length || ![urlString containsString:@"/api/v4/pdp/"]) {
        return;
    }
    if ([seen containsObject:urlString]) {
        return;
    }
    [seen addObject:urlString];
    [candidates addObject:urlString];
}

- (NSArray<NSString *> *)directPDPURLCandidatesForCurrentTask {
    if (!self.currentTask) {
        return @[];
    }

    NSString *shopID = self.currentTask.shopID;
    NSString *itemID = self.currentTask.itemID;
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    NSString *contextPDP = SHPRewritePDPURLForTask(self.lastPDPRequestURLString, shopID, itemID);
    if (contextPDP.length) {
        [self addDirectPDPURLCandidate:contextPDP toArray:candidates seen:seen];
    }

    [self addDirectPDPURLCandidate:SHPBuildPDPMobileURL(shopID, itemID) toArray:candidates seen:seen];

    NSString *taskPDP = SHPRewritePDPURLForTask(self.currentTask.pdpURL, shopID, itemID);
    if (!taskPDP.length && [self.currentTask.pdpURL containsString:@"/api/v4/pdp/"]) {
        taskPDP = self.currentTask.pdpURL;
    }
    [self addDirectPDPURLCandidate:taskPDP toArray:candidates seen:seen];
    [self addDirectPDPURLCandidate:SHPBuildPDPURL(shopID, itemID) toArray:candidates seen:seen];

    return candidates.copy;
}

- (void)applyShopeeContextToRequest:(NSMutableURLRequest *)request targetURL:(NSURL *)url {
    NSDictionary<NSString *, NSString *> *contextHeaders = self.lastPDPHeaders.count ? self.lastPDPHeaders : (self.lastShopeeHeaders ?: @{});
    BOOL looksLikePCPDP = SHPURLLooksLikePCPDP(url);
    BOOL looksLikeAppPDP = SHPURLLooksLikeAppPDP(url);

    for (NSString *key in contextHeaders) {
        NSString *value = contextHeaders[key];
        if (!key.length || !value.length || !SHPIsReplayUsefulHTTPHeader(key)) {
            continue;
        }
        if ([key caseInsensitiveCompare:@"Cookie"] == NSOrderedSame ||
            [key caseInsensitiveCompare:@"Referer"] == NSOrderedSame ||
            [key caseInsensitiveCompare:@"Origin"] == NSOrderedSame) {
            continue;
        }
        [request setValue:value forHTTPHeaderField:key];
    }

    NSString *referer = self.currentTask.productURL;
    if (!referer.length) {
        referer = SHPBuildProductURL(self.currentTask.shopID, self.currentTask.itemID);
    }
    if (!referer.length) {
        referer = @"https://shopee.tw/";
    }

    SHPSetHeaderIfAbsent(request, @"Accept", @"application/json, text/plain, */*");
    SHPSetHeaderIfAbsent(request, @"Accept-Language", @"zh-TW,zh-Hant;q=0.9,en;q=0.8");
    NSString *contextUserAgent = SHPHeaderValueForKey(contextHeaders, @"User-Agent");
    SHPSetHeaderIfAbsent(request, @"User-Agent", contextUserAgent.length ? contextUserAgent : SHPDirectWebUserAgent());

    NSString *contextOrigin = SHPHeaderValueForKey(contextHeaders, @"Origin");
    if (contextOrigin.length) {
        [request setValue:contextOrigin forHTTPHeaderField:@"Origin"];
    } else if (looksLikePCPDP) {
        [request setValue:@"https://shopee.tw" forHTTPHeaderField:@"Origin"];
    }

    NSString *contextReferer = SHPHeaderValueForKey(contextHeaders, @"Referer");
    if (contextReferer.length) {
        [request setValue:contextReferer forHTTPHeaderField:@"Referer"];
    } else if (looksLikePCPDP) {
        [request setValue:referer forHTTPHeaderField:@"Referer"];
    }

    if (looksLikeAppPDP || !looksLikePCPDP) {
        NSString *apiSource = SHPHeaderValueForKey(contextHeaders, @"X-API-SOURCE") ?: @"rn";
        SHPSetHeaderIfAbsent(request, @"X-API-SOURCE", apiSource);
        NSString *language = SHPHeaderValueForKey(contextHeaders, @"X-Shopee-Language") ?: SHPHeaderValueForKey(contextHeaders, @"x-shopee-language");
        if (language.length) {
            SHPSetHeaderIfAbsent(request, @"X-Shopee-Language", language);
        }
        NSString *timezone = SHPHeaderValueForKey(contextHeaders, @"X-Shopee-Client-Timezone") ?: SHPHeaderValueForKey(contextHeaders, @"x-shopee-client-timezone");
        if (timezone.length) {
            SHPSetHeaderIfAbsent(request, @"X-Shopee-Client-Timezone", timezone);
        }
    }

    NSString *cookieHeader = SHPMergedCookieHeaderForURL(url, SHPHeaderValueForKey(contextHeaders, @"Cookie"));
    if (cookieHeader.length) {
        [request setValue:cookieHeader forHTTPHeaderField:@"Cookie"];
    }
}

- (void)performDirectPDPRequestWithURLs:(NSArray<NSString *> *)urlStrings index:(NSUInteger)index currentItemID:(NSString *)currentItemID lastError:(NSString *)lastError {
    if (![NSThread isMainThread]) {
        SHPDispatchOnMainThread(^{
            [self performDirectPDPRequestWithURLs:urlStrings index:index currentItemID:currentItemID lastError:lastError];
        });
        return;
    }

    if (!self.waitingForPDP || !self.currentTask) {
        return;
    }
    if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
        return;
    }

    if (index >= urlStrings.count) {
        self.waitingForPDP = NO;
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        NSString *reason = lastError.length ? lastError : @"\u672a\u77e5\u76f4\u8fde\u9519\u8bef";
        [self handleNoDataCaptureWithMessage:[NSString stringWithFormat:@"\u76f4\u8fde\u83b7\u53d6\u5931\u8d25\uff1a%@", reason] currentItemID:currentItemID];
        return;
    }

    NSString *urlString = urlStrings[index];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [self performDirectPDPRequestWithURLs:urlStrings index:index + 1 currentItemID:currentItemID lastError:@"\u94fe\u63a5\u65e0\u6548"];
        return;
    }
    NSString *urlKind = SHPPDPURLKind(url);
    self.currentDirectPDPURLString = urlString;

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15.0];
    request.HTTPMethod = @"GET";
    request.HTTPShouldHandleCookies = YES;
    [self applyShopeeContextToRequest:request targetURL:url];
    BOOL requestHasCookie = [request valueForHTTPHeaderField:@"Cookie"].length > 0;
    NSUInteger requestHeaderCount = request.allHTTPHeaderFields.count;

    NSURLSession *directSession = [self sessionForDirectShopeeRequest] ?: self.session;
    @try {
    NSURLSessionDataTask *task = [directSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger statusCode = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            statusCode = ((NSHTTPURLResponse *)response).statusCode;
        }

        NSString *reason = error.localizedDescription;
        BOOL badStatus = statusCode > 0 && (statusCode < 200 || statusCode >= 300);
        if (!reason.length && badStatus) {
            NSString *bodySnippet = SHPLogSnippetFromData(data);
            reason = [NSString stringWithFormat:@"HTTP=%ld %@ ck=%@%@%@", (long)statusCode, urlKind, (requestHasCookie ? @"Y" : @"N"), bodySnippet.length ? @" body=" : @"", bodySnippet ?: @""];
        }
        if (!reason.length && !data.length) {
            reason = @"empty response";
        }

        id jsonObject = nil;
        BOOL transientNoData = NO;
        BOOL verifyRequired = NO;
        if (data.length) {
            jsonObject = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([jsonObject isKindOfClass:[NSDictionary class]]) {
                verifyRequired = SHPIsVerifyRequiredPDPObject(jsonObject);
                if (SHPIsTransientPDPNoDataObject(jsonObject)) {
                    transientNoData = YES;
                } else if (!badStatus && !SHPFindMatchingPDPObject(jsonObject, self.currentTask.shopID, self.currentTask.itemID, 0)) {
                    reason = @"pdp mismatch";
                }
            } else if (!badStatus) {
                reason = @"non-JSON";
            } else {
                NSString *bodySnippet = SHPLogSnippetFromData(data);
                verifyRequired = [bodySnippet containsString:@"90309999"] || [bodySnippet.lowercaseString containsString:@"verify"] || [bodySnippet.lowercaseString containsString:@"captcha"];
            }
        }

        if (verifyRequired) {
            if (self.noJumpEnabled) {
                SHPDispatchOnMainThread(^{
                    if (!self.waitingForPDP || !self.currentTask) {
                        return;
                    }
                    if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
                        return;
                    }
                    NSString *verifyReason = reason.length ? reason : [NSString stringWithFormat:@"HTTP=%ld %@ verify=90309999 ck=%@", (long)statusCode, urlKind, (requestHasCookie ? @"Y" : @"N")];
                    if (index + 1 < urlStrings.count) {
                        [self appendLog:[NSString stringWithFormat:@"\u4e0d\u8df3\u8f6c\u6821\u9a8c %@ \u5934=%lu\uff0c\u7b2c%lu/%lu\u6b21", verifyReason, (unsigned long)requestHeaderCount, (unsigned long)(index + 2), (unsigned long)urlStrings.count]];
                        [self performDirectPDPRequestWithURLs:urlStrings index:index + 1 currentItemID:currentItemID lastError:verifyReason];
                    } else {
                        self.waitingForPDP = NO;
                        self.directFetchInProgress = NO;
                        self.currentDirectPDPURLString = nil;
                        [self handleNoDataCaptureWithMessage:[NSString stringWithFormat:@"\u4e0d\u8df3\u8f6c\u6821\u9a8c\uff1a%@", verifyReason] currentItemID:currentItemID];
                    }
                });
                return;
            }
            SHPDispatchOnMainThread(^{
                if (!self.waitingForPDP || !self.currentTask) {
                    return;
                }
                if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
                    return;
                }
                self.waitingForPDP = NO;
                self.directFetchInProgress = NO;
                self.currentDirectPDPURLString = nil;
                [self handleVerifyRequiredWithMessage:[NSString stringWithFormat:@"PDP\u9700\u8981\u9a8c\u8bc1\uff0c\u5df2\u6682\u505c\uff1b\u4efb\u52a1 %@/%@", self.currentTask.shopID ?: @"-", self.currentTask.itemID ?: @"-"]];
            });
            return;
        }

        BOOL matchedPDP = [jsonObject isKindOfClass:[NSDictionary class]] && SHPFindMatchingPDPObject(jsonObject, self.currentTask.shopID, self.currentTask.itemID, 0);
        BOOL ok = !error && !badStatus && data.length && [jsonObject isKindOfClass:[NSDictionary class]] && (matchedPDP || transientNoData);
        if (!ok) {
            SHPDispatchOnMainThread(^{
                if (!self.waitingForPDP || !self.currentTask) {
                    return;
                }
                if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
                    return;
                }
                if (index + 1 < urlStrings.count) {
                    [self appendLog:[NSString stringWithFormat:@"\u76f4\u8fde\u83b7\u53d6\u5931\u8d25\uff1a%@ \u5934=%lu\uff0c\u91cd\u8bd5%lu/%lu", reason ?: @"\u672a\u77e5", (unsigned long)requestHeaderCount, (unsigned long)(index + 2), (unsigned long)urlStrings.count]];
                    [self performDirectPDPRequestWithURLs:urlStrings index:index + 1 currentItemID:currentItemID lastError:reason];
                } else {
                    self.waitingForPDP = NO;
                    self.directFetchInProgress = NO;
                    self.currentDirectPDPURLString = nil;
                    [self handleNoDataCaptureWithMessage:[NSString stringWithFormat:@"\u76f4\u8fde\u83b7\u53d6\u5931\u8d25\uff1a%@", reason ?: @"\u672a\u77e5"] currentItemID:currentItemID];
                }
            });
            return;
        }

        if (!self.noJumpEnabled) {
            SHPDispatchOnMainThread(^{
                self.directFetchInProgress = NO;
                self.currentDirectPDPURLString = nil;
            });
            return;
        }

        NSString *sourceURLString = response.URL.absoluteString.length ? response.URL.absoluteString : urlString;
        if (![sourceURLString containsString:@"/api/v4/pdp/"]) {
            sourceURLString = urlString;
        }
        [self rememberShopeeHeaders:SHPStringHeaderDictionary(request.allHTTPHeaderFields) sourceURLString:sourceURLString];
        [self inspectCapturedData:data sourceURLString:sourceURLString];
    }];
    [task resume];
    } @catch (NSException *exception) {
        NSString *exceptionReason = exception.reason ?: exception.description ?: @"\u76f4\u8fde\u8bf7\u6c42\u5f02\u5e38";
        [self appendLog:[NSString stringWithFormat:@"\u4e0d\u8df3\u8f6c\u5f02\u5e38 %@", exceptionReason]];
        [self performDirectPDPRequestWithURLs:urlStrings index:index + 1 currentItemID:currentItemID lastError:exceptionReason];
    }
}

- (void)requestCurrentTaskDirectly {
    if (![NSThread isMainThread]) {
        SHPDispatchOnMainThread(^{
            [self requestCurrentTaskDirectly];
        });
        return;
    }

    if (!self.currentTask) {
        [self appendLog:@"\u6682\u65e0\u5f85\u5904\u7406\u4efb\u52a1"];
        return;
    }

    [self installCaptureHooksIfNeeded];

    NSArray<NSString *> *urlStrings = [self directPDPURLCandidatesForCurrentTask];
    NSString *currentItemID = self.currentTask.itemID;
    if (!urlStrings.count) {
        [self appendLog:@"\u4e0d\u8df3\u8f6c\u5931\u8d25\uff1a\u6ca1\u6709PDP\u94fe\u63a5"];
        [self handleNoDataCaptureWithMessage:@"\u76f4\u8fde\u83b7\u53d6\u5931\u8d25" currentItemID:currentItemID];
        return;
    }

    NSURL *contextURL = [NSURL URLWithString:urlStrings.firstObject] ?: [NSURL URLWithString:@"https://shopee.tw/"];
    NSString *contextCookie = SHPMergedCookieHeaderForURL(contextURL, SHPHeaderValueForKey(self.lastShopeeHeaders, @"Cookie"));
    BOOL hasCookie = contextCookie.length > 0;
    BOOL hasSession = self.lastShopeeSessionConfiguration != nil;
    NSUInteger headerCount = self.lastShopeeHeaders.count;
    NSUInteger pdpHeaderCount = self.lastPDPHeaders.count;
    [self appendLog:[NSString stringWithFormat:@"\u4e0d\u8df3\u8f6c\u73af\u5883\uff1asession=%@ cookie=%@ headers=%lu pdpHeaders=%lu",
        hasSession ? @"Y" : @"N",
        hasCookie ? @"Y" : @"N",
        (unsigned long)headerCount,
        (unsigned long)pdpHeaderCount]];
    if (!hasCookie && !hasSession && headerCount == 0) {
        [self handleNoDataCaptureWithMessage:@"\u4e0d\u8df3\u8f6c\u73af\u5883\u672a\u51c6\u5907\uff0c\u8bf7\u5148\u6253\u5f00\u6216\u5237\u65b0\u867e\u76ae" currentItemID:currentItemID];
        return;
    }

    self.waitingForPDP = YES;
    self.directFetchInProgress = YES;
    NSString *contextText = [NSString stringWithFormat:@"%@/%@",
        hasSession ? @"App\u4f1a\u8bdd" : @"\u9ed8\u8ba4\u4f1a\u8bdd",
        hasCookie ? @"\u6709Cookie" : (headerCount ? @"\u6709\u8bf7\u6c42\u5934" : @"\u7b49\u8bf7\u6c42\u5934")];
    [self appendLog:[NSString stringWithFormat:@"\u4e0d\u8df3\u8f6c\u76f4\u8fdePDP(app-api\u4f18\u5148/%@)", contextText]];
    [self performDirectPDPRequestWithURLs:urlStrings index:0 currentItemID:currentItemID lastError:nil];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.waitingForPDP || self.submittingCurrentTask || !self.currentTask) {
            return;
        }
        if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
            return;
        }
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        if ([self handleNoDataCaptureWithMessage:@"\u76f4\u8fde\u83b7\u53d6\u8d85\u65f6" currentItemID:currentItemID]) {
            return;
        }
    });
}

- (void)openCurrentTask {
    if (![NSThread isMainThread]) {
        SHPDispatchOnMainThread(^{
            [self openCurrentTask];
        });
        return;
    }

    if (!self.currentTask) {
        [self appendLog:@"\u6682\u65e0\u53ef\u6253\u5f00\u4efb\u52a1"];
        return;
    }

    if (self.noJumpEnabled) {
        [self requestCurrentTaskDirectly];
        return;
    }

    [self installCaptureHooksIfNeeded];
    self.waitingForPDP = YES;

    NSString *route = nil;
    if (self.currentTask.itemID.length && self.currentTask.shopID.length) {
        route = [NSString stringWithFormat:@"rn/PRODUCT_PAGE?itemid=%@&shopid=%@", self.currentTask.itemID, self.currentTask.shopID];
    }

    [self popToRootViewControllerIfNeeded];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if ([self navigateWithBTManagerToRoute:route]) {
            return;
        }

        NSString *fallbackURL = self.currentTask.productURL ?: SHPBuildProductURL(self.currentTask.shopID, self.currentTask.itemID);
        NSURL *url = [NSURL URLWithString:fallbackURL];
        if (url) {
            NSDictionary *universalLinkOnly = @{UIApplicationOpenURLOptionUniversalLinksOnly: @YES};
            [[UIApplication sharedApplication] openURL:url options:universalLinkOnly completionHandler:^(BOOL success) {
                if (success) {
                    [self appendLog:@"\u901a\u7528\u94fe\u63a5\u8df3\u8f6c\u6210\u529f"];
                    return;
                }

                [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
                [self appendLog:@"\u5df2\u7528\u5907\u7528\u94fe\u63a5\u8df3\u8f6c"];
            }];
            return;
        }

        [self appendLog:@"\u8df3\u8f6c\u5931\u8d25\uff1a\u94fe\u63a5\u65e0\u6548"];
    });

    NSString *currentItemID = self.currentTask.itemID;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.waitingForPDP || self.submittingCurrentTask || !self.currentTask) {
            return;
        }
        if (![self.currentTask.itemID isEqualToString:currentItemID]) {
            return;
        }
        if ([self handleNoDataCaptureWithMessage:@"\u83b7\u53d6\u6570\u636e\u8d85\u65f6" currentItemID:currentItemID]) {
            return;
        }
    });
}

- (BOOL)currentTaskMatchesJSONObject:(id)object rawData:(NSData *)rawData {
    if (!self.currentTask || self.submittingCurrentTask) {
        return NO;
    }

    NSString *itemID = self.currentTask.itemID;
    NSString *shopID = self.currentTask.shopID;
    if (!itemID.length || !shopID.length) {
        return NO;
    }

    NSString *rawString = nil;
    if (rawData.length) {
        rawString = [[NSString alloc] initWithData:rawData encoding:NSUTF8StringEncoding];
    }

    if (rawString.length && ([rawString containsString:@"\"propsString\""] ||
                             [rawString containsString:@"\"propsEvent\""] ||
                             [rawString containsString:@"\"popCount\""])) {
        return NO;
    }

    if ([object isKindOfClass:[NSDictionary class]]) {
        NSDictionary *rootDict = (NSDictionary *)object;
        NSInteger merchantSignals = 0;
        if (rootDict[@"image_link"]) merchantSignals++;
        if (rootDict[@"availability"]) merchantSignals++;
        if (rootDict[@"condition"]) merchantSignals++;
        if (rootDict[@"currency"]) merchantSignals++;
        if (rootDict[@"brand"]) merchantSignals++;
        if (merchantSignals >= 3) {
            return NO;
        }

        NSInteger trackingSignals = 0;
        if (rootDict[@"operation"]) trackingSignals++;
        if (rootDict[@"event_timestamp"]) trackingSignals++;
        if (rootDict[@"session_id"]) trackingSignals++;
        if (rootDict[@"device_id"]) trackingSignals++;
        if (rootDict[@"sdk_version"]) trackingSignals++;
        if (rootDict[@"advertising_id"]) trackingSignals++;
        if (trackingSignals >= 3) {
            return NO;
        }
    }

    return SHPFindMatchingPDPObject(object, shopID, itemID, 0) != nil;
}

- (void)submitCapturedJSONString:(NSString *)jsonString sourceURL:(NSString *)sourceURL {
    if (!jsonString.length || !self.currentTask || self.submittingCurrentTask) {
        return;
    }

    self.submittingCurrentTask = YES;
    NSString *submitURL = sourceURL.length ? sourceURL : self.currentTask.pdpURL;
    if (!submitURL.length) {
        submitURL = SHPBuildPDPURL(self.currentTask.shopID, self.currentTask.itemID);
    }

    self.pendingSubmitJSONString = [jsonString copy];
    self.pendingSubmitSourceURL = [submitURL copy];

    NSString *dispatchID = [self currentDispatchID] ?: @"";
    BOOL usingApi2 = NO;
    NSString *submitID = NSUUID.UUID.UUIDString;
    NSDictionary *taskData = SHPDictionaryValue(self.currentTask.rawPayload);
    NSMutableDictionary *body = [[self controlPayloadWithAction:@"api1_submit" username:dispatchID extra:nil] mutableCopy];
    [body setObject:@1 forKey:@"api_type"];
    [body setObject:kSHPSubmitAppVersion forKey:@"appVersion"];
    [body setObject:(submitURL ?: @"") forKey:@"url"];
    [body setObject:(submitURL ?: @"") forKey:@"rawResponseUrl"];
    [body setObject:(submitURL ?: @"") forKey:@"apiUrl"];
    [body setObject:jsonString forKey:@"result"];
    [body setObject:jsonString forKey:@"data"];
    [body setObject:jsonString forKey:@"rawResponseText"];
    [body setObject:@YES forKey:@"success"];
    [body setObject:submitID forKey:@"submit_id"];
    if (dispatchID.length) {
        [body setObject:dispatchID forKey:@"username"];
        [body setObject:dispatchID forKey:@"accountId"];
        [body setObject:dispatchID forKey:@"account_id"];
        [body setObject:dispatchID forKey:@"plugin_account_id"];
        [body setObject:dispatchID forKey:@"dispatch_id"];
    }
    NSString *taskID = self.currentTask.traceID.length ? self.currentTask.traceID : SHPFindStringForKeys(taskData, @[@"deal_id", @"dealId", @"taskId", @"task_id", @"tid", @"trace_id", @"id"]);
    if (taskID.length) {
        [body setObject:taskID forKey:@"task_id"];
        [body setObject:taskID forKey:@"taskId"];
        [body setObject:taskID forKey:@"tid"];
        [body setObject:taskID forKey:@"trace_id"];
        [body setObject:taskID forKey:@"deal_id"];
        [body setObject:taskID forKey:@"dealId"];
    }
    NSString *takeToken = SHPFindStringForKeys(taskData, @[@"api1_take_token", @"api1TakeToken"]);
    if (takeToken.length) {
        [body setObject:takeToken forKey:@"api1_take_token"];
        [body setObject:takeToken forKey:@"api1TakeToken"];
    }
    NSString *taskRuntimeScope = SHPFindStringForKeys(taskData, @[@"taskRuntimeScope", @"task_runtime_scope"]);
    if (taskRuntimeScope.length) {
        [body setObject:taskRuntimeScope forKey:@"taskRuntimeScope"];
        [body setObject:taskRuntimeScope forKey:@"task_runtime_scope"];
    }
    NSString *taskAccountKey = SHPFindStringForKeys(taskData, @[@"taskAccountKey", @"task_account_key", @"__task_account_key"]);
    if (taskAccountKey.length) {
        [body setObject:taskAccountKey forKey:@"taskAccountKey"];
        [body setObject:taskAccountKey forKey:@"task_account_key"];
    }
    NSString *taskAccountUsername = SHPFindStringForKeys(taskData, @[@"taskAccountUsername", @"task_account_username", @"api1_username"]);
    if (taskAccountUsername.length) {
        [body setObject:taskAccountUsername forKey:@"taskAccountUsername"];
        [body setObject:taskAccountUsername forKey:@"task_account_username"];
    }
    if (self.deviceID.length) {
        [body setObject:self.deviceID forKey:@"device_id"];
        [body setObject:self.deviceID forKey:@"fingerprint_key"];
    }
    if (self.currentTask.itemID.length) {
        [body setObject:self.currentTask.itemID forKey:@"item_id"];
        [body setObject:self.currentTask.itemID forKey:@"itemId"];
    }
    if (self.currentTask.shopID.length) {
        [body setObject:self.currentTask.shopID forKey:@"shop_id"];
        [body setObject:self.currentTask.shopID forKey:@"shopId"];
    }
    if (self.currentTask.productURL.length) {
        [body setObject:self.currentTask.productURL forKey:@"product_url"];
        [body setObject:self.currentTask.productURL forKey:@"productUrl"];
        [body setObject:self.currentTask.productURL forKey:@"pageUrl"];
        [body setObject:self.currentTask.productURL forKey:@"taskUrl"];
    }
    if (self.currentTask.pdpURL.length) {
        [body setObject:self.currentTask.pdpURL forKey:@"pdp_url"];
        [body setObject:self.currentTask.pdpURL forKey:@"pdpUrl"];
    }
    [self appendLog:[NSString stringWithFormat:@"\u6b63\u5728\u4e0a\u4f20... %@", submitID]];
    [self sendJSONRequestToURL:kSHPSubmitURL method:@"POST" body:body authorized:YES completion:^(NSInteger statusCode, id jsonObject, NSData *data, NSError *error) {
        if (error) {
            [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25\uff1a%@", error.localizedDescription ?: @"\u672a\u77e5"]];
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:@"\u4e0a\u4f20\u5931\u8d25\uff0c\u8df3\u8fc7"];
            return;
        }
        [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20 HTTP=%ld", (long)statusCode]];
        if (statusCode == 401) {
            self.token = nil;
            [self persistDefaults];
            [self refreshUI];
            [self appendLog:@"\u4e0a\u4f20401\uff0c\u91cd\u65b0\u767b\u5f55"];
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:@"\u4e0a\u4f20\u5931\u8d25\uff0c\u8df3\u8fc7"];
            return;
        }

        if (statusCode < 200 || statusCode >= 300) {
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25 HTTP=%ld", (long)statusCode]];
            return;
        }

        NSDictionary *respDict = [jsonObject isKindOfClass:[NSDictionary class]] ? (NSDictionary *)jsonObject : nil;
        NSString *respCode = SHPStringValue(respDict[@"code"]);
        NSString *respMsg = SHPStringValue(respDict[@"msg"]) ?: SHPStringValue(respDict[@"message"]);
        NSDictionary *respData = SHPDictionaryValue(respDict[@"data"]);
        NSString *respDataCode = SHPStringValue(respData[@"code"]);
        NSString *respDataMsg = SHPStringValue(respData[@"msg"]);
        BOOL api2SubmitOK = usingApi2 && [self responseObjectAllowsAccess:jsonObject];
        if (usingApi2 && api2SubmitOK) {
            id okValue = respDict[@"ok"];
            if ([okValue respondsToSelector:@selector(boolValue)]) {
                api2SubmitOK = [okValue boolValue];
            } else if (respCode.length) {
                api2SubmitOK = [respCode isEqualToString:@"200"] || [respCode caseInsensitiveCompare:@"SUCCESS"] == NSOrderedSame;
            }
        }
        if (usingApi2 && !api2SubmitOK) {
            [self appendLog:[NSString stringWithFormat:@"API2\u4e0a\u4f20\u5931\u8d25\uff1a%@", respMsg ?: respCode ?: @"\u672a\u77e5"]];
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:nil];
            return;
        }
        NSDictionary *proxyInfo = SHPDictionaryValue(respDict[@"_proxy"]);
        BOOL proxyContextMatch = YES;
        if (proxyInfo.count) {
            id matchValue = proxyInfo[@"context_match"];
            if ([matchValue respondsToSelector:@selector(boolValue)]) {
                proxyContextMatch = [matchValue boolValue];
            }
        }
        if (proxyInfo.count && !proxyContextMatch) {
            NSString *proxySubmitID = SHPStringValue(proxyInfo[@"submit_id"]);
            NSString *proxyTaskID = SHPStringValue(proxyInfo[@"task_id"]);
            [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u4efb\u52a1\u4e0d\u5339\u914d submit=%@ task=%@", proxySubmitID ?: @"-", proxyTaskID ?: @"-"]];
        }

        if (respCode.length && ![respCode isEqualToString:@"200"]) {
            [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25\uff1a%@", respMsg ?: respCode]];
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:nil];
            return;
        }

        if (respDataCode.length && ![respDataCode isEqualToString:@"SUCCESS"]) {
            NSString *failureText = respDataMsg.length ? respDataMsg : respDataCode;
            [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25\uff1a%@", failureText]];
            [self finishCurrentTaskAndContinueWithSuccess:NO reason:nil];
            return;
        }

        if (respMsg.length) {
            NSString *lowerMsg = respMsg.lowercaseString;
            if ([lowerMsg containsString:@"invalid"] ||
                [lowerMsg containsString:@"fail"] ||
                [lowerMsg containsString:@"error"]) {
                [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25\uff1a%@", respMsg]];
                [self finishCurrentTaskAndContinueWithSuccess:NO reason:nil];
                return;
            }
        }

        if (respDataMsg.length) {
            NSString *lowerMsg = respDataMsg.lowercaseString;
            if ([lowerMsg containsString:@"invalid"] ||
                [lowerMsg containsString:@"fail"] ||
                [lowerMsg containsString:@"error"]) {
                [self appendLog:[NSString stringWithFormat:@"\u4e0a\u4f20\u5931\u8d25\uff1a%@", respDataMsg]];
                [self finishCurrentTaskAndContinueWithSuccess:NO reason:nil];
                return;
            }
        }

        [self appendLog:@"\u4e0a\u4f20\u786e\u8ba4\u6210\u529f"];
        [self finishCurrentTaskAndContinueWithSuccess:YES reason:nil];
    }];
}

- (void)inspectCapturedData:(NSData *)data sourceURLString:(NSString *)urlString {
    if (!data.length || !urlString.length) {
        return;
    }

    if (![urlString containsString:@"/api/v4/pdp/"]) {
        return;
    }

    id jsonObject = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!jsonObject || ![jsonObject isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSString *jsonString = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!jsonString.length) {
        jsonString = SHPJSONStringFromObject(jsonObject);
    }

    NSDictionary *jsonDict = (NSDictionary *)jsonObject;

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.currentTask || self.submittingCurrentTask || !self.waitingForPDP) {
            return;
        }

        if (SHPIsVerifyRequiredPDPObject(jsonObject)) {
            self.waitingForPDP = NO;
            self.directFetchInProgress = NO;
            self.currentDirectPDPURLString = nil;
            [self handleVerifyRequiredWithMessage:[NSString stringWithFormat:@"PDP\u9700\u8981\u9a8c\u8bc1\uff0c\u5df2\u6682\u505c\uff1b\u4efb\u52a1 %@/%@", self.currentTask.shopID ?: @"-", self.currentTask.itemID ?: @"-"]];
            return;
        }

        if (SHPIsTransientPDPNoDataObject(jsonObject)) {
            self.consecutivePDPFailures = 0;
            self.waitingForPDP = NO;
            self.directFetchInProgress = NO;
            self.currentDirectPDPURLString = nil;
            [self appendLog:@"PDP\u8fd4\u56de266900002\uff0c\u6309\u6b63\u5e38\u54cd\u5e94\u4e0a\u4f20"];
            [self submitCapturedJSONString:jsonString sourceURL:urlString];
            return;
        }

        id matchedPDPObject = SHPFindMatchingPDPObject(jsonObject, self.currentTask.shopID, self.currentTask.itemID, 0);
        if (!matchedPDPObject) {
            NSDictionary *mainIDs = SHPExtractPDPMainIDs(jsonObject);
            NSString *foundItem = mainIDs[@"item_id"];
            NSString *foundShop = mainIDs[@"shop_id"];
            [self appendLog:[NSString stringWithFormat:@"PDP\u4e0d\u5339\u914d\uff0c\u627e\u5230 %@/%@", foundShop ?: @"-", foundItem ?: @"-"]];
            return;
        }
        NSString *submitJSONString = jsonString;
        if (matchedPDPObject != jsonObject) {
            NSString *matchedJSONString = SHPJSONStringFromObject(matchedPDPObject);
            if (matchedJSONString.length) {
                submitJSONString = matchedJSONString;
            }
        }

        if (matchedPDPObject == jsonObject && submitJSONString.length < 10240) {
            NSInteger errorCode = 0;
            NSNumber *errorVal = jsonDict[@"error"];
            if ([errorVal isKindOfClass:[NSNumber class]]) {
                errorCode = errorVal.integerValue;
            }
            [self appendLog:[NSString stringWithFormat:@"PDP\u6570\u636e\u4e0d\u5b8c\u6574 error=%ld\uff0c\u7b49\u5f85\u4e2d...", (long)errorCode]];

            NSString *currentItemID = self.currentTask.itemID;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!self.waitingForPDP || !self.currentTask) {
                    return;
                }
                if (currentItemID.length && ![self.currentTask.itemID isEqualToString:currentItemID]) {
                    return;
                }
                self.waitingForPDP = NO;
                self.directFetchInProgress = NO;
                self.currentDirectPDPURLString = nil;
                NSString *reason = [NSString stringWithFormat:@"PDP\u6570\u636e\u9519\u8bef=%ld", (long)errorCode];
                if ([self handleNoDataCaptureWithMessage:reason currentItemID:currentItemID]) {
                    return;
                }
            });
            return;
        }

        self.consecutivePDPFailures = 0;
        self.waitingForPDP = NO;
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        [self appendLog:@"\u5df2\u6293\u5230PDP\u6570\u636e\uff0c\u6b63\u5728\u4e0a\u4f20"];
        [self submitCapturedJSONString:submitJSONString sourceURL:urlString];
    });
}

- (void)inspectResponseData:(NSData *)data response:(NSURLResponse *)response request:(NSURLRequest *)request error:(NSError *)error {
    [self rememberRequestContextFromRequest:request];
    [self rememberShopeeHeaders:@{} sourceURLString:response.URL.absoluteString ?: request.URL.absoluteString];

    if (error || !data.length || !self.currentTask || self.submittingCurrentTask) {
        return;
    }

    NSString *urlString = response.URL.absoluteString ?: request.URL.absoluteString;
    [self inspectCapturedData:data sourceURLString:urlString];
}

- (void)inspectParsedJSONObject:(id)object rawData:(NSData *)rawData {
    if (!self.currentTask || self.submittingCurrentTask || !self.waitingForPDP || rawData.length < 10240) {
        return;
    }

    NSString *shopID = self.currentTask.shopID;
    NSString *itemID = self.currentTask.itemID;
    id matchedPDPObject = SHPFindMatchingPDPObject(object, shopID, itemID, 0);
    if (!matchedPDPObject) {
        return;
    }

    NSString *jsonString = SHPJSONStringFromObject(matchedPDPObject);
    if (!jsonString.length && rawData.length) {
        jsonString = [[NSString alloc] initWithData:rawData encoding:NSUTF8StringEncoding];
    }

    if (jsonString.length) {
        [self appendLog:@"\u5df2\u6293\u5230PDP\u6570\u636e\uff0c\u6b63\u5728\u4e0a\u4f20"];
        self.consecutivePDPFailures = 0;
        self.waitingForPDP = NO;
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        [self submitCapturedJSONString:jsonString sourceURL:self.currentTask.pdpURL];
    }
}

- (void)handleVerifyRequiredWithMessage:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isRiskControlled = YES;
        self.isRunning = NO;
        self.requestInFlight = NO;
        self.submittingCurrentTask = NO;
        self.waitingForPDP = NO;
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        [self.pollTimer invalidate];
        self.pollTimer = nil;
        self.nextFireDate = nil;
        [self stopCountdownTimer];
        [self stopHeartbeat];
        [self clearPendingSubmissionState];
        [self persistDefaults];
        [self appendLog:message.length ? message : @"PDP\u9700\u8981\u9a8c\u8bc1\uff0c\u5df2\u6682\u505c"];
        [self refreshUI];
    });
}

- (void)handleRiskControlDetected {
    [self handleRiskControlDetectedWithMessage:@"\u68c0\u6d4b\u5230\u98ce\u63a7\uff0c\u5df2\u6682\u505c"];
}

- (void)handleRiskControlDetectedWithMessage:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.isRiskControlled) {
            return;
        }
        self.isRiskControlled = YES;

        self.isRunning = NO;
        self.requestInFlight = NO;
        self.submittingCurrentTask = NO;
        self.waitingForPDP = NO;
        self.directFetchInProgress = NO;
        self.currentDirectPDPURLString = nil;
        [self.pollTimer invalidate];
        self.pollTimer = nil;
        self.nextFireDate = nil;
        [self stopCountdownTimer];
        [self stopHeartbeat];
        self.currentTask = nil;
        [self clearPendingSubmissionState];
        [self persistDefaults];

        [self appendLog:message.length ? message : @"\u68c0\u6d4b\u5230\u98ce\u63a7\uff0c\u5df2\u6682\u505c"];
        [self refreshUI];
    });
}

@end

static char kSHPBufferKey;

static void SHPDidReceiveDataHook(id self, SEL _cmd, id module, id requestLike, id dataObject) {
    IMP origIMP = SHPOriginalIMPForClass(SHPOriginalDidReceiveDataIMPMap, object_getClass(self));
    if (origIMP) {
        ((void (*)(id, SEL, id, id, id))origIMP)(self, _cmd, module, requestLike, dataObject);
    }

    id controller = SHPExistingPluginController();
    if (controller && requestLike) {
        ((void (*)(id, SEL, id))objc_msgSend)(controller, @selector(rememberRequestContextFromRequestLikeObject:), requestLike);
    }

    if (![dataObject isKindOfClass:[NSData class]] || !requestLike) {
        return;
    }

    @try {
        NSMutableData *buffer = objc_getAssociatedObject(requestLike, &kSHPBufferKey);
        if (!buffer) {
            buffer = [NSMutableData data];
            objc_setAssociatedObject(requestLike, &kSHPBufferKey, buffer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [buffer appendData:(NSData *)dataObject];
    } @catch (__unused NSException *exception) {}
}

static void SHPDidCompleteWithErrorHook(id self, SEL _cmd, id module, id requestLike, id errorObject) {
    IMP origIMP = SHPOriginalIMPForClass(SHPOriginalDidCompleteIMPMap, object_getClass(self));
    if (origIMP) {
        ((void (*)(id, SEL, id, id, id))origIMP)(self, _cmd, module, requestLike, errorObject);
    }

    if (errorObject && errorObject != [NSNull null]) {
        return;
    }

    @try {
        id controller = SHPExistingPluginController();
        if (controller && requestLike) {
            ((void (*)(id, SEL, id))objc_msgSend)(controller, @selector(rememberRequestContextFromRequestLikeObject:), requestLike);
        }

        NSData *completeData = nil;

        NSMutableData *buffer = objc_getAssociatedObject(requestLike, &kSHPBufferKey);
        if (buffer.length) {
            completeData = [buffer copy];
            objc_setAssociatedObject(requestLike, &kSHPBufferKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        if (!completeData.length) {
            NSArray<NSString *> *dataSelectors = @[@"responseData", @"data", @"rawData", @"bodyData"];
            for (NSString *selectorName in dataSelectors) {
                id dataValue = SHPCallNoArgObject(requestLike, selectorName);
                if ([dataValue isKindOfClass:[NSData class]] && [(NSData *)dataValue length] > 0) {
                    completeData = (NSData *)dataValue;
                    break;
                }
            }
        }

        if (completeData.length) {
            id controller = SHPExistingPluginController();
            if (controller) {
                ((void (*)(id, SEL, NSData *, NSString *))objc_msgSend)(controller, @selector(inspectCapturedData:sourceURLString:), completeData, SHPURLStringFromRequestLikeObject(requestLike));
            }
        }
    } @catch (__unused NSException *exception) {}
}

static void SHPInstallShopeeSpecificHooks(void) {
    SHPOriginalDidReceiveDataIMPMap = [NSMutableDictionary dictionary];
    SHPOriginalDidCompleteIMPMap = [NSMutableDictionary dictionary];

    SEL receiveSelector = NSSelectorFromString(@"shpNetworkingModule:shpRequest:didReceiveData:");
    SEL completeSelector = NSSelectorFromString(@"shpNetworkingModule:shpRequest:didCompleteWithError:");

    int classCount = objc_getClassList(NULL, 0);
    if (classCount <= 0) {
        return;
    }

    Class *classes = (Class *)calloc((size_t)classCount, sizeof(Class));
    classCount = objc_getClassList(classes, classCount);

    for (int index = 0; index < classCount; index++) {
        @try {
            Class cls = classes[index];
            if (!cls) {
                continue;
            }
            NSString *className = NSStringFromClass(cls);
            if (!className.length) {
                continue;
            }

            Method receiveMethod = class_getInstanceMethod(cls, receiveSelector);
            if (SHPMethodHasVoidReturnAndObjectArguments(receiveMethod, 3)) {
                IMP oldIMP = NULL;
                MSHookMessageEx(cls, receiveSelector, (IMP)&SHPDidReceiveDataHook, &oldIMP);
                if (oldIMP) {
                    SHPOriginalDidReceiveDataIMPMap[className] = [NSValue valueWithPointer:(const void *)oldIMP];
                }
            }

            Method completeMethod = class_getInstanceMethod(cls, completeSelector);
            if (SHPMethodHasVoidReturnAndObjectArguments(completeMethod, 3)) {
                IMP oldIMP = NULL;
                MSHookMessageEx(cls, completeSelector, (IMP)&SHPDidCompleteWithErrorHook, &oldIMP);
                if (oldIMP) {
                    SHPOriginalDidCompleteIMPMap[className] = [NSValue valueWithPointer:(const void *)oldIMP];
                }
            }
        } @catch (__unused NSException *exception) {
            continue;
        }
    }

    free(classes);
}

static NSURLSession *SHPSessionWithConfigDelegateHook(id self, SEL _cmd, NSURLSessionConfiguration *config, id delegate, NSOperationQueue *queue) {
    NSURLSession *session = ((NSURLSession *(*)(id, SEL, id, id, id))SHPOriginalSessionWithConfigDelegateIMP)(self, _cmd, config, delegate, queue);

    id controller = SHPExistingPluginController();
    if (controller && config) {
        ((void (*)(id, SEL, NSURLSessionConfiguration *))objc_msgSend)(controller, @selector(rememberSessionConfiguration:), config);
    }

    if (!delegate) {
        return session;
    }

    @try {
        Class delegateClass = [delegate class];
        NSString *className = NSStringFromClass(delegateClass);
        if (!className.length || SHPOriginalDidReceiveDataIMPMap[className]) {
            return session;
        }

        SEL receiveSel = NSSelectorFromString(@"shpNetworkingModule:shpRequest:didReceiveData:");
        SEL completeSel = NSSelectorFromString(@"shpNetworkingModule:shpRequest:didCompleteWithError:");

        if (![delegate respondsToSelector:receiveSel]) {
            receiveSel = @selector(URLSession:dataTask:didReceiveData:);
            completeSel = @selector(URLSession:task:didCompleteWithError:);
        }

        if ([delegate respondsToSelector:receiveSel]) {
            IMP oldIMP = NULL;
            MSHookMessageEx(delegateClass, receiveSel, (IMP)&SHPDidReceiveDataHook, &oldIMP);
            if (oldIMP) {
                SHPOriginalDidReceiveDataIMPMap[className] = [NSValue valueWithPointer:(const void *)oldIMP];
            }
        }

        if ([delegate respondsToSelector:completeSel]) {
            IMP oldIMP = NULL;
            MSHookMessageEx(delegateClass, completeSel, (IMP)&SHPDidCompleteWithErrorHook, &oldIMP);
            if (oldIMP) {
                SHPOriginalDidCompleteIMPMap[className] = [NSValue valueWithPointer:(const void *)oldIMP];
            }
        }
    } @catch (__unused NSException *e) {}

    return session;
}

%ctor {
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        if (!SHPBundleIDIsSupportedShopee(bundleID)) {
            return;
        }

        SHPOriginalDidReceiveDataIMPMap = [NSMutableDictionary dictionary];
        SHPOriginalDidCompleteIMPMap = [NSMutableDictionary dictionary];

        dispatch_async(dispatch_get_main_queue(), ^{
            id controller = SHPSharedPluginController();
            if (controller) {
                ((void (*)(id, SEL))objc_msgSend)(controller, @selector(start));
            }
        });
    }
}
