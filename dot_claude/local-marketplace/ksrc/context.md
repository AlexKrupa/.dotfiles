## Library sources

For the sources of a third-party Gradle dependency, use the ksrc MCP tools, not the files in
`~/.gradle`.

- `mcp__plugin_ksrc_ksrc__search` with `query`: an rg-style pattern, for example a function name.
  Each match starts with a file id: `group:artifact:version!/path`.
- `mcp__plugin_ksrc_ksrc__cat` with that `fileId` reads the file. Pass `lines: "A,B"` for a large
  file.
- `mcp__plugin_ksrc_ksrc__deps` lists the dependencies and if their sources exist. Use it when
  the search finds nothing.
