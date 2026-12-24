import Foundation
import libxml2

/// An element of a web page. The system's HTML parser builds these, and repairs broken pages.
final class Node {
    enum Child {
        case element(Node)
        case text(String)
    }

    let name: String
    let attributes: [String: String]
    let classes: [String]
    fileprivate(set) var children: [Child] = []
    private(set) weak var parent: Node?

    private init(_ name: String, _ attributes: [String: String], parent: Node?) {
        self.name = name
        self.attributes = attributes
        classes = attributes["class"]?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
        self.parent = parent
    }

    var elements: [Node] {
        children.compactMap { if case .element(let node) = $0 { node } else { nil } }
    }

    /// All text inside, exactly as written.
    var text: String {
        children.map { child in
            switch child {
            case .element(let node): node.text
            case .text(let text): text
            }
        }.joined()
    }

    /// Every element inside, including this one, in order.
    func forEach(_ body: (Node) -> Void) {
        body(self)
        for node in elements { node.forEach(body) }
    }

    /// Reading a page takes more memory for each level. Real pages stay far below this, and it stops
    /// a broken or hostile page from crashing the app.
    private static let maximumDepth = 100

    static func parse(_ data: Data) -> Node? {
        // Without a stated encoding, the parser would guess an old one.
        let encoding = String(data: data, encoding: .utf8) == nil ? nil : "UTF-8"
        let options = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        guard !data.isEmpty, data.count < Int(Int32.max), let document = data.withUnsafeBytes({ bytes in
            htmlReadMemory(bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count), nil, encoding, Int32(options))
        }) else { return nil }
        defer { xmlFreeDoc(document) }
        return xmlDocGetRootElement(document).map { node($0, parent: nil, depth: 0) }
    }

    private static func node(_ source: xmlNodePtr, parent: Node?, depth: Int) -> Node {
        var attributes: [String: String] = [:]
        var next = source.pointee.properties
        while let attribute = next {
            let name = String(cString: attribute.pointee.name).lowercased()
            var value = "", part = attribute.pointee.children
            while let current = part {
                if let content = current.pointee.content { value += String(cString: content) }
                part = current.pointee.next
            }
            if attributes[name] == nil { attributes[name] = value }
            next = attribute.pointee.next
        }
        let result = Node(String(cString: source.pointee.name).lowercased(), attributes, parent: parent)
        var child = source.pointee.children
        while let current = child {
            switch current.pointee.type {
            case XML_ELEMENT_NODE:
                let inner = node(current, parent: result, depth: depth + 1)
                // Too deep to keep as it is, but the text still counts.
                result.children.append(depth < maximumDepth ? .element(inner) : .text(inner.text))
            case XML_TEXT_NODE, XML_CDATA_SECTION_NODE:
                if let content = current.pointee.content { result.children.append(.text(String(cString: content))) }
            default: break
            }
            child = current.pointee.next
        }
        return result
    }
}
