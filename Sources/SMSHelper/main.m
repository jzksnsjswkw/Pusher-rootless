//
// The SMS database is readable by imagent and by a process launchd starts with
// the Messages entitlement — and by nothing else. SpringBoard cannot open it, and
// an injected dylib cannot be granted the entitlement (AMFI refuses entitlements
// on a dylib: they belong to the main binary).
//
// This is that main binary. It is a LaunchDaemon with `MachServices`, and the
// tweak reaches it over NSXPCConnection. The alternative — injecting into imagent
// and riding its permissions — was what this project did first, and it needed
// libSandy to widen the daemon's sandbox, SandyXpc to reach it, and a
// `mach-register` exception to keep `imagent` from aborting on a refused
// `bootstrap_check_in`. A daemon with its own entitlements needs none of that.
//
// One question is answered: given a message GUID, which number received it.
// Turning that number into a SIM slot is SpringBoard's job, against CoreTelephony,
// so nothing about a SIM is read here.

#import <Foundation/Foundation.h>
#import <sqlite3.h>

static const char *kDatabasePath = "/var/mobile/Library/SMS/sms.db";

@protocol PusherSMSProtocol
- (void)receivingNumberForGuid:(NSString *)guid
                         reply:(void (^)(BOOL found, NSString *number))reply;
@end

/// Reads `destination_caller_id` out of one message row.
///
/// `account` looks like the receiving number and is not: it holds the device's
/// default number and is identical for every message, which is why a lookup on it
/// cannot tell two SIMs apart. `destination_caller_id` is the row's record of the
/// number the message came in on.
static NSString *ReceivingNumber(NSString *guid) {
  if (guid.length == 0) return nil;

  sqlite3 *db = NULL;
  if (sqlite3_open_v2(kDatabasePath, &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
    if (db) sqlite3_close(db);
    NSLog(@"[PusherSMS] open failed: %s", db ? sqlite3_errmsg(db) : "no handle");
    return nil;
  }

  NSString *number = nil;
  sqlite3_stmt *stmt = NULL;
  if (sqlite3_prepare_v2(db,
        "SELECT destination_caller_id FROM message WHERE guid = ? LIMIT 1",
        -1, &stmt, NULL) == SQLITE_OK) {
    sqlite3_bind_text(stmt, 1, guid.UTF8String, -1, SQLITE_TRANSIENT);
    if (sqlite3_step(stmt) == SQLITE_ROW) {
      const unsigned char *raw = sqlite3_column_text(stmt, 0);
      if (raw && *raw) number = [NSString stringWithUTF8String:(const char *)raw];
    }
    sqlite3_finalize(stmt);
  } else {
    NSLog(@"[PusherSMS] prepare failed: %s", sqlite3_errmsg(db));
  }
  sqlite3_close(db);
  return number;
}

@interface PusherSMSService : NSObject <PusherSMSProtocol, NSXPCListenerDelegate>
@end

@implementation PusherSMSService

- (void)receivingNumberForGuid:(NSString *)guid
                         reply:(void (^)(BOOL, NSString *))reply {
  NSString *number = ReceivingNumber(guid);
  reply(number != nil, number);
}

- (BOOL)listener:(NSXPCListener *)listener
    shouldAcceptNewConnection:(NSXPCConnection *)connection {
  connection.exportedInterface =
      [NSXPCInterface interfaceWithProtocol:@protocol(PusherSMSProtocol)];
  connection.exportedObject = self;
  [connection resume];
  return YES;
}

@end

int main(int argc, char **argv) {
  @autoreleasepool {
    NSLog(@"[PusherSMS] daemon starting pid=%d", getpid());
    // The service name is the one the LaunchDaemon plist registers under
    // `MachServices`, and the one `SMSXPC` connects to. If they disagree the
    // listener is created but nothing can ever reach it.
    NSXPCListener *listener =
        [[NSXPCListener alloc] initWithMachServiceName:@"com.jzksnsjswkw.pusher.sms"];
    if (!listener) {
      NSLog(@"[PusherSMS] listener creation failed");
      return 1;
    }
    PusherSMSService *service = [[PusherSMSService alloc] init];
    listener.delegate = service;
    [listener resume];
    NSLog(@"[PusherSMS] listening");
    [[NSRunLoop currentRunLoop] run];
  }
  return 0;
}
