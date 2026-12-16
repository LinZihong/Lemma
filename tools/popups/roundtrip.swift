// Round trip for tools/popups/run.sh: ph <in.pdf> <out.pdf> [fit edit color add delete clear twice]
import PDFKit

/// NotePopups asks Lemma's Comments which notes get Lemma's icon (for PDFKit 26's note layer);
/// this harness draws nothing, so a stand-in is enough.
enum Comments { static func hasCard(_ a: PDFAnnotation) -> Bool { true } }
// ph <in.pdf> <out.pdf> [ops...]   ops: fit edit color add delete clear twice
let a = CommandLine.arguments
let doc = PDFDocument(url: URL(fileURLWithPath: a[1]))!
let ops = Set(a.dropFirst(3))
let np = NotePopups()
let t0 = Date()
np.detach(in: doc)
let tDetach = Date().timeIntervalSince(t0)
func notes() -> [PDFAnnotation] { (0..<doc.pageCount).flatMap { doc.page(at: $0)!.annotations.filter(NotePopups.isNote) } }
if ops.contains("fit") { for i in 0..<doc.pageCount { for x in doc.page(at: i)!.annotations where x.type == "Text" { let b = x.bounds; x.bounds = CGRect(x: b.minX, y: b.maxY, width: 0, height: 0) } } }
if ops.contains("edit") { for n in notes() { n.contents = (n.contents ?? "") + " ✎ édit (x) \\ ∑" } }
if ops.contains("color") { for n in notes() { n.color = .systemBlue } }
if ops.contains("delete") { if let n = notes().first { n.page?.removeAnnotation(n) } }
if ops.contains("clear") { if let n = notes().last { n.contents = nil } }
if ops.contains("add") {
  let page = doc.page(at: 0)!
  let h = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 120, height: 14), forType: .highlight, withProperties: nil)
  h.contents = "new note $x^2$ (a) é"; h.setValue(UUID().uuidString, forAnnotationKey: PDFAnnotationKey(rawValue: "/NM"))
  page.addAnnotation(h)
  let s = PDFAnnotation(bounds: CGRect(x: 30, y: 300, width: 0, height: 0), forType: .text, withProperties: nil)
  s.contents = "new sticky"; page.addAnnotation(s)
}
let t1 = Date()
var data = np.fileData(for: doc)!
let tSave = Date().timeIntervalSince(t1)
print("detach \(String(format: "%.3f", tDetach))s save \(String(format: "%.3f", tSave))s write: \(np.lastWrite) bytes \(data.count)")
if ops.contains("twice") {   // reopen the result and save it again
  let d2 = PDFDocument(data: data)!; let np2 = NotePopups(); np2.detach(in: d2)
  data = np2.fileData(for: d2)!; print("second save: \(np2.lastWrite)")
}
try! data.write(to: URL(fileURLWithPath: a[2]))
