-- dev/vnext/knowledge/reference.lua
-- The Word knowledge reference: finds the validator of whichever tree it runs
-- in, reads the record, checks it and writes the page (script mode, at the
-- end). Loaded with dofile, the file writes nothing.
-- Run through Quarto's Pandoc (`quarto run`); it needs `pandoc.json` and
-- Pandoc's GFM reader.
-- Text is handled without the locale: ASCII letter case is folded by byte
-- range, never with string.lower or string.upper, and byte order is compared
-- byte by byte, never with `<` on strings or table.sort's default.
local M = {}

M.SOURCE = "schemas/data/word-knowledge.v1.json"
M.SCHEMA = "schemas/word-knowledge.v1.json"
M.PAGE = "dev/vnext/knowledge/README.md"
M.TOOL = "dev/vnext/knowledge/reference.lua"
M.SCHEMA_ID = "https://dougmanuel.github.io/docstyle/schemas/word-knowledge.v1.json"

-- Private markers: four path and repository markers, then five more for other
-- home and temporary folders and one more repository name. Each is
-- matched without regard to ASCII letter case in every string and key of the
-- decoded record. A regression check only: it cannot recognize a name, an
-- institution or research material.
M.MARKERS = {
  "/Users/", "/private/tmp", "ops-private", "docstyle-private",
  "/home/", "/var/folders/", "~/", "\\Users\\", "docstyle-dev",
}

-- Decode JSON without converting to Pandoc AST types (arrays stay plain tables).
function M.decode(text)
  return pandoc.json.decode(text, false)
end

