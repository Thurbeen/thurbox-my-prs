local M = {}

M.STATES = {
  { key = "needs", title = "NEEDS YOU" },
  { key = "ready", title = "READY TO MERGE" },
  { key = "waiting", title = "WAITING ON REVIEW" },
  { key = "draft", title = "DRAFTS" },
}

local RANK = {}
for i, s in ipairs(M.STATES) do
  RANK[s.key] = i
end

local function split(line)
  local fields = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do
    fields[#fields + 1] = field
  end
  return fields
end

local function blank(v)
  if v == nil or v == "" then
    return nil
  end
  return v
end

local function div(a, b)
  return math.floor(a / b)
end

local function days_from_civil(y, m, d)
  y = m <= 2 and y - 1 or y
  local era = div(y >= 0 and y or y - 399, 400)
  local yoe = y - era * 400
  local doy = div(153 * (m + (m > 2 and -3 or 9)) + 2, 5) + d - 1
  local doe = yoe * 365 + div(yoe, 4) - div(yoe, 100) + doy
  return era * 146097 + doe - 719468
end

function M.iso_ms(iso)
  if not iso then
    return nil
  end
  local y, mo, d, h, mi, s, rest = iso:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)%.?%d*(.*)$")
  if not y then
    return nil
  end
  local offset = 0
  local sign, oh, om = rest:match("^([+-])(%d%d):?(%d%d)$")
  if sign then
    offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "+" and 1 or -1)
  elseif rest ~= "Z" and rest ~= "" then
    return nil
  end
  local days = days_from_civil(tonumber(y), tonumber(mo), tonumber(d))
  local secs = days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(s) - offset
  return secs * 1000
end

function M.age(iso, now_ms)
  return M.age_ms(M.iso_ms(iso), now_ms)
end

function M.age_ms(at, now_ms)
  if not at or not now_ms then
    return ""
  end
  local s = math.max(0, div(now_ms - at, 1000))
  if s < 60 then
    return "now"
  elseif s < 3600 then
    return div(s, 60) .. "m"
  elseif s < 86400 then
    return div(s, 3600) .. "h"
  elseif s < 86400 * 14 then
    return div(s, 86400) .. "d"
  elseif s < 86400 * 60 then
    return div(s, 86400 * 7) .. "w"
  elseif s < 86400 * 365 then
    return div(s, 86400 * 30) .. "mo"
  end
  return div(s, 86400 * 365) .. "y"
end

function M.parse(text)
  local out = { forges = {}, prs = {} }
  for line in (text or ""):gmatch("[^\n]+") do
    local f = split(line)
    if f[1] == "error" then
      return nil, f[2] or "error"
    elseif f[1] == "forge" then
      out.forges[#out.forges + 1] = {
        kind = f[2],
        host = blank(f[3]) ~= "-" and blank(f[3]) or nil,
        state = f[4],
        login = blank(f[5]),
        message = blank(f[6]),
      }
    elseif f[1] == "pr" and f[7] then
      out.prs[#out.prs + 1] = {
        id = "pr:" .. f[7],
        kind = f[2],
        host = f[3],
        repo = f[4],
        number = f[5],
        title = f[6],
        url = f[7],
        draft = f[8] == "1",
        ci = f[9],
        review = f[10],
        conflict = f[11] == "1",
        created = blank(f[12]),
        updated = blank(f[13]),
        branch = blank(f[14]),
        path = blank(f[15]),
      }
    elseif f[1] == "fetched" then
      out.fetched_ms = M.iso_ms(f[2])
    end
  end
  if #out.forges == 0 and #out.prs == 0 then
    return nil, "no answer"
  end
  return out
end

function M.state(pr)
  if pr.draft then
    return "draft"
  elseif pr.ci == "fail" or pr.review == "changes" or pr.conflict then
    return "needs"
  elseif pr.review == "approved" and pr.ci ~= "pending" then
    return "ready"
  end
  return "waiting"
end

function M.reason(pr)
  if pr.review == "changes" then
    return "changes requested"
  elseif pr.ci == "fail" then
    return "CI failing"
  elseif pr.conflict then
    return "merge conflict"
  end
  return nil
end

local function by_urgency(items)
  local indexed = {}
  for i, item in ipairs(items) do
    indexed[i] = { item = item, i = i, rank = RANK[M.state(item)] }
  end
  table.sort(indexed, function(a, b)
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    return a.i < b.i
  end)
  local out = {}
  for i, e in ipairs(indexed) do
    out[i] = e.item
  end
  return out
end

function M.groups(prs, by)
  local groups = {}
  if by == "repo" then
    local index = {}
    for _, pr in ipairs(prs) do
      local g = index[pr.repo]
      if not g then
        g = { key = "repo:" .. pr.repo, title = pr.repo, items = {} }
        index[pr.repo] = g
        groups[#groups + 1] = g
      end
      g.items[#g.items + 1] = pr
    end
    table.sort(groups, function(a, b)
      return a.title < b.title
    end)
    for _, g in ipairs(groups) do
      g.items = by_urgency(g.items)
    end
    return groups
  end
  for _, s in ipairs(M.STATES) do
    local items = {}
    for _, pr in ipairs(prs) do
      if M.state(pr) == s.key then
        items[#items + 1] = pr
      end
    end
    if #items > 0 then
      groups[#groups + 1] = { key = s.key, title = s.title, items = items }
    end
  end
  return groups
end

function M.order(groups)
  local flat = {}
  for _, g in ipairs(groups) do
    for _, item in ipairs(g.items) do
      flat[#flat + 1] = item
    end
  end
  return flat
end

function M.counts(prs)
  local c = { needs = 0, ready = 0, waiting = 0, draft = 0, total = #prs }
  for _, pr in ipairs(prs) do
    local s = M.state(pr)
    c[s] = c[s] + 1
  end
  return c
end

function M.short_repo(repo)
  return (repo or ""):match("([^/]+)$") or repo
end

function M.session_name(pr)
  return M.short_repo(pr.repo) .. "-" .. pr.number
end

function M.quote(word)
  return "'" .. tostring(word):gsub("'", "'\\''") .. "'"
end

function M.repo_paths(repos, sessions)
  local out, seen = {}, {}
  local function add(path)
    if path and path ~= "" and not seen[path] then
      seen[path] = true
      out[#out + 1] = path
    end
  end
  for _, repo in ipairs(repos or {}) do
    add(repo.path)
  end
  for _, session in ipairs(sessions or {}) do
    add(session.cwd)
  end
  return out
end

function M.list_command(helper, repos)
  local words = { M.quote(helper), "list" }
  if repos and #repos > 0 then
    words[#words + 1] = "--"
    for _, repo in ipairs(repos) do
      words[#words + 1] = M.quote(repo)
    end
  end
  return table.concat(words, " ")
end

return M
