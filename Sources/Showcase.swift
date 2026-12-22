import AppKit
import QuartzCore

final class FakeWindows: WindowProvider {
    struct W {
        let id: CGWindowID
        var frame: CGRect
        let title: String
        let kind: Kind
        var visible = true
        var surface = true
        var level = 0
        var pid: pid_t = 0
    }
    enum Kind { case finder, music, notes }
    var list: [W] = []

    func fetch() -> [Win] {
        list.filter { $0.visible }.enumerated().map { Win(id: $1.id, frame: $1.frame, z: $0, surface: $1.surface, pid: $1.pid, level: $1.level) }
    }
    func frame(of id: CGWindowID) -> CGRect? { list.first { $0.id == id && $0.visible }?.frame }
    func exists(_ id: CGWindowID) -> Bool { list.contains { $0.id == id } }
    func index(_ id: CGWindowID) -> Int { list.firstIndex { $0.id == id }! }
}

enum Showcase {
    static let size = CGSize(width: 1440, height: 900)
    static let menuH: CGFloat = 24
    static var dockRect = CGRect(x: 455, y: 6, width: 530, height: 64)

    static func run(outDir: String) {
        UserDefaults.standard.setVolatileDomain(["snowOn": true, "intensity": 1, "snowmenOn": true, "autoPlow": false, "flakesOnTop": false, "hideInFullscreen": true, "windOn": true, "windStrength": 1, "meltOn": true, "meltSpeed": 1, "campfireOn": false, "batteryMode": 2, "shakeOn": true, "shakeStrength": ShakeStrength.normal.rawValue],
                                                forName: UserDefaults.argumentDomain)
        S = 1.15
        dockRect = CGRect(x: 455, y: 6, width: 530, height: 64)
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outDir + "/frames", withIntermediateDirectories: true)

        let fake = FakeWindows()
        fake.list = [
            .init(id: 3, frame: CGRect(x: 360, y: 150, width: 440, height: 270), title: "메모", kind: .notes),
            .init(id: 2, frame: CGRect(x: 690, y: 330, width: 560, height: 380), title: "Music", kind: .music),
            .init(id: 1, frame: CGRect(x: 110, y: 300, width: 640, height: 360), title: "Finder", kind: .finder),
        ]
        let engine = Engine()
        let ov = Overlay(virtualFrame: CGRect(origin: .zero, size: size))
        engine.overlays = [ov]
        engine.windowSource = fake
        engine.dockSource = { _ in
            let inset = max(18, min(28, dockRect.height * 0.28))
            return (dockRect.minX + inset, dockRect.maxX - inset, dockRect.maxY)
        }
        engine.lowPower = false
        engine.forceFast = true
        var t: CFTimeInterval = 0
        engine.virtualNow = t; engine.last = t; engine.lastPlow = t
        engine.refreshGeometry()

        let dt = 1.0 / 30
        var frameNo = 0
        func step(_ n: Int = 1, record: Bool = false, each: ((Int) -> Void)? = nil) {
            for i in 0..<n {
                each?(i)
                t += dt
                engine.virtualNow = t
                engine.tick()
                if record && i % 2 == 0 {
                    autoreleasepool {
                        render(engine, fake, t, scale: 0.6, path: String(format: "%@/frames/f%04d.png", outDir, frameNo))
                    }
                    frameNo += 1
                }
            }
        }
        func still(_ name: String, scale: CGFloat = 1, crop: CGRect? = nil) {
            autoreleasepool {
                render(engine, fake, t, scale: scale, crop: crop, path: "\(outDir)/\(name).png")
            }
        }

        do {
            let probe = Engine()
            probe.virtualNow = 0
            probe.overlays = [ov]
            probe.windowSource = fake
            probe.dockSource = { _ in nil }
            probe.refreshGeometry()
            let layer = CALayer()
            layer.position = CGPoint(x: 900, y: 770)
            ov.flakeRoot.addSublayer(layer)
            probe.flakes.append(Flake(overlay: ov, layer: layer, startAt: 0, fromY: 770, toY: 710,
                                      arriveAt: 1.12, key: 2, localX: 210, area: 1))
            probe.virtualNow = 0.5
            probe.updateFlakes(dt: 0, now: 0.5)
            fake.list[1].visible = false
            probe.refreshGeometryAndDraw()
            precondition(probe.flakes.first?.key == nil && abs(layer.position.y - 740) < 0.01)
            fake.list[1].visible = true
            probe.refreshGeometryAndDraw()
            probe.updateFlakes(dt: 0, now: 1.5)
            precondition(abs(layer.position.y - 680) < 0.01, "snow must continue past the old window edge at the same speed")
            probe.dropAllFlakes()
            print("window transition: continuous snowfall")
        }

        do {
            let treeScene = Engine()
            treeScene.virtualNow = 0
            treeScene.overlays = [Overlay(virtualFrame: ov.frame)]
            treeScene.windowSource = fake
            treeScene.dockSource = engine.dockSource
            treeScene.refreshGeometry()
            let man = Prop(kind: .snowman, scale: S, withBalls: true,
                           style: SnowmanStyle(hat: .santa, scarf: .red), treeSide: 1)
            man.grounded = true
            treeScene.piles[2]?.fill()
            treeScene.addProp(man, on: 2, atX: 920, fromY: 710)
            treeScene.updateProps(dt: 0)
            treeScene.redrawPiles()
            let tree = man.tree!
            precondition(tree.contents != nil && !tree.isHidden && tree.frame.minX > man.layer.frame.maxX)
            render(treeScene, fake, 0, scale: 4, crop: CGRect(x: 841, y: 684, width: 190, height: 136),
                   path: outDir + "/still-christmas-tree.png")
            man.localX = 536
            treeScene.updateProps(dt: 0)
            precondition(man.treeSide == -1 && !tree.isHidden && tree.frame.maxX < man.layer.frame.minX)
            let neighbor = Prop(kind: .snowman, scale: S, treeSide: 0)
            neighbor.grounded = true
            treeScene.addProp(neighbor, on: 2, atX: tree.position.x, fromY: 710)
            treeScene.updateProps(dt: 0)
            precondition(tree.isHidden && neighbor.tree == nil)
            treeScene.removeAllProps()
            precondition(tree.superlayer == nil)
            treeScene.addProp(man, on: Engine.dockKey(0), atX: 730, fromY: dockRect.maxY)
            treeScene.updateProps(dt: 0)
            precondition(!tree.isHidden && tree.superlayer === treeScene.overlays[0].actors)
            treeScene.removeDockSnowmen()
            precondition(tree.superlayer == nil)
            print("Christmas tree: window, edge, neighbor, Dock and cleanup passed")
        }

        verifyMeltwater()

