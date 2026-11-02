import AppKit
@testable import BetterWisprCore
import Carbon.HIToolbox
import Testing
@testable import BetterWispr

// Fork: the Shift + Right Command chord that opens Settings, and the first-run defaults.

// Device-dependent bits (IOKit NX_DEVICE*KEYMASK) that tell left and right modifier keys apart.
private let leftShift: UInt = 0x02, leftCommand: UInt = 0x08, rightCommand: UInt = 0x10, leftOption: UInt = 0x20

private func flags(_ modifiers: NSEvent.ModifierFlags, _ device: UInt = 0, key: Int = kVK_Shift) -> NSEvent {
    NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: modifiers.rawValue | device),
                     timestamp: 0, windowNumber: 0, context: nil,
                     characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key))!
}

private func keyDown(_ modifiers: NSEvent.ModifierFlags) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                     characters: "t", charactersIgnoringModifiers: "t", isARepeat: false, keyCode: UInt16(kVK_ANSI_T))!
}

@Test @MainActor func onlyShiftWithRightCommandAloneOpensSettings() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let chord = SettingsChord(model: AppModel(store: LocalStore(directory: folder), startsServices: false))
    var opened = 0
    let observer = NotificationCenter.default.addObserver(forName: SettingsChord.openSettings, object: nil, queue: nil) { _ in opened += 1 }
    defer { NotificationCenter.default.removeObserver(observer) }
    func play(_ events: [NSEvent]) { events.forEach(chord.handle) }

    // Shift, then Right Command; released in either order.
    play([flags(.shift, leftShift), flags([.shift, .command], leftShift | rightCommand, key: kVK_RightCommand),
          flags(.shift, leftShift, key: kVK_RightCommand), flags([])])
    #expect(opened == 1)
    play([flags(.command, rightCommand, key: kVK_RightCommand), flags([.shift, .command], leftShift | rightCommand),
          flags(.command, rightCommand), flags([], key: kVK_RightCommand)])
    #expect(opened == 2)

    // Left Command with Shift (⇧⌘4 and the like, whose key the system keeps to itself) is not the chord.
    play([flags(.shift, leftShift), flags([.shift, .command], leftShift | leftCommand, key: kVK_Command),
          flags(.shift, leftShift, key: kVK_Command), flags([])])
    #expect(opened == 2)

    // ⌥⇧⌘ released Option first leaves ⇧⌘ held on the way out; that must not arm the chord.
    play([flags(.option, leftOption, key: kVK_Option), flags([.option, .shift], leftOption | leftShift),
          flags([.option, .shift, .command], leftOption | leftShift | rightCommand, key: kVK_RightCommand),
          flags([.shift, .command], leftShift | rightCommand, key: kVK_Option),
          flags(.shift, leftShift, key: kVK_RightCommand), flags([])])
    #expect(opened == 2)

    // ⇧⌘T is a command, not the chord.
    play([flags(.shift, leftShift), flags([.shift, .command], leftShift | rightCommand, key: kVK_RightCommand),
          keyDown([.shift, .command]), flags([])])
    #expect(opened == 2)

    // Both Commands with Shift is another combination.
    play([flags([.shift, .command], leftShift | rightCommand, key: kVK_RightCommand),
          flags([.shift, .command], leftShift | rightCommand | leftCommand, key: kVK_Command),
          flags([.shift, .command], leftShift | rightCommand, key: kVK_Command), flags([])])
    #expect(opened == 2)

    // Right Command alone is dictation, not the chord.
    play([flags(.command, rightCommand, key: kVK_RightCommand), flags([], key: kVK_RightCommand)])
    #expect(opened == 2)

    // A clean chord after all that still works.
    play([flags(.shift, leftShift), flags([.shift, .command], leftShift | rightCommand, key: kVK_RightCommand), flags([])])
    #expect(opened == 3)
}

@Test @MainActor func forkDefaultsApplyOnceAndOnlyBeforeOnboarding() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removeObject(forKey: ForkDefaults.appliedKey)
    }
    let saved = UserDefaults.standard.object(forKey: ForkDefaults.appliedKey)
    defer { UserDefaults.standard.set(saved, forKey: ForkDefaults.appliedKey) }

    UserDefaults.standard.removeObject(forKey: ForkDefaults.appliedKey)
    let fresh = AppModel(store: LocalStore(directory: folder), startsServices: false)
    ForkDefaults.applyOnFirstRun(fresh)
    #expect(fresh.settings.shortcut == ForkDefaults.rightCommand)
    #expect(!fresh.settings.showCapsule)
    #expect(AppModel(store: LocalStore(directory: folder), startsServices: false).settings.shortcut == ForkDefaults.rightCommand)

    UserDefaults.standard.removeObject(forKey: ForkDefaults.appliedKey)
    let existing = AppModel(store: LocalStore(directory: folder), startsServices: false)
    existing.settings.completedOnboardingVersion = AppModel.onboardingVersion
    existing.settings.shortcut = .optionSpace
    existing.settings.showCapsule = true
    ForkDefaults.applyOnFirstRun(existing)
    #expect(existing.settings.shortcut == .optionSpace)
    #expect(existing.settings.showCapsule)
}
