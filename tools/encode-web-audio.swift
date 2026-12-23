// encode-web-audio.swift — cut a passage of a film's score to a small, web-ready AAC (.m4a).
// Usage: encode-web-audio <input> <output.m4a> <startSec> <durationSec> [fadeOutSec]
// Reads anything AVFoundation can open (wav, aiff, m4a, or a film's mov/mp4) and takes its first audio track.
// A short lift at the head and a longer fall at the tail (default 4s) so the passage loops without a click.
// Sibling of encode-web-video: the film pages play the clip muted and the score from its own little record.

import AVFoundation
import Foundation

let a = CommandLine.arguments
guard a.count >= 5, let start = Double(a[3]), let dur = Double(a[4]) else {
    FileHandle.standardError.write(Data("usage: input output.m4a startSec durationSec [fadeOutSec]\n".utf8)); exit(2)
}
let fadeOut = a.count >= 6 ? (Double(a[5]) ?? 4) : 4
let input = URL(fileURLWithPath: a[1])
let output = URL(fileURLWithPath: a[2])
try? FileManager.default.removeItem(at: output)

func fail(_ msg: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8)); exit(code)
}

func run() async {
    let asset = AVURLAsset(url: input, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    do {
        let aTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let aTrack = aTracks.first else { fail("no audio track in \(input.lastPathComponent)", 3) }
        let total = CMTimeGetSeconds(try await asset.load(.duration))

        let safeStart = max(0, min(start, max(0, total - 1)))
        let safeDur = max(1, min(dur, total - safeStart))

        // audio-only composition: exactly the chosen window
        let comp = AVMutableComposition()
        guard let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { fail("could not add track", 4) }
        let ts: CMTimeScale = 48000
        let range = CMTimeRange(start: CMTime(seconds: safeStart, preferredTimescale: ts),
                                duration: CMTime(seconds: safeDur, preferredTimescale: ts))
        try ca.insertTimeRange(range, of: aTrack, at: .zero)

        // fades
        let fin = min(0.4, safeDur / 4)
        let fout = min(max(0, fadeOut), safeDur / 2)
        let p = AVMutableAudioMixInputParameters(track: ca)
        p.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1,
                        timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: fin, preferredTimescale: ts)))
        if fout > 0 {
            p.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                            timeRange: CMTimeRange(start: CMTime(seconds: safeDur - fout, preferredTimescale: ts),
                                                   duration: CMTime(seconds: fout, preferredTimescale: ts)))
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [p]

        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetAppleM4A)
        else { fail("no export session", 6) }
        export.audioMix = mix
        export.outputURL = output
        export.outputFileType = .m4a
        export.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { c.resume() }
        }

        if export.status == .completed {
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: output.path))?[.size] as? Int) ?? 0
            print("OK  \(output.lastPathComponent)  \(String(format: "%.1f", safeStart))s+\(String(format: "%.1f", safeDur))s  fade-out \(String(format: "%.1f", fout))s  \(bytes/1024)KB")
            exit(0)
        } else {
            fail("export failed: \(export.error?.localizedDescription ?? "unknown")", 7)
        }
    } catch { fail("error: \(error)", 8) }
}

let sem = DispatchSemaphore(value: 0)
Task { await run(); sem.signal() }
sem.wait()
