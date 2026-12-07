local theme = require("lib.theme")
local widgets = require("lib.widgets")
local hover = require("lib.hover")
local ui = require("lib.ui")
local model = require("thurbox-my-prs.lib.model")

local M = {}

local RULE_TINT = 0.45
local CHIP_TINT = 0.22
local HOVER_TINT = 0.5
local WIDE = 100
local LONG_SUMMARY = 76

local function tint(colour, amount, fallback)
  return theme.tint and theme.tint(colour, amount) or fallback
end

local function tones()
  return {
    needs = theme.bad,
    ready = theme.ok,
    waiting = theme.info or theme.accent,
    draft = theme.muted,
  }
end

local CI = {
  pass = { "✓", "ok", "CI passing" },
  fail = { "✗", "bad", "CI failing" },
  pending = { "◐", "warn", "CI running" },
  none = { "·", "muted", "no CI" },
}

local REVIEW = {
  approved = { "✓", "approved", "ok", "approved" },
  changes = { "±", "changes", "bad", "changes requested" },
  required = { "◌", "review", "info", "review required" },
  none = { "–", "no review", "muted", "no review" },
}

local function colour(name)
  if name == "info" then
    return theme.info or theme.accent
  end
  return theme[name]
end

local function line(spans, opts)
  local node = { type = "text", len = 1, text = { spans } }
  for k, v in pairs(opts or {}) do
    node[k] = v
  end
  return node
end

local function width_of(spans)
  local n = 0
  for _, s in ipairs(spans) do
    n = n + widgets.len(s.text)
  end
  return n
end

local function chip(text, colour_value)
  return {
    text = " " .. text .. " ",
    style = { fg = colour_value, bg = tint(colour_value, CHIP_TINT, nil), bold = true },
  }
end

local function review_chip(pr, compact)
  local r = REVIEW[pr.review] or REVIEW.none
  local c = colour(r[3])
  if compact then
    return { text = r[1] .. " ", style = { fg = c, bold = true } }
  end
  if pr.review == "none" then
    return { text = widgets.pad("  " .. r[1], 12), style = { fg = c } }
  end
  local label = widgets.pad(r[1] .. " " .. r[2], 10)
  return chip(label, c)
end

local function ci_glyph(pr, hovered)
  local c = CI[pr.ci] or CI.none
  return {
    { text = hovered and "▎" or " ", style = { fg = theme.accent_bright or theme.accent } },
    { text = c[1] .. " ", style = { fg = colour(c[2]), bold = true } },
  }
end

local function fit(text, cols)
  return widgets.pad(widgets.truncate(text or "", cols), cols)
end

local TIERS = {
  { min = WIDE, name = "wide", chip = true, repo = 22, owner = true, number = true, reason = true },
  { min = 72, name = "medium", chip = true, repo = 14, number = true },
  { min = 46, name = "narrow", repo = 12, number = true },
  { min = 36, name = "compact", repo = 9 },
  { min = 0, name = "tiny" },
}

