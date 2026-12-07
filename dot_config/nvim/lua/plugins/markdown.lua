return {
  -- Binds many plain keys (<CR>, <Tab>, +/-, o/O) in markdown buffers only.
  -- See `:help mkdnflow-mappings` for the full list.
  {
    'jakewvincent/mkdnflow.nvim',
    -- Loaded at startup, its setup sets the filetype of the startup buffer before Neovim
    -- reads the file, so the file loads with no BufReadPre and BufReadPost events.
    ft = 'markdown',
    opts = {
      modules = {
        bib = false,
      },
      links = { style = 'markdown' },
      tables = { type = 'pipe' },
      mappings = {
        -- The default <leader>f shadows the [F]ormat which-key prefix.
        -- <leader>z* also matches the ideavim fold keys.
        MkdnFoldSection = { 'n', '<leader>zc' },
        MkdnUnfoldSection = { 'n', '<leader>zo' },
        -- The default <leader>p collides with the vimrc paste mappings.
        MkdnCreateLinkFromClipboard = { { 'n', 'v' }, '<leader>pp' },
        -- <leader>m holds the markdown keys.
        MkdnTableAlignLeft = { 'n', '<leader>mal' },
        MkdnTableAlignRight = { 'n', '<leader>mar' },
        MkdnTableAlignCenter = { 'n', '<leader>mac' },
        MkdnTableAlignDefault = { 'n', '<leader>max' },
      },
    },
  },

  {
    'iamcco/markdown-preview.nvim',
    cmd = { 'MarkdownPreviewToggle', 'MarkdownPreview', 'MarkdownPreviewStop' },
    ft = { 'markdown' },
    build = function()
      require('lazy').load { plugins = { 'markdown-preview.nvim' } }
      vim.fn['mkdp#util#install']()
    end,
    keys = {
      { '<leader>mp', '<cmd>MarkdownPreviewToggle<cr>', desc = 'Markdown preview (browser)' },
    },
  },

  {
    'MeanderingProgrammer/render-markdown.nvim',
    -- neo-tree already supplies nvim-web-devicons.
    dependencies = { 'nvim-treesitter/nvim-treesitter' },
    ft = { 'markdown' },
    keys = {
      { '<leader>mr', '<cmd>RenderMarkdown toggle<cr>', desc = 'Toggle [m]arkdown [r]endering' },
    },
    ---@module 'render-markdown'
    ---@type render.md.UserConfig
    opts = {
      enabled = true,
      preset = 'none', -- or 'obsidian', 'lazy'
      render_modes = true, -- all modes, or a list like { 'n', 'c', 't' }
      -- 'hide' conceals the closing fence line, and snacks.image anchors the image to it.
      code = { border = 'thin' },
    },
  },

  {
    -- Draws mermaid fences as inline images with mmdc.
    'folke/snacks.nvim',
    lazy = false,
    priority = 1000,
    init = function()
      -- bin/mmdc wraps mmdc and sets the PNG density that snacks sizes images by.
      vim.env.PATH = vim.fn.stdpath 'config' .. '/bin:' .. vim.env.PATH
    end,
    config = function(_, opts)
      require('snacks').setup(opts)

      -- snacks fits images to the window width, which includes the number and sign columns,
      -- so a shrunk image runs past the right edge. Limit it to the text width instead.
      local Placement = require 'snacks.image.placement'
      local state = Placement.state
      function Placement:state()
        self.configured_max_width = self.configured_max_width or self.opts.max_width or math.huge
        local text_width = math.huge
        for _, win in ipairs(self:wins()) do
          local info = vim.fn.getwininfo(win)[1]
          text_width = math.min(text_width, info.width - info.textoff)
        end
        self.opts.max_width = math.min(self.configured_max_width, text_width)
        return state(self)
      end
    end,
    ---@type snacks.Config
    opts = {
      image = {
        enabled = true,
        -- Images only shrink to fit, and a shrunk diagram gets smaller text than the others. No
        -- limits, so only diagrams larger than the window shrink.
        doc = { max_width = 1000, max_height = 1000 },
        convert = {
          -- Cached images are keyed by the diagram text only: after a theme change,
          -- delete stdpath('cache')/snacks/image.
          mermaid = function()
            local theme = vim.fn.stdpath 'config' .. '/mermaid-dracula.json'
            return { '-i', '{src}', '-o', '{file}', '-b', 'transparent', '-c', theme, '-s', '{scale}' }
          end,
        },
      },
    },
  },
}
