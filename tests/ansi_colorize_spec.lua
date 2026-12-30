vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/ansi-colorize.lua")

local ansi = require("ansi-colorize")
local ns = vim.api.nvim_create_namespace("ansi-colorize")

local function assert_eq(actual, expected, label)
  if actual ~= expected then
    error(string.format("%s: expected %q, got %q", label, expected, actual))
  end
end

local function new_buf(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  return bufnr
end

local function marks(bufnr)
  return vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
end

local function has_detail(bufnr, key, value)
  for _, mark in ipairs(marks(bufnr)) do
    if mark[4][key] == value then
      return true
    end
  end
  return false
end

local function has_highlight(bufnr, key, value)
  for _, mark in ipairs(marks(bufnr)) do
    local group = mark[4].hl_group
    if group and vim.api.nvim_get_hl(0, { name = group })[key] == value then
      return true
    end
  end
  return false
end

assert_eq(require("term-color-parser"), ansi, "lazy.nvim main module alias")

local bufnr = new_buf({ "\27[31mred\27[0m plain \27[38;5;45mblue\27[0m" })
ansi.colorize(bufnr)
assert_eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], "\27[31mred\27[0m plain \27[38;5;45mblue\27[0m", "conceal keeps text")

assert(#marks(bufnr) >= 4, "conceal mode should create extmarks")
assert(has_detail(bufnr, "conceal", ""), "conceal mode should hide escape sequences")
assert_eq(vim.api.nvim_get_option_value("conceallevel", { win = 0 }), 2, "conceallevel is set")
assert_eq(vim.api.nvim_get_option_value("concealcursor", { win = 0 }), "nvic", "concealcursor is set")

local later_window = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(later_window, 0, -1, false, { "\27[31mred\27[0m" })
ansi.colorize(later_window)
vim.cmd.tabnew()
vim.api.nvim_set_option_value("conceallevel", 0, { win = 0 })
vim.api.nvim_win_set_buf(0, later_window)
assert_eq(vim.api.nvim_get_option_value("conceallevel", { win = 0 }), 2, "conceallevel is set in later windows")
vim.cmd.tabclose()

local stripped = new_buf({ "x\27[1;4;38;2;1;2;3mstyled\27[22;24;39my" })
ansi.strip(stripped)
assert_eq(vim.api.nvim_buf_get_lines(stripped, 0, -1, false)[1], "xstyledy", "strip removes escapes")

local empty_param = new_buf({ "\27[;31mred\27[0m" })
ansi.strip(empty_param)
assert_eq(vim.api.nvim_buf_get_lines(empty_param, 0, -1, false)[1], "red", "empty sgr params are accepted")

local visual_styles = new_buf({ "\27[9mstrike\27[29m \27[4:3;58;2;1;2;3mcurly\27[0m" })
ansi.colorize(visual_styles)
assert(has_highlight(visual_styles, "strikethrough", true), "strikethrough is highlighted")
assert(has_highlight(visual_styles, "undercurl", true), "underline styles are highlighted")
assert(has_highlight(visual_styles, "sp", 0x010203), "underline colors are highlighted")

ansi.clear(stripped)
assert_eq(#marks(stripped), 0, "clear removes extmarks")

local malformed = new_buf({ "before \27[not-sgr after \27[999mstill here" })
ansi.colorize(malformed)
assert_eq(vim.api.nvim_buf_get_lines(malformed, 0, -1, false)[1], "before \27[not-sgr after \27[999mstill here", "malformed input is stable")

local command_current = new_buf({ "\27[32mgreen\27[0m" })
vim.cmd("AnsiColorize")
assert_eq(vim.api.nvim_buf_get_lines(command_current, 0, -1, false)[1], "\27[32mgreen\27[0m", "command defaults to current buffer")
assert(has_detail(command_current, "conceal", ""), "command applies conceal mode")

local command_other = new_buf({ "stay raw" })
local target = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(target, 0, -1, false, { "\27[33myellow\27[0m" })
vim.cmd("AnsiColorize " .. target)
assert_eq(vim.api.nvim_buf_get_lines(command_other, 0, -1, false)[1], "stay raw", "buffer argument does not touch current buffer")
assert(has_detail(target, "conceal", ""), "buffer argument colorizes target buffer")

local command_bang = new_buf({ "\27[34mblue\27[0m" })
vim.cmd("AnsiColorize!")
assert_eq(vim.api.nvim_buf_get_lines(command_bang, 0, -1, false)[1], "blue", "bang command strips current buffer")

-- Colours survive :colorscheme (which runs :hi clear).
local survives = new_buf({ "\27[38;2;1;2;3mrgb\27[0m" })
ansi.colorize(survives)
vim.cmd("hi clear")
vim.api.nvim_exec_autocmds("ColorScheme", {})
assert(has_highlight(survives, "fg", 0x010203), "highlights are redefined after :colorscheme")

-- SGR state carries over to following lines.
local multiline = new_buf({ "\27[31mstart", "continued", "end\27[0m", "plain" })
ansi.colorize(multiline)
local rows = {}
for _, mark in ipairs(marks(multiline)) do
  if mark[4].hl_group then rows[mark[2]] = true end
end
assert(rows[0] and rows[1] and rows[2] and not rows[3], "colour continues across lines until reset")

-- ITU colon form with an empty colour-space id.
local itu = new_buf({ "\27[38:2::1:2:3mitu\27[0m" })
ansi.colorize(itu)
assert(has_highlight(itu, "fg", 0x010203), "38:2::r:g:b is parsed")

-- Strip works on nomodifiable buffers and restores the flag.
local locked = new_buf({ "\27[31mlocked\27[0m" })
vim.bo[locked].modifiable = false
ansi.strip(locked)
assert_eq(vim.api.nvim_buf_get_lines(locked, 0, -1, false)[1], "locked", "strip edits nomodifiable buffers")
assert(vim.bo[locked].modifiable == false, "strip restores modifiable")

-- clear() restores the window's conceal settings.
local restored = new_buf({ "\27[31mx\27[0m" })
vim.wo.conceallevel, vim.wo.concealcursor = 0, ""
ansi.colorize(restored)
assert(vim.wo.conceallevel == 2, "conceal enabled")
ansi.clear(restored)
assert(vim.wo.conceallevel == 0 and vim.wo.concealcursor == "", "conceal settings restored")

-- Completion offers buffer numbers.
local completions = vim.fn.getcompletion("AnsiColorize ", "cmdline")
assert(vim.tbl_contains(completions, tostring(restored)), "completion lists buffer numbers")

local preserve_calls = 0
package.loaded["ansi-colorize.overseer"] = {
  preserve_overseer_ansi = function()
    preserve_calls = preserve_calls + 1
  end,
}
local overseer_component = dofile("lua/overseer/component/ansi_colorize.lua")
local overseer_buf = new_buf({ "\27[35mmagenta\27[0m" })
local fake_task = { get_bufnr = function() return overseer_buf end }
overseer_component.constructor({ mode = "conceal", on = "output" }):on_output(fake_task)
assert_eq(preserve_calls, 1, "overseer component enables ansi preservation")
overseer_component.constructor({ preserve_ansi = false })
assert_eq(preserve_calls, 1, "overseer component can disable ansi preservation")
package.loaded["ansi-colorize.overseer"] = nil
vim.wait(1000, function()
  return has_detail(overseer_buf, "conceal", "")
end)
assert(has_detail(overseer_buf, "conceal", ""), "overseer component colorizes output")

local overseer_strip = new_buf({ "\27[36mcyan\27[0m" })
local fake_strip_task = { get_bufnr = function() return overseer_strip end }
overseer_component.constructor({ mode = "strip", on = "complete" }):on_complete(fake_strip_task)
vim.wait(1000, function()
  return vim.api.nvim_buf_get_lines(overseer_strip, 0, -1, false)[1] == "cyan"
end)
assert_eq(vim.api.nvim_buf_get_lines(overseer_strip, 0, -1, false)[1], "cyan", "overseer component supports strip mode")

local hooks = {}
local fake_overseer_util = {}
fake_overseer_util.clean_job_line = function(str)
  return str:gsub("\27%[[%d;]*m", ""):gsub("\r$", "")
end
fake_overseer_util.get_stdout_line_iter = function()
  return function(data)
    return vim.tbl_map(fake_overseer_util.clean_job_line, data)
  end
end
fake_overseer_util.get_last_output_lines = function()
  return { "\27[31mlist output\27[0m" }
end
package.loaded["overseer.util"] = fake_overseer_util
local fake_quickfix = {
  constructor = function()
    return {
      on_pre_result = function(_, task)
        return vim.api.nvim_buf_get_lines(task:get_bufnr(), 0, -1, true)[1]
      end,
    }
  end,
}
package.loaded["overseer.component"] = {
  get = function()
    return fake_quickfix
  end,
}
package.loaded.overseer = {
  add_template_hook = function(filter, callback)
    hooks[#hooks + 1] = { filter = filter, callback = callback }
  end,
}

local ok = require("ansi-colorize.overseer").setup({ mode = "strip", filter = { module = "^make$" } })
assert(ok, "overseer setup reports success when overseer is available")
assert_eq(package.loaded["overseer.util"].clean_job_line("\27[31mred\27[0m\r"), "\27[31mred\27[0m", "overseer setup preserves ansi")
assert_eq(package.loaded["overseer.util"].get_stdout_line_iter()({ "\27[31mfile.lua:1: error\27[0m\r" })[1], "file.lua:1: error", "overseer parsers receive clean lines")
assert_eq(package.loaded["overseer.util"].get_last_output_lines()[1], "list output", "overseer list receives clean lines")
local quickfix_buf = new_buf({ "\27[4:3mfile.lua:1: error\27[0m" })
local quickfix_task = { get_bufnr = function() return quickfix_buf end }
local quickfix = package.loaded["overseer.component"].get()
assert_eq(quickfix.constructor({ tail = false }).on_pre_result({}, quickfix_task), "file.lua:1: error", "completed quickfix receives clean lines")
assert_eq(vim.api.nvim_buf_get_lines(quickfix_buf, 0, -1, true)[1], "\27[4:3mfile.lua:1: error\27[0m", "quickfix cleaning preserves output buffer")
assert_eq(quickfix.constructor({ tail = true }).on_pre_result({}, quickfix_task), nil, "tailed quickfix is not overwritten from output buffer")
assert_eq(#hooks, 1, "overseer setup registers one template hook")
assert_eq(hooks[1].filter.module, "^make$", "overseer setup forwards filter")

local task_defn = {}
hooks[1].callback(task_defn, {
  add_component = function(defn, component)
    defn.components = defn.components or {}
    defn.components[#defn.components + 1] = component
  end,
})
assert_eq(task_defn.components[1][1], "ansi_colorize", "overseer setup injects component")
assert_eq(task_defn.components[1].mode, "strip", "overseer setup forwards mode")

-- streaming decoder and string API
local function decode(...)
  local d = ansi.decoder()
  local text, spans = "", {}
  for _, chunk in ipairs({ ... }) do
    local t, s = d:feed(chunk)
    text = text .. t
    vim.list_extend(spans, s)
  end
  return text, spans
end

local function hl(group)
  return vim.api.nvim_get_hl(0, { name = group })
end

local function span_eq(span, row, start_col, end_col, label)
  assert_eq(string.format("%d:%d-%d", span[1], span[2], span[3]), string.format("%d:%d-%d", row, start_col, end_col), label)
end

local text, spans = decode("* \27[1;34mabc1234\27[m - \27[32mmsg\27[m\n")
assert_eq(text, "* abc1234 - msg\n", "decoder returns plain text")
assert_eq(#spans, 2, "decoder returns one span per coloured run")
span_eq(spans[1], 0, 2, 9, "first span")
span_eq(spans[2], 0, 12, 15, "second span")
assert_eq(hl(spans[1][4]).bold, true, "decoder spans are bold")
assert_eq(hl(spans[1][4]).ctermfg, 4, "16 colours set the terminal palette index")

text, spans = decode("\27[33mone\ntw", "o\27[m three")
assert_eq(text, "one\ntwo three", "state carries across lines and chunks")
span_eq(spans[1], 0, 0, 3, "colour on the first line")
span_eq(spans[2], 1, 0, 2, "colour continued on the next line")
span_eq(spans[3], 1, 2, 3, "colour continued by the next chunk")
assert_eq(spans[1][4], spans[3][4], "one group across chunks")

text, spans = decode("a\27[3", "1mred\27", "[0m")
assert_eq(text, "ared", "escape cut off at a chunk end waits for the rest")
span_eq(spans[1], 0, 1, 4, "span after a split escape")

_, spans = decode("\27[38;5;208mo\27[38;2;1;2;3mt\27[44;39mb\27[49;22mn")
assert_eq(#spans, 3, "256 colours, truecolor and backgrounds")
assert_eq(hl(spans[1][4]).ctermfg, 208, "256 colours set ctermfg")
assert_eq(hl(spans[2][4]).fg, 0x010203, "truecolor sets fg")
assert_eq(hl(spans[2][4]).ctermfg, nil, "truecolor has no ctermfg")
assert_eq(hl(spans[3][4]).ctermbg, 4, "backgrounds set ctermbg")

_, spans = decode("\27[2;37mdim\27[22mnot")
assert_eq(#spans, 2, "dim is a style of its own")
assert(hl(spans[1][4]).fg < 0xe5e5e5, "dim darkens the colour")
assert_eq(hl(spans[2][4]).ctermfg, 7, "22 ends dim, the colour stays")

text, spans = decode("x\27[Ky\r\n\27]8;;http://x\7link\27]8;;\7")
assert_eq(text, "xy\nlink", "other escapes and carriage returns are dropped")
assert_eq(#spans, 0, "other escapes make no spans")

local lines
lines, spans = ansi.decode("\27[31mred\27[0m\nplain")
assert_eq(table.concat(lines, "|"), "red|plain", "decode splits lines")
assert_eq(#spans, 1, "decode returns spans")

assert_eq(ansi.strip_text("plain"), "plain", "strip_text keeps plain text")
assert_eq(ansi.strip_text("\27[1;31ma\27[mb \27[Kc"), "ab c", "strip_text removes escapes")

local applied = new_buf(lines)
ansi.apply(applied, spans)
assert_eq(#marks(applied), 1, "apply highlights spans in the plugin namespace")
ansi.apply(applied, spans, { row = 1 })
assert_eq(marks(applied)[2][2], 1, "apply offsets rows")
ansi.clear(applied)
assert_eq(#marks(applied), 0, "clear removes applied spans")

text, spans = decode("\27[32mok\27[0m")
vim.cmd("hi clear")
vim.api.nvim_exec_autocmds("ColorScheme", {})
_, spans = decode("\27[32mok\27[0m")
assert_eq(hl(spans[1][4]).ctermfg, 2, "groups come back after a colorscheme change")

-- follow(): incremental passes give the same result as one full colorize().
local function snapshot(buf)
  local result = { lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false), marks = {} }
  for i, mark in ipairs(marks(buf)) do
    local d = mark[4]
    result.marks[i] = { mark[2], mark[3], d.end_row, d.end_col, d.hl_group or "", d.conceal or "" }
  end
  return result
end

local function assert_same(actual, expected, label)
  if not vim.deep_equal(actual, expected) then
    error(string.format("%s: expected %s, got %s", label, vim.inspect(expected), vim.inspect(actual)))
  end
end

-- Append like Overseer does: replace the last line with `last .. chunk`.
local function append(buf, chunk)
  local new = vim.split(chunk, "\n", { plain = true })
  new[1] = vim.api.nvim_buf_get_lines(buf, -2, -1, true)[1] .. new[1]
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, -2, -1, true, new)
  vim.bo[buf].modifiable = false
end

local function full(content, strip)
  local buf = new_buf(vim.split(content, "\n", { plain = true }))
  ansi.colorize(buf, { strip = strip })
  return snapshot(buf)
end

-- Number of lines `fn` reads from buffers.
local function lines_read(fn)
  local get_lines, total = vim.api.nvim_buf_get_lines, 0
  vim.api.nvim_buf_get_lines = function(...)
    local result = get_lines(...)
    total = total + #result
    return result
  end
  local success, err = pcall(fn)
  vim.api.nvim_buf_get_lines = get_lines
  assert(success, err)
  return total
end

local chunks = {
  "plain\n\27[31mre", -- splits a line
  "d\27[0m \27[3", -- splits an escape sequence
  "2mgreen\nstill green\n", -- carries a colour over lines
  "",
  "and \27[1mbold\n\n",
  "both\27",
  "[0m off\n\27[34mblue, no newline",
}

for _, strip in ipairs({ false, true }) do
  local label = strip and "strip: " or "conceal: "
  local buf, progress = new_buf({ "" }), {}
  for _, chunk in ipairs(chunks) do
    append(buf, chunk)
    ansi.follow(buf, progress, { strip = strip })
  end
  if strip then
    assert_eq(vim.api.nvim_buf_get_lines(buf, -2, -1, true)[1], "\27[34mblue, no newline", "strip leaves an incomplete line alone")
  end
  ansi.follow(buf, progress, { strip = strip, final = true })
  assert_same(snapshot(buf), full(table.concat(chunks), strip), label .. "chunks match a full pass")
  assert(vim.bo[buf].modifiable == false, label .. "modifiable is kept")

  -- Output may go on after a final pass (task restarted with preserve_output).
  append(buf, " more\27[0m\nnext")
  ansi.follow(buf, progress, { strip = strip })
  ansi.follow(buf, progress, { strip = strip, final = true })
  local content = table.concat(chunks) .. " more\27[0m\nnext"
  assert_same(snapshot(buf), full(content, strip), label .. "output after a final pass")

  local read = lines_read(function()
    ansi.follow(buf, progress, { strip = strip, final = true })
  end)
  assert(read <= 1, label .. "processed lines are not read again, got " .. read)
  assert_same(snapshot(buf), full(content, strip), label .. "a pass without new output changes nothing")

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "\27[35mfewer", "lines" })
  ansi.follow(buf, progress, { strip = strip, final = true })
  assert_same(snapshot(buf), full("\27[35mfewer\nlines", strip), label .. "fewer lines start over")

  local other = new_buf({ "other \27[33mbuffer", "x", "y" })
  ansi.follow(other, progress, { strip = strip, final = true })
  assert_same(snapshot(other), full("other \27[33mbuffer\nx\ny", strip), label .. "another buffer starts over")
end

local once = new_buf({ "\27[31mx" })
local once_progress = {}
ansi.follow(once, once_progress)
local function conceal_autocmds()
  return vim.api.nvim_get_autocmds({ group = "ansi-colorize-conceal", buffer = once })
end
local autocmd_id = conceal_autocmds()[1].id
vim.wo.conceallevel = 0
ansi.follow(once, once_progress)
assert_eq(#conceal_autocmds(), 1, "one conceal autocmd per buffer")
assert_eq(conceal_autocmds()[1].id, autocmd_id, "the conceal autocmd is not registered again")
assert_eq(vim.wo.conceallevel, 2, "every pass sets the conceal options")

-- The Overseer component coalesces events into one pass.
local follow, passes = ansi.follow, {}
ansi.follow = function(buf, progress, opts)
  passes[#passes + 1] = opts.final
  return follow(buf, progress, opts)
end
local function flush()
  local done = false
  vim.schedule(function() done = true end)
  assert(vim.wait(1000, function() return done end), "scheduled passes run")
  local result = passes
  passes = {}
  return result
end
local function component_task(mode, on)
  local buf = new_buf({ "" })
  local component = overseer_component.constructor({ mode = mode, on = on, preserve_ansi = false })
  return component, { get_bufnr = function() return buf end }, buf
end

for _, mode in ipairs({ "conceal", "strip" }) do
  local component, task, buf = component_task(mode, "output")
  component:on_start(task)
  append(buf, "\27[31mone\ntw")
  component:on_output(task)
  component:on_output(task)
  assert_same(flush(), { false }, mode .. ": events in one turn cause one pass")
  append(buf, "o")
  component:on_output(task)
  component:on_complete(task)
  assert_same(flush(), { true }, mode .. ": a pending pass becomes final on completion")
  assert_same(snapshot(buf), full("\27[31mone\ntwo", mode == "strip"), mode .. ": component output")

  component, task, buf = component_task(mode, "complete")
  component:on_start(task)
  append(buf, "\27[31mone\ntwo")
  component:on_output(task)
  assert_same(flush(), {}, mode .. ": on = complete waits for completion")
  component:on_complete(task)
  assert_same(flush(), { true }, mode .. ": on = complete runs once")
  assert_same(snapshot(buf), full("\27[31mone\ntwo", mode == "strip"), mode .. ": on = complete output")
end
ansi.follow = follow
