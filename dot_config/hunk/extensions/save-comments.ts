// Hunk drops all comments when it closes. This writes the threads of each review to a Markdown
// file in ~/.local/state/hunk-comments/, on each change of a comment.
import { execFile } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";
import { promisify } from "node:util";
import type { HunkExtensionAPI } from "hunkdiff/extension";

interface Comment {
  noteId: string;
  parentId?: string;
  filePath: string;
  oldRange?: [number, number];
  newRange?: [number, number];
  body: string;
  author?: string;
  source: string;
}

const stateHome = process.env.XDG_STATE_HOME || join(homedir(), ".local/state");
const folder = join(stateHome, "hunk-comments");
const startTime = new Date().toISOString().slice(0, 19).replaceAll(":", "-");
const run = promisify(execFile);

async function hunkJson(...args: string[]) {
  const { stdout } = await run("hunk", ["session", ...args, "--json"]);
  return JSON.parse(stdout);
}

function location({ filePath, newRange, oldRange }: Comment): string {
  const range = newRange ?? oldRange;
  if (!range) return filePath;
  const [start, end] = range;
  return `${filePath}:${start === end ? start : `${start}-${end}`}`;
}

function thread(comment: Comment, comments: Comment[], depth: number): string {
  const indent = "  ".repeat(depth);
  const body = comment.body.replaceAll("\n", `\n${indent}  `);
  const replies = comments.filter((reply) => reply.parentId === comment.noteId);
  return [
    `${indent}- **${comment.author ?? comment.source}:** ${body}`,
    ...replies.map((reply) => thread(reply, comments, depth + 1)),
  ].join("\n");
}

// The note of a `note_changed` event has no file path, so this reads the comments with the CLI.
async function save(cwd: string) {
  const { sessions } = await hunkJson("list");
  const session = sessions.find(({ pid }: { pid: number }) => pid === process.pid);
  if (!session) throw new Error("this review has no session");

  const list = await hunkJson("comment", "list", session.sessionId, "--type", "all");
  const comments: Comment[] = list.comments;
  const sections = comments
    .filter((comment) => !comment.parentId)
    .map((comment) => `## ${location(comment)}\n\n${thread(comment, comments, 0)}\n`);
  mkdirSync(folder, { recursive: true });
  writeFileSync(
    join(folder, `${startTime}-${basename(cwd)}-${process.pid}.md`),
    `# Hunk comments in ${cwd}\n\n${sections.join("\n")}`,
  );
}

export default function (hunk: HunkExtensionAPI) {
  let saving = Promise.resolve();

  hunk.on("note_changed", (_event, ctx) => {
    saving = saving
      .then(() => save(ctx.cwd))
      .catch((error) => ctx.notify(`Comments not saved: ${error.message}`, "warning"));
  });
}
