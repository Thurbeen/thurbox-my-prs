local model = require("thurbox-my-prs.lib.model")
local render_look = require("thurbox-my-prs.lib.render")
local panels = require("lib.panels")
local ui = require("lib.ui")

local NAME = "myprs"
local SLOT = "prs"
local OPEN = "myprs.toggle"
local LIST_KEY = "myprs.list"
local CACHED_KEY = "myprs.cached"
local LIST_TTL = 300
local LIST_TIMEOUT = 120
local STALE_MS = LIST_TTL * 1000
local ASK_SETTLE_MS = 3000

local held = { data = nil, error = nil, key = nil, cmd = nil, seen = {}, asked = {}, fresh_at = {} }
local memo = {}

local function helper()
  return (thurbox.ui_dir or ".") .. "/thurbox-my-prs/bin/my-prs"
end

local function grouping()
  return state.group or "state"
end

local function look()
  return state.look or "table"
end

local function read_runs()
  local runs = thurbox.runs or {}
  local live, cached = held.key and runs[held.key], runs[CACHED_KEY]
  local live_out, cached_out = live and live.stdout, cached and cached.stdout
  if live_out == held.live_out and cached_out == held.cached_out then
    return
  end
  held.live_out, held.cached_out = live_out, cached_out
  if live and live.state ~= "pending" then
    local parsed, err = model.parse(live.stdout)
    if parsed then
      held.data, held.error = parsed, nil
      return
    end
    held.error = live.timed_out and "timed out" or (live.error or err)
  end
  if not held.data and cached and cached.state ~= "pending" then
    held.data = model.parse(cached.stdout)
  end
end

local function view_model()
  local data = held.data
  if not data then
    return nil
  end
  if memo.data ~= data or memo.group ~= grouping() then
    memo.data, memo.group = data, grouping()
    memo.groups = model.groups(data.prs, grouping())
    memo.flat = model.order(memo.groups)
  end
  return memo
end

local function items()
  local m = view_model()
  return m and m.flat or {}
end

local function cursor()
  return ui.cursor(NAME, items())
end

local function selected()
  return cursor():item()
end

local function say(text, level)
  command("message", { text = text, level = level or "info" })
end

local function open(pr)
  if pr then
    command("open", { text = pr.url })
  end
end

local function copy(pr)
  if not pr then
    return
  end
  state.copy_serial = (state.copy_serial or 0) + 1
  state.copy = {
    key = "myprs.copy:" .. state.copy_serial,
    cmd = model.quote(helper()) .. " copy " .. model.quote(pr.url),
    url = pr.url,
  }
end

local function agent_for_new_session()
  for _, session in ipairs(thurbox.sessions or {}) do
    if session.id == store.selected and session.agent and session.agent ~= "" then
      return session.agent
    end
  end
  local first = (thurbox.agents or {})[1]
  return first and first.name or nil
end

local function start_session(pr)
  if not pr then
    return
  end
  if not pr.path then
    say(
      ("no local clone of %s that thurbox knows: add it as a repository first"):format(pr.repo),
      "error"
    )
    return
  end
  command("create", {
    agent = agent_for_new_session(),
    repo = pr.path,
    branch = pr.branch,
    worktree = true,
    text = model.session_name(pr),
  })
  say(("new session on %s #%s, branch %s"):format(pr.repo, pr.number, pr.branch or "?"))
end

local ACTIONS = {
  ["myprs.next"] = function()
    cursor():move(1)
  end,
  ["myprs.previous"] = function()
    cursor():move(-1)
  end,
  ["myprs.open"] = function()
    open(selected())
  end,
  ["myprs.copy"] = function()
    copy(selected())
  end,
  ["myprs.session"] = function()
    start_session(selected())
  end,
  ["myprs.group"] = function()
    state.group = grouping() == "state" and "repo" or "state"
  end,
  ["myprs.look"] = function()
    state.look = look() == "cards" and "table" or "cards"
  end,
  ["myprs.refresh"] = function()
    state.refresh = true
  end,
}

local function want(key, cmd, opts, stale_ms)
  local now = thurbox.taken_at_ms or 0
  local got = (thurbox.runs or {})[key]
  local seen = got and got.state or "none"
  if seen ~= held.seen[key] then
    held.seen[key] = seen
    if seen ~= "pending" and seen ~= "none" then
      held.fresh_at[key] = now
    end
  end
  if seen == "pending" or (held.asked[key] and now - held.asked[key] < ASK_SETTLE_MS) then
    return got
  end
  local stale = stale_ms and now - (held.fresh_at[key] or 0) >= stale_ms
  if seen == "none" or opts.refresh or stale then
    run(key, cmd, opts)
    held.asked[key], held.fresh_at[key] = now, now
  end
  return got
end

