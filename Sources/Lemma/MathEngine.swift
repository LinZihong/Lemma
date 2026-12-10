import Foundation
import JavaScriptCore

/// A typeset formula: vector drawing commands plus TeX-style metrics,
/// all in MathJax units (1000 per em, baseline at y = 0, y pointing down).
final class MathGraphic {
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let root: SVGNode

    init(width: CGFloat, ascent: CGFloat, descent: CGFloat, root: SVGNode) {
        self.width = width
        self.ascent = ascent
        self.descent = descent
        self.root = root
    }
}

enum MathResult {
    case ok(MathGraphic)
    case failure(String)
}

/// Bundled MathJax running inside JavaScriptCore. Everything is offline and
/// synchronous; a typical formula takes a millisecond or two.
final class MathEngine {
    static let shared = MathEngine()

    private let context: JSContext
    private let renderFn: JSValue
    private let resetFn: JSValue
    private var cache: [String: MathResult] = [:]
    private var activeScope: String?

    private init() {
        context = JSContext()!
        context.name = "Lemma MathJax"
        context.evaluateScript("""
        var console = { log: function(){}, warn: function(){}, error: function(){}, info: function(){} };
        var setTimeout = function(f){ f(); return 0; };
        var clearTimeout = function(){};
        """)
        guard let url = Bundle.main.url(forResource: "lemma-mathjax", withExtension: "js")
                ?? MathEngine.devResourceURL(),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("Lemma: bundled MathJax is missing from the app.")
        }
        context.evaluateScript(script)
        renderFn = context.objectForKeyedSubscript("lemmaRender")
        resetFn = context.objectForKeyedSubscript("lemmaReset")
    }

    private static func devResourceURL() -> URL? {
        #if !DEBUG
        return nil
        #endif
        // When run straight from `swift run`, look next to the sources.
        let here = URL(fileURLWithPath: #filePath)
        let url = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/lemma-mathjax.js")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Clears macro state and installs the given definitions (the user's
    /// preamble followed by any definitions found in a comment).
    private func enterScope(_ definitions: String) {
        if activeScope == definitions { return }
        resetFn.call(withArguments: [definitions])
        activeScope = definitions
    }

    func render(_ tex: String, display: Bool, definitions: String) -> MathResult {
        let key = "\(display ? "D" : "I")\u{1}\(definitions)\u{1}\(tex)"
        if let hit = cache[key] { return hit }
        enterScope(definitions)
        let json = renderFn.call(withArguments: [tex, display])?.toString() ?? "{}"
        let result = MathEngine.decode(json)
        if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        cache[key] = result
        return result
    }

    func invalidate() {
        cache.removeAll()
        activeScope = nil
    }

    private static func decode(_ json: String) -> MathResult {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure("Could not typeset this formula.")
        }
        if let err = obj["error"] as? String { return .failure(err) }
        guard let svg = obj["svg"] as? String, let root = SVGParser.parse(svg) else {
            return .failure("Could not typeset this formula.")
        }
        if let message = root.firstError() { return .failure(message) }
        // Root viewBox: "minX minY width height", baseline at y = 0.
        let vb = root.viewBox ?? CGRect(x: 0, y: -800, width: 1000, height: 1000)
        let ascent = max(0, -vb.minY)
        let descent = max(0, vb.maxY)
        return .ok(MathGraphic(width: vb.width, ascent: ascent, descent: descent, root: root))
    }
}
