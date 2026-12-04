import Foundation
import LoopstersData
import LoopstersDomain
import Testing

@Test func paragraphsAndInlineFormatting() {
    let html = #"""
    <p>Hello <em>there</em>, <strong>reader</strong>.</p>
    <p><i>I</i> <b>B</b> <code>a &lt; b</code> <a title="x > y" href='https://example.org/?a=1&amp;b=2'>go <i>here</i></a></p>
    """#
    #expect(CommentHTMLParser().parse(html) == [
        .paragraph([.text("Hello "), .emphasis("there"), .text(", "), .strong("reader"), .text(".")]),
        .paragraph([.emphasis("I"), .text(" "), .strong("B"), .text(" "), .code("a < b"), .text(" "),
                    .link(text: "go here", url: URL(string: "https://example.org/?a=1&b=2")!)])
    ])
}

@Test func quotesPreformattedCodeAndLists() {
    let html = """
    <blockquote><p>A <code>quote</code></p></blockquote>
    <pre><code>  x &amp; y
    &lt;/code&gt;</code></pre>
    <ol><li>First</li><li>Second</li></ol><ul><li><b>Bullet</b></li></ul>
    """
    #expect(CommentHTMLParser().parse(html) == [
        .blockquote([.text("A "), .code("quote")]), .codeBlock("  x & y\n</code>"),
        .listItem(ordered: true, index: 1, spans: [.text("First")]),
        .listItem(ordered: true, index: 2, spans: [.text("Second")]),
        .listItem(ordered: false, index: 1, spans: [.strong("Bullet")])
    ])
}

@Test func entitiesDecodeOnce() {
    let html = "<p>&amp;lt; &lt;&gt;&quot;&#39;&#x27;&nbsp;&#9731;&#x1F680; &unknown;</p>"
    #expect(CommentHTMLParser().parse(html) == [.paragraph([.text("&lt; <>\"''\u{A0}☃🚀 &unknown;")])])
}

@Test func commonMarkWhitespaceAndRelativeLinks() {
    let html = """
    <blockquote>
    <p>Line one
    line two</p>
    </blockquote>
    <ol>
    <li>
    <p>First</p>
    </li>
    </ol>
    <pre><code>let x = 1
    </code></pre>
    <p><a href="/s/ysw16u">story</a> &mdash; it&rsquo;s here</p>
    """
    #expect(CommentHTMLParser().parse(html) == [
        .blockquote([.text("Line one line two")]),
        .listItem(ordered: true, index: 1, spans: [.text("First")]),
        .codeBlock("let x = 1"),
        .paragraph([.link(text: "story", url: URL(string: "https://lobste.rs/s/ysw16u")!), .text(" — it’s here")])
    ])
}

@Test func joinsParagraphsAndPreservesExplicitBreaks() {
    let html = "<blockquote> <p> A </p>\r\n<p> B <br> C </p> </blockquote>"
    #expect(CommentHTMLParser().parse(html) == [.blockquote([.text("A\nB\nC")])])
}
