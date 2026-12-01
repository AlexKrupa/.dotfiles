## Library sources

For the sources of a third-party Gradle dependency, use the ksrc MCP tools, not the files in
`~/.gradle`.

- `search` with `query`: an rg-style pattern, for example a function name. Each match starts with
  a file id: `group:artifact:version!/path`.
- `cat` with that `fileId` reads the file. Pass `lines: "A,B"` for a large file.
- `deps` lists the dependencies and if their sources exist. Use it when `search` finds nothing.
