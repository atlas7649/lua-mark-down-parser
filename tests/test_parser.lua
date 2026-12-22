package.path = "./?.lua;./?/init.lua;" .. package.path

local parser = require("parser")

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error((message or "assertion failed") .. "\nexpected: " .. expected .. "\nactual:   " .. actual)
    end
end

local function assert_contains(haystack, needle, message)
    if not haystack:find(needle, 1, true) then
        error((message or "assertion failed") .. "\nexpected to find: " .. needle .. "\nactual:\n" .. haystack)
    end
end

assert_eq(parser.parse("# Hello"), "<h1>Hello</h1>")
assert_eq(parser.inline("**bold** and *italic*"), "<strong>bold</strong> and <em>italic</em>")
assert_eq(parser.inline("[text](http://example.com)"), '<a href="http://example.com">text</a>')
assert_eq(parser.inline("`a < b`"), "<code style='white-space: pre;'>a &lt; b</code>")
assert_eq(parser.inline("\\*literal\\*"), "*literal*")

assert_eq(parser.inline("`*not bold*`"), "<code style='white-space: pre;'>*not bold*</code>")
assert_eq(parser.inline("`~~no strike~~`"), "<code style='white-space: pre;'>~~no strike~~</code>")
assert_eq(parser.inline("``a`b``"), "<code style='white-space: pre;'>a`b</code>")
assert_eq(parser.inline("```a``b````"), "<code style='white-space: pre;'>a``b</code>`")

local nested = parser.parse("> > nested")
assert_contains(nested, "<blockquote>\n<blockquote>\nnested")

local task_markdown = "- [ ] todo\n- [x] done\n- [X] done2"
local task_html = parser.parse(task_markdown)
assert_contains(task_html, "<input type='checkbox' disabled> todo")
assert_contains(task_html, "<input type='checkbox' checked disabled> done")
assert_contains(task_html, "<input type='checkbox' checked disabled> done2")

local fenced = parser.parse("```\nhello\nworld\n```")
assert_contains(fenced, "<pre><code class=\"\">")
assert_contains(fenced, "hello")
assert_contains(fenced, "world")

local tilde_fenced = parser.parse("~~~\nhello\nworld\n~~~")
assert_contains(tilde_fenced, "<pre><code class=\"\">")
assert_contains(tilde_fenced, "hello")
assert_contains(tilde_fenced, "world")

local tilde_lang_fence = parser.parse("~~~lua\nvalue\n~~~")
assert_contains(tilde_lang_fence, "<pre><code class=\"lua\">")
assert_contains(tilde_lang_fence, "value")

local indented = parser.parse("    hello\n    world")
assert_contains(indented, "<pre><code>")
assert_contains(indented, "hello")
assert_contains(indented, "world")

assert_eq(parser.parse("---"), "<hr />")
assert_eq(parser.parse("***"), "<hr />")
assert_eq(parser.parse("___"), "<hr />")

local table_md = "| a | b |\n|---|---|\n| 1 | 2 |"
local table_html = parser.parse(table_md)
assert_contains(table_html, "<table>")
assert_contains(table_html, "<th>a</th>")
assert_contains(table_html, "<td>1</td>")

local aligned_table = parser.parse("| a | b |\n|:---:|---:|\n| 1 | 2 |")
assert_contains(aligned_table, "<th>a</th>")
assert_contains(aligned_table, "<td>2</td>")

local quote_then_list = parser.parse("> quote\n- item")
assert_contains(quote_then_list, "</blockquote>")

local indented_fence = parser.parse("  ```lua\nvalue\n  ```")
assert_contains(indented_fence, "<pre><code class=\"lua\">")
assert_contains(indented_fence, "value")

local spaced_header = parser.parse("  ## Hello")
assert_contains(spaced_header, "<h2>Hello</h2>")

assert_eq(parser.inline("<b>text</b>"), "&lt;b&gt;text&lt;/b&gt;")
assert_contains(parser.parse("Hello <b>world</b>"), "&lt;b&gt;world&lt;/b&gt;")
assert_eq(parser.parse("  ## Hello  "), "<h2>Hello</h2>")
assert_eq(parser.parse("  Hello  \n  ====  "), "<h1>Hello</h1>")

local separated_lists = parser.parse("- a\n\n- b")
assert_contains(separated_lists, "</ul>\n<ul>")

local consecutive_list = parser.parse("- a\n- b")
assert_eq(consecutive_list, "<ul>\n<li>a</li>\n<li>b</li>\n</ul>")

