import Foundation
#if os(iOS)
@preconcurrency import CoreNFC

/// NFC read/write of Cashu tokens via NDEF records, using `NFCTagReaderSession`.
///
/// Why the tag session (not `NFCNDEFReaderSession`): App Store validation for
/// the iOS 26 SDK rejects the legacy `NDEF` value in the
/// `com.apple.developer.nfc.readersession.formats` entitlement ("NDEF is
/// disallowed", ITMS-90778). Only `TAG` is allowed, which means detecting raw
/// tags and doing NDEF I/O through the concrete tag types — all of which
/// (MiFare/ISO7816/ISO15693/FeliCa) conform to `NFCNDEFTag`, so the NDEF
/// read/write logic is unchanged.
///
/// Platform reality (checked 2026-07): iOS does NOT allow one iPhone to present
/// itself as a tag to another iPhone outside the EEA (Host Card Emulation is
/// entitlement-gated and region-locked), so true "tap two iPhones" is not
/// available here. What IS available with the standard tag-reading capability:
///   • READ a token from a physical NFC card/sticker, or from an Android wallet
///     acting as an HCE tag;
///   • WRITE a token onto a writable NDEF card (an offline bearer "Cashu card").
/// For iPhone↔iPhone, use the QR path (TokenQRView/TokenQRDisplay) instead.
///
/// Requires the "Near Field Communication Tag Reading" capability with format
/// TAG only, and NFCReaderUsageDescription. Until the capability is present,
/// `isAvailable` is false and the calls no-op gracefully.
@MainActor
final class NFCService {
    static var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    /// The NFC sheet currently up, if any.
    private var run: NFCRun?

    /// Present the system NFC sheet and read a Cashu token from the first tag
    /// that carries one (in an NDEF text or URI record).
    func readToken(onToken: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        start(.read, alertMessage: "Hold your iPhone near the Cashu card or tag.", onSuccess: onToken, onError: onError)
    }

    /// Present the system NFC sheet and write `token` onto the first writable
    /// NDEF tag tapped (creates an offline bearer "Cashu card"). Success is
    /// reported only after the card has been read back and holds the token.
    func writeToken(_ token: String, onSuccess: @escaping () -> Void, onError: @escaping (String) -> Void) {
        start(.write(token), alertMessage: "Hold your iPhone near a writable NFC card to load the token.",
              onSuccess: { _ in onSuccess() }, onError: onError)
    }

    private func start(_ job: NFCRun.Job, alertMessage: String,
                       onSuccess: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        guard Self.isAvailable else {
            onError("NFC is not available on this device.")
            return
        }
        // A sheet that is somehow still up belongs to an earlier request; its
        // result no longer matters to anyone.
        run?.abandon()
        let run = NFCRun(job: job) { [weak self] run, outcome in
            // Each sheet reports to its own callbacks, and only the current
            // one may clear `run`: a late callback from an old sheet cannot
            // disturb a newer one.
            if self?.run === run { self?.run = nil }
            switch outcome {
            case .success(let token): onSuccess(token)
            case .failure(let message): onError(message)
            case .cancelled: break
            }
        }
        self.run = run
        run.begin(alertMessage: alertMessage)
    }
}

/// One showing of the system NFC sheet. What it is for (read, or write this
/// token) is fixed when it is created, so a tag detected late can never be
/// handled with the settings of a later request. Reports exactly once.
private final class NFCRun: NSObject, NFCTagReaderSessionDelegate, @unchecked Sendable {
    enum Job {
        case read
        case write(String)
    }

    enum Outcome {
        case success(String)
        case failure(String)
        /// The user closed the sheet, or a newer request replaced this one.
        case cancelled
    }

    private let job: Job
    private let onEnd: @MainActor (NFCRun, Outcome) -> Void
    private var session: NFCTagReaderSession?
    private let lock = NSLock()
    private var ended = false

    init(job: Job, onEnd: @escaping @MainActor (NFCRun, Outcome) -> Void) {
        self.job = job
        self.onEnd = onEnd
    }

