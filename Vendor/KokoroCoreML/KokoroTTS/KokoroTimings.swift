// Rolling addition (not upstream): synthesis that also says when each word
// is spoken, from the duration model's frames per token.

import Foundation
import KokoroPipeline

/// One spoken word: its text as written, and when it is said, in seconds
/// from the start of the audio.
public struct KokoroWordTiming: Sendable, Equatable, Codable {
    public let text: String
    public let start: Double
    public let end: Double
}

/// Audio plus when each word is said.
public struct KokoroTimedAudio: Sendable {
    public let audio: KokoroAudio
    public let words: [KokoroWordTiming]
}

extension KokoroTTS {
    /// Synthesizes `text` and times its words.
    ///
    /// The duration model gives each chunk's tokens (BOS, each phoneme, EOS)
    /// a number of frames. Space tokens split the phonemes into spoken
    /// words; those map onto the chunk's written words one to one when the
    /// counts agree, else by how many spoken words each written word turns
    /// into on its own ("42" is "forty two"), else spread by length.
    public func synthesizeTimed(
        _ text: String,
        voice: KokoroVoiceID = .afHeart,
        options: KokoroSynthesisOptions = KokoroSynthesisOptions()
    ) async throws -> KokoroTimedAudio {
        try Task.checkCancellation()
        let inputs = try prepare(text, voice: voice, options: options)
        let processor = textProcessor(for: voice)
        var results: [SynthesisResult] = []
        do {
            try executeKokoroSynthesisPipelined(
                requests: inputs.map { $0.synthesisRequest() },
                modelProvider: modelProvider,
                linearWeights: hnsf.linearWeights,
                linearBias: hnsf.linearBias
            ) { _, result in
                try Task.checkCancellation()
                results.append(result)
            }
        } catch is CancellationError {
            throw KokoroError.synthesisCancelled
        }
        let rate = Double(PipelineConstants.sampleRate)
        let samples = PcmJoiner.join(segments: results.map(\.audio), sampleRate: PipelineConstants.sampleRate)
        guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite }) else { throw KokoroError.invalidAudioOutput }
        let space = processor.tokenization(forPhonemes: " ").tokenIDs.first
        // The joiner overlaps each seam by a short crossfade.
        let fade = Int(rate * PcmJoiner.defaultCrossfadeMs / 1000)
        var words: [KokoroWordTiming] = []
        var offset = 0
        var previous = 0
        for (index, result) in results.enumerated() where !result.audio.isEmpty {
            if previous > 0 { offset -= min(fade, previous, result.audio.count) }
            let input = inputs[index]
            let timed = Self.timeWords(
                chunk: input.text ?? "", tokens: Array(input.inputIds.prefix(result.tokenDurationFrames.count)),
                space: space, processor: processor, frames: result.tokenDurationFrames,
                seconds: Double(result.audio.count) / rate)
            let shift = Double(offset) / rate
            words += timed.map { KokoroWordTiming(text: $0.text, start: $0.start + shift, end: $0.end + shift) }
            offset += result.audio.count
            previous = result.audio.count
        }
        return KokoroTimedAudio(audio: KokoroAudio(samples: samples), words: words)
    }

    /// Times one chunk's written words from its tokens' frames.
    static func timeWords(
        chunk: String, tokens: [Int32], space: Int32?, processor: KokoroTextProcessor, frames: [Int], seconds: Double
    ) -> [KokoroWordTiming] {
        let written = chunk.split(whereSeparator: \.isWhitespace).map(String.init)
        let total = Double(frames.reduce(0, +))
        guard !written.isEmpty, frames.count >= 3, total > 0 else { return [] }
        let perFrame = seconds / total
        // Spoken words: runs of tokens between spaces, BOS and EOS left out.
        var spoken: [(start: Int, end: Int)] = []
        var current: (start: Int, end: Int)?
        var at = frames[0]
        for i in 1..<(frames.count - 1) {
            let length = frames[i]
            if i < tokens.count, tokens[i] == space {
                if let c = current { spoken.append(c) }
                current = nil
            } else if current == nil {
                current = (at, at + length)
            } else {
                current?.end = at + length
            }
            at += length
        }
        if let c = current { spoken.append(c) }
        guard let firstSpoken = spoken.first, let lastSpoken = spoken.last else { return [] }

        // How many spoken words each written word becomes.
        var counts = [Int](repeating: 1, count: written.count)
        if spoken.count != written.count {
            counts = written.map { word in
                let alone = (try? processor.phonemize(word).phonemes) ?? ""
                return max(1, alone.split(separator: " ").count)
            }
        }
        if counts.reduce(0, +) == spoken.count {
            var out: [KokoroWordTiming] = []
            var k = 0
            for (word, n) in zip(written, counts) {
                out.append(KokoroWordTiming(
                    text: word, start: Double(spoken[k].start) * perFrame, end: Double(spoken[k + n - 1].end) * perFrame))
                k += n
            }
            return out
        }
        // Spread over the spoken span by length.
        let from = Double(firstSpoken.start), to = Double(lastSpoken.end)
        let lengths = written.map { Double(max(1, $0.count)) }
        let sum = lengths.reduce(0, +)
        var t = from
        return zip(written, lengths).map { word, length in
            let next = t + (to - from) * length / sum
            defer { t = next }
            return KokoroWordTiming(text: word, start: t * perFrame, end: next * perFrame)
        }
    }
}
