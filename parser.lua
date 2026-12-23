local parser = {}

local function html_escape(text)
    local replacements = {
        ["&"] = "&amp;",
        ["<"] = "&lt;",
        [">"] = "&gt;",
        ["\""] = "&quot;",
        ["'"] = "&#39;",
    }
    return (text:gsub("[%&<>\"']", replacements))
end

local function is_table_separator(row_text)
    local leading = row_text:match("^(%s*)") or ""
    if leading:find("\t", 1, true) then
        return false
    end
    if #leading > 3 then
        return false
    end

    local row = row_text:match("^%s*(.-)%s*$")
    if not row or not row:match("^|") then
        return false
    end

    local inner = row:gsub("^|", "")
    inner = inner:gsub("|%s*$", "")
    if inner == "" then
        return false
    end

    local pos = 1
    while pos <= #inner do
        local pipe = inner:find("|", pos, true)
        local cell = pipe and inner:sub(pos, pipe - 1) or inner:sub(pos)
        local trimmed = cell:match("^%s*(.-)%s*$")
        if not trimmed then
            return false
        end
        -- A table separator cell must contain at least three hyphens,
        -- optionally surrounded by a single alignment colon on either side.
        local core = trimmed
        if core:sub(1, 1) == ":" then
            core = core:sub(2)
        end
        if #core > 0 and core:sub(#core, #core) == ":" then
            core = core:sub(1, #core - 1)
        end
        if core == "" or not core:match("^%-+$") or #core < 3 then
            return false
        end
        if not pipe then
            break
        end
        pos = pipe + 1
    end

    return true
end

local function count_preceding_backslashes(text, pos)
    local count = 0
    local i = pos - 1
    while i >= 1 and text:sub(i, i) == "\\" do
        count = count + 1
        i = i - 1
    end
    return count
end

local function indented_code_indent(line)
    if line:sub(1, 4) == "    " then
        return "    "
    end

    local spaces = line:match("^( *)\t")
    if spaces and #spaces <= 3 then
        return spaces .. "\t"
    end

    if line:sub(1, 1) == "\t" then
        return "\t"
    end

    return nil
end

local function inline_render(text)
    if not text or text == "" then return "" end
    local res = text

    -- Inline Code: extract code spans before backslash escaping and all other
    -- inline transformations. An escaped backtick is not a code delimiter.
    -- A code span cannot cross a line boundary. Runs of backticks delimit a
    -- code span containing the same or fewer consecutive backticks.
    local code_spans = {}
    local code_index = 0
    local extracted = {}
    local i = 1
    while i <= #res do
        if res:sub(i, i) == "`" and count_preceding_backslashes(res, i) % 2 == 0 then
            local open_len = 0
            while i + open_len <= #res and res:sub(i + open_len, i + open_len) == "`" do
                open_len = open_len + 1
            end

            local closing_start = nil
            local closing_len = 0
            local search = i + open_len
            local newline_pos = res:find("\n", i, true)
            local limit = newline_pos and (newline_pos - 1) or #res
            while true do
                local pos = res:find("`", search, true)
                if not pos or pos > limit then
                    break
                end
                if count_preceding_backslashes(res, pos) % 2 == 0 then
                    local run = 0
                    while pos + run <= limit and res:sub(pos + run, pos + run) == "`" do
                        run = run + 1
                    end
                    if run >= open_len then
                        closing_start = pos
                        closing_len = run
                        break
                    end
                    search = pos + run
                else
                    search = pos + 1
                end
            end

            if closing_start then
                code_index = code_index + 1
                local code = res:sub(i + open_len, closing_start - 1)
                local token = "__CODE" .. code_index .. "__"
                code_spans[token] = "<code style='white-space: pre;'>" .. code .. "</code>"
                extracted[#extracted + 1] = token
                -- Only consume the opening run's worth of backticks from the
                -- closing run; any surplus backticks remain literal text and
                -- must not be reinterpreted as code delimiters.
                local surplus = closing_len - open_len
                if surplus > 0 then
                    extracted[#extracted + 1] = res:sub(closing_start + open_len, closing_start + closing_len - 1)
                end
                i = closing_start + closing_len
            else
                -- No matching closing run: keep the whole opening run literal so
                -- its backticks cannot accidentally open a shorter code span.
                extracted[#extracted + 1] = res:sub(i, i + open_len - 1)
                i = i + open_len
            end
        else
            extracted[#extracted + 1] = res:sub(i, i)
            i = i + 1
        end
    end
    res = table.concat(extracted)

    -- Handle escaping: \* -> *, \` -> `, \~ -> ~, etc.
    -- Only ASCII punctuation characters are escapable.
    local escapes = {}
    local i = 1
    while i <= #res do
        if res:sub(i, i) == "\\" then
            local char = res:sub(i+1, i+1)
            if char ~= "" and char ~= "\n" and char:byte() < 128 and char:match("^%p$") then
                escapes[#escapes + 1] = char
                local placeholder = "__ESC" .. #escapes .. "__"
                res = res:sub(1, i-1) .. placeholder .. res:sub(i+2)
                i = i + #placeholder
                goto continue
            end
        end
        i = i + 1
        ::continue::
    end

    -- Images: ![alt](url)
    res = res:gsub("!%[([^\n]-)%]%(([^\n]-)%)", function(alt, url) return string.format('<img src="%s" alt="%s">', url, alt) end)

    -- Hyperlinks: [text](url)
    res = res:gsub("%[([^\n]-)%]%(([^\n]-)%)", function(text, url) return string.format('<a href="%s">%s</a>', url, inline_render(text)) end)

    -- Strike-through: ~~text~~
    res = res:gsub("%~%~([^\n]-)%~%~", function(content)
        if content == "" then
            return nil
        end
        return "<del>" .. inline_render(content) .. "</del>"
    end)

    -- Bold-Italic: ***text***
    res = res:gsub("(%*%*%*([^\n]-)%*%*%*)", function(match, content)
        if content == "" then
            return match
        end
        return "<strong><em>" .. inline_render(content) .. "</em></strong>"
    end)

    -- Bold: **text**
    res = res:gsub("(%*%*([^\n]-)%*%*)", function(match, content)
        if content == "" then
            return match
        end
        return "<strong>" .. inline_render(content) .. "</strong>"
    end)

    -- Italic: *text*
    res = res:gsub("(%*([^\n]-)%*)", function(match, content)
        if content == "" then
            return match
        end
        return "<em>" .. inline_render(content) .. "</em>"
    end)

    -- Restore escaped characters
    for idx = #escapes, 1, -1 do
        local placeholder = "__ESC" .. idx .. "__"
        res = res:gsub(placeholder, function() return escapes[idx] end)
    end

    -- Restore extracted inline code spans. Longer placeholders must be restored
    -- first because shorter ones are substrings of longer ones.
    local code_tokens = {}
    for token in pairs(code_spans) do
        code_tokens[#code_tokens + 1] = token
    end
    table.sort(code_tokens, function(a, b) return #a > #b end)
    for _, token in ipairs(code_tokens) do
        res = res:gsub(token, function() return code_spans[token] end)
    end

    return res
end

function parser.inline(text)
    if text == nil then return "" end
    text = tostring(text)
    text = text:gsub("\r\n", "\n")
    text = text:gsub("\r", "\n")
    if text == "" then return "" end
    return inline_render(html_escape(text))
end

function parser.parse(text)
    if text == nil then return "" end
    text = tostring(text)
    text = text:gsub("\r\n", "\n")
    text = text:gsub("\r", "\n")

    local lines = {}
    local pos = 1
    local text_len = #text
    while pos <= text_len do
        local nl = text:find("\n", pos, true)
        if nl then
            table.insert(lines, text:sub(pos, nl - 1))
            pos = nl + 1
        else
            table.insert(lines, text:sub(pos))
            pos = text_len + 1
        end
    end
    if #lines == 0 then
        lines = {""}
    end

    local html = {}
    local in_list = false
    local list_type = nil -- 'ul' or 'ol'
    local quote_depth = 0
    local block_type = nil -- 'fenced' or 'indented'
    local fence_length = nil
    local fence_char = nil

    local function close_blocks()
        if block_type then
            table.insert(html, "</code></pre>")
            block_type = nil
            fence_length = nil
            fence_char = nil
        end
        if in_list then
            table.insert(html, "</" .. list_type .. ">")
            in_list = false
            list_type = nil
        end
        while quote_depth > 0 do
            table.insert(html, "</blockquote>")
            quote_depth = quote_depth - 1
        end
    end

    local function close_code_and_list()
        if block_type then
            table.insert(html, "</code></pre>")
            block_type = nil
            fence_length = nil
            fence_char = nil
        end
        if in_list then
            table.insert(html, "</" .. list_type .. ">")
            in_list = false
            list_type = nil
        end
    end

    local i = 1
    while i <= #lines do
        local line = lines[i]

        -- Fenced Code Block
        local fence_leading, fence_ticks = line:match("^(%s*)(```+)")
        if not fence_ticks then
            fence_leading, fence_ticks = line:match("^(%s*)(~~~+)")
        end
        if fence_leading and not fence_leading:find("\t", 1, true) and #fence_leading <= 3 and fence_ticks then
            if block_type == "fenced" then
                local rest = line:sub(#fence_leading + #fence_ticks + 1)
                if fence_leading and not fence_leading:find("\t", 1, true) and #fence_leading <= 3 and rest:match("^%s*$") and #fence_ticks >= (fence_length or 3) and fence_ticks:sub(1, 1) == fence_char then
                    table.insert(html, "</code></pre>")
                    block_type = nil
                    fence_length = nil
                    fence_char = nil
                else
                    table.insert(html, html_escape(line))
                end
            else
                close_blocks()
                local lang = line:match("^%s*" .. fence_ticks .. "%s*(%S*)") or ""
                table.insert(html, string.format("<pre><code class=\"%s\">", html_escape(lang)))
                block_type = "fenced"
                fence_length = #fence_ticks
                fence_char = fence_ticks:sub(1, 1)
            end
            goto continue
        end

        -- Indented Code Block
        local code_indent = indented_code_indent(line)
        if block_type ~= "fenced" and code_indent then
            if block_type ~= "indented" then
                close_blocks()
                table.insert(html, "<pre><code>")
                block_type = "indented"
                fence_length = nil
                fence_char = nil
            end
            local content = line:sub(#code_indent + 1)
            table.insert(html, html_escape(content))
            goto continue
        elseif block_type == "indented" and not indented_code_indent(line) and line:match("%S") then
            table.insert(html, "</code></pre>")
            block_type = nil
            fence_length = nil
            fence_char = nil
        end

        if block_type == "indented" and not line:match("%S") then
            table.insert(html, "")
            goto continue
        end

        if block_type == "fenced" then
            table.insert(html, html_escape(line))
            goto continue
        end

        if not line:match("%S") then
            close_blocks()
            goto continue
        end

        -- Headers (ATX style)
        local leading, hashes = line:match("^(%s*)(#+)")
        if leading and not leading:find("\t", 1, true) and #leading <= 3 and hashes and #hashes <= 6 then
            local rest = line:sub(#leading + #hashes + 1)
            if rest == "" or rest:match("^%s") then
                close_blocks()
                local text = rest:gsub("^%s+", ""):gsub("%s+$", "")
                text = text:gsub("%s+#+%s*$", "")
                table.insert(html, string.format("<h%d>%s</h%d>", #hashes, parser.inline(text), #hashes))
                goto continue
            end
        end

        -- Setext-style Headers (Underlined)
        local setext_stripped = line:gsub("%s", "")
        local line_is_hr = #setext_stripped >= 3 and (setext_stripped:match("^%-+$") or setext_stripped:match("^%*+$") or setext_stripped:match("^_+$"))
        local setext_leading = line:match("^(%s*)") or ""
        local setext_candidate = true
        if line:match("^%s*[-*+]%s+") or line:match("^%s*%d+[.)]%s+") then
            setext_candidate = false
        end
        if line:match("^%s*[`~][`~][`~]") then
            setext_candidate = false
        end
        -- Only an actual blockquote marker at the start of the line prevents a
        -- setext header; a '>' appearing later in the heading text is allowed.
        if line:match("^%s*>") then
            setext_candidate = false
        end
        if line:match("^%s*|") then
            setext_candidate = false
        end
        -- Tab-indented (and four-space-indented) lines are code blocks, not
        -- setext heading text.
        if line:match("^    ") or line:match("^\t") then
            setext_candidate = false
        end
        if setext_leading:find("\t", 1, true) then
            setext_candidate = false
        end
        -- ATX headings are block constructs, not paragraph text, so they
        -- cannot be reinterpreted as setext heading text.
        local atx_leading, atx_hashes = line:match("^(%s*)(#+)")
        if atx_leading and not atx_leading:find("\t", 1, true) and #atx_leading <= 3 and atx_hashes and #atx_hashes <= 6 then
            local atx_rest = line:sub(#atx_leading + #atx_hashes + 1)
            if atx_rest == "" or atx_rest:match("^%s") then
                setext_candidate = false
            end
        end
        if not setext_leading:find("\t", 1, true) and #setext_leading <= 3 and not line_is_hr and setext_candidate and line:match("%S") and i < #lines then
            local next_line = lines[i+1]
            local next_leading = next_line and next_line:match("^(%s*)") or ""
            if not next_leading:find("\t", 1, true) and #next_leading <= 3 and next_line and next_line:match("^%s*=+%s*$") then
                close_blocks()
                table.insert(html, string.format("<h1>%s</h1>", parser.inline(line:match("^%s*(.-)%s*$"))))
                i = i + 1
                goto continue
            elseif not next_leading:find("\t", 1, true) and #next_leading <= 3 and next_line and next_line:match("^%s*%-+%s*$") then
                close_blocks()
                table.insert(html, string.format("<h2>%s</h2>", parser.inline(line:match("^%s*(.-)%s*$"))))
                i = i + 1
                goto continue
            end
        end

        -- Horizontal Rule / Thematic Break
        local hr_stripped = line:gsub("%s", "")
        local hr_leading = line:match("^(%s*)") or ""
        if not hr_leading:find("\t", 1, true) and #hr_leading <= 3 and #hr_stripped >= 3 and (hr_stripped:match("^%-+$") or hr_stripped:match("^%*+$") or hr_stripped:match("^_+$")) then
            close_blocks()
            table.insert(html, "<hr />")
            goto continue
        end

        -- Tables
        local table_leading = line:match("^(%s*)") or ""
        if not table_leading:find("\t", 1, true) and #table_leading <= 3 and line:match("^%s*|") then
            close_blocks()
            local table_lines = {line}
            local j = i + 1
            while j <= #lines and lines[j]:match("^%s*|") do
                local row_leading = lines[j]:match("^(%s*)") or ""
                if row_leading:find("\t", 1, true) or #row_leading > 3 then
                    break
                end
                table.insert(table_lines, lines[j])
                j = j + 1
            end

            if #table_lines >= 2 and is_table_separator(table_lines[2]) then
                table.insert(html, "<table>")
                for row_idx, row_text in ipairs(table_lines) do
                    -- Skip separator row (e.g., |---|---| or | :---: | :---: |)
                    if row_idx == 2 and is_table_separator(row_text) then
                        goto skip_row
                    end

                    local tag = (row_idx == 1) and "th" or "td"
                    table.insert(html, "<tr>")

                    -- Remove leading/trailing whitespace, then leading and trailing pipes
                    local row = row_text:match("^%s*(.-)%s*$")
                    if row:sub(1, 1) == "|" then
                        row = row:sub(2)
                    end
                    if #row > 0 and row:sub(#row, #row) == "|" and count_preceding_backslashes(row, #row) % 2 == 0 then
                        row = row:sub(1, #row - 1)
                    end

                    -- Split by pipe manually to handle empty cells and escaped pipes
                    local cells = {}
                    local current = ""
                    local k = 1
                    while k <= #row do
                        local char = row:sub(k, k)
                        if char == "|" and count_preceding_backslashes(row, k) % 2 == 0 then
                            table.insert(cells, current)
                            current = ""
                        else
                            current = current .. char
                        end
                        k = k + 1
                    end
                    table.insert(cells, current)

                    for _, cell in ipairs(cells) do
                        table.insert(html, string.format("<%s>%s</%s>", tag, parser.inline(cell:gsub("^%s*(.-)%s*$", "%1")), tag))
                    end

                    table.insert(html, "</tr>")
                    ::skip_row::
                end
                table.insert(html, "</table>")
                i = j - 1
                goto continue
            end
        end

        -- Blockquotes
        local prefix_end = 1
        while prefix_end <= #line and (line:sub(prefix_end, prefix_end) == " " or line:sub(prefix_end, prefix_end) == ">") do
            prefix_end = prefix_end + 1
        end
        local quote_prefix = line:sub(1, prefix_end - 1)
        local current_depth = select(2, quote_prefix:gsub(">", ""))
        local first_gt = line:find(">", 1, true)
        local blockquote_allowed = first_gt ~= nil and first_gt <= 4
        if blockquote_allowed and current_depth > 0 then
            if in_list or block_type then
                close_code_and_list()
            end
            while quote_depth > current_depth do
                table.insert(html, "</blockquote>")
                quote_depth = quote_depth - 1
            end
            while quote_depth < current_depth do
                table.insert(html, "<blockquote>")
                quote_depth = quote_depth + 1
            end
            local content = line:sub(prefix_end):match("^%s*(.-)%s*$")
            table.insert(html, parser.inline(content))
            goto continue
        elseif quote_depth > 0 then
            close_blocks()
        end

        -- Lists
        local list_leading = line:match("^(%s*)") or ""
        local ul_match, ol_match
        if not list_leading:find("\t", 1, true) and #list_leading <= 3 then
            ul_match = line:match("^%s*[-*+]%s+(.-)$")
            ol_match = line:match("^%s*%d+[.)]%s+(.-)$")
        end
        if ul_match or ol_match then
            local current_type = ul_match and "ul" or "ol"
            local content = ul_match or ol_match
            content = content:gsub("^%s+", ""):gsub("%s+$", "")

            local ol_start = nil
            if current_type == "ol" then
                ol_start = tonumber(line:match("^%s*(%d+)[.)]"))
            end

            -- Close any open blockquote before starting a list.
            while quote_depth > 0 do
                table.insert(html, "</blockquote>")
                quote_depth = quote_depth - 1
            end

            -- Handle Task Lists for unordered lists. Keep the checkbox as
            -- literal HTML; only inline-render the text that follows it.
            local task_prefix = ""
            if current_type == "ul" then
                local checked = content:match("^%[%s*[xX]%s*%]%s*(.-)%s*$")
                if checked then
                    task_prefix = "<input type='checkbox' checked disabled> "
                    content = checked
                else
                    local unchecked = content:match("^%[%s* %s*%]%s*(.-)%s*$")
                    if unchecked then
                        task_prefix = "<input type='checkbox' disabled> "
                        content = unchecked
                    end
                end
            end

            if not in_list or list_type ~= current_type then
                if in_list then table.insert(html, "</" .. list_type .. ">") end
                if block_type then
                    table.insert(html, "</code></pre>")
                    block_type = nil
                    fence_length = nil
                    fence_char = nil
                end
                if current_type == "ol" and ol_start and ol_start ~= 1 then
                    table.insert(html, string.format('<ol start="%d">', ol_start))
                else
                    table.insert(html, "<" .. current_type .. ">")
                end
                in_list = true
                list_type = current_type
            end
            table.insert(html, "<li>" .. task_prefix .. parser.inline(content) .. "</li>")
            goto continue
        elseif in_list and line:match("%S") then
            table.insert(html, "</" .. list_type .. ">")
            in_list = false
            list_type = nil
        end

        -- Paragraphs
        if line:match("%S") then
            if not (quote_depth > 0) then
                close_blocks()
            end
            table.insert(html, "<p>" .. parser.inline(line:match("^%s*(.-)%s*$")) .. "</p>")
        end

        ::continue::
        i = i + 1
    end

    close_blocks()
    return table.concat(html, "\n")
end

return parser
