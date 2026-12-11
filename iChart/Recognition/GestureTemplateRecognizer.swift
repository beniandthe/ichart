import Foundation

struct GestureTemplate: Hashable {
    var text: String
    var strokes: [InkStroke]

    init(text: String, strokes: [InkStroke]) {
        self.text = text
        self.strokes = strokes
    }
}

enum GestureTemplateNormalizationMode: Hashable {
    case legacyJoinedPath
    case preserveStrokeBoundaries
}

struct GestureTemplateRecognizerConfiguration: Hashable {
    var samplePointCount: Int
    var aspectRatioWeight: Double
    var strokeCountWeight: Double
    var normalizationMode: GestureTemplateNormalizationMode = .legacyJoinedPath

    static let chordGlyphs = GestureTemplateRecognizerConfiguration(
        samplePointCount: 48,
        aspectRatioWeight: 0.18,
        strokeCountWeight: 0.12
    )
}

struct GestureTemplateRecognizer {
    var configuration: GestureTemplateRecognizerConfiguration
    private let templateCache: GestureTemplateNormalizationCache

    init(configuration: GestureTemplateRecognizerConfiguration = .chordGlyphs) {
        self.configuration = configuration
        templateCache = GestureTemplateNormalizationCache()
    }

    func rankedCandidates(
        for cluster: InkCluster,
        templates: [GestureTemplate],
        limit: Int? = nil
    ) -> [GlyphCandidate] {
        guard let normalizedInput = NormalizedGesture(
            strokes: cluster.strokes,
            samplePointCount: configuration.samplePointCount,
            mode: configuration.normalizationMode
        ) else {
            return []
        }
        let inputFeatures = RootGlyphFeatures(cluster: cluster)

        let preparedTemplates = templateCache.preparedTemplates(
            from: templates.filter { ChordRecognitionDomain.isAllowedGlyphToken($0.text) },
            samplePointCount: configuration.samplePointCount,
            mode: configuration.normalizationMode
        )
        var candidatesByText = preparedTemplates.reduce(into: [String: GlyphCandidate]()) { bestCandidates, template in
            if template.text == "(",
               !isParenthesisLike(inputFeatures, direction: .left) {
                return
            }

            if template.text == ")",
               !isParenthesisLike(inputFeatures, direction: .right) {
                return
            }

            if template.text == "s",
               !isSuspendedSLike(inputFeatures),
               !isHandwrittenSuspendedSLike(inputFeatures) {
                return
            }

            if template.text == "u",
               !isSuspendedULike(inputFeatures),
               !isHandwrittenSuspendedULike(inputFeatures) {
                return
            }

            if template.text == "a",
               !isAlteredALike(inputFeatures) {
                return
            }

            if template.text == "d",
               !isLowercaseDLike(inputFeatures) {
                return
            }

            if template.text == "l",
               !isAlteredLLike(inputFeatures) {
                return
            }

            if template.text == "t",
               !isAlteredTLike(inputFeatures) {
                return
            }

            if template.text == "2",
               !isDigitTwoLike(inputFeatures) {
                return
            }

            let distance = distance(from: normalizedInput, to: template.normalizedGesture)
            let confidence = 1 / (1 + distance * 2.4)
            let candidate = GlyphCandidate(
                text: template.text,
                confidence: confidence,
                source: .template
            )

            if let currentBestCandidate = bestCandidates[template.text],
               currentBestCandidate.confidence >= candidate.confidence {
                return
            }

            bestCandidates[template.text] = candidate
        }

        for candidate in heuristicCandidates(for: cluster) {
            guard ChordRecognitionDomain.isAllowedGlyphToken(candidate.text) else { continue }
            if let currentBestCandidate = candidatesByText[candidate.text],
               currentBestCandidate.confidence >= candidate.confidence {
                continue
            }

            candidatesByText[candidate.text] = candidate
        }

        let candidates = candidatesByText.values.sorted { lhs, rhs in
            if lhs.confidence != rhs.confidence {
                return lhs.confidence > rhs.confidence
            }

            return lhs.text < rhs.text
        }

        if let limit {
            return Array(candidates.prefix(limit))
        }

        return candidates
    }

    static func matchesJoinedFRoot(strokes: [InkStroke]) -> Bool {
        guard strokes.count == 2 else { return false }
        let bounds = InkBounds.enclosing(strokes.map(\.bounds))
        guard hasJoinedFFrameBounds(bounds),
              strokes.contains(where: { hasJoinedFMiddleBounds($0.bounds, in: bounds) }) else {
            return false
        }
        return hasJoinedTopAndStemFRoot(RootGlyphFeatures(cluster: InkCluster(strokes: strokes)))
    }

    /// Raw sampling only, so invariant tests can distinguish ink from pen-up geometry.
    static func normalizationSamplesForTesting(
        strokes: [InkStroke],
        samplePointCount: Int,
        mode: GestureTemplateNormalizationMode
    ) -> [InkPoint]? {
        NormalizedGesture.sampledPoints(
            strokes: strokes,
            rawPoints: strokes.flatMap(\.points),
            count: max(2, samplePointCount),
            mode: mode
        )
    }

    private enum ParenthesisDirection {
        case left
        case right
    }

    private func isParenthesisLike(
        _ features: RootGlyphFeatures,
        direction: ParenthesisDirection
    ) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let middlePoints = stroke.points.filter { point in
            let yRatio = stroke.normalizedYRatio(of: point)
            return yRatio >= 0.22 && yRatio <= 0.78
        }
        let middleMinX = middlePoints
            .map { stroke.normalizedXRatio(of: $0) }
            .min() ?? startX
        let middleMaxX = middlePoints
            .map { stroke.normalizedXRatio(of: $0) }
            .max() ?? startX

        let curvesLeft = startX >= 0.50
            && endX >= 0.50
            && middleMinX <= 0.45
        let curvesRight = startX <= 0.50
            && endX <= 0.50
            && middleMaxX >= 0.55

