vim.o.tabstop = 2
vim.o.shiftwidth = 2
vim.o.softtabstop = 2
vim.o.expandtab = false
vim.o.colorcolumn = '81'

-- Must happen before plugins are loaded (otherwise wrong leader will be used)
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '
vim.g.have_nerd_font = true
vim.o.number = true
vim.o.relativenumber = true
vim.o.mouse = 'a'

-- Sync with the OS clipboard over OSC 52, which works through SSH. Scheduled
-- because setting it during startup is slow.
vim.schedule(function()
  vim.opt.clipboard:append 'unnamedplus'

  vim.g.clipboard = {
    name = 'OSC 52',
    copy = { ['+'] = require('vim.ui.clipboard.osc52').copy '+', ['*'] = require('vim.ui.clipboard.osc52').copy '*' },
    paste = { ['+'] = require('vim.ui.clipboard.osc52').paste '+', ['*'] = require('vim.ui.clipboard.osc52').paste '*' },
  }
end)

vim.o.breakindent = true
vim.o.wrap = true
vim.o.linebreak = true
vim.o.undofile = true

-- Reload buffers changed outside of Neovim (e.g. by another editor or agent)
vim.o.autoread = true

vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.signcolumn = 'yes'
vim.o.updatetime = 250
vim.o.timeoutlen = 300
vim.o.splitright = true
vim.o.splitbelow = true
vim.o.list = true
vim.opt.listchars = { tab = '» ', trail = '·', nbsp = '␣' }

vim.o.inccommand = 'split'
vim.o.cursorline = true
vim.o.scrolloff = 10
vim.o.confirm = true

vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')