function M.tier(width)
  for _, tier in ipairs(TIERS) do
    if width >= tier.min then
      return tier
    end
  end
  return TIERS[#TIERS]
end

function M.columns(width)
  return M.tier(width).name
end

function M.row(pr, width, opts)
  opts = opts or {}
  local tier = M.tier(width)
  local spans = {}
  if opts.bar then
    spans[#spans + 1] = { text = "▍", style = { fg = tones()[model.state(pr)] } }
  end
  for _, span in ipairs(ci_glyph(pr, opts.hovered and not opts.selected)) do
    spans[#spans + 1] = span
  end
  spans[#spans + 1] = review_chip(pr, not tier.chip)
  spans[#spans + 1] = { text = " " }
  local age = model.age(pr.created, opts.now)
  local right = {}
  local reason = model.reason(pr)
  if tier.reason and reason and model.state(pr) ~= "draft" then
    right[#right + 1] = { text = "  " .. reason .. "  ", style = { fg = theme.bad } }
  elseif tier.reason and pr.draft then
    right[#right + 1] = { text = "  draft  ", style = { fg = theme.muted, italic = true } }
  end
  if
    pr.conflict
    and (tier.number or tier.repo)
    and not (tier.reason and reason == "merge conflict")
  then
    right[#right + 1] = { text = " ⚠ ", style = { fg = theme.bad, bold = true } }
  end
  right[#right + 1] =
    { text = " " .. widgets.pad(age, 3, "right") .. " ", style = { fg = theme.muted } }
  if not opts.no_repo and tier.repo then
    local repo = tier.owner and pr.repo or model.short_repo(pr.repo)
    spans[#spans + 1] = {
      text = widgets.pad(widgets.middle_truncate(repo, tier.repo), tier.repo) .. " ",
      style = { fg = theme.secondary },
    }
  end
  if tier.number then
    spans[#spans + 1] = { text = widgets.pad("#" .. pr.number, 6), style = { fg = theme.muted } }
  end
  local room = math.max(4, width - width_of(spans) - width_of(right))
  spans[#spans + 1] = {
    text = fit(pr.title, room),
    style = {
      fg = pr.draft and theme.muted or theme.text,
      italic = pr.draft or nil,
      bold = opts.selected or nil,
    },
  }
  for _, s in ipairs(right) do
    spans[#spans + 1] = s
  end
  return spans
end

local function row_style(pr, selected)
  if selected then
    return { bg = theme.role("selection_bg"), bold = true }
  end
  local bg = hover.id(pr.id) and tint(theme.role("selection_bg"), HOVER_TINT, nil)
  return bg and { bg = bg } or nil
end

local function row_node(pr, width, view, opts)
  local selected = pr.id == view.selected_id
  local o = {
    now = view.now,
    selected = selected,
    hovered = hover.id(pr.id),
    no_repo = opts.no_repo,
    bar = opts.bar,
  }
  return line(M.row(pr, width, o), {
    id = pr.id,
    role = "row",
    class = selected and "row selected" or "row",
    style = row_style(pr, selected),
  })
end

local function summary(view, width)
  local c = model.counts(view.prs)
  local t = tones()
  local spans = { { text = " " } }
  local parts = {
    { "needs", c.needs, "needs you", "✗" },
    { "ready", c.ready, "ready", "✓" },
    { "waiting", c.waiting, "waiting", "◌" },
    { "draft", c.draft, "drafts", "✎" },
  }
  local long = width >= LONG_SUMMARY
  for _, p in ipairs(parts) do
    if long then
      spans[#spans + 1] = { text = "● ", style = { fg = t[p[1]] } }
      spans[#spans + 1] = { text = tostring(p[2]), style = { fg = theme.text, bold = true } }
      spans[#spans + 1] = { text = " " .. p[3] .. "   ", style = { fg = theme.muted } }
    else
      spans[#spans + 1] = { text = p[4] .. p[2] .. " ", style = { fg = t[p[1]], bold = true } }
    end
  end
  if long and c.total > 0 then
    local cells = math.min(20, math.max(6, width - width_of(spans) - 18))
    if cells >= 6 then
      local passing = 0
      for _, pr in ipairs(view.prs) do
        if pr.ci == "pass" then
          passing = passing + 1
        end
      end
      local filled = math.floor(passing * cells / c.total + 0.5)
      spans[#spans + 1] = { text = "CI ", style = { fg = theme.muted } }
      spans[#spans + 1] = { text = ("▰"):rep(filled), style = { fg = theme.ok } }
      spans[#spans + 1] = {
        text = ("▱"):rep(cells - filled),
        style = { fg = tint(theme.muted, RULE_TINT, theme.muted) },
      }
      spans[#spans + 1] = {
        text = (" %d/%d green"):format(passing, c.total),
        style = { fg = theme.muted },
      }
    end
  end
  return spans
end

local FORGE_NAME = { github = "GitHub", gitlab = "GitLab", azure = "Azure DevOps" }
local FORGE_CLI = { github = "gh", gitlab = "glab", azure = "az" }
local FORGE_LOGIN = { github = "gh auth login", gitlab = "glab auth login", azure = "az login" }

function M.forge_spans(forge)
  local name = forge.host or FORGE_NAME[forge.kind] or forge.kind
  if forge.state == "ok" then
    return {
      { text = "● ", style = { fg = theme.ok } },
      { text = name, style = { fg = theme.secondary } },
      { text = forge.login and (" " .. forge.login) or "", style = { fg = theme.muted } },
    }
  elseif forge.state == "missing" then
    return {
      { text = "○ ", style = { fg = theme.muted } },
      { text = FORGE_NAME[forge.kind] or forge.kind, style = { fg = theme.muted } },
      {
        text = " · " .. (FORGE_CLI[forge.kind] or forge.kind) .. " not installed",
        style = { fg = theme.muted },
      },
    }
  elseif forge.state == "logged-out" then
    return {
      { text = "○ ", style = { fg = theme.warn } },
      { text = name, style = { fg = theme.secondary } },
      {
        text = " · logged out: " .. (FORGE_LOGIN[forge.kind] or "log in"),
        style = { fg = theme.warn },
      },
    }
  end
  return {
    { text = "✗ ", style = { fg = theme.bad } },
    { text = name, style = { fg = theme.secondary } },
    { text = " · " .. (forge.message or "failed"), style = { fg = theme.bad } },
  }
end

local function forge_lines(view, width)
  local lines = { { { text = " " } } }
  for _, forge in ipairs(view.forges or {}) do
    local piece = M.forge_spans(forge)
    local current = lines[#lines]
    if #current > 1 and width_of(current) + 3 + width_of(piece) > width then
      current = { { text = " " } }
      lines[#lines + 1] = current
    elseif #current > 1 then
      current[#current + 1] = { text = "   " }
    end
    if width_of(piece) + 1 > width and #piece > 2 then
      current[#current + 1] = piece[1]
      current[#current + 1] = piece[2]
      for i = 3, #piece do
        local text = piece[i].text:gsub("^ · ", "")
        lines[#lines + 1] = {
          { text = "   " },
          { text = widgets.truncate(text, math.max(4, width - 3)), style = piece[i].style },
        }
      end
      lines[#lines + 1] = { { text = " " } }
    else
      for _, span in ipairs(piece) do
        current[#current + 1] = span
      end
    end
  end
  if #lines > 1 and #lines[#lines] == 1 then
    lines[#lines] = nil
  end
  return lines
end

local function detail(view, width)
  local pr
  for _, each in ipairs(view.flat or {}) do
    if each.id == view.selected_id then
      pr = each
    end
  end
  if not pr then
    return { {} }
  end
  local ci = CI[pr.ci] or CI.none
  local r = REVIEW[pr.review] or REVIEW.none
  local facts = {
    { ci[3], colour(ci[2]) },
    { r[4], colour(r[3]) },
  }
  if pr.conflict then
    facts[#facts + 1] = { "merge conflict", theme.bad }
  end
  if pr.draft then
    facts[#facts + 1] = { "draft", theme.muted }
  end
  facts[#facts + 1] = { "opened " .. model.age(pr.created, view.now) .. " ago", theme.muted }
  local lines = {}
  local spans, used = { { text = " " } }, 1
  for _, f in ipairs(facts) do
    local cols = widgets.len(f[1])
    if used > 1 and used + 3 + cols > width then
      lines[#lines + 1] = spans
      spans, used = { { text = " " } }, 1
    elseif used > 1 then
      spans[#spans + 1] = { text = " · ", style = { fg = theme.muted } }
      used = used + 3
    end
    spans[#spans + 1] = { text = f[1], style = { fg = f[2] } }
    used = used + cols
  end
  lines[#lines + 1] = spans
  local url = widgets.truncate(pr.url, math.max(10, width - 2))
  local branch_text = widgets.truncate(pr.branch or "?", math.max(4, width - 4))
  local branch = {
    { text = " ⎇ ", style = { fg = theme.muted } },
    { text = branch_text, style = { fg = theme.branch or theme.accent } },
  }
  if 3 + widgets.len(branch_text) + 2 + widgets.len(pr.repo) <= width then
    branch[#branch + 1] = { text = "  " .. pr.repo, style = { fg = theme.muted } }
  end
  lines[#lines + 1] = branch
  lines[#lines + 1] = {
    {
      text = " " .. url,
      style = { fg = theme.accent, underline = true },
      role = "url:" .. pr.url,
    },
  }
  return lines
end

local function wrap(text, width)
  local lines, current = {}, nil
  for word in text:gmatch("%S+") do
    if current and widgets.len(current) + 1 + widgets.len(word) <= width then
      current = current .. " " .. word
    else
      lines[#lines + 1] = current
      current = word
    end
  end
  lines[#lines + 1] = current
  return lines
end

local function centred(text, width, fg)
  local out = {}
  for _, part in ipairs(wrap(text, math.max(1, width - 2))) do
    local pad = math.max(0, math.floor((width - widgets.len(part)) / 2))
    out[#out + 1] = { { text = (" "):rep(pad) .. part, style = { fg = fg or theme.muted } } }
  end
  return out
end

local function card(group, rows, title_colour, more_above, more_below)
  local right
  if more_above > 0 or more_below > 0 then
    local bits = {}
    if more_above > 0 then
      bits[#bits + 1] = "↑" .. more_above
    end
    if more_below > 0 then
      bits[#bits + 1] = "↓" .. more_below
    end
    right = { { text = " " .. table.concat(bits, " ") .. " ", style = { fg = theme.muted } } }
  end
  return {
    type = "box",
    len = #rows + 2,
    frame = {
      title = {
        {
          text = (" %s · %d "):format(group.title, #group.items),
          style = { fg = title_colour, bold = true },
        },
      },
      border_type = "rounded",
      border_style = { fg = tint(title_colour, RULE_TINT, theme.border) },
      overlay = right and { top_right = right } or nil,
    },
    children = rows,
    id = "group:" .. group.key,
  }
end

local function cards(view, width, height)
  local groups = view.groups
  local t = tones()
  local sel_group, sel_index = 1, 1
  for gi, g in ipairs(groups) do
    for ii, item in ipairs(g.items) do
      if item.id == view.selected_id then
        sel_group, sel_index = gi, ii
      end
    end
  end
  local start = sel_group
  local used = math.min(#groups[sel_group].items, sel_index) + 2
  while start > 1 and used + #groups[start - 1].items + 2 <= height do
    start = start - 1
    used = used + #groups[start].items + 2
  end
  local children, left = {}, height
  local above, below = 0, 0
  for gi = 1, start - 1 do
    above = above + #groups[gi].items
  end
  for gi = start, #groups do
    local g = groups[gi]
    local room = left - 2
    if room < 1 then
      below = below + #g.items
    else
      local first = 1
      if gi == sel_group and sel_index > room then
        first = sel_index - room + 1
      end
      local last = math.min(#g.items, first + room - 1)
      local rows = {}
      for ii = first, last do
        rows[#rows + 1] = row_node(g.items[ii], width - 2, view, {
          no_repo = view.group == "repo",
          bar = false,
        })
      end
      local colour_value = view.group == "repo" and theme.accent or t[g.key]
      children[#children + 1] = card(g, rows, colour_value, first - 1, #g.items - last)
      above = above + first - 1
      below = below + #g.items - last
      left = left - #rows - 2
    end
  end
  return children, above, below
end

local function table_view(view, width, height)
  local t = tones()
  local tier = M.tier(width)
  local label = { fg = theme.muted, bold = true }
  local head = { { text = " CI ", style = label } }
  head[#head + 1] =
    { text = widgets.pad(tier.chip and "REVIEW" or "", tier.chip and 13 or 3), style = label }
  if tier.repo then
    head[#head + 1] = { text = widgets.pad("REPO", tier.repo + 1), style = label }
  end
  if tier.number then
    head[#head + 1] = { text = widgets.pad("#", 6), style = label }
  end
  head[#head + 1] = { text = "TITLE", style = { fg = theme.muted, bold = true } }
  local children = { line(head) }
  local items, index = view.flat, 1
  for i, item in ipairs(items) do
    if item.id == view.selected_id then
      index = i
    end
  end
  local list = ui.list({
    items = items,
    cursor = index,
    width = width,
    height = height - 1,
    on_overflow = "rows",
    id_of = function(item)
      return item.id
    end,
    header = function(item)
      for _, g in ipairs(view.groups) do
        if g.items[1] == item then
          local label = (" %s · %d "):format(g.title, #g.items)
          local fg = view.group == "repo" and theme.accent or t[g.key]
          local rest = math.max(0, width - widgets.len(label) - 1)
          return {
            { text = "─", style = { fg = tint(fg, RULE_TINT, theme.muted) } },
            { text = label, style = { fg = fg, bold = true } },
            { text = ("─"):rep(rest), style = { fg = tint(fg, RULE_TINT, theme.muted) } },
          }
        end
      end
      return nil
    end,
    row = function(item, selected)
      return M.row(
        item,
        width,
        { now = view.now, selected = selected, hovered = hover.id(item.id), bar = true }
      )
    end,
  })
  for _, child in ipairs(list.children) do
    if child.id and child.id ~= view.selected_id and hover.id(child.id) then
      child.style = row_style({ id = child.id }, false)
    end
  end
  children[#children + 1] = list
  return children, list.above or 0, list.below or 0
end

local function hints(view, width)
  local keys = {
    { "enter", "open" },
    { "y", "copy url" },
    { "s", "session" },
    { "g", view.group == "repo" and "by state" or "by repo" },
    { "v", view.style == "table" and "cards" or "list" },
    { "r", "refresh" },
  }
  local spans = {}
  for _, k in ipairs(keys) do
    local piece = {
      { text = " " .. k[1], style = { fg = theme.hint } },
      { text = " " .. k[2] .. " ", style = { fg = theme.muted } },
    }
    if width_of(spans) + width_of(piece) > width - 4 then
      break
    end
    spans[#spans + 1] = piece[1]
    spans[#spans + 1] = piece[2]
  end
  return spans
end

local function status_right(view)
  if view.loading then
    return {
      {
        text = " " .. theme.spinner_frame(view.elapsed) .. " refreshing ",
        style = { fg = theme.warn },
      },
    }
  end
  if view.fetched_ms and view.now then
    local age = model.age_ms(view.fetched_ms, view.now)
    return { { text = " updated " .. age .. " ", style = { fg = theme.muted } } }
  end
  return nil
end

function M.pane(view, ctx)
  local width = math.max(10, (ctx.width or 80) - 2)
  local height = math.max(3, (ctx.height or 24) - 2)
  local children = {}
  local function add(spans)
    children[#children + 1] = line(spans)
  end
  local function add_all(lines)
    for _, spans in ipairs(lines) do
      add(spans)
    end
  end
  if view.no_run then
    add({})
    add_all(centred("This pane needs the run capability.", width, theme.warn))
    add_all(centred("Turn it on in Settings (Ctrl+,) → Interface.", width))
  elseif not view.prs then
    add({})
    add_all(
      centred(
        theme.spinner_frame(view.elapsed) .. " Asking your forges for your open PRs…",
        width
      )
    )
    add({})
    add_all(centred("GitHub through gh · GitLab through glab · Azure DevOps through az", width))
  else
    add(summary(view, width))
    local forges = forge_lines(view, width)
    for _, spans in ipairs(forges) do
      add(spans)
    end
    add({})
    local details = (height >= 14 and #view.prs > 0) and detail(view, width) or {}
    local detail_lines = #details > 0 and #details + 1 or 0
    local room = height - 2 - #forges - detail_lines
    if #view.prs == 0 then
      add({})
      add_all(centred("✓ No open pull requests or merge requests", width, theme.ok))
      add_all(centred("Anything you open on a logged-in host shows here.", width))
    else
      local body, above, below
      if view.style == "table" then
        body, above, below = table_view(view, width, room)
      else
        body, above, below = cards(view, width, room)
      end
      children[#children + 1] = {
        type = "box",
        len = room,
        children = body,
        above = above,
        below = below,
      }
      if detail_lines > 0 then
        add({ { text = ("─"):rep(width), style = { fg = tint(theme.muted, 0.3, theme.muted) } } })
        for _, spans in ipairs(details) do
          add(spans)
        end
      end
    end
  end
  local frame = ui.panel({
    title = "My PRs",
    focused = ctx.focused,
    body = { type = "box", children = children },
    overlay_right = status_right(view),
  })
  frame.frame.overlay.bottom_left = hints(view, width)
  return frame
end

return M
