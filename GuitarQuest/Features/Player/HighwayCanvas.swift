import SwiftUI

/// The scrolling highway. Tiles move down toward the hit line at `pixelsPerBeat`. Positions are in beats,
/// so the 50–100 % tempo slider changes scroll speed automatically.
/// Redrawn every frame by the parent `TimelineView`. Chord diagrams are pre-rendered `Canvas` symbols.
struct HighwayCanvas: View {
    let model: HighwayModel
    let beat: Double
    let results: [Int: HitRating]

    static let hitLineFraction: CGFloat = 0.8
    /// Beats visible between the top edge and the hit line.
    static let beatsAhead: Double = 6

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        } symbols: {
            ForEach(model.chordIDs, id: \.self) { id in
                if let shape = ChordLibrary.shape(for: id) {
                    ChordDiagramView(shape: shape, style: .compact, ink: .white, dotColor: .white)
                        .frame(width: 46, height: 46)
                        .tag(id)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct Geometry {
        let hitY: CGFloat
        let pixelsPerBeat: CGFloat
        let beat: Double
        let lane: CGRect
        func y(_ b: Double) -> CGFloat { hitY - CGFloat(b - beat) * pixelsPerBeat }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let hitY = size.height * Self.hitLineFraction
        let g = Geometry(hitY: hitY, pixelsPerBeat: hitY / Self.beatsAhead, beat: beat,
                         lane: CGRect(x: size.width * 0.07, y: 0, width: size.width * 0.86, height: size.height))
        let minBeat = beat - Double((size.height - hitY) / g.pixelsPerBeat) - 0.5
        let maxBeat = beat + Self.beatsAhead + 0.5

        // Lane and beat grid
        context.fill(Path(roundedRect: g.lane, cornerRadius: 20), with: .color(.white.opacity(0.04)))
        var gridBeat = max(0, minBeat.rounded(.down))
        while gridBeat <= min(maxBeat, model.totalBeats) {
            let isBar = Int(gridBeat) % model.beatsPerBar == 0
            var line = Path()
            line.move(to: CGPoint(x: g.lane.minX, y: g.y(gridBeat)))
            line.addLine(to: CGPoint(x: g.lane.maxX, y: g.y(gridBeat)))
            context.stroke(line, with: .color(.white.opacity(isBar ? 0.16 : 0.06)), lineWidth: isBar ? 2 : 1)
            gridBeat += 1
        }

        if model.isRiff {
            drawNotes(in: &context, g, minBeat: minBeat, maxBeat: maxBeat)
        } else {
            drawTiles(in: &context, g, minBeat: minBeat, maxBeat: maxBeat)
        }

        // Everything below the hit line is "the past", so dim it.
        context.fill(Path(CGRect(x: 0, y: hitY, width: size.width, height: size.height - hitY)),
                     with: .color(.black.opacity(0.4)))
        drawHitLine(in: &context, g)
    }

    // MARK: Chord tiles

    private func drawTiles(in context: inout GraphicsContext, _ g: Geometry, minBeat: Double, maxBeat: Double) {
        for tile in model.tiles where tile.event.endBeat > minBeat && tile.event.beat < maxBeat {
            let top = g.y(tile.event.endBeat) + 3
            let bottom = g.y(tile.event.beat) - 3
            guard bottom - top > 8 else { continue }
            let rect = CGRect(x: g.lane.minX + 10, y: top, width: g.lane.width - 20, height: bottom - top)
            let isActive = tile.event.beat <= beat && beat < tile.event.endBeat

            // 3D tile: darker edge, bright face, gloss strip
            context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 5), cornerRadius: 14), with: .color(tile.tone.shadow))
            context.fill(Path(roundedRect: rect, cornerRadius: 14), with: .color(tile.tone.face))
            if rect.height > 24 {
                let gloss = CGRect(x: rect.minX + 12, y: rect.minY + 6, width: rect.width - 24, height: 5)
                context.fill(Path(roundedRect: gloss, cornerRadius: 2.5), with: .color(.white.opacity(0.25)))
            }
            if isActive {
                context.stroke(Path(roundedRect: rect.insetBy(dx: -2, dy: -2), cornerRadius: 16), with: .color(.white), lineWidth: 3)
            }

            for mark in tile.strums where mark.direction != .hold {
                let markY = g.y(mark.beat)
                guard markY >= top - 4, markY <= bottom + 8 else { continue }
                let rating = mark.targetID.flatMap { results[$0] }
                let color = rating?.tone.face ?? .white
                var tick = Path()
                tick.move(to: CGPoint(x: rect.minX + 70, y: markY))
                tick.addLine(to: CGPoint(x: rect.maxX - 64, y: markY))
                context.stroke(tick, with: .color(color.opacity(rating == nil ? 0.45 : 0.9)),
                               style: StrokeStyle(lineWidth: rating == nil ? 2 : 4, lineCap: .round, dash: rating == nil ? [5, 5] : []))
                let arrow = Text(verbatim: mark.direction.glyph)
                    .font(AppFont.fixed(rating == nil ? 22 : 26, weight: .black))
                    .foregroundColor(color)
                context.draw(arrow, at: CGPoint(x: rect.midX, y: markY - 1), anchor: .center)
            }

            let nameY = max(top + 16, bottom - 20)
            context.draw(Text(verbatim: tile.label).font(AppFont.fixed(24, weight: .black)).foregroundColor(.white),
                         at: CGPoint(x: rect.minX + 14, y: nameY), anchor: .leading)
            if tile.event.palmMuted {
                context.draw(Text(verbatim: "P.M.").font(AppFont.fixed(12, weight: .heavy)).foregroundColor(.white.opacity(0.85)),
                             at: CGPoint(x: rect.minX + 16, y: nameY - 22), anchor: .leading)
            }
            if rect.height > 62, let symbol = context.resolveSymbol(id: tile.event.chordID) {
                context.draw(symbol, in: CGRect(x: rect.maxX - 56, y: bottom - 54, width: 46, height: 46))
            }
        }
    }

    // MARK: Riff notes (one lane per string, low E on the left)

    private static let stringTones: [Tone] = [.coral, .orange, .gold, .green, .blue, .purple]

    private func drawNotes(in context: inout GraphicsContext, _ g: Geometry, minBeat: Double, maxBeat: Double) {
        let laneWidth = g.lane.width / 6
        func centerX(_ string: Int) -> CGFloat { g.lane.minX + (CGFloat(string) + 0.5) * laneWidth }

        for string in 0..<6 {
            var line = Path()
            line.move(to: CGPoint(x: centerX(string), y: 0))
            line.addLine(to: CGPoint(x: centerX(string), y: g.hitY + 30))
            context.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: CGFloat(3 - Double(string) * 0.3))
            context.draw(Text(verbatim: model.tuning.stringNames[string]).font(AppFont.fixed(14, weight: .heavy))
                            .foregroundColor(.white.opacity(0.6)),
                         at: CGPoint(x: centerX(string), y: g.hitY + 44))
        }

        for note in model.notes where note.beat + note.duration > minBeat && note.beat < maxBeat {
            let bottom = g.y(note.beat)
            let height = max(30, CGFloat(note.duration) * g.pixelsPerBeat - 6)
            let rect = CGRect(x: centerX(note.string) - laneWidth * 0.4, y: bottom - height,
                              width: laneWidth * 0.8, height: height)
            let rating = note.targetID.flatMap { results[$0] }
            let tone = rating?.tone ?? Self.stringTones[note.string]
            context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 4), cornerRadius: 12), with: .color(tone.shadow))
            context.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(tone.face))
            context.draw(Text(verbatim: "\(note.fret)").font(AppFont.fixed(20, weight: .black)).foregroundColor(.white),
                         at: CGPoint(x: rect.midX, y: bottom - 16))
        }

        // Spell out the next two notes: "6th string (Low E) · Open 0", beside the block.
        guard let first = model.nextNoteIndex(at: beat) else { return }
        for index in first..<min(model.notes.count, first + 2) where index < model.noteLabels.count {
            let note = model.notes[index]
            guard note.beat < maxBeat else { break }
            let bottom = g.y(note.beat)
            let isNext = index == first
            let text = context.resolve(Text(verbatim: model.noteLabels[index])
                .font(AppFont.fixed(isNext ? 15 : 13, weight: .heavy))
                .foregroundColor(isNext ? Palette.highway : .white))
            let textSize = text.measure(in: CGSize(width: g.lane.width * 0.8, height: 40))
            let pill = CGSize(width: textSize.width + 18, height: textSize.height + 10)
            // Left strings get the label on their right, right strings on their left, so it stays in the lane.
            let blockHalf = laneWidth * 0.4
            let x = note.string <= 2 ? centerX(note.string) + blockHalf + 6 : centerX(note.string) - blockHalf - 6 - pill.width
            let clampedX = min(max(g.lane.minX, x), g.lane.maxX - pill.width)
            let rect = CGRect(x: clampedX, y: bottom - 16 - pill.height / 2, width: pill.width, height: pill.height)
            context.fill(Path(roundedRect: rect, cornerRadius: pill.height / 2),
                         with: .color(isNext ? .white : .white.opacity(0.18)))
            context.draw(text, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    // MARK: Hit line

    private func drawHitLine(in context: inout GraphicsContext, _ g: Geometry) {
        let phase = beat - beat.rounded(.down)
        let pulse = 1 - phase                                       // flares on every beat
        var line = Path()
        line.move(to: CGPoint(x: g.lane.minX - 4, y: g.hitY))
        line.addLine(to: CGPoint(x: g.lane.maxX + 4, y: g.hitY))

        var glow = context
        glow.addFilter(.blur(radius: 10))
        glow.stroke(line, with: .color(Tone.green.face.opacity(0.3 + 0.5 * pulse)), lineWidth: 16)
        context.stroke(line, with: .color(.white.opacity(0.75 + 0.25 * pulse)),
                       style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }
}
