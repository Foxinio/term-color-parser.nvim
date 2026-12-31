return {
  desc = "Colorize ANSI SGR escape sequences in Overseer output",
  params = {
    mode = {
      type = "enum",
      choices = { "conceal", "strip" },
      default = "conceal",
      desc = "Whether to hide or remove ANSI escape sequences",
    },
    on = {
      type = "enum",
      choices = { "output", "complete" },
      default = "output",
      desc = "When to colorize the output buffer",
    },
    preserve_ansi = {
      type = "boolean",
      default = true,
      desc = "Preserve ANSI in non-terminal Overseer output",
    },
  },
  constructor = function(params)
    params = vim.tbl_extend("force", { mode = "conceal", on = "output", preserve_ansi = true }, params or {})
    if params.preserve_ansi then
      require("ansi-colorize.overseer").preserve_overseer_ansi()
    end

    local progress = {}
    local pending, final = false, false

    local function run(task)
      local opts = { strip = params.mode == "strip", final = final }
      pending, final = false, false
      local bufnr = task:get_bufnr()
      if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
        require("ansi-colorize").follow(bufnr, progress, opts)
      end
    end

    -- At most one pass is pending; it handles all output that arrives before it runs.
    local function schedule(task)
      if not pending then
        pending = true
        vim.schedule(function()
          run(task)
        end)
      end
    end

    return {
      on_start = function(_, task)
        final = false -- a pass left over from the previous run is not final for this one
        if params.on == "output" then
          schedule(task)
        end
      end,
      on_output = function(_, task)
        if params.on == "output" then
          schedule(task)
        end
      end,
      on_complete = function(_, task)
        final = true
        schedule(task)
      end,
    }
  end,
}
