-- tests/vnext/conformance/tests/test-word-knowledge.lua
-- The Word knowledge reference: its schema, the checks of its record, and its page.
-- This file runs unchanged in the private tree and in the public tree;
-- dev/vnext/knowledge/reference.lua finds whichever validator the tree has.
-- PANDOC_SCRIPT_FILE is the runner (tests/vnext/conformance/run.lua), as in test-schema-additivity.lua.
local here = pandoc.path.directory(PANDOC_SCRIPT_FILE)
local ROOT = pandoc.path.normalize(pandoc.path.join({ here, "..", "..", ".." }))

-- Lazy and memoized, so a missing file fails each case instead of stopping
-- the runner at its unprotected dofile.
local ref_cache, js_cache, schema_cache
local function R()
  if not ref_cache then
    ref_cache = dofile(pandoc.path.join({ ROOT, "dev", "vnext", "knowledge", "reference.lua" }))
  end
  return ref_cache
end
local function JS()
  if not js_cache then js_cache = R().find_validator(ROOT) end
  return js_cache
end
local function SCHEMA()
  if not schema_cache then
    schema_cache = R().read_json(pandoc.path.join({ ROOT, R().SCHEMA }))
  end
  return schema_cache
end

-- A fresh valid record on every call, so a case may mutate it freely.
local function record()
  return {
    schemaVersion = 1,
    applications = {
      { key = "word-mac", name = "Word for Mac", watched = true },
      { key = "word-windows", name = "Word for Windows", watched = true },
      { key = "word-web", name = "Word for the web", watched = true },
      { key = "pandoc", name = "Pandoc", watched = false },
    },
    sources = {
      { key = "std", title = "Standard text", by = "Standards body", role = "standard",
        edition = "5th edition, 2016", url = "https://example.org/standard" },
      { key = "ven", title = "Vendor notes", by = "Vendor", role = "vendor",
        edition = "2026-01-01", url = "https://example.org/notes" },
    },
    subjects = {
      { id = "ids", title = "Identifiers", summary = "How Word treats the identifiers in a package." },
    },
    entries = {
      { id = "ids.a-standard", subject = "ids", terms = { "alpha" },
        statement = "The standard says X.", kind = "standard", recorded = "2026-12-03",
        evidence = {
          { type = "read", source = "std", locator = "1.2.3", says = "X is required.",
            quote = "X shall be present.", url = "https://example.org/standard#1.2.3" },
        } },
      { id = "ids.b-vendor", subject = "ids", terms = { "beta" },
        statement = "Vendor states that X fails to load.", kind = "application",
        operation = "open", recorded = "2026-12-03",
        evidence = {
          { type = "read", source = "ven", locator = "4.5.6", says = "X fails to load." },
        } },
      { id = "ids.c-observed", subject = "ids", terms = { "gamma" },
        statement = "Word for Mac 16.115.3 and Word for Windows 16.0 kept X when saving.",
        kind = "application", operation = "save", recorded = "2026-12-03",
        evidence = {
          { type = "observed", application = "word-mac", version = "16.115.3",
            date = "2026-12-03", input = "A file with X.", result = "X was kept.",
            outcome = "supports", observer = "project" },
          { type = "observed", application = "word-windows", version = "16.0",
            date = "2026-12-04", input = "A file with X.", result = "X was kept.",
            outcome = "supports", observer = "outside-reader" },
          { type = "stored", artifact = "files/x.docx", shows = "X survives." },
          { type = "stored", artifact = "files/x-web.docx", shows = "X survives.",
            application = "word-web", version = "2026", provenance = "Saved by Word for the web." },
          { type = "reported", url = "https://example.org/report", date = "2026-12-04",
            says = "A reader saw X kept.", doesNotSay = "Which version." },
        } },
      { id = "ids.d-tool", subject = "ids", terms = { "delta" },
        statement = "Pandoc 3.8.3 wrote X.", kind = "tool", recorded = "2026-12-03",
        open = "Whether Pandoc 4 writes X is not known.", revised = "2026-12-04",
        usedBy = { { what = "A test", path = "schemas/word-knowledge.v1.json" } },
        evidence = {
          { type = "observed", application = "pandoc", version = "3.8.3",
            date = "2026-12-03", input = "A file with X.", result = "X was written.",
            outcome = "supports", observer = "project" },
        } },
    },
  }
end

-- codes(problems) -> set of codes (a problem is a table with a code field).
local function codes(problems)
  local set = {}
  for _, p in ipairs(problems) do set[p.code] = true end
  return set
end

local function has_error_at(errs, path)
  for _, e in ipairs(errs) do
    if e.path == path then return true end
  end
  return false
end

local function expect_fail_at(rec, path, label)
  local v, errs = JS().validate(SCHEMA(), rec)
  assert(not v, label .. ": the record validated")
  assert(has_error_at(errs, path), label .. ": no error at " .. path .. "; got "
    .. tostring(errs[1] and errs[1].path))
end

local function expect_fail(rec, label)
  local v = JS().validate(SCHEMA(), rec)
  assert(not v, label .. ": the record validated")
end

-- check(rec [, root]) runs the record checks with this tree's schema and validator.
local function check(rec, root)
  return R().check(rec, { schema = SCHEMA(), js = JS(), root = root or ROOT })
end

