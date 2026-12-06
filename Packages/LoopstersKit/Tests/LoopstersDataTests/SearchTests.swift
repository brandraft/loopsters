import Foundation
@testable import LoopstersData
import LoopstersDomain
import Testing

@Test(arguments: [
    ("Mitchell Hashimoto", "title:Mitchell title:Hashimoto"),
    (#""Mitchell Hashimoto" zig"#, #"title:"Mitchell Hashimoto" title:zig"#),
    ("\u{201C}Mitchell Hashimoto\u{201D}", #"title:"Mitchell Hashimoto""#),
    (".NET", "title:NET"),
    (#""node.js rocks""#, #"title:"node js rocks""#),
    ("node.js C++", "title:node title:js title:C"),
    ("foo-bar don't", "title:foo-bar title:don't"),
    ("don\u{2019}t stop", "title:don't title:stop"),
    (#"TITLE:"linux kernel" Domain:x Tag:rust Submitter:alice Commenter:bob zig"#,
     #"title:"linux kernel" domain:x tag:rust submitter:alice commenter:bob title:zig"#),
    (#"rust -tag:meta -TAG:old -async -"bad take""#,
     #"title:rust -tag:meta -tag:old -async -"bad take""#),
    ("@alice ~bob https://example.com zig", "@alice ~bob https://example.com title:zig"),
    (#""unclosed phrase"#, #"title:"unclosed phrase""#),
    (#"" "" ... -"#, ""),
    (" \n  rust  \t linux ", "title:rust title:linux"),
    ("  ", "")
])
func titlesOnlyQuery(input: String, expected: String) {
    #expect(SearchQueryFormatter.titlesOnly(input) == expected)
}

let commentSearchFixture = """
<div id="c_tx8ad4" data-shortid="tx8ad4" class="comment score_shown">
  <div class="voters"><a class="upvoter" title="10" href="/login">10</a></div>
  <div class="details"><div class="byline"><span>
    <a tabindex="-1" aria-hidden="true" href="/~alice"><img src="/avatar"></a>
    <a href="/~alice">alice</a>
    <a href="/c/tx8ad4"><time datetime="2026-06-23 07:23:47" data-at-unix="1782217427">1d</time></a></span>
    | on: <a href="/s/lz3dbc/pledging">Zig &amp; <em>friends</em></a>
  </div>
  <div role="heading" aria-level="3" class="comment_text">
    <p>One &amp; two.</p><p>See <a href="/~different">here</a>.</p><pre><code>x &lt; y
      z</code></pre>
  </div></div>
</div>
"""

@Test func parsesCommentSearchRows() throws {
    let base = URL(string: "https://lobste.rs")!
    let hits = SearchCommentParser.parse(commentSearchFixture, baseURL: base)
    #expect(hits.count == 1)
    let hit = try #require(hits.first)
    #expect(hit.shortID == "tx8ad4" && hit.storyShortID == "lz3dbc")
    #expect(hit.storyTitle == "Zig & friends")
    #expect(hit.author == "alice" && hit.score == 10)
    #expect(hit.createdAt?.timeIntervalSince1970 == 1782217427)
    #expect(hit.snippet == "One & two.\n\nSee here.\n\nx < y\n      z")
    #expect(hit.commentsURL.absoluteString == "https://lobste.rs/c/tx8ad4")
}

@Test func malformedCommentRowsDoNotContaminateLaterResults() throws {
    let invalid = [("tx8ad4", "é"), ("lz3dbc", "a-b"), ("lz3dbc", ""), ("c_tx8ad4", "c_other"),
                   (">alice</a>", "></a>"), ("class=\"comment_text\"", "class=\"other\"")]
    let rows = invalid.map { commentSearchFixture.replacingOccurrences(of: $0.0, with: $0.1) }.joined()
    let missingMetadata = commentSearchFixture
        .replacingOccurrences(of: "1782217427", with: "invalid")
        .replacingOccurrences(of: "title=\"10\" href=\"/login\">10", with: "title=\"~\" href=\"/login\">~")
    let hits = SearchCommentParser.parse(rows + missingMetadata, baseURL: URL(string: "https://lobste.rs")!)
    #expect(hits.count == 1)
    let hit = try #require(hits.first)
    #expect(hit.createdAt == nil && hit.score == nil)
    #expect(hit.author == "alice")
}

@Test func commentParserHandlesNestingFallbacksAndHrefs() throws {
    let html = """
    <div id="c_ab12cd" data-shortid="ab12cd" class="comment">
      <div class="voters"><a class="upvoter" title="7" href="/login"></a></div>
      <div class="details"><div class="byline">
        <a href="https://lobste.rs/~firstuser">firstuser</a>
        <a href="/~seconduser">seconduser</a>
        <time datetime="2026-06-23T07:23:47Z">1d</time>
        <a href="https://lobste.rs/s/st99xy#c_ab12cd">Story With Fragment</a>
      </div>
      <div class="comment_text">
        <div class="comment_text"><p>Nested text</p></div>
      </div></div>
    </div>
    <div id="c_ws0001" data-shortid="ws0001" class="comment">
      <div class="details"><div class="byline">
        <a href="/~alice">alice</a>
        <a href="/s/st99xy?page=2">Whitespace Only</a>
      </div>
      <div class="comment_text"><pre><code>   \n  </code></pre></div></div>
    </div>
    """
    let hits = SearchCommentParser.parse(html, baseURL: URL(string: "https://lobste.rs")!)
    #expect(hits.count == 1)
    let hit = try #require(hits.first)
    #expect(hit.shortID == "ab12cd" && hit.storyShortID == "st99xy")
    #expect(hit.storyTitle == "Story With Fragment")
    #expect(hit.author == "firstuser" && hit.score == 7)
    #expect(hit.createdAt != nil)
    #expect(hit.snippet == "Nested text")
}