vim.keymap.set('t', '<Esc><Esc>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })

vim.keymap.set('n', '<C-h>', '<C-w><C-h>', { desc = 'Move focus to the left window' })
vim.keymap.set('n', '<C-l>', '<C-w><C-l>', { desc = 'Move focus to the right window' })
vim.keymap.set('n', '<C-j>', '<C-w><C-j>', { desc = 'Move focus to the lower window' })
vim.keymap.set('n', '<C-k>', '<C-w><C-k>', { desc = 'Move focus to the upper window' })

vim.api.nvim_create_autocmd('TextYankPost', {
  desc = 'Highlight when yanking (copying) text',
  group = vim.api.nvim_create_augroup('kickstart-highlight-yank', { clear = true }),
  callback = function() vim.hl.on_yank() end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
  desc = 'Write final cwd for the shell wrapper',
  group = vim.api.nvim_create_augroup('shell-cwd-on-exit', { clear = true }),
  callback = function()
    local new_dir_file = vim.env.NVIM_NEW_DIR_FILE
    if not new_dir_file or new_dir_file == '' then return end

    vim.fn.mkdir(vim.fn.fnamemodify(new_dir_file, ':h'), 'p')
    vim.fn.writefile({ vim.fn.getcwd() }, new_dir_file)
  end,
})

vim.api.nvim_create_autocmd({ 'FocusGained', 'BufEnter' }, {
  desc = 'Reload buffers changed outside of Neovim',
  group = vim.api.nvim_create_augroup('auto-checktime', { clear = true }),
  command = 'checktime',
})

-- Theme, painted on the terminal's own background
vim.api.nvim_create_autocmd('ColorScheme', {
  group = vim.api.nvim_create_augroup('theme-transparent', { clear = true }),
  callback = function()
    vim.api.nvim_set_hl(0, 'Normal', { bg = 'NONE' })
    vim.api.nvim_set_hl(0, 'NormalFloat', { bg = 'NONE' })
  end,
})
vim.o.background = 'dark'
vim.cmd.colorscheme 'catppuccin'

local lazypath = vim.fn.stdpath 'data' .. '/lazy/lazy.nvim'
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = 'https://github.com/folke/lazy.nvim.git'
  local out = vim.fn.system { 'git', 'clone', '--filter=blob:none', '--branch=stable', lazyrepo, lazypath }
  if vim.v.shell_error ~= 0 then error('Error cloning lazy.nvim:\n' .. out) end
end

---@type vim.Option
local rtp = vim.opt.rtp
rtp:prepend(lazypath)

local function lazygit()
  local new_dir_file = vim.fn.stdpath 'cache' .. '/lazygit-new-dir'
  vim.fn.delete(new_dir_file)

  Snacks.lazygit {
    env = { LAZYGIT_NEW_DIR_FILE = new_dir_file },
    win = {
      on_buf = function(self)
        vim.api.nvim_create_autocmd('TermClose', {
          buffer = self.buf,
          once = true,
          callback = function()
            vim.schedule(function()
              if vim.fn.filereadable(new_dir_file) ~= 1 then return end

              local new_dir = vim.trim(table.concat(vim.fn.readfile(new_dir_file), '\n'))
              vim.fn.delete(new_dir_file)

              if new_dir ~= '' and vim.fn.isdirectory(new_dir) == 1 and new_dir ~= vim.fn.getcwd() then
                vim.api.nvim_set_current_dir(new_dir)
                if vim.env.NVIM_NEW_DIR_FILE and vim.env.NVIM_NEW_DIR_FILE ~= '' then
                  vim.fn.mkdir(vim.fn.fnamemodify(vim.env.NVIM_NEW_DIR_FILE, ':h'), 'p')
                  vim.fn.writefile({ new_dir }, vim.env.NVIM_NEW_DIR_FILE)
                end
                Snacks.notify.info('Changed directory to ' .. new_dir, { title = 'lazygit' })
              end
            end)
          end,
        })
      end,
    },
  }
end

require('lazy').setup({
  -- Editor
  { -- Treat chezmoi source files as their resolved targets, with template syntax on top
    'alker0/chezmoi.vim',
    lazy = false,
    init = function()
      vim.g['chezmoi#use_tmp_buffer'] = true
      local ok, out = pcall(vim.fn.system, { 'chezmoi', 'source-path' })
      if ok and vim.v.shell_error == 0 and out ~= '' then vim.g['chezmoi#source_dir_path'] = vim.fn.trim(out) end
    end,
    config = function()
      -- This repo's worktrees, from wt and from T3 Code.
      local pattern = {}
      for _, root in ipairs { '~/.worktrees/chezmoi', '~/.t3/worktrees/chezmoi' } do
        local worktrees = vim.fn.expand(root) .. '/*'
        vim.list_extend(pattern, { worktrees .. '/*', worktrees .. '/*/*', worktrees .. '/*/**' })
      end
      vim.api.nvim_create_autocmd({ 'BufRead', 'BufNewFile' }, {
        pattern = pattern,
        callback = function() vim.fn['chezmoi#filetype#handle_chezmoi_filetype']() end,
      })
    end,
  },
  { 'nvim-mini/mini.icons', opts = {} },
  { 'NMAC427/guess-indent.nvim', opts = {} },
  {
    'chrisgrieser/nvim-origami',
    event = 'VeryLazy',
    opts = {},
    init = function()
      vim.opt.foldlevel = 99
      vim.opt.foldlevelstart = 99

      -- origami's own autoFold needs a language server.
      vim.api.nvim_create_autocmd('BufReadPost', {
        desc = 'Fold imports when a file opens',
        group = vim.api.nvim_create_augroup('autofold-imports', { clear = true }),
        callback = function(ev)
          vim.defer_fn(function()
            local win = vim.fn.bufwinid(ev.buf)
            if win == -1 or vim.wo[win].foldmethod ~= 'expr' then return end
            vim.api.nvim_win_call(win, function()
              for lnum = 1, vim.fn.line '$' do
                local import = vim.fn.getline(lnum):find '^import%s' or vim.fn.getline(lnum):find '^from%s'
                if import and vim.fn.foldlevel(lnum) > 0 and vim.fn.foldclosed(lnum) == -1 then vim.cmd(lnum .. 'foldclose') end
              end
            end)
          end, 200)
        end,
      })
    end,
  },
  {
    'mikavilpas/yazi.nvim',
    version = '*',
    event = 'VeryLazy',
    dependencies = {
      { 'nvim-lua/plenary.nvim', lazy = true },
    },
    keys = {
      {
        '-',
        mode = { 'n', 'v' },
        function()
          if vim.bo.modified then
            local choice = vim.fn.confirm(
              'Save changes to ' .. vim.fn.expand('%:.') .. '?',
              '&Save\n&Discard\n&Cancel',
              1
            )
            if choice == 3 then return end
            if choice == 1 then vim.cmd.write() end
          end
          vim.cmd.Yazi()
        end,
        desc = 'Open yazi at the current file',
      },
      {
        '_',
        '<cmd>Yazi cwd<cr>',
        desc = "Open the file manager in nvim's working directory",
      },
      {
        '<C-+>',
        '<cmd>Yazi toggle<cr>',
        desc = 'Resume the last yazi session',
      },
    },
    opts = {
      floating_window_scaling_factor = 1,
      open_for_directories = true,
      change_neovim_cwd_on_close = true,
      keymaps = {
        show_help = '<f1>',
      },
      hooks = {
        yazi_closed_successfully = function()
          local ok, dashboard = pcall(require, 'snacks.dashboard')
          if ok then dashboard.update() end
        end,
      },
    },
    init = function() vim.g.loaded_netrwPlugin = 1 end,
  },
  { -- Useful plugin to show you pending keybinds.
    'folke/which-key.nvim',
    event = 'VimEnter',
    opts = {
      delay = 0,
      icons = { mappings = vim.g.have_nerd_font },

      spec = {
        { '<leader>s', group = '[S]earch', mode = { 'n', 'v' } },
        { '<leader>t', group = '[T]oggle' },
        { '<leader>h', group = 'Git [H]unk', mode = { 'n', 'v' } },
      },
    },
  },

  {
    'MeanderingProgrammer/render-markdown.nvim',
    dependencies = { 'nvim-treesitter/nvim-treesitter', 'nvim-mini/mini.icons' },
    opts = {},
  },
  {
    'sphamba/smear-cursor.nvim',
    opts = {},
  },

  -- Git
  { -- Adds git related signs to the gutter, as well as utilities for managing changes
    'lewis6991/gitsigns.nvim',
    opts = {
      signs = {
        add = { text = '+' },
        change = { text = '~' },
        delete = { text = '_' },
        topdelete = { text = '‾' },
        changedelete = { text = '~' },
      },

      on_attach = function(bufnr)
        local gitsigns = require 'gitsigns'

        local function map(mode, l, r, opts)
          opts = opts or {}
          opts.buffer = bufnr
          vim.keymap.set(mode, l, r, opts)
        end

        -- Navigation
        map('n', ']c', function()
          if vim.wo.diff then
            vim.cmd.normal { ']c', bang = true }
          else
            gitsigns.nav_hunk 'next'
          end
        end, { desc = 'Jump to next git [c]hange' })

        map('n', '[c', function()
          if vim.wo.diff then
            vim.cmd.normal { '[c', bang = true }
          else
            gitsigns.nav_hunk 'prev'
          end
        end, { desc = 'Jump to previous git [c]hange' })

        -- Actions
        map('v', '<leader>hs', function() gitsigns.stage_hunk { vim.fn.line '.', vim.fn.line 'v' } end, { desc = 'git [s]tage hunk' })
        map('v', '<leader>hr', function() gitsigns.reset_hunk { vim.fn.line '.', vim.fn.line 'v' } end, { desc = 'git [r]eset hunk' })
        map('n', '<leader>hs', gitsigns.stage_hunk, { desc = 'git [s]tage hunk' })
        map('n', '<leader>hr', gitsigns.reset_hunk, { desc = 'git [r]eset hunk' })
        map('n', '<leader>hS', gitsigns.stage_buffer, { desc = 'git [S]tage buffer' })
        map('n', '<leader>hu', gitsigns.stage_hunk, { desc = 'git [u]ndo stage hunk' })
        map('n', '<leader>hR', gitsigns.reset_buffer, { desc = 'git [R]eset buffer' })
        map('n', '<leader>hp', gitsigns.preview_hunk, { desc = 'git [p]review hunk' })
        map('n', '<leader>hb', gitsigns.blame_line, { desc = 'git [b]lame line' })
        map('n', '<leader>hd', gitsigns.diffthis, { desc = 'git [d]iff against index' })
        map('n', '<leader>hD', function() gitsigns.diffthis '@' end, { desc = 'git [D]iff against last commit' })
        -- Toggles
        map('n', '<leader>tb', gitsigns.toggle_current_line_blame, { desc = '[T]oggle git show [b]lame line' })
        map('n', '<leader>tD', gitsigns.preview_hunk_inline, { desc = '[T]oggle git show [D]eleted' })
      end,
    },
  },

  -- Formatting

  {
    'stevearc/conform.nvim',
    event = { 'BufWritePre' },
    cmd = { 'ConformInfo' },
    keys = {
      {
        '<leader>F',
        function() require('conform').format { async = true } end,
        mode = '',
        desc = '[F]ormat buffer',
      },
    },
    opts = {
      notify_on_error = false,
      format_on_save = { timeout_ms = 2000 },
      formatters = {
        -- The project's own formatter, with the settings in its vite.config.ts.
        vite_plus = {
          command = 'vp',
          args = { 'fmt', '--stdin-filepath', '$FILENAME' },
          cwd = function(_, ctx) return vim.fs.root(ctx.filename, 'vite.config.ts') end,
          require_cwd = true,
        },
      },
      formatters_by_ft = {
        css = { 'vite_plus' },
        html = { 'vite_plus' },
        javascript = { 'vite_plus' },
        javascriptreact = { 'vite_plus' },
        json = { 'vite_plus' },
        jsonc = { 'vite_plus' },
        lua = { 'stylua' },
        markdown = { 'oxfmt' },
        python = { 'ruff_organize_imports', 'ruff_format' },
        toml = { 'vite_plus' },
        typescript = { 'vite_plus' },
        typescriptreact = { 'vite_plus' },
        yaml = { 'oxfmt' },
      },
    },
  },

  -- Pickers, dashboard, and terminal windows
  {
    'folke/snacks.nvim',
    priority = 1000,
    lazy = false,
    ---@type snacks.Config
    opts = {
      bigfile = { enabled = true },
      indent = { enabled = true },
      input = { enabled = true },
      notifier = {
        enabled = true,
        timeout = 3000,
      },
      picker = {
        enabled = true,
        sources = { files = { hidden = true }, grep = { hidden = true } },
      },
      quickfile = { enabled = true },
      scope = { enabled = true },
      scroll = { enabled = true },
      statuscolumn = { enabled = true },
      styles = {
        notification = {
          -- wo = { wrap = true } -- Wrap notifications
        },
        lazygit = {
          height = 0,
          width = 0,
        },
      },
      dashboard = {
        enabled = true,
        preset = {
          keys = {
            { icon = ' ', key = 'f', desc = 'Find File', action = function() Snacks.picker.files { cwd = Snacks.git.get_root() } end },
            { icon = ' ', key = 'F', desc = 'Find File (cwd)', action = function() Snacks.picker.files() end },
            { icon = ' ', key = 'n', desc = 'New File', action = ':ene | startinsert' },
            { icon = ' ', key = 'g', desc = 'Find Text', action = function() Snacks.picker.grep { cwd = Snacks.git.get_root() } end },
            { icon = ' ', key = 'r', desc = 'Recent Files', action = ':lua Snacks.dashboard.pick("oldfiles")' },
            { icon = ' ', key = 'c', desc = 'Config', action = ':lua Snacks.dashboard.pick("files", {cwd = vim.fn.stdpath("config")})' },
            { icon = '󰒲 ', key = 'L', desc = 'Lazy', action = ':Lazy', enabled = package.loaded.lazy ~= nil },
            { icon = ' ', key = 'q', desc = 'Quit', action = ':qa' },
          },
        },
        sections = {
          { section = 'header' },
          function()
            return {
              text = { { vim.fn.fnamemodify(vim.fn.getcwd(), ':~'), hl = 'SnacksDashboardDesc' } },
              align = 'center',
              padding = 1,
            }
          end,
          { section = 'keys', gap = 1, padding = 1 },
          { section = 'startup' },
        },
      },
    },
    keys = {
      -- Top Pickers & Explorer
      { '<leader><space>', function() Snacks.picker.smart() end, desc = 'Smart Find Files' },
      { '<leader>,', function() Snacks.picker.buffers() end, desc = 'Buffers' },
      { '<leader>/', function() Snacks.picker.grep { cwd = Snacks.git.get_root() } end, desc = 'Grep' },
      { '<leader>:', function() Snacks.picker.command_history() end, desc = 'Command History' },
      { '<leader>n', function() Snacks.picker.notifications() end, desc = 'Notification History' },
      -- find
      { '<leader>fb', function() Snacks.picker.buffers() end, desc = 'Buffers' },
      { '<leader>fc', function() Snacks.picker.files { cwd = vim.fn.stdpath 'config' } end, desc = 'Find Config File' },
      { '<leader>fF', function() Snacks.picker.files() end, desc = 'Find Files (cwd)' },
      { '<leader>ff', function() Snacks.picker.files { cwd = Snacks.git.get_root() } end, desc = 'Find Files' },
      { '<leader>fp', function() Snacks.picker.projects() end, desc = 'Projects' },
      { '<leader>fr', function() Snacks.picker.recent() end, desc = 'Recent' },
      -- git
      { '<leader>gb', function() Snacks.picker.git_branches() end, desc = 'Git Branches' },
      { '<leader>gl', function() Snacks.picker.git_log() end, desc = 'Git Log' },
      { '<leader>gL', function() Snacks.picker.git_log_line() end, desc = 'Git Log Line' },
      { '<leader>gs', function() Snacks.picker.git_status() end, desc = 'Git Status' },
      { '<leader>gS', function() Snacks.picker.git_stash() end, desc = 'Git Stash' },
      { '<leader>gd', function() Snacks.picker.git_diff() end, desc = 'Git Diff (Hunks)' },
      { '<leader>gf', function() Snacks.picker.git_log_file() end, desc = 'Git Log File' },
      -- gh
      { '<leader>gi', function() Snacks.picker.gh_issue() end, desc = 'GitHub Issues (open)' },
      { '<leader>gI', function() Snacks.picker.gh_issue { state = 'all' } end, desc = 'GitHub Issues (all)' },
      { '<leader>gp', function() Snacks.picker.gh_pr() end, desc = 'GitHub Pull Requests (open)' },
      { '<leader>gP', function() Snacks.picker.gh_pr { state = 'all' } end, desc = 'GitHub Pull Requests (all)' },
      -- Grep
      { '<leader>sb', function() Snacks.picker.lines() end, desc = 'Buffer Lines' },
      { '<leader>sB', function() Snacks.picker.grep_buffers() end, desc = 'Grep Open Buffers' },
      { '<leader>sg', function() Snacks.picker.grep() end, desc = 'Grep' },
      { '<leader>sw', function() Snacks.picker.grep_word() end, desc = 'Visual selection or word', mode = { 'n', 'x' } },
      -- search
      { '<leader>s"', function() Snacks.picker.registers() end, desc = 'Registers' },
      { '<leader>s/', function() Snacks.picker.search_history() end, desc = 'Search History' },
      { '<leader>sa', function() Snacks.picker.autocmds() end, desc = 'Autocmds' },
      { '<leader>sb', function() Snacks.picker.lines() end, desc = 'Buffer Lines' },
      { '<leader>sc', function() Snacks.picker.command_history() end, desc = 'Command History' },
      { '<leader>sC', function() Snacks.picker.commands() end, desc = 'Commands' },
      { '<leader>sh', function() Snacks.picker.help() end, desc = 'Help Pages' },
      { '<leader>sH', function() Snacks.picker.highlights() end, desc = 'Highlights' },
      { '<leader>si', function() Snacks.picker.icons() end, desc = 'Icons' },
      { '<leader>sj', function() Snacks.picker.jumps() end, desc = 'Jumps' },
      { '<leader>sk', function() Snacks.picker.keymaps() end, desc = 'Keymaps' },
      { '<leader>sl', function() Snacks.picker.loclist() end, desc = 'Location List' },
      { '<leader>sm', function() Snacks.picker.marks() end, desc = 'Marks' },
      { '<leader>sM', function() Snacks.picker.man() end, desc = 'Man Pages' },
      { '<leader>sp', function() Snacks.picker.lazy() end, desc = 'Search for Plugin Spec' },
      { '<leader>sq', function() Snacks.picker.qflist() end, desc = 'Quickfix List' },
      { '<leader>sR', function() Snacks.picker.resume() end, desc = 'Resume' },
      { '<leader>su', function() Snacks.picker.undo() end, desc = 'Undo History' },
      { '<leader>uC', function() Snacks.picker.colorschemes() end, desc = 'Colorschemes' },
      -- Other
      { '<leader>z', function() Snacks.zen() end, desc = 'Toggle Zen Mode' },
      { '<leader>Z', function() Snacks.zen.zoom() end, desc = 'Toggle Zoom' },
      { '<leader>.', function() Snacks.scratch() end, desc = 'Toggle Scratch Buffer' },
      { '<leader>S', function() Snacks.scratch.select() end, desc = 'Select Scratch Buffer' },
      { '<leader>n', function() Snacks.notifier.show_history() end, desc = 'Notification History' },
      { '<leader>bd', function() Snacks.bufdelete() end, desc = 'Delete Buffer' },
      { '<leader>cR', function() Snacks.rename.rename_file() end, desc = 'Rename File' },
      { '<leader>gB', function() Snacks.gitbrowse() end, desc = 'Git Browse', mode = { 'n', 'v' } },
      { '<leader>gg', lazygit, desc = 'Lazygit' },
      { '<leader>un', function() Snacks.notifier.hide() end, desc = 'Dismiss All Notifications' },
      { '<c-/>', function() Snacks.terminal() end, desc = 'Toggle Terminal' },
      { '<c-_>', function() Snacks.terminal() end, desc = 'which_key_ignore' },
      {
        '<leader>N',
        desc = 'Neovim News',
        function()
          Snacks.win {
            file = vim.api.nvim_get_runtime_file('doc/news.txt', false)[1],
            width = 0.6,
            height = 0.6,
            wo = {
              spell = false,
              wrap = false,
              signcolumn = 'yes',
              statuscolumn = ' ',
              conceallevel = 3,
            },
          }
        end,
      },
    },
    init = function()
      vim.api.nvim_create_autocmd('User', {
        pattern = 'VeryLazy',
        callback = function()
          -- Setup some globals for debugging (lazy-loaded)
          _G.dd = function(...) Snacks.debug.inspect(...) end
          _G.bt = function() Snacks.debug.backtrace() end

          -- Override print to use snacks for `:=` command
          if vim.fn.has 'nvim-0.11' == 1 then
            vim._print = function(_, ...) dd(...) end
          else
            vim.print = _G.dd
          end

          -- Create some toggle mappings
          Snacks.toggle.option('spell', { name = 'Spelling' }):map '<leader>us'
          Snacks.toggle.option('wrap', { name = 'Wrap' }):map '<leader>uw'
          Snacks.toggle.option('relativenumber', { name = 'Relative Number' }):map '<leader>uL'
          Snacks.toggle.line_number():map '<leader>ul'
          Snacks.toggle.option('conceallevel', { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2 }):map '<leader>uc'
          Snacks.toggle.treesitter():map '<leader>uT'
          Snacks.toggle.option('background', { off = 'light', on = 'dark', name = 'Dark Background' }):map '<leader>ub'
          Snacks.toggle.indent():map '<leader>ug'
          Snacks.toggle.dim():map '<leader>uD'
        end,
      })

      vim.api.nvim_create_autocmd('DirChanged', {
        desc = 'Refresh snacks dashboard on cwd change',
        callback = function()
          local ok, dashboard = pcall(require, 'snacks.dashboard')
          if ok then dashboard.update() end
        end,
      })
    end,
  },

  -- Syntax highlighting
  { -- Highlight, edit, and navigate code
    'nvim-treesitter/nvim-treesitter',
    build = ':TSUpdate',
    config = function()
      local parsers = {
        'bash', 'c', 'css', 'diff', 'gotmpl', 'html', 'javascript', 'json', 'lua',
        'luadoc', 'markdown', 'markdown_inline', 'python', 'query', 'toml', 'tsx',
        'typescript', 'vim', 'vimdoc', 'yaml',
      }
      require('nvim-treesitter').setup {}
      require('nvim-treesitter').install(parsers):wait(300000)
      vim.api.nvim_create_autocmd('FileType', {
        pattern = parsers,
        callback = function(args)
          -- chezmoi.vim provides regex template syntax for these; treesitter cannot
          if args.match:find 'chezmoitmpl' then return end
          vim.treesitter.start(args.buf)
        end,
      })
      -- Core ftplugins (e.g. ftplugin/lua.lua) component-match compound filetypes and
      -- start treesitter, which sets b:ts_highlight and blocks chezmoi.vim's syntax
      vim.api.nvim_create_autocmd('FileType', {
        pattern = '*',
        callback = function(args)
          if not args.match:find 'chezmoitmpl' then return end
          vim.treesitter.stop(args.buf)
          vim.b[args.buf].ts_highlight = nil
          vim.bo[args.buf].syntax = args.match
        end,
      })
    end,
  },
}, {
  ui = {
    icons = {},
  },
})

-- vim: ts=2 sts=2 sw=2 et
