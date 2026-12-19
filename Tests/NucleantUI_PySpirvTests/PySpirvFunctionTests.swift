//
//  PySpirvFunctionTests.swift
//  NucleantUI_PySpirvTests
//

import Foundation
import Observation
import Testing
import NucleantUI
import PySpirv
@testable import NucleantUI_PySpirv

@MainActor @Observable
private final class Glow {
    var intensity: Float = 1
}

/// Entry points by execution model, read from the module: 5 compute,
/// 0 vertex, 4 fragment.
private func models(_ words: [UInt32]) -> [UInt32] {
    var models: [UInt32] = []
    var index = 5
    while index < words.count {
        let count = Int(words[index] >> 16)
        if words[index] & 0xFFFF == 15 { models.append(words[index + 1]) }
        index += max(count, 1)
    }
    return models
}

@MainActor
struct PySpirvFunctionCompiling {

    static let compute = """
        class Glow:
            intensity: float

        def main(uv: float2, glow: Glow) -> float4:
            return float4(uv.x * glow.intensity, uv.y, 0.0, 1.0)
        """

    static let graphics = """
        class V:
            position: float4
            uv: float2

        def vertex(vertex_index: int) -> V:
            corner = float2(float((vertex_index << 1) & 2), float(vertex_index & 2))
            return V(position=float4(corner - 1.0, 0.0, 1.0), uv=corner * 0.5)

        def fragment(v: V) -> float4:
            return float4(v.uv, 0.0, 1.0)
        """

    @Test
    func aMainIsACompute() throws {
        let function = PySpirvFunction(Self.compute)
        #expect(function.error == nil)
        #expect(models(function.spirv) == [5])
        #expect(function.spirv == (try PySpirv.compile(Self.compute, target: .nucleantUI).spirv))
    }

    @Test
    func aVertexAndFragmentAreAPair() {
        let function = PySpirvFunction(Self.graphics)
        #expect(function.error == nil)
        #expect(models(function.spirv) == [0, 4])
    }

    /// Both targets' reasons, since the source does not say which it meant.
    @Test
    func sourceThatDoesNotCompileSaysWhy() {
        let function = PySpirvFunction("def main(uv: float2) -> float4:\n    return nope\n")
        #expect(function.spirv.isEmpty)
        #expect(function.error?.contains("as a compute shader") == true)
        #expect(function.error?.contains("as a vertex + fragment pair") == true)
    }

    /// The same storage, not a second compile.
    @Test
    func theSameSourceIsCompiledOnce() {
        let one = PySpirvFunction(Self.compute)
        let two = PySpirvFunction(Self.compute)
        #expect(one.spirv.withUnsafeBufferPointer { $0.baseAddress } == two.spirv.withUnsafeBufferPointer { $0.baseAddress })
    }

    @Test
    func aFileCompilesAndAnEditIsSeen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pyspirvfunction-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("glow.py")
        try Self.compute.write(to: file, atomically: true, encoding: .utf8)
        let before = PySpirvFunction(contentsOf: file)
        #expect(before.error == nil)
        #expect(models(before.spirv) == [5])
        try Self.graphics.write(to: file, atomically: true, encoding: .utf8)
        #expect(models(PySpirvFunction(contentsOf: file).spirv) == [0, 4])
    }

    @Test
    func aMissingFileSaysSo() {
        let function = PySpirvFunction(contentsOf: URL(fileURLWithPath: "/nonexistent/glow.py"))
        #expect(function.spirv.isEmpty)
        #expect(function.error?.contains("cannot read") == true)
    }

    /// The builder's values are the input class's fields.
    @Test
    func argumentsAreTheInputClass() {
        let glow = Glow()
        let function = PySpirvFunction(Self.compute) { glow.intensity }
        var bytes: [UInt8] = []
        function.input.pack(into: &bytes)
        #expect(bytes.count == 4)
        glow.intensity = 2
        bytes = []
        function.input.pack(into: &bytes)
        #expect(bytes.withUnsafeBytes { $0.load(as: Float.self) } == 2)
    }

    @Test
    func equalIsTheModuleAndTheInputObject() {
        let input = ShaderNoArguments()
        #expect(PySpirvFunction(Self.compute, input: input) == PySpirvFunction(Self.compute, input: input))
        #expect(PySpirvFunction(Self.compute, input: input) != PySpirvFunction(Self.graphics, input: input))
        #expect(PySpirvFunction(Self.compute, input: input) != PySpirvFunction(Self.compute, input: ShaderNoArguments()))
    }

    /// It is a `ShaderProtocol` type: `Shader<PySpirvFunction<…>>`.
    @Test
    func itIsAShaderView() {
        let view = Shader(PySpirvFunction(Self.compute))
        _ = view
    }
}

/// Named textures and the content image, as NucleantUI binds them.
@MainActor
struct PySpirvFunctionImages {

    /// `(binding, set)` of every decorated binding, sorted.
    private func bindings(_ words: [UInt32]) -> [UInt32] {
        var bindings: [UInt32] = []
        var index = 5
        while index < words.count {
            let count = Int(words[index] >> 16)
            // OpDecorate target Binding n
            if words[index] & 0xFFFF == 71, count >= 4, words[index + 2] == 33 {
                bindings.append(words[index + 3])
            }
            index += max(count, 1)
        }
        return bindings.sorted()
    }

    @Test
    func texturesAreBoundFromFourInOrder() {
        let function = PySpirvFunction("""
            def main(uv: float2, a: Texture, b: Texture) -> float4:
                return mix(a(uv), b(uv), 0.5)
            """, textures: ["a", "b"])
        #expect(function.error == nil)
        #expect(bindings(function.spirv) == [0, 1, 4, 5])
    }

    /// Names it does not know are not textures, so the source is refused.
    @Test
    func anUndeclaredTextureIsRefused() {
        let function = PySpirvFunction("""
            def main(uv: float2, a: Texture) -> float4:
                return a(uv)
            """)
        #expect(function.spirv.isEmpty)
        #expect(function.error != nil)
    }

    /// `layer(uv)` declares the content image at 2; a source that does not
    /// call it has none.
    @Test
    func layerIsTheContentImage() {
        let effect = PySpirvFunction("""
            def main(uv: float2) -> float4:
                return layer(uv)
            """)
        #expect(bindings(effect.spirv) == [0, 1, 2])
        #expect(bindings(PySpirvFunction("def main(uv: float2) -> float4:\n    return float4(1.0)\n").spirv) == [0, 1])
    }
}