        return stroke.pointCount >= 4
            && stroke.bounds.height >= 12
            && stroke.bounds.width >= 3
            && stroke.aspectRatio >= 0.10
            && stroke.aspectRatio <= 0.78
            && stroke.straightness >= 0.42
            && stroke.straightness <= 0.94
            && stroke.horizontalDirectionChangeCount >= 1
            && !stroke.hasEarlyTopHorizontalRun
            && (direction == .left ? curvesLeft : curvesRight)
    }

    private func isSuspendedSLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)

        return stroke.pointCount >= 5
            && features.aspectRatio >= 0.45
            && features.aspectRatio <= 1.10
            && stroke.straightness >= 0.25
            && stroke.straightness <= 0.72
            && stroke.horizontalDirectionChangeCount >= 2
            && startX >= 0.62
            && startY <= 0.35
            && endX <= 0.38
            && endY >= 0.55
            && !stroke.hasLowerThenUpperReturn
            && !stroke.hasVerticalTailAndLoopReturn
    }

    private func isSuspendedULike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)
        let hasLowBody = stroke.points.contains { point in
            stroke.normalizedYRatio(of: point) >= 0.74
                && stroke.normalizedXRatio(of: point) >= 0.18
                && stroke.normalizedXRatio(of: point) <= 0.82
        }

        return stroke.pointCount >= 4
            && features.aspectRatio >= 0.70
            && features.aspectRatio <= 1.70
            && stroke.horizontalDirectionChangeCount <= 1
            && startX <= 0.35
            && startY <= 0.35
            && endX >= 0.65
            && endY <= 0.40
            && hasLowBody
            && !stroke.hasVerticalTailAndLoopReturn
    }

    private func isAlteredALike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 6
            && stroke.bounds.width >= 10
            && stroke.bounds.height >= 14
            && stroke.aspectRatio >= 0.45
            && stroke.aspectRatio <= 1.60
            && stroke.straightness <= 0.78
    }

    private func isLowercaseDLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.bounds.width >= 7,
              features.bounds.height >= 16,
              features.aspectRatio >= 0.18,
              features.aspectRatio <= 1.10 else {
            return false
        }

        if features.strokeCount == 1,
           let stroke = features.strokes.first {
            let upperPoints = stroke.points.filter {
                stroke.normalizedYRatio(of: $0) <= 0.35
            }
            let lowerBodyPoints = stroke.points.filter {
                stroke.normalizedYRatio(of: $0) >= 0.32
            }
            let rightSidePoints = stroke.points.filter {
                stroke.normalizedXRatio(of: $0) >= 0.68
            }
            let upperStaysRight = upperPoints
                .map { stroke.normalizedXRatio(of: $0) }
                .min() ?? 0
            let lowerReachesLeft = lowerBodyPoints.contains {
                stroke.normalizedXRatio(of: $0) <= 0.20
            }
            let lowerReturnsRight = lowerBodyPoints.contains {
                stroke.normalizedXRatio(of: $0) >= 0.75
            }
            let rightSideSpan = InkBounds.enclosing(rightSidePoints.map { point in
                InkPoint(x: point.x, y: point.y, timeOffset: nil)
            }).height

            return stroke.pointCount >= 8
                && stroke.straightness <= 0.62
                && stroke.horizontalDirectionChangeCount >= 1
                && upperStaysRight >= 0.52
                && lowerReachesLeft
                && lowerReturnsRight
                && rightSideSpan >= stroke.bounds.height * 0.70
        }

        guard features.strokeCount == 2,
              let stem = features.strokes
                .filter({ $0.isLooseVertical })
                .max(by: { $0.bounds.height < $1.bounds.height }),
              let body = features.strokes
                .filter({ $0 != stem })
                .max(by: { $0.pathLength < $1.pathLength }) else {
            return false
        }

        let width = max(features.bounds.width, 1)
        let height = max(features.bounds.height, 1)
        let stemCenterX = (stem.bounds.recognitionMidX - features.bounds.minX) / width
        let bodyStartsBelowAscender = body.bounds.minY >= features.bounds.minY + height * 0.22
        let bodyReachesLeft = body.bounds.minX <= features.bounds.minX + width * 0.25
        let bodyReturnsToStem = body.bounds.maxX >= stem.bounds.recognitionMidX - width * 0.20

        return stemCenterX >= 0.62
            && stem.bounds.height >= height * 0.78
            && body.pointCount >= 6
            && body.straightness <= 0.74
            && bodyStartsBelowAscender
            && bodyReachesLeft
            && bodyReturnsToStem
    }

    private func isDigitTwoLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first,
              stroke.pointCount >= 7,
              stroke.bounds.width >= 8,
              stroke.bounds.height >= 12,
              stroke.aspectRatio >= 0.35,
              stroke.aspectRatio <= 1.55,
              stroke.straightness >= 0.24,
              stroke.straightness <= 0.86 else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)
        let upperRightIndex = stroke.points.firstIndex { point in
            stroke.normalizedXRatio(of: point) >= 0.70
                && stroke.normalizedYRatio(of: point) <= 0.42
        }
        let lowerLeftIndex = upperRightIndex.flatMap { upperIndex in
            stroke.points.indices.dropFirst(upperIndex + 1).first { index in
                stroke.normalizedXRatio(of: stroke.points[index]) <= 0.35
                    && stroke.normalizedYRatio(of: stroke.points[index]) >= 0.62
            }
        }
        let finishesBaseline = lowerLeftIndex.map { lowerIndex in
            stroke.points.indices.dropFirst(lowerIndex + 1).contains { index in
                stroke.normalizedXRatio(of: stroke.points[index]) >= 0.70
                    && stroke.normalizedYRatio(of: stroke.points[index]) >= 0.76
            }
        } ?? false

        return startX <= 0.58
            && startY <= 0.35
            && endX >= 0.62
            && endY >= 0.72
            && upperRightIndex != nil
            && lowerLeftIndex != nil
            && finishesBaseline
            && !stroke.hasVerticalTailAndLoopReturn
    }

    private func isAlteredLLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.bounds.height >= 18
            && stroke.bounds.width <= max(5, stroke.bounds.height * 0.25)
            && stroke.straightness >= 0.70
            && abs(abs(stroke.angleDegrees) - 90) <= 24
    }

    private func isAlteredTLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount >= 2 else {
            return false
        }

        return features.hasLooseVerticalStroke
            && features.looseHorizontalStrokeCount >= 1
            && features.bounds.width >= 8
            && features.bounds.height >= 12
            && features.aspectRatio >= 0.25
            && features.aspectRatio <= 1.25
    }

    private func heuristicCandidates(for cluster: InkCluster) -> [GlyphCandidate] {
        let features = RootGlyphFeatures(cluster: cluster)
        var candidates = accidentalCandidates(features)
        candidates += qualityAndExtensionCandidates(features, sourceStrokes: cluster.strokes)

        if isConstructedRootALike(features) {
            candidates.append(heuristicCandidate("A", confidence: 0.998))
        }

        switch features.strokeCount {
        case 1:
            candidates += oneStrokeRootCandidates(features)
        case 2:
            candidates += twoStrokeRootCandidates(features)
        case 3:
            candidates += threeStrokeRootCandidates(features)
        case 4:
            candidates += fourStrokeRootCandidates(features)
        default:
            break
        }

        return candidates
    }

    private func qualityAndExtensionCandidates(
        _ features: RootGlyphFeatures,
        sourceStrokes: [InkStroke]
    ) -> [GlyphCandidate] {
        var candidates: [GlyphCandidate] = []

        if isDashMinorLike(features) {
            candidates.append(heuristicCandidate("-", confidence: 0.995))
        }

        if isMinorMLike(features) {
            candidates.append(heuristicCandidate("m", confidence: 0.99))
        }

        if isDiminishedCircleLike(features) {
            let confidence = isOpenDescendingFlatLoopLike(features) ? 0.965 : 0.9995
            candidates.append(heuristicCandidate("°", confidence: confidence))
        }

        if isPlusLike(features) {
            candidates.append(heuristicCandidate("+", confidence: 0.999))
        }

        let isMajorTriangle = isTriangleMajorLike(features, sourceStrokes: sourceStrokes)
        // The complete pair's positive triangle geometry owns the quality.
        // A retraced triangle base can look loop-like in isolation, with the
        // other leg satisfying the slash heuristic. Do not give that same pair
        // an equally strong half-diminished heuristic and break the tie by text.
        if !isMajorTriangle, isHalfDiminishedLike(features, sourceStrokes: sourceStrokes) {
            candidates.append(heuristicCandidate("ø", confidence: 0.999))
        }

        if isMajorTriangle {
            candidates.append(heuristicCandidate("△", confidence: 0.999))
        }

        if isChordRepeatDotLike(features) {
            let confidence = isOpenDescendingFlatLoopLike(features) ? 0.955 : 0.997
            candidates.append(heuristicCandidate("•", confidence: confidence))
        }

        if isSixLike(features) {
            candidates.append(heuristicCandidate("6", confidence: 0.995))
        }

        if isSevenLike(features) {
            candidates.append(heuristicCandidate("7", confidence: 0.985))
        }

        if isNineLike(features) {
            candidates.append(heuristicCandidate("9", confidence: 0.999))
        } else if isOpenHandwrittenNineLike(features) {
            candidates.append(heuristicCandidate("9", confidence: 0.997))
        } else if isCompactAlteredNineLike(features) {
            candidates.append(heuristicCandidate("9", confidence: 0.55))
        }

        if isHandwrittenSuspendedSLike(features) {
            candidates.append(heuristicCandidate("s", confidence: 0.55))
        }

        if isHandwrittenSuspendedULike(features) {
            candidates.append(heuristicCandidate("u", confidence: 0.55))
        }

        if isSlashSeparatorLike(features) {
            candidates.append(heuristicCandidate("/", confidence: 0.72))
        }

        if isOneLike(features) {
            candidates.append(heuristicCandidate("1", confidence: 0.996))
        }

        if isThreeLike(features) {
            candidates.append(heuristicCandidate("3", confidence: 0.997))
        }

        if let fiveConfidence = fiveLikeConfidence(features) {
            candidates.append(heuristicCandidate("5", confidence: fiveConfidence))
        }

        return candidates
    }

    private func isDashMinorLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let standardDash = stroke.bounds.width >= 5
            && stroke.aspectRatio >= 1.80
            && stroke.straightness >= 0.55
            && abs(stroke.angleDegrees) <= 35
        let compactDash = stroke.pointCount >= 3
            && stroke.pointCount <= 7
            && stroke.bounds.width >= 4
            && stroke.bounds.height <= max(2.5, stroke.bounds.width * 0.30)
            && stroke.aspectRatio >= 2.20
            && stroke.straightness >= 0.30
            && abs(stroke.angleDegrees) <= 32
        let slantedCompactDash = stroke.pointCount >= 3
            && stroke.pointCount <= 9
            && stroke.bounds.width >= 6
            && stroke.bounds.height <= max(7, stroke.bounds.width * 0.70)
            && stroke.aspectRatio >= 1.35
            && stroke.straightness >= 0.40
            && abs(stroke.angleDegrees) <= 42
        let ultraCompactDash = stroke.pointCount >= 2
            && stroke.pointCount <= 3
            && stroke.bounds.width >= 1.2
            && stroke.bounds.height <= 2.2
            && stroke.aspectRatio >= 1.10
            && stroke.straightness >= 0.85
            && abs(stroke.angleDegrees) <= 42

        return standardDash || compactDash || slantedCompactDash || ultraCompactDash
    }

    private func isMinorMLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 12
            && stroke.bounds.width >= 12
            && stroke.bounds.height >= 8
            && stroke.aspectRatio >= 0.70
            && stroke.aspectRatio <= 2.25
            && stroke.straightness <= 0.56
            && abs(stroke.angleDegrees) <= 55
            && !stroke.hasEarlyTopHorizontalRun
    }

    private func isTriangleMajorLike(_ features: RootGlyphFeatures, sourceStrokes: [InkStroke]) -> Bool {
        if sourceStrokes.count == 2 {
            return InkSplitMajorTriangleGeometry.matches(sourceStrokes[0], sourceStrokes[1])
        }

        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        if hasBroadTriangularOutline(stroke) {
            return true
        }

        let compactClosedTriangle = stroke.pointCount >= 4
            && stroke.endpointClosureRatio <= 0.18
            && hasClosedTriangleBase(stroke)
        let handwrittenTriangle = stroke.pointCount >= 14
            && stroke.straightness <= 0.32
            && stroke.angleDegrees >= 60
            && stroke.angleDegrees <= 135
            && stroke.hasLowerBodyThenUpperPeakReturn
            && stroke.normalizedXRatio(of: stroke.endPoint) <= 0.58
            && stroke.normalizedYRatio(of: stroke.endPoint) >= 0.55

        return stroke.bounds.width >= 7
            && stroke.bounds.height >= 11
            && stroke.bounds.height <= 26
            && stroke.aspectRatio >= 0.40
            && stroke.aspectRatio <= 1.10
            && !stroke.hasEarlyTopHorizontalRun
            && (compactClosedTriangle || handwrittenTriangle)
    }

    /// Closure alone cannot separate a major triangle from a diminished
    /// circle. A triangle also has a broad, approximately straight lower base
    /// and an upper apex. Check that structure at the actual written scale.
    private func hasClosedTriangleBase(_ stroke: RootStrokeFeatures) -> Bool {
        let lowerPoints = stroke.points.filter { stroke.normalizedYRatio(of: $0) >= 0.70 }
        guard let left = lowerPoints.min(by: { $0.x < $1.x }),
              let right = lowerPoints.max(by: { $0.x < $1.x }),
              right.x - left.x >= stroke.bounds.width * 0.65,
              abs(right.y - left.y) <= stroke.bounds.height * 0.30 else {
            return false
        }
        let slope = (right.y - left.y) / (right.x - left.x)
        let hasStraightBase = lowerPoints.allSatisfy { point in
            abs(point.y - (left.y + (point.x - left.x) * slope)) <= stroke.bounds.height * 0.10
        }
        let upperPoints = stroke.points.filter { stroke.normalizedYRatio(of: $0) <= 0.10 }
        guard !upperPoints.isEmpty else { return false }
        let apexX = upperPoints.map { stroke.normalizedXRatio(of: $0) }.reduce(0, +)
            / Double(upperPoints.count)
        return hasStraightBase && apexX >= 0.18 && apexX <= 0.82
    }

    /// A retraced, wide triangle may start partway down its left edge and
    /// finish near that edge instead of closing at its first point. Require
    /// all three drawn sides, not an endpoint/direction convention or a
    /// widened aspect-ratio shortcut that also admits small round dots.
    private func hasBroadTriangularOutline(_ stroke: RootStrokeFeatures) -> Bool {
        guard stroke.pointCount >= 8,
              stroke.bounds.width >= 7,
              stroke.bounds.height >= 8,
              stroke.bounds.height <= 30,
              stroke.aspectRatio >= 0.55,
              stroke.aspectRatio <= 1.80 else {
            return false
        }
        let lowerPoints = stroke.points.filter { stroke.normalizedYRatio(of: $0) >= 0.60 }
        guard let left = lowerPoints.min(by: { $0.x < $1.x }),
              let right = lowerPoints.max(by: { $0.x < $1.x }),
              let apex = stroke.points.min(by: { $0.y < $1.y }),
              right.x - left.x >= stroke.bounds.width * 0.80,
              abs(left.y - right.y) <= stroke.bounds.height * 0.30,
              stroke.normalizedXRatio(of: apex) >= 0.20,
              stroke.normalizedXRatio(of: apex) <= 0.80,
              normalizedClosedLoopArea(stroke) >= 0.22 else {
            return false
        }
        let edges = [(left, apex), (apex, right), (right, left)]
        let tolerance = max(stroke.bounds.width, stroke.bounds.height) * 0.12
        var hasInteriorPoint = [Bool](repeating: false, count: edges.count)
        for point in stroke.points {
            var nearestDistance = Double.infinity
            for (index, edge) in edges.enumerated() {
                let dx = edge.1.x - edge.0.x
                let dy = edge.1.y - edge.0.y
                let lengthSquared = dx * dx + dy * dy
                guard lengthSquared > 0 else { return false }
                let projection = ((point.x - edge.0.x) * dx + (point.y - edge.0.y) * dy) / lengthSquared
                let boundedProjection = min(1, max(0, projection))
                let distance = hypot(
                    point.x - edge.0.x - boundedProjection * dx,
                    point.y - edge.0.y - boundedProjection * dy
                )
                nearestDistance = min(nearestDistance, distance)
                if projection >= 0.25, projection <= 0.75, distance <= tolerance {
                    hasInteriorPoint[index] = true
                }
            }
            guard nearestDistance <= tolerance else { return false }
        }
        return hasInteriorPoint.allSatisfy { $0 }
    }

    private func normalizedClosedLoopArea(_ stroke: RootStrokeFeatures) -> Double {
        guard let first = stroke.points.first else { return 0 }
        var previous = first
        var doubledArea = 0.0
        for next in stroke.points.dropFirst() + [first] {
            doubledArea += stroke.normalizedXRatio(of: previous) * stroke.normalizedYRatio(of: next)
                - stroke.normalizedXRatio(of: next) * stroke.normalizedYRatio(of: previous)
            previous = next
        }
        return abs(doubledArea) / 2
    }

    private func isDiminishedCircleLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return isDiminishedCircleStroke(stroke)
    }

    private func isChordRepeatDotLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 2
            && stroke.bounds.width >= 2
            && stroke.bounds.width <= 18
            && stroke.bounds.height >= 2
            && stroke.bounds.height <= 18
            && stroke.aspectRatio >= 0.35
            && stroke.aspectRatio <= 1.85
            && stroke.endpointClosureRatio <= 0.90
            && !stroke.hasEarlyTopHorizontalRun
            && !hasBroadTriangularOutline(stroke)
    }

    private func isHalfDiminishedLike(
        _ features: RootGlyphFeatures,
        sourceStrokes: [InkStroke]
    ) -> Bool {
        guard features.strokeCount == 2,
              let circleIndex = features.strokes.firstIndex(where: isDiminishedCircleStroke(_:)) else {
            return false
        }

        let slashIndex = 1 - circleIndex
        guard isHalfDiminishedSlashStroke(features.strokes[slashIndex]),
              sourceStrokes[slashIndex].crossesDiminishedLoop(features.strokes[circleIndex].bounds) else {
            return false
        }

        return features.bounds.width <= 26
            && features.bounds.height <= 26
            && features.aspectRatio >= 0.45
            && features.aspectRatio <= 1.80
    }

    private func isPlusLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 2,
              let verticalStroke = features.strokes.first(where: \.isLooseVertical),
              let horizontalStroke = features.strokes.first(where: \.isLooseHorizontal) else {
            return false
        }

        let verticalCenterX = verticalStroke.bounds.recognitionMidX
        let horizontalCenterY = horizontalStroke.bounds.recognitionMidY
        let crossesHorizontalStroke = horizontalStroke.bounds.minX - 2 <= verticalCenterX
            && verticalCenterX <= horizontalStroke.bounds.maxX + 2
        let crossesVerticalStroke = verticalStroke.bounds.minY - 2 <= horizontalCenterY
            && horizontalCenterY <= verticalStroke.bounds.maxY + 2

        return features.bounds.width >= 7
            && features.bounds.width <= 28
            && features.bounds.height >= 7
            && features.bounds.height <= 30
            && features.aspectRatio >= 0.35
            && features.aspectRatio <= 1.90
            && crossesHorizontalStroke
            && crossesVerticalStroke
    }

    private func isDiminishedCircleStroke(_ stroke: RootStrokeFeatures) -> Bool {
        let compactLoop = stroke.bounds.width >= 4
            && stroke.bounds.width <= 17
            && stroke.bounds.height >= 4
            && stroke.bounds.height <= 20
        // The retained circle becomes 21 x 24 points in a sequential row,
        // exceeding the old compact-only limits. A larger loop needs explicit
        // bounded closure and round enclosed area, and cannot have a triangle's
        // straight base. This is not a general relaxation of degree evidence.
        let largerRoundLoop = stroke.pointCount >= 12
            && stroke.bounds.width >= 4
            && stroke.bounds.width <= 32
            && stroke.bounds.height >= 4
            && stroke.bounds.height <= 36
            && stroke.endpointClosureRatio <= 0.35
            && normalizedClosedLoopArea(stroke) >= 0.60
            && !hasClosedTriangleBase(stroke)
        let roundEnough = stroke.aspectRatio >= 0.42
            && stroke.aspectRatio <= 1.55
        let loopedPath = stroke.pointCount >= 8
            && stroke.straightness <= 0.26
            && stroke.endpointClosureRatio <= 0.82
        let tinyLooseCircle = stroke.bounds.width <= 10
            && stroke.bounds.height <= 8
            && stroke.endpointClosureRatio <= 0.62
        let startsLikeWrittenCircle = stroke.normalizedYRatio(of: stroke.startPoint) <= 0.42
            || stroke.endpointClosureRatio <= 0.45
            || tinyLooseCircle
        let looksLikeTriangleReturn = stroke.hasLowerBodyThenUpperPeakReturn
            && stroke.angleDegrees >= 55
            && stroke.angleDegrees <= 130
            && stroke.normalizedXRatio(of: stroke.endPoint) <= 0.62
            && stroke.normalizedYRatio(of: stroke.endPoint) >= 0.55

        return (compactLoop || largerRoundLoop)
            && roundEnough
            && loopedPath
            && startsLikeWrittenCircle
            && !looksLikeTriangleReturn
            && !hasBroadTriangularOutline(stroke)
            // A closed round loop can start along its upper arc. That arc is
            // not a digit's open top shelf; the bounded area/closure check is
            // independent of pen start and direction.
            && (!stroke.hasEarlyTopHorizontalRun || largerRoundLoop)
    }

    private func isHalfDiminishedSlashStroke(_ stroke: RootStrokeFeatures) -> Bool {
        let diagonalAngle = stroke.diagonalAngleMagnitude

        return stroke.bounds.width >= 4
            && stroke.bounds.height >= 4
            && stroke.straightness >= 0.54
            && stroke.aspectRatio >= 0.35
            && stroke.aspectRatio <= 2.60
            && diagonalAngle >= 20
            && diagonalAngle <= 80
            && (!stroke.hasEarlyTopHorizontalRun || abs(stroke.angleDegrees) >= 100)
    }

    private func isSixLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startsNearTop = stroke.startPoint.y <= stroke.bounds.minY + stroke.bounds.height * 0.35
        let reachesLowerBody = stroke.points.contains { point in
            point.y >= stroke.bounds.minY + stroke.bounds.height * 0.70
        }
        let hasLoopTurn = stroke.horizontalDirectionChangeCount >= 1
        let startXRatio = stroke.normalizedXRatio(of: stroke.startPoint)
        let upperRightReach = stroke.normalizedMaxX(aboveYRatio: 0.45) >= 0.85
        let lowerMinX = stroke.normalizedMinX(belowYRatio: 0.55)
        let lowerMaxX = stroke.normalizedMaxX(belowYRatio: 0.55)
        let lowerWideLoop = lowerMinX <= 0.12
            && lowerMaxX >= 0.80
            && lowerMaxX - lowerMinX >= 0.68
        let hasSixLoopShape = upperRightReach || (lowerWideLoop && startXRatio >= 0.12)

        return stroke.pointCount >= 10
            && stroke.bounds.width >= 7
            && stroke.bounds.height >= 17
            && stroke.bounds.height <= 24
            && stroke.aspectRatio >= 0.35
            && stroke.aspectRatio <= 1.20
            && stroke.straightness >= 0.10
            && stroke.straightness <= 0.65
            && stroke.angleDegrees >= 58
            && stroke.angleDegrees <= 115
            && startsNearTop
            && reachesLowerBody
            && hasLoopTurn
            && hasSixLoopShape
            && !stroke.hasEarlyTopHorizontalRun
    }

    private func isSevenLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let standardSeven = stroke.pointCount >= 7
            && stroke.bounds.width >= 5
            && stroke.bounds.height >= 8
            && stroke.aspectRatio >= 0.25
            && stroke.aspectRatio <= 1.65
            && stroke.endPoint.y >= stroke.startPoint.y + stroke.bounds.height * 0.25
            && stroke.hasEarlyTopHorizontalRun
        let compactSeven = stroke.pointCount >= 5
            && stroke.bounds.width >= 5
            && stroke.bounds.height <= 18
            && stroke.aspectRatio >= 0.55
            && stroke.aspectRatio <= 1.65
            && stroke.endPoint.y >= stroke.startPoint.y + stroke.bounds.height * 0.45
            && stroke.hasEarlyTopHorizontalRun
            && (stroke.bounds.height >= 6.5 || hasSmallSevenShape(stroke))

        return standardSeven || compactSeven
    }

    private func hasSmallSevenShape(_ stroke: RootStrokeFeatures) -> Bool {
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        // A small raised 7 still travels left to right across the top and
        // bends back from that corner into its descending tail.
        return stroke.pointCount >= 7
            && stroke.bounds.height >= 5.5
            && stroke.aspectRatio >= 0.9
            && stroke.normalizedXRatio(of: stroke.startPoint) <= 0.28
            && stroke.normalizedYRatio(of: stroke.startPoint) <= 0.24
            && endX >= 0.60
            && stroke.normalizedYRatio(of: stroke.endPoint) >= 0.88
            && stroke.points.contains { point in
                stroke.normalizedXRatio(of: point) >= max(0.94, endX + 0.06)
                    && stroke.normalizedYRatio(of: point) <= 0.40
            }
    }

    private func isNineLike(_ features: RootGlyphFeatures) -> Bool {
        if isTwoStrokeNineLike(features) {
            return true
        }

        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let upperLoopBounds = stroke.upperLoopBounds
        let hasUpperLoopBody = upperLoopBounds.width >= 3.5
            && upperLoopBounds.height >= max(4, stroke.bounds.height * 0.22)
        let startsNearTop = stroke.startPoint.y <= stroke.bounds.minY + stroke.bounds.height * 0.35
        let descendsIntoTail = stroke.endPoint.y >= stroke.bounds.minY + stroke.bounds.height * 0.62
        let compactTopCurl = stroke.aspectRatio <= 0.38
            && upperLoopBounds.height >= max(5, stroke.bounds.height * 0.25)
            && stroke.leftCurlDepthFromStart >= max(1.5, upperLoopBounds.width * 0.25)
        let closesUpperLoopBeforeTail = stroke.hasClosedUpperLoopBeforeDescendingTail
        let hasNineTurn = !stroke.hasEarlyTopHorizontalRun
            || stroke.hasLowerThenUpperReturn
            || compactTopCurl
            || closesUpperLoopBeforeTail

        return stroke.pointCount >= 10
            && stroke.bounds.height >= 12
            && stroke.aspectRatio >= 0.12
            && stroke.aspectRatio <= 0.85
            && stroke.straightness >= 0.28
            && stroke.straightness <= 0.72
            && startsNearTop
            && descendsIntoTail
            && hasUpperLoopBody
            && (stroke.hasUpperReturnAfterMidpoint || closesUpperLoopBeforeTail)
            // The narrow fallback is useful for a loose curl, but a completed
            // upper loop with a separate right-side tail supplies stronger
            // evidence. Do not reject that construction at the arbitrary
            // 0.60 edge (the current device 9 is 0.600725). The loop detector
            // still has its own bounded aspect and return/tail geometry.
            && (stroke.aspectRatio <= 0.60 || closesUpperLoopBeforeTail)
            && hasNineTurn
    }

    private func isTwoStrokeNineLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 2 else {
            return false
        }

        let orderedStrokes = features.strokes.sorted { lhs, rhs in
            lhs.bounds.minX < rhs.bounds.minX
        }
        let loopStroke = orderedStrokes[0]
        let tailStroke = orderedStrokes[1]
        let horizontalGap = loopStroke.bounds.horizontalGap(to: tailStroke.bounds)
        let verticalOverlap = loopStroke.bounds.verticalOverlap(with: tailStroke.bounds)
        let referenceHeight = max(min(loopStroke.bounds.height, tailStroke.bounds.height), 1)

        return loopStroke.isCompactNineLoopFragment
            && tailStroke.isCompactNineTailFragment
            && tailStroke.bounds.recognitionMidX > loopStroke.bounds.recognitionMidX
            && horizontalGap <= 22
            && verticalOverlap >= referenceHeight * 0.18
            && features.bounds.width <= 38
            && features.bounds.height <= 44
            && features.aspectRatio >= 0.35
            && features.aspectRatio <= 1.40
    }

    private func isOpenHandwrittenNineLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 16
            && stroke.bounds.height >= 14
            && stroke.aspectRatio >= 0.18
            && stroke.aspectRatio <= 0.95
            && stroke.straightness <= 0.45
            && stroke.normalizedYRatio(of: stroke.startPoint) >= 0.06
            && stroke.endPoint.y >= stroke.bounds.minY + stroke.bounds.height * 0.70
            && stroke.hasLowerThenUpperReturn
            && stroke.hasUpperReturnAfterMidpoint
            && stroke.normalizedMaxX(aboveYRatio: 0.45) >= 0.45
            && stroke.hasVerticalTailAndLoopReturn
    }

    private func isCompactAlteredNineLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 10
            && stroke.bounds.width >= 4.5
            && stroke.bounds.width <= 15
            && stroke.bounds.height >= 10
            && stroke.bounds.height <= 30
            && stroke.aspectRatio >= 0.22
            && stroke.aspectRatio <= 1.05
            && stroke.endPoint.y >= stroke.bounds.minY + stroke.bounds.height * 0.52
            && (stroke.horizontalDirectionChangeCount >= 1 || stroke.straightness <= 0.68)
            && !stroke.hasEarlyTopHorizontalRun
    }

    private func isOneLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let standardOne = stroke.pointCount >= 4
            && stroke.bounds.height >= 8
            && stroke.bounds.width <= max(6, stroke.bounds.height * 0.35)
            && stroke.straightness >= 0.60
            && abs(abs(stroke.angleDegrees) - 90) <= 28
        let compactSuffixOne = stroke.pointCount >= 3
            && stroke.bounds.height >= 4
            && stroke.bounds.width <= max(4, stroke.bounds.height * 0.55)
            && stroke.straightness >= 0.72
            && stroke.angleDegrees >= 55
            && stroke.angleDegrees <= 115

        return standardOne || compactSuffixOne
    }

    private func isSlashSeparatorLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let diagonalAngle = stroke.diagonalAngleMagnitude
        let dx = stroke.endPoint.x - stroke.startPoint.x
        let dy = stroke.endPoint.y - stroke.startPoint.y

        return stroke.bounds.width >= 4
            && stroke.bounds.height >= 8
            && stroke.aspectRatio >= 0.18
            && stroke.aspectRatio <= 0.82
            && stroke.straightness >= 0.38
            && dx * dy < 0
            && diagonalAngle >= 30
            && diagonalAngle <= 84
            && (!stroke.hasEarlyTopHorizontalRun || stroke.straightness >= 0.70 || abs(stroke.angleDegrees) >= 100)
    }

    private func isHandwrittenSuspendedSLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)
        let descendsThroughBody = endY >= 0.58
            && stroke.endPoint.y >= stroke.startPoint.y + stroke.bounds.height * 0.45
        let curvesBackLeft = endX <= startX - 0.12
            || stroke.normalizedMinX(belowYRatio: 0.45) <= startX - 0.16
        let narrowTrailingS = stroke.aspectRatio <= 0.78
            && stroke.straightness >= 0.42
            && abs(abs(stroke.angleDegrees) - 90) <= 36
        let rootSizedOpenC = startX >= 0.82
            && endX >= 0.82
            && stroke.hasLeftThenRightHook
            && stroke.straightness <= 0.65

        return stroke.pointCount >= 8
            && stroke.bounds.width >= 4
            && stroke.bounds.width <= 22
            && stroke.bounds.height >= 14
            && stroke.bounds.height <= 30
            && stroke.aspectRatio >= 0.18
            && stroke.aspectRatio <= 1.05
            && stroke.straightness >= 0.20
            && stroke.straightness <= 0.86
            && startY <= 0.35
            && descendsThroughBody
            && (!stroke.hasEarlyTopHorizontalRun || narrowTrailingS)
            && !rootSizedOpenC
            && (curvesBackLeft || narrowTrailingS)
    }

    private func isHandwrittenSuspendedULike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)
        let reachesLowerBody = stroke.normalizedMaxY >= 0.82
        let movesLeftToRight = endX >= startX + 0.42
        let shallowCup = stroke.angleDegrees >= 12
            && stroke.angleDegrees <= 58
            && stroke.straightness <= 0.58

        return stroke.pointCount >= 12
            && stroke.bounds.width >= 8
            && stroke.bounds.width <= 22
            && stroke.bounds.height >= 8
            && stroke.bounds.height <= 22
            && stroke.aspectRatio >= 0.55
            && stroke.aspectRatio <= 1.75
            && startX <= 0.35
            && startY <= 0.60
            && endX >= 0.62
            && endY >= 0.55
            && reachesLowerBody
            && movesLeftToRight
            && shallowCup
            && !stroke.hasEarlyTopHorizontalRun
    }

    private func isThreeLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 12
            && stroke.bounds.width >= 8
            && stroke.bounds.height >= 12
            && stroke.bounds.height <= 28
            && stroke.aspectRatio >= 0.42
            && stroke.aspectRatio <= 1.35
            && stroke.straightness >= 0.22
            && stroke.straightness <= 0.62
            && stroke.angleDegrees >= 35
            && stroke.angleDegrees <= 110
            && (stroke.horizontalDirectionChangeCount >= 2
                || stroke.hasEarlyTopHorizontalRun
                || stroke.hasRelaxedTopShelfForThree)
    }

    private func fiveLikeConfidence(_ features: RootGlyphFeatures) -> Double? {
        if features.strokeCount >= 2 && features.strokeCount <= 4 {
            // A compact handwritten 5 is often made as a tiny top shelf plus a
            // separate curved body. Keep the broader threshold everywhere else,
            // but accept the shorter shelf when the clusterer has already proven
            // that the glyph belongs to an explicit parenthesized alteration.
            let minimumTopShelfWidth = features.hasParenthesizedAlterationEvidence ? 4.0 : 5.0
            let hasTopShelf = features.strokes.contains { stroke in
                stroke.bounds.width >= minimumTopShelfWidth
                    && stroke.bounds.height <= max(6, stroke.bounds.width * 0.75)
                    && abs(stroke.angleDegrees) <= 45
            }
            let hasLowerBody = features.strokes.contains { stroke in
                stroke.bounds.height >= 8
                    && stroke.endPoint.y >= stroke.bounds.minY + stroke.bounds.height * 0.50
                    && (stroke.horizontalDirectionChangeCount >= 1 || stroke.straightness <= 0.78)
            }

            if features.bounds.width >= 7
                && features.bounds.width <= 42
                && features.bounds.height >= 10
                && features.bounds.height <= 38
                && features.aspectRatio >= 0.20
                && features.aspectRatio <= 1.70
                && hasTopShelf
                && hasLowerBody {
                return 0.992
            }

            let hasLooseBody = hasLowerBody || features.hasLooseVerticalStroke
            let hasLooseTopCue = hasTopShelf || features.looseHorizontalStrokeCount > 0
            let looksLikeLooseAlterationFive = features.bounds.width >= 7
                && features.bounds.width <= 34
                && features.bounds.height >= 8
                && features.bounds.height <= 40
                && features.aspectRatio >= 0.20
                && features.aspectRatio <= 1.75
                && (hasLooseTopCue && hasLooseBody || features.strokeCount >= 3 && hasLooseBody)

            if looksLikeLooseAlterationFive {
                return 0.62
            }

            return nil
        }

        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return nil
        }

        let looksLikeSingleStrokeFive = stroke.pointCount >= 5
            && stroke.bounds.width >= 4
            && stroke.bounds.width <= 20
            && stroke.bounds.height >= 8
            && stroke.bounds.height <= 34
            && stroke.aspectRatio >= 0.18
            && stroke.aspectRatio <= 1.55
            && stroke.endPoint.y >= stroke.bounds.minY + stroke.bounds.height * 0.55
            && (stroke.hasEarlyTopHorizontalRun || stroke.horizontalDirectionChangeCount >= 1 || stroke.straightness <= 0.72)

        return looksLikeSingleStrokeFive ? 0.62 : nil
    }

    private func isConstructedRootALike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount >= 2,
              features.strokeCount <= 3,
              features.bounds.width >= 12,
              features.bounds.height >= 18,
              features.aspectRatio >= 0.35,
              features.aspectRatio <= 1.25 else {
            return false
        }

        guard let crossbarIndex = features.strokes.indices.first(where: { index in
            isRootACrossbar(features.strokes[index], in: features)
        }) else {
            return false
        }

        let frameStrokes = features.strokes.indices
            .filter { $0 != crossbarIndex }
            .map { features.strokes[$0] }

        if frameStrokes.count == 1 {
            return isSingleStrokeRootAFrame(frameStrokes[0], in: features)
        }

        if frameStrokes.count == 2 {
            return isSplitStrokeRootAFrame(frameStrokes[0], frameStrokes[1], in: features)
        }

        return false
    }

    private func isRootACrossbar(
        _ stroke: RootStrokeFeatures,
        in features: RootGlyphFeatures
    ) -> Bool {
        let centerYRatio = features.normalizedYCenter(of: stroke)
        let widthCoverage = stroke.bounds.width / max(features.bounds.width, 1)
        let centerXRatio = (stroke.bounds.recognitionMidX - features.bounds.minX) / features.bounds.width
        // Only a centered, straight short mark can serve as the second
        // stroke of a root A. Its other stroke must still pass the frame check.
        let compactBar = features.strokeCount == 2
            && (5..<6).contains(stroke.bounds.width)
            && widthCoverage >= 0.30
            && centerXRatio >= 0.32
            && centerXRatio <= 0.68
            && stroke.straightness >= 0.82
            && stroke.aspectRatio >= 1.65
            && abs(stroke.angleDegrees) <= 20

        return (stroke.isLooseHorizontal || compactBar)
            && centerYRatio >= 0.36
            && centerYRatio <= 0.72
            && widthCoverage >= 0.18
            && stroke.bounds.height <= max(5, features.bounds.height * 0.18)
    }

    private func isSingleStrokeRootAFrame(
        _ stroke: RootStrokeFeatures,
        in features: RootGlyphFeatures
    ) -> Bool {
        let lowerMinX = stroke.normalizedMinX(belowYRatio: 0.58)
        let lowerMaxX = stroke.normalizedMaxX(belowYRatio: 0.58)
        let upperPoints = stroke.points.filter { point in
            stroke.normalizedYRatio(of: point) <= 0.28
        }
        let upperApexX = upperPoints
            .map { stroke.normalizedXRatio(of: $0) }
            .reduce(0, +) / Double(max(upperPoints.count, 1))

        return stroke.pointCount >= 8
            && stroke.bounds.height >= features.bounds.height * 0.78
            && stroke.bounds.width >= features.bounds.width * 0.55
            && stroke.straightness <= 0.82
            && lowerMinX <= 0.24
            && lowerMaxX >= 0.72
            && !upperPoints.isEmpty
            && upperApexX >= 0.22
            && upperApexX <= 0.74
    }

    private func isSplitStrokeRootAFrame(
        _ lhs: RootStrokeFeatures,
        _ rhs: RootStrokeFeatures,
        in features: RootGlyphFeatures
    ) -> Bool {
        guard let lhsLeg = rootALegProfile(for: lhs),
              let rhsLeg = rootALegProfile(for: rhs),
              lhsLeg.direction != rhsLeg.direction else {
            return false
        }

        let topBand = features.bounds.minY + features.bounds.height * 0.34
        let bottomBand = features.bounds.minY + features.bounds.height * 0.62
        let apexDistance = abs(lhsLeg.topPoint.x - rhsLeg.topPoint.x)
        let bottomSpan = abs(lhsLeg.bottomPoint.x - rhsLeg.bottomPoint.x)

        return lhs.bounds.verticalOverlap(with: rhs.bounds) >= min(lhs.bounds.height, rhs.bounds.height) * 0.58
            && lhsLeg.topPoint.y <= topBand
            && rhsLeg.topPoint.y <= topBand
            && lhsLeg.bottomPoint.y >= bottomBand
            && rhsLeg.bottomPoint.y >= bottomBand
            && apexDistance <= max(8, features.bounds.width * 0.32)
            && bottomSpan >= max(10, features.bounds.width * 0.48)
    }

    private func rootALegProfile(for stroke: RootStrokeFeatures) -> RootALegProfile? {
        guard stroke.pointCount >= 2,
              stroke.bounds.height >= 14,
              stroke.bounds.width >= 3,
              stroke.aspectRatio >= 0.08,
              stroke.aspectRatio <= 0.82,
              stroke.straightness >= 0.50,
              stroke.diagonalAngleMagnitude >= 30,
              stroke.diagonalAngleMagnitude <= 82,
              let topPoint = stroke.points.min(by: { $0.y < $1.y }),
              let bottomPoint = stroke.points.max(by: { $0.y < $1.y }) else {
            return nil
        }

        let horizontalAdvance = bottomPoint.x - topPoint.x
        guard abs(horizontalAdvance) >= max(2.5, stroke.bounds.height * 0.08) else {
            return nil
        }

        return RootALegProfile(
            direction: horizontalAdvance < 0 ? .downLeft : .downRight,
            topPoint: topPoint,
            bottomPoint: bottomPoint
        )
    }

    private func accidentalCandidates(_ features: RootGlyphFeatures) -> [GlyphCandidate] {
        var candidates: [GlyphCandidate] = []

        if isSharpLike(features) {
            candidates.append(heuristicCandidate("#", confidence: 0.99))
        } else if isCompactAlterationSharpLike(features) {
            candidates.append(heuristicCandidate("#", confidence: 0.72))
        }

        if isOpenSingleStrokeFlatLoopLike(features) {
            candidates.append(heuristicCandidate("b", confidence: 0.9996))
        } else if isFlatLike(features) {
            candidates.append(heuristicCandidate("b", confidence: 0.98))
        } else if isSplitAlterationFlatLike(features) {
            candidates.append(heuristicCandidate("b", confidence: 0.46))
        }

        return candidates
    }

    private func isSharpLike(_ features: RootGlyphFeatures) -> Bool {
        features.strokeCount >= 4
            && features.strokeCount <= 6
            && features.looseVerticalStrokeCount >= 2
            && features.looseHorizontalStrokeCount >= 1
            && features.aspectRatio >= 0.35
            && features.aspectRatio <= 1.20
    }

    private func isCompactAlterationSharpLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount >= 4 && features.strokeCount <= 5,
              features.bounds.width >= 10,
              features.bounds.width <= 30,
              features.bounds.height >= 10,
              features.bounds.height <= 30,
              features.aspectRatio >= 0.40,
              features.aspectRatio <= 1.85 else {
            return false
        }

        return features.looseVerticalStrokeCount >= 1
            && features.looseHorizontalStrokeCount >= 1
    }

    private func isFlatLike(_ features: RootGlyphFeatures) -> Bool {
        if isTwoStrokeCompactFlatLike(features) {
            return true
        }

        if features.strokeCount == 1,
           let stroke = features.strokes.first,
           stroke.pointCount >= 12,
           stroke.bounds.height >= 10,
           stroke.bounds.height <= 33,
           stroke.bounds.width <= 22,
           stroke.aspectRatio >= 0.40,
           stroke.aspectRatio <= 1.05,
           stroke.straightness >= 0.05,
           stroke.straightness <= 0.62,
           abs(stroke.angleDegrees) >= 35,
           abs(stroke.angleDegrees) <= 115,
           (stroke.aspectRatio <= 0.98 || abs(stroke.angleDegrees) >= 55),
           !stroke.hasEarlyTopHorizontalRun {
            return true
        }

        if features.strokeCount == 1,
           let stroke = features.strokes.first,
           stroke.pointCount >= 7,
           stroke.bounds.width <= 12,
           stroke.bounds.height >= 8,
           stroke.aspectRatio >= 0.35,
           stroke.aspectRatio <= 1.20,
           stroke.straightness >= 0.22,
           stroke.straightness <= 0.84,
           abs(stroke.angleDegrees) >= 35,
           abs(stroke.angleDegrees) <= 115,
           !stroke.hasEarlyTopHorizontalRun {
            return true
        }

        if features.strokeCount == 1,
           let stroke = features.strokes.first,
           stroke.pointCount >= 12,
           stroke.bounds.width <= 20,
           stroke.bounds.height >= 10,
           stroke.bounds.height <= 24,
           stroke.aspectRatio >= 0.55,
           stroke.aspectRatio <= 1.35,
           stroke.straightness <= 0.45,
           abs(stroke.angleDegrees) >= 25,
           abs(stroke.angleDegrees) <= 120,
           !stroke.hasEarlyTopHorizontalRun {
            return true
        }

        if features.strokeCount == 2,
           features.hasLooseVerticalStroke,
           let curvedStroke = features.strokes
            .filter({ !$0.isLooseVertical })
            .max(by: { $0.pathLength < $1.pathLength }),
           curvedStroke.pointCount >= 8,
           curvedStroke.straightness <= 0.45,
           (features.bounds.width * features.bounds.height <= 430
                || features.bounds.width <= 14
                || features.aspectRatio <= 0.55),
           features.aspectRatio >= 0.45,
           features.aspectRatio <= 1.35 {
            return true
        }

        return false
    }

    private func isOpenSingleStrokeFlatLoopLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)
        let looksLikeTriangleReturn = stroke.hasLowerBodyThenUpperPeakReturn
            && stroke.angleDegrees >= 55
            && stroke.angleDegrees <= 130
            && stroke.normalizedXRatio(of: stroke.endPoint) <= 0.62
            && stroke.normalizedYRatio(of: stroke.endPoint) >= 0.55

        return stroke.pointCount >= 12
            && stroke.bounds.width >= 6
            && stroke.bounds.width <= 18
            && stroke.bounds.height >= 14
            && stroke.bounds.height <= 30
            && stroke.aspectRatio >= 0.35
            && stroke.aspectRatio <= 1.05
            && stroke.straightness >= 0.08
            && stroke.straightness <= 0.36
            && stroke.angleDegrees >= 55
            && stroke.angleDegrees <= 115
            && stroke.endpointClosureRatio >= 0.30
            && stroke.endpointClosureRatio <= 0.82
            && startY <= 0.35
            && endY >= 0.42
            && stroke.horizontalDirectionChangeCount >= 1
            && !stroke.hasEarlyTopHorizontalRun
            && !looksLikeTriangleReturn
    }

    private func isOpenDescendingFlatLoopLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first,
              isFlatLike(features) else {
            return false
        }

        let startY = stroke.normalizedYRatio(of: stroke.startPoint)
        let endY = stroke.normalizedYRatio(of: stroke.endPoint)

        return startY <= 0.35
            && endY >= 0.42
            && endY - startY >= 0.22
            && stroke.endpointClosureRatio >= 0.30
    }

    private func isSplitAlterationFlatLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount >= 2 && features.strokeCount <= 4,
              features.bounds.width >= 8,
              features.bounds.width <= 40,
              features.bounds.height >= 12,
              features.bounds.height <= 44,
              features.aspectRatio >= 0.24,
              features.aspectRatio <= 1.75 else {
            return false
        }

        let orderedStrokes = features.strokes.sorted { lhs, rhs in
            lhs.bounds.minX < rhs.bounds.minX
        }
        let hasStemLikeStroke = orderedStrokes.contains { stroke in
            stroke.isCompactFlatStemFragment || stroke.isLooseVertical
        }
        let hasBodyLikeStroke = orderedStrokes.contains { stroke in
            stroke.isCompactFlatBodyFragment
                || stroke.horizontalDirectionChangeCount >= 1
                || stroke.straightness <= 0.58
        }
        let hasRightBodyMass = orderedStrokes.contains { stroke in
            stroke.bounds.recognitionMidX >= features.bounds.recognitionMidX
                && stroke.bounds.height >= 6
                && stroke.bounds.width >= 4
        }

        return hasStemLikeStroke && hasBodyLikeStroke && hasRightBodyMass
    }

    private func isTwoStrokeCompactFlatLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 2 else {
            return false
        }

        let orderedStrokes = features.strokes.sorted { lhs, rhs in
            lhs.bounds.minX < rhs.bounds.minX
        }
        let stemStroke = orderedStrokes[0]
        let bodyStroke = orderedStrokes[1]
        let horizontalGap = stemStroke.bounds.horizontalGap(to: bodyStroke.bounds)
        let verticalOverlap = stemStroke.bounds.verticalOverlap(with: bodyStroke.bounds)
        let referenceHeight = max(min(stemStroke.bounds.height, bodyStroke.bounds.height), 1)

        return stemStroke.isCompactFlatStemFragment
            && bodyStroke.isCompactFlatBodyFragment
            && bodyStroke.bounds.recognitionMidX > stemStroke.bounds.recognitionMidX
            && horizontalGap <= 18
            && verticalOverlap >= referenceHeight * 0.18
            && features.bounds.width <= 32
            && features.bounds.height <= 42
            && features.aspectRatio >= 0.35
            && features.aspectRatio <= 1.35
    }

    private func oneStrokeRootCandidates(_ features: RootGlyphFeatures) -> [GlyphCandidate] {
        guard let stroke = features.strokes.first,
              stroke.bounds.height >= 8,
              stroke.bounds.width >= 4,
              stroke.straightness < 0.65 else {
            if isNarrowOpenCLike(features) {
                return [heuristicCandidate("C", confidence: 0.965)]
            }

            return []
        }

        if isNarrowOpenCLike(features) {
            return [heuristicCandidate("C", confidence: 0.965)]
        }

        if isSingleStrokeDLike(features) {
            return [heuristicCandidate("D", confidence: 0.979)]
        }

        if stroke.straightness < 0.35 {
            return [heuristicCandidate("G", confidence: 0.97)]
        }

        if stroke.straightness >= 0.35 && stroke.endPoint.y > features.bounds.recognitionMidY {
            return [heuristicCandidate("C", confidence: 0.95)]
        }

        return []
    }

    private func isNarrowOpenCLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        return stroke.pointCount >= 8
            && stroke.bounds.height >= 16
            && stroke.aspectRatio >= 0.20
            && stroke.aspectRatio <= 0.72
            && stroke.straightness >= 0.55
            && stroke.normalizedXRatio(of: stroke.startPoint) >= 0.70
            && stroke.normalizedYRatio(of: stroke.endPoint) >= 0.60
            && stroke.endPoint.y >= stroke.startPoint.y + stroke.bounds.height * 0.60
            && stroke.hasLeftThenRightHook
    }

    private func isSingleStrokeDLike(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 1,
              let stroke = features.strokes.first else {
            return false
        }

        let startX = stroke.normalizedXRatio(of: stroke.startPoint)
        let endX = stroke.normalizedXRatio(of: stroke.endPoint)
        let leftSidePoints = stroke.points.filter { point in
            stroke.normalizedXRatio(of: point) <= 0.30
        }
        let leftSideBounds = InkBounds.enclosing(leftSidePoints.isEmpty ? [stroke.startPoint, stroke.endPoint] : leftSidePoints)
        let leftSideVerticalSpan = leftSideBounds.height / max(stroke.bounds.height, 1)
        let reachesRightBody = stroke.points.contains { point in
            let xRatio = stroke.normalizedXRatio(of: point)
            let yRatio = stroke.normalizedYRatio(of: point)
            return xRatio >= 0.78 && yRatio >= 0.14 && yRatio <= 0.90
        }
        let anchoredOnLeft = min(startX, endX) <= 0.30
            && max(startX, endX) <= 0.48
        let baseShape = stroke.pointCount >= 7
            && stroke.bounds.width >= 10
            && stroke.bounds.height >= 16
            && stroke.aspectRatio >= 0.35
            && stroke.aspectRatio <= 1.25
            && leftSideVerticalSpan >= 0.58
            && reachesRightBody
            && anchoredOnLeft

        let leftStemFirstD = stroke.horizontalDirectionChangeCount >= 1
            && !stroke.hasEarlyTopHorizontalRun
            && !stroke.hasLowerBodyThenUpperPeakReturn
        let topFirstSingleBowlD = stroke.horizontalDirectionChangeCount <= 1
            && stroke.normalizedYRatio(of: stroke.startPoint) <= 0.25

        return baseShape && (leftStemFirstD || topFirstSingleBowlD)
    }

    private func twoStrokeRootCandidates(_ features: RootGlyphFeatures) -> [GlyphCandidate] {
        if Self.hasJoinedTopStemAndLowerArmERoot(features) {
            return [heuristicCandidate("E", confidence: 0.996)]
        }

        if Self.hasJoinedTopAndStemFRoot(features) {
            return [heuristicCandidate("F", confidence: 0.996)]
        }

        if features.hasHorizontalStroke,
           !features.hasVerticalStem,
           let mainStroke = features.strokes.max(by: { $0.pathLength < $1.pathLength }),
           mainStroke.straightness < 0.45,
           features.aspectRatio >= 0.50,
           features.aspectRatio <= 0.95 {
            return [heuristicCandidate("A", confidence: 0.98)]
        }

        if features.hasVerticalStem,
           let bodyStroke = features.strokes
           .filter({ !$0.isVerticalStem })
            .max(by: { $0.pathLength < $1.pathLength }) {
            if isDLikeBody(bodyStroke, in: features) {
                return [heuristicCandidate("D", confidence: 0.985)]
            }

            if isNoisySingleBowlDLikeBody(bodyStroke, in: features) {
                return [heuristicCandidate("D", confidence: 0.92)]
            }

            if isLooseSingleBowlDLikeBody(bodyStroke, in: features) {
                return [heuristicCandidate("D", confidence: 0.74)]
            }

            if bodyStroke.pointCount >= 18
                && bodyStroke.straightness < 0.55
                && bodyStroke.horizontalDirectionChangeCount >= 2
                && hasTwoLobeBBodyEvidence(bodyStroke) {
                return [heuristicCandidate("B", confidence: 0.987)]
            }

            if isCompactBLikeBody(bodyStroke, in: features)
                || hasDeepTwoLobeBBody(bodyStroke, in: features) {
                return [heuristicCandidate("B", confidence: 0.987)]
            }
        }

        return []
    }

    private func isCompactBLikeBody(_ bodyStroke: RootStrokeFeatures, in features: RootGlyphFeatures) -> Bool {
        bodyStroke.pointCount >= 15
            && bodyStroke.straightness < 0.55
            && bodyStroke.horizontalDirectionChangeCount >= 3
            && bodyStroke.bounds.height >= features.bounds.height * 0.78
            && features.aspectRatio >= 0.42
            && features.aspectRatio <= 0.80
            && hasTwoLobeBBodyEvidence(bodyStroke)
    }

    /// Use the full inward turn to recognize a distinct pair of bowls even
    /// when densely sampled ink moves less than two points at a time.
    private func hasDeepTwoLobeBBody(_ body: RootStrokeFeatures, in features: RootGlyphFeatures) -> Bool {
        guard let stem = features.strokes.first(where: \.isVerticalStem),
              stem.straightness >= 0.85,
              stem.bounds.height >= features.bounds.height * 0.64,
              stem.bounds.width <= features.bounds.width * 0.22,
              body.bounds.height >= features.bounds.height * 0.80,
              body.straightness < 0.55,
              hasTwoLobeBBodyEvidence(body),
              hasMiddleInwardBowlTurn(body, minimumDepth: 0.24) else {
            return false
        }

        let bottomOfBody = body.startPoint.y > body.endPoint.y ? body.startPoint : body.endPoint
        return bottomOfBody.y >= features.bounds.minY + features.bounds.height * 0.78
            && abs(bottomOfBody.x - stem.bounds.recognitionMidX) <= features.bounds.width * 0.22
    }

    private func isDLikeBody(_ bodyStroke: RootStrokeFeatures, in features: RootGlyphFeatures) -> Bool {
        if isSingleBowlDWithLeftStem(bodyStroke, in: features) {
            return true
        }

        // Sparse sampling can hide per-step direction changes without
        // removing a B's inward waist. Keep the same one-bowl contour rule
        // used by the D paths above and below before taking a sparse shortcut.
        // A flat's small lower bowl also cannot supply a full-height D body.
        guard bodyStroke.bounds.height >= features.bounds.height * 0.70,
              !hasMiddleInwardBowlTurn(bodyStroke) else {
            return false
        }

        if bodyStroke.pointCount <= 17,
           features.aspectRatio >= 0.50,
           features.aspectRatio <= 0.95,
           bodyStroke.horizontalDirectionChangeCount <= 1,
           bodyStroke.straightness < 0.55 {
            return true
        }

        if bodyStroke.pointCount <= 22,
           bodyStroke.bounds.width >= 18,
           features.aspectRatio >= 0.55,
           features.aspectRatio <= 0.95,
           bodyStroke.horizontalDirectionChangeCount <= 1,
           bodyStroke.straightness < 0.62 {
            return true
        }

        if bodyStroke.pointCount <= 14,
           features.aspectRatio >= 0.50,
           bodyStroke.horizontalDirectionChangeCount <= 1,
           bodyStroke.straightness >= 0.38,
           bodyStroke.straightness < 0.82 {
            return true
        }

        if features.aspectRatio >= 0.90,
           bodyStroke.aspectRatio >= 0.90,
           bodyStroke.pointCount <= 22,
           bodyStroke.horizontalDirectionChangeCount <= 1,
           bodyStroke.straightness < 0.60 {
            return true
        }

        return false
    }

    /// A detached upper cap is a normal two-stroke D construction. The live
    /// device samples had 29/33 body points, exceeding the older point-count
    /// shortcuts, and their outward arc was mistaken for a B's inward waist.
    /// Recognize the actual contour instead: one right-side bowl joining the
    /// upper/lower left, a nearby left stem, and no intervening inward turn.
    /// This remains invariant to additional samples and either pen direction.
    private func isSingleBowlDWithLeftStem(
        _ body: RootStrokeFeatures,
        in features: RootGlyphFeatures
    ) -> Bool {
        let width = max(features.bounds.width, 1)
        guard let stem = features.strokes.first(where: {
            $0.isVerticalStem
                && ($0.bounds.maxX - features.bounds.minX) / width <= 0.35
        }),
        // A handwritten stem may sit inside the bowl rather than span its
        // detached upper cap. The complete single-bowl contour below is the
        // decisive D evidence. The fresh short-stem device sample covers
        // 44.9% of that height; allow an inset stem covering at least 42%
        // only alongside the full contour and substantial overlap below.
        // A small left tick or a B's inward waist remains insufficient.
        stem.bounds.height >= features.bounds.height * 0.42,
        stem.bounds.verticalOverlap(with: body.bounds) >= stem.bounds.height * 0.85,
        body.pointCount >= 8,
        body.bounds.width >= 12,
        body.bounds.height >= 16,
        features.aspectRatio >= 0.42,
        features.aspectRatio <= 1.15,
        body.bounds.height >= features.bounds.height * 0.85,
        // A narrow outward bowl has a larger endpoint/path-length ratio.
        // Only that narrow contour can exceed the ordinary curve bound;
        // reject even a shallow inward B waist in the exception.
        (body.straightness < 0.60
            || (features.aspectRatio <= 0.75
                && body.straightness < 0.74
                && !hasMiddleInwardBowlTurn(body, minimumDepth: 0.04))),
        body.normalizedMaxX(betweenLowerYRatio: 0.18, upperYRatio: 0.78) >= 0.82,
        body.normalizedMinX(betweenLowerYRatio: 0.34, upperYRatio: 0.66) > 0.74 else {
            return false
        }

        let endpoints = [body.startPoint, body.endPoint]
        let hasUpperLeftEndpoint = endpoints.contains {
            body.normalizedXRatio(of: $0) <= 0.25
                && body.normalizedYRatio(of: $0) <= 0.28
        }
        let lowerStemEndpoint = stem.startPoint.y >= stem.endPoint.y
            ? stem.startPoint : stem.endPoint
        let joinScale = max(max(body.bounds.width, body.bounds.height), 1)
        let hasLowerLeftEndpoint = endpoints.contains { endpoint in
            guard body.normalizedYRatio(of: endpoint) >= 0.72 else { return false }
            if body.normalizedXRatio(of: endpoint) <= 0.30 { return true }
            // A slightly rightward return is supported only by a real inset
            // stem below the upper cap and a nearby lower-endpoint join.
            // A flat's ascender, or the bowl itself, cannot supply that stem.
            return body.normalizedXRatio(of: endpoint) <= 0.45
                && stem.bounds.minY >= body.bounds.minY + body.bounds.height * 0.12
                && body.normalizedYRatio(of: lowerStemEndpoint) >= 0.70
                && endpoint.distance(to: lowerStemEndpoint) / joinScale <= 0.18
        }
        return hasUpperLeftEndpoint
            && hasLowerLeftEndpoint
            && !hasMiddleInwardBowlTurn(body)
    }

    /// A B has rightward reaches on both sides of its inward waist. An
    /// ordinary D's outward arc has no such valley, even if its upper-left
    /// shoulder falls within the broad middle-height feature band. Prefix and
    /// suffix maxima keep this shape check linear rather than quadratic.
    private func hasMiddleInwardBowlTurn(
        _ body: RootStrokeFeatures,
        minimumDepth: Double = 0.08
    ) -> Bool {
        let xRatios = body.points.map { body.normalizedXRatio(of: $0) }
        var laterMaxima = [Double](repeating: -.infinity, count: xRatios.count)
        var laterMaximum = -Double.infinity
        for index in xRatios.indices.reversed() {
            laterMaxima[index] = laterMaximum
            laterMaximum = max(laterMaximum, xRatios[index])
        }

        var earlierMaximum = -Double.infinity
        for index in body.points.indices {
            let yRatio = body.normalizedYRatio(of: body.points[index])
            if yRatio >= 0.26,
               yRatio <= 0.66,
               min(earlierMaximum, laterMaxima[index]) - xRatios[index] >= minimumDepth {
                return true
            }
            earlierMaximum = max(earlierMaximum, xRatios[index])
        }
        return false
    }

    private func isNoisySingleBowlDLikeBody(_ bodyStroke: RootStrokeFeatures, in features: RootGlyphFeatures) -> Bool {
        let startsOrEndsOnLeft = min(
            bodyStroke.normalizedXRatio(of: bodyStroke.startPoint),
            bodyStroke.normalizedXRatio(of: bodyStroke.endPoint)
        ) <= 0.22
        let returnsToLowerLeft = [
            bodyStroke.startPoint,
            bodyStroke.endPoint
        ].contains { point in
            bodyStroke.normalizedXRatio(of: point) <= 0.28
                && bodyStroke.normalizedYRatio(of: point) >= 0.70
        }
        let reachesRightBody = bodyStroke.normalizedMaxX(betweenLowerYRatio: 0.18, upperYRatio: 0.78) >= 0.78
        let middleStaysOnRightSide = bodyStroke.normalizedMinX(betweenLowerYRatio: 0.34, upperYRatio: 0.66) > 0.42
        let spansMostOfRootHeight = bodyStroke.bounds.height >= features.bounds.height * 0.70

        return bodyStroke.pointCount >= 12
            && bodyStroke.pointCount <= 48
            && bodyStroke.bounds.width >= 14
            && features.aspectRatio >= 0.42
            && features.aspectRatio <= 1.05
            && bodyStroke.straightness < 0.74
            && startsOrEndsOnLeft
            && returnsToLowerLeft
            && reachesRightBody
            && middleStaysOnRightSide
            && spansMostOfRootHeight
            && !hasTwoLobeBBodyEvidence(bodyStroke)
            && !hasMiddleInwardBowlTurn(bodyStroke)
    }

    private func isLooseSingleBowlDLikeBody(_ bodyStroke: RootStrokeFeatures, in features: RootGlyphFeatures) -> Bool {
        let startsOrEndsOnLeft = min(
            bodyStroke.normalizedXRatio(of: bodyStroke.startPoint),
            bodyStroke.normalizedXRatio(of: bodyStroke.endPoint)
        ) <= 0.25
        let returnsToLowerLeft = [
            bodyStroke.startPoint,
            bodyStroke.endPoint
        ].contains { point in
            bodyStroke.normalizedXRatio(of: point) <= 0.30
                && bodyStroke.normalizedYRatio(of: point) >= 0.64
        }
        let reachesRightBody = bodyStroke.normalizedMaxX(betweenLowerYRatio: 0.18, upperYRatio: 0.78) >= 0.74
        let middleStaysOnRightSide = bodyStroke.normalizedMinX(betweenLowerYRatio: 0.34, upperYRatio: 0.66) > 0.55
        let spansMostOfRootHeight = bodyStroke.bounds.height >= features.bounds.height * 0.62

        return bodyStroke.pointCount >= 18
            && bodyStroke.pointCount <= 64
            && bodyStroke.bounds.width >= 12
            && features.aspectRatio >= 0.42
            && features.aspectRatio <= 1.12
            && bodyStroke.straightness < 0.78
            && startsOrEndsOnLeft
            && returnsToLowerLeft
            && reachesRightBody
            && middleStaysOnRightSide
            && spansMostOfRootHeight
            && !hasTwoLobeBBodyEvidence(bodyStroke)
            && !hasMiddleInwardBowlTurn(bodyStroke)
    }

    private func hasTwoLobeBBodyEvidence(_ bodyStroke: RootStrokeFeatures) -> Bool {
        let upperRightReach = bodyStroke.normalizedMaxX(aboveYRatio: 0.42) >= 0.58
        let lowerRightReach = bodyStroke.normalizedMaxX(belowYRatio: 0.58) >= 0.70
        // A handwritten B can have a shallow upper lobe and a much larger
        // lower lobe, putting its inward waist just above the geometric third
        // of the body. Include that turn without relaxing the separate
        // multi-direction-change requirement used by the B heuristics.
        let middleMinX = bodyStroke.normalizedMinX(betweenLowerYRatio: 0.26, upperYRatio: 0.66)
        let middleMaxX = bodyStroke.normalizedMaxX(betweenLowerYRatio: 0.26, upperYRatio: 0.66)
        let hasMiddleWaist = middleMinX <= 0.78
            && middleMaxX - middleMinX >= 0.22

        return upperRightReach
            && lowerRightReach
            && hasMiddleWaist
    }

    private func threeStrokeRootCandidates(_ features: RootGlyphFeatures) -> [GlyphCandidate] {
        guard features.aspectRatio >= 0.45,
              features.aspectRatio <= 1.05 else {
            return []
        }

        let hasTop = hasTopRootHorizontalEvidence(in: features)
        let hasMiddle = hasMiddleRootHorizontalEvidence(in: features)
        let hasBottom = hasBottomRootEvidence(in: features)

        if hasTop && Self.hasBaselineLowerArmEvidence(in: features) {
            return [heuristicCandidate("E", confidence: 0.996)]
        }

        if hasShortLowMiddleFRoot(features) {
            return [heuristicCandidate("F", confidence: 0.996)]
        }

        if hasTop && hasBottom {
            return [heuristicCandidate("E", confidence: 0.996)]
        }

        if features.hasVerticalStem && hasTop && hasMiddle {
            return [heuristicCandidate("F", confidence: 0.996)]
        }

        if !features.hasVerticalStem && features.horizontalStrokeCount >= 1 {
            return [heuristicCandidate("E", confidence: 0.985)]
        }

        return []
    }

    private static func hasJoinedTopAndStemFRoot(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 2,
              hasJoinedFFrameBounds(features.bounds) else { return false }

        for middleIndex in features.strokes.indices {
            let middle = features.strokes[middleIndex]
            let frame = features.strokes[1 - middleIndex]
            guard hasJoinedFMiddleBounds(middle.bounds, in: features.bounds),
                  middle.isLooseHorizontalInEitherDirection,
                  middle.straightness >= 0.85,
                  frame.pointCount >= 3 else { continue }

            func isLowerStemEnd(_ point: InkPoint) -> Bool {
                point.x <= features.bounds.minX + features.bounds.width * 0.20
                    && point.y >= features.bounds.minY + features.bounds.height * 0.90
            }
            func isTopRightEnd(_ point: InkPoint) -> Bool {
                point.x >= features.bounds.minX + features.bounds.width * 0.85
                    && point.y <= features.bounds.minY + features.bounds.height * 0.12
            }
            let hasFrameEnds = isLowerStemEnd(frame.startPoint) && isTopRightEnd(frame.endPoint)
                || isTopRightEnd(frame.startPoint) && isLowerStemEnd(frame.endPoint)
            let hasTopLeftCorner = frame.points.contains { point in
                point.x <= features.bounds.minX + features.bounds.width * 0.20
                    && point.y <= features.bounds.minY + features.bounds.height * 0.12
            }
            // A descending 7 or a curved letter cannot supply both a top
            // shelf and a full left stem beside the independent middle bar.
            let followsTopAndStem = frame.points.allSatisfy { point in
                point.x <= features.bounds.minX + features.bounds.width * 0.20
                    || point.y <= features.bounds.minY + features.bounds.height * 0.12
            }
            if hasFrameEnds && hasTopLeftCorner && followsTopAndStem { return true }
        }
        return false
    }

    private static func hasJoinedFFrameBounds(_ bounds: InkBounds) -> Bool {
        bounds.height >= 16 && (0.40...1.05).contains(max(bounds.width, 1) / max(bounds.height, 1))
    }

    private static func hasJoinedFMiddleBounds(_ middle: InkBounds, in bounds: InkBounds) -> Bool {
        middle.width >= 6
            && middle.width / max(middle.height, 1) >= 1.65
            && (0.30...0.78).contains((middle.recognitionMidY - bounds.minY) / max(bounds.height, 1))
            && middle.width >= bounds.width * 0.35
            && middle.width <= bounds.width * 0.90
            && middle.minX <= bounds.minX + bounds.width * 0.20
    }

    private static func hasJoinedTopStemAndLowerArmERoot(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 2,
              hasJoinedFFrameBounds(features.bounds),
              hasBaselineLowerArmEvidence(in: features) else { return false }

        for middleIndex in features.strokes.indices {
            let middle = features.strokes[middleIndex]
            let frame = features.strokes[1 - middleIndex]
            guard hasJoinedFMiddleBounds(middle.bounds, in: features.bounds),
                  middle.isLooseHorizontalInEitherDirection,
                  middle.straightness >= 0.85,
                  frame.pointCount >= 4 else { continue }

            let leftLimit = features.bounds.minX + features.bounds.width * 0.20
            let topLimit = features.bounds.minY + features.bounds.height * 0.12
            let lowerLimit = features.bounds.maxY - features.bounds.height * 0.16
            func isTopRightEnd(_ point: InkPoint) -> Bool {
                point.x >= features.bounds.minX + features.bounds.width * 0.85
                    && point.y <= topLimit
            }
            let hasFrameEnds = isTopRightEnd(frame.startPoint) && frame.endPoint.y >= lowerLimit
                || isTopRightEnd(frame.endPoint) && frame.startPoint.y >= lowerLimit
            let hasTopLeftCorner = frame.points.contains { $0.x <= leftLimit && $0.y <= topLimit }
            let hasLowerStem = frame.points.contains { $0.x <= leftLimit && $0.y >= lowerLimit }
            let followsFrame = frame.points.allSatisfy {
                $0.x <= leftLimit || $0.y <= topLimit || $0.y >= lowerLimit
            }
            if hasFrameEnds && hasTopLeftCorner && hasLowerStem && followsFrame { return true }
        }
        return false
    }

    /// A lower arm belongs to the baseline and extends right beyond pen-slip
    /// noise. Its size is measured against the stem height, never the top bar.
    /// A joined arm must turn toward horizontal; a straight leaning F stem
    /// cannot supply that turn merely by reaching farther to the right.
    private static func hasBaselineLowerArmEvidence(in features: RootGlyphFeatures) -> Bool {
        let height = features.bounds.height
        let minimumAdvance = max(1.25, height * 0.06)
        let baselineStart = features.bounds.maxY - height * 0.20
        let terminalBand = height * 0.16
        let noise = max(0.5, height * 0.03)

        for stroke in features.strokes {
            guard stroke.bounds.maxY >= baselineStart else { continue }

            // A separate short lower bar still counts when the top bar is
            // much wider, provided it actually meets the bottom of the stem.
            if stroke.bounds.width >= minimumAdvance,
               stroke.bounds.height <= height * 0.12,
               stroke.straightness >= 0.65,
               let left = stroke.points.min(by: { $0.x < $1.x }),
               let right = stroke.points.max(by: { $0.x < $1.x }),
               min(left.y, right.y) >= baselineStart,
               right.x - left.x >= abs(right.y - left.y) * 1.5,
               features.strokes.contains(where: { stem in
                   stem.bounds.height >= height * 0.50 && stem.points.contains { point in
                       point.y >= baselineStart
                           && abs(point.x - left.x) <= minimumAdvance * 0.50
                           && abs(point.y - left.y) <= height * 0.12
                   }
               }) {
                return true
            }

            guard stroke.bounds.height >= height * 0.50 else { continue }
            let points = stroke.startPoint.y <= stroke.endPoint.y ? stroke.points : Array(stroke.points.reversed())
            guard let end = points.last,
                  end.y >= features.bounds.maxY - terminalBand else { continue }

            for hingeIndex in points.indices.dropLast() {
                let hinge = points[hingeIndex]
                let advance = end.x - hinge.x
                let rise = abs(end.y - hinge.y)
                // A short diagonal stem flare is not another arm. The joined
                // terminal must run at least twice as far right as it rises.
                guard hinge.y >= baselineStart,
                      advance >= minimumAdvance,
                      advance >= rise * 2,
                      rise <= terminalBand,
                      points[..<hingeIndex].contains(where: { $0.y <= hinge.y - height * 0.50 }) else {
                    continue
                }
                let tail = points[hingeIndex...]
                guard tail.allSatisfy({ $0.x >= hinge.x - noise && $0.y >= baselineStart - noise }) else {
                    continue
                }
                let pathLength = zip(tail, tail.dropFirst()).reduce(0.0) { length, pair in
                    length + pair.0.distance(to: pair.1)
                }
                if pathLength > 0, hinge.distance(to: end) / pathLength >= 0.65 { return true }
            }
        }
        return false
    }

    private func hasShortLowMiddleFRoot(_ features: RootGlyphFeatures) -> Bool {
        guard features.strokeCount == 3,
              let stem = features.strokes.first(where: { $0.isVerticalStem && $0.straightness >= 0.90 }),
              stem.bounds.height >= features.bounds.height * 0.95,
              stem.bounds.maxX <= features.bounds.minX + features.bounds.width * 0.20,
              let top = features.strokes.first(where: {
                  $0.isLooseHorizontalInEitherDirection && $0.straightness >= 0.85
                      && features.normalizedYCenter(of: $0) <= 0.15
                      && $0.bounds.width >= features.bounds.width * 0.80
              }) else { return false }

        // Keep a visible lower stem below the short arm. A true bottom bar
        // or a stem joined to a bottom arm continues through the E checks.
        return features.strokes.contains { middle in
            let middleY = features.normalizedYCenter(of: middle)
            return middle.isLooseHorizontalInEitherDirection
                && middle.straightness >= 0.85
                && (0.70...0.78).contains(middleY)
                && middle.bounds.minX <= features.bounds.minX + features.bounds.width * 0.20
                && middle.bounds.width >= top.bounds.width * 0.40
                && middle.bounds.width <= top.bounds.width * 0.82
        }
    }

    private func fourStrokeRootCandidates(_ features: RootGlyphFeatures) -> [GlyphCandidate] {
        guard features.aspectRatio >= 0.45,
              features.aspectRatio <= 1.15 else {
            return []
        }

        let hasTop = hasTopRootHorizontalEvidence(in: features)
        let hasMiddle = hasMiddleRootHorizontalEvidence(in: features)
        let hasBottom = hasBottomRootEvidence(in: features) || Self.hasBaselineLowerArmEvidence(in: features)

        if features.hasVerticalStem && hasTop && hasMiddle && hasBottom {
            return [heuristicCandidate("E", confidence: 0.997)]
        }

        return []
    }

    private func hasTopRootHorizontalEvidence(in features: RootGlyphFeatures) -> Bool {
        features.strokes.contains { stroke in
            guard stroke.isLooseHorizontalInEitherDirection else {
                return false
            }

            let centerYRatio = features.normalizedYCenter(of: stroke)
            return centerYRatio <= 0.30
                && stroke.bounds.width >= features.bounds.width * 0.30
        }
    }

    private func hasMiddleRootHorizontalEvidence(in features: RootGlyphFeatures) -> Bool {
        features.strokes.contains { stroke in
            guard stroke.isLooseHorizontalInEitherDirection else {
                return false
            }

            let centerYRatio = features.normalizedYCenter(of: stroke)
            return centerYRatio >= 0.30
                && centerYRatio <= 0.72
                && stroke.bounds.width >= features.bounds.width * 0.25
        }
    }

    private func hasBottomRootEvidence(in features: RootGlyphFeatures) -> Bool {
        features.strokes.contains { stroke in
            let centerYRatio = features.normalizedYCenter(of: stroke)
            let widthCoverage = stroke.bounds.width / max(features.bounds.width, 1)
            let reachesRight = stroke.bounds.maxX >= features.bounds.minX + features.bounds.width * 0.58

            let explicitBottomStroke = stroke.isLooseHorizontalInEitherDirection
                && centerYRatio >= 0.72
                && widthCoverage >= 0.30
                && reachesRight
            // A leaning stem can reach the lower right without turning into a bottom bar.
            let lowerRightBody = !stroke.isLooseHorizontalInEitherDirection
                && !(stroke.isVerticalStem && stroke.straightness >= 0.90)
                && stroke.bounds.maxY >= features.bounds.minY + features.bounds.height * 0.86
                && stroke.bounds.maxX >= features.bounds.minX + features.bounds.width * 0.62
                && widthCoverage >= 0.35
                && stroke.bounds.height >= features.bounds.height * 0.42

            return explicitBottomStroke || lowerRightBody
        }
    }

    private func heuristicCandidate(_ text: String, confidence: Double) -> GlyphCandidate {
        GlyphCandidate(text: text, confidence: confidence, source: .heuristic)
    }

    private func distance(
        from input: NormalizedGesture,
        to template: NormalizedGesture
    ) -> Double {
        let pointDistance = zip(input.points, template.points)
            .map { lhs, rhs in
                lhs.distance(to: rhs)
            }
            .reduce(0, +) / Double(max(input.points.count, 1))

        let aspectPenalty = abs(log(input.aspectRatio / template.aspectRatio))
            * configuration.aspectRatioWeight
        let strokeCountPenalty = Double(abs(input.strokeCount - template.strokeCount))
            / Double(max(input.strokeCount, template.strokeCount, 1))
            * configuration.strokeCountWeight

        return pointDistance + aspectPenalty + strokeCountPenalty
    }
}