local function ask_runs()
  want(CACHED_KEY, model.quote(helper()) .. " list --cached", { machine = "local", ttl = 86400 })
  local refreshing = state.refresh
  state.refresh = nil
  local cmd = model.list_command(helper(), model.repo_paths(thurbox.repos, thurbox.sessions))
  if cmd ~= held.cmd then
    if held.key then
      run_forget(held.key)
    end
    held.serial = (held.serial or 0) + 1
    held.key, held.cmd = LIST_KEY .. ":" .. held.serial, cmd
  end
  want(held.key, cmd, {
    machine = "local",
    ttl = LIST_TTL,
    timeout = LIST_TIMEOUT,
    refresh = refreshing or nil,
  }, STALE_MS)
  local job = state.copy
  if job then
    local got = want(job.key, job.cmd, { machine = "local", ttl = 86400, timeout = 15 })
    if got and got.state ~= "pending" then
      state.copy = nil
      run_forget(job.key)
      if (got.stdout or ""):match("^ok") then
        say("copied " .. job.url, "success")
      else
        say((got.stdout or ""):match("^error\t([^\n]*)") or "could not copy", "error")
      end
    end
  end
end

local function render(ctx)
  local granted = (thurbox.granted or {}).run
  if granted then
    ask_runs()
    read_runs()
  end
  local live = held.key and (thurbox.runs or {})[held.key]
  local loading = granted and live ~= nil and live.state == "pending"
  local m = view_model()
  local c = ui.cursor(NAME, m and m.flat or {})
  local hovered = (thurbox.hover or {}).id
  local now = thurbox.taken_at_ms and math.floor(thurbox.taken_at_ms / 60000) * 60000 or nil
  local spin = (loading or not m) and math.floor((ctx.elapsed or 0) * 8) or 0
  local key = table.concat({
    tostring(m and m.data),
    tostring(m and m.groups),
    tostring(c:id()),
    tostring(hovered),
    tostring(ctx.width),
    tostring(ctx.height),
    tostring(ctx.focused),
    tostring(now),
    tostring(loading),
    tostring(spin),
    tostring(thurbox.theme),
    look(),
    tostring(granted),
  }, "|")
  if memo.key == key and memo.tree then
    return memo.tree
  end
  local data = m and m.data
  local view = {
    no_run = not granted,
    prs = data and data.prs,
    forges = data and data.forges,
    fetched_ms = data and data.fetched_ms,
    groups = m and m.groups,
    flat = m and m.flat,
    group = grouping(),
    style = look(),
    selected_id = c:id(),
    now = now,
    loading = loading and m ~= nil,
    elapsed = ctx.elapsed,
    error = held.error,
  }
  memo.key, memo.tree = key, render_look.pane(view, ctx)
  return memo.tree
end

local KEYS = {
  j = "myprs.next",
  down = "myprs.next",
  k = "myprs.previous",
  up = "myprs.previous",
  enter = "myprs.open",
  o = "myprs.open",
  y = "myprs.copy",
  s = "myprs.session",
  g = "myprs.group",
  v = "myprs.look",
  r = "myprs.refresh",
}

return {
  name = NAME,
  slot = SLOT,
  order = 60,
  focusable = true,
  pure = false,
  requires_api = 6,
  capabilities = { "run", "sessions" },
  pills = { { action = OPEN, label = "PRs", priority = 15 } },
  ui_state = function()
    local m = view_model()
    return {
      group = grouping(),
      look = look(),
      count = m and #m.flat or 0,
      selected = (cursor():item() or {}).url,
      run = (held.key and ((thurbox.runs or {})[held.key] or {}).state) or "none",
    }
  end,
  keys = {
    {
      key = "f3",
      action = OPEN,
      desc = "show or hide my open PRs and MRs",
      scope = "global",
      group = "Panels",
    },
    { key = "down", action = "myprs.next", desc = "next" },
    { key = "up", action = "myprs.previous", desc = "previous" },
    { key = "enter", action = "myprs.open", desc = "open in the browser" },
    { key = "y", action = "myprs.copy", desc = "copy the URL" },
    { key = "s", action = "myprs.session", desc = "session on the branch" },
    { key = "g", action = "myprs.group", desc = "group by state or repository" },
    { key = "v", action = "myprs.look", desc = "list or cards" },
    { key = "r", action = "myprs.refresh", desc = "refresh" },
  },
  commands = {
    { action = OPEN, desc = "My PRs: show or hide" },
    { action = "myprs.open", desc = "My PRs: open the selected one in the browser" },
    { action = "myprs.copy", desc = "My PRs: copy the selected one's URL" },
    { action = "myprs.session", desc = "My PRs: start a session on the selected one's branch" },
    { action = "myprs.refresh", desc = "My PRs: refresh" },
  },
  render = render,
  on_action = function(action)
    if action == OPEN then
      if panels.toggle(SLOT) then
        command("focus", { text = NAME })
      end
      return true
    end
    local fn = ACTIONS[action]
    if fn then
      fn()
      return true
    end
    return false
  end,
  on_key = function(key)
    if key.ctrl or key.alt or key.cmd then
      return false
    end
    local action = KEYS[key.char or key.key] or KEYS[key.key]
    if action then
      ACTIONS[action]()
      return true
    end
    return false
  end,
  on_click = function(hit)
    if not hit.id or not hit.id:match("^pr:") then
      return false
    end
    if cursor():select_by_id(hit.id) == nil then
      return false
    end
    if hit.clicks == 2 then
      open(selected())
    end
    return true
  end,
}
