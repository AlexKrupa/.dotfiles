return {

  {
    'nvim-telescope/telescope.nvim',
    branch = 'master',
    -- VeryLazy fires after the first paint, unlike VimEnter.
    event = 'VeryLazy',
    dependencies = {
      'nvim-lua/plenary.nvim',
      {
        'nvim-telescope/telescope-fzf-native.nvim',

        build = 'make',

        cond = function()
          return vim.fn.executable 'make' == 1
        end,
      },
      { 'nvim-telescope/telescope-ui-select.nvim' },
      { 'nvim-telescope/telescope-frecency.nvim', version = '*' },
    },
    config = function()
      local build_output_patterns = {
        '^%.git/',
        '^%.gradle/',
        '/%.gradle/',
        '/build/',
        '^build/',
        '%.class$',
        '%.jar$',
      }

      require('telescope').setup {
        defaults = {
          path_display = { filename_first = { reverse_directories = true } },
          file_ignore_patterns = build_output_patterns,
          dynamic_preview_title = true,
          layout_strategy = 'flex',
          layout_config = {
            width = 0.95,
            height = 0.9,
            flex = { flip_columns = 160 },
            horizontal = { preview_width = 0.5 },
            vertical = { preview_height = 0.5 },
          },
          mappings = {
            i = {
              ['<C-Down>'] = 'cycle_history_next',
              ['<C-Up>'] = 'cycle_history_prev',
            },
          },
        },
        pickers = {
          find_files = { hidden = true },
          -- Library locations are in `~/.gradle/` jars, which the build output patterns remove.
          lsp_definitions = { file_ignore_patterns = {} },
          lsp_type_definitions = { file_ignore_patterns = {} },
          lsp_implementations = { file_ignore_patterns = {} },
          lsp_references = { file_ignore_patterns = {} },
        },
        extensions = {
          ['ui-select'] = {
            require('telescope.themes').get_dropdown(),
          },
          frecency = {
            show_filter_column = false,
            -- Its confirmation dialog types an `A` into the prompt.
            -- https://github.com/nvim-telescope/telescope-frecency.nvim/issues/270
            db_safe_mode = false,
          },
        },
      }

      -- 0: name equals the query, with or without extension. 1: name starts with it.
      -- 2: name contains it. 3: other matches. The name is the text after the last `/`.
      local function name_tier(query, ordinal)
        local name = ordinal:match '[^/]*$'
        if not query:match '%u' then
          name = name:lower()
        end
        if name == query or name:match '^(.+)%.[^.]*$' == query then
          return 0
        end
        local start = name:find(query, 1, true)
        if start == 1 then
          return 1
        elseif start then
          return 2
        else
          return 3
        end
      end

      -- Telescope ranks lower scores first and filters negative ones. The original score
      -- maps into [0, 1), so it orders matches only inside a tier.
      local function with_name_tiers(sorter)
        local score_match = sorter.scoring_function
        sorter.scoring_function = function(self, prompt, ordinal, ...)
          local score = score_match(self, prompt, ordinal, ...)
          local query = vim.trim(prompt)
          if score < 0 or query == '' then
            return score
          end
          return name_tier(query, ordinal) + score / (score + 1)
        end
        return sorter
      end

      pcall(require('telescope').load_extension, 'fzf')
      pcall(require('telescope').load_extension, 'ui-select')

      local values = require('telescope.config').values
      local file_sorter, generic_sorter = values.file_sorter, values.generic_sorter
      values.file_sorter = function(opts)
        return with_name_tiers(file_sorter(opts))
      end
      values.generic_sorter = function(opts)
        return with_name_tiers(generic_sorter(opts))
      end

      -- The frecency picker has no sorter option, so this replaces its internal module
      -- before the extension loads it.
      local substr_matcher = require 'frecency.substr_matcher'
      package.loaded['frecency.substr_matcher'] = function()
        return with_name_tiers(substr_matcher())
      end
      pcall(require('telescope').load_extension, 'frecency')

      local builtin = require 'telescope.builtin'
      vim.keymap.set('n', '<leader>sh', builtin.help_tags, { desc = '[S]earch [H]elp' })
      vim.keymap.set('n', '<leader>sk', builtin.keymaps, { desc = '[S]earch [K]eymaps' })
      vim.keymap.set('n', '<leader>sf', function()
        require('telescope').extensions.frecency.frecency { workspace = 'CWD' }
      end, { desc = '[S]earch [F]iles' })
      vim.keymap.set('n', '<leader>sF', function()
        builtin.find_files { hidden = true, no_ignore = true, file_ignore_patterns = {} }
      end, { desc = '[S]earch [F]iles (build output included)' })
      vim.keymap.set('n', '<leader>ss', builtin.lsp_dynamic_workspace_symbols, { desc = '[S]earch [S]ymbols' })
      vim.keymap.set('n', '<leader>sa', builtin.builtin, { desc = '[S]earch [A]ll Telescope pickers' })
      vim.keymap.set('n', '<leader>sw', builtin.grep_string, { desc = '[S]earch current [W]ord' })
      vim.keymap.set('n', '<leader>sg', builtin.live_grep, { desc = '[S]earch by [G]rep' })
      vim.keymap.set('n', '<leader>sd', builtin.diagnostics, { desc = '[S]earch [D]iagnostics' })
      vim.keymap.set('n', '<leader>sr', builtin.resume, { desc = '[S]earch [R]esume' })
      vim.keymap.set('n', '<leader>s.', builtin.oldfiles, { desc = '[S]earch Recent Files ("." for repeat)' })
      vim.keymap.set('n', '<leader><leader>', builtin.buffers, { desc = '[ ] Find existing buffers' })

      vim.keymap.set('n', '<leader>/', function()
        builtin.current_buffer_fuzzy_find(require('telescope.themes').get_dropdown {
          winblend = 10,
          previewer = false,
        })
      end, { desc = '[/] Fuzzily search in current buffer' })

      vim.keymap.set('n', '<leader>s/', function()
        builtin.live_grep {
          grep_open_files = true,
          prompt_title = 'Live Grep in Open Files',
        }
      end, { desc = '[S]earch [/] in Open Files' })

      vim.keymap.set('n', '<leader>sn', function()
        builtin.find_files { cwd = vim.fn.stdpath 'config' }
      end, { desc = '[S]earch [N]eovim files' })
    end,
  },
}