private struct RootGlyphFeatures: Hashable {
    var strokes: [RootStrokeFeatures]
    var bounds: InkBounds
    var recognitionHints: Set<InkClusterRecognitionHint>

    init(cluster: InkCluster) {
        strokes = cluster.strokes.map(RootStrokeFeatures.init(stroke:))
        bounds = cluster.bounds
        recognitionHints = cluster.recognitionHints ?? []
    }

    var strokeCount: Int {
        strokes.count
    }

    var aspectRatio: Double {
        max(bounds.width, 1) / max(bounds.height, 1)
    }

    var hasHorizontalStroke: Bool {
        horizontalStrokeCount > 0
    }

    var horizontalStrokeCount: Int {
        strokes.filter(\.isHorizontal).count
    }

    var looseHorizontalStrokeCount: Int {
        strokes.filter(\.isLooseHorizontal).count
    }

    var looseVerticalStrokeCount: Int {
        strokes.filter(\.isLooseVertical).count
    }

    var hasLooseVerticalStroke: Bool {
        looseVerticalStrokeCount > 0
    }

    var hasVerticalStem: Bool {
        strokes.contains(where: \.isVerticalStem)
    }

    var hasParenthesizedAlterationEvidence: Bool {
        recognitionHints.contains(.parenthesizedAlteration)
    }