local function show(problems)
  local parts = {}
  for _, p in ipairs(problems) do parts[#parts + 1] = p.code .. " at " .. tostring(p.where) end
  if #parts == 0 then return "no problem" end
  return table.concat(parts, "; ")
end

local function find_problem(problems, code, where)
  for _, p in ipairs(problems) do
    if p.code == code and p.where == where then return p end
  end
  return nil
end

local function expect_code(rec, code, label, root)
  local p = check(rec, root)
  assert(codes(p)[code], label .. ": no " .. code .. "; got " .. show(p))
  return p
end

local function expect_at(rec, code, where, label)
  local p = check(rec)
  assert(find_problem(p, code, where), label .. ": no " .. code .. " at " .. where .. "; got " .. show(p))
  return p
end

local function expect_no_code(rec, code, label)
  local p = check(rec)
  assert(not codes(p)[code], label .. ": unexpected " .. code .. "; got " .. show(p))
  return p
end

local function expect_clean(rec, label)
  local p = check(rec)
  assert(#p == 0, label .. ": expected no problem; got " .. show(p))
end

-- The private markers are taken from R().MARKERS, never written here, so the
-- private names occur once, in the published checking script. Escaped and
-- upper-case spellings are built by substitution and byte arithmetic.
local function markers_where(test)
  local out = {}
  for _, m in ipairs(R().MARKERS) do
    if test(m) then out[#out + 1] = m end
  end
  return out
end

local function upper_ascii(s)
  return (s:gsub("[a-z]", function(c) return string.char(c:byte() - 32) end))
end

-- m as JSON string content with every hyphen written as its JSON escape (U+002D).
local function json_escaped(m)
  return (m:gsub("%-", "\\u002d"))
end

local function observed(application, version, outcome)
  return { type = "observed", application = application, version = version,
    date = "2026-12-04", input = "A file with X.", result = "X was seen.",
    outcome = outcome, observer = "project" }
end

local function render(rec)
  return R().render(rec)
end

-- block(text, id) -> one entry's text, from its anchor to the next anchor or section.
local function block(text, id)
  local anchor = '<a id="' .. id .. '"></a>'
  local s = text:find(anchor, 1, true)
  assert(s, "the page has no anchor for " .. id)
  local stop = #text + 1
  for _, mark in ipairs({ '\n<a id="', "\n## " }) do
    local n = text:find(mark, s + #anchor, true)
    if n and n < stop then stop = n end
  end
  return text:sub(s, stop - 1)
end

-- section(text, heading) -> the non-blank lines of one ## section, its heading excluded.
local function section(text, heading)
  local mark = "\n## " .. heading .. "\n"
  local s = text:find(mark, 1, true)
  assert(s, "the page has no section " .. heading)
  local stop = text:find("\n## ", s + #mark - 1, true) or #text + 1
  local lines = {}
  for line in text:sub(s + #mark, stop - 1):gmatch("[^\n]+") do lines[#lines + 1] = line end
  return lines
end

local function has(text, want, label)
  assert(text:find(want, 1, true), label .. " lacks: " .. want)
end

-- Trees for the page checks: temporary directories, removed afterwards.
local function write(root, rel, text)
  local path = pandoc.path.join({ root, rel })
  pandoc.system.make_directory(pandoc.path.directory(path), true)
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("a")
  f:close()
  return text
end

-- in_tree(files, fn) calls fn(root) in a fresh tree holding each named file.
local function in_tree(files, fn)
  return pandoc.system.with_temporary_directory("word-knowledge", function(root)
    for _, rel in ipairs(files) do write(root, rel, "x\n") end
    return fn(root)
  end)
end

local function shell_quote(s)
  return "'" .. (s:gsub("'", "'\\''")) .. "'"
end

local function symlink(target, link)
  assert(os.execute("ln -s " .. shell_quote(target) .. " " .. shell_quote(link)),
    "ln -s " .. target .. " " .. link .. " failed")
end

local function link(dest)
  return "[x](" .. dest .. ")\n"
end

local function check_page(text, root)
  return R().check_page(text, { root = root })
end

-- expect_page_link(text, root, dest, prefix, label): a page-link at dest whose
-- message starts with prefix (when given).
local function expect_page_link(text, root, dest, prefix, label)
  local p = check_page(text, root)
  local f = find_problem(p, "page-link", dest)
  assert(f, label .. ": no page-link at " .. dest .. "; got " .. show(p))
  assert(prefix == nil or f.message:sub(1, #prefix) == prefix,
    label .. ": the reason does not start with '" .. tostring(prefix) .. "'; got " .. f.message)
  return p
end

local function expect_page_clean(text, root, label)
  local p = check_page(text, root)
  assert(#p == 0, label .. ": expected no problem; got " .. show(p))
end

return {
  { name = "the schema is registered under its $id", fn = function()
      local s = JS().resolve(R().SCHEMA_ID)
      assert(type(s) == "table", "the schema is not registered under " .. R().SCHEMA_ID)
      assert(s.title == SCHEMA().title, "the registered title differs from the file's")
    end },

  { name = "a record with every kind of entry and evidence item validates", fn = function()
      local v, errs = JS().validate(SCHEMA(), record())
      assert(v, "the valid record failed: " .. tostring(errs and errs[1] and (errs[1].path .. " " .. errs[1].message)))
    end },

  { name = "a malformed evidence item fails at its own path", fn = function()
      local r = record()
      r.entries[3].evidence[1].outcome = nil
      expect_fail_at(r, "/entries/2/evidence/0", "observed without outcome")

      r = record()
      r.entries[1].evidence[1].outcome = "supports"
      expect_fail_at(r, "/entries/0/evidence/0", "read with outcome")

      r = record()
      r.entries[3].evidence[1].type = "seen"
      expect_fail_at(r, "/entries/2/evidence/0", "type seen")

      r = record()
      r.entries[3].evidence[3].application = "word-web"
      r.entries[3].evidence[3].version = "2026"
      expect_fail_at(r, "/entries/2/evidence/2", "stored with application and version, no provenance")

      r = record()
      r.entries[3].evidence[1].observer = "reader"
      expect_fail_at(r, "/entries/2/evidence/0", "observer reader")
    end },

  { name = "the top level, sources and entries are closed", fn = function()
      local r = record()
      r.notes = "x"
      expect_fail(r, "top-level notes")

      r = record()
      r.entries[1].status = "done"
      expect_fail(r, "entry status")

      r = record()
      r.sources[1].role = "blog"
      expect_fail(r, "source role blog")

      r = record()
      r.entries[2].operation = "print"
      expect_fail(r, "operation print")

      r = record()
      r.entries[1].id = "Ids.a"
      expect_fail(r, "entry id Ids.a")

      r = record()
      r.schemaVersion = 2
      expect_fail(r, "schemaVersion 2")
    end },

  { name = "a record that meets every rule gives no problem", fn = function()
      expect_clean(record(), "record()")
    end },

  { name = "entries out of order or repeated are refused", fn = function()
      local r = record()
      r.entries[1], r.entries[2] = r.entries[2], r.entries[1]
      expect_at(r, "entry-order", "/entries/1/id", "first two entries swapped")

      r = record()
      r.entries[2].id = r.entries[1].id
      local p = expect_at(r, "entry-duplicate", "/entries/1/id", "second entry repeats the first's id")
      assert(not codes(p)["entry-order"], "a repeat is reported as a repeat alone; got " .. show(p))
    end },

  { name = "an id must start with its subject and have no empty segment", fn = function()
      local r = record()
      r.entries[4].id = "ids2.x"
      local p = expect_at(r, "entry-id-subject", "/entries/3/id", "ids2.x under subject ids")
      assert(not codes(p)["entry-id"], "ids2.x has no empty segment; got " .. show(p))

      r = record()
      r.entries[1].id = "ids..x"
      p = expect_at(r, "entry-id", "/entries/0/id", "ids..x")
      assert(not codes(p)["entry-id-subject"], "ids..x starts with ids.; got " .. show(p))
    end },

  { name = "keys must be declared, once", fn = function()
      local r = record()
      r.entries[1].subject = "other"
      expect_at(r, "undeclared-subject", "/entries/0/subject", "subject other")

      r = record()
      r.entries[3].evidence[1].application = "word-linux"
      expect_at(r, "undeclared-application", "/entries/2/evidence/0/application", "observed word-linux")

      r = record()
      r.entries[3].evidence[4].application = "word-linux"
      expect_at(r, "undeclared-application", "/entries/2/evidence/3/application",
        "stored with origin word-linux")

      r = record()
      r.entries[1].evidence[1].source = "nope"
      expect_at(r, "undeclared-source", "/entries/0/evidence/0/source", "source nope")

      r = record()
      r.applications[#r.applications + 1] = { key = "word-mac", name = "Word for Mac again", watched = false }
      expect_at(r, "key-duplicate", "/applications/4/key", "a second application word-mac")

      r = record()
      r.sources[#r.sources + 1] = { key = "std", title = "Other text", by = "Other body", role = "other",
        edition = "1", url = "https://example.org/other" }
      expect_at(r, "key-duplicate", "/sources/2/key", "a second source std")

      r = record()
      r.subjects[#r.subjects + 1] = { id = "ids", title = "Again", summary = "Again." }
      expect_at(r, "key-duplicate", "/subjects/1/id", "a second subject ids")
    end },

  { name = "dates must be calendar dates and revisions follow records", fn = function()
      local r = record()
      r.entries[1].recorded = "2026-02-30"
      expect_at(r, "date", "/entries/0/recorded", "recorded 2026-02-30")

      r = record()
      r.entries[3].evidence[1].date = "2026-13-01"
      expect_at(r, "date", "/entries/2/evidence/0/date", "observed 2026-13-01")

      r = record()
      r.entries[3].evidence[5].date = "2026-00-10"
      expect_at(r, "date", "/entries/2/evidence/4/date", "reported 2026-00-10")

      r = record()
      r.entries[4].revised = "2026-04-31"
      expect_at(r, "date", "/entries/3/revised", "revised 2026-04-31")

      r = record()
      r.entries[1].recorded = "2028-02-29"
      expect_clean(r, "recorded 2028-02-29")

      r = record()
      r.entries[1].recorded = "2000-02-29"
      expect_clean(r, "recorded 2000-02-29")

      r = record()
      r.entries[1].recorded = "2027-02-29"
      expect_at(r, "date", "/entries/0/recorded", "recorded 2027-02-29")

      r = record()
      r.entries[1].recorded = "2100-02-29"
      expect_at(r, "date", "/entries/0/recorded", "recorded 2100-02-29")

      r = record()
      r.entries[4].revised = "2026-12-01"
      expect_at(r, "revised-before-recorded", "/entries/3/revised", "revised 2026-12-01, recorded 2026-12-03")

      r = record()
      r.entries[4].revised = r.entries[4].recorded
      expect_clean(r, "revised on the day recorded")
    end },

  { name = "addresses must be absolute https", fn = function()
      local r = record()
      r.sources[1].url = "http://example.org/"
      expect_code(r, "schema", "http://example.org/")

      -- Each address goes into one of the three url fields in turn.
      local fields = {
        { "/sources/0/url", function(rec, u) rec.sources[1].url = u end },
        { "/entries/0/evidence/0/url", function(rec, u) rec.entries[1].evidence[1].url = u end },
        { "/entries/2/evidence/4/url", function(rec, u) rec.entries[3].evidence[5].url = u end },
      }
      local bad = { "https://", "https://exa mple.org/", "https://example", "https://example.org/a\nb" }
      for _, c in ipairs({ "<", ">", '"', "\\", "`" }) do bad[#bad + 1] = "https://example.org/" .. c end
      for i, u in ipairs(bad) do
        local f = fields[(i - 1) % #fields + 1]
        r = record()
        f[2](r, u)
        local p = expect_at(r, "url", f[1], "address [" .. u .. "]")
        assert(not codes(p).schema, "address [" .. u .. "] should pass the schema; got " .. show(p))
      end

      for i, u in ipairs({ "https://example.org", "https://example.org?q=1", "https://example.org#top",
          "https://sub.example-x.org/a_(b)?q=1#f" }) do
        local f = fields[(i - 1) % #fields + 1]
        r = record()
        f[2](r, u)
        expect_clean(r, "address [" .. u .. "]")
      end
    end },

  { name = "an application entry resting on a vendor must name the publisher", fn = function()
      local r = record()
      r.entries[2].statement = "X fails to load."
      expect_at(r, "vendor-unnamed", "/entries/1/statement", "statement without the vendor")

      local ev = r.entries[2].evidence
      ev[#ev + 1] = { type = "read", source = "std", locator = "1.2.3", says = "X is required." }
      expect_code(r, "vendor-unnamed", "with a read of the standard as well")

      ev[#ev + 1] = observed("word-mac", "16.115.3", "contradicts")
      expect_code(r, "vendor-unnamed", "with a contradicting observation")

      ev[#ev + 1] = observed("word-mac", "16.115.3", "supports")
      expect_no_code(r, "vendor-unnamed", "with a supporting observation")

      -- The rule is for application entries: a standard entry citing the vendor is not held to it.
      r = record()
      local std_ev = r.entries[1].evidence
      std_ev[#std_ev + 1] = { type = "read", source = "ven", locator = "4.5.6", says = "X fails to load." }
      expect_clean(r, "a standard entry citing the vendor")
    end },

  { name = "a statement supported by observation names the application and version observed", fn = function()
      local r = record()
      r.entries[3].statement = "Word for Mac 16.115.3 and 16.0 kept X when saving."
      expect_at(r, "statement-scope", "/entries/2/statement", "without Word for Windows")

      r = record()
      r.entries[3].statement = "Word for Mac 16.115.3 and Word for Windows kept X when saving."
      expect_at(r, "statement-scope", "/entries/2/statement", "without 16.0")

      r = record()
      r.entries[3].evidence[1].version = "16.1"
      expect_at(r, "statement-scope", "/entries/2/statement", "16.1 is not a whole token of 16.115.3")

      r = record()
      r.entries[3].evidence[2].version = "6.0"
      expect_at(r, "statement-scope", "/entries/2/statement", "6.0 is not a whole token of 16.0")

      r = record()
      r.entries[4].statement = "Pandoc wrote X."
      expect_at(r, "statement-scope", "/entries/3/statement", "tool entry without 3.8.3")

      r = record()
      table.insert(r.entries[3].evidence, 3, observed("word-web", "2026.11", "contradicts"))
      expect_clean(r, "an added word-web run that contradicts")

      r = record()
      r.entries[3].statement = "Word for Mac 16.115.3 kept X when saving, as did Word for Windows 16.0."
      expect_clean(r, "a version before a full stop")
    end },

  { name = "operation belongs to application entries alone", fn = function()
      local r = record()
      r.entries[2].operation = nil
      expect_at(r, "entry-operation", "/entries/1", "application entry without operation")

      r = record()
      r.entries[1].operation = "open"
      expect_at(r, "entry-operation", "/entries/0/operation", "standard entry with operation")

      r = record()
      r.entries[4].operation = "save"
      expect_at(r, "entry-operation", "/entries/3/operation", "tool entry with operation")
    end },

  { name = "a usedBy path must resolve inside the tree", fn = function()
      local where = "/entries/3/usedBy/0/path"
      for _, path in ipairs({
          "no/such/file.lua", "../outside.lua", "/etc/hosts",
          "Schemas/word-knowledge.v1.json",            -- letter case differs, on every file system
          "schemas/./word-knowledge.v1.json",          -- not canonical
          "schemas/../schemas/word-knowledge.v1.json", -- not canonical
          "schemas//word-knowledge.v1.json",           -- empty segment
          "schemas\\word-knowledge.v1.json",           -- backslash
          "schemas/word-knowledge.v1.json/x",          -- through a file
        }) do
        local r = record()
        r.entries[4].usedBy[1].path = path
        expect_at(r, "used-by-path", where, "usedBy path " .. path)
      end

      -- Leaving the tree is refused as such, even toward a file the tree holds.
      for _, path in ipairs({ "../outside.lua", "../schemas/word-knowledge.v1.json",
          "../../schemas/word-knowledge.v1.json" }) do
        local r = record()
        r.entries[4].usedBy[1].path = path
        local f = find_problem(expect_at(r, "used-by-path", where, "usedBy path " .. path), "used-by-path", where)
        assert(f.message:sub(1, #"leaves the tree") == "leaves the tree",
          "usedBy path " .. path .. ": the reason is not that it leaves the tree; got " .. tostring(f.message))
      end

      -- The path loses its fragment and is %-decoded before the walk.
      local r = record()
      r.entries[4].usedBy[1].path = "schemas/word%2Dknowledge.v1.json#top"
      expect_clean(r, "an escaped path with a fragment")

      -- Fail closed: a symlink scan that fails refuses every path.
      r = record()
      local p = expect_code(r, "used-by-path", "a root that does not exist",
        pandoc.path.join({ ROOT, "no-such-root" }))
      local f = find_problem(p, "used-by-path", where)
      assert(f and f.message:find("symlink scan failed", 1, true),
        "the scan's failure is named; got " .. tostring(f and f.message))
    end },

  { name = "a private marker in any decoded string or key is refused", fn = function()
      local markers = R().MARKERS
      assert(#markers == 9, "MARKERS holds " .. #markers .. " strings, not 9")
      local named = markers_where(function(m) return m:find("-", 1, true) ~= nil end)
      assert(#named == 3, "three markers hold a hyphen; got " .. #named)

      -- An escaped marker: the JSON text writes the hyphen as its escape (U+002D).
      local r = record()
      r.entries[1].statement = "@@STATEMENT@@"
      r.entries[1]["@@KEY@@"] = "x"
      local text = pandoc.json.encode(r)
      text = text:gsub("@@STATEMENT@@", function() return "see " .. json_escaped(named[1]) end)
      text = text:gsub("@@KEY@@", function() return json_escaped(named[2]) end)
      for _, m in ipairs(named) do
        assert(not text:find(m, 1, true), "the raw JSON text holds a marker unescaped")
      end
      local p = check(R().decode(text))
      assert(find_problem(p, "private-marker", "/entries/0/statement"),
        "escaped marker in a statement: no private-marker; got " .. show(p))
      assert(find_problem(p, "private-marker", "/entries/0/" .. named[2]),
        "escaped marker in a key: no private-marker; got " .. show(p))
      assert(codes(p).schema, "an extra entry key fails the schema; got " .. show(p))

      -- Without regard to ASCII letter case.
      local cased = markers_where(function(m) return m:find("[A-Z]") ~= nil end)[1]
      assert(upper_ascii(cased) ~= cased, "the upper-case spelling differs from the marker")
      r = record()
      r.entries[1].statement = upper_ascii(cased) .. "x"
      expect_at(r, "private-marker", "/entries/0/statement", "upper-case marker")

      -- Every marker, the five added to the first four among them, in strings
      -- throughout the record.
      local places = {
        { "/entries/0/statement", function(rec, s) rec.entries[1].statement = s end },
        { "/entries/0/terms/0", function(rec, s) rec.entries[1].terms[1] = s end },
        { "/entries/0/evidence/0/quote", function(rec, s) rec.entries[1].evidence[1].quote = s end },
        { "/sources/0/title", function(rec, s) rec.sources[1].title = s end },
        { "/subjects/0/summary", function(rec, s) rec.subjects[1].summary = s end },
        { "/applications/0/name", function(rec, s) rec.applications[1].name = s end },
        { "/entries/3/usedBy/0/what", function(rec, s) rec.entries[4].usedBy[1].what = s end },
        { "/entries/3/open", function(rec, s) rec.entries[4].open = s end },
        { "/entries/2/evidence/4/doesNotSay", function(rec, s) rec.entries[3].evidence[5].doesNotSay = s end },
      }
      for i, m in ipairs(markers) do
        local place = places[i]
        r = record()
        place[2](r, "a " .. m .. "x")
        expect_at(r, "private-marker", place[1], "marker " .. i .. " at " .. place[1])
      end
    end },

  { name = "one application with a supporting run and another with none", fn = function()
      local r = record()
      local e = r.entries[3]
      table.remove(e.evidence, 2) -- the word-windows run
      local rows = R().coverage(r, e)
      assert(#rows == 3, "three watched applications; got " .. #rows)
      assert(rows[1].key == "word-mac" and rows[1].name == "Word for Mac", "first row is word-mac")
      assert(rows[1].state == "supported", "word-mac: " .. tostring(rows[1].state))
      assert(#rows[1].runs == 1, "word-mac has one run")
      assert(rows[2].key == "word-windows" and rows[2].state == "not observed" and #rows[2].runs == 0,
        "word-windows is not observed")
      assert(rows[3].key == "word-web" and rows[3].state == "not observed" and #rows[3].runs == 0,
        "word-web is not observed")
      assert(R().state_text(rows[1]) == "supported: 16.115.3, 2026-12-03",
        "state_text: " .. R().state_text(rows[1]))
      assert(R().state_text(rows[2]) == "not observed", "state_text of a row without runs")
    end },

  { name = "runs of both outcomes under one key are mixed and all listed", fn = function()
      local r = record()
      local e = r.entries[3]
      e.evidence[#e.evidence + 1] = { type = "observed", application = "word-mac", version = "16.116",
        date = "2027-01-10", input = "A file with X.", result = "X was dropped.",
        outcome = "contradicts", observer = "project" }
      local rows = R().coverage(r, e)
      assert(rows[1].state == "mixed", "word-mac: " .. tostring(rows[1].state))
      assert(#rows[1].runs == 2 and rows[1].runs[1].version == "16.115.3"
        and rows[1].runs[2].version == "16.116", "both runs, in evidence order")
      assert(R().state_text(rows[1])
        == "mixed: supports 16.115.3, 2026-12-03; contradicts 16.116, 2027-01-10",
        "state_text: " .. R().state_text(rows[1]))
      -- The outside-reader mark follows its run.
      assert(R().state_text(rows[2]) == "supported: 16.0, 2026-12-04 (outside reader)",
        "state_text: " .. R().state_text(rows[2]))
    end },

  { name = "a contradicting run alone is contradicted", fn = function()
      local r = record()
      local e = r.entries[3]
      e.evidence[1].outcome = "contradicts"
      local rows = R().coverage(r, e)
      assert(rows[1].state == "contradicted", "word-mac: " .. tostring(rows[1].state))
      assert(R().state_text(rows[1]) == "contradicted: 16.115.3, 2026-12-03",
        "state_text: " .. R().state_text(rows[1]))
    end },

  { name = "stored and reported items never change the state", fn = function()
      local r = record()
      local e = r.entries[3]
      local kept = {}
      for _, item in ipairs(e.evidence) do
        if item.type ~= "observed" then kept[#kept + 1] = item end
      end
      e.evidence = kept
      local rows = R().coverage(r, e)
      assert(#rows == 3, "three rows; got " .. #rows)
      for i, row in ipairs(rows) do
        assert(row.state == "not observed" and #row.runs == 0, "row " .. i .. " is " .. row.state)
      end
    end },

  { name = "applications that are not watched get no row, and other entries none", fn = function()
      local r = record()
      local rows = R().coverage(r, r.entries[4])
      assert(type(rows) == "table" and #rows == 0, "a tool entry gives no rows")
      local e = r.entries[3]
      e.evidence[#e.evidence + 1] = { type = "observed", application = "pandoc", version = "3.8.3",
        date = "2026-12-03", input = "A file with X.", result = "X was kept.",
        outcome = "supports", observer = "project" }
      rows = R().coverage(r, e)
      assert(#rows == 3, "three rows; got " .. #rows)
      for _, row in ipairs(rows) do assert(row.key ~= "pandoc", "a row for pandoc") end
    end },

  { name = "the page starts with the generated line and holds the sections in order", fn = function()
      local text = render(record())
      local first = text:match("^[^\n]*")
      assert(first == "<!-- Generated by dev/vnext/knowledge/reference.lua from "
        .. "schemas/data/word-knowledge.v1.json. Do not edit. -->", "first line: " .. first)
      assert(text:sub(#first + 1, #first + 2) == "\n\n", "a blank line follows the generated line")
      local at = 1
      for _, heading in ipairs({ "# Word knowledge reference", "## What this reference is",
          "## How a claim is established", "## Identifiers", "## Coverage", "## Index of terms",
          "## Adding or correcting an entry" }) do
        local s, e = text:find("\n" .. heading .. "\n", at, true)
        assert(s, heading .. " is missing or out of order")
        at = e
      end
    end },

  { name = "each read item is labelled by its source's role, with edition and clause", fn = function()
      local r = record()
      r.sources[#r.sources + 1] = { key = "oth", title = "Other text", by = "Other body", role = "other",
        edition = "1", url = "https://example.org/other" }
      local ev = r.entries[1].evidence
      ev[#ev + 1] = { type = "read", source = "oth", locator = "7.8", says = "X is usual.", quote = "Is X usual?" }
      r.entries[2].evidence[1].quote = "X fails to load"
      expect_clean(r, "a read of an other source")
      local text = render(r)
      has(text, "- Standard: [Standard text](https://example.org/standard), ", "the page")
      has(text, "- Vendor's statement: [Vendor notes](https://example.org/notes), 2026-01-01, 4.5.6.", "the page")
      -- A quotation's sentence closes with one full stop: none is added after a
      -- quote that ends in a full stop, question mark or exclamation mark.
      local a = block(text, "ids.a-standard")
      has(a, '\n- Standard: [Standard text](https://example.org/standard), 5th edition, 2016, 1.2.3. '
        .. 'X is required. Quoted: "X shall be present." ([clause](https://example.org/standard#1.2.3))\n',
        "ids.a-standard")
      has(a, '\n- Other source: [Other text](https://example.org/other), 1, 7.8. X is usual. Quoted: "Is X usual?"\n',
        "ids.a-standard")
      has(block(text, "ids.b-vendor"), '\n- Vendor\'s statement: [Vendor notes](https://example.org/notes), '
        .. '2026-01-01, 4.5.6. X fails to load. Quoted: "X fails to load".\n', "ids.b-vendor")
      for _, doubled in ipairs({ '."."', '?".' }) do
        assert(not text:find(doubled, 1, true), "the page closes a quotation twice: " .. doubled)
      end
    end },

  { name = "an application entry shows each watched application's state under its statement", fn = function()
      local text = render(record())
      local c = block(text, "ids.c-observed")
      local coverage = "Coverage: Word for Mac: supported: 16.115.3, 2026-12-03. "
        .. "Word for Windows: supported: 16.0, 2026-12-04 (outside reader). Word for the web: not observed."
      has(c, coverage, "ids.c-observed")
      has(c, "Observed by an outside reader in Word for Windows 16.0 on 2026-12-04.", "ids.c-observed")
      local statement = c:find("Word for Mac 16.115.3 and Word for Windows 16.0 kept X when saving.", 1, true)
      assert(statement and statement < c:find(coverage, 1, true), "the coverage line follows the statement")
      has(block(text, "ids.b-vendor"),
        "Coverage: Word for Mac: not observed. Word for Windows: not observed. Word for the web: not observed.",
        "ids.b-vendor")
      for _, id in ipairs({ "ids.a-standard", "ids.d-tool" }) do
        assert(not block(text, id):find("Coverage:", 1, true), id .. " shows a coverage line")
      end
    end },

  { name = "the coverage table has one row per application entry", fn = function()
      local lines = section(render(record()), "Coverage")
      assert(lines[1] == "| Entry | Operation | Word for Mac | Word for Windows | Word for the web |",
        "header: " .. tostring(lines[1]))
      assert(lines[2] == "|---|---|---|---|---|", "delimiter row: " .. tostring(lines[2]))
      local rows = {}
      for _, line in ipairs(lines) do
        if line:sub(1, 3) == "| [" then rows[#rows + 1] = line end
      end
      assert(#rows == 2 and #lines == 4, "two rows; got " .. #rows .. " in " .. #lines .. " lines")
      local first = "| [ids.b-vendor](#ids.b-vendor) | open | not observed |"
      assert(rows[1]:sub(1, #first) == first, "first row: " .. rows[1])
      assert(rows[2] == "| [ids.c-observed](#ids.c-observed) | save | supported: 16.115.3, 2026-12-03 | "
        .. "supported: 16.0, 2026-12-04 (outside reader) | not observed |", "second row: " .. rows[2])
    end },

  { name = "the index lists each term once, whatever its letter case, linked to its entries", fn = function()
      local r = record()
      local a, b = r.entries[1].terms, r.entries[2].terms
      a[#a + 1] = "drawing identifier"
      a[#a + 1] = "drawing IDENTIFIER" -- a second spelling in one entry links it once
      a[#a + 1] = "w:shapeid"
      -- Byte-smaller than the spelling met first, which is the one shown.
      b[#b + 1] = "Drawing identifier"
      -- An XML qualified name keeps its letter case: a line of its own.
      b[#b + 1] = "w:shapeId"
      local text = render(r)
      local want = {
        "- alpha: [ids.a-standard](#ids.a-standard)",
        "- beta: [ids.b-vendor](#ids.b-vendor)",
        "- delta: [ids.d-tool](#ids.d-tool)",
        "- drawing identifier: [ids.a-standard](#ids.a-standard), [ids.b-vendor](#ids.b-vendor)",
        "- gamma: [ids.c-observed](#ids.c-observed)",
        "- w:shapeId: [ids.b-vendor](#ids.b-vendor)",
        "- w:shapeid: [ids.a-standard](#ids.a-standard)",
      }
      local lines = section(text, "Index of terms")
      assert(#lines == #want, "index lines: " .. table.concat(lines, " / "))
      for i, line in ipairs(want) do
        assert(lines[i] == line, "index line " .. i .. ": " .. tostring(lines[i]))
      end
      has(text, '<a id="ids.a-standard"></a>', "the page")
    end },

  { name = "markup characters and non-ASCII text come through intact", fn = function()
      local r = record()
      r.entries[1].statement = "Use <w:p> & keep it."
      local text = render(r)
      has(text, "\nUse &lt;w:p&gt; &amp; keep it.\n", "the page")
      assert(not text:find("<w:p>", 1, true), "the page holds <w:p> unescaped")

      r = record()
      r.entries[3].evidence[1].version = "16|2"
      r.entries[3].statement = "Word for Mac 16|2 and Word for Windows 16.0 kept X when saving."
      expect_clean(r, "a version holding a bar")
      text = render(r)
      local row
      for _, line in ipairs(section(text, "Coverage")) do
        if line:find("[ids.c-observed]", 1, true) then row = line end
      end
      assert(row, "no table row for ids.c-observed")
      has(row, "| supported: 16\\|2, 2026-12-03 |", "the ids.c-observed row")
      has(block(text, "ids.c-observed"), "Coverage: Word for Mac: supported: 16|2, 2026-12-03.", "ids.c-observed")

      r = record()
      local s = "Microsoft\u{2019}s limit is \u{2264} 2147483646."
      r.entries[1].statement = s
      expect_clean(r, "a statement holding non-ASCII text")
      has(render(r), "\n" .. s .. "\n", "the page")
    end },

  { name = "link destinations escape what Markdown could end them on", fn = function()
      local r = record()
      r.sources[1].url = "https://example.org/a_(b)"
      r.entries[1].evidence[1].url = "https://example.org/c_(d)#1.2.3"
      r.entries[3].evidence[5].url = "https://example.org/r_(s)"
      expect_clean(r, "addresses holding parentheses")
      local text = render(r)
      has(text, "](https://example.org/a_%28b%29)", "the page")
      has(text, "([clause](https://example.org/c_%28d%29#1.2.3))", "the page")
      has(text, "[example.org](https://example.org/r_%28s%29)", "the page")
      for _, raw in ipairs({ "a_(b)", "c_(d)", "r_(s)" }) do
        assert(not text:find(raw, 1, true), "the page holds " .. raw)
      end
      -- A usedBy path is the one destination that may hold a space, < or >.
      has(render(record()), "Relied on by: A test ([path](../../../schemas/word-knowledge.v1.json))", "the page")
      r = record()
      r.entries[4].usedBy[1].path = "dev/a b/(c)<d>.md"
      has(render(r), "([path](../../../dev/a%20b/%28c%29%3Cd%3E.md))", "the page")
      -- & is written as a backslash escape, never as %26, so no character
      -- reference forms and a query string keeps its meaning.
      r = record()
      r.sources[1].url = "https://example.org/q?a=1&b=2"
      expect_clean(r, "an address holding &")
      r.entries[4].usedBy[1].path = "dev/a&b.md"
      text = render(r)
      has(text, "](https://example.org/q?a=1\\&b=2)", "the page")
      has(text, "([path](../../../dev/a\\&b.md))", "the page")
      assert(not text:find("%26", 1, true), "the page writes & as %26")
    end },

  { name = "a record address holding a character reference reaches the reader as written", fn = function()
      local named = markers_where(function(m) return m:find("-", 1, true) ~= nil end)[1]
      -- The marker with its first byte written as a character reference.
      local url = "https://example.test/" .. string.format("&#x%x;", named:byte(1)) .. named:sub(2)
      local urls = { url, url .. "#1.2.3", url .. "?a=1&b=2" }
      local r = record()
      r.sources[1].url = urls[1]
      r.entries[1].evidence[1].url = urls[2]
      r.entries[3].evidence[5].url = urls[3]
      for _, u in ipairs(urls) do
        for _, m in ipairs(R().MARKERS) do assert(not u:find(m, 1, true), u .. " holds a marker") end
      end
      expect_clean(r, "addresses holding a character reference")
      local text = render(r)
      expect_page_clean(text, ROOT, "the page rendered from them")
      -- The destinations Pandoc's GFM reader gives: each address byte for
      -- byte, and no marker.
      local targets = {}
      pandoc.read(text, "gfm"):walk({ Link = function(l) targets[#targets + 1] = l.target end })
      for _, u in ipairs(urls) do
        local found = false
        for _, t in ipairs(targets) do found = found or t == u end
        assert(found, "the reader gives no destination equal to " .. u .. "; got " .. table.concat(targets, " "))
      end
      for _, t in ipairs(targets) do
        for _, m in ipairs(R().MARKERS) do
          assert(not t:find(m, 1, true), "the reader gives a destination holding a marker: " .. t)
        end
      end
    end },

  { name = "a page that Pandoc's GFM reader cannot read fails", fn = function()
      -- An invalid UTF-8 byte stops the reader; no link goes unchecked for it.
      local p = check_page(link("https://example.org/a\255b"), ROOT)
      local f = find_problem(p, "page-link", R().PAGE)
      assert(f and f.message:find("GFM reader", 1, true),
        "a page the reader cannot read: no page-link at " .. R().PAGE .. "; got " .. show(p))
    end },

  { name = "rendering is stable", fn = function()
      local r = record()
      local text = render(r)
      assert(render(r) == text and render(record()) == text, "two renders differ")
      assert(text:sub(-1) == "\n" and text:sub(-2, -2) ~= "\n", "the text does not end with exactly one newline")
    end },

  { name = "a link to a file that only the private tree holds fails", fn = function()
      local file = "_extensions/docstyle/vnext/private-only/example.lua"
      local dest = "../../../" .. file
      -- A link text may hold balanced brackets, as a vendor's title does: the
      -- destination follows the final "](". Bracketed text with no
      -- destination is not a link.
      local page = "[[MS-OI29500]: Office Implementation Information for ISO/IEC 29500](" .. dest .. ")\n\n"
        .. "Open: whether [MS-DOCX] says more.\n"
      local r = record()
      r.entries[4].usedBy[1].path = file
      local where = "/entries/3/usedBy/0/path"
      in_tree({ R().SCHEMA, file }, function(root)
        expect_page_clean(page, root, "the tree that holds " .. file)
        local p = check(r, root)
        assert(#p == 0, "usedBy path in the tree that holds it: expected no problem; got " .. show(p))
      end)
      in_tree({ R().SCHEMA }, function(root)
        local p = expect_page_link(page, root, dest, "does not exist", "the tree that lacks " .. file)
        assert(#p == 1, "one problem, for the one link; got " .. show(p))
        p = check(r, root)
        assert(find_problem(p, "used-by-path", where),
          "usedBy path in the tree that lacks it: no used-by-path at " .. where .. "; got " .. show(p))
      end)
    end },

  { name = "a link that leaves the tree after normalization fails", fn = function()
      in_tree({ "dev/vnext/knowledge/reference.lua" }, function(root)
        for _, c in ipairs({
            { "../../../../x.md", "leaves the tree" },
            { "/etc/hosts", "absolute path" },
            { "a/../../../../../x.md", "noncanonical path" },
            { "a/../reference.lua", "noncanonical path" }, -- refused before the walk
          }) do
          expect_page_link(link(c[1]), root, c[1], c[2], "link " .. c[1])
        end
        expect_page_clean(link("reference.lua"), root, "link reference.lua")
        -- A local link is resolved as Pandoc's GFM reader gives it, character
        -- references read.
        expect_page_clean(link("reference&#x2e;lua"), root, "link reference&#x2e;lua")
        expect_page_link(link("a&#x2f;..&#x2f;x.md"), root, "a/../x.md", "noncanonical path",
          "link a&#x2f;..&#x2f;x.md")
      end)
    end },

  { name = "a fragment link must name an anchor on the page", fn = function()
      local anchor = '<a id="ids.a"></a>\n\n'
      expect_page_link(anchor .. link("#no-such"), ROOT, "#no-such", nil, "[x](#no-such)")
      expect_page_clean(anchor .. link("#ids.a"), ROOT, "[x](#ids.a) with its anchor")
      -- An anchor is one the reader reads as raw HTML; in a code span it is text.
      expect_page_link("`" .. anchor:gsub("\n", "") .. "`\n\n" .. link("#ids.a"), ROOT, "#ids.a", "no anchor",
        "[x](#ids.a) with its anchor in a code span")
    end },

  { name = "raw HTML other than an entry anchor and the generated comment fails", fn = function()
      local named = markers_where(function(m) return m:find("-", 1, true) ~= nil end)[1]
      local referenced = string.format("&#x%x;", named:byte(1)) .. named:sub(2)
      local generated = render(record()):match("^[^\n]*")
      -- The two forms render writes pass.
      expect_page_clean(generated .. "\n\n# T\n\n" .. '<a id="ids.a"></a>\n\n' .. link("#ids.a"), ROOT,
        "the generated comment and an entry anchor")
      -- {text, where of the page-html}: the raw HTML, without a final newline.
      for _, c in ipairs({
          { '<a href="https://example.test/' .. referenced .. '">x</a>\n',
            '<a href="https://example.test/' .. referenced .. '">' },
          { "x <a href=\"#ids.a\">y</a> z\n", "</a>" }, -- a closing tag after no entry anchor
          { "<!-- a note -->\n", "<!-- a note -->" },
          { generated .. " <b>x</b>\n", generated .. " <b>x</b>" },
          { "<div>\n\n[x](https://example.org/)\n\n</div>\n", "<div>" },
          { '<a id="ids.a">text</a>\n', '<a id="ids.a">' },
          { '<a id="Ids.A"></a>\n', '<a id="Ids.A">' },
          { "see <br> here\n", "<br>" },
        }) do
        local p = check_page(c[1], ROOT)
        assert(find_problem(p, "page-html", c[2]),
          c[1]:match("^[^\n]*") .. ": no page-html at " .. c[2] .. "; got " .. show(p))
      end
    end },

  { name = "a marker in the page text or in an escaped link destination fails", fn = function()
      local named = markers_where(function(m) return m:find("-", 1, true) ~= nil end)[1]
      local escaped = (named:gsub("%-", "%%2D"))
      local slashed = (named:gsub("%-", "\\-")) -- a Markdown backslash escape
      -- The marker with its first byte written as a character reference.
      local referenced = string.format("&#x%x;", named:byte(1)) .. named:sub(2)
      local page = R().PAGE
      -- Each page holds its marker only escaped, so the raw page text does not
      -- hold it. {text, where of the private-marker, where of a page-link or nil}.
      -- A destination is reported as Pandoc's GFM reader gives it.
      for _, c in ipairs({
          { link("https://example.org/" .. escaped), "https://example.org/" .. escaped },
          { link("https://example.org/%2Fprivate%2Ftmp/"), "https://example.org/%2Fprivate%2Ftmp/" },
          { link("https://example.org/x_%28y%29/" .. escaped), "https://example.org/x_%28y%29/" .. escaped },
          { link("https://example.org/x#" .. escaped), "https://example.org/x#" .. escaped },
          { "<https://example.org/" .. escaped .. ">\n", "https://example.org/" .. escaped },
          { "[x](https://example.org/" .. escaped, "https://example.org/" .. escaped }, -- never closed: a bare address
          -- Backslash escapes and character references are read as Markdown
          -- reads them, and a bare address is a link. A parenthesis the reader
          -- leaves raw, which render never writes, is refused.
          { link("https://example.org/a\\)b/" .. escaped), "https://example.org/a)b/" .. escaped,
            "https://example.org/a)b/" .. escaped },
          { link("https://example.org/" .. slashed), "https://example.org/" .. named },
          { link("https://example.test/" .. referenced), "https://example.test/" .. named },
          { "see https://example.org/?f=%2FUsers%2Fx\n", "https://example.org/?f=%2FUsers%2Fx" },
          -- The text the reader produces holds the marker: a character
          -- reference in prose, emphasis inside the marker, a footnote, a
          -- link's title.
          { "see " .. referenced .. "\n", page },
          { "see " .. (named:gsub("%-", "-*", 1)) .. "*\n", page },
          { "x[^1]\n\n[^1]: see " .. referenced .. "\n", page },
          { '[x](https://example.org/ "' .. referenced .. '")\n', page },
          -- Text that is no link (a code span, a reference definition never
          -- used): the page text, unescaped and then decoded, holds the marker.
          { "see \\/Users\\/x\n", page },
          { "[x]: https://example.org/" .. escaped .. "\n", page },
          { "see `https://example.org/a\\Users%5Cx`\n", page }, -- no escape: U is not punctuation
          { "see `https://example.org/%5CUsers%5C/x`\n", page }, -- decoded after the escapes are removed
        }) do
        local text, where, link_where = c[1], c[2], c[3]
        local label = text:match("^[^\n]*")
        for _, m in ipairs(R().MARKERS) do
          assert(not text:find(m, 1, true), label .. ": the page text holds a marker unescaped")
        end
        local p = check_page(text, ROOT)
        assert(find_problem(p, "private-marker", where), label .. ": no private-marker at " .. where .. "; got " .. show(p))
        assert(link_where == nil or find_problem(p, "page-link", link_where),
          label .. ": no page-link at " .. tostring(link_where) .. "; got " .. show(p))
      end

      -- Each marker shows once, whichever scans find it.
      local p = check_page("see /Users/x\n", ROOT)
      assert(#p == 1 and find_problem(p, "private-marker", page),
        "the text see /Users/x: expected one private-marker; got " .. show(p))
      p = check_page(link("https://example.org/" .. escaped), ROOT)
      assert(#p == 1, "a marker in a destination: expected one private-marker; got " .. show(p))
      p = check_page("see " .. referenced .. " and " .. referenced .. "\n\n" .. referenced .. "\n", ROOT)
      assert(#p == 1 and find_problem(p, "private-marker", page),
        "a marker the reader's text holds three times: expected one private-marker; got " .. show(p))

      -- The page's source is published too: the raw scan finds a marker that
      -- removing the escapes would hide ("\(" reads as "(").
      p = check_page("see C:\\Users\\(name)\n", ROOT)
      assert(#p == 1 and find_problem(p, "private-marker", page),
        "the text see C:\\Users\\(name): expected one private-marker; got " .. show(p))

      -- A raw parenthesis, which render never writes, ends the destination early.
      p = check_page(link("https://example.org/a_(b)/" .. escaped), ROOT)
      assert(codes(p)["private-marker"] or codes(p)["page-link"],
        "a hand-written raw parenthesis gives neither private-marker nor page-link; got " .. show(p))
    end },

  { name = "a link through a symbolic link fails, whether it points out of the tree or into it", fn = function()
      pandoc.system.with_temporary_directory("word-knowledge", function(dir)
        local root = pandoc.path.join({ dir, "tree" })
        local outside = pandoc.path.join({ dir, "outside" })
        write(root, R().SCHEMA, "x\n")
        write(outside, "x.md", "x\n")
        local page_dir = pandoc.path.join({ root, "dev", "vnext", "knowledge" })
        pandoc.system.make_directory(page_dir, true)
        symlink(outside, pandoc.path.join({ page_dir, "out" }))
        symlink(pandoc.path.join({ root, "schemas" }), pandoc.path.join({ page_dir, "in" }))
        for _, dest in ipairs({ "out/x.md", "in/word-knowledge.v1.json" }) do
          local fh = assert(io.open(pandoc.path.join({ page_dir, dest }), "rb"), dest .. " cannot be opened through its link")
          fh:close()
          expect_page_link(link(dest), root, dest, "symlink: ", "link " .. dest)
        end
        local r = record()
        r.entries[4].usedBy[1].path = "dev/vnext/knowledge/in/word-knowledge.v1.json"
        local where = "/entries/3/usedBy/0/path"
        local p = check(r, root)
        local f = find_problem(p, "used-by-path", where)
        assert(f and f.message:sub(1, 9) == "symlink: ",
          "usedBy path through in: no used-by-path starting 'symlink: '; got " .. show(p)
          .. (f and (" (" .. f.message .. ")") or ""))
        expect_page_clean(link("../../../schemas/word-knowledge.v1.json"), root, "the schema, through no link")
      end)
    end },

  { name = "a stale page fails", fn = function()
      in_tree({}, function(root)
        write(root, R().SCHEMA, read(pandoc.path.join({ ROOT, R().SCHEMA })))
        write(root, R().SOURCE, pandoc.json.encode(record()))
        write(root, "README.md", "# A stub\n\n## Licence\n") -- the page links to its Licence section; a stub will do
        write(root, R().TOOL, read(pandoc.path.join({ ROOT, R().TOOL })))
        local page = render(record())
        write(root, R().PAGE, page)
        local p = R().verify(root, JS())
        assert(#p == 0, "the page as rendered: expected no problem; got " .. show(p))

        local changed = page:gsub("# Word knowledge reference", "# Ward knowledge reference", 1)
        assert(#changed == #page and changed ~= page, "one byte of the page changes")
        write(root, R().PAGE, changed)
        p = R().verify(root, JS())
        assert(#p == 1 and find_problem(p, "stale-page", R().PAGE),
          "one byte changed: expected stale-page alone; got " .. show(p))

        -- verify checks the page in the tree: each link it holds must resolve.
        write(root, R().PAGE, page)
        assert(os.remove(pandoc.path.join({ root, "README.md" })))
        p = R().verify(root, JS())
        assert(#p == 1 and find_problem(p, "page-link", "../../../README.md#licence"),
          "without README.md: expected page-link alone; got " .. show(p))

        -- A record that check refuses is reported as such; the page is neither
        -- checked nor compared.
        local r = record()
        r.entries[1].evidence[1].source = "nope"
        write(root, R().SOURCE, pandoc.json.encode(r))
        p = R().verify(root, JS())
        assert(codes(p)["undeclared-source"] and not codes(p)["page-link"] and not codes(p)["stale-page"],
          "a record check refuses: expected its problems alone; got " .. show(p))
      end)
    end },

  { name = "a link whose letter case differs from the file fails", fn = function()
      in_tree({ R().SCHEMA }, function(root)
        local dest = "../../../Schemas/word-knowledge.v1.json"
        expect_page_link(link(dest), root, dest, "letter case differs", "link " .. dest)
        expect_page_clean(link("../../../schemas/word-knowledge.v1.json"), root, "the link in the file's letter case")
      end)
    end },

  { name = "the reference passes every check in this tree", fn = function()
      local p = R().verify(ROOT, JS())
      assert(#p == 0, "verify of this tree: expected no problem; got " .. show(p))
    end },

  { name = "the repository README points to the page", fn = function()
      -- An absolute address, because the package site does not copy dev/.
      has(read(pandoc.path.join({ ROOT, "README.md" })),
        "](https://github.com/DougManuel/docstyle/blob/main/dev/vnext/knowledge/README.md)", "README.md")
    end },
}
