/*
 Infomaniak Mail - iOS App
 Copyright (C) 2026 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

@testable import MailCore
import Testing

@Suite struct CSSScoperTests {
    private func scope(_ css: String) -> String {
        return CSSScoper(scopeSelector: ".s").scope(css)
    }

    @Test("Prefixes every selector", arguments: [
        ("p{color:red}", ".s p {color:red}"),
        ("p, .a > b, #c{color:red}", ".s p, .s .a > b, .s #c {color:red}"),
        ("*{margin:0}", ".s * {margin:0}"),
        (":is(a, b) [title=\"x,y\"]{color:red}", ".s :is(a, b) [title=\"x,y\"] {color:red}"),
        ("> p{color:red}", ".s > p {color:red}"),
        ("bodyx, body-a{color:red}", ".s bodyx, .s body-a {color:red}")
    ])
    func prefixesSelectors(css: String, expected: String) {
        #expect(scope(css) == expected)
    }

    @Test("Maps root selectors to the wrapper", arguments: [
        ("body{color:red}", ".s {color:red}"),
        ("HTML, :root{color:red}", ".s, .s {color:red}"),
        ("html > body > p{color:red}", ".s > p {color:red}"),
        ("body>p{color:red}", ".s > p {color:red}"),
        ("html body .a{color:red}", ".s .a {color:red}"),
        ("body::before{content:''}", ".s::before {content:''}")
    ])
    func mapsRootSelectors(css: String, expected: String) {
        #expect(scope(css) == expected)
    }

    @Test("Drops selectors that could match outside the wrapper", arguments: [
        "body.dark{color:red}",
        "body:hover p{color:red}",
        "body + p{color:red}",
        "html ~ p{color:red}",
        "+ p{color:red}",
        "& p{color:red}",
        "p{color:red; & a{color:blue}}"
    ])
    func dropsUnsafeSelectors(css: String) {
        #expect(scope(css).isEmpty)
    }

    @Test("Keeps the safe selectors of a list")
    func keepsSafeSelectorsOfList() {
        #expect(scope("body.dark, p{color:red}") == ".s p {color:red}")
    }

    @Test("Scopes grouping at-rules recursively")
    func scopesGroupingRules() {
        #expect(scope("@media (max-width: 600px){body{margin:0}@supports (display:grid){p{display:grid}}}")
            == "@media (max-width: 600px) {\n.s {margin:0}\n@supports (display:grid) {\n.s p {display:grid}\n}\n}")
    }

    @Test("Drops document-global at-rules", arguments: [
        "@import url(a.css);",
        "@charset \"utf-8\";",
        "@layer base;",
        "@font-face{font-family:a;src:url(a.woff)}",
        "@keyframes a{from{opacity:0}to{opacity:1}}",
        "@page{margin:0}",
        "@media print{@font-face{font-family:a}}"
    ])
    func dropsGlobalAtRules(css: String) {
        #expect(scope(css + "p{color:red}") == ".s p {color:red}")
    }

    @Test("Ignores structural characters in comments, strings and escapes")
    func ignoresStructuralCharactersInTokens() {
        #expect(scope("/* } body{ */p{content:\"}\"}\\{{color:red}") == ".s p {content:\"}\"}\n.s \\{ {color:red}")
        #expect(scope("a{content:\"{\"}") == ".s a {content:\"{\"}")
        #expect(scope("a{content:\"x\\\r\ny\"}") == ".s a {content:\"x\\\ny\"}")
    }

    @Test("Keeps comments in selectors", arguments: [
        ("p/**/.notice{color:red}", ".s p/**/.notice {color:red}"),
        (":is(/* ) */ a), body p{color:red}", ".s :is(/* ) */ a), .s p {color:red}"),
        ("/* x */@media print{p{color:red}}", "@media print {\n.s p {color:red}\n}")
    ])
    func keepsComments(css: String, expected: String) {
        #expect(scope(css) == expected)
    }

    @Test("Drops comment-hidden combinators", arguments: ["a, /**/+ p{color:red}", "a, body /**/~ p{color:red}"])
    func dropsCommentHiddenCombinators(css: String) {
        #expect(scope(css) == ".s a {color:red}")
    }

    @Test("Ignores HTML comment markers")
    func ignoresHTMLCommentMarkers() {
        #expect(scope("<!-- p{color:red} -->") == ".s p {color:red}")
    }

    @Test("Stops at malformed CSS", arguments: [
        "p{color:red}body{color:blue",
        "p{color:red}a{content:\"x\ny\"}body{color:blue}",
        "p{color:red}/* body{color:blue}",
        "p{color:red}a{b:u\\72 l(x\"y)}body{color:blue}",
        "p{color:red}a{b:url(x[)]}body{color:blue}"
    ])
    func stopsAtMalformedCSS(css: String) {
        #expect(scope(css) == ".s p {color:red}")
    }

    @Test("Keeps url() arguments", arguments: [
        ("p{background:url(a.png)}", ".s p {background:url(a.png)}"),
        ("p{background:url(\"a}.png\")}", ".s p {background:url(\"a}.png\")}"),
        ("p{background:url(a?b[]=c{d})}a{color:red}", ".s p {background:url(a?b[]=c{d})}\n.s a {color:red}")
    ])
    func keepsURLArguments(css: String, expected: String) {
        #expect(scope(css) == expected)
    }

    @Test("Re-scopes already scoped styles")
    func rescopesScopedStyles() {
        #expect(CSSScoper(scopeSelector: ".t").scope(scope("body p{color:red}")) == ".t .s p {color:red}")
    }

    @Test("Enforces limits")
    func enforcesLimits() {
        #expect(scope(String(repeating: "p{}", count: CSSScoper.maxInputLength)).isEmpty)

        let deepCSS = String(repeating: "@media all{", count: CSSScoper.maxDepth + 1) + "p{color:red}"
            + String(repeating: "}", count: CSSScoper.maxDepth + 1)
        #expect(scope(deepCSS).isEmpty)
    }

    @Test("Never outputs a closing style tag")
    func neverClosesStyleTag() {
        #expect(scope("p{content:'</STYLE>'}").isEmpty)
    }
}
