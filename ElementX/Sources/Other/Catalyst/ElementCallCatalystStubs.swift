//
// Copyright 2026 John Go
//
// SPDX-License-Identifier: AGPL-3.0-only
//

// Mac Catalyst test: the native Element Call package (MatrixRtcFFI with libwebrtc) has no
// Catalyst slice, so it isn't linked there. These stand-ins keep the call plumbing compiling;
// Billie's own 1:1 calls (LiveKitWebRTC) don't use any of them.
#if !canImport(ElementCall)
import Foundation

nonisolated protocol ElementCallAnalyticsProtocol: AnyObject, Sendable { }
nonisolated protocol ElementCallMediaPermissionsProtocol: AnyObject { }
nonisolated protocol ElementCallMatrixBackendProtocol: AnyObject { }

final class ElementCallController { }

final class ElementCallSystemMediaPermissions: ElementCallMediaPermissionsProtocol {
    init() { }
}

final nonisolated class NativeCallAnalytics: ElementCallAnalyticsProtocol, @unchecked Sendable {
    func setConsent(_ consent: Bool) { }
}

enum CallAudioSessionConfigurator {
    static func configure() throws { }
}
#endif
