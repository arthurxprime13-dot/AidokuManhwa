// Standalone macOS harness for the actual Aidoku loader and tile processor.
// Substitute only the app environment and network operations we never call.
import CoreML
import Foundation
import CoreGraphics
import os

enum LogManager { static let logger = Logger() }
enum AppSettings {
    enum reader {
        enum upscaleQuality {
            enum Quality { case fast, best }
            static func get() -> Quality { .best }
        }
    }
}
extension FileManager {
    var documentDirectory: URL { Bundle.main.bundleURL.appendingPathComponent("Documents") }
    func unzipItem(at: URL, to: URL) throws { fatalError("unexpected unzip") }
}
extension URLSession {
    func object<T>(from: URL) async throws -> T { fatalError("unexpected network request") }
}

@main
enum CheckModel {
    static func main() async throws {
        let local = CommandLine.arguments.contains("--local")
        let manager = ModelManager.shared
        let models = await manager.getInstalledModels()
        precondition((ModelManager.bundledModel == nil) == local)
        precondition(models.count == 1 && models[0].file == ModelManager.cuganFile)
        manager.setEnabledModel(fileName: models[0].file)
        guard let model = try await manager.getEnabledModel() as? MultiArrayModel else {
            fatalError("Could not load Real-CUGAN")
        }
        let width = 267, height = 1479
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let pos = (y * width + x) * 4
                bytes[pos] = UInt8(x % 255)
                bytes[pos + 1] = UInt8(y % 255)
                bytes[pos + 2] = (x + y) % 39 < 4 ? 10 : 225
            }
        }
        let image = context.makeImage()!
        let whole = await model.process(image)!
        precondition(whole.width == width*2 && whole.height == height*2)
        let referenceData = whole.dataProvider!.data! as Data
        precondition(Set(referenceData.prefix(2000)).count > 50)
        if !local {
            let plan = StripPlan(height: height, best: true)
            for i in 0..<plan.count {
                let input = plan.input(i)
                let rows = plan.visible(i)
                let rect = CGRect(x: 0, y: input.lowerBound, width: width, height: input.count)
                let crop = image.cropping(to: rect)!
                let output = model.processStrip(crop, overlap: plan.overlap)!
                let pixels = output.dataProvider!.data! as Data
                let start = (rows.lowerBound - input.lowerBound) * 2 * output.bytesPerRow
                let refStart = rows.lowerBound * 2 * whole.bytesPerRow
                let length = rows.count * 2 * whole.bytesPerRow
                let actual = pixels[start..<(start + length)]
                let expected = referenceData[refStart..<(refStart + length)]
                let maxDiff = zip(actual, expected).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
                print("Band", i, "max difference", maxDiff)
                precondition(maxDiff <= 2)
            }
        }
        print("Aidoku model and renderer passed", local ? "Documents" : "bundle")
    }
}