local function read_text(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("a")
  f:close()
  return text
end

function M.read_json(path)
  return M.decode(read_text(path))
end

-- SHIM, to remove when the public tree gains the shared runtime. This is the
-- one place that knows the two layouts: the private tree keeps its validator
-- in the shared runtime (docstyle_shared.jsonschema, reached through its
-- loader), the public tree in the conformance library (lib.jsonschema). The
-- rest of the reference must not depend on the difference, and uses only
-- validate(schema, instance) and resolve(id). Under either runner, require
-- returns the instance the runner registered the schemas in.
local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close() end
  return f ~= nil
end

function M.find_validator(root)
  local shared_dir = pandoc.path.join({ root, "_extensions", "docstyle", "vnext", "shared" })
  local loader = pandoc.path.join({ shared_dir, "loader.lua" })
  local conformance = pandoc.path.join({ root, "tests", "vnext", "conformance" })
  local lib = pandoc.path.join({ conformance, "lib", "jsonschema.lua" })
  if exists(loader) then
    if not package.loaded["docstyle_shared.loader"] then
      dofile(loader).install(shared_dir)
    end
    return require("docstyle_shared.jsonschema")
  end
  if exists(lib) then
    package.path = conformance .. "/?.lua;" .. package.path
    return require("lib.jsonschema")
  end
  assert(false, "no JSON Schema validator found: neither " .. loader .. " nor " .. lib .. " exists")
end

-- Paths. The reference walks paths itself rather than use the shared
-- runtime's path helpers, for the shim's reason: the public tree has no shared
-- runtime, and the shim above covers the validator alone. `symlinks` and
-- `resolve` serve both the record's usedBy paths and the page's links.

local function byte_less(a, b)
  local n = math.min(#a, #b)
  for i = 1, n do
    local x, y = a:byte(i), b:byte(i)
    if x ~= y then return x < y end
  end
  return #a < #b
end

local function fold(s)
  return (s:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
end

local function split(s)
  local out = {}
  for seg in (s .. "/"):gmatch("([^/]*)/") do out[#out + 1] = seg end
  return out
end

local function shell_quote(s)
  return "'" .. (s:gsub("'", "'\\''")) .. "'"
end

-- symlinks(root) -> set of the tree's symbolic links, as paths relative to
-- root, or nil when the scan fails (io.popen gives nothing, find exits non-zero,
-- or a line does not lie under root): callers then refuse every path (fail
-- closed). One find per check. -H follows root itself should it be a link;
-- the links inside the tree are still listed, not followed.
local function symlinks(root)
  local base = (root:gsub("(.)/+$", "%1"))
  local prefix = base == "/" and "/" or base .. "/"
  local cmd = "find -H " .. shell_quote(base) .. " -path " .. shell_quote(prefix .. ".git")
    .. " -prune -o -type l -print 2>/dev/null"
  local pipe = io.popen(cmd, "r")
  if not pipe then return nil end
  local out = pipe:read("a")
  local closed = pipe:close()
  if not closed or not out then return nil end
  local set = {}
  for line in out:gmatch("[^\n]+") do
    if line:sub(1, #prefix) ~= prefix then return nil end
    set[line:sub(#prefix + 1)] = true
  end
  return set
end

-- resolve(root, base, path, links) -> the path relative to root, or nil and a
-- reason. `base` is the directory, relative to root ("" for root itself), that
-- `path` is relative to; `path` is already %-decoded and without a fragment;
-- `links` is symlinks(root). A noncanonical spelling is refused first: the path
-- is relative, holds no backslash, may begin with ".." segments and otherwise
-- holds no ".", ".." or empty segment, and stays inside the tree. Then every
-- segment of the resolved path is walked from root: it must be listed in its
-- directory with the same bytes (so the same letter case on any file system)
-- and must not be a symbolic link, whether the link points out of the tree or
-- into it.
local function resolve(root, base, path, links)
  if links == nil then return nil, "symlink scan failed" end
  if path == "" then return nil, "empty path" end
  if path:sub(1, 1) == "/" then return nil, "absolute path: " .. path end
  if path:find("\\", 1, true) then return nil, "backslash in path: " .. path end
  local segs = base == "" and {} or split(base)
  local names = split(path)
  local i = 1
  while names[i] == ".." do
    if #segs == 0 then return nil, "leaves the tree: " .. path end
    segs[#segs] = nil
    i = i + 1
  end
  for j = i, #names do
    local n = names[j]
    if n == "" or n == "." or n == ".." then return nil, "noncanonical path: " .. path end
    segs[#segs + 1] = n
  end
  local dir = root
  for k, seg in ipairs(segs) do
    local rel = table.concat(segs, "/", 1, k)
    local ok, list = pcall(pandoc.system.list_directory, dir)
    if not ok then
      return nil, "not a directory: " .. (k == 1 and "the tree root" or table.concat(segs, "/", 1, k - 1))
    end
    local found, other = false, nil
    for _, name in ipairs(list) do
      if name == seg then
        found = true
      elseif fold(name) == fold(seg) and (other == nil or byte_less(name, other)) then
        other = name
      end
    end
    if not found then
      if other then return nil, "letter case differs: " .. rel .. " (the tree has " .. other .. ")" end
      return nil, "does not exist: " .. rel
    end
    if links[rel] then return nil, "symlink: " .. rel .. " is a symbolic link" end
    dir = pandoc.path.join({ dir, seg })
  end
  if #segs == 0 then return "." end
  return table.concat(segs, "/")
end

local function percent_decode(s)
  return (s:gsub("%%([0-9A-Fa-f][0-9A-Fa-f])", function(h) return string.char(tonumber(h, 16)) end))
end

-- A usedBy path or link destination loses its fragment and is %-decoded.
local function local_path(dest)
  return percent_decode(dest:match("^[^#]*"))
end

-- Record checks.

local DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- A calendar date: YYYY-MM-DD, a month from 01 to 12, a day that exists in
-- that month under the Gregorian leap-year rule.
local function is_date(s)
  local y, m, d = s:match("^([0-9][0-9][0-9][0-9])%-([0-9][0-9])%-([0-9][0-9])$")
  if not y then return false end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if m < 1 or m > 12 or d < 1 then return false end
  local last = DAYS[m]
  if m == 2 and y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0) then last = 29 end
  return d <= last
end

-- https://, a host of ASCII letters, digits, dots and hyphens holding a dot,
-- then nothing or a part starting with /, ? or #; no space, control
-- character, <, >, ", \ or backquote anywhere.
local function is_https(u)
  for i = 1, #u do
    local b = u:byte(i)
    if b <= 32 or b == 127 or b == 60 or b == 62 or b == 34 or b == 92 or b == 96 then return false end
  end
  if u:sub(1, 8) ~= "https://" then return false end
  local host, tail = u:sub(9):match("^([A-Za-z0-9.-]*)(.*)$")
  if not host:find(".", 1, true) then return false end
  return tail == "" or tail:match("^[/?#]") ~= nil
end

local function is_digit(b)
  return b ~= nil and b >= 48 and b <= 57
end

local function is_letter_digit_or_dot(b)
  return b ~= nil and (is_digit(b) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 46)
end

-- True when `token` occurs in `text` not preceded by a letter, digit or dot,
-- and followed neither by a digit nor by a dot and a digit ("16.1" is not a
-- whole token of "16.115.3"; "16.0" is one of "Windows 16.0.").
local function has_token(text, token)
  if token == "" then return false end
  local init = 1
  while true do
    local s, e = text:find(token, init, true)
    if not s then return false end
    local before = s > 1 and text:byte(s - 1) or nil
    local after, after2 = text:byte(e + 1), text:byte(e + 2)
    if not is_letter_digit_or_dot(before)
        and not is_digit(after) and not (after == 46 and is_digit(after2)) then
      return true
    end
    init = s + 1
  end
end

local function pointer_token(k)
  return (tostring(k):gsub("~", "~0"):gsub("/", "~1"))
end

-- markers_in(s) -> the markers s holds without regard to ASCII letter case,
-- in list order. The record's and the page's scans both use it.
local function markers_in(s)
  local folded, found = fold(s), {}
  for _, m in ipairs(M.MARKERS) do
    if folded:find(fold(m), 1, true) then found[#found + 1] = m end
  end
  return found
end

-- Every string and key, in a fixed order: array items by index, object keys
-- in byte order.
local function scan_markers(value, where, add)
  local function scan_string(s, at, what)
    for _, m in ipairs(markers_in(s)) do
      add("private-marker", at, what .. " holds the private marker " .. m)
    end
  end
  if type(value) == "string" then
    scan_string(value, where, "the string")
  elseif type(value) == "table" then
    local keys, array = {}, true
    for k in pairs(value) do
      keys[#keys + 1] = k
      if math.type(k) ~= "integer" then array = false end
    end
    if array then
      table.sort(keys) -- integers: numeric order, no collation involved
      for _, k in ipairs(keys) do scan_markers(value[k], where .. "/" .. (k - 1), add) end
    else
      table.sort(keys, function(a, b) return byte_less(tostring(a), tostring(b)) end)
      for _, k in ipairs(keys) do
        local at = where .. "/" .. pointer_token(k)
        if type(k) == "string" then scan_string(k, at, "the key") end
        scan_markers(value[k], at, add)
      end
    end
  end
end

-- Keys of one list, with key-duplicate for each repeat; the first one wins.
local function declare(list, field, where, add)
  local set = {}
  for i, item in ipairs(list) do
    local k = item[field]
    if set[k] then
      add("key-duplicate", where .. "/" .. (i - 1) .. "/" .. field, field .. " " .. k .. " is declared twice")
    else
      set[k] = item
    end
  end
  return set
end

-- The checks that need the record's shape; run only on a record that validates.
local function check_shape(record, root, add)
  local apps = declare(record.applications, "key", "/applications", add)
  local sources = declare(record.sources, "key", "/sources", add)
  local subjects = declare(record.subjects, "id", "/subjects", add)

  local function date(value, at)
    if is_date(value) then return true end
    add("date", at, value .. " is not a calendar date")
    return false
  end
  local function url(value, at)
    if not is_https(value) then add("url", at, "not an absolute https address") end
  end

  for i, s in ipairs(record.sources) do url(s.url, "/sources/" .. (i - 1) .. "/url") end

  local links, scanned = nil, false
  local seen, previous = {}, nil
  for i, e in ipairs(record.entries) do
    local at = "/entries/" .. (i - 1)

    if seen[e.id] then
      add("entry-duplicate", at .. "/id", e.id .. " repeats an earlier entry's id")
    elseif previous and byte_less(e.id, previous) then
      add("entry-order", at .. "/id", e.id .. " sorts before " .. previous)
    end
    seen[e.id] = true
    previous = e.id

    if e.id:sub(1, #e.subject + 1) ~= e.subject .. "." then
      add("entry-id-subject", at .. "/id", e.id .. " does not start with " .. e.subject .. ".")
    end
    if e.id:sub(1, 1) == "." or e.id:sub(-1) == "." or e.id:find("..", 1, true) then
      add("entry-id", at .. "/id", e.id .. " has an empty segment")
    end
    if not subjects[e.subject] then
      add("undeclared-subject", at .. "/subject", "subject " .. e.subject .. " is not declared")
    end

    if e.kind == "application" and e.operation == nil then
      add("entry-operation", at, "an application entry needs an operation")
    elseif e.kind ~= "application" and e.operation ~= nil then
      add("entry-operation", at .. "/operation", "only an application entry has an operation")
    end

    local recorded_ok = date(e.recorded, at .. "/recorded")
    if e.revised ~= nil and date(e.revised, at .. "/revised") and recorded_ok
        and byte_less(e.revised, e.recorded) then
      add("revised-before-recorded", at .. "/revised", "revised " .. e.revised .. " is before recorded " .. e.recorded)
    end

    local supported = false
    for j, ev in ipairs(e.evidence) do
      local eat = at .. "/evidence/" .. (j - 1)
      if ev.application ~= nil and not apps[ev.application] then
        add("undeclared-application", eat .. "/application", "application " .. ev.application .. " is not declared")
      end
      if ev.type == "read" and not sources[ev.source] then
        add("undeclared-source", eat .. "/source", "source " .. ev.source .. " is not declared")
      end
      if ev.date ~= nil then date(ev.date, eat .. "/date") end
      if ev.url ~= nil then url(ev.url, eat .. "/url") end
      if ev.type == "observed" and ev.outcome == "supports" then supported = true end
    end

    -- With no supporting observation, an application entry names the
    -- publisher of every vendor source its read items cite.
    if e.kind == "application" and not supported then
      local done = {}
      for _, ev in ipairs(e.evidence) do
        local src = ev.type == "read" and sources[ev.source] or nil
        if src and src.role == "vendor" and not done[ev.source] then
          done[ev.source] = true
          if not e.statement:find(src.by, 1, true) then
            add("vendor-unnamed", at .. "/statement",
              "the statement rests on source " .. ev.source .. " and does not name its publisher, " .. src.by)
          end
        end
      end
    end

    -- The statement names each supporting observation's application and version.
    if e.kind == "application" or e.kind == "tool" then
      for j, ev in ipairs(e.evidence) do
        if ev.type == "observed" and ev.outcome == "supports" then
          local app = apps[ev.application]
          if app and not e.statement:find(app.name, 1, true) then
            add("statement-scope", at .. "/statement",
              "the statement does not name " .. app.name .. ", observed in evidence " .. (j - 1))
          end
          if not has_token(e.statement, ev.version) then
            add("statement-scope", at .. "/statement",
              "the statement does not name version " .. ev.version .. " as a whole token, observed in evidence " .. (j - 1))
          end
        end
      end
    end

    -- A usedBy path resolves inside the tree, through no symbolic link.
    for k, u in ipairs(e.usedBy or {}) do
      if u.path ~= nil then
        if not scanned then
          assert(type(root) == "string", "check: opts.root is needed to resolve usedBy paths")
          links, scanned = symlinks(root), true
        end
        local target, reason = resolve(root, "", local_path(u.path), links)
        if not target then add("used-by-path", at .. "/usedBy/" .. (k - 1) .. "/path", reason) end
      end
    end
  end
end

-- check(record, opts) -> problems, each {code, where, message}, with
-- opts = {schema, js, root}. One `schema` problem per validator error, in
-- byte order of pointer and message (the validators walk objects with pairs);
-- the checks that need the record's shape run only if it validates; the
-- marker scan always runs.
function M.check(record, opts)
  assert(type(opts) == "table" and opts.schema and opts.js, "check: opts needs schema and js")
  local problems = {}
  local function add(code, where, message)
    problems[#problems + 1] = { code = code, where = where, message = message }
  end
  local valid, errs = opts.js.validate(opts.schema, record)
  if valid then
    check_shape(record, opts.root, add)
  else
    local sorted = {}
    for i, e in ipairs(errs or {}) do
      sorted[#sorted + 1] = { i = i, where = tostring(e.path), message = tostring(e.message) }
    end
    table.sort(sorted, function(a, b)
      if a.where ~= b.where then return byte_less(a.where, b.where) end
      if a.message ~= b.message then return byte_less(a.message, b.message) end
      return a.i < b.i
    end)
    for _, e in ipairs(sorted) do add("schema", e.where, e.message) end
    if #sorted == 0 then add("schema", "", "the record does not validate") end
  end
  scan_markers(record, "", add)
  return problems
end

-- coverage(record, entry) -> rows. For an application entry, one row per
-- watched application, in the order of record.applications:
-- {key, name, state, runs}. runs holds the entry's observed items under that
-- key in evidence order; stored and reported items are never read. Other
-- entries give {}.
function M.coverage(record, entry)
  local rows = {}
  if entry.kind ~= "application" then return rows end
  for _, app in ipairs(record.applications) do
    if app.watched then
      local runs, supports, contradicts = {}, false, false
      for _, item in ipairs(entry.evidence or {}) do
        if item.type == "observed" and item.application == app.key then
          runs[#runs + 1] = item
          if item.outcome == "supports" then supports = true end
          if item.outcome == "contradicts" then contradicts = true end
        end
      end
      local state = "not observed"
      if supports and contradicts then
        state = "mixed"
      elseif supports then
        state = "supported"
      elseif contradicts then
        state = "contradicted"
      end
      rows[#rows + 1] = { key = app.key, name = app.name, state = state, runs = runs }
    end
  end
  return rows
end

-- state_text(row) -> "not observed", or the state, a colon, and each run as
-- "<version>, <date>" joined by "; ". A mixed row prefixes each run with its
-- outcome; an outside reader's run ends with " (outside reader)".
function M.state_text(row)
  if #row.runs == 0 then return "not observed" end
  local parts = {}
  for i, run in ipairs(row.runs) do
    local text = run.version .. ", " .. run.date
    if row.state == "mixed" then text = run.outcome .. " " .. text end
    if run.observer == "outside-reader" then text = text .. " (outside reader)" end
    parts[i] = text
  end
  return row.state .. ": " .. table.concat(parts, "; ")
end

-- The page.

-- In text, < > & become entities; in a table cell, | is escaped as well. Other
-- text is written as it stands.
local function md_text(s)
  return (s:gsub("[<>&]", { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" }))
end

local function md_cell(s)
  return (md_text(s):gsub("|", "\\|"))
end

-- In a link destination, ( ) < > and space become % escapes, so that no
-- destination ends early, and & becomes the backslash escape \&, so that no
-- character reference forms; a % escape for & would change a query string.
-- The destination Markdown reads is then the string given, byte for byte,
-- except for those five % escapes.
local function md_dest(s)
  return (s:gsub("[()<> &]", { ["("] = "%28", [")"] = "%29", ["<"] = "%3C", [">"] = "%3E", [" "] = "%20",
    ["&"] = "\\&" }))
end

local function md_link(text, dest)
  return "[" .. md_text(text) .. "](" .. md_dest(dest) .. ")"
end

-- A link to an entry's anchor.
local function entry_link(id)
  return md_link(id, "#" .. id)
end

local GENERATED = "<!-- Generated by dev/vnext/knowledge/reference.lua from "
  .. "schemas/data/word-knowledge.v1.json. Do not edit. -->"

-- The fixed copy: public text, written as given.
local OPENING = "What the Docstyle project knows about how Word and other programs treat Office Open XML "
  .. "files, and how each point is known. The record is "
  .. "[`schemas/data/word-knowledge.v1.json`](../../../schemas/data/word-knowledge.v1.json), its "
  .. "schema is [`schemas/word-knowledge.v1.json`](../../../schemas/word-knowledge.v1.json), and "
  .. "[`reference.lua`](reference.lua) writes this page from the record."

local WHAT = {
  "Each entry holds one claim that a single test could support or contradict, and the evidence for "
    .. "it. Evidence is of four kinds, and each shows only so much:",
  "- Read: what a standard says, or what a vendor says about its own product. It shows what markup "
    .. "means or what the vendor states, not what an application does with a file it did not write.\n"
    .. "- Observed: what one version of an application did, on one platform, with a test file that met "
    .. "the entry's condition. It shows that version and nothing more.\n"
    .. "- Stored: what one inspected file holds. It never shows a change, and it shows an application's "
    .. "behaviour only as far as the file's origin is known.\n"
    .. "- Reported: what someone else reported. It is a lead to test.",
  "A \"Relied on by\" line names a part of the project's next version, which is not yet in this "
    .. "repository.",
  "For each claim about an application, the entry and the coverage table give, for each application "
    .. "the project watches, one of four states (supported, contradicted, mixed, or not observed) with "
    .. "the version and date of every run. Only observations count. The text is under the repository's "
    .. "[MIT licence](../../../README.md#licence).",
}

local HOW = "The standard and Microsoft's notes on it are read first, and a test is run for what reading "
  .. "cannot settle. Every file an application saved is compared with the file it was given. Quotations "
  .. "are kept short and cited by clause, and each was checked against a copy of its source when the "
  .. "entry was written."

local ADDING = "An entry is added in the pull request that carries the work that established it, or in a "
  .. "follow-up that the work names. To add or change one, edit `schemas/data/word-knowledge.v1.json`, "
  .. "keeping the entries sorted by `id`; run `quarto run dev/vnext/knowledge/reference.lua` to write "
  .. "this page; and run `quarto run tests/vnext/conformance/run.lua`. A wrong entry is corrected in "
  .. "place, with `revised` set, and git keeps the history."

local ROLE = { standard = "Standard", vendor = "Vendor's statement", other = "Other source" }

-- evidence_line(item, sources, apps) -> one list item; sources and apps are
-- maps by key.
local function evidence_line(item, sources, apps)
  if item.type == "read" then
    local src = sources[item.source]
    local line = "- " .. ROLE[src.role] .. ": " .. md_link(src.title, src.url) .. ", "
      .. md_text(src.edition) .. ", " .. md_text(item.locator) .. ". " .. md_text(item.says)
    if item.quote then
      -- The quote stays verbatim; a full stop closes the sentence unless the
      -- quote already ends in one, or in a question or exclamation mark.
      local close = item.quote:find("[.?!]$") and "" or "."
      line = line .. ' Quoted: "' .. md_text(item.quote) .. '"' .. close
    end
    if item.url then line = line .. " (" .. md_link("clause", item.url) .. ")" end
    return line
  elseif item.type == "observed" then
    local who = item.observer == "outside-reader" and "an outside reader" or "the project"
    return "- Observed by " .. who .. " in " .. md_text(apps[item.application].name) .. " "
      .. md_text(item.version) .. " on " .. item.date .. ". Input: " .. md_text(item.input)
      .. " Result: " .. md_text(item.result) .. " Outcome: " .. item.outcome .. "."
  elseif item.type == "stored" then
    local line = "- Stored file: " .. md_text(item.artifact) .. ". Shows: " .. md_text(item.shows)
    if item.application then
      line = line .. " Origin: " .. md_text(apps[item.application].name) .. " " .. md_text(item.version)
        .. "; " .. md_text(item.provenance)
    end
    return line
  end
  local host = item.url:match("^https://([A-Za-z0-9.-]+)") or item.url
  local line = "- Reported: " .. md_link(host, item.url) .. ", read " .. item.date .. ". Says: "
    .. md_text(item.says)
  if item.doesNotSay then line = line .. " Does not say: " .. md_text(item.doesNotSay) end
  return line
end

-- entry_block(record, e, sources, apps) -> an entry's paragraphs, in order. The
-- id matches the schema's pattern (lowercase letters, digits, dots and
-- hyphens), so it is written as it stands in the anchor.
local function entry_block(record, e, sources, apps)
  local out = { '<a id="' .. e.id .. '"></a>', "### " .. md_text(e.id), md_text(e.statement) }
  local terms = {}
  for i, t in ipairs(e.terms) do terms[i] = md_text(t) end
  local kind = "Kind: " .. e.kind
  if e.kind == "application" then kind = kind .. " (" .. e.operation .. ")" end
  out[#out + 1] = kind .. ". Terms: " .. table.concat(terms, ", ") .. "."
  local items = {}
  for i, item in ipairs(e.evidence) do items[i] = evidence_line(item, sources, apps) end
  out[#out + 1] = table.concat(items, "\n")
  local rows = M.coverage(record, e) -- {} unless an application entry
  if #rows > 0 then
    local parts = {}
    for i, row in ipairs(rows) do parts[i] = md_text(row.name) .. ": " .. md_text(M.state_text(row)) .. "." end
    out[#out + 1] = "Coverage: " .. table.concat(parts, " ")
  end
  if e.open then out[#out + 1] = "Open: " .. md_text(e.open) end
  for _, u in ipairs(e.usedBy or {}) do
    local line = "Relied on by: " .. md_text(u.what)
    if u.path then line = line .. " (" .. md_link("path", "../../../" .. u.path) .. ")" end
    out[#out + 1] = line
  end
  local recorded = "Recorded " .. e.recorded
  if e.revised then recorded = recorded .. ", revised " .. e.revised end
  out[#out + 1] = recorded .. "."
  return table.concat(out, "\n\n")
end

-- coverage_table(record) -> one row per application entry, in record order,
-- one column per watched application.
local function coverage_table(record)
  local head, rule = { "Entry", "Operation" }, { "---", "---" }
  for _, app in ipairs(record.applications) do
    if app.watched then
      head[#head + 1] = md_cell(app.name)
      rule[#rule + 1] = "---"
    end
  end
  local out = { "| " .. table.concat(head, " | ") .. " |", "|" .. table.concat(rule, "|") .. "|" }
  for _, e in ipairs(record.entries) do
    if e.kind == "application" then
      local cells = { entry_link(e.id), md_cell(e.operation) }
      for _, row in ipairs(M.coverage(record, e)) do cells[#cells + 1] = md_cell(M.state_text(row)) end
      out[#out + 1] = "| " .. table.concat(cells, " | ") .. " |"
    end
  end
  return table.concat(out, "\n")
end

-- index_lines(record) -> one line per term group. A term holding ":" (an XML
-- qualified name, whose letter case is significant) is grouped by its exact
-- bytes; every other term by its ASCII-folded spelling. A group is shown as
-- first met in entry order; groups sort by folded spelling, then bytes; each
-- group's ids in entry order, once each.
local function index_lines(record)
  local groups, by_key = {}, {}
  for _, e in ipairs(record.entries) do
    for _, t in ipairs(e.terms) do
      -- No folded key holds ":", so an exact key never meets a folded one.
      local key = t:find(":", 1, true) and t or fold(t)
      local g = by_key[key]
      if not g then
        g = { sort = fold(t), shown = t, ids = {}, seen = {} }
        by_key[key] = g
        groups[#groups + 1] = g
      end
      if not g.seen[e.id] then
        g.seen[e.id] = true
        g.ids[#g.ids + 1] = e.id
      end
    end
  end
  table.sort(groups, function(a, b)
    if a.sort ~= b.sort then return byte_less(a.sort, b.sort) end
    return byte_less(a.shown, b.shown)
  end)
  local out = {}
  for i, g in ipairs(groups) do
    local links = {}
    for j, id in ipairs(g.ids) do links[j] = entry_link(id) end
    out[i] = "- " .. md_text(g.shown) .. ": " .. table.concat(links, ", ")
  end
  return table.concat(out, "\n")
end

-- render(record) -> the page, for a record `check` accepts, ending in one
-- newline: the generated line, the opening, what the reference is, how a
-- claim is established, each subject with its entries, the coverage table,
-- the index of terms, and how to add or correct an entry.
function M.render(record)
  local sources, apps = {}, {}
  for _, s in ipairs(record.sources) do sources[s.key] = s end
  for _, a in ipairs(record.applications) do apps[a.key] = a end
  local out = { GENERATED, "# Word knowledge reference", OPENING, "## What this reference is" }
  for _, p in ipairs(WHAT) do out[#out + 1] = p end
  out[#out + 1] = "## How a claim is established"
  out[#out + 1] = HOW
  for _, s in ipairs(record.subjects) do
    out[#out + 1] = "## " .. md_text(s.title)
    out[#out + 1] = md_text(s.summary)
    for _, e in ipairs(record.entries) do
      if e.subject == s.id then out[#out + 1] = entry_block(record, e, sources, apps) end
    end
  end
  out[#out + 1] = "## Coverage"
  out[#out + 1] = coverage_table(record)
  out[#out + 1] = "## Index of terms"
  out[#out + 1] = index_lines(record)
  out[#out + 1] = "## Adding or correcting an entry"
  out[#out + 1] = ADDING
  return table.concat(out, "\n\n") .. "\n"
end

-- The page's checks: its links, its raw HTML and its private markers.

local PAGE_DIR = pandoc.path.directory(M.PAGE)

-- page_parse(text) -> what Pandoc's GFM reader reads from the page, in the
-- order of its walk, or nil and the reader's error: {dests, texts, anchors,
-- html}.
-- dests: the destination of every link and image. The reader has read
-- backslash escapes and character references and left % escapes as written,
-- and it reads a bare address as a link: these are the destinations that a
-- reader of the page follows.
-- texts: the text a reader of the page sees, one string per list of inline
-- elements (a paragraph, heading, table cell, footnote paragraph or link
-- text, each read whole with its emphasis and code spans), per code block and
-- per link or image title. Each list is read on its own, so that text in two
-- blocks or cells never joins into one string.
-- anchors: the ids of the entry anchors. An entry anchor is <a id="..."> with
-- an id of lowercase ASCII letters, digits, dots and hyphens, directly
-- followed by </a>, as render writes it.
-- html: every other piece of raw HTML, without its final newlines; the
-- generated comment alone on its line, as render writes it first, is not one.
local function page_parse(text)
  local ok, doc = pcall(pandoc.read, text, "gfm")
  if not ok then return nil, tostring(doc) end
  local out = { dests = {}, texts = {}, anchors = {}, html = {} }
  local function refuse(raw)
    out.html[#out.html + 1] = (raw:gsub("\n+$", ""))
  end
  local function title(t)
    if t ~= "" then out.texts[#out.texts + 1] = t end
  end
  doc:walk({
    Link = function(l)
      out.dests[#out.dests + 1] = l.target
      title(l.title)
    end,
    Image = function(i)
      out.dests[#out.dests + 1] = i.src
      title(i.title)
    end,
    CodeBlock = function(c) out.texts[#out.texts + 1] = c.text end,
    RawBlock = function(r)
      if not (r.format == "html" and (r.text:gsub("\n+$", "")) == GENERATED) then refuse(r.text) end
    end,
    -- Each raw inline element belongs to one list, the innermost holding it,
    -- and is checked only there.
    Inlines = function(list)
      out.texts[#out.texts + 1] = pandoc.utils.stringify(list)
      local i = 1
      while i <= #list do
        local el = list[i]
        if el.tag == "RawInline" then
          local id = el.format == "html" and el.text:match('^<a id="([a-z0-9.-]+)">$')
          local after = list[i + 1]
          if id and after and after.tag == "RawInline" and after.format == "html" and after.text == "</a>" then
            out.anchors[id] = true
            i = i + 1
          else
            refuse(el.text)
          end
        end
        i = i + 1
      end
    end,
  })
  return out
end

-- The first byte of a destination, as the reader gives it, that render never
-- leaves there: a space or control character, a parenthesis, < or > (render
-- writes each as a % escape), or a backslash (which is_https, resolve and the
-- id pattern all refuse).
local function raw_byte(dest)
  for i = 1, #dest do
    local b = dest:byte(i)
    if b <= 32 or b == 127 or b == 40 or b == 41 or b == 60 or b == 62 or b == 92 then return b end
  end
  return nil
end

-- ASCII punctuation as CommonMark defines it, by byte range.
local function is_punctuation(b)
  return b ~= nil and ((b >= 33 and b <= 47) or (b >= 58 and b <= 64)
    or (b >= 91 and b <= 96) or (b >= 123 and b <= 126))
end

-- unescape(s) -> s with each backslash that precedes an ASCII punctuation byte
-- removed, as Markdown reads a backslash escape.
local function unescape(s)
  local out, i = {}, 1
  while i <= #s do
    if s:byte(i) == 92 and is_punctuation(s:byte(i + 1)) then i = i + 1 end
    out[#out + 1] = s:sub(i, i)
    i = i + 1
  end
  return table.concat(out)
end

-- check_page(text, opts) -> problems, with opts = {root}. The page text is
-- scanned for each marker (where: M.PAGE). Then the page is read with
-- Pandoc's GFM reader (page_parse); a page it cannot read is refused (where:
-- M.PAGE), its links, text and raw HTML being unchecked. Each link and image
-- destination, in the order of the walk and with `where` that destination, is
-- %-decoded once, whole, its fragment included, and scanned for each marker.
-- A destination holding a byte render never leaves there is refused; one with
-- a scheme is external and checked no further; one that is only a fragment
-- must name an entry anchor on the page; any other loses its fragment, is
-- %-decoded, and must resolve from the page's directory, with the tree's
-- symbolic links listed once. Raw HTML other than an entry anchor and the
-- generated comment is refused (page-html, where: the HTML). The text the
-- reader produces is scanned for each marker. Last, for text the reader shows
-- undecoded or not at all (% escapes in a code span, a reference definition
-- never used), the page text with its backslash escapes removed and then
-- %-decoded is scanned. A marker found by either of these two text scans is
-- reported (where: M.PAGE) unless an earlier scan of the page reported it.
function M.check_page(text, opts)
  assert(type(opts) == "table", "check_page: opts is needed")
  local problems = {}
  local function add(code, where, message)
    problems[#problems + 1] = { code = code, where = where, message = message }
  end
  local reported = {}
  local function marker(where, what, m)
    reported[m] = true
    add("private-marker", where, what .. " holds the private marker " .. m)
  end
  for _, m in ipairs(markers_in(text)) do marker(M.PAGE, "the page text", m) end
  local page, err = page_parse(text)
  if not page then
    add("page-link", M.PAGE, "Pandoc's GFM reader cannot read the page, so its links, text and raw HTML "
      .. "are unchecked: " .. err)
    page = { dests = {}, texts = {}, anchors = {}, html = {} }
  end
  local anchors = page.anchors
  local links, scanned = nil, false
  for _, dest in ipairs(page.dests) do
    for _, m in ipairs(markers_in(percent_decode(dest))) do marker(dest, "the destination, decoded,", m) end
    local b = raw_byte(dest)
    if b then
      add("page-link", dest, "holds byte " .. b .. " (a space, control character, parenthesis, "
        .. "<, > or backslash), which render never leaves in a destination")
    elseif not dest:match("^[A-Za-z][A-Za-z0-9+.-]*:") then -- a scheme: external, scanned only
      if dest:sub(1, 1) == "#" then
        local id = percent_decode(dest:sub(2))
        if not anchors[id] then add("page-link", dest, "no anchor " .. id .. " on the page") end
      else
        if not scanned then
          assert(type(opts.root) == "string", "check_page: opts.root is needed to resolve local links")
          links, scanned = symlinks(opts.root), true
        end
        local target, reason = resolve(opts.root, PAGE_DIR, local_path(dest), links)
        if not target then add("page-link", dest, reason) end
      end
    end
  end
  for _, raw in ipairs(page.html) do
    add("page-html", raw, "raw HTML that render never writes; it writes only an entry anchor, "
      .. '<a id="..."></a>, and the generated comment')
  end
  for _, t in ipairs(page.texts) do
    for _, m in ipairs(markers_in(t)) do
      if not reported[m] then marker(M.PAGE, "the page text, as Pandoc's GFM reader reads it,", m) end
    end
  end
  for _, m in ipairs(markers_in(percent_decode(unescape(text)))) do
    if not reported[m] then marker(M.PAGE, "the page text, unescaped and decoded,", m) end
  end
  return problems
end

-- verify(root, js) -> problems: `check` of the record under root against the
-- schema under root; if that finds none, `check_page` of the page under root,
-- then stale-page when render(record) differs from the page's bytes. A missing
-- record, schema or page raises, as read_json does.
function M.verify(root, js)
  local function under(rel) return pandoc.path.join({ root, rel }) end
  local record = M.read_json(under(M.SOURCE))
  local problems = M.check(record, { schema = M.read_json(under(M.SCHEMA)), js = js, root = root })
  if #problems > 0 then return problems end
  local page = read_text(under(M.PAGE))
  problems = M.check_page(page, { root = root })
  if M.render(record) ~= page then
    problems[#problems + 1] = { code = "stale-page", where = M.PAGE, message = "the page differs from what "
      .. M.TOOL .. " writes from " .. M.SOURCE .. "; run quarto run " .. M.TOOL }
  end
  return problems
end

-- Script mode: run as `quarto run dev/vnext/knowledge/reference.lua`,
-- it reads the record and the schema of the tree it sits in, runs `check`,
-- renders, runs `check_page` on the rendered text, and writes the page only if
-- both are clean; otherwise it prints each problem to standard error and
-- fails. Loaded with dofile, nothing runs.
local script = PANDOC_SCRIPT_FILE or ""
if pandoc.path.filename(script) == "reference.lua" then
  local root = pandoc.path.normalize(pandoc.path.join({ pandoc.path.directory(script), "..", "..", ".." }))
  local js = M.find_validator(root)
  local schema = M.read_json(pandoc.path.join({ root, M.SCHEMA }))
  local record = M.read_json(pandoc.path.join({ root, M.SOURCE }))
  local problems = M.check(record, { schema = schema, js = js, root = root })
  local text
  if #problems == 0 then
    text = M.render(record)
    problems = M.check_page(text, { root = root })
  end
  for _, p in ipairs(problems) do
    io.stderr:write(p.code, " at ", p.where, ": ", p.message, "\n")
  end
  assert(#problems == 0, #problems .. " problem(s); " .. M.PAGE .. " was not written")
  local f = assert(io.open(pandoc.path.join({ root, M.PAGE }), "wb"))
  f:write(text)
  f:close()
  io.stderr:write("wrote ", M.PAGE, "\n")
end

return M
