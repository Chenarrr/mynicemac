
// Reads the system Now Playing session and prints it as one JSON line, or,
// watching, one line each time it changes.
//
// Since macOS 15.4 MediaRemote answers `MRMediaRemoteGetNowPlayingInfo` with
// nothing unless the calling process carries Apple's own signature, so the
// app cannot read it in-process any more. `/usr/bin/perl` is a platform
// binary and can; `Resources/now-playing.pl` loads this library into perl
// with DynaLoader and calls `nex_now_playing_get`. The app runs that
// through `BoundedProcessRunner` and parses the line
// (`RadialNowPlayingSupport.adapterReply`). Nothing here is linked into the
// app: the library is built and signed on its own by build.sh.

import Foundation

private typealias InfoCallback = @convention(block) (NSDictionary?) -> Void
private typealias InfoFunction = @convention(c) (DispatchQueue, @escaping InfoCallback) -> Void
private typealias PIDCallback = @convention(block) (Int32) -> Void
private typealias PIDFunction = @convention(c) (DispatchQueue, @escaping PIDCallback) -> Void
private typealias DisplayIDCallback = @convention(block) (NSString?) -> Void
private typealias DisplayIDFunction = @convention(c) (DispatchQueue, @escaping DisplayIDCallback) -> Void
private typealias IsPlayingCallback = @convention(block) (Bool) -> Void
private typealias IsPlayingFunction = @convention(c) (DispatchQueue, @escaping IsPlayingCallback) -> Void

/// Artwork travels base64-encoded on one line; anything past this is dropped
/// rather than pushed through the pipe. Same cap as
/// `RadialNowPlayingSupport.maximumArtworkBytes`, which the app applies to
/// the decoded bytes; the bridge's pipe cap is sized from it (base64 is 4/3
/// of the bytes) and has to move with it.
private let maximumArtworkBytes = 12 * 1_024 * 1_024

private func function<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, as type: T.Type) -> T? {
    guard let handle, let symbol = dlsym(handle, name) else { return nil }
    return unsafeBitCast(symbol, to: type)
}

private func emit(_ reply: [String: Any]) {
    let data = (try? JSONSerialization.data(withJSONObject: reply)) ?? Data("{\"error\":\"json\"}".utf8)
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}

private let mediaRemotePath = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"

