import SwiftUI

// Parse CommonMark in Foundation. Keep the original source on each message for copying.
struct MarkdownBlock: Identifiable {
    let id: Int
    var text = AttributedString()
    var title = 0
    var code: String?
    var quote = false
    var divider = false
    var marker = ""
    var depth = 0
    var cells = [[AttributedString]]()

    static func parse(_ source: String) -> [Self] {
        let options = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: false,
            interpretedSyntax: .full)
        guard let value = try? AttributedString(markdown: source, options: options),
              !value.characters.isEmpty else { return [Self(id: 0, text: AttributedString(source))] }
        var blocks = [Self]()
        var itemIDs = Set<Int>()
        for run in value.runs {
            let parts = run.presentationIntent?.components ?? []
            var block = Self(id: parts.first?.identity ?? 0)
            var row = 0, column = 0, isTable = false
            var ordinal: Int?, itemID: Int?, ordered = false
            for part in parts {
                switch part.kind {
                case .header(let level): block.title = level
                case .blockQuote: block.quote = true
                case .thematicBreak: block.divider = true
                case .codeBlock(let language): block.code = language ?? ""
                case .listItem(let number):
                    if ordinal == nil { ordinal = number; itemID = part.identity }
                    block.depth += 1
                case .orderedList: if block.depth == 1 { ordered = true }
                case .table: isTable = true; block = Self(id: part.identity)
                case .tableRow(let n): row = n
                case .tableCell(let n): column = n
                default: break
                }
            }
            if blocks.last?.id != block.id {
                if let itemID, let ordinal, itemIDs.insert(itemID).inserted {
                    block.marker = ordered ? "\(ordinal)." : "•"
                }
                blocks.append(block)
            }
            var chunk = AttributedString(value[run.range])
            chunk.presentationIntent = nil
            if let url = chunk.link, !["http","https","mailto"].contains(url.scheme?.lowercased() ?? "") {
                chunk.link = nil
            }
            if let style = run.inlinePresentationIntent {
                if style.contains(.softBreak) || style.contains(.lineBreak) {chunk = AttributedString("\n")}
                if style.contains(.code) {
                    chunk.font = Font.system(size: 14, design: .monospaced)
                    chunk.backgroundColor = Color.secondary.opacity(0.12)
                }
            }
            let index = blocks.count - 1
            if isTable {
                // Row numbers include empty rows. Preserve column positions.
                guard row>=0, column>=0 else {continue}
                while blocks[index].cells.count <= row {blocks[index].cells.append([])}
                while blocks[index].cells[row].count <= column {blocks[index].cells[row].append(AttributedString())}
                blocks[index].cells[row][column].append(chunk)
            } else { blocks[index].text.append(chunk) }
        }
        return blocks
    }
}

struct MarkdownAnswer: View, Equatable {
    let source: String
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            ForEach(MarkdownBlock.parse(source)) { b in
                HStack(alignment:.top, spacing:8) {
                    if b.quote { RoundedRectangle(cornerRadius:2).fill(.tint.opacity(0.6)).frame(width:3) }
                    if b.depth>0 {
                        Text(verbatim:b.marker).fontWeight(.medium).foregroundStyle(.secondary)
                            .frame(minWidth:15,alignment:.trailing)
                    }
                    bodyBlock(b)
                }
                .padding(.leading,CGFloat(min(8,max(0,b.depth-1)))*18)
                .padding(.top,b.title>0 ? 12 : (b.depth>0 ? 4 : 8))
            }
        }.font(.system(size:15)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private func bodyBlock(_ b:MarkdownBlock) -> some View {
        if b.divider {Divider().padding(.vertical,4)}
        else if let lang = b.code {
            let code=String(b.text.characters)
            VStack(spacing:0) {
                HStack {
                    Text(verbatim:lang.isEmpty ? "コード":lang).lineLimit(1)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code,forType:.string)
                    } label:{Label("コピー",systemImage:"doc.on.doc")}.buttonStyle(.plain).help("コードをコピー")
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,12).padding(.vertical,8)
                Divider()
                ScrollView(.horizontal) {
                    Text(verbatim:code.hasSuffix("\n") ? String(code.dropLast()) : code)
                        .font(.system(size:13.5,design:.monospaced)).lineSpacing(4)
                        .fixedSize().padding(12)
                }
            }.background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(.quaternary))
        } else if !b.cells.isEmpty {
            ScrollView(.horizontal) {
                Grid(alignment:.leading,horizontalSpacing:0,verticalSpacing:0) {
                    ForEach(b.cells.indices,id:\.self) { r in
                        GridRow(alignment:.top) {
                            ForEach(b.cells[r].indices,id:\.self) { c in
                                Text(b.cells[r][c]).font(.system(size:14,weight:r==0 ? .semibold : .regular))
                                    .lineSpacing(3).frame(maxWidth:270,alignment:.leading)
                                    .fixedSize(horizontal:false,vertical:true).padding(.horizontal,12).padding(.vertical,8)
                            }
                        }.background(r==0 ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(r.isMultiple(of:2) ? 0.05 : 0))
                    }
                }.clipShape(RoundedRectangle(cornerRadius:8))
                    .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary))
            }
        } else {
            Text(b.text).font(b.title==0 ? .system(size:15) : .system(size:b.title==1 ? 22 : (b.title==2 ? 19 : 16), weight:.semibold))
                .lineSpacing(5).foregroundStyle(b.quote ? Color.secondary : Color.primary)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
}
