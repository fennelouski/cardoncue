import Foundation
import AVFoundation
import Vision

@main struct FrameChecks {
    static func main() {
        let matches: [(AVMetadataObject.ObjectType, VNBarcodeSymbology, BarcodeType?)] = [
            (.qr, .qr, .qr), (.code128, .code128, .code128), (.pdf417, .pdf417, .pdf417),
            (.aztec, .aztec, .aztec), (.ean13, .ean13, .ean13), (.code39, .code39, .code39),
            (.itf14, .itf14, .itf), (.upce, .upce, nil), (.ean8, .ean8, nil), (.dataMatrix, .dataMatrix, nil)
        ]
        for (metadata, vision, expected) in matches {
            precondition(CameraBarcodeFormats.metadata[metadata] == expected)
            precondition(CameraBarcodeFormats.vision[vision] == expected)
        }
        print("PASS 10 AVFoundation and Vision format pairs including unsupported codes")
        typealias Frame = (String, BarcodeType, Date, Double)
        let time = Date(timeIntervalSince1970: 10)
        var count = 0
        for type in BarcodeType.allCases {
            let other: BarcodeType = type == .qr ? .code128 : .qr
            let selection = CameraFrameSelection(payload: "000123", format: type, detectedAt: time)
            func check(_ frames: [Frame?], _ expected: Int?) {
                let actual = selection.bestIndex(in: frames, now: time.addingTimeInterval(0.35)) { $0 }
                precondition(actual == expected)
                count += 1
            }
            let current: Frame = ("000123", type, time, 0.8)
            let earlier: Frame = ("000123", type, time.addingTimeInterval(-0.2), 0.8)
            let wrong: Frame = ("000456", type, time, 1)
            check([], nil)
            check([nil], nil)
            check([wrong], nil)
            check([("123", type, time, 1)], nil)
            check([("000123", other, time, 1)], nil)
            check([("000123", type, time.addingTimeInterval(-2), 1)], nil)
            check([("000123", type, time.addingTimeInterval(1), 1)], nil)
            check([("000123", type, time, .nan)], nil)
            check([current, wrong, nil], 0)
            check([earlier, current], 1)
            check([current, earlier], 0)
            check([current, ("000123", type, time, 0.95), wrong], 1)
        }
        print("PASS \(count) camera frame selection checks across \(BarcodeType.allCases.count) formats")
    }
}
