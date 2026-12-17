import Testing
import TwoKeyboardsCore

private let razer = KeyboardID(vendorID: 5426, productID: 605, transport: "USB", isBuiltIn: false)
private let mac = KeyboardID(vendorID: 0, productID: 0, transport: "FIFO", isBuiltIn: true)
private let b = DisplayID(uuid: "B")

private func status(
    permitted: Bool = true, isOn: Bool = true, conflict: [String] = [], secure: Bool = false,
    problem: Problem? = nil, hasBindings: Bool = true
) -> AppStatus {
    .current(
        permitted: permitted, isOn: isOn, conflict: conflict, secureInput: secure,
        problem: problem, hasBindings: hasBindings
    )
}

@Test func statusShowsTheMostImportantThingFirst() {
    let problem = Problem.noWindow(b)
    #expect(status(permitted: false, isOn: false, conflict: ["A", "B"]) == .needsPermission)
    #expect(status(isOn: false, conflict: ["A", "B"], secure: true) == .paused)
    #expect(status(conflict: ["A", "B"], secure: true, problem: problem) == .karabinerConflict(["A", "B"]))
    #expect(status(secure: true, problem: problem) == .secureInput)
    #expect(status(problem: problem, hasBindings: false) == .problem(problem))
    #expect(status(hasBindings: false) == .notSetUp)
    #expect(status() == .on)
}

@Test func missingWindowProblemClearsOnTheNextSuccessfulSwitch() {
    var log = ProblemLog()
    log.report(.noWindow(b))
    #expect(log.current == .noWindow(b))
    log.switched(razer)
    #expect(log.current == nil)
}

@Test func missingWindowProblemClearsWhenAWindowOpens() {
    var log = ProblemLog()
    log.report(.noWindow(b))
    log.windowAvailable(on: [b])
    #expect(log.current == nil)
}

@Test func pausedBindingStaysUntilResumed() {
    var log = ProblemLog()
    log.report(.switchFailed(razer))
    log.report(.bindingPaused(razer))
    log.switched(mac)
    #expect(log.current == .bindingPaused(razer))
    log.resumed(razer)
    #expect(log.current == nil)
}
