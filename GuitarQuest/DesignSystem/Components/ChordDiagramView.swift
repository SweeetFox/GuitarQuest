import SwiftUI

/// Fretboard chord diagram drawn with `Canvas` (cheap enough to render dozens on the Chord Highway).
///
/// Layout: strings are vertical (low E on the left), frets horizontal, nut at the top.
struct ChordDiagramView: View {
    enum Style {
        /// Name, finger numbers, base-fret label — for lessons and the Songbook.
        case full
        /// Dots only, no labels — for highway tiles.
        case compact
    }

    let shape: ChordShape
    var style: Style = .full
    var ink: Color = Palette.ink
    var dotColor: Color = Tone.blue.face
    /// Strings to flag in coral (the "which string was off" hint). 0 = low E.
    var highlightedStrings: Set<Int> = []
    var visibleFrets = 4

    var body: some View {
        VStack(spacing: 4) {
            if style == .full {
                Text(shape.displayName)
                    .font(AppFont.headline)
                    .foregroundStyle(ink)
            }
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .aspectRatio(style == .full ? 0.82 : 0.9, contentMode: .fit)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(shape.displayName)"))
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let strings = 6
        let showLabels = style == .full
        let base = shape.baseFret
        let markerHeight = size.height * 0.14
        let labelWidth = showLabels && base > 1 ? size.width * 0.16 : size.width * 0.06
        let rightPad = size.width * 0.06
        let grid = CGRect(x: labelWidth,
                          y: markerHeight,
                          width: size.width - labelWidth - rightPad,
                          height: size.height - markerHeight - size.height * 0.03)
        let stringGap = grid.width / CGFloat(strings - 1)
        let fretGap = grid.height / CGFloat(visibleFrets)
        let lineWidth = max(1, size.width * 0.012)
        let dotRadius = min(stringGap, fretGap) * 0.38

        func x(_ string: Int) -> CGFloat { grid.minX + CGFloat(string) * stringGap }
        func y(forFret fret: Int) -> CGFloat { grid.minY + (CGFloat(fret - base) + 0.5) * fretGap }

        // Frets
        for f in 0...visibleFrets {
            let yPos = grid.minY + CGFloat(f) * fretGap
            var line = Path()
            line.move(to: CGPoint(x: grid.minX, y: yPos))
            line.addLine(to: CGPoint(x: grid.maxX, y: yPos))
            let isNut = f == 0 && base == 1
            context.stroke(line, with: .color(ink.opacity(isNut ? 1 : 0.35)), lineWidth: isNut ? lineWidth * 4 : lineWidth)
        }

        // Strings (thicker for bass strings)
        for s in 0..<strings {
            var line = Path()
            line.move(to: CGPoint(x: x(s), y: grid.minY))
            line.addLine(to: CGPoint(x: x(s), y: grid.maxY))
            let color = highlightedStrings.contains(s) ? Tone.coral.face : ink.opacity(0.7)
            context.stroke(line, with: .color(color), lineWidth: lineWidth * (1.8 - CGFloat(s) * 0.15))
        }

        // Base fret label ("5fr")
        if showLabels && base > 1 {
            context.draw(Text(verbatim: "\(base)fr").font(AppFont.fixed(max(8, size.width * 0.09), weight: .bold)).foregroundColor(ink),
                         at: CGPoint(x: labelWidth * 0.45, y: y(forFret: base)))
        }

        // Barre capsule
        if let barre = shape.barre {
            let yPos = y(forFret: barre.fret)
            let rect = CGRect(x: x(barre.fromString) - dotRadius, y: yPos - dotRadius,
                              width: x(barre.toString) - x(barre.fromString) + dotRadius * 2, height: dotRadius * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: dotRadius), with: .color(dotColor))
        }

        // Open / muted markers and finger dots
        for s in 0..<strings {
            let fret = shape.frets[s]
            let flagged = highlightedStrings.contains(s)
            let markerColor = flagged ? Tone.coral.face : ink
            let markerCenter = CGPoint(x: x(s), y: markerHeight * 0.5)
            let markerRadius = min(markerHeight * 0.32, stringGap * 0.3)

            if fret < 0 {
                var cross = Path()
                cross.move(to: CGPoint(x: markerCenter.x - markerRadius, y: markerCenter.y - markerRadius))
                cross.addLine(to: CGPoint(x: markerCenter.x + markerRadius, y: markerCenter.y + markerRadius))
                cross.move(to: CGPoint(x: markerCenter.x + markerRadius, y: markerCenter.y - markerRadius))
                cross.addLine(to: CGPoint(x: markerCenter.x - markerRadius, y: markerCenter.y + markerRadius))
                context.stroke(cross, with: .color(markerColor.opacity(0.8)), style: StrokeStyle(lineWidth: lineWidth * 1.6, lineCap: .round))
            } else if fret == 0 {
                let circle = Path(ellipseIn: CGRect(x: markerCenter.x - markerRadius, y: markerCenter.y - markerRadius,
                                                    width: markerRadius * 2, height: markerRadius * 2))
                context.stroke(circle, with: .color(markerColor), lineWidth: lineWidth * 1.6)
            } else {
                // Skip dots fully covered by the barre (same fret, barre finger 1).
                if let barre = shape.barre, barre.fret == fret, (barre.fromString...barre.toString).contains(s),
                   shape.fingers[s] == 1, s != barre.fromString {
                    continue
                }
                let center = CGPoint(x: x(s), y: y(forFret: fret))
                let dot = Path(ellipseIn: CGRect(x: center.x - dotRadius, y: center.y - dotRadius,
                                                 width: dotRadius * 2, height: dotRadius * 2))
                context.fill(dot, with: .color(flagged ? Tone.coral.face : dotColor))
                let finger = shape.fingers[s]
                if showLabels && finger > 0 {
                    context.draw(Text(verbatim: "\(finger)").font(AppFont.fixed(dotRadius * 1.25, weight: .heavy)).foregroundColor(.white),
                                 at: center)
                }
            }
        }
    }
}

#Preview("Chord diagrams") {
    let ids = ["Em", "Am", "C", "G", "D", "F", "Bm", "E5", "Bb5", "C#5"]
    return ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 20) {
            ForEach(ids, id: \.self) { id in
                if let shape = ChordLibrary.shape(for: id) {
                    ChordDiagramView(shape: shape, highlightedStrings: id == "C" ? [1] : [])
                        .frame(height: 130)
                        .tactileCard(padding: 10)
                }
            }
        }
        .padding()
    }
}
