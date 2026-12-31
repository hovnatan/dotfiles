-- fold.lua -- pandoc filter of md_view.sh: the structure page.html draws, decided here so that the page's
-- script and style only show it.
--
--   sections  each heading's section is a <details class="fold">, its depth in data-level (for the keys) and
--             --level (for the style), its text in a <div class="fold-body">. A lone level-1 heading is the
--             page's title: it and the text under it stay outside any fold. The section's id stays on the
--             <details>, so a link to "#section" still has its target.
--   tables    a cell stays on one line unless it is long: over 20 characters it is class "wraps" and may
--             break when the table is short of room, over 40 it is class "prose" and keeps a width of its
--             own. A last row named total, sum, mean, average or all is the table's foot, which no sort
--             moves.

local FOOT_NAMES = { total = true, sum = true, mean = true, average = true, all = true }
local WRAPS_OVER, PROSE_OVER = 20, 40

local function fold(blocks, depth, title_level)
  local out = pandoc.List()
  for _, block in ipairs(blocks) do
    local header = block.t == "Div" and block.classes:includes("section") and block.content[1]
    if header and header.t == "Header" then
      local rest = pandoc.List(block.content)
      rest:remove(1)
      if header.level == title_level then
        header.identifier = block.identifier
        out:insert(header)
        out:extend(fold(rest, depth, title_level))
      else
        local open = '<details class="fold" id="%s" data-level="%d" style="--level:%d"><summary>'
        out:insert(pandoc.RawBlock("html", open:format(block.identifier, depth, depth)))
        out:insert(header)
        out:insert(pandoc.RawBlock("html", "</summary>"))
        out:insert(pandoc.Div(fold(rest, depth + 1, title_level), pandoc.Attr("", { "fold-body" })))
        out:insert(pandoc.RawBlock("html", "</details>"))
      end
    else
      out:insert(block)
    end
  end
  return out
end

local function mark_long(rows)
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      local length = utf8.len(pandoc.utils.stringify(cell.contents))
      if length > WRAPS_OVER then
        cell.attr.classes:insert(length > PROSE_OVER and "prose" or "wraps")
      end
    end
  end
end

local function is_foot_row(row)
  local label = pandoc.utils.stringify(row.cells[1].contents):lower()
  local first_word, next_char = label:match("^(%a+)(.?)")
  local is_hyphenated_name = next_char == "-"
  return FOOT_NAMES[first_word] and not is_hyphenated_name
end

function Table(tbl)
  local rows = #tbl.bodies == 1 and tbl.bodies[1].body
  if rows and #rows > 1 and #tbl.foot.rows == 0 then
    if is_foot_row(rows[#rows]) then
      tbl.foot.rows:insert(rows:remove())
    end
  end
  mark_long(tbl.head.rows)
  for _, body in ipairs(tbl.bodies) do
    mark_long(body.head)
    mark_long(body.body)
  end
  mark_long(tbl.foot.rows)
  return tbl
end

function Pandoc(doc)
  local titles = {}
  for _, block in ipairs(doc.blocks) do
    if block.t == "Header" and block.level == 1 then
      table.insert(titles, pandoc.utils.stringify(block.content))
    end
  end
  doc.meta.pagetitle = #titles == 1 and titles[1] or pandoc.path.filename(PANDOC_STATE.input_files[1])
  local sections = pandoc.utils.make_sections(false, nil, doc.blocks)
  doc.blocks = fold(sections, 1, #titles == 1 and 1 or 0)
  return doc
end
