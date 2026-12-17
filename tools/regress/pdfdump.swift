// pdfdump <file.pdf>: what a PDF holds that Lemma is responsible for, one line per item, read with
// Core Graphics (not PDFKit), so two files can be compared with diff. Left out because they change
// on every save whatever the code does: modification and creation dates (/M, /CreationDate),
// unique names (/NM), object numbers and byte offsets. Appearance streams are given as a hash.
import CoreGraphics
import CryptoKit
import Foundation

func name(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    var n: UnsafePointer<CChar>?
    return CGPDFDictionaryGetName(d, k, &n) ? String(cString: n!) : nil
}
func text(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    var s: CGPDFStringRef?
    guard CGPDFDictionaryGetString(d, k, &s), let s else { return nil }
    return CGPDFStringCopyTextString(s) as String?
}
func number(_ v: CGPDFReal) -> String { String(format: "%.2f", v) }
func numbers(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    var arr: CGPDFArrayRef?
    guard CGPDFDictionaryGetArray(d, k, &arr), let arr else { return nil }
    var out: [String] = []
    for i in 0..<CGPDFArrayGetCount(arr) {
        var r: CGPDFReal = 0
        out.append(CGPDFArrayGetNumber(arr, i, &r) ? number(r) : "?")
    }
    return "[" + out.joined(separator: " ") + "]"
}
func integer(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    var i: CGPDFInteger = 0
    return CGPDFDictionaryGetInteger(d, k, &i) ? String(i) : nil
}
func boolean(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    var b: CGPDFBoolean = 0
    return CGPDFDictionaryGetBoolean(d, k, &b) ? (b != 0 ? "true" : "false") : nil
}
func streamHash(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
    // /AP << /N stream >>: hash of the normal appearance's decoded bytes.
    var ap: CGPDFDictionaryRef?, s: CGPDFStreamRef?
    guard CGPDFDictionaryGetDictionary(d, k, &ap), let ap, CGPDFDictionaryGetStream(ap, "N", &s), let s else { return nil }
    var format: CGPDFDataFormat = .raw
    guard let data = CGPDFStreamCopyData(s, &format) as Data? else { return "unreadable" }
    return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
}
func show(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\n", with: "\\n") }

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
guard let doc = CGPDFDocument(URL(fileURLWithPath: path) as CFURL) else { print("unreadable"); exit(1) }
if doc.isEncrypted && !doc.isUnlocked { _ = doc.unlockWithPassword("") }
print("pages \(doc.numberOfPages) encrypted \(doc.isEncrypted)")
if let info = doc.info {
    for k in ["LemmaMacros", "Title", "Author"] { if let v = text(info, k) { print("info /\(k) \(show(v))") } }
}
for p in 1...max(doc.numberOfPages, 1) where doc.numberOfPages > 0 {
    guard let page = doc.page(at: p)?.dictionary else { print("page \(p) unreadable"); continue }
    var arr: CGPDFArrayRef?
    guard CGPDFDictionaryGetArray(page, "Annots", &arr), let arr else { continue }
    var annots: [CGPDFDictionaryRef] = []
    for i in 0..<CGPDFArrayGetCount(arr) {
        var d: CGPDFDictionaryRef?
        if CGPDFArrayGetDictionary(arr, i, &d), let d { annots.append(d) }
    }
    for (i, d) in annots.enumerated() {
        var line = "p\(p) #\(i) \(name(d, "Subtype") ?? "?")"
        for k in ["Rect", "QuadPoints", "C", "IC", "LemmaCard"] { if let v = numbers(d, k) { line += " \(k)=\(v)" } }
        for k in ["F"] { if let v = integer(d, k) { line += " \(k)=\(v)" } }
        for k in ["Open"] { if let v = boolean(d, k) { line += " \(k)=\(v)" } }
        for k in ["Name", "IT"] { if let v = name(d, k) { line += " \(k)=\(v)" } }
        for k in ["T", "Contents", "DA"] { if let v = text(d, k) { line += " \(k)=\"\(show(v))\"" } }
        // Links between a note and its popup, as positions on this page (-1: not listed on it).
        var other: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(d, "Popup", &other), let other {
            line += " Popup=#\(annots.firstIndex(of: other) ?? -1)"
            var back: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(other, "Parent", &back), let back { line += back == d ? "<->" : "->other" }
        }
        if CGPDFDictionaryGetDictionary(d, "Parent", &other), let other { line += " Parent=#\(annots.firstIndex(of: other) ?? -1)" }
        if let h = streamHash(d, "AP") { line += " AP=\(h)" }
        print(line)
    }
}