    func normalizedYCenter(of stroke: RootStrokeFeatures) -> Double {
        (stroke.bounds.recognitionMidY - bounds.minY) / max(bounds.height, 1)
    }
}

private struct RootStrokeFeatures: Hashable {
    var points: [InkPoint]
    var bounds: InkBounds
    var startPoint: InkPoint
    var endPoint: InkPoint
    var pathLength: Double
    var pointCount: Int
    var straightness: Double
    var angleDegrees: Double

    init(stroke: InkStroke) {
        points = stroke.points
        bounds = stroke.bounds
        startPoint = stroke.points.first ?? InkPoint(x: 0, y: 0, timeOffset: nil)
        endPoint = stroke.points.last ?? startPoint
        pointCount = stroke.points.count
        pathLength = zip(stroke.points, stroke.points.dropFirst())
            .map { start, end in
                start.distance(to: end)
            }
            .reduce(0, +)

        let directDistance = startPoint.distance(to: endPoint)
        straightness = pathLength > 0 ? directDistance / pathLength : 0
        angleDegrees = atan2(endPoint.y - startPoint.y, endPoint.x - startPoint.x) * 180 / .pi
    }

    var isHorizontal: Bool {
        bounds.width >= 6
            && bounds.width / max(bounds.height, 1) >= 2.0
            && abs(angleDegrees) <= 35
            && straightness >= 0.55
    }