    func begin(alertMessage: String) {
        // .iso14443 covers NTAG/MiFare cards and Android HCE; .iso15693 covers
        // vicinity tags. Both families' tag objects conform to NFCNDEFTag.
        let session = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: nil)
        self.session = session
        session?.alertMessage = alertMessage
        session?.begin()
        if session == nil { end(.failure("NFC could not be started.")) }
    }

    /// Replaced by a newer request: close the sheet without reporting.
    func abandon() {
        lock.lock(); ended = true; lock.unlock()
        session?.invalidate()
    }

    private func end(_ outcome: Outcome) {
        lock.lock()
        let first = !ended
        ended = true
        lock.unlock()
        guard first else { return }
        Task { @MainActor in self.onEnd(self, outcome) }
    }

    private func succeed(_ session: NFCTagReaderSession, _ message: String, token: String) {
        session.alertMessage = message
        session.invalidate()
        end(.success(token))
    }

    private func fail(_ session: NFCTagReaderSession, _ message: String) {
        session.invalidate(errorMessage: message)
        end(.failure(message))
    }

    // MARK: NFCTagReaderSessionDelegate

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        // Also arrives after `succeed` and `fail`; `end` ignores it then.
        if (error as? NFCReaderError)?.code == .readerSessionInvalidationErrorUserCanceled {
            end(.cancelled)
        } else {
            end(.failure(error.localizedDescription))
        }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard tags.count == 1, let tag = tags.first else {
            // Writing money to "one of the cards nearby" is not acceptable.
            session.alertMessage = "More than one tag found. Hold only one near the iPhone."
            session.restartPolling()
            return
        }
        guard let ndef = NFCToken.ndefTag(from: tag) else {
            fail(session, "This tag type isn't supported.")
            return
        }
        let link = Link(session: session, tag: ndef)
        session.connect(to: tag) { error in
            if let error {
                self.fail(link.session, error.localizedDescription)
                return
            }
            switch self.job {
            case .read: self.read(link)
            case .write(let token): self.write(token, link)
            }
        }
    }

    /// The session and the connected tag, passed between CoreNFC's completion
    /// handlers. CoreNFC's classes are not marked Sendable; they are only ever
    /// touched from the session's own callback queue here.
    private struct Link: @unchecked Sendable {
        let session: NFCTagReaderSession
        let tag: NFCNDEFTag
        var message: NFCNDEFMessage?
    }

    private func read(_ link: Link) {
        link.tag.readNDEF { message, _ in
            if let message, let token = NFCToken.token(in: message) {
                self.succeed(link.session, "Token received.", token: token)
            } else {
                self.fail(link.session, "No Cashu token found on this tag.")
            }
        }
    }

    private func write(_ token: String, _ bare: Link) {
        let session = bare.session, tag = bare.tag
        guard let payload = NFCNDEFPayload.wellKnownTypeTextPayload(string: token, locale: Locale(identifier: "en")) else {
            fail(session, "Could not encode token.")
            return
        }
        var link = bare
        link.message = NFCNDEFMessage(records: [payload])
        let ready = link
        tag.queryNDEFStatus { status, capacity, error in
            let session = ready.session, tag = ready.tag
            guard let message = ready.message else { return }
            if let error {
                self.fail(session, error.localizedDescription)
                return
            }
            guard status == .readWrite else {
                self.fail(session, "This tag is not writable.")
                return
            }
            guard message.length <= capacity else {
                // Token size scales with proof count (≈100 B/proof), so it ranges
                // from ~250 B (one proof) to ~800+ B (a many-proof amount like 63).
                // Recommend the smallest standard NTAG that actually fits THIS
                // token, since even an NTAG215 (≈492 B usable) overflows on large
                // ones. Above NTAG216, no sticker fits — fall back to QR/copy.
                let need = message.length
                let advice = need <= 872
                    ? "Use an NTAG216 (888-byte) card."
                    : "This token is too large for any NTAG card. Share it by QR or copy instead."
                self.fail(session, "This card holds \(capacity) bytes but the token needs \(need). \(advice)")
                return
            }
            tag.writeNDEF(message) { error in
                let session = ready.session, tag = ready.tag
                if let error {
                    self.fail(session, error.localizedDescription)
                    return
                }
                // Read it back. The card is about to be handed over as money,
                // so "the write call returned" is not enough.
                tag.readNDEF { written, _ in
                    let session = ready.session
                    if let written, NFCToken.token(in: written) == token {
                        self.succeed(session, "Token written and checked.", token: token)
                    } else {
                        self.fail(session, "The card did not return the token after writing. Do not hand it over. Try again, or use another card.")
                    }
                }
            }
        }
    }
}

/// Finding a Cashu token in what a tag holds.
enum NFCToken {
    /// The concrete tag behind an `NFCTag`, as an NDEF-capable tag.
    static func ndefTag(from tag: NFCTag) -> NFCNDEFTag? {
        switch tag {
        case .miFare(let t): return t
        case .iso7816(let t): return t
        case .iso15693(let t): return t
        case .feliCa(let t): return t
        @unknown default: return nil
        }
    }

    static func token(in message: NFCNDEFMessage) -> String? {
        for record in message.records {
            guard record.typeNameFormat == .nfcWellKnown,
                  let type = String(data: record.type, encoding: .utf8) else { continue }
            if type == "T" {
                // Text record: [status byte][language code][text]
                let payload = record.payload
                guard payload.count > 1 else { continue }
                let textStart = 1 + Int(payload[payload.startIndex] & 0x3F)
                guard payload.count > textStart,
                      let text = String(data: payload.dropFirst(textStart), encoding: .utf8) else { continue }
                if let token = cashuToken(text) { return token }
            } else if type == "U", let uri = record.wellKnownTypeURIPayload()?.absoluteString {
                // URI record, possibly a cashu:<token> link.
                if let token = cashuToken(uri) { return token }
            }
        }
        return nil
    }

    /// `text` as a bare token (link prefix and surrounding space removed), or
    /// nil if it is not a Cashu token.
    static func cashuToken(_ text: String) -> String? {
        let token = WalletInput.withoutCashuScheme(text)
        return token.hasPrefix("cashuA") || token.hasPrefix("cashuB") ? token : nil
    }
}
#endif
