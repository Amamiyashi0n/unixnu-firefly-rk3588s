#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <libproc.h>
#include <objc/runtime.h>
#include <string.h>
#include <xpc/xpc.h>

static BOOL is_bluetoothd_peer(void) {
    NSXPCConnection *conn = [NSXPCConnection currentConnection];
    if (!conn) return NO;
    char name[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_name(conn.processIdentifier, name, sizeof(name)) <= 0) return NO;
    return strcmp(name, "bluetoothd") == 0;
}

@interface FireflyCoreWiFiStub : NSObject
@end

@implementation FireflyCoreWiFiStub

- (void)queryInterfaceNamesWithRequestParams:(id)params
                                       reply:(void (^)(NSError *, NSArray<NSString *> *))reply {
    (void)params;
    if (!reply) return;
    reply(nil, is_bluetoothd_peer() ? @[@"en1"] : @[]);
}

- (void)queryVirtualInterfaceNamesWithRequestParams:(id)params
                                              reply:(void (^)(NSError *, NSArray<NSString *> *))reply {
    (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryInterfaceNameWithRequestParams:(id)params
                                      reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (!reply) return;
    reply(nil, is_bluetoothd_peer() ? @"en1" : nil);
}

- (void)queryParentInterfaceNameWithRequestParams:(id)params
                                            reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryPowerWithRequestParams:(id)params
                              reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(is_bluetoothd_peer() ? 1 : 0));
}

- (void)queryPowerStateWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (!reply) return;
    int32_t v = is_bluetoothd_peer() ? 1 : 0;
    reply(nil, [NSData dataWithBytes:&v length:sizeof(v)]);
}

- (void)queryStateWithRequestParams:(id)params
                              reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryIsNetworkServiceEnabledWithRequestParams:(id)params
                                                reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryOpModeWithRequestParams:(id)params
                               reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryPHYModeWithRequestParams:(id)params
                                reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)querySupportedPHYModesWithRequestParams:(id)params
                                          reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)querySecurityWithRequestParams:(id)params
                                 reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryBSSIDWithRequestParams:(id)params
                              reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)querySSIDWithRequestParams:(id)params
                             reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryRSSIWithRequestParams:(id)params
                             reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryNoiseWithRequestParams:(id)params
                              reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryTxRateWithRequestParams:(id)params
                               reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryTxPowerWithRequestParams:(id)params
                                reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryPowersaveWithRequestParams:(id)params
                                  reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryPowerDebugInfoWithRequestParams:(id)params
                                       reply:(void (^)(NSError *, NSDictionary *))reply {
    (void)params;
    if (reply) reply(nil, @{});
}

