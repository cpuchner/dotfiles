local ok, telescope = pcall(require, "telescope")
if not ok then
  error("worktrees extension requires nvim-telescope/telescope.nvim")
end

return telescope.register_extension({
  exports = {
    worktrees = function(opts)
      return require("worktree_agents").worktrees(opts)
    end,
  },
})
