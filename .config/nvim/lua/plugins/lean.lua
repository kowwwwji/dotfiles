-- Lean 4。LazyVim の extras（lang.lean）は lean.nvim の古い設定方法（setup）のままで動かないので、自前で書く
return {
  {
    "Julian/lean.nvim",
    event = { "BufReadPre *.lean", "BufNewFile *.lean" },
    init = function()
      ---@type lean.Config
      vim.g.lean_config = {
        mappings = true,
      }
    end,
  },
}