assert_eq(parser.inline("~~text~~"), "<del>text</del>")
assert_eq(parser.inline("~~a~~ and ~~b~~"), "<del>a</del> and <del>b</del>")
assert_eq(parser.inline("~~a~b~~"), "<del>a~b</del>")
assert_eq(parser.inline("~~*text*~~"), "<del><em>text</em></del>")
assert_eq(parser.inline("**bold *italic* bold**"), "<strong>bold <em>italic</em> bold</strong>")
assert_eq(parser.inline("*italic **bold** italic*"), "<em>italic <strong>bold</strong> italic</em>")
assert_eq(parser.parse("## Hello ##"), "<h2>Hello</h2>")
assert_eq(parser.parse("# C#"), "<h1>C#</h1>")

assert_eq(parser.parse(nil), "")
assert_eq(parser.parse(123), "<p>123</p>")
assert_eq(parser.inline(nil), "")
assert_eq(parser.inline(42), "42")
assert_eq(parser.inline("`\\*not emphasis*`"), "<code style='white-space: pre;'>\\*not emphasis*</code>")

local code_then_list = parser.parse("```\nhello\n```\n- item")
assert_contains(code_then_list, "</code></pre>\n<ul>")
assert_contains(code_then_list, "<li>item</li>")

assert_eq(parser.inline("*not bold*"), "<em>not bold</em>")
assert_eq(parser.inline("**and**"), "<strong>and</strong>")
assert_eq(parser.inline("~~not~~"), "<del>not</del>")

assert_eq(parser.inline("\\a"), "\\a")
assert_eq(parser.inline("a\r\nb"), "a\nb")

assert_eq(parser.inline("``a`"), "``a`")
assert_eq(parser.inline("```"), "```")

assert_eq(parser.parse("3. three\n4. four"), "<ol start=\"3\">\n<li>three</li>\n<li>four</li>\n</ol>")
assert_eq(parser.parse("1. one"), "<ol>\n<li>one</li>\n</ol>")

local not_table = parser.parse("| a | b |\n|--|--|\n| 1 | 2 |")
assert_eq(not_table, "<p>| a | b |</p>\n<p>|--|--|</p>\n<p>| 1 | 2 |</p>")

local indented_not_list = parser.parse("    - item")
assert_eq(indented_not_list, "<pre><code>\n- item\n</code></pre>")

-- Additional list markers
assert_eq(parser.parse("* star"), "<ul>\n<li>star</li>\n</ul>")
assert_eq(parser.parse("+ plus"), "<ul>\n<li>plus</li>\n</ul>")
assert_eq(parser.parse("1) one"), "<ol>\n<li>one</li>\n</ol>")
assert_eq(parser.parse("3) three\n4) four"), "<ol start=\"3\">\n<li>three</li>\n<li>four</li>\n</ol>")

-- Escaped pipes in table cells are preserved as cell content.
local escaped_pipe_table = parser.parse("| a\\|b | c |\n|---|---|\n| 1 | 2 |")
assert_contains(escaped_pipe_table, "<th>a|b</th>")

-- Setext headers must not consume list, blockquote, or table lines.
assert_eq(parser.parse("- item\n---"), "<ul>\n<li>item</li>\n</ul>\n<hr />")
assert_eq(parser.parse("> quote\n---"), "<blockquote>\nquote\n</blockquote>\n<hr />")
assert_eq(parser.parse("Hello\n---"), "<h2>Hello</h2>")

-- A '>' that is not a blockquote marker may appear in setext heading text.
assert_eq(parser.parse("x > y\n---"), "<h2>x &gt; y</h2>")

-- Tab-indented lines remain code blocks rather than setext headers.
assert_eq(parser.parse("\tcode\n---"), "<pre><code>\ncode\n</code></pre>\n<hr />")

-- Tab-indented setext underlines remain code, not headings.
assert_eq(parser.parse("Hello\n\t---"), "<p>Hello</p>\n<pre><code>\n---\n</code></pre>")

-- ATX headings remain headings rather than setext heading text.
assert_eq(parser.parse("# Foo\n---"), "<h1>Foo</h1>\n<hr />")

-- Indented code blocks may use spaces followed by a tab.
local mixed_tab_code = parser.parse(" \thello\n \tworld")
assert_contains(mixed_tab_code, "<pre><code>")
assert_contains(mixed_tab_code, "hello")
assert_contains(mixed_tab_code, "world")

print("all parser tests passed")
