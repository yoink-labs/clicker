import Foundation
import Testing
@testable import Clicker

@MainActor
@Suite(.serialized)
struct IntentsTests {
    @Test func everyButtonMapsToANamedTVCommandToken() {
        for button in RemoteButton.allCases {
            #expect(button.command.token == button.rawValue)
            #expect(TVCommand(token: button.rawValue) == button.command)
            #expect(TVCommand.namedKeys.contains(button.command))
            #expect(RemoteButton(command: button.command) == button)
        }
    }

    @Test func coversTheCommonKeys() {
        let commands = Set(RemoteButton.allCases.map(\.command))
        let expected: Set<TVCommand> = [
            .playPause, .mute, .volumeUp, .volumeDown, .home, .back, .select,
            .up, .down, .left, .right, .power, .channelUp, .channelDown
        ]
        #expect(commands == expected)
        #expect(RemoteButton.allCases.count == expected.count)
    }

    @Test func keysWithoutAButtonDoNotMap() {
        #expect(RemoteButton(command: .digit(4)) == nil)
        #expect(RemoteButton(command: .text("hello")) == nil)
        #expect(RemoteButton(command: .launchApp("netflix")) == nil)
    }

    @Test func everyButtonHasADisplayRepresentation() {
        for button in RemoteButton.allCases {
            #expect(RemoteButton.caseDisplayRepresentations[button] != nil)
            #expect(!button.title.isEmpty)
            #expect(!button.symbolName.isEmpty)
        }
    }

    @Test func missingBridgeThrowsAFriendlyError() async {
        let saved = RemoteIntentBridge.handler
        RemoteIntentBridge.handler = nil
        defer { RemoteIntentBridge.handler = saved }

        await #expect(throws: RemoteIntentError.appUnavailable) {
            _ = try await RemoteIntentRunner.press(.mute)
        }
        #expect(RemoteIntentError.appUnavailable.errorDescription?.contains("Open Clicker") == true)
    }

    @Test func bridgeReportsTheTVThatReceivedTheKey() async throws {
        let saved = RemoteIntentBridge.handler
        defer { RemoteIntentBridge.handler = saved }

        var received: [TVCommand] = []
        RemoteIntentBridge.handler = { command in
            received.append(command)
            return "Living Room TV"
        }

        let message = try await RemoteIntentRunner.press(.mute)
        #expect(message == "Sent Mute to Living Room TV.")
        #expect(received == [.mute])
    }

    @Test func noTVErrorTellsThePersonWhatToDo() {
        #expect(RemoteIntentError.noTV.message == "No TV connected — open Clicker to pick one.")
        #expect(RemoteIntentError.notConnected(tvName: "Den").message.contains("Den"))
    }

    @Test func performSendsThroughAConnectedRemote() async throws {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())

        try await model.perform(.mute)

        #expect(controller.sent == [.mute])
        #expect(model.lastSent == .mute)
    }

    @Test func performThrowsWhenTheTVCannotConnect() async {
        let controller = FakeTVController(device: .demo)
        controller.connectError = TVControllerError.timedOut
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())

        await #expect(throws: RemoteIntentError.notConnected(tvName: TVDevice.demo.name)) {
            try await model.perform(.mute)
        }
        #expect(controller.sent.isEmpty)
    }

    @Test func performThrowsWhenTheKeyDoesNotLand() async {
        let controller = FakeTVController(device: .demo)
        controller.sendError = TVControllerError.unsupported("No mute here.")
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())

        await #expect(throws: RemoteIntentError.sendFailed(tvName: TVDevice.demo.name)) {
            try await model.perform(.mute)
        }
    }

    @Test func liveActivityStateRoundTrips() throws {
        let state = RemoteActivityAttributes.ContentState(
            isConnected: true,
            lastCommandLabel: "Mute",
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(RemoteActivityAttributes.ContentState.self, from: data)
        #expect(decoded == state)
    }
}
