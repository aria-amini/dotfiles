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

-- Plugins. To update them, run `:lua vim.pack.update()`, then `:w` to accept.
vim.api.nvim_create_autocmd('PackChanged', {
  desc = 'Update the syntax parsers along with nvim-treesitter',
  group = vim.api.nvim_create_augroup('treesitter-update', { clear = true }),
  callback = function(ev)
    if ev.data.spec.name ~= 'nvim-treesitter' or ev.data.kind ~= 'update' then return end
    if not ev.data.active then vim.cmd.packadd 'nvim-treesitter' end
    vim.cmd 'TSUpdate'
  end,
})

-- chezmoi.vim and yazi.nvim need these set before they load.
vim.g['chezmoi#use_tmp_buffer'] = true
local ok, out = pcall(vim.fn.system, { 'chezmoi', 'source-path' })
if ok and vim.v.shell_error == 0 and out ~= '' then vim.g['chezmoi#source_dir_path'] = vim.fn.trim(out) end
vim.g.loaded_netrwPlugin = 1

local function gh(repo) return 'https://github.com/' .. repo end
vim.pack.add({
  gh 'folke/snacks.nvim',
  gh 'nvim-mini/mini.icons',
  gh 'alker0/chezmoi.vim',
  gh 'NMAC427/guess-indent.nvim',
  gh 'chrisgrieser/nvim-origami',
  gh 'nvim-lua/plenary.nvim', -- for yazi.nvim
  { src = gh 'mikavilpas/yazi.nvim', version = vim.version.range '*' },
  gh 'folke/which-key.nvim',
  gh 'MeanderingProgrammer/render-markdown.nvim',
  gh 'sphamba/smear-cursor.nvim',
  gh 'lewis6991/gitsigns.nvim',
  gh 'stevearc/conform.nvim',
  gh 'nvim-treesitter/nvim-treesitter',
}, { confirm = false })

local function map(lhs, rhs, desc, mode) vim.keymap.set(mode or 'n', lhs, rhs, { desc = desc }) end

-- Pickers, dashboard, and terminal windows
require('snacks').setup {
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
    },
  },
}

vim.api.nvim_create_autocmd('DirChanged', {
  desc = 'Refresh snacks dashboard on cwd change',
  callback = function()
    local ok, dashboard = pcall(require, 'snacks.dashboard')
    if ok then dashboard.update() end
  end,
})

-- Top Pickers & Explorer
map('<leader><space>', function() Snacks.picker.smart() end, 'Smart Find Files')
map('<leader>,', function() Snacks.picker.buffers() end, 'Buffers')
map('<leader>/', function() Snacks.picker.grep { cwd = Snacks.git.get_root() } end, 'Grep')
map('<leader>:', function() Snacks.picker.command_history() end, 'Command History')

-- find
map('<leader>fb', function() Snacks.picker.buffers() end, 'Buffers')
map('<leader>fc', function() Snacks.picker.files { cwd = vim.fn.stdpath 'config' } end, 'Find Config File')
map('<leader>fF', function() Snacks.picker.files() end, 'Find Files (cwd)')
map('<leader>ff', function() Snacks.picker.files { cwd = Snacks.git.get_root() } end, 'Find Files')
map('<leader>fp', function() Snacks.picker.projects() end, 'Projects')
map('<leader>fr', function() Snacks.picker.recent() end, 'Recent')

-- git
map('<leader>gb', function() Snacks.picker.git_branches() end, 'Git Branches')
map('<leader>gl', function() Snacks.picker.git_log() end, 'Git Log')
map('<leader>gL', function() Snacks.picker.git_log_line() end, 'Git Log Line')
map('<leader>gs', function() Snacks.picker.git_status() end, 'Git Status')
map('<leader>gS', function() Snacks.picker.git_stash() end, 'Git Stash')
map('<leader>gd', function() Snacks.picker.git_diff() end, 'Git Diff (Hunks)')
map('<leader>gf', function() Snacks.picker.git_log_file() end, 'Git Log File')

-- gh
map('<leader>gi', function() Snacks.picker.gh_issue() end, 'GitHub Issues (open)')
map('<leader>gI', function() Snacks.picker.gh_issue { state = 'all' } end, 'GitHub Issues (all)')
map('<leader>gp', function() Snacks.picker.gh_pr() end, 'GitHub Pull Requests (open)')
map('<leader>gP', function() Snacks.picker.gh_pr { state = 'all' } end, 'GitHub Pull Requests (all)')

-- Grep
map('<leader>sB', function() Snacks.picker.grep_buffers() end, 'Grep Open Buffers')
map('<leader>sg', function() Snacks.picker.grep() end, 'Grep')
map('<leader>sw', function() Snacks.picker.grep_word() end, 'Visual selection or word', { 'n', 'x' })