    var isLooseHorizontal: Bool {
        hasLooseHorizontalBounds && abs(angleDegrees) <= 45
    }

    var isLooseHorizontalInEitherDirection: Bool {
        hasLooseHorizontalBounds && (abs(angleDegrees) <= 45 || abs(angleDegrees) >= 135)
    }

    private var hasLooseHorizontalBounds: Bool {
        bounds.width >= 6 && bounds.width / max(bounds.height, 1) >= 1.65
    }

    var isLooseVertical: Bool {
        bounds.height >= 8
            && bounds.height / max(bounds.width, 1) >= 1.8
            && abs(abs(angleDegrees) - 90) <= 35
    }

    var isVerticalStem: Bool {
        bounds.height >= 8
            && bounds.height / max(bounds.width, 1) >= 1.95
            && abs(abs(angleDegrees) - 90) <= 30
            && straightness >= 0.45
    }

    var isCompactNineLoopFragment: Bool {
        pointCount >= 8
            && bounds.width >= 4.5
            && bounds.width <= 16
            && bounds.height >= 10
            && bounds.height <= 30
            && aspectRatio >= 0.18
            && aspectRatio <= 1.25
            && straightness <= 0.62
            && (!hasEarlyTopHorizontalRun || straightness <= 0.40 || aspectRatio <= 0.70)
    }

