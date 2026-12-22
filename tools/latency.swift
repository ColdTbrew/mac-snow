import AppKit
import QuartzCore

enum Latency {
    private struct ExposedWindows: WindowProvider {
        let windows: FakeWindows
        let exposeActive = true
        func fetch() -> [Win] { windows.fetch() }
        func frame(of id: CGWindowID) -> CGRect? { windows.frame(of: id) }
    }

    static func run() {
        S = 1.15
        let scenario = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("--") }
        let snow = scenario == nil || scenario == "snow" || scenario == "expose"
        UserDefaults.standard.setVolatileDomain([
            "snowOn": snow, "intensity": 3, "flakesOnTop": false, "meltOn": scenario == nil,
            "campfireOn": scenario == "campfire", "autoPlow": false, "snowmenOn": true, "dockSnowmenOn": false
        ], forName: UserDefaults.argumentDomain)
        let engine = Engine()
        let fake = FakeWindows()
        engine.virtualNow = 0
        engine.overlays = [Overlay(virtualFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080))]
        engine.windowSource = fake
        engine.dockSource = { _ in (460, 1460, 70) }
        for i in 0..<24 {
            let frame = CGRect(x: 50 + (i * 317) % 1230, y: 100 + (i * 157) % 510, width: 620, height: 380)
            fake.list.append(.init(id: CGWindowID(i + 1), frame: frame, title: "Window", kind: .notes))
        }
        engine.refreshGeometry()
        for pile in engine.piles.values {
            pile.heights = pile.heights.indices.map { 6 + 2 * sin(CGFloat($0) / 9) }
            pile.dirty = true
        }
        engine.redrawPiles()
        engine.geometryChanged = false
        engine.pileDirty = false
        CATransaction.flush()

        if let scenario {
            if scenario == "expose" { engine.windowSource = ExposedWindows(windows: fake) }
            measureScenario(scenario, engine: engine, snow: snow)
            return
        }

        func measure(_ name: String, _ work: (Int) -> Void) {
            var samples = [UInt64]()
            for i in 0..<550 {
                autoreleasepool {
                    engine.virtualNow = engine.clock() + 1.0 / 60
                    let start = DispatchTime.now().uptimeNanoseconds
                    work(i)
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    CATransaction.flush()
                    if i >= 50 { samples.append(elapsed) }
                }
            }
            print(name, samples.map(String.init).joined(separator: ","))
        }

        let frame = fake.list[0].frame
        measure("stable_refresh") { _ in engine.refreshGeometryAndDraw() }
        measure("window_move") { i in
            fake.list[0].frame = frame.offsetBy(dx: CGFloat(i % 180) * 4, dy: CGFloat(i % 90))
            engine.refreshGeometryAndDraw()
        }
        precondition(engine.surfaces[1]?.minX == fake.list[0].frame.minX)
        measure("window_hide_restore") { i in
            fake.list[0].visible = !i.isMultiple(of: 2)
            engine.refreshGeometryAndDraw()
        }
        precondition(engine.surfaces[1] != nil && engine.piles[1] != nil)
        let pile = engine.piles[1]!
        measure("single_pile_update") { i in
            pile.heights[15] = i.isMultiple(of: 2) ? 7 : 8
            pile.dirty = true
            engine.pileDirty = true
            engine.redrawPiles()
            engine.pileDirty = false
        }
        precondition(!pile.dirty)
        engine.drag = Engine.Drag(id: 1, frame0: fake.list[0].frame, p0: .zero, p: .zero, confirmed: true)
        measure("drag") { i in
            engine.moveDragged(to: frame.offsetBy(dx: CGFloat(i % 180) * 4, dy: CGFloat(i % 90)))
        }
        precondition(engine.surfaces[1]?.minX == frame.minX + 36)
        precondition(engine.orderedSurfaces.map(\.top) == engine.surfaces.values.map(\.top).sorted(by: >))
        engine.drag = nil
        engine.dockSource = { _ in (470, 1480, 75) }
        engine.refreshGeometry()
        engine.refreshGeometry()
        precondition(engine.surfaces[Engine.dockKey(0)]?.top == 75)
        if CommandLine.arguments.contains("--verify-masks") { verifyMasks(engine) }
    }

    static func measureScenario(_ scenario: String, engine: Engine, snow: Bool) {
        engine.lowPower = false
        engine.last = 0
        engine.lastPlow = 0
        if scenario == "campfire" { engine.updateCampfirePointer(at: CGPoint(x: 960, y: 1020)) }
        let hz = scenario == "campfire" ? 30 : (snow ? 4 : 2)
        func advance(_ frames: Range<Int>) {
            for frame in frames {
                autoreleasepool {
                    engine.virtualNow = Double(frame + 1) / Double(hz)
                    engine.tick()
                    CATransaction.flush()
                }
            }
        }
        let warm = 30 * hz
        advance(0..<warm)
        precondition(engine.desiredInterval() == 1.0 / Double(hz))
        precondition(engine.expose == (scenario == "expose"))
        precondition(engine.overlays[0].clip.opacity == (engine.expose ? 0 : 1))
        precondition(!engine.flakes.isEmpty == snow && !engine.pileViews.isEmpty)
        if scenario == "campfire" { precondition(engine.campfireVisual?.root.isHidden == false) }
        let reads = engine.geometryReads
        let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        advance(warm..<(warm + 120 * hz))
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        precondition(!engine.paused && engine.expose == (scenario == "expose"))
        print(Double(cpu) / 1e6, Double(usage.ru_maxrss) / 1048576, engine.geometryReads - reads)
    }

    static func verifyMasks(_ engine: Engine) {
        let host = Win(id: 1, frame: CGRect(x: 100, y: 100, width: 620, height: 380), z: 2, surface: true)
        let a = Win(id: 2, frame: CGRect(x: 200, y: 100, width: 200, height: 600), z: 0, surface: false)
        let b = Win(id: 3, frame: CGRect(x: 300, y: 100, width: 250, height: 600), z: 1, surface: false)
        engine.applyWins([a, b, host])
        engine.piles[1]!.fill()
        engine.redrawPiles()
        let view = engine.pileViews[1]!
        func visible(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let origin = view.mask.frame.origin
            return view.mask.path!.contains(CGPoint(x: x - host.frame.minX - origin.x, y: y - host.frame.maxY - origin.y))
        }
        precondition(visible(150, 480) && !visible(350, 480) && !visible(510, 480) && visible(580, 480))
        let corner = b.moved(to: CGRect(x: 300, y: 100, width: 250, height: 385))
        engine.applyWins([a, corner, host])
        engine.redrawPiles()
        precondition(visible(549, 484) && !visible(350, 480) && !visible(510, 480))
        engine.applyWins([a.moved(to: CGRect(x: 0, y: 0, width: 920, height: 900)), host])
        engine.redrawPiles()
        precondition(view.container.isHidden)
        engine.piles[1]!.heights[10] += 3
        engine.piles[1]!.dirty = true
        engine.applyWins([host])
        engine.redrawPiles(paths: false)
        precondition(!view.container.isHidden && view.container.mask == nil && !engine.piles[1]!.dirty)
        let pile = engine.piles[1]!
        pile.heights = pile.caps
        pile.dirty = false
        pile.deposit(at: 150, area: 20)
        precondition(!pile.dirty)
        pile.heights = Array(repeating: 0, count: pile.heights.count)
        pile.dirty = true
        engine.applyWins([a, host])
        engine.redrawPiles()
        precondition(view.container.isHidden)
        engine.geometryChanged = false
        pile.fill()
        engine.redrawPiles()
        precondition(!view.container.isHidden && view.container.mask != nil && !visible(350, 480))
        pile.heights[50] = 0
        pile.dirty = false
        pile.deposit(at: 150, area: 20)
        precondition(pile.dirty && pile.heights[50] > 0)
    }
}
