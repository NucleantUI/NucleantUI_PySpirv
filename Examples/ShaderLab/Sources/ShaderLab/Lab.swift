//
//  Lab.swift
//  ShaderLab
//
//  The source being edited and the shader last built from it. Run compiles
//  the source at run time — `PySpirvFunction` — with the knobs as its input;
//  source that does not compile leaves the last shader that did running, and
//  says why.
//

import NucleantUI
import NucleantUI_PySpirv
import Observation

@MainActor @Observable
final class Lab {
    /// Edited in place by the editor.
    var source: String
    let knobs = Knobs()
    private(set) var running: PySpirvFunction<Knobs>
    /// What the compiler said about the source last run, if it refused it.
    private(set) var error: String?
    private(set) var vertices: Int
    /// Whether the shader runs over the sample card, as an effect.
    private(set) var isEffect: Bool
    /// The template the source came from, while it is still that template.
    private(set) var template: Template?

    init() {
        let first = Template.all[0]
        source = first.source
        vertices = first.vertices
        isEffect = first.isEffect
        template = first
        running = PySpirvFunction(first.source, input: knobs)
    }

    /// Build the shader from the source as it is now.
    func run() {
        let built = PySpirvFunction(source, input: knobs)
        error = built.error
        if built.error == nil { running = built }
        if template?.source != source { template = nil }
    }

    func load(_ template: Template) {
        source = template.source
        vertices = template.vertices
        isEffect = template.isEffect
        self.template = template
        run()
    }
}
