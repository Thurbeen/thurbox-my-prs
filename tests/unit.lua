local model = require("thurbox-my-prs.lib.model")

local failures, passed = 0, 0

local function check(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
  else
    failures = failures + 1
    io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
  end
end

local function eq(got, want, what)
  if got ~= want then
    error(("%s: got %s, want %s"):format(what or "value", tostring(got), tostring(want)), 2)
  end
end

local function pr(fields)
  local row = {
    "pr",
    "github",
    "github.com",
    "acme/api",
    "1",
    "title",
    "https://github.com/acme/api/pull/1",
    "0",
    "none",
    "none",
    "0",
    "2026-12-06T10:00:00Z",
    "2026-12-06T10:00:00Z",
    "feat",
    "",
  }
  for i, v in pairs(fields) do
    row[i] = v
  end
  row[7] = ("https://github.com/%s/pull/%s"):format(row[4], row[5])
  return table.concat(row, "\t")
end

local LIST = table.concat({
  "forge\tgithub\tgithub.com\tok\tmock-user\t",
  "forge\tgitlab\tgitlab.example.com\tlogged-out\t\t401 Unauthorized",
  pr({ [5] = "412", [9] = "fail", [15] = "/src/api" }),
  pr({ [4] = "acme/web", [5] = "1873", [9] = "pass", [10] = "changes" }),
  pr({ [5] = "409", [9] = "pass", [10] = "approved" }),
  pr({ [4] = "octo/cli", [5] = "88", [9] = "pending", [10] = "required" }),
  pr({ [4] = "acme/web", [5] = "1869", [11] = "1" }),
  pr({ [4] = "octo/cli", [5] = "85", [8] = "1", [9] = "fail" }),
  "noise",
  "fetched\t2026-12-06T12:00:00Z",
}, "\n")

check("parse reads forges, rows and the fetch time", function()
  local got = assert(model.parse(LIST))
  eq(#got.forges, 2, "forges")
  eq(got.forges[1].kind, "github")
  eq(got.forges[1].state, "ok")
  eq(got.forges[1].login, "mock-user")
  eq(got.forges[2].state, "logged-out")
  eq(got.forges[2].message, "401 Unauthorized")
  eq(#got.prs, 6, "prs")
  local first = got.prs[1]
  eq(first.id, "pr:https://github.com/acme/api/pull/412")
  eq(first.number, "412")
  eq(first.ci, "fail")
  eq(first.draft, false)
  eq(first.conflict, false)
  eq(first.path, "/src/api")
  eq(got.prs[2].path, nil)
  eq(got.fetched_ms, model.iso_ms("2026-12-06T12:00:00Z"))
end)

check("parse refuses an empty answer and an error line", function()
  eq(model.parse(""), nil)
  local none, why = model.parse("error\tboom\n")
  eq(none, nil)
  eq(why, "boom")
end)

check("state puts each row in the group that says what it waits on", function()
  local got = assert(model.parse(LIST))
  local want = { "needs", "needs", "ready", "waiting", "needs", "draft" }
  for i, row in ipairs(got.prs) do
    eq(model.state(row), want[i], "row " .. i)
  end
end)

check("reason names what a row needs from you", function()
  local got = assert(model.parse(LIST))
  eq(model.reason(got.prs[1]), "CI failing")
  eq(model.reason(got.prs[2]), "changes requested")
  eq(model.reason(got.prs[5]), "merge conflict")
  eq(model.reason(got.prs[3]), nil)
end)

check("groups by state come in a fixed order and skip empty groups", function()
  local got = assert(model.parse(LIST))
  local groups = model.groups(got.prs, "state")
  eq(#groups, 4, "groups")
  eq(groups[1].key, "needs")
  eq(#groups[1].items, 3)
  eq(groups[2].key, "ready")
  eq(groups[3].key, "waiting")
  eq(groups[4].key, "draft")
  local quiet = model.groups({ got.prs[3] }, "state")
  eq(#quiet, 1)
  eq(quiet[1].key, "ready")
end)

check("groups by repository sort by name and rows by urgency", function()
  local got = assert(model.parse(LIST))
  local groups = model.groups(got.prs, "repo")
  eq(#groups, 3)
  eq(groups[1].title, "acme/api")
  eq(groups[1].items[1].number, "412")
  eq(groups[1].items[2].number, "409")
  eq(groups[3].title, "octo/cli")
  eq(groups[3].items[1].number, "88")
end)

check("order lists rows as the groups draw them", function()
  local got = assert(model.parse(LIST))
  local flat = model.order(model.groups(got.prs, "state"))
  eq(#flat, 6)
  eq(flat[1].number, "412")
  eq(flat[6].number, "85")
end)

check("counts tally each state", function()
  local got = assert(model.parse(LIST))
  local c = model.counts(got.prs)
  eq(c.needs, 3)
  eq(c.ready, 1)
  eq(c.waiting, 1)
  eq(c.draft, 1)
  eq(c.total, 6)
end)

check("iso_ms reads UTC and offsets", function()
  eq(model.iso_ms("1970-01-01T00:00:00Z"), 0)
  eq(model.iso_ms("1970-01-02T00:00:01Z"), 86401000)
  eq(model.iso_ms("2026-12-06T12:00:00+02:00"), model.iso_ms("2026-12-06T10:00:00Z"))
  eq(model.iso_ms("2026-12-06T10:00:00.123Z"), model.iso_ms("2026-12-06T10:00:00Z"))
  eq(model.iso_ms("garbage"), nil)
end)

check("age is short and relative", function()
  local now = model.iso_ms("2026-12-06T12:00:00Z")
  eq(model.age("2026-12-06T11:59:30Z", now), "now")
  eq(model.age("2026-12-06T11:20:00Z", now), "40m")
  eq(model.age("2026-12-06T07:00:00Z", now), "5h")
  eq(model.age("2026-12-04T09:00:00Z", now), "2d")
  eq(model.age("2026-11-15T12:00:00Z", now), "3w")
  eq(model.age("2026-07-01T12:00:00Z", now), "5mo")
  eq(model.age("2024-07-01T12:00:00Z", now), "2y")
  eq(model.age(nil, now), "")
  eq(model.age_ms(now - 120000, now), "2m")
end)

check("session_name is short and names the change", function()
  eq(model.session_name({ repo = "acme/api", number = "412" }), "api-412")
end)

check("short_repo keeps the name and drops the owner", function()
  eq(model.short_repo("acme/api"), "api")
  eq(model.short_repo("group/sub/proj"), "proj")
end)

check("quote makes a word safe for sh", function()
  eq(model.quote("/a b/it's"), "'/a b/it'\\''s'")
end)

check("repo_paths lists remembered repositories, then session directories, once each", function()
  local paths = model.repo_paths(
    { { path = "/src/a", name = "a" } },
    { { cwd = "/src/b" }, { cwd = "/src/a" }, {} }
  )
  eq(#paths, 2)
  eq(paths[1], "/src/a")
  eq(paths[2], "/src/b")
end)

check("list_command passes the repositories thurbox knows", function()
  eq(model.list_command("/x/my-prs", { "/src/a" }), "'/x/my-prs' list -- '/src/a'")
  eq(model.list_command("/x/my-prs", {}), "'/x/my-prs' list")
end)

io.stdout:write(("%d passed, %d failed\n"):format(passed, failures))
if failures > 0 then
  os.exit(1)
end