-- search
map('<leader>s"', function() Snacks.picker.registers() end, 'Registers')
map('<leader>s/', function() Snacks.picker.search_history() end, 'Search History')
map('<leader>sa', function() Snacks.picker.autocmds() end, 'Autocmds')
map('<leader>sb', function() Snacks.picker.lines() end, 'Buffer Lines')
map('<leader>sc', function() Snacks.picker.command_history() end, 'Command History')
map('<leader>sC', function() Snacks.picker.commands() end, 'Commands')
map('<leader>sh', function() Snacks.picker.help() end, 'Help Pages')
map('<leader>sH', function() Snacks.picker.highlights() end, 'Highlights')
map('<leader>si', function() Snacks.picker.icons() end, 'Icons')
map('<leader>sj', function() Snacks.picker.jumps() end, 'Jumps')
map('<leader>sk', function() Snacks.picker.keymaps() end, 'Keymaps')
map('<leader>sl', function() Snacks.picker.loclist() end, 'Location List')
map('<leader>sm', function() Snacks.picker.marks() end, 'Marks')
map('<leader>sM', function() Snacks.picker.man() end, 'Man Pages')
map('<leader>sq', function() Snacks.picker.qflist() end, 'Quickfix List')
map('<leader>sR', function() Snacks.picker.resume() end, 'Resume')
map('<leader>su', function() Snacks.picker.undo() end, 'Undo History')
map('<leader>uC', function() Snacks.picker.colorschemes() end, 'Colorschemes')

-- Other
map('<leader>z', function() Snacks.zen() end, 'Toggle Zen Mode')
map('<leader>Z', function() Snacks.zen.zoom() end, 'Toggle Zoom')
map('<leader>.', function() Snacks.scratch() end, 'Toggle Scratch Buffer')
map('<leader>S', function() Snacks.scratch.select() end, 'Select Scratch Buffer')
map('<leader>n', function() Snacks.notifier.show_history() end, 'Notification History')
map('<leader>bd', function() Snacks.bufdelete() end, 'Delete Buffer')
map('<leader>cR', function() Snacks.rename.rename_file() end, 'Rename File')
map('<leader>gB', function() Snacks.gitbrowse() end, 'Git Browse', { 'n', 'v' })
map('<leader>un', function() Snacks.notifier.hide() end, 'Dismiss All Notifications')
map('<c-/>', function() Snacks.terminal() end, 'Toggle Terminal')
map('<c-_>', function() Snacks.terminal() end, 'which_key_ignore')
map(
  '<leader>N',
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
  'Neovim News'
)

-- Toggles
Snacks.toggle.option('spell', { name = 'Spelling' }):map '<leader>us'
Snacks.toggle.option('wrap', { name = 'Wrap' }):map '<leader>uw'
Snacks.toggle.option('relativenumber', { name = 'Relative Number' }):map '<leader>uL'
Snacks.toggle.line_number():map '<leader>ul'
Snacks.toggle.option('conceallevel', { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2 }):map '<leader>uc'
Snacks.toggle.treesitter():map '<leader>uT'
Snacks.toggle.option('background', { off = 'light', on = 'dark', name = 'Dark Background' }):map '<leader>ub'
Snacks.toggle.indent():map '<leader>ug'
Snacks.toggle.dim():map '<leader>uD'

-- Editor
require('mini.icons').setup {}
require('guess-indent').setup {}
require('smear_cursor').setup {}
require('render-markdown').setup {}
require('which-key').setup {
  delay = 0,
  icons = { mappings = vim.g.have_nerd_font },

  spec = {
    { '<leader>s', group = '[S]earch', mode = { 'n', 'v' } },
    { '<leader>h', group = 'Git [H]unk' },
  },
}

-- Treat chezmoi source files as their resolved targets, with template syntax on
-- top. This covers the repo's worktrees, from wt and from T3 Code.
local pattern = {}
for _, root in ipairs { '~/.worktrees/chezmoi', '~/.t3/worktrees/chezmoi' } do
  local worktrees = vim.fn.expand(root) .. '/*'
  vim.list_extend(pattern, { worktrees .. '/*', worktrees .. '/*/*', worktrees .. '/*/**' })
end
vim.api.nvim_create_autocmd({ 'BufRead', 'BufNewFile' }, {
  pattern = pattern,
  callback = function() vim.fn['chezmoi#filetype#handle_chezmoi_filetype']() end,
})

-- Folding
vim.o.foldlevel = 99
vim.o.foldlevelstart = 99
require('origami').setup {}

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

-- File manager
require('yazi').setup {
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
}
map('-', function()
  if vim.bo.modified then
    local choice = vim.fn.confirm('Save changes to ' .. vim.fn.expand '%:.' .. '?', '&Save\n&Discard\n&Cancel', 1)
    if choice == 3 then return end
    if choice == 1 then vim.cmd.write() end
  end
  vim.cmd.Yazi()
end, 'Open yazi at the current file', { 'n', 'v' })
map('_', '<cmd>Yazi cwd<cr>', "Open the file manager in nvim's working directory")
map('<C-+>', '<cmd>Yazi toggle<cr>', 'Resume the last yazi session')

-- Git
require('gitsigns').setup {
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

    map('n', '<leader>hp', gitsigns.preview_hunk, { desc = 'git [p]review hunk' })
  end,
}

-- Formatting
require('conform').setup {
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
}
map('<leader>F', function() require('conform').format { async = true } end, '[F]ormat buffer', '')

-- Syntax highlighting
-- stylua: ignore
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

-- vim: ts=2 sts=2 sw=2 et
