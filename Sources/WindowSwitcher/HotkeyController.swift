import AppKit
import Carbon.HIToolbox
import SwitcherCore

/// ショートカットの監視。
/// - 押下は EventTap で受けて飲み込む。切り替え直後の最初の押下で Carbon ホットキーが発火しないことがあるため
/// - セキュア入力中は EventTap にキーが届かないので、Carbon ホットキーを予備として登録しておく(トリガーは常時、↑↓esc と ⌘W ⌘Q は切り替えモード中のみ)
/// - 両方から届いた同じ押下は InputDeduper で 1 回にまとめる
/// - 修飾キーの解放は EventTap の flagsChanged と 10ms ポーリングの早い方で検知する
@MainActor
final class HotkeyController {
    private enum HotKeyID: UInt32 {
        case trigger = 1, shiftTrigger, up, down, escape, closeWindow, quitApp
        var input: KeyInput {
            switch self {
            case .trigger: return .trigger(shift: false)
            case .shiftTrigger: return .trigger(shift: true)
            case .up: return .up
            case .down: return .down
            case .escape: return .escape
            case .closeWindow: return .closeWindow
            case .quitApp: return .quitApp
            }
        }
    }

    private static let signature: OSType = 0x5753_7774 // 'WSwt'

    private var shortcut: Shortcut
    private let onInput: (KeyInput) -> Void
    private var deduper = InputDeduper()
    private var isActive = false
    private var started = false

    private var handlerRef: EventHandlerRef?
    private var baseHotKeys: [EventHotKeyRef] = []
    private var activeHotKeys: [EventHotKeyRef] = []
    private var tap: CFMachPort?
    private var pollTimer: Timer?

    /// ショートカット記録中は true にして、すべての入力を無視・素通しする
    var isPaused = false {
        didSet {
            guard started, isPaused != oldValue else { return }
            if isPaused { unregister(&baseHotKeys) } else { registerBase() }
        }
    }

    init(shortcut: Shortcut, onInput: @escaping (KeyInput) -> Void) {
        self.shortcut = shortcut
        self.onInput = onInput
    }

    func start() {
        guard !started else { return }
        started = true
        installCarbonHandler()
        registerBase()
        installTap()
    }

    func stop() {
        setActive(false)
        unregister(&baseHotKeys)
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        started = false
    }

    func update(shortcut: Shortcut) {
        self.shortcut = shortcut
        guard started else { return }
        unregister(&baseHotKeys)
        if !isPaused { registerBase() }
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            let mods = shortcut.modifiers.carbonFlags
            register(.up, keyCode: UInt32(kVK_UpArrow), mods: mods, into: &activeHotKeys)
            register(.down, keyCode: UInt32(kVK_DownArrow), mods: mods, into: &activeHotKeys)
            register(.escape, keyCode: UInt32(kVK_Escape), mods: mods, into: &activeHotKeys)
            // W / Q 自体がトリガーのときは、トリガーを優先して登録しない
            let commandMods = shortcut.modifiers.union(.command).carbonFlags
            for (id, key) in [(HotKeyID.closeWindow, kVK_ANSI_W), (.quitApp, kVK_ANSI_Q)] where key != Int(shortcut.keyCode) {
                register(id, keyCode: UInt32(key), mods: commandMods, into: &activeHotKeys)
            }
            let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pollModifiers() }
            }
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
        } else {
            unregister(&activeHotKeys)
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    // MARK: - 入力

    private func emit(_ input: KeyInput, from source: InputSource, isRepeat: Bool) {
        if isRepeat, !input.allowsRepeat { return }
        guard !isPaused, deduper.accept(input, from: source, at: .now, isRepeat: isRepeat) else { return }
        onInput(input)
    }

    private func pollModifiers() {
        guard isActive else { return }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        if isModifierReleased(current: ModifierSet(cgFlags: flags), shortcut: shortcut) {
            onInput(.modifiersReleased)
        }
    }

    // MARK: - Carbon

    private func installCarbonHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, refcon in
            guard let event, let refcon else { return OSStatus(eventNotHandledErr) }
            var hk = EventHotKeyID()
            let r = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard r == noErr, hk.signature == HotkeyController.signature, let id = HotKeyID(rawValue: hk.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let me = Unmanaged<HotkeyController>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { me.emit(id.input, from: .carbon, isRepeat: false) }
            return noErr
        }, 1, &spec, refcon, &handlerRef)
    }

    private func registerBase() {
        let mods = shortcut.modifiers
        register(.trigger, keyCode: UInt32(shortcut.keyCode), mods: mods.carbonFlags, into: &baseHotKeys)
        if !mods.contains(.shift) {
            register(.shiftTrigger, keyCode: UInt32(shortcut.keyCode), mods: mods.union(.shift).carbonFlags, into: &baseHotKeys)
        }
    }

    private func register(_ id: HotKeyID, keyCode: UInt32, mods: UInt32, into list: inout [EventHotKeyRef]) {
        var ref: EventHotKeyRef?
        let hk = EventHotKeyID(signature: Self.signature, id: id.rawValue)
        if RegisterEventHotKey(keyCode, mods, hk, GetEventDispatcherTarget(), 0, &ref) == noErr, let ref {
            list.append(ref)
        }
    }

    private func unregister(_ list: inout [EventHotKeyRef]) {
        for ref in list { UnregisterEventHotKey(ref) }
        list.removeAll()
    }

    // MARK: - EventTap

    private func installTap() {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: CGEventMask(mask), callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<HotkeyController>.fromOpaque(refcon).takeUnretainedValue()
            return MainActor.assumeIsolated { me.handleTap(type: type, event: event) }
        }, userInfo: refcon) else {
            NSLog("WindowSwitcher: EventTap を作成できませんでした(Carbon とポーリングのみで動作)")
            return
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        case .flagsChanged:
            if isActive, !isPaused, isModifierReleased(current: ModifierSet(cgFlags: event.flags), shortcut: shortcut) {
                onInput(.modifiersReleased)
            }
            return pass
        case .keyDown:
            guard !isPaused else { return pass }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let d = tapKeyDownDecision(keyCode: keyCode, modifiers: ModifierSet(cgFlags: event.flags), shortcut: shortcut, isActive: isActive)
            if let input = d.input {
                emit(input, from: .tap, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
            }
            return d.swallow ? nil : pass
        case .keyUp:
            return isActive && !isPaused ? nil : pass
        default:
            return pass
        }
    }
}
