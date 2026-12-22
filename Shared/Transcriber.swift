// Speech to text, on the phone's Neural Engine.

import CoreML
import FluidAudio
import Foundation

actor Transcriber {
    private let folder: URL
    private var loading: Task<AsrManager, Error>?

    init(folder: URL) { self.folder = folder }

    /// Safe to call repeatedly; loads once. The first load after installing
    /// takes much longer, because iOS compiles the model for this device.
    @discardableResult
    func load() async throws -> AsrManager {
        if let loading { return try await loading.value }
        let folder = folder
        let task = Task {
            do {
                return try await Self.makeManager(folder, units: .cpuAndNeuralEngine)
            } catch {
                log.error("Neural Engine load failed, using CPU: \(error, privacy: .public)")
                return try await Self.makeManager(folder, units: .cpuOnly)
            }
        }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }

    func transcribe(_ samples16k: [Float]) async throws -> String {
        let manager = try await load()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(samples16k, decoderState: &state).text
    }

    private static func makeManager(_ folder: URL, units: MLComputeUnits) async throws -> AsrManager {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        let version = SpeechModel.version
        let models = try await AsrModels.load(from: folder, configuration: configuration, version: version)
        let manager = AsrManager(config: ASRConfig(
            tdtConfig: TdtConfig(blankId: version.blankId), encoderHiddenSize: version.encoderHiddenSize))
        try await manager.loadModels(models)
        // One silent pass, so the first real dictation isn't the slow one.
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        _ = try? await manager.transcribe([Float](repeating: 0, count: 16_000), decoderState: &state)
        return manager
    }
}
