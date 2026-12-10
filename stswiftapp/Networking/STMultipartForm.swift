import Foundation

/// Builds a `multipart/form-data` body. Text fields with the same name may be added
/// more than once; files are added with a field name, file name and MIME type.
struct STMultipartForm {
    let boundary = "Boundary-\(UUID().uuidString)"
    private(set) var body = Data()
    private var finished = false

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(_ name: String, _ value: String) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(Self.escape(name))\"\r\n\r\n")
        append(value)
        append("\r\n")
    }

    mutating func addFile(_ name: String, fileName: String, mimeType: String, data: Data) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(Self.escape(name))\"; filename=\"\(Self.escape(fileName))\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n")
    }

    /// Close the form. Call once, after the last field.
    mutating func finish() {
        guard !finished else { return }
        append("--\(boundary)--\r\n")
        finished = true
    }

    private mutating func append(_ string: String) { body.append(Data(string.utf8)) }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r\n", with: " ")
    }
}
