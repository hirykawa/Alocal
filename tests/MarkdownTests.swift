import SwiftUI
@main struct MarkdownTests {
    static func main() {
        let input = """
        ## 結論
        **概要** と `let` と [詳細](https://example.org)
        次の行

        1. ひとつ
        2. ふたつ
           - 内訳

        > 引用

        |項目|内容|
        |---|---|
        |A|**太字**|

        ```swift
        let s = "**"
        ```
        """
        let blocks = MarkdownBlock.parse(input)
        precondition(blocks.first?.title == 2)
        precondition(String(blocks[1].text.characters) == "概要 と let と 詳細\n次の行")
        precondition(blocks[1].text.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        precondition(blocks[1].text.runs.contains { $0.link?.host == "example.org" })
        precondition(blocks.filter{$0.depth>0}.map{$0.marker} == ["1.","2.","•"])
        precondition(blocks.contains{$0.quote})
        let table = blocks.first{!$0.cells.isEmpty}!
        precondition(String(table.cells[1][1].characters) == "太字")
        precondition(blocks.last?.code == "swift")
        precondition(String(blocks.last!.text.characters).contains("**"))
        precondition(MarkdownBlock.parse("[example](file:///tmp/test)").first?.text.link == nil)
        for i in input.indices { _ = MarkdownBlock.parse(String(input[...i])) }
        print("Markdown and all streaming prefixes passed")
    }
}