/// Everything MediaRemote says about the session, read once. Nil when the
/// framework does not answer at all.
private func readNowPlaying(_ handle: UnsafeMutableRawPointer?) -> [String: Any]? {
    guard let getInfo = function(handle, "MRMediaRemoteGetNowPlayingInfo", as: InfoFunction.self) else {
        return nil
    }
    let queue = DispatchQueue(label: "com.nex.now-playing-adapter")
    let group = DispatchGroup()
    let lock = NSLock()
    var reply: [String: Any] = [:]
    func set(_ key: String, _ value: Any?) {
        guard let value else { return }
        lock.lock()
        reply[key] = value
        lock.unlock()
    }

    group.enter()
    getInfo(queue) { info in
        let info = (info as? [String: Any]) ?? [:]
        for key in ["kMRMediaRemoteNowPlayingInfoTitle",
                    "kMRMediaRemoteNowPlayingInfoArtist",
                    "kMRMediaRemoteNowPlayingInfoAlbum"] {
            set(key, info[key] as? String)
        }
        set("kMRMediaRemoteNowPlayingInfoPlaybackRate",
            (info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue)
        // Position: elapsed seconds as of the timestamp, plus the length.
        set("kMRMediaRemoteNowPlayingInfoElapsedTime",
            (info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)?.doubleValue)
        set("kMRMediaRemoteNowPlayingInfoDuration",
            (info["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue)
        set("kMRMediaRemoteNowPlayingInfoTimestamp",
            (info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date)?.timeIntervalSince1970)
        if let artwork = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data,
           !artwork.isEmpty, artwork.count <= maximumArtworkBytes {
            set("artworkBase64", artwork.base64EncodedString())
        }
        group.leave()
    }
    if let getPID = function(handle, "MRMediaRemoteGetNowPlayingApplicationPID", as: PIDFunction.self) {
        group.enter()
        getPID(queue) { pid in
            set("pid", pid)
            group.leave()
        }
    }
    if let getDisplayID = function(handle, "MRMediaRemoteGetNowPlayingApplicationDisplayID",
                                   as: DisplayIDFunction.self) {
        group.enter()
        getDisplayID(queue) { identifier in
            set("displayID", identifier as String?)
            group.leave()
        }
    }
    if let getIsPlaying = function(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying",
                                   as: IsPlayingFunction.self) {
        group.enter()
        getIsPlaying(queue) { isPlaying in
            set("isPlaying", isPlaying)
            group.leave()
        }
    }

    // Blocks until every callback has fired. The only deadline is the app's:
    // the bridge kills perl at its own timeout, and a killed run reads as
    // nothing playing, so a second clock here would only shorten that budget.
    group.wait()
    lock.lock()
    defer { lock.unlock() }
    return reply
}

/// Entry point called from perl. Prints exactly one line and returns.
@_cdecl("nex_now_playing_get")
public func nexNowPlayingGet() {
    guard let reply = readNowPlaying(dlopen(mediaRemotePath, RTLD_LAZY)) else {
        emit(["error": "MRMediaRemoteGetNowPlayingInfo unavailable"])
        return
    }
    emit(reply)
}

private typealias RegisterFunction = @convention(c) (DispatchQueue) -> Void

/// The string a MediaRemote notification constant holds; its own name when
/// the symbol cannot be found, which is what it has always held.
private func notificationName(_ handle: UnsafeMutableRawPointer?, _ symbol: String) -> Notification.Name {
    guard let handle, let pointer = dlsym(handle, symbol) else { return Notification.Name(symbol) }
    return Notification.Name(pointer.load(as: Unmanaged<CFString>.self).takeUnretainedValue() as String)
}

/// Entry point for watching, called from perl the same way: one line now,
/// then one line each time Now Playing changes (another track, play or
/// pause, a seek, another player), and nothing in between. A burst of
/// changes reads once. The app holds this process's input open for as long
/// as it wants news; closing it, or going away, ends the watch.
@_cdecl("nex_now_playing_watch")
public func nexNowPlayingWatch() {
    let handle = dlopen(mediaRemotePath, RTLD_LAZY)
    guard let register = function(handle, "MRMediaRemoteRegisterForNowPlayingNotifications",
                                  as: RegisterFunction.self),
          readNowPlaying(handle) != nil else {
        emit(["error": "watch unavailable"])
        return
    }
    let queue = DispatchQueue(label: "com.nex.now-playing-watch")
    var scheduled = false
    func report() {
        scheduled = false
        if let reply = readNowPlaying(handle) { emit(reply) }
    }
    register(queue)
    for symbol in ["kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                   "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                   "kMRMediaRemoteNowPlayingApplicationDidChangeNotification"] {
        NotificationCenter.default.addObserver(forName: notificationName(handle, symbol), object: nil,
                                               queue: nil) { _ in
            queue.async {
                guard !scheduled else { return }
                scheduled = true
                queue.asyncAfter(deadline: .now() + 0.15) { report() }
            }
        }
    }
    queue.async { report() }
    // A slow read as well, in case a change ever goes unannounced: in this
    // process it costs one question to MediaRemote, not a new process.
    let safety = DispatchSource.makeTimerSource(queue: queue)
    safety.schedule(deadline: .now() + 30, repeating: 30, leeway: .seconds(5))
    safety.setEventHandler { report() }
    safety.resume()
    let input = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: queue)
    input.setEventHandler {
        var byte: UInt8 = 0
        if read(STDIN_FILENO, &byte, 1) <= 0 { exit(0) }
    }
    input.resume()
    CFRunLoopRun()
}

private typealias SetElapsedFunction = @convention(c) (Double) -> Void

/// Entry point for seeking, called from perl the same way: the target, in
/// seconds, comes in NEX_SEEK. Prints exactly one line and returns.
@_cdecl("nex_now_playing_seek")
public func nexNowPlayingSeek() {
    let handle = dlopen(mediaRemotePath, RTLD_LAZY)
    guard let seconds = ProcessInfo.processInfo.environment["NEX_SEEK"].flatMap(Double.init),
          seconds.isFinite, seconds >= 0,
          let setElapsed = function(handle, "MRMediaRemoteSetElapsedTime", as: SetElapsedFunction.self) else {
        emit(["error": "seek unavailable"])
        return
    }
    setElapsed(seconds)
    emit(["seeked": seconds])
}
