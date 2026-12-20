import Foundation

/// Format detection and starter templates for draw.io / Topograph whiteboard XML documents (`.drawio` / `.topograph`).
public enum WhiteboardSupport {
    public static let extensions: Set<String> = ["drawio", "topograph"]

    /// Quickly inspects XML content prefix to determine whether it is a draw.io mxGraph document.
    public static func isWhiteboardContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let sample = String(trimmed.prefix(2048)).lowercased()
        return sample.contains("<mxfile") || sample.contains("<mxgraphmodel")
    }

    public static let blankWhiteboardXML = """
    <mxfile host="Topograph" version="1.0">
      <diagram id="page-1" name="Page-1">
        <mxGraphModel dx="1200" dy="800" grid="1" gridSize="20" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="1600" pageHeight="1000">
          <root>
            <mxCell id="0" />
            <mxCell id="1" parent="0" />
          </root>
        </mxGraphModel>
      </diagram>
    </mxfile>
    """

    public static let starterArchitectureXML = """
    <mxfile host="Topograph" version="2.0">
      <diagram id="page-1" name="System Architecture">
        <mxGraphModel dx="1200" dy="800" grid="1" gridSize="20" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="0" pageScale="1" pageWidth="1600" pageHeight="1000">
          <root>
            <mxCell id="0" />
            <mxCell id="1" parent="0" />
            <mxCell id="wb-actor" value="End User" style="shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;html=1;fillColor=#f8fafc;strokeColor=#334155;strokeWidth=1.5;fontSize=12;fontColor=#0f172a;" vertex="1" parent="1">
              <mxGeometry x="60" y="210" width="52" height="82" as="geometry" />
            </mxCell>
            <mxCell id="wb-client" value="Client App&#xa;(Web / Mobile)" style="rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#eff6ff;strokeColor=#2563eb;strokeWidth=1.5;shadow=1;fontSize=13;fontColor=#0f172a;topographIcon=mobile;" vertex="1" parent="1">
              <mxGeometry x="180" y="214" width="160" height="74" as="geometry" />
            </mxCell>
            <mxCell id="wb-gw" value="API Gateway&#xa;Auth + Rate Limit" style="rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#f5f3ff;strokeColor=#7c3aed;strokeWidth=1.5;shadow=1;fontSize=13;fontColor=#0f172a;topographIcon=gateway;" vertex="1" parent="1">
              <mxGeometry x="420" y="214" width="170" height="74" as="geometry" />
            </mxCell>
            <mxCell id="wb-platform" value="Core Platform Boundary" style="swimlane;container=1;startSize=28;rounded=1;arcSize=8;fillColor=#f8fafc;strokeColor=#94a3b8;strokeWidth=1.5;dashed=1;fontSize=13;fontColor=#334155;fontStyle=1;" vertex="1" parent="1">
              <mxGeometry x="670" y="70" width="470" height="360" as="geometry" />
            </mxCell>
            <mxCell id="wb-core" value="Order Service&#xa;REST / gRPC" style="rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#ecfdf5;strokeColor=#16a34a;strokeWidth=1.5;shadow=1;fontSize=13;fontColor=#0f172a;topographIcon=service;" vertex="1" parent="wb-platform">
              <mxGeometry x="30" y="144" width="170" height="74" as="geometry" />
            </mxCell>
            <mxCell id="wb-db" value="PostgreSQL DB&#xa;Primary Store" style="shape=cylinder3;whiteSpace=wrap;html=1;fillColor=#fffbeb;strokeColor=#d97706;strokeWidth=1.5;shadow=1;fontSize=13;fontColor=#0f172a;topographIcon=database;" vertex="1" parent="wb-platform">
              <mxGeometry x="280" y="48" width="160" height="80" as="geometry" />
            </mxCell>
            <mxCell id="wb-cache" value="Redis Cache&#xa;Session &amp; Hot Keys" style="rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#fef2f2;strokeColor=#dc2626;strokeWidth=1.5;shadow=1;fontSize=13;fontColor=#0f172a;topographIcon=cache;" vertex="1" parent="wb-platform">
              <mxGeometry x="280" y="152" width="160" height="68" as="geometry" />
            </mxCell>
            <mxCell id="wb-kafka" value="Kafka Event Bus&#xa;Async Events" style="rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#f1f5f9;strokeColor=#475569;strokeWidth=1.5;dashed=1;fontSize=13;fontColor=#0f172a;topographIcon=queue;" vertex="1" parent="wb-platform">
              <mxGeometry x="280" y="252" width="160" height="68" as="geometry" />
            </mxCell>
            <mxCell id="wb-e0" value="UI" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#475569;strokeWidth=1.5;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-actor" target="wb-client">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
            <mxCell id="wb-e1" value="HTTPS" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#2563eb;strokeWidth=1.5;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-client" target="wb-gw">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
            <mxCell id="wb-e2" value="JWT" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#7c3aed;strokeWidth=1.5;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-gw" target="wb-core">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
            <mxCell id="wb-e3" value="SQL" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#d97706;strokeWidth=1.5;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-core" target="wb-db">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
            <mxCell id="wb-e4" value="Cache" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#dc2626;strokeWidth=1.5;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-core" target="wb-cache">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
            <mxCell id="wb-e5" value="Publish" style="edgeStyle=orthogonalEdgeStyle;rounded=1;strokeColor=#475569;strokeWidth=1.5;dashed=1;endArrow=classic;fontSize=11;fontColor=#334155;" edge="1" parent="1" source="wb-core" target="wb-kafka">
              <mxGeometry relative="1" as="geometry" />
            </mxCell>
          </root>
        </mxGraphModel>
      </diagram>
    </mxfile>
    """
}

/// Validates draw.io / Topograph whiteboard XML documents with line-numbered errors.
public enum WhiteboardXMLValidator {
    private final class Delegate: NSObject, XMLParserDelegate {
        var rootElementName: String?
        var rootLineNumber: Int = 1
        var parseError: Error?
        var parseErrorLine: Int = 1

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if rootElementName == nil {
                rootElementName = qName ?? elementName
                rootLineNumber = max(1, parser.lineNumber)
            }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            if self.parseError == nil {
                self.parseError = parseError
                self.parseErrorLine = max(1, parser.lineNumber)
            }
        }
    }

    public static func validate(_ xml: String) -> DiagramSyntaxError? {
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "Whiteboard XML document is empty.")
        }
        guard let data = xml.data(using: .utf8) else {
            return DiagramSyntaxError(line: 1, message: "Document is not valid UTF-8 XML.")
        }

        let parser = XMLParser(data: data)
        let delegate = Delegate()
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false

        if !parser.parse() {
            let line = max(1, delegate.parseErrorLine)
            let rawMsg = delegate.parseError?.localizedDescription ?? "Malformed XML document."
            let cleaned = rawMsg
                .replacingOccurrences(of: "The operation couldn’t be completed. ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return DiagramSyntaxError(line: line, message: cleaned.isEmpty ? "Malformed XML document." : cleaned)
        }

        guard let rootName = delegate.rootElementName else {
            return DiagramSyntaxError(line: 1, message: "No root XML element found.")
        }

        let localName: String
        if let colon = rootName.lastIndex(of: ":") {
            localName = String(rootName[rootName.index(after: colon)...]).lowercased()
        } else {
            localName = rootName.lowercased()
        }

        if localName != "mxfile" && localName != "mxgraphmodel" {
            return DiagramSyntaxError(
                line: delegate.rootLineNumber,
                message: "Root element must be <mxfile> or <mxGraphModel> (found <\(rootName)>)."
            )
        }

        return nil
    }
}
