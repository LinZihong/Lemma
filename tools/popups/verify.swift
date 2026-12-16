import CoreGraphics
import Foundation
// verify <orig.pdf> <out.pdf> [edited]: notes kept (text and order), links of out, orphans.
func name(_ d: CGPDFDictionaryRef, _ k: String) -> String? { var n: UnsafePointer<CChar>?; return CGPDFDictionaryGetName(d, k, &n) ? String(cString: n!) : nil }
func text(_ d: CGPDFDictionaryRef, _ k: String) -> String? { var s: CGPDFStringRef?; guard CGPDFDictionaryGetString(d, k, &s), let s else { return nil }; return CGPDFStringCopyTextString(s) as String? }
struct Info { var items: [[String]] = []; var notes = 0, linked = 0, orphans = 0, unlisted = 0 }
func scan(_ path: String) -> Info? {
  guard let doc = CGPDFDocument(URL(fileURLWithPath: path) as CFURL) else { return nil }
  if doc.isEncrypted && !doc.isUnlocked { _ = doc.unlockWithPassword("") }
  var info = Info()
  for p in 0..<doc.numberOfPages {
    var row: [String] = []
    guard let page = doc.page(at: p + 1)?.dictionary else { info.items.append(["?"]); continue }
    var arr: CGPDFArrayRef?; var ds: [CGPDFDictionaryRef] = []
    if CGPDFDictionaryGetArray(page, "Annots", &arr), let arr { for i in 0..<CGPDFArrayGetCount(arr) { var d: CGPDFDictionaryRef?; if CGPDFArrayGetDictionary(arr, i, &d), let d { ds.append(d) } } }
    let set = Set(ds)
    for d in ds {
      let t = name(d, "Subtype") ?? "?"
      if t == "Popup" { var par: CGPDFDictionaryRef?; if !CGPDFDictionaryGetDictionary(d, "Parent", &par) { info.orphans += 1 }; continue }
      let c = text(d, "Contents") ?? ""
      let isNote = (["Text","Highlight","Underline","StrikeOut","Squiggly"].contains(t)) && !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      row.append(t + "|" + (isNote ? c : ""))
      if isNote { info.notes += 1
        var pp: CGPDFDictionaryRef?, par: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(d, "Popup", &pp), let pp, CGPDFDictionaryGetDictionary(pp, "Parent", &par), par == d { if set.contains(pp) { info.linked += 1 } else { info.unlisted += 1 } }
      }
    }
    info.items.append(row)
  }
  return info
}
let a = CommandLine.arguments
guard let o = scan(a[1]), let n = scan(a[2]) else { print("FAIL unreadable"); exit(1) }
let edited = a.count > 3
var bad: [String] = []
if o.items.count != n.items.count { bad.append("pages \(o.items.count)->\(n.items.count)") }
else if !edited && o.items != n.items { bad.append("annotations changed") }
if n.linked != n.notes { bad.append("unlinked notes \(n.notes - n.linked)") }
if n.unlisted > 0 { bad.append("unlisted popups \(n.unlisted)") }
print((bad.isEmpty ? "OK" : "FAIL " + bad.joined(separator: ", ")) + "  notes \(o.notes)->\(n.notes) linked \(o.linked)->\(n.linked) orphans \(o.orphans)->\(n.orphans)")
