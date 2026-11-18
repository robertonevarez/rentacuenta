// Runs an npm script in every workspace that defines it, and is a no-op until a
// workspace (for example /web) exists, because npm fails with "No workspaces found".
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";

const script = process.argv[2];
const { workspaces = [] } = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8"));
const present = workspaces.filter((dir) => existsSync(new URL(`../${dir}/package.json`, import.meta.url)));
if (!script || present.length === 0) process.exit(0);
const result = spawnSync("npm", ["run", script, "--if-present", ...present.flatMap((w) => ["-w", w])], {
  stdio: "inherit",
});
process.exit(result.status ?? 1);
