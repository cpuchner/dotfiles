local Job = require("plenary.job")
local pickers = require("telescope.pickers")
local finders = require("telescope.finders")
local conf = require("telescope.config").values
local actions = require("telescope.actions")
local action_state = require("telescope.actions.state")

local M = {}

local function wt_bin()
  local local_bin = vim.fn.expand("~/dev/dotfiles/bin/wt")
  if vim.fn.executable(local_bin) == 1 then
    return local_bin
  end
  return "wt"
end

local function pr_text(entry)
  if entry.pr and entry.pr.number then
    return string.format("#%s %s", entry.pr.number, entry.pr.state or "")
  end
  return "-"
end

local function make_display(entry)
  local dirty = entry.dirty and "*" or " "
  local status = entry.status or "open"
  local repo = entry.repo or entry.name or "?"
  local branch = entry.branch or "?"
  local label = entry.label or ""
  local title = label
  if entry.pr and entry.pr.title then
    title = entry.pr.title
  end
  return string.format(
    "%s %-8s %-22s %-30s %-12s %s",
    dirty,
    status,
    repo,
    branch,
    pr_text(entry),
    title
  )
end

local function rows_from_json(json)
  local ok, rows = pcall(vim.json.decode, json)
  if not ok or type(rows) ~= "table" then
    vim.notify("Could not parse wt output", vim.log.levels.ERROR)
    return {}
  end
  return rows
end

local function run_wt(args, on_exit)
  Job:new({
    command = wt_bin(),
    args = args,
    on_exit = function(job, code)
      vim.schedule(function()
        on_exit(code, table.concat(job:result(), "\n"), table.concat(job:stderr_result(), "\n"))
      end)
    end,
  }):start()
end

function M.worktrees(opts)
  opts = opts or {}
  run_wt({ "list", "--json" }, function(code, out, err)
    if code ~= 0 then
      vim.notify(err ~= "" and err or "wt list failed", vim.log.levels.ERROR)
      return
    end

    local rows = rows_from_json(out)
    pickers.new(opts, {
      prompt_title = "Worktrees / PRs / Agents",
      finder = finders.new_table({
        results = rows,
        entry_maker = function(entry)
          return {
            value = entry,
            display = make_display(entry),
            ordinal = table.concat({
              entry.repo or "",
              entry.name or "",
              entry.branch or "",
              entry.path or "",
              entry.label or "",
              entry.pr and entry.pr.title or "",
              entry.pr and tostring(entry.pr.number) or "",
            }, " "),
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      previewer = false,
      attach_mappings = function(bufnr, map)
        local function selected()
          return action_state.get_selected_entry()
        end

        actions.select_default:replace(function()
          local item = selected()
          actions.close(bufnr)
          if not item or not item.value or not item.value.path then
            return
          end
          vim.cmd("cd " .. vim.fn.fnameescape(item.value.path))
          vim.cmd("edit .")
        end)

        local function open_pr()
          local item = selected()
          if item and item.value and item.value.pr and item.value.pr.url then
            vim.ui.open(item.value.pr.url)
          end
        end

        local function mark_done()
          local item = selected()
          if not item or not item.value or not item.value.path then
            return
          end
          run_wt({ "done", "--path", item.value.path }, function(mark_code, _out, mark_err)
            if mark_code ~= 0 then
              vim.notify(mark_err ~= "" and mark_err or "wt done failed", vim.log.levels.ERROR)
              return
            end
            actions.close(bufnr)
            M.worktrees(opts)
          end)
        end

        local function mark_active()
          local item = selected()
          if not item or not item.value or not item.value.path then
            return
          end
          vim.ui.input({ prompt = "Agent label: ", default = item.value.label or "" }, function(label)
            if not label or label == "" then
              return
            end
            run_wt({ "agent", "--path", item.value.path, label }, function(mark_code, _out, mark_err)
              if mark_code ~= 0 then
                vim.notify(mark_err ~= "" and mark_err or "wt agent failed", vim.log.levels.ERROR)
                return
              end
              actions.close(bufnr)
              M.worktrees(opts)
            end)
          end)
        end

        local function clear_state()
          local item = selected()
          if not item or not item.value or not item.value.path then
            return
          end
          run_wt({ "clear", "--path", item.value.path }, function(mark_code, _out, mark_err)
            if mark_code ~= 0 then
              vim.notify(mark_err ~= "" and mark_err or "wt clear failed", vim.log.levels.ERROR)
              return
            end
            actions.close(bufnr)
            M.worktrees(opts)
          end)
        end

        local function focus_kitty()
          local item = selected()
          if not item or not item.value or not item.value.path then
            return
          end
          run_wt({ "focus", item.value.path }, function(mark_code, _out, mark_err)
            if mark_code ~= 0 then
              vim.notify(mark_err ~= "" and mark_err or "No recorded kitty window for this worktree", vim.log.levels.WARN)
            end
          end)
        end

        local function refresh()
          actions.close(bufnr)
          run_wt({ "list", "--refresh" }, function()
            M.worktrees(opts)
          end)
        end

        map("i", "<C-g>", open_pr)
        map("n", "<C-g>", open_pr)
        map("i", "<C-d>", mark_done)
        map("n", "<C-d>", mark_done)
        map("i", "<C-a>", mark_active)
        map("n", "<C-a>", mark_active)
        map("i", "<C-x>", clear_state)
        map("n", "<C-x>", clear_state)
        map("i", "<C-k>", focus_kitty)
        map("n", "<C-k>", focus_kitty)
        map("i", "<C-r>", refresh)
        map("n", "<C-r>", refresh)
        return true
      end,
    }):find()
  end)
end

return M