    var isCompactNineTailFragment: Bool {
        pointCount >= 6
            && bounds.height >= 17
            && bounds.height <= 38
            && bounds.width <= 16
            && aspectRatio <= 0.92
            && straightness >= 0.48
            && angleDegrees >= 50
            && angleDegrees <= 125
    }

    var isCompactFlatStemFragment: Bool {
        pointCount >= 5
            && bounds.height >= 14
            && bounds.height <= 38
            && bounds.width <= max(10, bounds.height * 0.42)
            && straightness >= 0.48
            && abs(abs(angleDegrees) - 90) <= 38
    }

    var isCompactFlatBodyFragment: Bool {
        pointCount >= 8
            && bounds.width >= 4.5
            && bounds.width <= 18
            && bounds.height >= 10
            && bounds.height <= 28
            && aspectRatio >= 0.18
            && aspectRatio <= 1.35
            && straightness <= 0.62
            && (!hasEarlyTopHorizontalRun || straightness <= 0.40 || aspectRatio <= 0.70)
    }

    var aspectRatio: Double {
        max(bounds.width, 1) / max(bounds.height, 1)
    }

    var hasEarlyTopHorizontalRun: Bool {
        guard points.count >= 4 else {
            return false
        }

        let earlyCount = max(3, Int((Double(points.count) * 0.45).rounded(.up)))
        let earlyPoints = Array(points.prefix(min(points.count, earlyCount)))
        let earlyBounds = InkBounds.enclosing(earlyPoints)
        let averageY = earlyPoints.map(\.y).reduce(0, +) / Double(earlyPoints.count)

        return earlyBounds.width >= bounds.width * 0.45
            && earlyBounds.height <= max(4.5, bounds.height * 0.45)
            && averageY <= bounds.minY + bounds.height * 0.38
    }

