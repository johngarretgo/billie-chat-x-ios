//
// Copyright 2025 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import MatrixRustSDK
import SwiftUI

typealias LinkNewDeviceScreenViewModelType = StateStoreViewModelV2<LinkNewDeviceScreenViewState, LinkNewDeviceScreenViewAction>

class LinkNewDeviceScreenViewModel: LinkNewDeviceScreenViewModelType, LinkNewDeviceScreenViewModelProtocol {
    private enum Device { case mobileDevice, desktopComputer }
    
    private let clientProxy: ClientProxyProtocol
    private let appLockService: AppLockServiceProtocol
    
    private let actionsSubject: PassthroughSubject<LinkNewDeviceScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<LinkNewDeviceScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(clientProxy: ClientProxyProtocol, appLockService: AppLockServiceProtocol, initialState: LinkNewDeviceScreenViewState? = nil) {
        self.clientProxy = clientProxy
        self.appLockService = appLockService
        
        if let initialState {
            super.init(initialViewState: initialState)
            return
        }
        
        let isQRCodeScanningSupported = !ProcessInfo.processInfo.isRunningOnMac
        
        super.init(initialViewState: LinkNewDeviceScreenViewState(showLinkDesktopComputerButton: isQRCodeScanningSupported))
        
        Task { await checkQRCodeLoginSupport() }
    }
    
    // MARK: - Public
    
    override func process(viewAction: LinkNewDeviceScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .linkMobileDevice:
            Task { await verifyAndLink(.mobileDevice) }
        case .linkDesktopComputer:
            Task { await verifyAndLink(.desktopComputer) }
        case .errorAction(let action):
            handleErrorAction(action)
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }
    
    // MARK: - Private
    
    private func checkQRCodeLoginSupport() async {
        if await clientProxy.isLoginWithQRCodeSupported {
            state.mode = .readyToLink(.idle)
            startIfSingleOption()
        } else {
            state.mode = .error(.notSupported)
        }
    }
    
    /// Billie Chat X for Mac: only a mobile device can be linked, so there's nothing to choose (user's request).
    private func startIfSingleOption() {
        guard !state.showLinkDesktopComputerButton else { return }
        Task { await verifyAndLink(.mobileDevice) }
    }
    
    /// The user cancelled the owner check: back to the choice, or close when there is none.
    private func verificationCancelled() {
        state.mode = .readyToLink(.idle)
        if !state.showLinkDesktopComputerButton { actionsSubject.send(.dismiss) }
    }
    
    private func verifyAndLink(_ device: Device) async {
        state.mode = .readyToLink(.verifyingDeviceOwner)
        
        switch await appLockService.verifyDeviceOwner(reason: L10n.screenLinkNewDeviceAuthenticationReasonIos) {
        case .verified, .unavailable:
            break
        case .appLockPINRequired:
            guard await verifyWithAppLockPIN() else {
                verificationCancelled()
                return
            }
        case .cancelled, .unverified:
            verificationCancelled()
            return
        case .error:
            // TODO: @pixlwave Failure UX is pending product confirmation; using the generic error state for now.
            state.mode = .error(.unknown)
            return
        }
        
        switch device {
        case .mobileDevice:
            await linkMobileDevice() // Automatically sets the state.
        case .desktopComputer:
            actionsSubject.send(.linkDesktopComputer)
            state.mode = .readyToLink(.idle)
        }
    }
    
    /// Asks the coordinator to verify the device owner with the App Lock PIN, suspending until it has a result.
    private func verifyWithAppLockPIN() async -> Bool {
        await withCheckedContinuation { continuation in
            actionsSubject.send(.verifyWithAppLockPIN(continuation))
        }
    }
    
    private func linkMobileDevice() async {
        state.mode = .readyToLink(.generatingCode)
        
        let linkNewDeviceService = clientProxy.linkNewDeviceService()
        
        let linkMobileOperation = linkNewDeviceService.linkMobileDevice()
        
        do {
            var iterator = linkMobileOperation.progressPublisher.values.makeAsyncIterator()
            while let progress = try await iterator.next(isolation: #isolation) {
                if case .qrReady = progress {
                    break
                }
            }
            
            actionsSubject.send(.linkMobileDevice(linkMobileOperation))
            state.mode = .readyToLink(.idle)
        } catch {
            // This is hard to share a mapping from the QRCodeLoginError with the
            // QRCodeLoginScreen given that some of those are scan errors…
            state.mode = .error(.unknown)
        }
    }
    
    private func handleErrorAction(_ action: QRCodeErrorView.Action) {
        switch action {
        case .startOver:
            // Reset to ready state to allow trying again.
            state.mode = .readyToLink(.idle)
            startIfSingleOption()
        case .openSettings, .signInManually:
            MXLog.error("Unexpected error action: \(action)")
            actionsSubject.send(.dismiss)
        case .cancel:
            actionsSubject.send(.dismiss)
        }
    }
}
