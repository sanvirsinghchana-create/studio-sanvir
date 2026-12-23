// cut-clip.swift — cut one moving image out of a film: a short, silent clip at an exact size and bitrate
// (so page weight is predictable), plus a poster — its first frame — to show until it plays.
//
// Usage: cut-clip <input> <output.mp4> <startSec> <durationSec> <height> <kbps> [poster.jpg|-] [h264|hevc]
//   height  output height in px (0 = the source's own height); width follows the film's shape (16mm is roughly 4:3)
//   kbps    average video bitrate. Film grain needs room: ~2200 for an 810px H.264 loop, ~2400 for a 720px
//           clip, ~10000 for a 2160px (4K) HEVC one.
//   poster  optional ("-" to skip); the source frame the clip opens on, at most 1080px high
//   codec   h264 (default; plays everywhere) or hevc (about half the bytes at the same quality — used for
//           the 4K renditions, which the site only hands to browsers that say they can decode it smoothly)
//
// Sibling of encode-web-video (preset sizes) and encode-web-audio. tools/cut-clips.sh lists every clip the
// site uses, so the whole set can be re-cut from a better master with one command.

import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

let a = CommandLine.arguments
guard a.count >= 7, let start = Double(a[3]), let dur = Double(a[4]), let height = Double(a[5]), let kbps = Double(a[6]) else {
    FileHandle.standardError.write(Data("usage: input output.mp4 startSec durationSec height kbps [poster.jpg]\n".utf8)); exit(2)
}
let input = URL(fileURLWithPath: a[1])
let output = URL(fileURLWithPath: a[2])
let posterURL: URL? = (a.count >= 8 && a[7] != "-") ? URL(fileURLWithPath: a[7]) : nil
let hevc = a.count >= 9 && a[8].lowercased() == "hevc"
try? FileManager.default.removeItem(at: output)

func fail(_ msg: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8)); exit(code)
}

func run() async {
    let asset = AVURLAsset(url: input, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    do {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { fail("no video track in \(input.lastPathComponent)", 3) }
        let size = try await track.load(.naturalSize)
        let fps = try await track.load(.nominalFrameRate)
        let total = CMTimeGetSeconds(try await asset.load(.duration))

        let s = max(0, min(start, max(0, total - 0.2)))
        let d = max(0.2, min(dur, total - s))
        let outH = max(2, Int((height > 0 ? height : Double(size.height)).rounded()) & ~1)   // height 0 → the source's own height
        let outW = max(2, Int((Double(outH) * Double(size.width) / Double(size.height)).rounded()) & ~1)
        let frame = 1.0 / Double(max(fps, 1))

        // decode exactly the chosen window…
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, s - 1), preferredTimescale: 600),
                                       duration: CMTime(seconds: d + 2, preferredTimescale: 600))
        let ro = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        ro.alwaysCopiesSampleData = false
        reader.add(ro)

        // …and re-encode it small: video only, moov atom up front so it starts playing straight away
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let wi = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(kbps * 1000),
                AVVideoProfileLevelKey: hevc ? (kVTProfileLevel_HEVC_Main_AutoLevel as String) : AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: max(12, Int((fps * 2).rounded())),
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded())]])
        wi.expectsMediaDataInRealTime = false
        writer.add(wi)

        guard reader.startReading() else { fail("could not read: \(reader.error?.localizedDescription ?? "unknown")", 4) }
        guard writer.startWriting() else { fail("could not write: \(writer.error?.localizedDescription ?? "unknown")", 5) }

        var firstPTS: CMTime? = nil
        var frames = 0
        let pump = DispatchQueue(label: "cut-clip.pump")
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            wi.requestMediaDataWhenReady(on: pump) {
                while wi.isReadyForMoreMediaData {
                    guard let sb = ro.copyNextSampleBuffer() else { wi.markAsFinished(); c.resume(); return }
                    let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                    if t < s - frame * 0.5 { continue }                       // lead-in before the window
                    if t >= s + d - frame * 0.5 { reader.cancelReading(); wi.markAsFinished(); c.resume(); return }
                    if firstPTS == nil {
                        firstPTS = CMSampleBufferGetPresentationTimeStamp(sb)
                        writer.startSession(atSourceTime: firstPTS!)          // the clip's first frame sits at 0:00
                    }
                    if !wi.append(sb) { wi.markAsFinished(); c.resume(); return }
                    frames += 1
                }
            }
        }
        await writer.finishWriting()
        guard writer.status == .completed, let first = firstPTS else {
            fail("encode failed: \(writer.error?.localizedDescription ?? "no frames in that window")", 7)
        }

        if let posterURL {
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            gen.maximumSize = CGSize(width: 4096, height: 1080)               // a poster only shows until the clip plays
            let cg = try gen.copyCGImage(at: first, actualTime: nil)
            try? FileManager.default.removeItem(at: posterURL)
            guard let dest = CGImageDestinationCreateWithURL(posterURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { fail("could not write poster", 9) }
            CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { fail("could not write poster", 9) }
        }

        // the fast-start rewrite leaves "<name>.sb-…" scratch copies beside the output; clear them away
        let dir = output.deletingLastPathComponent()
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix(output.lastPathComponent + ".sb-") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }

        let bytes = ((try? FileManager.default.attributesOfItem(atPath: output.path))?[.size] as? Int) ?? 0
        print("OK  \(output.lastPathComponent)  \(String(format: "%.2f", CMTimeGetSeconds(first)))s+\(String(format: "%.2f", Double(frames) * frame))s  \(frames) frames  \(outW)x\(outH) \(hevc ? "hevc" : "h264")  \(bytes/1024)KB\(posterURL != nil ? "  + poster" : "")")
        exit(0)
    } catch { fail("error: \(error)", 8) }
}

let sem = DispatchSemaphore(value: 0)
Task { await run(); sem.signal() }
sem.wait()