    var hasRelaxedTopShelfForThree: Bool {
        guard points.count >= 12 else {
            return false
        }

        let earlyCount = max(3, Int((Double(points.count) * 0.45).rounded(.up)))
        let earlyPoints = Array(points.prefix(min(points.count, earlyCount)))
        let earlyBounds = InkBounds.enclosing(earlyPoints)
        let averageY = earlyPoints.map(\.y).reduce(0, +) / Double(earlyPoints.count)

        return earlyBounds.width >= bounds.width * 0.45
            && earlyBounds.height <= max(5, bounds.height * 0.50)
            && averageY <= bounds.minY + bounds.height * 0.40
            && endPoint.y >= bounds.minY + bounds.height * 0.72
            && horizontalDirectionChangeCount >= 1
    }

    var upperLoopBounds: InkBounds {
        let upperLimit = bounds.minY + bounds.height * 0.58
        let upperPoints = points.filter { point in
            point.y <= upperLimit
        }

        return InkBounds.enclosing(upperPoints.isEmpty ? points : upperPoints)
    }

    var hasUpperReturnAfterMidpoint: Bool {
        guard points.count >= 8 else {
            return false
        }

        let midpoint = points.index(points.startIndex, offsetBy: points.count / 2)
        let upperReturnLimit = bounds.minY + bounds.height * 0.34

        return points[midpoint...].contains { point in
            point.y <= upperReturnLimit
        }
    }

    /// Detects the common one-stroke 9 construction where the writer closes a
    /// compact loop at the upper right and then descends a narrow tail. The
    /// upper loop legitimately looks like an early horizontal shelf, so this
    /// evidence must outrank the broad shelf heuristic shared by 7 and 3.
    var hasClosedUpperLoopBeforeDescendingTail: Bool {
        guard pointCount >= 12,
              aspectRatio >= 0.18,
              aspectRatio <= 0.80 else {
            return false
        }

        let startX = normalizedXRatio(of: startPoint)
        let startY = normalizedYRatio(of: startPoint)
        let endY = normalizedYRatio(of: endPoint)
        guard startX >= 0.58,
              startY <= 0.28,
              endY >= 0.72 else {
            return false
        }

        let latestReturnIndex = min(
            points.count - 4,
            Int((Double(points.count) * 0.72).rounded(.down))
        )
        guard latestReturnIndex >= 4,
              let leftTurnIndex = points[1..<latestReturnIndex].firstIndex(where: { point in
                  normalizedXRatio(of: point) <= 0.34
                      && normalizedYRatio(of: point) <= 0.52
              }),
              let loopReturnIndex = points[(leftTurnIndex + 1)...latestReturnIndex]
                  .firstIndex(where: { point in
                      normalizedXRatio(of: point) >= 0.70
                          && normalizedYRatio(of: point) <= 0.32
                  }) else {
            return false
        }

        let loopBounds = InkBounds.enclosing(Array(points[...loopReturnIndex]))
        let tailPoints = Array(points[(loopReturnIndex + 1)...])
        let tailBounds = InkBounds.enclosing(tailPoints)
        return loopBounds.width >= bounds.width * 0.72
            && loopBounds.height >= bounds.height * 0.16
            && tailPoints.count >= 4
            && tailBounds.width <= max(4.5, bounds.width * 0.42)
            && tailBounds.minX >= bounds.minX + bounds.width * 0.40
            && tailBounds.maxY >= bounds.minY + bounds.height * 0.82
    }

