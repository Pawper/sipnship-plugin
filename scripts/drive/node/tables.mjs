// tables.mjs: the tab-separated lines the plan's stages pass to each other (specs/046, step 4, #6838). A row is one
// line; a value holds no line break, so only its first line is kept, as the shell's own readers took it.

export const firstLine = (value) => String(value).split('\n')[0].replace(/\r$/, '');

export const rowsOut = (rows) => rows.map((row) => `${row.map(firstLine).join('\t')}\n`).join('');
