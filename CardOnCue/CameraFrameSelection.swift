import Foundation

/// AVFoundation can identify a code before Vision finishes processing video.
/// An unrelated photo must never be saved just because it was the last frame.
struct CameraFrameSelection {
    let payload: String
    let format: BarcodeType
    let detectedAt: Date

    func bestIndex<Frame>(in frames: [Frame], now: Date,
                          details: (Frame) -> (String, BarcodeType, Date, Double)?) -> Int? {
        var best: (index: Int, score: Double, time: Date)?
        for (index, frame) in frames.enumerated() {
            guard let (code, type, time, score) = details(frame),
                  type == format, code.utf8.elementsEqual(payload.utf8), score.isFinite,
                  time >= detectedAt.addingTimeInterval(-1), time <= now,
                  now.timeIntervalSince(time) <= 2 else { continue }
            if let best, best.score > score || (best.score == score && best.time >= time) { continue }
            best = (index, score, time)
        }
        return best?.index
    }
}
