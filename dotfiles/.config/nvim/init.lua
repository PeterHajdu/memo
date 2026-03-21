vim.g.mapleader = ","
vim.keymap.set('n', '<C-p>', ':Files<CR>')

vim.keymap.set('n', '<C-k>', ':wincmd k<CR>')
vim.keymap.set('n', '<C-j>', ':wincmd j<CR>')
vim.keymap.set('n', '<C-h>', ':wincmd h<CR>')
vim.keymap.set('n', '<C-l>', ':wincmd l<CR>')

vim.o.smartcase = true
vim.o.ignorecase = true

vim.o.colorcolumn = "70"
vim.o.textwidth = 70

-- Coordinates in bottom right corner
vim.o.ruler = true

-- Highlight all search matches
vim.o.hlsearch = true

-- Use spaces instead of tab
vim.o.expandtab = true
vim.o.shiftwidth = 2
vim.o.tabstop = 2

-- No logs
vim.o.backup = false
vim.o.writebackup = false
vim.o.swapfile = false
vim.o.undofile = false

-- Show tab and trailing space
vim.o.lcs = "tab:>-,trail:-"
vim.o.list = true

require("config.lazy")