        engine.demoBoost = 10
        step(30 * 30)
        engine.demoBoost = 3
        step(30 * 3, record: true)
        let notes = fake.index(3)
        let from = fake.list[notes].frame.origin
        step(30 * 2, record: true) { i in
            let k = CGFloat(i + 1) / 60, e = k * k * (3 - 2 * k)
            fake.list[notes].frame.origin = CGPoint(x: from.x + 330 * e, y: from.y + 60 * e)
        }
        step(30 * 1, record: true)
        still("still-1-snow")
        still("pile-end-zoom", scale: 3, crop: CGRect(x: 80, y: 610, width: 260, height: 80))
        still("pile-occlusion-zoom", scale: 3, crop: CGRect(x: 600, y: 610, width: 200, height: 120))
        if let dock = engine.surfaces[Engine.dockKey(0)], let pile = engine.piles[dock.key],
           let gp = engine.pilePath(dock, pile) {
            let box = gp.boundingBoxOfPath
            precondition(dock.minX >= dockRect.minX + 18 && dock.maxX <= dockRect.maxX - 18)
            precondition(box.minX >= dock.minX - 0.5 && box.maxX <= dock.maxX + 0.5 && box.minY >= dock.top - 2.0)
        }
        if let win = engine.surfaces[1], let pile = engine.piles[1],
           let gp = engine.pilePath(win, pile) {
            precondition(gp.boundingBoxOfPath.minY < win.top - 6)
        }
        engine.demoBoost = 1
        let finder = fake.list[fake.index(1)].frame
        let y = finder.maxY + 4
        let x0 = finder.minX + 140
        engine.rollBegin(at: CGPoint(x: x0, y: y))
        step(30 * 4, record: true) { i in
            let tt = CGFloat(i) / 30
            engine.rollMove(to: CGPoint(x: x0 + 150 * sin(tt * 2.6) + 30 * tt, y: y))
            if i == 70 { still("still-2-rolling") }
        }
        _ = engine.rollEnd()
        step(30 * 1, record: true)
        let nf = fake.list[notes].frame
        let notesSnowman = Prop(kind: .snowman, scale: S, withBalls: true)
        engine.addProp(notesSnowman, on: 3, atX: nf.minX + nf.width * 0.4, fromY: nf.maxY + 30 * S)
        step(20, record: true)
        engine.props.filter { $0.host == 1 }.forEach(engine.jump)
        step(8, record: true)
        still("still-3-snowmen")
        step(30 * 1, record: true)
        engine.piles[3]?.fill()
        engine.piles[3]?.icicles = [Icicle(x: 100, cap: 12 * S, girth: 1, lean: 0, length: 8 * S)]
        precondition(engine.hostAlive(3), "the Notes window should exist before closing")
        fake.list.remove(at: notes)
        engine.refreshGeometry()
        precondition(engine.piles[3] == nil && engine.spills.contains { $0.source == 3 && $0.area > 0 }, "closing a window should spill its snow")
        precondition(engine.waterDrops.contains { $0.source == 3 && $0.kind == .iceShard }, "closing a window should snap its icicles")
        precondition(notesSnowman.host == nil && !notesSnowman.grounded, "closing a window should release its snowman")
        var poofShot = false
        step(30 * 2, record: true) { _ in
            if !poofShot, !engine.props.contains(where: { $0 === notesSnowman }),
               engine.spills.contains(where: { $0.source == Engine.dockKey(0) && $0.area == 0 }) {
                poofShot = true; step(3, record: true); still("still-7-poof")
            }
        }
        precondition(poofShot, "the fallen snowman should poof on the Dock")
        print("window close: snow spilled, icicle snapped, snowman poofed on the Dock")
        let fi = fake.index(1)
        let originalWidth = fake.list[fi].frame.width
        engine.piles[1]?.fill()
        if let dock = engine.surfaces[Engine.dockKey(0)], let pile = engine.piles[dock.key] {
            _ = pile.take(from: 500 - dock.minX, to: 690 - dock.minX, fraction: 0.65)
        }
        engine.mouseIsDown = true
        step(30, record: true) { i in
            fake.list[fi].frame.size.width = originalWidth - 250 * CGFloat(i + 1) / 30
            engine.refreshGeometry()
            if i == 18 { still("still-5-spill") }
        }
        engine.mouseIsDown = false
        step(30, record: true)
        let oldDock = dockRect
        step(18, record: true) { i in
            let inset = 60 * CGFloat(i + 1) / 18
            dockRect = oldDock.insetBy(dx: inset, dy: 0)
            engine.refreshGeometry()
        }
        step(12, record: true)
        engine.piles[Engine.dockKey(0)]?.fill()
        engine.startPlow()
        var shot = false, spillShot = false, edgeSpillPeak = 0
        step(30 * 8, record: true) { _ in
            if let dock = engine.surfaces[Engine.dockKey(0)] {
                let nearEdge = engine.spills.filter { $0.fromDock && $0.pos.x >= dock.maxX - 10 }.count
                edgeSpillPeak = max(edgeSpillPeak, nearEdge)
                if let p = engine.plows.first {
                    precondition(p.front <= dock.maxX + 8 * S, "plow front overhung Dock: \(p.front) vs \(dock.maxX)")
                    if let box = p.mound.path?.boundingBoxOfPath, !box.isEmpty {
                        precondition(box.maxX <= dock.maxX + 14 * S, "plow mound overhung Dock: \(box.maxX) vs \(dock.maxX)")
                    }
                    if !shot, p.x > dockRect.midX + 40 { still("still-4-plow"); shot = true }
                    if !spillShot, (p.phase == .dumping || dock.maxX - p.front < 15) && nearEdge > 0 {
                        still("still-4-plow-spill", scale: 2, crop: CGRect(x: dockRect.maxX - 180, y: 0, width: 280, height: 160))
                        spillShot = true
                    }
                }
            }
        }
        precondition(spillShot, "expected still-4-plow-spill capture")
        precondition(edgeSpillPeak >= 8, "expected snow to pour off Dock edge (peak=\(edgeSpillPeak))")
        precondition(engine.plows.isEmpty, "expected snowplow to exit cleanly on the Dock")
        let dockMeanAfterPlow = engine.piles[Engine.dockKey(0)]?.mean ?? 99
        precondition(dockMeanAfterPlow < 0.5, "expected Dock snow cleared (mean=\(dockMeanAfterPlow))")
        print("plow edge spill: peak=\(edgeSpillPeak), dockMean=\(dockMeanAfterPlow)")
        if let s = engine.surfaces[2] {
            let base = Prop(kind: .ball, scale: 7 * S)
            let small = Prop(kind: .ball, scale: 5 * S)
            let x = s.minX + s.width * 0.35
            engine.addProp(base, on: s.key, atX: x, fromY: s.top + 30)
            engine.addProp(small, on: s.key, atX: x + 120, fromY: s.top + 30)
            step(20, record: true)
            let start = CGPoint(x: small.pos.x, y: small.pos.y + small.scale)
            let end = CGPoint(x: base.pos.x, y: base.pos.y + base.scale)
            engine.mouseDown(at: start)
            step(30, record: true) { i in
                let k = CGFloat(i + 1) / 30
                engine.mouseDragged(to: CGPoint(x: start.x + (end.x - start.x) * k,
                                                y: start.y + (end.y - start.y) * k + 65 * sin(.pi * k)))
                if i == 14 { still("still-6-stack") }
            }
            engine.mouseUp(at: end)
            step(15, record: true)
            precondition(!engine.props.contains(where: { $0 === base || $0 === small }) &&
                             engine.props.contains(where: { $0.kind == .snowman && $0.host == s.key }))
            still("still-6-stacked")
        }
        if let surf = engine.surfaces[2] {
            engine.piles[2]?.fill(); engine.pileDirty = true
            step(30, record: true) { i in
                if i % 3 == 0 {
                    let x = 40 + CGFloat(i) * 45
                    engine.windGust(at: CGPoint(x: x, y: 490), velocity: CGPoint(x: 2600, y: 0))
                }
            }
            step(9, record: true) { i in
                if i % 3 == 0 {
                    engine.windGust(at: CGPoint(x: surf.minX + 100 + CGFloat(i) * 15, y: surf.top + 8),
                                    velocity: CGPoint(x: 3000, y: 0))
                }
            }
            still("still-8-wind")
            still("wind-dust-zoom", scale: 3, crop: CGRect(x: surf.minX + 40, y: surf.top - 20, width: 320, height: 90))
            print("wind gusts=\(engine.windGusts) pushed=\(engine.windPushed) dust=\(engine.windDust)")
            var settings = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            settings["meltSpeed"] = 0
            UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
            engine.piles[2]?.fill()
            engine.piles[2]?.created = .distantPast
            let before = engine.piles[2]?.mean ?? 0
            var sawDrip = false
            step(30, record: true) { _ in
                engine.meltStep(seconds: 20)
                if engine.meltDrops.contains(where: { !$0.isSplash }) { sawDrip = true }
            }
            precondition(sawDrip, "melting should produce dripping water drops")
            still("still-9-icicles")
            still("icicles-zoom", scale: 3, crop: CGRect(x: surf.minX + 10, y: surf.top - 30, width: 380, height: 70))
            let ic = engine.piles[2]?.icicles.map(\.length).filter { $0 > 0 } ?? []
            print("melt mean \(before) -> \(engine.piles[2]?.mean ?? 0), icicles n=\(ic.count) max=\(ic.max() ?? 0)")
            if let pile = engine.piles[2] {
                let targets = pile.icicles.indices.filter {
                    pile.icicles[$0].length >= 4 * S &&
                    pile.icicles[$0].x < surf.width - 12 * S &&
                    engine.isVisible(surf.key, surf.minX + pile.icicles[$0].x)
                }
                precondition(targets.count >= 2, "expected at least 2 visible icicles to test click and swipe")
                let idx1 = targets[0], site1 = pile.icicles[idx1]
                let half1 = min(2.2 * S, site1.length * 0.18) * site1.girth
                let clickPt = CGPoint(x: surf.minX + site1.x + half1 * site1.lean * 0.5, y: surf.top - site1.length * 0.5)
                let shardsBeforeClick = engine.waterDrops.filter { $0.kind == .iceShard }.count
                let propsBeforeClick = engine.props.count
                engine.mouseDown(at: clickPt)
                engine.mouseUp(at: clickPt)
                precondition(pile.icicles[idx1].length == 0, "clicking an icicle should snap it (length == 0)")
                precondition(engine.waterDrops.filter { $0.kind == .iceShard }.count == shardsBeforeClick + 1, "clicking an icicle should spawn an .iceShard")
                precondition(engine.props.count == propsBeforeClick, "clicking an icicle should not spawn a snowman")
                let idx2 = targets[1], site2 = pile.icicles[idx2]
                let gx2 = surf.minX + site2.x, y2 = surf.top - site2.length * 0.5
                let shardsBeforeSwipe = engine.waterDrops.filter { $0.kind == .iceShard }.count
                engine.mouseWind(at: CGPoint(x: gx2 - 25 * S, y: y2))
                step(1)
                engine.mouseWind(at: CGPoint(x: gx2 + 25 * S, y: y2))
                precondition(pile.icicles[idx2].length == 0, "swiping across an icicle should snap it (length == 0)")
                precondition(engine.waterDrops.filter { $0.kind == .iceShard }.count >= shardsBeforeSwipe + 1, "swiping an icicle should spawn an .iceShard")
                step(15, record: true)
                print("icicle interact: click snapped idx=\(idx1), swipe snapped idx=\(idx2), waterDrops=\(engine.waterDrops.count)")
            }
        }
        let mi = fake.index(2)
        if let surf = engine.surfaces[2] {
            engine.piles[2]?.fill(); engine.pileDirty = true
            engine.spawnSnowman(onSurface: surf.key, atX: surf.minX + surf.width * 0.6, fromY: surf.top + 30 * S)
            step(30, record: true)
            let before = engine.piles[2]?.mean ?? 0
            let origin = fake.list[mi].frame.origin
            let grab = CGPoint(x: surf.minX + 200, y: surf.top - 12)
            engine.mouseDown(at: grab)
            var shook = false
            step(30 * 2, record: true) { i in
                let tt = CGFloat(i + 1) / 30
                let dx = 70 * sin(2 * .pi * 2.6 * tt) * min(1, tt * 3)
                fake.list[mi].frame.origin = CGPoint(x: origin.x + dx, y: origin.y)
                engine.mouseDragged(to: CGPoint(x: grab.x + dx, y: grab.y))
                if !shook, (engine.piles[2]?.mean ?? 0) < before * 0.6 { shook = true; still("still-10-shake") }
            }
            fake.list[mi].frame.origin = origin
            engine.mouseUp(at: grab)
            step(30 * 2, record: true)
            print("shake mean \(before) -> \(engine.piles[2]?.mean ?? 0), props on Music: \(engine.props.filter { $0.host == 2 }.count)")
        }
        if let surf = engine.surfaces[2] {
            engine.spawnSnowman(onSurface: surf.key, atX: surf.minX + surf.width * 0.8, fromY: surf.top + 30 * S)
            if let snowman = engine.props.last {
                step(30)
                let click = CGPoint(x: snowman.pos.x, y: snowman.pos.y + snowman.height * 0.35)
                let before = engine.spills.count
                engine.mouseDown(at: click)
                engine.mouseUp(at: click)
                precondition(!engine.props.contains { $0 === snowman } && engine.spills.count == before + 26)
                print("snowman click: removed, 26 puff particles")
            }
            let styles: [SnowmanStyle] = [
                SnowmanStyle(hat: .santa, scarf: .red),
                SnowmanStyle(hat: .beanie, scarf: .pine),
                SnowmanStyle(hat: .bucket, scarf: .cobalt),
                SnowmanStyle(hat: .tophat, scarf: .gold),
            ]
            for (idx, style) in styles.enumerated() {
                let m = Prop(kind: .snowman, scale: S, withBalls: idx == 0, style: style)
                m.grounded = true
                engine.addProp(m, on: surf.key, atX: surf.minX + 60 + CGFloat(idx) * 70, fromY: surf.top)
            }
            step(10)
            still("snowmen-styles-zoom", scale: 2, crop: CGRect(x: surf.minX + 20, y: surf.top - 10, width: 320, height: 90))
            print("snowman styles: \(styles.count) hat variants rendered")

            step(25)
            let target = Prop(kind: .snowman, scale: S, withBalls: false, treeSide: 1)
            target.grounded = true
            engine.addProp(target, on: surf.key, atX: surf.minX + 500, fromY: surf.top)
            let ammo = Prop(kind: .ball, scale: 6 * S)
            ammo.grounded = true
            engine.addProp(ammo, on: surf.key, atX: surf.minX + 340, fromY: surf.top)
            step(5)
            let throwStart = CGPoint(x: ammo.pos.x, y: ammo.pos.y + ammo.scale)
            let throwRelease = CGPoint(x: throwStart.x + 90, y: throwStart.y + 35)
            engine.mouseDown(at: throwStart)
            step(5) { i in
                let k = CGFloat(i + 1) / 5
                engine.mouseDragged(to: CGPoint(x: throwStart.x + (throwRelease.x - throwStart.x) * k,
                                                y: throwStart.y + (throwRelease.y - throwStart.y) * k))
            }
            engine.mouseUp(at: throwRelease)
            engine.forceFast = false
            precondition(ammo.thrown && !ammo.grounded && engine.desiredInterval() == 1.0 / 30)
            engine.forceFast = true
            var hitVerified = false
            for i in 0..<25 {
                let spillsBefore = engine.spills.count
                step(1)
                if i == 1 { still("still-11-throw") }
                if !hitVerified && !engine.props.contains(where: { $0 === target }) {
                    precondition(!engine.props.contains(where: { $0 === ammo }))
                    precondition(engine.spills.count >= spillsBefore + 38)
                    hitVerified = true
                    still("still-11-throw-hit")
                }
            }
            precondition(hitVerified)
            print("snowball throw: hit snowman, removed with puff particles")

            engine.piles[2]?.fill()
            engine.pileDirty = true
            step(2)
            let cfLocalX: CGFloat = 390
            let beforeLocal = engine.piles[2]?.height(at: cfLocalX) ?? 0
            let beforeMean = engine.piles[2]?.mean ?? 0
            var cfSettings = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            cfSettings["campfireOn"] = true
            UserDefaults.standard.setVolatileDomain(cfSettings, forName: UserDefaults.argumentDomain)
            verifyCampfirePolling()
            engine.applySettings()
            let pointer = CAShapeLayer()
            let arrow = CGMutablePath()
            arrow.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: -17), CGPoint(x: 4, y: -13), CGPoint(x: 7, y: -19.5),
                                     CGPoint(x: 9.6, y: -18.4), CGPoint(x: 6.7, y: -12.2), CGPoint(x: 12, y: -12.2)])
            arrow.closeSubpath()
            pointer.path = arrow
            pointer.fillColor = NSColor.black.cgColor
            pointer.strokeColor = NSColor.white.cgColor
            pointer.lineWidth = 1.3
            pointer.lineJoin = .round
            pointer.zPosition = 5000
            ov.actors.addSublayer(pointer)
            func movePointer() {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                pointer.position = engine.campfirePoint.map { ov.local($0) } ?? .zero
                pointer.isHidden = engine.campfirePoint == nil
                CATransaction.commit()
            }
            var maxDrops = 0
            step(36) { i in
                let k = CGFloat(i) / 35
                engine.campfirePoint = CGPoint(x: surf.minX + 360 + 65 * k, y: surf.top + 10)
                movePointer()
                maxDrops = max(maxDrops, engine.meltDrops.count)
                if i == 24 {
                    still("still-campfire-zoom", scale: 3, crop: CGRect(x: surf.minX + 290, y: surf.top - 115, width: 240, height: 175))
                }
            }
            maxDrops = max(maxDrops, engine.meltDrops.count)
            let afterLocal = engine.piles[2]?.height(at: cfLocalX) ?? 0
            let afterMean = engine.piles[2]?.mean ?? 0
            precondition(beforeLocal > 5 && afterLocal < beforeLocal * 0.45,
                         "campfire should melt local snow pile significantly: \(beforeLocal) -> \(afterLocal)")
            precondition(afterMean < beforeMean * 0.9,
                         "campfire should lower mean snow height: \(beforeMean) -> \(afterMean)")
            precondition(maxDrops >= 5, "campfire should spawn flowing water droplets (got \(maxDrops))")
            print("campfire: local \(String(format: "%.1f", beforeLocal)) -> \(String(format: "%.1f", afterLocal)), mean \(String(format: "%.2f", beforeMean)) -> \(String(format: "%.2f", afterMean)), maxDrops=\(maxDrops)")
            let center = CGPoint(x: surf.minX + surf.width / 2, y: surf.top + 90 * S)
            step(12) { i in
                engine.campfirePoint = CGPoint(x: center.x + (i.isMultiple(of: 2) ? -32 : 32) * S, y: center.y)
            }
            let dimmed = engine.campfireFlame
            precondition(dimmed < 0.2, "a fast shake should dim the campfire")
            step(30) { _ in engine.campfirePoint = center; movePointer() }
            precondition(engine.campfireFlame > 0.95, "the campfire should relight once the cursor stops")
            still("still-campfire-cursor", scale: 4, crop: CGRect(x: center.x - 55, y: center.y - 40, width: 110, height: 95))
            if let vis = engine.campfireVisual {
                let fireBottom = vis.root.frame.minY + vis.coals.frame.minY + (vis.coals.path?.boundingBoxOfPath.minY ?? 0)
                precondition(fireBottom >= ov.local(center).y - 0.5, "campfire coals should sit above the pointer tip")
            }
            print("campfire shake: flame \(dimmed) -> \(engine.campfireFlame)")
            cfSettings["campfireOn"] = false
            UserDefaults.standard.setVolatileDomain(cfSettings, forName: UserDefaults.argumentDomain)
            engine.applySettings()
            engine.campfirePoint = nil
            pointer.removeFromSuperlayer()
            precondition(engine.campfireVisual?.root.isHidden == true, "campfire visual should hide when turned off")
        }

        do {
            engine.piles[Engine.dockKey(0)]?.fill()
            engine.pileDirty = true
            step(4)
            let before = engine.dockSnowmen.count
            var ds = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            ds["dockSnowmenOn"] = true
            UserDefaults.standard.setVolatileDomain(ds, forName: UserDefaults.argumentDomain)
            engine.applySettings()
            for _ in 0..<8 { engine.updateDockSnowmen(now: t, force: true); step(10, record: true) }
            step(30, record: true)
            let spawned = engine.dockSnowmen.count - before
            precondition(spawned > 0 && engine.dockSnowmen.count <= max(before, Engine.maxDockSnowmen), "expected new Dock snowmen within the cap, got \(engine.dockSnowmen.count) (had \(before))")
            precondition(engine.dockSnowmen.allSatisfy { $0.grounded }, "Dock snowmen should settle on the pile")
            ds["dockSnowmenRandomSize"] = false
            UserDefaults.standard.setVolatileDomain(ds, forName: UserDefaults.argumentDomain)
            if let extra = engine.dockSnowmen.last { extra.remove(); engine.props.removeAll { $0 === extra } }
            let n = engine.dockSnowmen.count
            engine.updateDockSnowmen(now: t, force: true)
            step(30)
            if engine.dockSnowmen.count > n, let m = engine.dockSnowmen.last { precondition(abs(m.scale - 0.85 * S) < 0.001, "fixed Dock snowman size should be 0.85x") }
            ds["dockSnowmenRandomSize"] = true
            UserDefaults.standard.setVolatileDomain(ds, forName: UserDefaults.argumentDomain)
            still("still-dock-snowmen")
            still("dock-snowmen-zoom", scale: 2.5, crop: CGRect(x: dockRect.minX - 20, y: 0, width: dockRect.width + 40, height: 130))
            ds["dockSnowmenOn"] = false
            UserDefaults.standard.setVolatileDomain(ds, forName: UserDefaults.argumentDomain)
            engine.removeDockSnowmen()
            engine.applySettings()
            step(2)
            precondition(engine.dockSnowmen.isEmpty, "turning Dock snowmen off should remove them")
            print("dock snowmen: spawned=\(spawned) max=\(Engine.maxDockSnowmen), removed on off")
        }

        engine.piles[Engine.dockKey(0)]?.fill()
        engine.pileDirty = true
        step(4)
        let dockMeanBeforeFS = engine.piles[Engine.dockKey(0)]?.mean ?? 0
        precondition(dockMeanBeforeFS > 5 && ov.clip.opacity == 1 && ov.backClip.opacity == 1)
        let propsBeforeFS = engine.props.count
        let windowPileBeforeFS = engine.piles[1]
        fake.list.insert(.init(id: 99, frame: CGRect(origin: .zero, size: size), title: "YouTube", kind: .music), at: 0)
        engine.setFullscreenOverlays([0])
        engine.refreshGeometry()
        step(6)
        precondition(engine.fullscreenOverlays.contains(0), "expected overlay 0 to enter fullscreen")
        precondition(ov.clip.opacity == 0 && ov.backClip.opacity == 0, "expected front and back clips hidden in fullscreen")
        precondition(engine.surfaces[Engine.dockKey(0)] == nil && engine.surfaces[99] == nil, "expected Dock and fullscreen surfaces hidden")
        precondition(windowPileBeforeFS != nil && engine.piles[1] === windowPileBeforeFS, "fullscreen should preserve window snow")
        precondition(engine.flakes.isEmpty, "expected flakes cleared on fullscreen display")
        engine.mouseDown(at: CGPoint(x: 400, y: size.height - 10))
        engine.mouseUp(at: CGPoint(x: 400, y: size.height - 10))
        precondition(engine.props.count == propsBeforeFS, "clicking in fullscreen must not spawn snowmen")
        still("still-fullscreen-hidden")

        fake.list.removeAll { $0.id == 99 }
        engine.setFullscreenOverlays([])
        engine.refreshGeometry()
        step(6)
        precondition(engine.fullscreenOverlays.isEmpty, "expected fullscreen state cleared on exit")
        precondition(ov.clip.opacity == 1 && ov.backClip.opacity == 1, "expected overlays restored on exit")
        precondition(engine.surfaces[Engine.dockKey(0)] != nil, "expected Dock surface restored")
        let dockMeanAfterFS = engine.piles[Engine.dockKey(0)]?.mean ?? 0
        precondition(dockMeanAfterFS >= dockMeanBeforeFS * 0.9, "expected Dock snow preserved across fullscreen")
        print("fullscreen hide: hidden ok, restored dockMean=\(dockMeanAfterFS)")

        let minimizeFrame = CGRect(x: 740, y: 730, width: 220, height: 120)
        fake.list.insert(.init(id: 100, frame: minimizeFrame, title: "Minimize", kind: .notes), at: 0)
        engine.refreshGeometry()
        let minimizePile = engine.piles[100]!
        minimizePile.fill()
        let ball = Prop(kind: .ball, scale: 8 * S)
        engine.addProp(ball, on: 100, atX: 850, fromY: minimizeFrame.maxY)
        engine.scheduleSpaceRefresh()
        fake.list[0].visible = false
        engine.refreshGeometryAndDraw()
        precondition(engine.piles[100] === minimizePile && ball.host == 100, "switching Spaces should preserve window snow and props")
        fake.list[0].visible = true
        engine.refreshGeometry()
        step(26)
        let receiver = engine.piles[2]!
        _ = receiver.take(from: 0, to: engine.surfaces[2]!.width, fraction: 1)
        let receiverMean = receiver.mean
        let titlebar = CGPoint(x: minimizeFrame.minX + 15, y: minimizeFrame.maxY - 15)
        let originalBallPosition = CGPoint(x: minimizeFrame.minX + ball.localX,
                                           y: minimizeFrame.maxY + minimizePile.height(at: ball.localX) * 0.5)
        minimizePile.icicles = [Icicle(x: 90, cap: 12, girth: 1, lean: 0, length: 12)]
        engine.mouseDown(at: titlebar)
        fake.list[0].frame = CGRect(x: 765, y: 720, width: 210, height: 115)
        engine.refreshDragged()
        precondition(engine.wins.first?.frame == minimizeFrame, "mouse-down polling should preserve the click-time frame")
        engine.mouseUp(at: titlebar)
        engine.refreshGeometry()
        precondition(engine.wins.first?.frame == minimizeFrame, "early minimize frames should leave the pile at its origin")
        fake.list[0].frame = CGRect(x: 1080, y: 140, width: 150, height: 75)
        engine.refreshGeometry()
        precondition(fake.exists(100) && engine.piles[100] == nil && ball.host == nil, "titlebar minimize should release snow and props even while the window exists")
        precondition(ball.pos == originalBallPosition, "the ball should fall from its click-time position")
        let titlebarSpills = engine.spills.filter { $0.source == 100 && $0.area > 0 }
        precondition(!titlebarSpills.isEmpty && titlebarSpills.allSatisfy {
            $0.pos.y >= minimizeFrame.maxY - 2 * S && $0.pos.x >= minimizeFrame.minX - 3 * S && $0.pos.x <= minimizeFrame.maxX + 3 * S
        }, "snow should spill from the original window top")
        precondition(engine.waterDrops.contains {
            $0.kind == .iceShard && $0.source == 100 && $0.pos == CGPoint(x: minimizeFrame.minX + 90, y: minimizeFrame.maxY - 6)
        }, "the icicle should break from the original window top")
        engine.refreshGeometry()
        precondition(engine.piles[100] == nil, "later animation frames should not recreate the pile")
        fake.list[0].visible = false
        engine.refreshGeometry()
        for _ in 0..<60 { engine.updateSpills(dt: dt) }
        precondition(receiver.mean > receiverMean, "spilled snow should collect on the window below")
        fake.list[0].frame = minimizeFrame
        fake.list[0].visible = true
        engine.refreshGeometry()
        precondition(engine.piles[100]?.mean == 0, "restoring a minimized window should start with an empty pile")

        fake.list[0] = .init(id: 101, frame: minimizeFrame, title: "Keyboard Minimize", kind: .notes)
        engine.refreshGeometry()
        let keyboardPile = engine.piles[101]!
        keyboardPile.fill()
        fake.list[0].frame = CGRect(x: 825, y: 670, width: 200, height: 110)
        engine.refreshGeometry()
        precondition(engine.piles[101] === keyboardPile, "a small frame change alone should not spill the pile")
        fake.list[0].frame = CGRect(x: 1080, y: 140, width: 155, height: 87)
        engine.refreshGeometry()
        let keyboardSpills = engine.spills.filter { $0.source == 101 && $0.area > 0 }
        precondition(engine.piles[101] == nil && !keyboardSpills.isEmpty &&
                     keyboardSpills.allSatisfy { $0.pos.y >= minimizeFrame.maxY - 2 * S },
                     "keyboard minimize should spill from the last stable window top")
        print("window minimize: Space preserved snow, titlebar and keyboard spills started at the original window top, restore started empty")

        let hostFrame = CGRect(x: 180, y: 200, width: 300, height: 300)
        let peekFrame = CGRect(x: 20, y: 40, width: 1380, height: 800)
        fake.list = [
            .init(id: 200, frame: hostFrame, title: "Window", kind: .notes, pid: 200),
        ]
        engine.refreshGeometryAndDraw()
        let previewHost: UInt64 = 200
        let previewPile = engine.piles[previewHost]!
        previewPile.fill()
        engine.pileDirty = true
        let previewSnowman = Prop(kind: .snowman, scale: S, withBalls: true)
        engine.addProp(previewSnowman, on: previewHost, atX: hostFrame.midX, fromY: hostFrame.maxY)
        step(30)
        precondition(engine.pileViews[previewHost]?.container.isHidden == false && !previewSnowman.layer.isHidden)
        fake.list.insert(.init(id: 201, frame: peekFrame, title: "Preview", kind: .notes, surface: false, level: WindowList.snowOverlayLevel + 1), at: 0)
        engine.refreshGeometryAndDraw()
        precondition(engine.surfaces[201] == nil && engine.pileViews[previewHost]?.container.mask == nil)
        precondition(engine.pileViews[previewHost]?.container.isHidden == false && !previewSnowman.layer.isHidden)
        precondition(engine.prop(at: CGPoint(x: previewSnowman.pos.x, y: previewSnowman.pos.y + 10)) == nil)
        fake.list[0].level = 0
        engine.refreshGeometryAndDraw()
        precondition(engine.surfaces[201] == nil && engine.pileViews[previewHost]?.container.isHidden == true && previewSnowman.layer.isHidden)
        fake.list[0].frame.origin.x = hostFrame.midX + 40
        engine.refreshGeometryAndDraw()
        precondition(engine.pileViews[previewHost]?.container.isHidden == false && !previewSnowman.layer.isHidden)
        precondition(engine.pileViews[previewHost]?.container.mask != nil)
        fake.list.removeFirst()
        engine.refreshGeometryAndDraw()
        precondition(engine.pileViews[previewHost]?.container.mask == nil && engine.piles[previewHost] === previewPile)
        print("Window occlusion: native panel left to the compositor, regular window mask updated, pile preserved")

        engine.setApplicationHidden(200, hidden: true)
        engine.refreshGeometryAndDraw()
        precondition(fake.list.first?.visible == true && engine.surfaces[previewHost] == nil)
        precondition(engine.pileViews[previewHost] == nil && previewSnowman.layer.isHidden)
        engine.setApplicationHidden(200, hidden: false)
        engine.refreshGeometryAndDraw()
        precondition(engine.piles[previewHost] === previewPile && !previewSnowman.layer.isHidden)
        engine.setApplicationHidden(200, hidden: true)
        engine.refreshGeometryAndDraw()
        precondition(engine.pileViews[previewHost] == nil && previewSnowman.layer.isHidden)
        print("Fast application switching: hidden notification overrides stale windows and restores the same snow")

        print("showcase: \(frameNo) frames -> \(outDir)")
    }

    static func verifyCampfirePolling() {
        let engine = Engine()
        engine.windowSource = FakeWindows()
        engine.dockSource = { _ in nil }
        engine.overlays = [Overlay(virtualFrame: CGRect(origin: .zero, size: size))]
        engine.virtualNow = 0
        engine.last = 0
        engine.refreshGeometry()
        let point = CGPoint(x: 500, y: 500)
        engine.updateCampfirePointer(at: point)
        func reads(start: Int, moving: Bool) -> Int {
            let before = engine.geometryReads
            for frame in 1...300 {
                engine.virtualNow = Double(start + frame) / 30
                if moving { engine.updateCampfirePointer(at: CGPoint(x: point.x + CGFloat(frame), y: point.y)) }
                engine.tick()
            }
            return engine.geometryReads - before
        }
        _ = reads(start: 0, moving: false)
        let idle = reads(start: 300, moving: false)
        let active = reads(start: 600, moving: true)
        print("campfire window reads per 10s: idle=\(idle), moving=\(active)")
        precondition((18...20).contains(idle) && (37...38).contains(active))
    }

    static func verifyMeltwater() {
        let e = Engine()
        e.virtualNow = 0
        e.overlays = [Overlay(virtualFrame: CGRect(origin: .zero, size: size))]
        e.dockSource = { _ in nil }
        let source = Win(id: 1, frame: CGRect(x: 100, y: 450, width: 400, height: 200), z: 0, surface: true)
        let target = Win(id: 2, frame: CGRect(x: 100, y: 100, width: 400, height: 300), z: 1, surface: true)
        let tip = CGPoint(x: 200, y: 634)
        e.applyWins([source, target])
        e.spawnMeltDrop(at: tip, source: 1, fromDock: false, cling: 0.5)
        e.piles[1]!.icicles = [Icicle(x: 100, cap: 16, girth: 1, lean: 0, length: 16)]
        e.snapIcicle(on: 1, index: 0)
        precondition(e.meltDrops[0].cling == 0)
        e.dropAllFlakes()
        e.spawnMeltDrop(at: tip, source: 1, fromDock: false, cling: 0.5)
        let width = e.meltDrops[0].width
        e.spawnMeltDrop(at: tip, source: 1, fromDock: false, cling: 0.5)
        precondition(e.meltDrops.count == 1 && e.meltDrops[0].width > width)
        e.applyWins([source.moved(to: source.frame.offsetBy(dx: 30, dy: 0)), target])
        e.updateMeltDrops(dt: 0.1)
        precondition(e.meltDrops[0].pos.x == 230 && e.meltDrops[0].vy == 0)
        e.updateMeltDrops(dt: 0.25)
        e.applyWins([source, target])
        e.updateMeltDrops(dt: 0.05)
        precondition(e.meltDrops[0].pos.x > 225 && e.meltDrops[0].vy < 0)
        func fall(_ fps: Int, snow: CGFloat) -> (CGFloat, Int) {
            e.dropAllFlakes()
            let pile = e.piles[2]!
            pile.heights = Array(repeating: snow, count: pile.heights.count)
            e.spawnMeltDrop(at: tip, source: 1, fromDock: false, cling: 0.2)
            e.meltDrops[0].width = 4
            e.meltDrops[0].vx = 0
            let dt = 1 / CGFloat(fps)
            for _ in 0..<(fps / 2) { e.updateMeltDrops(dt: dt) }
            let y = e.meltDrops[0].pos.y
            for _ in 0..<fps {
                e.updateMeltDrops(dt: dt)
                if !e.meltDrops.contains(where: { !$0.isSplash }) { break }
            }
            precondition(e.meltDrops.allSatisfy(\.isSplash))
            let count = e.meltDrops.count
            for _ in 0..<fps { e.updateMeltDrops(dt: dt) }
            precondition(e.meltDrops.isEmpty)
            return (y, count)
        }
        let bare = fall(30, snow: 0)
        let soft = fall(60, snow: 8 * S)
        let slow = fall(20, snow: 0)
        precondition(abs(bare.0 - soft.0) < 0.01 && abs(bare.0 - slow.0) < 0.01)
        precondition(bare.1 > soft.1 && bare.1 == slow.1)
        print("meltwater: coalescence, moving edge, release, 20/30/60 Hz, snow absorption and recycling passed")
    }

    static func render(_ e: Engine, _ fake: FakeWindows, _ t: CFTimeInterval, scale: CGFloat, crop: CGRect? = nil, path: String) {
        let area = crop ?? CGRect(origin: .zero, size: size)
        let W = Int(area.width * scale), H = Int(area.height * scale)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -area.minX, y: -area.minY)
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
        drawWallpaper(ctx)
        e.overlays[0].backRoot.render(in: ctx)
        for w in fake.list.reversed() where w.visible { drawWindow(ctx, w) }
        drawDock(ctx)
        for p in e.plows { p.layer.sublayers?.last?.opacity = Int(t * 3) % 2 == 0 ? 1 : 0.25 }
        e.overlays[0].root.render(in: ctx)
        drawMenuBar(ctx)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    static func drawWallpaper(_ c: CGContext) {
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            rgb(0.07, 0.10, 0.25), rgb(0.20, 0.24, 0.50), rgb(0.55, 0.60, 0.82)] as CFArray, locations: [0, 0.55, 1])!
        c.drawLinearGradient(grad, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: 0, y: 0), options: [])
        var seed: UInt32 = 7
        func rnd() -> CGFloat { seed = seed &* 1664525 &+ 1013904223; return CGFloat(seed >> 8) / CGFloat(1 << 24) }
        for _ in 0..<140 {
            let x = rnd() * size.width, y = size.height * (0.45 + 0.55 * rnd()), r = 0.5 + rnd() * 1.1
            c.setFillColor(rgb(1, 1, 1, 0.35 + 0.5 * rnd())); c.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }
        c.setFillColor(rgb(1, 0.97, 0.88, 0.95)); c.fillEllipse(in: CGRect(x: 1220, y: 760, width: 56, height: 56))
        func mountain(_ pts: [(CGFloat, CGFloat)], _ col: CGColor) {
            c.move(to: CGPoint(x: 0, y: 0))
            for (x, y) in pts { c.addLine(to: CGPoint(x: x, y: y)) }
            c.addLine(to: CGPoint(x: size.width, y: 0)); c.closePath(); c.setFillColor(col); c.fillPath()
        }
        mountain([(0, 330), (220, 520), (420, 380), (650, 600), (900, 400), (1120, 560), (1440, 360)], rgb(0.30, 0.35, 0.60))
        mountain([(0, 220), (300, 380), (560, 250), (820, 420), (1080, 260), (1300, 380), (1440, 300)], rgb(0.22, 0.27, 0.50))
        for (px, py, w) in [(650.0, 600.0, 70.0), (220, 520, 60), (1120, 560, 60)] as [(CGFloat, CGFloat, CGFloat)] {
            c.move(to: CGPoint(x: px, y: py)); c.addLine(to: CGPoint(x: px - w / 2, y: py - w * 0.6))
            c.addLine(to: CGPoint(x: px - w / 6, y: py - w * 0.45)); c.addLine(to: CGPoint(x: px + w / 8, y: py - w * 0.62))
            c.addLine(to: CGPoint(x: px + w / 2, y: py - w * 0.55)); c.closePath()
            c.setFillColor(rgb(0.93, 0.95, 1)); c.fillPath()
        }
    }

    static func text(_ s: String, _ p: CGPoint, size: CGFloat, color: NSColor, bold: Bool = false) {
        let a: [NSAttributedString.Key: Any] = [.font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size), .foregroundColor: color]
        NSAttributedString(string: s, attributes: a).draw(at: p)
    }

    static func drawWindow(_ c: CGContext, _ w: FakeWindows.W) {
        let f = w.frame, R: CGFloat = 12
        let dark = w.kind == .music
        let shape = CGPath(roundedRect: f, cornerWidth: R, cornerHeight: R, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0, 0, 0, 0.45))
        c.addPath(shape); c.setFillColor(dark ? rgb(0.13, 0.13, 0.15) : rgb(0.98, 0.98, 0.99)); c.fillPath()
        c.restoreGState()
        c.saveGState(); c.addPath(shape); c.clip()
        c.setFillColor(dark ? rgb(0.19, 0.19, 0.21) : rgb(0.93, 0.93, 0.95)); c.fill(CGRect(x: f.minX, y: f.maxY - 34, width: f.width, height: 34))
        for (i, col) in [rgb(1, 0.37, 0.34), rgb(1, 0.74, 0.18), rgb(0.16, 0.78, 0.25)].enumerated() {
            c.setFillColor(col); c.fillEllipse(in: CGRect(x: f.minX + 14 + CGFloat(i) * 20, y: f.maxY - 23, width: 12, height: 12))
        }
        text(w.title, CGPoint(x: f.minX + 82, y: f.maxY - 25), size: 13, color: dark ? .white : NSColor(white: 0.25, alpha: 1), bold: true)
        let body = CGRect(x: f.minX, y: f.minY, width: f.width, height: f.height - 34)
        switch w.kind {
        case .finder:
            c.setFillColor(rgb(0.95, 0.95, 0.97)); c.fill(CGRect(x: body.minX, y: body.minY, width: 150, height: body.height))
            for i in 0..<6 {
                c.setFillColor(rgb(0.80, 0.82, 0.88)); c.fill(CGRect(x: body.minX + 18, y: body.maxY - 30 - CGFloat(i) * 26, width: 90, height: 9))
            }
            for i in 0..<8 {
                let y = body.maxY - 34 - CGFloat(i) * 32
                guard y > body.minY + 8 else { break }
                c.setFillColor(rgb(0.36, 0.62, 0.95)); c.addPath(CGPath(roundedRect: CGRect(x: body.minX + 172, y: y, width: 20, height: 16), cornerWidth: 3, cornerHeight: 3, transform: nil)); c.fillPath()
                c.setFillColor(rgb(0.78, 0.80, 0.85)); c.fill(CGRect(x: body.minX + 204, y: y + 4, width: 160 + CGFloat((i * 37) % 120), height: 8))
            }
        case .music:
            let cols = [rgb(0.95, 0.30, 0.35), rgb(0.98, 0.62, 0.25), rgb(0.40, 0.55, 0.95), rgb(0.55, 0.35, 0.80), rgb(0.25, 0.70, 0.65), rgb(0.95, 0.45, 0.65)]
            for i in 0..<6 {
                let x = body.minX + 24 + CGFloat(i % 3) * 172, y = body.maxY - 170 - CGFloat(i / 3) * 175
                c.setFillColor(cols[i]); c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: 150, height: 150), cornerWidth: 10, cornerHeight: 10, transform: nil)); c.fillPath()
            }
        case .notes:
            c.setFillColor(rgb(1.0, 0.85, 0.30)); c.fill(CGRect(x: body.minX, y: body.maxY - 6, width: body.width, height: 6))
            text("크리스마스 준비", CGPoint(x: body.minX + 20, y: body.maxY - 44), size: 18, color: NSColor(white: 0.15, alpha: 1), bold: true)
            for i in 0..<6 {
                c.setFillColor(rgb(0.80, 0.80, 0.83)); c.fill(CGRect(x: body.minX + 20, y: body.maxY - 76 - CGFloat(i) * 26, width: 260 + CGFloat((i * 53) % 110), height: 8))
            }
        }
        c.restoreGState()
        c.addPath(shape); c.setStrokeColor(rgb(0, 0, 0, 0.25)); c.setLineWidth(0.8); c.strokePath()
    }

    static func drawDock(_ c: CGContext) {
        let d = dockRect
        c.addPath(CGPath(roundedRect: d, cornerWidth: 18, cornerHeight: 18, transform: nil))
        c.setFillColor(rgb(1, 1, 1, 0.28)); c.fillPath()
        c.addPath(CGPath(roundedRect: d, cornerWidth: 18, cornerHeight: 18, transform: nil))
        c.setStrokeColor(rgb(1, 1, 1, 0.45)); c.setLineWidth(1); c.strokePath()
        var cols = [rgb(0.30, 0.60, 0.98), rgb(0.98, 0.35, 0.40), rgb(1.0, 0.80, 0.25), rgb(0.35, 0.80, 0.45),
                    rgb(0.60, 0.45, 0.95), rgb(0.98, 0.55, 0.25), rgb(0.25, 0.75, 0.85), rgb(0.85, 0.85, 0.88)]
        if d.width < 470 { cols.removeSubrange(5...6) }
        let last = cols.count - 1
        for (i, col) in cols.enumerated() {
            let x = d.minX + 14 + CGFloat(i) * 60 + (i == last ? 22 : 0)
            let r = CGRect(x: x, y: d.minY + 8, width: 48, height: 48)
            c.addPath(CGPath(roundedRect: r, cornerWidth: 11, cornerHeight: 11, transform: nil)); c.setFillColor(col); c.fillPath()
            c.setFillColor(rgb(1, 1, 1, 0.85)); c.fillEllipse(in: r.insetBy(dx: 15, dy: 15))
        }
        c.setFillColor(rgb(1, 1, 1, 0.5)); c.fill(CGRect(x: d.minX + 14 + CGFloat(last) * 60 + 2, y: d.minY + 12, width: 1, height: 40))
    }

    static func drawMenuBar(_ c: CGContext) {
        c.setFillColor(rgb(0.05, 0.07, 0.18, 0.55)); c.fill(CGRect(x: 0, y: size.height - menuH, width: size.width, height: menuH))
        let y = size.height - menuH + 4
        text("Finder", CGPoint(x: 18, y: y), size: 13, color: .white, bold: true)
        var x: CGFloat = 80
        for m in ["파일", "편집", "보기", "이동", "윈도우", "도움말"] { text(m, CGPoint(x: x, y: y), size: 13, color: .white); x += 48 }
        text("❄", CGPoint(x: size.width - 250, y: y - 1), size: 14, color: .white)
        text("12월 24일 (목) 오후 8:00", CGPoint(x: size.width - 200, y: y), size: 13, color: .white)
    }
}
