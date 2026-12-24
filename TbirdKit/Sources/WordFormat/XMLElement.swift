import Foundation

/// A piece of XML, with names as written in the file, such as "w:p".
final class Element {
    let name: String
    let attributes: [String: String]
    private(set) var children: [Element] = []
    private(set) var text = ""

    init(_ name: String, _ attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
    }

    /// The first child with a name.
    subscript(_ name: String) -> Element? { children.first { $0.name == name } }

    func all(_ name: String) -> [Element] { children.filter { $0.name == name } }

    /// The `w:val` attribute, which holds most of Word's values.
    var value: String? { attributes["w:val"] }

    /// Whether anything inside, at any depth, has a name.
    func contains(_ name: String) -> Bool { first(name) != nil }

    func first(_ name: String) -> Element? {
        for child in children {
            if child.name == name { return child }
            if let found = child.first(name) { return found }
        }
        return nil
    }

    static func parse(_ data: Data) -> Element? {
        // Word files never declare their own entities. Refusing them avoids known attacks.
        if data.range(of: Data("<!DOCTYPE".utf8)) != nil { return nil }
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        return parser.parse() ? builder.root : nil
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: Element?
        private var open: [Element] = []

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            // Real files are nowhere near this deep. A hostile one could overflow the stack later.
            guard open.count < 400 else { return parser.abortParsing() }
            let element = Element(name, attributes)
            open.last?.children.append(element)
            if root == nil { root = element }
            open.append(element)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            open.removeLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            open.last?.text += string
        }
    }
}
