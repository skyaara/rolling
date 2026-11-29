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
    /// counts agree; else each written word takes spoken words in proportion
    /// to how many it becomes on its own ("42" is "forty two"); else, where
    /// the phonemizer ran words together, they share a spoken word by length.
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
        guard !spoken.isEmpty else { return [] }

        if spoken.count == written.count {
            return zip(written, spoken).map {
                KokoroWordTiming(text: $0, start: Double($1.start) * perFrame, end: Double($1.end) * perFrame)
            }
        }
        // How many spoken words each written word becomes on its own ("42"
        // is "forty two").
        let weights = written.map { word -> Int in
            let alone = (try? processor.phonemize(word).phonemes) ?? ""
            return max(1, alone.split(separator: " ").count)
        }
        var spans: [(start: Double, end: Double)]
        if spoken.count > written.count {
            // More spoken words: each written word takes a run of them, in
            // proportion to its weight, at least one each.
            spans = Self.allocate(weights: weights, among: spoken.count).map { range in
                (Double(spoken[range.lowerBound].start), Double(spoken[range.upperBound - 1].end))
            }
        } else {
            // Fewer: the phonemizer ran words together ("in the" as one).
            // Written words share spoken ones, at least one word each, the
            // spoken word's time split by the words' lengths.
            let lengths = spoken.map { $0.end - $0.start }
            let groups = Self.allocate(weights: lengths.map { max(1, $0) }, among: written.count)
            spans = []
            for (s, group) in zip(spoken, groups) {
                let share = group.map { Double(max(1, written[$0].count)) }
                let total = share.reduce(0, +)
                var t = Double(s.start)
                for part in share {
                    let next = t + Double(s.end - s.start) * part / total
                    spans.append((t, next))
                    t = next
                }
            }
        }
        return zip(written, spans).map { KokoroWordTiming(text: $0, start: $1.start * perFrame, end: $1.end * perFrame) }
    }

    /// Splits `count` slots into one contiguous run per weight, sized in
    /// proportion to the weights, each at least one slot (`count` must be at
    /// least `weights.count`).
    static func allocate(weights: [Int], among count: Int) -> [Range<Int>] {
        let total = Double(weights.reduce(0, +))
        var out: [Range<Int>] = []
        var used = 0
        var sum = 0
        for (i, w) in weights.enumerated() {
            sum += w
            let left = weights.count - i - 1
            var end = Int((Double(sum) / total * Double(count)).rounded())
            end = min(max(end, used + 1), count - left)
            out.append(used..<end)
            used = end
        }
        return out
    }
}
