#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <xpc/xpc.h>

@interface FireflyCoreWiFiStub : NSObject
- (void)queryInterfaceNamesWithRequestParams:(id)params
                                       reply:(void (^)(NSError *, NSArray<NSString *> *))reply;
- (void)queryVirtualInterfaceNamesWithRequestParams:(id)params
                                              reply:(void (^)(NSError *, NSArray<NSString *> *))reply;
- (void)queryInterfaceNameWithRequestParams:(id)params
                                      reply:(void (^)(NSError *, NSString *))reply;
- (void)queryParentInterfaceNameWithRequestParams:(id)params
                                            reply:(void (^)(NSError *, NSString *))reply;
- (void)queryPowerWithRequestParams:(id)params
                              reply:(void (^)(NSError *, BOOL))reply;
- (void)queryPowerStateWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSInteger))reply;
- (void)startMonitoringEvent:(id)event
               requestParams:(id)params
                       reply:(void (^)(NSError *))reply;
- (void)stopMonitoringEvent:(id)event
              requestParams:(id)params
                      reply:(void (^)(NSError *))reply;
- (void)stopMonitoringAllEventsWithRequestParams:(id)params
                                           reply:(void (^)(NSError *))reply;
@end

@implementation FireflyCoreWiFiStub

- (void)queryInterfaceNamesWithRequestParams:(id)params
                                       reply:(void (^)(NSError *, NSArray<NSString *> *))reply {
    (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryVirtualInterfaceNamesWithRequestParams:(id)params
                                              reply:(void (^)(NSError *, NSArray<NSString *> *))reply {
    (void)params;
    if (reply) reply(nil, @[]);
}

- (void)queryInterfaceNameWithRequestParams:(id)params
                                      reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryParentInterfaceNameWithRequestParams:(id)params
                                            reply:(void (^)(NSError *, NSString *))reply {
    (void)params;
    if (reply) reply(nil, nil);
}

- (void)queryPowerWithRequestParams:(id)params
                              reply:(void (^)(NSError *, BOOL))reply {
    (void)params;
    if (reply) reply(nil, NO);
}

- (void)queryPowerStateWithRequestParams:(id)params
                                   reply:(void (^)(NSError *, NSInteger))reply {
    (void)params;
    if (reply) reply(nil, 0);
}

- (void)startMonitoringEvent:(id)event
               requestParams:(id)params
                       reply:(void (^)(NSError *))reply {
    (void)event;
    (void)params;
    if (reply) reply(nil);
}

- (void)stopMonitoringEvent:(id)event
              requestParams:(id)params
                      reply:(void (^)(NSError *))reply {
    (void)event;
    (void)params;
    if (reply) reply(nil);
}

- (void)stopMonitoringAllEventsWithRequestParams:(id)params
                                           reply:(void (^)(NSError *))reply {
    (void)params;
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