    var hasLowerThenUpperReturn: Bool {
        guard points.count >= 8 else {
            return false
        }

        let lowerLimit = bounds.minY + bounds.height * 0.36
        let upperReturnLimit = bounds.minY + bounds.height * 0.34
        var sawLowerBody = false

        for (index, point) in points.enumerated() where index >= max(2, points.count / 4) {
            if point.y >= lowerLimit {
                sawLowerBody = true
            } else if sawLowerBody, point.y <= upperReturnLimit {
                return true
            }
        }

        return false
    }

    var hasLowerBodyThenUpperPeakReturn: Bool {
        guard points.count >= 8 else {
            return false
        }

        let lowerBodyLimit = bounds.minY + bounds.height * 0.62
        let upperPeakLimit = bounds.minY + bounds.height * 0.32
        var sawLowerBody = false

        for (index, point) in points.enumerated() where index >= max(1, points.count / 8) {
            if point.y >= lowerBodyLimit {
                sawLowerBody = true
            } else if sawLowerBody, point.y <= upperPeakLimit {
                return true
            }
        }

        return false
    }

    var hasVerticalTailAndLoopReturn: Bool {
        guard points.count >= 8 else {
            return false
        }

        let tailX = normalizedXRatio(of: startPoint)
        let tailSideTolerance = 0.24
        let pointsOnTailSide = points.filter { point in
            abs(normalizedXRatio(of: point) - tailX) <= tailSideTolerance
        }
        let tailSpansHeight = InkBounds.enclosing(pointsOnTailSide).height >= bounds.height * 0.55
        let reachesOppositeSide = points.contains { point in
            abs(normalizedXRatio(of: point) - tailX) >= 0.35
        }
        let returnsTowardTail = abs(normalizedXRatio(of: endPoint) - tailX) <= 0.28

        return tailSpansHeight && reachesOppositeSide && returnsTowardTail
    }

    var leftCurlDepthFromStart: Double {
        guard !points.isEmpty else {
            return 0
        }

        let upperLimit = bounds.minY + bounds.height * 0.62
        let loopPoints = points.filter { point in
            point.y <= upperLimit
        }
        let minimumLoopX = loopPoints.map(\.x).min() ?? bounds.minX

        return max(0, startPoint.x - minimumLoopX)
    }

    var hasLeftThenRightHook: Bool {
        guard points.count >= 5 else {
            return false
        }

        let minX = points.map(\.x).min() ?? bounds.minX
        let startAndEndMinX = min(startPoint.x, endPoint.x)

        return minX <= startAndEndMinX - max(2, bounds.width * 0.25)
            && endPoint.x >= minX + bounds.width * 0.45
    }

    var horizontalDirectionChangeCount: Int {
        var previousDirection = 0
        var changeCount = 0

        for (currentPoint, nextPoint) in zip(points, points.dropFirst()) {
            let deltaX = nextPoint.x - currentPoint.x
            guard abs(deltaX) >= 2 else {
                continue
            }

            let direction = deltaX > 0 ? 1 : -1
            if previousDirection != 0, direction != previousDirection {
                changeCount += 1
            }
            previousDirection = direction
        }

        return changeCount
    }

    var endpointClosureRatio: Double {
        startPoint.distance(to: endPoint) / max(bounds.width, bounds.height, 1)
    }

    var diagonalAngleMagnitude: Double {
        let absoluteAngle = abs(angleDegrees)
        return min(absoluteAngle, abs(180 - absoluteAngle))
    }

    func normalizedXRatio(of point: InkPoint) -> Double {
        (point.x - bounds.minX) / max(bounds.width, 1)
    }

    func normalizedYRatio(of point: InkPoint) -> Double {
        (point.y - bounds.minY) / max(bounds.height, 1)
    }

    func normalizedMaxX(aboveYRatio ratio: Double) -> Double {
        let limit = bounds.minY + bounds.height * ratio
        let normalizedValues = points
            .filter { $0.y <= limit }
            .map(normalizedXRatio(of:))

        return normalizedValues.max() ?? normalizedXRatio(of: startPoint)
    }

    func normalizedMinX(belowYRatio ratio: Double) -> Double {
        let limit = bounds.minY + bounds.height * ratio
        let normalizedValues = points
            .filter { $0.y >= limit }
            .map(normalizedXRatio(of:))

        return normalizedValues.min() ?? normalizedXRatio(of: endPoint)
    }

    func normalizedMinX(betweenLowerYRatio lowerRatio: Double, upperYRatio: Double) -> Double {
        let lowerLimit = bounds.minY + bounds.height * lowerRatio
        let upperLimit = bounds.minY + bounds.height * upperYRatio
        let normalizedValues = points
            .filter { $0.y >= lowerLimit && $0.y <= upperLimit }
            .map(normalizedXRatio(of:))

        return normalizedValues.min() ?? min(
            normalizedXRatio(of: startPoint),
            normalizedXRatio(of: endPoint)
        )
    }

    func normalizedMaxX(belowYRatio ratio: Double) -> Double {
        let limit = bounds.minY + bounds.height * ratio
        let normalizedValues = points
            .filter { $0.y >= limit }
            .map(normalizedXRatio(of:))

        return normalizedValues.max() ?? normalizedXRatio(of: endPoint)
    }

    func normalizedMaxX(betweenLowerYRatio lowerRatio: Double, upperYRatio: Double) -> Double {
        let lowerLimit = bounds.minY + bounds.height * lowerRatio
        let upperLimit = bounds.minY + bounds.height * upperYRatio
        let normalizedValues = points
            .filter { $0.y >= lowerLimit && $0.y <= upperLimit }
            .map(normalizedXRatio(of:))

        return normalizedValues.max() ?? max(
            normalizedXRatio(of: startPoint),
            normalizedXRatio(of: endPoint)
        )
    }

    var normalizedMaxY: Double {
        points
            .map(normalizedYRatio(of:))
            .max() ?? normalizedYRatio(of: endPoint)
    }

}

private struct RootALegProfile: Hashable {
    var direction: RootALegDirection
    var topPoint: InkPoint
    var bottomPoint: InkPoint
}

private enum RootALegDirection: Hashable {
    case downLeft
    case downRight
}

private struct NormalizedGesture: Hashable {
    var points: [NormalizedPoint]
    var aspectRatio: Double
    var strokeCount: Int

    init?(strokes: [InkStroke], samplePointCount: Int, mode: GestureTemplateNormalizationMode) {
        let rawPoints = strokes.flatMap(\.points)
        guard let sampledPoints = Self.sampledPoints(
            strokes: strokes,
            rawPoints: rawPoints,
            count: max(2, samplePointCount),
            mode: mode
        ) else {
            return nil
        }

        let bounds = InkBounds.enclosing(rawPoints)
        let scale = max(bounds.width, bounds.height, 1)
        let scaledPoints = sampledPoints.map { point in
            NormalizedPoint(
                x: (point.x - bounds.minX) / scale,
                y: (point.y - bounds.minY) / scale
            )
        }
        let centroid = NormalizedPoint.centroid(of: scaledPoints)

        points = scaledPoints.map { point in
            NormalizedPoint(
                x: point.x - centroid.x,
                y: point.y - centroid.y
            )
        }
        aspectRatio = max(bounds.width, 1) / max(bounds.height, 1)
        strokeCount = strokes.count
    }

    fileprivate static func sampledPoints(
        strokes: [InkStroke],
        rawPoints: [InkPoint],
        count: Int,
        mode: GestureTemplateNormalizationMode
    ) -> [InkPoint]? {
        guard !rawPoints.isEmpty else { return nil }
        if mode == .legacyJoinedPath {
            return resampled(rawPoints, count: count)
        }

        guard rawPoints.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let bounds = InkBounds.enclosing(rawPoints)
        guard bounds.width.isFinite, bounds.height.isFinite else { return nil }
        let paths = strokes.map(\.points).filter { !$0.isEmpty }
        guard paths.count <= count else { return nil }
        let lengths = paths.map { points in
            zip(points, points.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        }
        let totalLength = lengths.reduce(0, +)
        guard totalLength.isFinite else { return nil }
        // Preserve the exact old arithmetic for every single finite nonempty stroke.
        if paths.count == 1 {
            return resampled(paths[0], count: count)
        }

        let minimums = lengths.map { $0 > 0 ? 2 : 1 }
        let minimumCount = minimums.reduce(0, +)
        guard minimumCount <= count else { return nil }
        let remaining = count - minimumCount
        let shares = lengths.map { length in
            Double(remaining) * (totalLength > 0 ? length / totalLength : 1 / Double(paths.count))
        }
        let extras = shares.map { Int(floor($0)) }
        let residual = remaining - extras.reduce(0, +)
        guard residual >= 0, residual <= paths.count else { return nil }
        var counts = paths.indices.map { minimums[$0] + extras[$0] }
        let residualOrder = paths.indices.sorted { lhs, rhs in
            let leftRemainder = shares[lhs] - Double(extras[lhs])
            let rightRemainder = shares[rhs] - Double(extras[rhs])
            return leftRemainder == rightRemainder ? lhs < rhs : leftRemainder > rightRemainder
        }
        for index in residualOrder.prefix(residual) {
            counts[index] += 1
        }
        return paths.indices.flatMap { index in
            guard counts[index] > 1 else { return [paths[index][0]] }
            var samples = resampled(paths[index], count: counts[index])
            if lengths[index] > 0 {
                samples[0] = paths[index][0]
                samples[samples.count - 1] = paths[index][paths[index].count - 1]
            }
            return samples
        }
    }

    private static func resampled(_ points: [InkPoint], count: Int) -> [InkPoint] {
        guard let firstPoint = points.first else {
            return []
        }

        guard points.count > 1 else {
            return Array(repeating: firstPoint, count: count)
        }

        let pathLength = zip(points, points.dropFirst())
            .map { start, end in
                start.distance(to: end)
            }
            .reduce(0, +)

        guard pathLength > 0 else {
            return Array(repeating: firstPoint, count: count)
        }

        let interval = pathLength / Double(count - 1)
        var sampledPoints = [firstPoint]
        var distanceSinceLastSample = 0.0
        var previousPoint = firstPoint
        var sourceIndex = points.index(after: points.startIndex)

        while sourceIndex < points.endIndex,
              sampledPoints.count < count {
            let currentPoint = points[sourceIndex]
            let segmentLength = previousPoint.distance(to: currentPoint)

            guard segmentLength > 0 else {
                previousPoint = currentPoint
                sourceIndex = points.index(after: sourceIndex)
                continue
            }

            if distanceSinceLastSample + segmentLength >= interval {
                let remainingDistance = interval - distanceSinceLastSample
                let interpolationAmount = remainingDistance / segmentLength
                let newPoint = previousPoint.interpolated(
                    toward: currentPoint,
                    amount: interpolationAmount
                )
                sampledPoints.append(newPoint)
                previousPoint = newPoint
                distanceSinceLastSample = 0
            } else {
                distanceSinceLastSample += segmentLength
                previousPoint = currentPoint
                sourceIndex = points.index(after: sourceIndex)
            }
        }

        while sampledPoints.count < count {
            sampledPoints.append(points[points.index(before: points.endIndex)])
        }

        return Array(sampledPoints.prefix(count))
    }
}

private struct PreparedGestureTemplate {
    var text: String
    var normalizedGesture: NormalizedGesture
}

private final class GestureTemplateNormalizationCache {
    private let lock = NSLock()
    private var cachedTemplates: [GestureTemplate] = []
    private var cachedSamplePointCount = 0
    private var cachedMode: GestureTemplateNormalizationMode = .legacyJoinedPath
    private var cachedPreparedTemplates: [PreparedGestureTemplate] = []

    func preparedTemplates(
        from templates: [GestureTemplate],
        samplePointCount: Int,
        mode: GestureTemplateNormalizationMode
    ) -> [PreparedGestureTemplate] {
        lock.lock()
        defer { lock.unlock() }

        if cachedSamplePointCount == samplePointCount,
           cachedMode == mode,
           cachedTemplates == templates {
            return cachedPreparedTemplates
        }

        let preparedTemplates = templates.compactMap { template -> PreparedGestureTemplate? in
            guard let normalizedGesture = NormalizedGesture(
                strokes: template.strokes,
                samplePointCount: samplePointCount,
                mode: mode
            ) else {
                return nil
            }

            return PreparedGestureTemplate(
                text: template.text,
                normalizedGesture: normalizedGesture
            )
        }
        cachedTemplates = templates
        cachedSamplePointCount = samplePointCount
        cachedMode = mode
        cachedPreparedTemplates = preparedTemplates
        return preparedTemplates
    }
}

private struct NormalizedPoint: Hashable {
    var x: Double
    var y: Double

    static func centroid(of points: [NormalizedPoint]) -> NormalizedPoint {
        guard !points.isEmpty else {
            return NormalizedPoint(x: 0, y: 0)
        }

        let totals = points.reduce(NormalizedPoint(x: 0, y: 0)) { partial, point in
            NormalizedPoint(x: partial.x + point.x, y: partial.y + point.y)
        }

        return NormalizedPoint(
            x: totals.x / Double(points.count),
            y: totals.y / Double(points.count)
        )
    }

    func distance(to other: NormalizedPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return sqrt(dx * dx + dy * dy)
    }
}

private extension InkPoint {
    func distance(to other: InkPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return sqrt(dx * dx + dy * dy)
    }

    func interpolated(toward other: InkPoint, amount: Double) -> InkPoint {
        InkPoint(
            x: x + (other.x - x) * amount,
            y: y + (other.y - y) * amount,
            timeOffset: nil
        )
    }
}
