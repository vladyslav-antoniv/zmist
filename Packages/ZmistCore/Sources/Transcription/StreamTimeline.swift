/// Maps a position in a stream's audio back to when it was captured.
/// The gate removes silence, so the two clocks drift apart at every pause.
struct StreamTimeline: Sendable {
    private struct Segment: Sendable {
        let streamStart: Duration
        let captureStart: Duration
        var length: Duration
    }

    private var segments: [Segment] = []

    mutating func record(streamStart: Duration, capturedAt: Duration, length: Duration) {
        if var last = segments.last,
           last.streamStart + last.length == streamStart,
           last.captureStart + last.length == capturedAt {
            last.length += length
            segments[segments.count - 1] = last
        } else {
            segments.append(Segment(streamStart: streamStart, captureStart: capturedAt, length: length))
        }
    }

    /// The capture time of a stream position; past the end of a segment it
    /// stays at that segment's end.
    func captureTime(at streamTime: Duration) -> Duration {
        guard let segment = segments.last(where: { $0.streamStart <= streamTime }) ?? segments.first else {
            return streamTime
        }
        let into = min(max(streamTime - segment.streamStart, .zero), segment.length)
        return segment.captureStart + into
    }
}
