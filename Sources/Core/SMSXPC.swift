import Foundation

/// The client half of the SMS lookup.
///
/// `PusherSMSHelper` is a LaunchDaemon with the Messages entitlement, because only
/// a main binary can hold it — a dylib in SpringBoard cannot open `sms.db` at all
/// (`AMFI: constraint violation ... has entitlements but is not a main binary`).
/// The daemon answers one question: which number received the message with this
/// GUID.
///
/// It used to be a dylib injected into `imagent`, reached through SandyXpc and a
/// libSandy profile that widened that daemon's sandbox. That is gone: a process
/// launchd starts with its own entitlements needs neither the injection nor the
/// profile, and this file is plain `NSXPCConnection`.
enum SMSXPC {
    /// The mach service the LaunchDaemon registers, and the message protocol it
    /// exports. Both are fixed by the plist and by the daemon's own interface
    /// declaration; a change in one of them has to be made in all three.
    static let machServiceName = "com.jzksnsjswkw.pusher.sms"

    /// How long to wait before deciding the daemon is not going to answer.
    ///
    /// The lookup runs on the push queue, which is already off the main thread, so
    /// a slow answer costs a late notification rather than a frozen screen. The
    /// bound is what keeps an unreachable daemon from queueing pushes behind it.
    static let timeout: TimeInterval = 1.5

    /// A message id in, the receiving number out.
    ///
    /// `nil` when the daemon does not answer, which is a miss rather than an
    /// error: the caller is decorating a push that is already going out.
    static func lookup(guid: String) -> [String: Any]? {
        guard !guid.isEmpty else { return nil }
        guard let connection = makeConnection() else {
            PusherLog.info("[PusherSMS] cannot open a connection to \(machServiceName)")
            return nil
        }

        let done = DispatchSemaphore(value: 0)
        var found = false
        var number: String?
        var failure: String?

        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            failure = (error as NSError?)?.localizedDescription ?? "unknown error"
            done.signal()
        }
        guard let service = proxy as? PusherSMSProtocol else {
            PusherLog.info("[PusherSMS] proxy is not PusherSMSProtocol")
            connection.invalidate()
            return nil
        }

        service.receivingNumber(forGuid: guid) { ok, replyNumber in
            found = ok
            number = replyNumber
            done.signal()
        }

        if done.wait(timeout: .now() + timeout) == .timedOut {
            // A connection that never answered holds its reply block forever; the
            // push queue would be one message closer to being stuck with every
            // miss. Dropping it lets the next lookup start from a live one.
            PusherLog.info("[PusherSMS] client: timeout after \(timeout)s")
            connection.invalidate()
            return nil
        }
        connection.invalidate()

        if let failure {
            PusherLog.info("[PusherSMS] client: \(failure)")
            return nil
        }
        var reply: [String: Any] = ["found": found]
        if let number { reply["phoneNumber"] = number }
        return reply
    }

    /// The interface and the connection, built once per call.
    ///
    /// A fresh connection each time is deliberate: the lookup already waits up to
    /// 1.5s on a semaphore, and a cached connection adds a state machine to reason
    /// about (interrupted, invalidated, reconnecting) for a saving of microseconds
    /// on a path that runs once per SMS.
    private static func makeConnection() -> NSXPCConnection? {
        // The SDK marks `initWithMachServiceName:options:` unavailable on iOS
        // (it is documented for macOS and the simulator), which leaves Swift with
        // a failable import — hence the unwrap. The method itself exists in the
        // shared cache and is what an XPC client to a LaunchDaemon has always
        // used on iOS.
        guard let connection = NSXPCConnection(
            machServiceName: machServiceName,
            options: .privileged
        ) else { return nil }
        connection.remoteObjectInterface = NSXPCInterface(with: PusherSMSProtocol.self)
        connection.resume()
        return connection
    }
}

/// A method with the exact selector the daemon exports: `receivingNumberForGuid:reply:`.
///
/// Written as a protocol rather than a closure call because NSXPC encodes the
/// selector, not a name of our choosing — `@objc` on the requirement below is what
/// makes the Swift name `receivingNumber(forGuid:reply:)` reach the wire as
/// `receivingNumberForGuid:reply:`. Without it the daemon receives a selector it
/// does not implement and the call fails with nothing to log but "connection
/// interrupted".
@objc protocol PusherSMSProtocol {
    @objc(receivingNumberForGuid:reply:)
    func receivingNumber(forGuid guid: String,
                         reply: @escaping (Bool, String?) -> Void)
}
