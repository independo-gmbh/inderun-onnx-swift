// Exported from ios/IndeRun/Tests/IndeRunTests/SpeechTextHookTests.swift (inderun, #313): the ONNX
// composed runtime's `normalizeText` hook, which forwards only for the `articulino` pipeline.
import Foundation
import XCTest
import IndeRunContracts
@testable import IndeRunCore
@testable import IndeRunNeuralSpeech
@testable import IndeRunOnnxProviders

final class OnnxSpeechTextHookTests: XCTestCase {
    private let input = "Am 3. Mai."
    private let spoken = "Am dritten Mai."

    private func makePackage(pipeline: String = "articulino", kind: String = "grapheme") throws -> ModelPackage {
        let json = """
        {"id":"p","version":"1","format":"onnx","tasks":["text_to_speech"],"source":{"sourceType":"app_managed"},
         "speech":{"pipeline":"\(pipeline)","sampleRate":24000,"graphs":{"text":"text.onnx"},
          "frontend":{"kind":"\(kind)"},"voices":[{"id":"v","name":"V","locales":["de-DE"]}]}}
        """
        return try JSONDecoder().decode(ModelPackage.self, from: Data(json.utf8))
    }

    func testTheOnnxRuntimeForwardsOnlyForArticulino() throws {
        let runtime = OnnxNeuralSpeechRuntime()
        XCTAssertEqual(runtime.normalizeText(try makePackage(), text: input, locale: "de-DE"), spoken)
        XCTAssertEqual(runtime.normalizeText(try makePackage(pipeline: "other"), text: input, locale: "de-DE"), input)
    }
}