- (void)queryCountryCodeWithRequestParams:(id)params
                                    reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryMACAddressWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryHardwareMACAddressWithRequestParams:(id)params
                                           reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryInterfaceCapabilitiesWithRequestParams:(id)params
                                              reply:(void (^)(NSError *, NSArray *))reply {
    (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryKnownNetworkProfilesWithProperties:(id)props
                                  requestParams:(id)params
                                          reply:(void (^)(NSError *, NSArray *))reply {
    (void)props; (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryHardwareSupportedChannelsWithRequestParams:(id)params
                                                  reply:(void (^)(NSError *, NSArray *))reply {
    (void)params;
    if (reply) reply(nil, @[]);
}

- (void)querySupportedChannelsWithCountryCode:(id)cc
                                requestParams:(id)params
                                        reply:(void (^)(NSError *, NSArray *))reply {
    (void)cc; (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryChannelWithRequestParams:(id)params
                                reply:(void (^)(NSError *, id))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryAuthTypeWithRequestParams:(id)params
                                 reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryMCSIndexWithRequestParams:(id)params
                                 reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryMaxLinkSpeedWithRequestParams:(id)params
                                     reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryMaxNSSForAPWithRequestParams:(id)params
                                    reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryNumberOfSpatialStreamsWithRequestParams:(id)params
                                               reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryTxNSSWithRequestParams:(id)params
                              reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryVirtualInterfaceRoleWithRequestParams:(id)params
                                             reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryWAPISubtypeWithRequestParams:(id)params
                                    reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryWEPSubtypeWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryWoWEnabledWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSNumber *))reply {
    (void)params;
    if (reply) reply(nil, @(0));
}

- (void)queryAWDLOpModeWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryAWDLPeerTrafficRegistrationWithRequestParams:(id)params
                                                    reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryAWDLSidecarDiagnosticsWithRequestParams:(id)params
                                               reply:(void (^)(NSError *, NSData *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)performScanWithParameters:(id)scanParams
                    requestParams:(id)params
                            reply:(void (^)(NSError *, NSArray *))reply {
    (void)scanParams; (void)params;
    if (reply) reply(nil, @[]);
}

- (void)startMonitoringEvent:(id)event
               requestParams:(id)params
                       reply:(void (^)(NSError *))reply {
    (void)event; (void)params;
    if (reply) reply(nil);
}

- (void)stopMonitoringEvent:(id)event
              requestParams:(id)params
                      reply:(void (^)(NSError *))reply {
    (void)event; (void)params;
    if (reply) reply(nil);
}

- (void)stopMonitoringAllEventsWithRequestParams:(id)params
                                           reply:(void (^)(NSError *))reply {
    (void)params;
    if (reply) reply(nil);
}

- (void)cancelRequestsWithUUID:(id)uuid reply:(void (^)(NSError *))reply {
    (void)uuid;
    if (reply) reply(nil);
}

- (void)setPower:(BOOL)power requestParams:(id)params reply:(void (^)(NSError *))reply {
    (void)power; (void)params;
    if (reply) reply(nil);
}

- (void)setChannel:(id)ch requestParams:(id)params reply:(void (^)(NSError *))reply {
    (void)ch; (void)params;
    if (reply) reply(nil);
}

- (void)disassociateWithReason:(NSInteger)reason requestParams:(id)params reply:(void (^)(NSError *))reply {
    (void)reason; (void)params;
    if (reply) reply(nil);
}

@end

@interface FireflyXPCDelegate : NSObject <NSXPCListenerDelegate>
@property(nonatomic, strong) FireflyCoreWiFiStub *stub;
@property(nonatomic, strong) Protocol *proto;
@end

@implementation FireflyXPCDelegate

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)conn {
    (void)listener;
    if (self.proto) {
        conn.exportedInterface = [NSXPCInterface interfaceWithProtocol:self.proto];
    }
    conn.exportedObject = self.stub;
    [conn resume];
    return YES;
}

@end

static void attach_airportd_stub(dispatch_queue_t q) {
    xpc_connection_t listener = xpc_connection_create_mach_service(
        "com.apple.airportd", q, XPC_CONNECTION_MACH_SERVICE_LISTENER);
    if (!listener) return;
    xpc_connection_set_event_handler(listener, ^(xpc_object_t event) {
        if (xpc_get_type(event) == XPC_TYPE_CONNECTION) {
            xpc_connection_t peer = (xpc_connection_t)event;
            xpc_connection_set_target_queue(peer, q);
            xpc_connection_set_event_handler(peer, ^(xpc_object_t msg) {
                if (xpc_get_type(msg) == XPC_TYPE_DICTIONARY) {
                    xpc_object_t reply = xpc_dictionary_create_reply(msg);
                    if (reply) {
                        xpc_connection_send_message(peer, reply);
                    }
                }
            });
            xpc_connection_resume(peer);
        }
    });
    xpc_connection_resume(listener);
}

int main(void) {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/CoreWiFi.framework/CoreWiFi", RTLD_LAZY);
        Protocol *proto = objc_getProtocol("CWFXPCRequestProtocolCoreWLAN");

        dispatch_queue_t q = dispatch_queue_create("org.unixnu.firefly.airportd", DISPATCH_QUEUE_SERIAL);
        attach_airportd_stub(q);

        FireflyXPCDelegate *delegate = [FireflyXPCDelegate new];
        delegate.stub = [FireflyCoreWiFiStub new];
        delegate.proto = proto;

        NSXPCListener *cwl = [[NSXPCListener alloc] initWithMachServiceName:@"com.apple.corewlan-xpc"];
        cwl.delegate = delegate;
        [cwl resume];

        [[NSRunLoop mainRunLoop] run];
    }
    return 0;
}
